-- PandaTogether v6 upgrade.
-- Additive and idempotent: safe to run on the live V5 database, safe to rerun.
-- Never drops tables, never deletes messages, devices, profiles or accounts.
-- Apply AFTER database/schema.sql and database/v5_queue.sql.
-- Run in the Supabase SQL editor as the postgres role.

begin;

-- ---------------------------------------------------------------------------
-- 1. Shared helpers
-- ---------------------------------------------------------------------------

-- Wire payload validation shared by every table. Keep in sync with
-- lib/expressions.js and both firmware sketches (npm run check verifies).
create or replace function public.panda_payload_valid(p text)
returns boolean language sql immutable parallel safe set search_path = '' as $$
  select p in (
    'LOVE','MISS','KISS','HUG','SORRY','MORNING','NIGHT',
    'THINKING','OKAY','CALL','HUNGRY','SLEEPY','ANGRY','SAD','HAPPY',
    'JEALOUS','EXCITED','PROUD','TAKECARE','WATER')
  or (left(p,5) = 'TEXT:' and char_length(p) between 6 and 85
      and p ~ '^[ -~]+$' and btrim(substring(p from 6)) <> '');
$$;

-- The calling user's Panda (null for any account without a profile, so new or
-- stray Auth users can never read couple data even if signup were enabled).
create or replace function public.panda_my_device()
returns text language sql stable security definer set search_path = '' as $$
  select device_id from public.profiles where id = (select auth.uid());
$$;
revoke all on function public.panda_my_device() from public, anon;
grant execute on function public.panda_my_device() to authenticated, service_role;

create or replace function public.panda_touch_updated_at()
returns trigger language plpgsql set search_path = '' as $$
begin new.updated_at := now(); return new; end; $$;

-- ---------------------------------------------------------------------------
-- 2. Messages: new expression types, idempotency, provenance
-- ---------------------------------------------------------------------------

-- Replace the V5 payload check (auto-named) with the shared function.
do $$
declare r record;
begin
  for r in
    select conname from pg_constraint
    where conrelid = 'public.messages'::regclass and contype = 'c'
      and pg_get_constraintdef(oid) like '%TEXT:%'
      and conname <> 'messages_payload_v6_check'
  loop
    execute format('alter table public.messages drop constraint %I', r.conname);
  end loop;
  if not exists (select 1 from pg_constraint where conrelid = 'public.messages'::regclass and conname = 'messages_payload_v6_check') then
    alter table public.messages add constraint messages_payload_v6_check check (public.panda_payload_valid(payload));
  end if;
end $$;

alter table public.messages add column if not exists source text not null default 'app';
do $$ begin
  if not exists (select 1 from pg_constraint where conrelid='public.messages'::regclass and conname='messages_source_check') then
    alter table public.messages add constraint messages_source_check check (source in ('app','device','schedule'));
  end if;
end $$;
-- Scheduled sends carry a deterministic key so a retried cron tick can never
-- insert the same scheduled message twice.
alter table public.messages add column if not exists schedule_key text;
create unique index if not exists messages_schedule_key_idx on public.messages(schedule_key) where schedule_key is not null;
create index if not exists messages_recipient_unread_idx on public.messages(recipient_device, created_at) where read_at is null;
create index if not exists messages_created_idx on public.messages(created_at desc);

-- Favorites (each user stars independently).
create table if not exists public.message_favorites (
  message_id uuid not null references public.messages(id) on delete cascade,
  user_id uuid not null references auth.users(id) on delete cascade default auth.uid(),
  created_at timestamptz not null default now(),
  primary key (message_id, user_id)
);
alter table public.message_favorites enable row level security;
revoke all on public.message_favorites from public, anon, authenticated;
grant select, insert, delete on public.message_favorites to authenticated;
grant all on public.message_favorites to service_role;
drop policy if exists "Own favorites read" on public.message_favorites;
create policy "Own favorites read" on public.message_favorites for select to authenticated
  using (user_id = (select auth.uid()));
drop policy if exists "Own favorites add" on public.message_favorites;
create policy "Own favorites add" on public.message_favorites for insert to authenticated
  with check (user_id = (select auth.uid()) and exists (
    select 1 from public.messages m where m.id = message_id
      and public.panda_my_device() in (m.sender_device, m.recipient_device)));
