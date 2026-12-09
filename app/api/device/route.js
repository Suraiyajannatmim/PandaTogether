import { adminClient, deviceAuth, destination, partner, valid, isUuid, publish, json, rateLimited, deviceProtocol } from '../../../lib/server-panda';
import { payloadProto } from '../../../lib/expressions';
import { firmwareSettings } from '../../../lib/device-settings';
import { notifyNewMessage, notifySeen, notifyReconnect } from '../../../lib/notify';

export const runtime = 'nodejs';
export const dynamic = 'force-dynamic';
export const maxDuration = 20;

// Protocol 6 is a strict superset of V5: V5 firmware sends {"action":"poll"} and
// receives exactly the fields it always did.
export async function GET() { return json({ service: 'PandaTogether device API', version: 6, compatible: [5, 6] }); }

const ACTIONS = ['poll', 'delivered', 'read', 'send', 'config'];
const clampInt = (v, lo, hi) => (Number.isFinite(v) ? Math.max(lo, Math.min(hi, Math.trunc(v))) : null);
const cleanStr = (v, max) => (typeof v === 'string' ? v.replace(/[^\x20-\x7E]/g, '').slice(0, max) : null);

export async function POST(request) {
  const { id, status } = deviceAuth(request);
  if (!id) return json({ error: status === 503 ? 'Device service configuration unavailable.' : 'Device authentication failed.' }, status);
  const len = Number(request.headers.get('content-length') || 0);
  if (len > 4096) return json({ error: 'Request too large.' }, 413);
  let body;
  try { body = await request.json(); } catch { return json({ error: 'Invalid JSON.' }, 400); }
  if (!body || !ACTIONS.includes(body.action)) return json({ error: 'Invalid action.' }, 400);
  if (['delivered', 'read', 'send'].includes(body.action) && !isUuid(body.id)) return json({ error: 'Invalid message ID.' }, 400);
  try {
    const db = adminClient();
    const self = await destination(db, id);

    if (body.action === 'poll') {
      await heartbeat(db, id, body.diag);
      if (!self.queue_enabled) return json({ enabled: false, message: null, pending: 0, ...(await extras(db, id)) });
      const limit = clampInt(body.limit, 1, 5) || 1;
      // Delivered-but-unread messages stay in the queue across reboots.
      const { data, error, count } = await db.from('messages').select('id,payload,created_at,delivered_at', { count: 'exact' })
        .eq('recipient_device', id).eq('delivery_mode', 'queued').is('read_at', null)
        .order('created_at', { ascending: true }).order('id', { ascending: true }).limit(limit);
      if (error) throw Error('Queue unavailable');
      const out = { enabled: true, message: data?.[0] || null, pending: count || 0, ...(await extras(db, id)) };
      if (limit > 1) out.messages = data || [];
      return json(out);
    }

    if (body.action === 'config') return json({ ok: true, ...(await configFor(db, id)) });

    if (!self.queue_enabled) return json({ error: 'Queue not enabled for this device.' }, 409);

    if (body.action === 'send') {
      if (!valid(body.payload)) return json({ error: 'Unsupported payload.' }, 400);
      const target = partner(id);
      // Idempotent retry first: a resend of a stored ID must never count against limits.
      const { data: prior } = await db.from('messages').select('id,sender_device,recipient_device,payload,delivery_mode').eq('id', body.id).maybeSingle();
      if (prior) {
        if (prior.sender_device !== id || prior.recipient_device !== target || prior.payload !== body.payload) return json({ error: 'Message ID conflict.' }, 409);
        return json({ ok: true, id: prior.id, queued: prior.delivery_mode === 'queued', duplicate: true });
      }
      if (payloadProto(body.payload) > await deviceProtocol(db, target)) return json({ error: 'Partner Panda needs the v6 firmware for this expression.', code: 'partner_outdated' }, 422);
      if (await rateLimited(db, id)) return json({ error: 'Too many messages. Wait a moment.', code: 'rate_limited' }, 429, { 'Retry-After': '30' });
      const device = await destination(db, target);
      const queued = device.queue_enabled === true;
      const record = { id: body.id, sender_device: id, recipient_device: target, payload: body.payload, delivery_mode: queued ? 'queued' : 'legacy', source: 'device' };
      const { data: inserted, error } = await db.from('messages').insert(record).select('id').single();
      if (error) {
        if (error.code !== '23505') throw Error('Save failed');
        return json({ ok: true, id: body.id, queued, duplicate: true }); // lost a race with our own retry
      }
      const brokerAccepted = await publish(device.mqtt_topic, queued ? 'QUEUE' : body.payload);
      await notifyNewMessage(db, record);
      return json({ ok: true, id: inserted.id, queued, brokerAccepted });
    }

    // Acknowledgments can affect only this authenticated device's queued inbox.
    const { data: message, error: lookupError } = await db.from('messages').select('id,sender_device,recipient_device,payload,delivered_at,read_at')
      .eq('id', body.id).eq('recipient_device', id).eq('delivery_mode', 'queued').maybeSingle();
    if (lookupError) throw Error('Lookup failed');
    if (!message) return json({ error: 'Message not found.' }, 404);
    const now = new Date().toISOString();
    if (!message.delivered_at) {
      const { error } = await db.from('messages').update({ delivered_at: now }).eq('id', message.id)
        .eq('recipient_device', id).eq('delivery_mode', 'queued').is('delivered_at', null);
      if (error) throw Error('Delivery acknowledgment failed');
    }
    if (body.action === 'delivered') return json({ ok: true, id: message.id });
    if (message.read_at) return json({ ok: true, id: message.id, duplicate: true });
    const { data: updated, error } = await db.from('messages').update({ read_at: now }).eq('id', message.id)
      .eq('recipient_device', id).eq('delivery_mode', 'queued').is('read_at', null).select('id').maybeSingle();
    if (error) throw Error('Read acknowledgment failed');
    if (updated) {
      try {
        const sender = await destination(db, message.sender_device);
        if (sender.queue_enabled) await publish(sender.mqtt_topic, 'SEEN:' + message.id);
      } catch { /* Database acknowledgment is already durable. */ }
      await notifySeen(db, message);
    }
    return json({ ok: true, id: message.id, duplicate: !updated });
  } catch {
    return json({ error: 'Device service unavailable. Retry later.' }, 503);
  }
}

