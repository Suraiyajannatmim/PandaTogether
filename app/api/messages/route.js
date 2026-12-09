import { adminClient, valid, publish, destination, userContext, json, isUuid, rateLimited, deviceProtocol } from '../../../lib/server-panda';
import { payloadProto, partnerOf } from '../../../lib/expressions';
import { notifyNewMessage, notifySeen } from '../../../lib/notify';

export const runtime = 'nodejs';
export const maxDuration = 20;

// POST { payload, id? } — send a message. `id` (client-generated UUID) makes
// retries idempotent: resending the same id never creates a second message.
export async function POST(request) {
  const ctx = await userContext(request);
  if (ctx.error) return json({ error: ctx.error }, ctx.status);
  let body; try { body = await request.json(); } catch { return json({ error: 'Invalid request.' }, 400); }
  if (!valid(body?.payload)) return json({ error: 'Unsupported message.' }, 400);
  if (body.id !== undefined && !isUuid(body.id)) return json({ error: 'Invalid message ID.' }, 400);
  const sender = ctx.profile.device_id, recipient = partnerOf(sender);
  try {
    const admin = adminClient();
    if (body.id) {
      const { data: prior } = await admin.from('messages').select('id,sender_device,recipient_device,payload,delivery_mode').eq('id', body.id).maybeSingle();
      if (prior) {
        if (prior.sender_device !== sender || prior.payload !== body.payload) return json({ error: 'Message ID conflict.' }, 409);
        return json({ id: prior.id, queued: prior.delivery_mode === 'queued', duplicate: true });
      }
    }
    if (payloadProto(body.payload) > await deviceProtocol(admin, recipient))
      return json({ error: 'Your partner’s Panda needs the v6 firmware update to show this expression.', code: 'partner_outdated' }, 422);
    if (await rateLimited(admin, sender)) return json({ error: 'Slow down a little — too many messages in a short time.', code: 'rate_limited' }, 429, { 'Retry-After': '30' });

    const device = await destination(admin, recipient);
    const queued = device.queue_enabled === true;
    const message = { sender_device: sender, recipient_device: recipient, payload: body.payload, source: 'app', ...(body.id ? { id: body.id } : {}) };
    if (queued) message.delivery_mode = 'queued';
    else delete message.source; // column not granted to users; DB default is 'app'
    // Legacy recipients keep the original user-scoped insert path (RLS enforced).
    const writer = queued ? admin : ctx.db;
    let { data: row, error } = await writer.from('messages').insert(message).select('id').single();
    if (error?.code === '23505' && body.id) return json({ id: body.id, queued, duplicate: true });
    if (error && /source/.test(error.message || '')) { // pre-v6 schema
      delete message.source;
      ({ data: row, error } = await writer.from('messages').insert(message).select('id').single());
    }
    if (error || !row) return json({ error: 'Message could not be saved.' }, 500);
    const brokerAccepted = await publish(device.mqtt_topic, queued ? 'QUEUE' : body.payload);
    await notifyNewMessage(admin, { ...message, id: row.id });
    return json({ id: row.id, brokerAccepted, queued });
  } catch {
    return json({ error: 'Request interrupted. Your message may have been saved — check history before retrying.' }, 500);
  }
}

// PATCH { action: 'read', ids: [uuid] } — mark messages sent TO me as seen from
// the app (the Panda drops them on its next poll). Idempotent.
export async function PATCH(request) {
  const ctx = await userContext(request);
  if (ctx.error) return json({ error: ctx.error }, ctx.status);
  let body; try { body = await request.json(); } catch { return json({ error: 'Invalid request.' }, 400); }
  if (body?.action !== 'read' || !Array.isArray(body.ids) || !body.ids.length || body.ids.length > 50 || !body.ids.every(isUuid))
    return json({ error: 'Invalid request.' }, 400);
  const me = ctx.profile.device_id;
  try {
    const admin = adminClient();
    const now = new Date().toISOString();
    const { data: rows, error } = await admin.from('messages').select('id,sender_device,recipient_device,payload,delivered_at')
      .in('id', body.ids).eq('recipient_device', me).eq('delivery_mode', 'queued').is('read_at', null);
    if (error) throw error;
    const updatedIds = [];
    for (const m of rows || []) {
      const { data: u } = await admin.from('messages').update({ read_at: now, delivered_at: m.delivered_at || now })
        .eq('id', m.id).is('read_at', null).select('id').maybeSingle();
      if (u) updatedIds.push(m.id);
    }
    if (updatedIds.length) {
      const sender = await destination(admin, partnerOf(me));
      const myPanda = await destination(admin, me);
      // Tell the sender's Panda (seen) and wake my Panda so it drops them now.
      if (sender.queue_enabled) await publish(sender.mqtt_topic, 'SEEN:' + updatedIds[updatedIds.length - 1]);
      await publish(myPanda.mqtt_topic, 'QUEUE');
      await notifySeen(admin, rows.find(r => r.id === updatedIds[updatedIds.length - 1]));
    }
    return json({ ok: true, updated: updatedIds.length });
  } catch {
    return json({ error: 'Could not update messages. Try again.' }, 503);
  }
}