drop policy if exists "Own favorites remove" on public.message_favorites;
create policy "Own favorites remove" on public.message_favorites for delete to authenticated
  using (user_id = (select auth.uid()));

-- ---------------------------------------------------------------------------
-- 3. Profiles: per-user app preferences (no new access to other rows)
-- ---------------------------------------------------------------------------
alter table public.profiles add column if not exists history_cleared_at timestamptz;
alter table public.profiles add column if not exists notify jsonb not null default
  '{"message":true,"seen":true,"reconnect":true,"birthday":true,"anniversary":true,"special":true,"hydration":false,"checkin":false}';
alter table public.profiles add column if not exists theme text not null default 'system';
do $$ begin
  if not exists (select 1 from pg_constraint where conrelid='public.profiles'::regclass and conname='profiles_theme_check') then
    alter table public.profiles add constraint profiles_theme_check check (theme in ('system','light','dark'));
  end if;
  if not exists (select 1 from pg_constraint where conrelid='public.profiles'::regclass and conname='profiles_notify_check') then
    alter table public.profiles add constraint profiles_notify_check check (jsonb_typeof(notify)='object' and pg_column_size(notify) < 2048);
  end if;
end $$;
grant update (history_cleared_at, notify, theme) on public.profiles to authenticated;
drop policy if exists "Update own preferences" on public.profiles;
create policy "Update own preferences" on public.profiles for update to authenticated
  using (id = (select auth.uid())) with check (id = (select auth.uid()));
-- Couple members may see each other's display name (needed for "from Mim").
drop policy if exists "Couple views profiles" on public.profiles;
create policy "Couple views profiles" on public.profiles for select to authenticated
  using (public.panda_my_device() is not null);

-- ---------------------------------------------------------------------------
-- 4. Device status: honest heartbeat + diagnostics reported by firmware v6
-- ---------------------------------------------------------------------------
alter table public.device_status add column if not exists firmware text;
alter table public.device_status add column if not exists protocol smallint not null default 5;
alter table public.device_status add column if not exists rssi smallint;
alter table public.device_status add column if not exists free_heap integer;
alter table public.device_status add column if not exists uptime_s integer;
alter table public.device_status add column if not exists outbox smallint;
alter table public.device_status add column if not exists pending_acks smallint;
alter table public.device_status add column if not exists mqtt_connected boolean;
alter table public.device_status add column if not exists board_id text;
alter table public.device_status add column if not exists identity_conflict_at timestamptz;
alter table public.device_status add column if not exists last_online_at timestamptz;

-- ---------------------------------------------------------------------------
-- 5. Device settings (validated by /api/settings; firmware pulls by revision)
-- ---------------------------------------------------------------------------
create table if not exists public.device_settings (
  device_id text primary key references public.devices(id),
  settings jsonb not null default '{}'::jsonb check (jsonb_typeof(settings)='object' and pg_column_size(settings) < 4096),
  rev integer not null default 1,
  updated_at timestamptz not null default now(),
  updated_by uuid references auth.users(id)
);
insert into public.device_settings(device_id) values ('PANDA_01'),('PANDA_02') on conflict do nothing;
alter table public.device_settings enable row level security;
revoke all on public.device_settings from public, anon, authenticated;
grant select on public.device_settings to authenticated;
grant all on public.device_settings to service_role;
drop policy if exists "Couple views settings" on public.device_settings;
create policy "Couple views settings" on public.device_settings for select to authenticated
  using (public.panda_my_device() is not null);

-- ---------------------------------------------------------------------------
-- 6. Our Space: couple profile, special dates, countdowns, memories, notes
-- ---------------------------------------------------------------------------
create table if not exists public.couple_profile (
  id smallint primary key default 1 check (id = 1),
  relationship_start date,
  anniversary date,                 -- optional; defaults to relationship_start in the app
  pink_birthday date,
  blue_birthday date,
  timezone text not null default 'Asia/Dhaka',
  rev integer not null default 1,
  updated_at timestamptz not null default now()
);
insert into public.couple_profile(id) values (1) on conflict do nothing;

create table if not exists public.special_dates (
  id uuid primary key default gen_random_uuid(),
  title text not null check (char_length(btrim(title)) between 1 and 60),
  date date not null,
  yearly boolean not null default true,
  emoji text check (emoji is null or char_length(emoji) <= 8),
  created_by uuid default auth.uid() references auth.users(id),
  created_at timestamptz not null default now()
);