// Heartbeat + diagnostics. Unknown/missing fields (V5 firmware) are ignored.
async function heartbeat(db, id, diag) {
  const now = new Date();
  const { data: prev } = await db.from('device_status').select('*').eq('device_id', id).maybeSingle();
  const row = { is_online: true, last_seen: now.toISOString(), updated_at: now.toISOString() };
  if (diag && typeof diag === 'object' && prev && 'protocol' in prev) {
    const board = cleanStr(diag.board, 16);
    Object.assign(row, {
      firmware: cleanStr(diag.fw, 24),
      protocol: clampInt(diag.proto, 5, 99) || 5,
      rssi: clampInt(diag.rssi, -127, 0),
      free_heap: clampInt(diag.heap, 0, 16_000_000),
      uptime_s: clampInt(diag.up, 0, 2_000_000_000),
      outbox: clampInt(diag.outbox, 0, 999),
      pending_acks: clampInt(diag.acks, 0, 999),
      mqtt_connected: diag.mqtt === true,
    });
    if (board) {
      // Two different boards authenticating as the same Panda within 3 minutes
      // is the duplicated-firmware failure that caused the green/yellow flapping.
      const recent = prev.last_seen && now - new Date(prev.last_seen) < 180_000;
      if (prev.board_id && prev.board_id !== board && recent) {
        row.identity_conflict_at = now.toISOString();
        console.warn('[device] identity conflict on ' + id);
      }
      row.board_id = board;
    }
  }
  const wasOfflineMin = prev?.last_seen ? (now - new Date(prev.last_seen)) / 60000 : 0;
  if (wasOfflineMin >= 10 && prev && 'last_online_at' in prev) row.last_online_at = now.toISOString();
  const { error } = await db.from('device_status').update(row).eq('device_id', id);
  if (error) {
    // Pre-v6 schema: fall back to the V5 heartbeat columns only.
    const { error: e2 } = await db.from('device_status').update({ is_online: true, last_seen: row.last_seen, updated_at: row.updated_at }).eq('device_id', id);
    if (e2) throw Error('Heartbeat failed');
  }
  if (wasOfflineMin >= 10) await notifyReconnect(db, id, Math.round(wasOfflineMin));
}

// Small additions to the poll response for v6 firmware. Safe if tables are missing.
async function extras(db, id) {
  const out = { time: Math.floor(Date.now() / 1000) };
  try {
    const [{ data: s }, { data: c }] = await Promise.all([
      db.from('device_settings').select('rev').eq('device_id', id).maybeSingle(),
      db.from('couple_profile').select('rev').eq('id', 1).maybeSingle(),
    ]);
    if (s && c) out.cfg = `${s.rev}.${c.rev}`;
  } catch { /* pre-v6 schema */ }
  return out;
}

async function configFor(db, id) {
  const [{ data: s }, { data: c }] = await Promise.all([
    db.from('device_settings').select('settings,rev').eq('device_id', id).maybeSingle(),
    db.from('couple_profile').select('relationship_start,anniversary,rev').eq('id', 1).maybeSingle(),
  ]);
  return {
    cfg: `${s?.rev ?? 0}.${c?.rev ?? 0}`,
    settings: firmwareSettings({ ...(s?.settings || {}) }),
    couple: { start: c?.relationship_start || '', anniv: c?.anniversary || c?.relationship_start || '' },
  };
}
