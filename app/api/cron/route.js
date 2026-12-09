import { createHash, timingSafeEqual } from 'node:crypto';
import { adminClient, json, publish, destination, deviceProtocol } from '../../../lib/server-panda';
import { partnerOf, payloadProto, DEVICES } from '../../../lib/expressions';
import { notifyOwner, notifyNewMessage } from '../../../lib/notify';
import { nowIn, nextYearly, isDateStr, ordinal } from '../../../lib/dates';

export const runtime = 'nodejs';
export const dynamic = 'force-dynamic';
export const maxDuration = 30;

// One tick: scheduled messages, reminders, honest offline status.
// Called by Supabase pg_cron every 5 minutes (database/v6_cron.sql) and by the
// once-a-day Vercel cron as a catch-up (Hobby plan crons run at most daily).
// Every side effect is idempotent, so overlapping callers never duplicate.
function authorized(request) {
  const secret = process.env.CRON_SECRET;
  if (!secret || secret.length < 32) return false;
  const got = (request.headers.get('authorization') || '').replace(/^Bearer /, '');
  const h = s => createHash('sha256').update(s).digest();
  return timingSafeEqual(h(got), h(secret));
}

export async function GET(request) { return tick(request); }
export async function POST(request) { return tick(request); }

async function tick(request) {
  if (!authorized(request)) return json({ error: 'Unauthorized.' }, 401);
  const admin = adminClient();
  const report = { scheduled: 0, skippedLate: 0, reminders: 0, offline: 0 };

  // 1. Scheduled messages (claimed atomically; late runs are skipped, not sent late).
  try {
    const { data: due } = await admin.rpc('panda_claim_due_schedules', { p_limit: 20 });
    for (const s of due || []) {
      if (s.late) { report.skippedLate++; continue; }
      const recipient = partnerOf(s.sender_device);
      if (payloadProto(s.payload) > await deviceProtocol(admin, recipient)) continue;
      const device = await destination(admin, recipient);
      const queued = device.queue_enabled === true;
      const msg = {
        sender_device: s.sender_device, recipient_device: recipient, payload: s.payload, source: 'schedule',
        delivery_mode: queued ? 'queued' : 'legacy', schedule_key: `sched:${s.id}:${new Date(s.due_at).toISOString()}`,
      };
      const { data: row, error } = await admin.from('messages').insert(msg).select('id').single();
      if (error) continue; // 23505 → this occurrence was already sent
      report.scheduled++;
      await publish(device.mqtt_topic, queued ? 'QUEUE' : s.payload);
      await notifyNewMessage(admin, { ...msg, id: row.id });
    }
  } catch (e) { report.scheduleError = true; }

  // 2. Honest presence: anything without a heartbeat for 150 s is offline.
  try {
    const { data } = await admin.from('device_status').update({ is_online: false, updated_at: new Date().toISOString() })
      .eq('is_online', true).lt('last_seen', new Date(Date.now() - 150_000).toISOString()).select('device_id');
    report.offline = data?.length || 0;
  } catch {}

  // 3. Reminders (couple timezone). Each has a unique dedupe key per occurrence.
  try { report.reminders = await reminders(admin); } catch { report.reminderError = true; }

  // 4. Housekeeping.
  try { await admin.from('notification_log').delete().lt('created_at', new Date(Date.now() - 400 * 864e5).toISOString()); } catch {}

  return json({ ok: true, ...report });
}

async function reminders(admin) {
  const { data: c } = await admin.from('couple_profile').select('*').eq('id', 1).maybeSingle();
  const { data: profiles } = await admin.from('profiles').select('device_id,display_name');
  const name = d => profiles?.find(p => p.device_id === d)?.display_name || DEVICES[d].owner;
  const tz = c?.timezone || 'Asia/Dhaka';
  const { date: today, hour } = nowIn(tz);
  const both = Object.keys(DEVICES);
  let n = 0;
  const send = async (devices, kind, key, note) => {
    for (const d of devices) n += (await notifyOwner(admin, d, kind, { url: '/space', tag: key.slice(0, 32), ...note }, { dedupeKey: `${key}:${d}` })) ? 1 : 0;
  };

  if (hour >= 9) {
    // Birthdays: partner gets a heads-up the day before; both on the day.
    for (const [dev, col] of [['PANDA_01', 'pink_birthday'], ['PANDA_02', 'blue_birthday']]) {
      if (!isDateStr(c?.[col])) continue;
      const nx = nextYearly(c[col], today);
      if (nx?.days === 1) await send([partnerOf(dev)], 'birthday', `bday-eve:${dev}:${nx.date}`, { title: `Tomorrow is ${name(dev)}'s birthday 🎂`, body: 'A little surprise on their Panda at midnight?' });
      if (nx?.days === 0) {
        await send([dev], 'birthday', `bday:${dev}:${nx.date}`, { title: `Happy birthday, ${name(dev)}! 🎂`, body: `${name(partnerOf(dev))} and your Panda are celebrating you today.` });
        await send([partnerOf(dev)], 'birthday', `bday:${dev}:${nx.date}`, { title: `It's ${name(dev)}'s birthday today 🎉`, body: 'Send something sweet to their Panda.' });
      }
    }
    // Anniversary: 7 days, 1 day, and the day itself.
    const anniv = isDateStr(c?.anniversary) ? c.anniversary : isDateStr(c?.relationship_start) ? c.relationship_start : null;
    if (anniv) {
      const nx = nextYearly(anniv, today);
      if (nx && nx.years > 0 && [7, 1, 0].includes(nx.days)) {
        const title = nx.days === 0 ? `Happy ${ordinal(nx.years)} anniversary 💞` : nx.days === 1 ? 'Your anniversary is tomorrow 💗' : 'One week until your anniversary 💗';
        await send(both, 'anniversary', `anniv:${nx.date}:${nx.days}`, { title, body: nx.days === 0 ? `${nx.years} ${nx.years === 1 ? 'year' : 'years'} together today.` : `${ordinal(nx.years)} anniversary on ${nx.date}.` });
      }
    }
    // Special dates on the day.
    const { data: specials } = await admin.from('special_dates').select('id,title,date,yearly,emoji');
    for (const s of specials || []) {
      const hit = s.yearly ? nextYearly(s.date, today)?.days === 0 : s.date === today;
      if (hit) await send(both, 'special', `special:${s.id}:${today}`, { title: `${s.emoji || '✨'} ${s.title}`, body: 'Today is a special day for you two.' });
    }
  }
  // Hydration every two hours 10:00–20:00 (needs the 5-minute pg_cron tick).
  if (hour >= 10 && hour <= 20 && hour % 2 === 0)
    await send(both, 'hydration', `water:${today}:${hour}`, { title: 'Drink some water 💧', body: 'Your Panda says: a glass of water, please.', url: '/' });
  // Evening check-in at 21:00.
  if (hour === 21)
    for (const d of both) await send([d], 'checkin', `checkin:${today}`, { title: 'How was your day? 🌙', body: `Send ${name(partnerOf(d))} a little something before bed.`, url: '/expressions' });
  return n;
}
