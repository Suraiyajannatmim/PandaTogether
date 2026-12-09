import 'server-only';
import { sendWebPush, vapidConfig } from './webpush.js';
import { payloadEmoji, payloadLabel, DEVICES } from './expressions.js';

// Notification kinds map 1:1 to toggles in profiles.notify.
export const NOTIFY_KINDS = ['message', 'seen', 'reconnect', 'birthday', 'anniversary', 'special', 'hydration', 'checkin'];
const DEFAULT_ON = new Set(['message', 'seen', 'reconnect', 'birthday', 'anniversary', 'special']);

/**
 * Pushes to every subscription of the user who owns `deviceId`, if that user
 * enabled `kind`. With `dedupeKey`, a notification is sent at most once ever
 * (notification_log primary key), which keeps retried cron ticks quiet.
 * Never throws: notifications are best effort.
 */
export async function notifyOwner(admin, deviceId, kind, note, { dedupeKey, urgency } = {}) {
  try {
    if (!vapidConfig()) return 0;
    const { data: owner } = await admin.from('profiles').select('id,notify').eq('device_id', deviceId).maybeSingle();
    if (!owner) return 0;
    const prefs = owner.notify || {};
    const enabled = kind in prefs ? prefs[kind] === true : DEFAULT_ON.has(kind);
    if (!enabled) return 0;
    if (dedupeKey) {
      const { error } = await admin.from('notification_log').insert({ key: dedupeKey });
      if (error) return 0; // already sent (unique violation) or log unavailable
    }
    const { data: subs } = await admin.from('push_subscriptions').select('id,endpoint,p256dh,auth,fail_count').eq('user_id', owner.id);
    let sent = 0;
    await Promise.all((subs || []).map(async s => {
      const r = await sendWebPush(s, { ...note, kind }, { urgency: urgency || 'normal', topic: note.tag });
      if (r.ok) {
        sent++;
        await admin.from('push_subscriptions').update({ last_ok_at: new Date().toISOString(), fail_count: 0 }).eq('id', s.id);
      } else if (r.gone || s.fail_count >= 9) {
        await admin.from('push_subscriptions').delete().eq('id', s.id);
      } else {
        await admin.from('push_subscriptions').update({ fail_count: s.fail_count + 1 }).eq('id', s.id);
      }
    }));
    return sent;
  } catch {
    return 0;
  }
}

async function ownerName(admin, deviceId) {
  const { data } = await admin.from('profiles').select('display_name').eq('device_id', deviceId).maybeSingle();
  return data?.display_name || DEVICES[deviceId]?.owner || 'Your partner';
}

export async function notifyNewMessage(admin, { id, sender_device, recipient_device, payload }) {
  const from = await ownerName(admin, sender_device);
  const emoji = payloadEmoji(payload);
  return notifyOwner(admin, recipient_device, 'message', {
    title: `${from} ${emoji ? emoji : '💌'}`,
    body: payloadLabel(payload),
    tag: 'msg-' + id.slice(0, 8),
    url: '/messages',
  }, { urgency: 'high' });
}

export async function notifySeen(admin, { id, sender_device, recipient_device, payload }) {
  const by = await ownerName(admin, recipient_device);
  return notifyOwner(admin, sender_device, 'seen', {
    title: `${by} saw your message`,
    body: `✓✓ ${payloadLabel(payload)}`,
    tag: 'seen-' + id.slice(0, 8),
    url: '/messages',
  }, { dedupeKey: 'seen:' + id });
}

export async function notifyReconnect(admin, deviceId, offlineMinutes) {
  const name = (await ownerName(admin, deviceId)) + "'s Panda";
  const note = {
    title: `${name} is back online`,
    body: offlineMinutes >= 120 ? `It was offline for about ${Math.round(offlineMinutes / 60)} hours.` : `It was offline for ${offlineMinutes} minutes.`,
    tag: 'online-' + deviceId,
    url: '/settings',
  };
  await Promise.all(Object.keys(DEVICES).map(d => notifyOwner(admin, d, 'reconnect', note)));
}
