-- Fresh installation only. Do not rerun on an initialized project.
begin;
create table public.devices (
 id text primary key, name text not null, color text not null,
 mqtt_topic text unique not null, created_at timestamptz not null default now()
);
insert into public.devices (id,name,color,mqtt_topic) values
 ('PANDA_01','Pink Panda','pink','pandatogether/pink/inbox'),
 ('PANDA_02','Blue Panda','blue','pandatogether/blue/inbox');
create table public.profiles (
 id uuid primary key references auth.users(id), display_name text not null,
 device_id text unique not null references public.devices(id),
 created_at timestamptz not null default now()
);
create table public.messages (
 id uuid primary key default gen_random_uuid(),
 sender_device text not null references public.devices(id),
 recipient_device text not null references public.devices(id),
 payload text not null, created_at timestamptz not null default now(),
 delivered_at timestamptz, read_at timestamptz,
 check(sender_device <> recipient_device),
 check(payload in ('LOVE','MISS','SORRY','KISS','HUG','MORNING','NIGHT')
 or (left(payload,5)='TEXT:' and char_length(payload) between 6 and 85
 and payload ~ '^[ -~]+$' and btrim(substring(payload from 6)) <> '')),
 check(read_at is null or delivered_at is not null)
);
create index pending_messages_index on public.messages(recipient_device,created_at,id) where delivered_at is null;
create index sent_messages_index on public.messages(sender_device,created_at);
create table public.device_status (
 device_id text primary key references public.devices(id),
 is_online boolean not null default false, last_seen timestamptz,
 updated_at timestamptz not null default now()
);
insert into public.device_status(device_id) values ('PANDA_01'),('PANDA_02');
alter table public.devices enable row level security;
alter table public.profiles enable row level security;
alter table public.messages enable row level security;
alter table public.device_status enable row level security;
revoke all on public.devices,public.profiles,public.messages,public.device_status from public,anon,authenticated;
grant select on public.devices,public.profiles,public.messages,public.device_status to authenticated;
grant insert(id,sender_device,recipient_device,payload) on public.messages to authenticated;
grant select,insert,update,delete on public.devices,public.profiles,public.messages,public.device_status to service_role;
create policy "View own profile" on public.profiles for select to authenticated using(id=(select auth.uid()));
create policy "Approved users view devices" on public.devices for select to authenticated using(exists(select 1 from public.profiles where id=(select auth.uid())));
create policy "View own messages" on public.messages for select to authenticated using(exists(select 1 from public.profiles p where p.id=(select auth.uid()) and (p.device_id=sender_device or p.device_id=recipient_device)));
create policy "Send from own Panda" on public.messages for insert to authenticated with check(exists(select 1 from public.profiles p where p.id=(select auth.uid()) and p.device_id=sender_device) and delivered_at is null and read_at is null);
create policy "View Panda status" on public.device_status for select to authenticated using(exists(select 1 from public.profiles where id=(select auth.uid())));
commit;
