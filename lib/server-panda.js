import 'server-only';
import { createClient } from '@supabase/supabase-js';
import mqtt from 'mqtt';
import { randomUUID, createHash, timingSafeEqual } from 'node:crypto';
import { validPayload, isDeviceId, partnerOf } from './expressions.js';

// ---------------------------------------------------------------------------
// Validation (V5 names kept for compatibility)
// ---------------------------------------------------------------------------
export const valid = validPayload;
export const isDevice = isDeviceId;
export const partner = partnerOf;
export const isUuid = id => typeof id === 'string' && /^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$/i.test(id);

export const json = (data, status = 200, extra = {}) =>
  Response.json(data, { status, headers: { 'Cache-Control': 'no-store', ...extra } });

// ---------------------------------------------------------------------------
// MQTT: short-lived, TLS-verified publish (MQTT is a wake-up hint, never the
// source of truth; the database is).
// ---------------------------------------------------------------------------
export function publish(topic, payload) {
  const { MQTT_HOST, MQTT_PORT = '8883', MQTT_USERNAME, MQTT_PASSWORD, MQTT_CA_PEM } = process.env;
  if (!MQTT_HOST || !MQTT_USERNAME || !MQTT_PASSWORD) return Promise.resolve(false);
  return new Promise(resolve => {
    let client, timer, done = false;
    function finish(ok) {
      if (done) return;
      done = true; clearTimeout(timer);
      if (client) client.end(true);
      resolve(ok);
    }
    try {
      client = mqtt.connect({
        protocol: 'mqtts', host: MQTT_HOST, port: Number(MQTT_PORT), username: MQTT_USERNAME, password: MQTT_PASSWORD,
        clientId: 'web-' + randomUUID(), clean: true, reconnectPeriod: 0, connectTimeout: 5000, rejectUnauthorized: true,
        ...(MQTT_CA_PEM ? { ca: MQTT_CA_PEM.replace(/\\n/g, '\n') } : {}),
      });
      timer = setTimeout(() => finish(false), 7000);
      client.on('error', () => finish(false));
      client.on('close', () => finish(false));
      client.once('connect', () => client.publish(topic, payload, { qos: 1, retain: false }, err => finish(!err)));
    } catch { finish(false); }
  });
}

// ---------------------------------------------------------------------------
// Supabase clients
// ---------------------------------------------------------------------------
const clientOpts = { auth: { persistSession: false, autoRefreshToken: false, detectSessionInUrl: false } };
export function adminClient() {
  const url = process.env.NEXT_PUBLIC_SUPABASE_URL;
  const key = process.env.SUPABASE_SECRET_KEY || process.env.SUPABASE_SERVICE_ROLE_KEY;
  if (!url || !key) throw Error('Missing server configuration');
  return createClient(url, key, clientOpts);
}

/**
 * Authenticates a signed-in app user from `Authorization: Bearer <access token>`.
 * Returns { error, status } or { user, profile, db } where db is RLS-scoped.
 */
export async function userContext(request) {
  const auth = request.headers.get('authorization') || '';
  if (!auth.startsWith('Bearer ') || auth.length > 4096) return { error: 'Sign in required.', status: 401 };
  const url = process.env.NEXT_PUBLIC_SUPABASE_URL, key = process.env.NEXT_PUBLIC_SUPABASE_PUBLISHABLE_KEY;
  if (!url || !key) return { error: 'Server configuration missing.', status: 503 };
  const token = auth.slice(7);
  const db = createClient(url, key, { ...clientOpts, global: { headers: { Authorization: 'Bearer ' + token } } });
  const { data: { user } = {}, error } = await db.auth.getUser(token);
  if (error || !user) return { error: 'Sign in again.', status: 401 };
  const { data: profile, error: pErr } = await db.from('profiles').select('*').eq('id', user.id).maybeSingle();
  if (pErr || !isDeviceId(profile?.device_id)) return { error: 'Account is not authorized.', status: 403 };
  return { user, profile, db };
}

// ---------------------------------------------------------------------------
// Device authentication
// Each Panda has its own token. During rotation a second token
// (PINK_DEVICE_TOKEN_NEXT / BLUE_DEVICE_TOKEN_NEXT) is also accepted, so a
// device can be reflashed without breaking the other one or itself.
// ---------------------------------------------------------------------------
const sha = s => createHash('sha256').update(s).digest();
function tokensFor(id) {
  const prefix = id === 'PANDA_01' ? 'PINK' : 'BLUE';
  return [process.env[prefix + '_DEVICE_TOKEN'], process.env[prefix + '_DEVICE_TOKEN_NEXT']].filter(Boolean);
}
export function deviceAuth(request) {
  const id = request.headers.get('x-device-id');
  if (!isDeviceId(id)) return { id: null, status: 401 };
  const mine = tokensFor(id);
  const theirs = new Set(tokensFor(partnerOf(id)));
  const name = id === 'PANDA_01' ? 'PINK_DEVICE_TOKEN' : 'BLUE_DEVICE_TOKEN';
  if (!mine.length || mine.some(t => t.length < 32) || mine.some(t => theirs.has(t))) {
    console.warn('[device-auth] Invalid configuration for ' + id + ': ' +
      (!mine.length ? name + ' missing' : mine.some(t => t.length < 32) ? name + ' shorter than 32 characters' : 'device tokens must differ'));
    return { id: null, status: 503 };
  }
  const header = request.headers.get('authorization') || '';
  if (!header.startsWith('Bearer ') || header.length > 1024) return { id: null, status: 401 };
  const presented = sha(header.slice(7));
  // Compare against every accepted token without short-circuiting.
  let ok = false, usedNext = false;
  mine.forEach((t, i) => { if (timingSafeEqual(presented, sha(t))) { ok = true; usedNext = i === 1; } });
  if (!ok) console.warn('[device-auth] Token mismatch for ' + id);
  return { id: ok ? id : null, status: ok ? 200 : 401, usedNext };
}

export async function destination(db, id) {
  const { data, error } = await db.from('devices').select('mqtt_topic,queue_enabled').eq('id', id).single();
  if (error || !data?.mqtt_topic) throw Error('Device configuration unavailable');
  return data;
}

// ---------------------------------------------------------------------------
// Rate limits (database-backed, so they hold across serverless instances)
// ---------------------------------------------------------------------------
export const LIMITS = { burst: [10, 6], minute: [60, 20], hour: [3600, 150] };
export async function rateLimited(admin, deviceId) {
  for (const [seconds, max] of Object.values(LIMITS)) {
    const { data, error } = await admin.rpc('panda_recent_sends', { p_device: deviceId, p_seconds: seconds });
    if (error) return false; // fail open on the limiter, never on auth
    if (data >= max) return true;
  }
  return false;
}

/** Minimum protocol the recipient device reports (5 until v6 firmware heartbeats). */
export async function deviceProtocol(admin, deviceId) {
  const { data } = await admin.from('device_status').select('protocol').eq('device_id', deviceId).maybeSingle();
  return data?.protocol || 5;
}
