import { adminClient, userContext, json, publish, destination } from '../../../lib/server-panda';
import { sanitizeSettings } from '../../../lib/device-settings';
import { isDeviceId, DEVICES } from '../../../lib/expressions';

export const runtime = 'nodejs';
export const maxDuration = 15;

// POST { device_id, settings } — either partner may configure either Panda.
// The Panda is woken with an MQTT "CONFIG" hint and pulls the new revision.
export async function POST(request) {
  const ctx = await userContext(request);
  if (ctx.error) return json({ error: ctx.error }, ctx.status);
  let body; try { body = await request.json(); } catch { return json({ error: 'Invalid request.' }, 400); }
  if (!isDeviceId(body?.device_id)) return json({ error: 'Unknown Panda.' }, 400);
  let settings;
  try { settings = sanitizeSettings(body.settings, DEVICES[body.device_id].color); }
  catch (e) { return json({ error: e.message }, 400); }
  try {
    const admin = adminClient();
    const { data: cur, error: readErr } = await admin.from('device_settings').select('rev').eq('device_id', body.device_id).maybeSingle();
    if (readErr) throw readErr;
    const rev = (cur?.rev || 0) + 1;
    const { error } = await admin.from('device_settings').upsert({
      device_id: body.device_id, settings, rev, updated_at: new Date().toISOString(), updated_by: ctx.user.id,
    });
    if (error) throw error;
    let woke = false;
    try { woke = await publish((await destination(admin, body.device_id)).mqtt_topic, 'CONFIG'); } catch {}
    return json({ ok: true, rev, settings, woke });
  } catch {
    return json({ error: 'Settings could not be saved. Has database/v6_upgrade.sql been applied?' }, 503);
  }
}