create table if not exists public.countdowns (
  id uuid primary key default gen_random_uuid(),
  title text not null check (char_length(btrim(title)) between 1 and 60),
  target timestamptz not null,
  emoji text check (emoji is null or char_length(emoji) <= 8),
  created_by uuid default auth.uid() references auth.users(id),
  created_at timestamptz not null default now()
);

create table if not exists public.memories (
  id uuid primary key default gen_random_uuid(),
  title text not null check (char_length(btrim(title)) between 1 and 80),
  body text check (body is null or char_length(body) <= 2000),
  happened_on date,
  photo_path text check (photo_path is null or photo_path ~ '^[0-9a-f-]{36}/[0-9a-f-]{36}\.(jpg|jpeg|png|webp)$'),
  favorite boolean not null default false,
  created_by uuid default auth.uid() references auth.users(id),
  created_at timestamptz not null default now()
);

create table if not exists public.notes (
  id uuid primary key default gen_random_uuid(),
  body text not null check (char_length(btrim(body)) between 1 and 2000),
  visibility text not null default 'shared' check (visibility in ('shared','me')),
  pinned boolean not null default false,
  color text not null default 'pink' check (color in ('pink','blue','cream','mint','lilac')),
  created_by uuid default auth.uid() references auth.users(id),
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now()
);
drop trigger if exists notes_touch on public.notes;
create trigger notes_touch before update on public.notes for each row execute function public.panda_touch_updated_at();

create or replace function public.panda_bump_couple_rev()
returns trigger language plpgsql set search_path = '' as $$
begin new.rev := coalesce(old.rev,0) + 1; new.updated_at := now(); return new; end; $$;
drop trigger if exists couple_profile_rev on public.couple_profile;
create trigger couple_profile_rev before update on public.couple_profile for each row execute function public.panda_bump_couple_rev();

do $$
declare t text;
begin
  foreach t in array array['couple_profile','special_dates','countdowns','memories','notes'] loop
    execute format('alter table public.%I enable row level security', t);
    execute format('revoke all on public.%I from public, anon, authenticated', t);
    execute format('grant all on public.%I to service_role', t);
  end loop;
end $$;

grant select, update (relationship_start, anniversary, pink_birthday, blue_birthday, timezone) on public.couple_profile to authenticated;
drop policy if exists "Couple reads profile" on public.couple_profile;
create policy "Couple reads profile" on public.couple_profile for select to authenticated using (public.panda_my_device() is not null);
drop policy if exists "Couple edits profile" on public.couple_profile;
create policy "Couple edits profile" on public.couple_profile for update to authenticated
  using (public.panda_my_device() is not null) with check (public.panda_my_device() is not null);

do $$
declare t text;
begin
  foreach t in array array['special_dates','countdowns','memories'] loop
    execute format('grant select, insert, update, delete on public.%I to authenticated', t);
    execute format('drop policy if exists "Couple manages %s" on public.%I', t, t);
    execute format('create policy "Couple manages %s" on public.%I for all to authenticated using (public.panda_my_device() is not null) with check (public.panda_my_device() is not null)', t, t);
  end loop;
end $$;

grant select, insert, update, delete on public.notes to authenticated;
drop policy if exists "Read shared or own notes" on public.notes;
create policy "Read shared or own notes" on public.notes for select to authenticated
  using (public.panda_my_device() is not null and (visibility = 'shared' or created_by = (select auth.uid())));
drop policy if exists "Write own notes" on public.notes;
create policy "Write own notes" on public.notes for insert to authenticated
  with check (public.panda_my_device() is not null and created_by = (select auth.uid()));
drop policy if exists "Edit own or shared notes" on public.notes;
create policy "Edit own or shared notes" on public.notes for update to authenticated
  using (public.panda_my_device() is not null and (visibility = 'shared' or created_by = (select auth.uid())))
  with check (public.panda_my_device() is not null and (visibility = 'shared' or created_by = (select auth.uid())));
drop policy if exists "Delete own notes" on public.notes;
create policy "Delete own notes" on public.notes for delete to authenticated
  using (created_by = (select auth.uid()));

