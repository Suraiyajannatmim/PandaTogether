import { adminClient, userContext, json } from '../../../lib/server-panda';
import { vapidConfig } from '../../../lib/webpush';

export const runtime = 'nodejs';
export const maxDuration = 10;

// Signed-in couple members only. Reports WHICH server settings are present,
// never their values, so misconfiguration (e.g. a 401 loop) is easy to spot.
export async function GET(request) {
  const ctx = await userContext(request);
  if (ctx.error) return json({ error: ctx.error }, ctx.status);
  const e = process.env;
  const tokenState = (a, b) => (!a ? 'missing' : a.length < 32 ? 'too short' : a === b ? 'same as other Panda' : 'ok');
  const out = {
    server: {
      supabaseServiceKey: !!(e.SUPABASE_SECRET_KEY || e.SUPABASE_SERVICE_ROLE_KEY),
      mqtt: !!(e.MQTT_HOST && e.MQTT_USERNAME && e.MQTT_PASSWORD),
      pinkToken: tokenState(e.PINK_DEVICE_TOKEN, e.BLUE_DEVICE_TOKEN),
      blueToken: tokenState(e.BLUE_DEVICE_TOKEN, e.PINK_DEVICE_TOKEN),
      rotationInProgress: !!(e.PINK_DEVICE_TOKEN_NEXT || e.BLUE_DEVICE_TOKEN_NEXT),
      push: !!vapidConfig(),
      cron: !!(e.CRON_SECRET && e.CRON_SECRET.length >= 32),
    },
  };
  try {
    const admin = adminClient();
    const [{ data: devices }, { data: status }, { data: pending }] = await Promise.all([
      admin.from('devices').select('id,queue_enabled'),
      admin.from('device_status').select('*'),
      admin.from('messages').select('recipient_device,delivered_at').eq('delivery_mode', 'queued').is('read_at', null),
    ]);
    out.devices = (devices || []).map(d => ({
      ...d,
      status: status?.find(s => s.device_id === d.id) || null,
      waiting: pending?.filter(p => p.recipient_device === d.id).length || 0,
      waitingUndelivered: pending?.filter(p => p.recipient_device === d.id && !p.delivered_at).length || 0,
    }));
    out.schema = status?.[0] && 'protocol' in status[0] ? 'v6' : 'v5';
  } catch { out.databaseError = true; }
  return json(out);
}
