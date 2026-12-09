\set ON_ERROR_ROLLBACK on
\set ON_ERROR_STOP 0
-- payload validation
select 'valid WATER', public.panda_payload_valid('WATER');
select 'valid TEXT', public.panda_payload_valid('TEXT:hi');
select 'invalid NOPE', public.panda_payload_valid('NOPE');
select 'invalid unicode', public.panda_payload_valid('TEXT:hé');
-- stranger (no profile)
begin; set local role authenticated; set local request.jwt.claim.sub='33333333-3333-4333-8333-333333333333';
select 'stranger sees msgs', count(*) from public.messages;
select 'stranger sees couple', count(*) from public.couple_profile;
select 'stranger sees profiles', count(*) from public.profiles;
rollback;
-- anon
begin; set local role anon; select 'anon msgs', count(*) from public.messages; rollback;
-- Mim
begin; set local role authenticated; set local request.jwt.claim.sub='11111111-1111-4111-8111-111111111111';
select 'mim msgs', count(*) from public.messages;
select 'mim profiles', count(*) from public.profiles;
update public.couple_profile set relationship_start='2023-02-14';
select 'couple rev', rev from public.couple_profile;
insert into public.notes(body,visibility) values ('secret for me','me');
insert into public.notes(body) values ('shared note');
insert into public.scheduled_messages(sender_device,payload,kind,time_of_day,timezone) values ('PANDA_01','MORNING','daily','07:30','Asia/Dhaka');
select 'sched next local', to_char(next_run_at at time zone 'Asia/Dhaka','HH24:MI') from public.scheduled_messages;
-- forbidden: schedule as partner
insert into public.scheduled_messages(sender_device,payload,kind,time_of_day) values ('PANDA_02','LOVE','daily','07:30');
-- forbidden: forge read_at via update
update public.messages set read_at=now();
-- forbidden: update other profile
update public.profiles set theme='dark' where device_id='PANDA_02';
select 'ash theme after mim attempt', theme from public.profiles where device_id='PANDA_02';
update public.profiles set theme='dark' where device_id='PANDA_01';
-- forbidden: change display_name (column not granted)
update public.profiles set display_name='x' where device_id='PANDA_01';
-- favorite own message ok
insert into public.message_favorites(message_id) select id from public.messages limit 1;
select 'mim favs', count(*) from public.message_favorites;
-- direct push subscription access forbidden
select count(*) from public.push_subscriptions;
commit;
-- Ashraful cannot see Mim's private note
begin; set local role authenticated; set local request.jwt.claim.sub='22222222-2222-4222-8222-222222222222';
select 'ash notes visible', count(*) from public.notes;
select 'ash favs visible', count(*) from public.message_favorites;
delete from public.notes; select 'ash deleted', count(*) from public.notes where body='shared note';
commit;
-- scheduler claim: force due
update public.scheduled_messages set next_run_at=now()-interval '1 minute';
select 'claim1', count(*) from public.panda_claim_due_schedules(10);
select 'claim2 (no dup)', count(*) from public.panda_claim_due_schedules(10);
update public.scheduled_messages set next_run_at=now()-interval '2 hours';
select 'late flag', late from public.panda_claim_due_schedules(10);
-- weekly next run
select 'weekly', to_char(public.panda_next_run('weekly','09:00',array[1]::smallint[],null,'Asia/Dhaka','2026-12-09 12:00+06') at time zone 'Asia/Dhaka','Dy YYYY-MM-DD HH24:MI');
select 'daily before time', public.panda_next_run('daily','07:30',null,null,'Asia/Dhaka','2026-12-09 06:00+06') at time zone 'Asia/Dhaka';