-- Private photo bucket (5 MB cap; the app compresses to ~300 KB before upload).
insert into storage.buckets (id, name, public, file_size_limit, allowed_mime_types)
values ('our-space', 'our-space', false, 5242880, array['image/jpeg','image/png','image/webp'])
on conflict (id) do nothing;
drop policy if exists "Couple reads photos" on storage.objects;
create policy "Couple reads photos" on storage.objects for select to authenticated
  using (bucket_id = 'our-space' and public.panda_my_device() is not null);
drop policy if exists "Couple uploads photos" on storage.objects;
create policy "Couple uploads photos" on storage.objects for insert to authenticated
  with check (bucket_id = 'our-space' and public.panda_my_device() is not null
              and (storage.foldername(name))[1] = (select auth.uid())::text);
drop policy if exists "Couple deletes photos" on storage.objects;
create policy "Couple deletes photos" on storage.objects for delete to authenticated
  using (bucket_id = 'our-space' and public.panda_my_device() is not null);

-- ---------------------------------------------------------------------------
-- 7. Notifications: Web Push subscriptions + dedupe log
-- ---------------------------------------------------------------------------
create table if not exists public.push_subscriptions (
  id uuid primary key default gen_random_uuid(),
  user_id uuid not null references auth.users(id) on delete cascade,
  endpoint text not null unique check (endpoint ~ '^https://' and char_length(endpoint) < 1024),
  p256dh text not null check (char_length(p256dh) between 80 and 100),
  auth text not null check (char_length(auth) between 16 and 30),
  user_agent text,
  fail_count smallint not null default 0,
  created_at timestamptz not null default now(),
  last_ok_at timestamptz
);
alter table public.push_subscriptions enable row level security;
revoke all on public.push_subscriptions from public, anon, authenticated;
grant all on public.push_subscriptions to service_role;   -- managed only via /api/push

create table if not exists public.notification_log (
  key text primary key,
  created_at timestamptz not null default now()
);
alter table public.notification_log enable row level security;
revoke all on public.notification_log from public, anon, authenticated;
grant all on public.notification_log to service_role;

-- ---------------------------------------------------------------------------
-- 8. Scheduled messages (good morning, good night, custom)
-- ---------------------------------------------------------------------------
create table if not exists public.scheduled_messages (
  id uuid primary key default gen_random_uuid(),
  sender_device text not null references public.devices(id),
  payload text not null check (public.panda_payload_valid(payload)),
  kind text not null check (kind in ('once','daily','weekly')),
  time_of_day time,                                   -- daily/weekly, local time
  weekdays smallint[] check (weekdays is null or weekdays <@ array[0,1,2,3,4,5,6]::smallint[]),
  run_at timestamptz,                                 -- once
  timezone text not null default 'Asia/Dhaka',
  enabled boolean not null default true,
  next_run_at timestamptz,
  last_run_at timestamptz,
  label text check (label is null or char_length(label) <= 40),
  created_by uuid default auth.uid() references auth.users(id),
  created_at timestamptz not null default now(),
  check ((kind = 'once' and run_at is not null) or (kind <> 'once' and time_of_day is not null)),
  check (kind <> 'weekly' or cardinality(weekdays) > 0)
);
create index if not exists scheduled_due_idx on public.scheduled_messages(next_run_at) where enabled;

-- Next occurrence strictly after `after`, evaluated in the schedule's timezone.
create or replace function public.panda_next_run(
  p_kind text, p_time time, p_weekdays smallint[], p_run_at timestamptz, p_tz text, p_after timestamptz)
returns timestamptz language plpgsql stable set search_path = '' as $$
declare
  local_after timestamp := p_after at time zone p_tz;
  d date := local_after::date;
  candidate timestamptz;
  i int;
begin
  if p_kind = 'once' then
    return case when p_run_at > p_after then p_run_at else null end;
  end if;
  for i in 0..7 loop
    candidate := ((d + i) + p_time) at time zone p_tz;
    if candidate > p_after and (p_kind = 'daily' or extract(dow from (d + i))::smallint = any(p_weekdays)) then
      return candidate;
    end if;
  end loop;
  return null;
end $$;

