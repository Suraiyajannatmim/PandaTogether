-- OPTIONAL: 5-minute scheduler for PandaTogether (free on every Supabase plan).
-- Needed for scheduled good-morning/good-night messages, hydration reminders
-- and the evening check-in. Birthday/anniversary reminders also work with only
-- the daily Vercel cron in vercel.json (Vercel Hobby allows at most one run a day).
--
-- 1. Generate CRON_SECRET (node scripts/generate-secrets.mjs) and set it in Vercel.
-- 2. Replace the two placeholders below IN THE SQL EDITOR ONLY. Never commit them.
-- 3. Run this file once. Rerunning replaces the job.

create extension if not exists pg_cron;
create extension if not exists pg_net;

-- Store the secret in Supabase Vault instead of in the job text.
select vault.create_secret('REPLACE_WITH_CRON_SECRET', 'panda_cron_secret')
where not exists (select 1 from vault.secrets where name = 'panda_cron_secret');

select cron.unschedule('panda-tick') where exists (select 1 from cron.job where jobname = 'panda-tick');
select cron.schedule('panda-tick', '*/5 * * * *', $$
  select net.http_post(
    url := 'https://REPLACE_WITH_YOUR_DOMAIN/api/cron',
    headers := jsonb_build_object(
      'Content-Type', 'application/json',
      'Authorization', 'Bearer ' || (select decrypted_secret from vault.decrypted_secrets where name = 'panda_cron_secret')),
    body := '{}'::jsonb,
    timeout_milliseconds := 25000);
$$);

-- Check it:   select * from cron.job_run_details order by start_time desc limit 5;
--             select status_code, content from net._http_response order by created desc limit 5;
-- Remove it:  select cron.unschedule('panda-tick');
