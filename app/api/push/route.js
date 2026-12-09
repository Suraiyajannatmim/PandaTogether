import { adminClient, userContext, json } from '../../../lib/server-panda';
import { sendWebPush, vapidConfig } from '../../../lib/webpush';

export const runtime = 'nodejs';
export const maxDuration = 15;

const B64U = /^[A-Za-z0-9_-]+$/;
// Only real push services; refuses arbitrary URLs (no SSRF through push).
const PUSH_HOSTS = [/\.googleapis\.com$/, /\.push\.apple\.com$/, /\.mozilla\.com$/, /\.mozaws\.net$/, /\.notify\.windows\.com$/, /\.windows\.com$/];
function validSub(s) {
  try {
    const u = new URL(s?.endpoint);
    return u.protocol === 'https:' && PUSH_HOSTS.some(r => r.test(u.hostname)) && s.endpoint.length < 1024 &&
      B64U.test(s.keys?.p256dh || '') && B64U.test(s.keys?.auth || '');
  } catch { return false; }
}

// GET → public VAPID key + whether this server can send pushes.
export async function GET() {
  const v = vapidConfig();
  return json({ enabled: !!v, publicKey: v?.publicKey || null });
}

// POST { subscription, test? } → store (or refresh) this browser's subscription.
export async function POST(request) {
  const ctx = await userContext(request);
  if (ctx.error) return json({ error: ctx.error }, ctx.status);
  if (!vapidConfig()) return json({ error: 'Push is not configured on the server (VAPID keys missing).' }, 503);
  let body; try { body = await request.json(); } catch { return json({ error: 'Invalid request.' }, 400); }
  const s = body?.subscription;
  if (!validSub(s)) return json({ error: 'Invalid push subscription.' }, 400);
  try {
    const admin = adminClient();
    const { count } = await admin.from('push_subscriptions').select('id', { count: 'exact', head: true }).eq('user_id', ctx.user.id);
    if ((count || 0) >= 10) await admin.from('push_subscriptions').delete().eq('user_id', ctx.user.id).lt('created_at', new Date(Date.now() - 864e5).toISOString());
    const { error } = await admin.from('push_subscriptions').upsert({
      user_id: ctx.user.id, endpoint: s.endpoint, p256dh: s.keys.p256dh, auth: s.keys.auth,
      user_agent: (request.headers.get('user-agent') || '').slice(0, 200), fail_count: 0,
    }, { onConflict: 'endpoint' });
    if (error) throw error;
    if (body.test) {
      const r = await sendWebPush({ endpoint: s.endpoint, p256dh: s.keys.p256dh, auth: s.keys.auth },
        { title: 'PandaTogether 🐼', body: 'Notifications are on. You will hear from your Panda here.', tag: 'test', url: '/settings' });
      return json({ ok: true, delivered: r.ok, status: r.status });
    }
    return json({ ok: true });
  } catch {
    return json({ error: 'Could not save notification settings.' }, 503);
  }
}

// DELETE { endpoint } → unsubscribe this browser.
export async function DELETE(request) {
  const ctx = await userContext(request);
  if (ctx.error) return json({ error: ctx.error }, ctx.status);
  let body; try { body = await request.json(); } catch { return json({ error: 'Invalid request.' }, 400); }
  if (typeof body?.endpoint !== 'string') return json({ error: 'Invalid request.' }, 400);
  await adminClient().from('push_subscriptions').delete().eq('user_id', ctx.user.id).eq('endpoint', body.endpoint);
  return json({ ok: true });
}