create or replace function public.panda_schedule_prepare()
returns trigger language plpgsql set search_path = '' as $$
begin
  if not exists (select 1 from pg_timezone_names where name = new.timezone) then
    raise exception 'Unknown timezone %', new.timezone;
  end if;
  if new.enabled then
    if tg_op = 'INSERT' or new.kind is distinct from old.kind or new.time_of_day is distinct from old.time_of_day
       or new.weekdays is distinct from old.weekdays or new.run_at is distinct from old.run_at
       or new.timezone is distinct from old.timezone or (new.enabled and not old.enabled) or new.next_run_at is null then
      new.next_run_at := public.panda_next_run(new.kind, new.time_of_day, new.weekdays, new.run_at, new.timezone, now());
    end if;
  end if;
  return new;
end $$;
drop trigger if exists scheduled_prepare on public.scheduled_messages;
create trigger scheduled_prepare before insert or update on public.scheduled_messages
  for each row execute function public.panda_schedule_prepare();

alter table public.scheduled_messages enable row level security;
revoke all on public.scheduled_messages from public, anon, authenticated;
grant select, insert, delete on public.scheduled_messages to authenticated;
grant update (payload, kind, time_of_day, weekdays, run_at, timezone, enabled, label) on public.scheduled_messages to authenticated;
grant all on public.scheduled_messages to service_role;
drop policy if exists "Own schedules" on public.scheduled_messages;
create policy "Own schedules" on public.scheduled_messages for all to authenticated
  using (sender_device = public.panda_my_device())
  with check (sender_device = public.panda_my_device() and created_by = (select auth.uid()));
-- Partner can see what is scheduled to arrive (read only).
drop policy if exists "Couple sees schedules" on public.scheduled_messages;
create policy "Couple sees schedules" on public.scheduled_messages for select to authenticated
  using (public.panda_my_device() is not null);

-- Atomically claim due schedules (cron). Each row is returned to exactly one
-- caller because next_run_at moves forward inside the same UPDATE.
-- Runs more than 30 minutes late are skipped rather than sent late.
create or replace function public.panda_claim_due_schedules(p_limit int default 20)
returns table(id uuid, sender_device text, payload text, due_at timestamptz, late boolean)
language plpgsql security definer set search_path = '' as $$
begin
  return query
  with due as (
    select s.id, s.next_run_at from public.scheduled_messages s
    where s.enabled and s.next_run_at is not null and s.next_run_at <= now()
    order by s.next_run_at limit p_limit for update skip locked
  ), upd as (
    update public.scheduled_messages s
       set last_run_at = now(),
           next_run_at = public.panda_next_run(s.kind, s.time_of_day, s.weekdays, s.run_at, s.timezone, greatest(now(), due.next_run_at)),
           enabled = case when s.kind = 'once' then false else s.enabled end
      from due where s.id = due.id
    returning s.id, s.sender_device, s.payload, due.next_run_at as due_at
  )
  select upd.id, upd.sender_device, upd.payload, upd.due_at, (now() - upd.due_at) > interval '30 minutes' from upd;
end $$;
revoke all on function public.panda_claim_due_schedules(int) from public, anon, authenticated;
grant execute on function public.panda_claim_due_schedules(int) to service_role;

-- ---------------------------------------------------------------------------
-- 9. Rate limiting helper (server-side only)
-- ---------------------------------------------------------------------------
create or replace function public.panda_recent_sends(p_device text, p_seconds int)
returns integer language sql stable security definer set search_path = '' as $$
  select count(*)::int from public.messages
  where sender_device = p_device and created_at > now() - make_interval(secs => p_seconds);
$$;
revoke all on function public.panda_recent_sends(text,int) from public, anon, authenticated;
grant execute on function public.panda_recent_sends(text,int) to service_role;

-- ---------------------------------------------------------------------------
-- 10. Realtime (RLS still applies to subscribers)
-- ---------------------------------------------------------------------------
do $$
declare t text;
begin
  if exists (select 1 from pg_publication where pubname = 'supabase_realtime') then
    foreach t in array array['messages','device_status','device_settings'] loop
      if not exists (select 1 from pg_publication_tables where pubname='supabase_realtime' and schemaname='public' and tablename=t) then
        execute format('alter publication supabase_realtime add table public.%I', t);
      end if;
    end loop;
  end if;
end $$;

commit;

-- Verification (read-only):
-- select public.panda_payload_valid('WATER'), public.panda_payload_valid('TEXT:hi'), public.panda_payload_valid('NOPE');
-- select conname, pg_get_constraintdef(oid) from pg_constraint where conrelid='public.messages'::regclass;
-- select count(*) from public.messages;  -- must equal the count before the migration
