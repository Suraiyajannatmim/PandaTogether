-- PandaTogether v8: the digital clock becomes the default idle screen.
-- Additive and safe to run more than once: the one-time switch is recorded in
-- panda_migrations, so a later choice of "Animated panda face" is never undone.
-- Messages, profiles, accounts and every other setting are left untouched.

create table if not exists public.panda_migrations (
  name text primary key,
  applied_at timestamptz not null default now()
);
alter table public.panda_migrations enable row level security;
revoke all on public.panda_migrations from public, anon, authenticated;
grant all on public.panda_migrations to service_role;

do $$
begin
  if not exists (select 1 from public.panda_migrations where name = 'v8_clock_default') then
    -- Only Pandas still on the old default (no choice stored, or "face") switch to the clock.
    -- Bumping rev makes each Panda fetch its settings on its next poll.
    update public.device_settings
       set settings = jsonb_set(settings, '{idle}', '"clock"'), rev = rev + 1, updated_at = now()
     where coalesce(settings->>'idle', 'face') = 'face';
    insert into public.panda_migrations(name) values ('v8_clock_default');
  end if;
end $$;
