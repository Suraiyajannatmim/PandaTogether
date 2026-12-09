# Deploying v6 without breaking the working system

The order below keeps the current production site and both Pandas working at every step. Every step can be undone.

## 0. Before you start

- Take a database backup: Supabase Dashboard → Database → Backups, or `supabase db dump -f backup.sql`.
- Note your current production deployment in Vercel → Deployments, so you can use **Instant Rollback** later if needed.
- Keep your V5 `.ino` files. They keep working against the v6 backend, which makes them your firmware rollback.

## 1. Database (safe while V5 is running)

Supabase → SQL Editor → run [`database/v6_upgrade.sql`](../database/v6_upgrade.sql).

- It is additive: no tables are dropped and no rows are deleted or changed.
- It is idempotent: running it again is harmless.
- It widens the message check to a superset (the 20 expressions), so V5 code keeps working.
- Afterwards, run the three verification queries at the end of the file. The message count must equal the count from before.

**v8 (clock as the default screen):** afterwards, run [`database/v8_display.sql`](../database/v8_display.sql). It switches each Panda that is still on the old default ("Animated panda face", or nothing stored) to the clock, once. It records that in `panda_migrations`, so running it again never undoes a later choice. It changes nothing else, and both Pandas pick the change up on their next poll. It is optional: without it, Pandas keep showing the face until you choose Clock in the app.

It was tested locally on PostgreSQL 16 with Supabase-like roles: applied twice on top of `schema.sql` + `v5_queue.sql`, with message counts preserved and RLS checks passing. Run `npm run test:db` to reproduce.

## 2. Vercel environment variables

Add these to both **Preview** and **Production** (`npm run secrets` prints fresh values):

| Variable | Notes |
|---|---|
| `VAPID_PUBLIC_KEY`, `NEXT_PUBLIC_VAPID_PUBLIC_KEY` | Same value |
| `VAPID_PRIVATE_KEY` | Server only |
| `VAPID_SUBJECT` | `mailto:` your email |
| `CRON_SECRET` | 32+ characters |

Keep every existing variable as it is: Supabase, MQTT and both device tokens.

## 3. Preview deployment

Push the `upgrade/v6-pwa` branch. Vercel builds a Preview URL automatically and leaves production untouched.

On the preview URL:
1. Sign in as Mim on one phone and as Ashraful on another.
2. Settings → Connection check: everything should be "Ready" except notifications and the scheduler until those are set up.
3. Send a reaction. The Panda shows it within seconds over MQTT, or within 60 s from the next poll.
4. Turn on notifications and confirm the test notification arrives.

> Preview deployments use the same Supabase database unless you give Preview its own variables. Test messages are real and will reach the Pandas.

## 4. Production

Merge the branch into `main`. If anything looks wrong, use Vercel → Deployments → previous deployment → **Instant Rollback**. The database needs no rollback.

## 5. Firmware, one Panda at a time

See [FIRMWARE.md](FIRMWARE.md). Suggested order:

1. **Blue Panda first.** It is the one already verified on V5 with the queue enabled. Flash v6 and check that `STATUS` reports the queue enabled, API OK, MQTT connected and a green light. In the app, Settings → Ashraful's Panda should show firmware v6.0.0.
2. **Pink Panda.** Flash v6 and run the same checks. If Pink's queue is not enabled yet, run this only after Pink is running v6:
   ```sql
   update public.devices set queue_enabled = true where id = 'PANDA_01';
   ```
3. With both Pandas on v6, the 13 new expressions unlock automatically. The app reads each Panda's reported protocol, so they can never be sent to a V5 Panda.

**Firmware rollback:** flash the V5 sketch again. Nothing else is needed.

## 6. Scheduler (optional, free)

Vercel Hobby crons run at most **once a day**, inside an hour-long window. `vercel.json` registers a daily catch-up at about 09:10 Dhaka time, which is enough for birthday and anniversary reminders.

Scheduled good-morning and good-night messages, water reminders and the evening check-in need a tick every 5 minutes. Supabase's `pg_cron` provides it for free: edit the two placeholders in [`database/v6_cron.sql`](../database/v6_cron.sql) inside the SQL editor (don't commit them), then run it. Every tick is idempotent, so the two schedulers never send anything twice.

Free-tier load at steady state: each Panda polls once a minute, about 2,900 calls a day for both. Add 288 scheduler ticks a day. That is well inside the Vercel Hobby and Supabase Free limits. Firmware backs off exponentially on errors, and for 5 minutes after a 401, so a misconfiguration can't burn the quota.

## 7. Keep public sign-up disabled

Supabase → Authentication → Sign In / Providers → turn off **Allow new users to sign up**. Even if it were turned on, a new account has no profile row, and every RLS policy requires one, so it could read nothing.

---

## Credential rotation

The credentials in use today should be replaced: both device tokens are keyboard sequences, each MQTT password equals its username, and they were shared during development. The steps below avoid downtime: messages are stored in the database, and Pandas poll every 60 s even while MQTT is down.

Generate everything with `npm run secrets` and store it in a password manager.

### Device tokens (zero downtime)

The server accepts a second token per Panda during rotation.

1. In Vercel, set `PINK_DEVICE_TOKEN_NEXT` and `BLUE_DEVICE_TOKEN_NEXT` to the new values and redeploy. Old and new tokens both work now.
2. Put the new token in `PinkPanda/secrets.h`, flash Pink, and check that `STATUS` shows API OK. Do the same for Blue.
3. In Vercel, copy each `_NEXT` value into `PINK_DEVICE_TOKEN` / `BLUE_DEVICE_TOKEN`, delete the two `_NEXT` variables and redeploy. The old tokens are now dead.

The app's Connection check shows "Key rotation: In progress" until step 3 is done.

### MQTT device passwords (about 1 minute of MQTT-only downtime per Panda)

EMQX holds one password per user. For each Panda in turn:
1. Change the password of `panda_mim` (or `panda_ashraful`) in EMQX Cloud → Authentication.
2. Immediately flash the Panda with the new `MQTT_PASSWORD`.

In between, the light is yellow, but messages still arrive through the 60-second poll.

While you're in EMQX, check the ACLs:
- `panda_mim` may subscribe to `pandatogether/pink/inbox` only and publish to `pandatogether/blue/inbox` only.
- `panda_ashraful` is the mirror image.
- The web publisher may only publish to both inboxes.
- Deny everything else.

### MQTT web publisher

Change the password in EMQX, update `MQTT_PASSWORD` in Vercel and redeploy. Until the redeploy finishes, live wake-ups pause, but messages still arrive through polling.

### Supabase server key

Supabase → Project Settings → API Keys → create a new **secret key** (`sb_secret_…`), set it as `SUPABASE_SECRET_KEY` in Vercel, redeploy, then delete the old key. If you still use the legacy JWT `service_role` key, switch to the new secret keys, which can be rotated individually.

### Setup hotspot passwords

Change `SETUP_AP_PASSWORD` in each `secrets.h` the next time you flash.

### Account passwords

If either login password was shared, change it in Supabase → Authentication → Users.
