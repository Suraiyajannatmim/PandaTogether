-- Apply once to an existing or fresh V1 schema; safe to rerun.
begin;
alter table public.messages add column if not exists delivery_mode text not null default 'legacy' check(delivery_mode in ('legacy','queued'));
alter table public.devices add column if not exists queue_enabled boolean not null default false;
create index if not exists offline_queue_index on public.messages(recipient_device,created_at,id) where delivered_at is null and delivery_mode='queued';
commit;
-- Enable one device ONLY after installing and testing its V5 firmware.
-- update public.devices set queue_enabled=true where id='PANDA_01';
-- update public.devices set queue_enabled=true where id='PANDA_02';
