// Minimal, dependency-free Web Push (RFC 8030) with aes128gcm payload
// encryption (RFC 8188 / RFC 8291) and VAPID authentication (RFC 8292).
// Works on Vercel's Node.js runtime without adding packages.
import { createECDH, createHmac, createCipheriv, randomBytes, createPrivateKey, sign } from 'node:crypto';

export const b64u = {
  enc: buf => Buffer.from(buf).toString('base64url'),
  dec: str => Buffer.from(String(str), 'base64url'),
};

const hmac = (key, data) => createHmac('sha256', key).update(data).digest();
// HKDF with a single output block (all our outputs are <= 32 bytes).
const hkdf = (salt, ikm, info, len) => hmac(hmac(salt, ikm), Buffer.concat([info, Buffer.from([1])])).subarray(0, len);

/**
 * Encrypts `plaintext` for a PushSubscription's keys (p256dh, auth).
 * Optional `asKeys` / `salt` exist only for deterministic tests.
 */
export function encryptPayload(plaintext, p256dh, authSecret, { asKeys, salt } = {}) {
  const uaPublic = b64u.dec(p256dh);
  const auth = b64u.dec(authSecret);
  if (uaPublic.length !== 65 || uaPublic[0] !== 4) throw Error('Invalid p256dh key');
  if (auth.length !== 16) throw Error('Invalid auth secret');
  const ecdh = createECDH('prime256v1');
  if (asKeys) ecdh.setPrivateKey(asKeys.privateKey); else ecdh.generateKeys();
  const asPublic = ecdh.getPublicKey();
  const shared = ecdh.computeSecret(uaPublic);
  salt = salt || randomBytes(16);

  const keyInfo = Buffer.concat([Buffer.from('WebPush: info\0'), uaPublic, asPublic]);
  const ikm = hkdf(auth, shared, keyInfo, 32);
  const cek = hkdf(salt, ikm, Buffer.from('Content-Encoding: aes128gcm\0'), 16);
  const nonce = hkdf(salt, ikm, Buffer.from('Content-Encoding: nonce\0'), 12);

  const data = Buffer.concat([Buffer.from(plaintext), Buffer.from([2])]); // single, final record
  const rs = 4096;
  if (data.length + 16 > rs) throw Error('Payload too large');
  const cipher = createCipheriv('aes-128-gcm', cek, nonce);
  const body = Buffer.concat([cipher.update(data), cipher.final(), cipher.getAuthTag()]);
  const header = Buffer.alloc(21);
  salt.copy(header, 0);
  header.writeUInt32BE(rs, 16);
  header.writeUInt8(asPublic.length, 20);
  return Buffer.concat([header, asPublic, body]);
}

/** ES256 JWT for VAPID. publicKey/privateKey are base64url raw keys (65 / 32 bytes). */
export function vapidAuthorization(endpoint, { publicKey, privateKey, subject }) {
  const pub = b64u.dec(publicKey);
  const d = b64u.dec(privateKey);
  if (pub.length !== 65 || d.length !== 32) throw Error('Invalid VAPID keys');
  const jwk = { kty: 'EC', crv: 'P-256', x: b64u.enc(pub.subarray(1, 33)), y: b64u.enc(pub.subarray(33, 65)), d: b64u.enc(d) };
  const key = createPrivateKey({ key: jwk, format: 'jwk' });
  const aud = new URL(endpoint).origin;
  const header = b64u.enc(JSON.stringify({ typ: 'JWT', alg: 'ES256' }));
  const claims = b64u.enc(JSON.stringify({ aud, exp: Math.floor(Date.now() / 1000) + 12 * 3600, sub: subject }));
  const sig = sign('sha256', Buffer.from(header + '.' + claims), { key, dsaEncoding: 'ieee-p1363' });
  return `vapid t=${header}.${claims}.${b64u.enc(sig)}, k=${publicKey}`;
}

export function vapidConfig() {
  const publicKey = process.env.VAPID_PUBLIC_KEY || process.env.NEXT_PUBLIC_VAPID_PUBLIC_KEY;
  const privateKey = process.env.VAPID_PRIVATE_KEY;
  const subject = process.env.VAPID_SUBJECT || 'mailto:admin@example.com';
  return publicKey && privateKey ? { publicKey, privateKey, subject } : null;
}

/**
 * Sends one notification. Returns { ok, status, gone } where gone=true means the
 * subscription is permanently invalid (404/410) and should be deleted.
 */
export async function sendWebPush(sub, payload, { ttl = 3600, urgency = 'normal', topic } = {}) {
  const vapid = vapidConfig();
  if (!vapid) return { ok: false, status: 0, gone: false };
  const body = encryptPayload(JSON.stringify(payload), sub.p256dh, sub.auth);
  const headers = {
    'Content-Encoding': 'aes128gcm',
    'Content-Type': 'application/octet-stream',
    TTL: String(ttl),
    Urgency: urgency,
    Authorization: vapidAuthorization(sub.endpoint, vapid),
  };
  if (topic) headers.Topic = topic.replace(/[^A-Za-z0-9_-]/g, '').slice(0, 32);
  const ctl = new AbortController();
  const timer = setTimeout(() => ctl.abort(), 6000);
  try {
    const res = await fetch(sub.endpoint, { method: 'POST', headers, body, signal: ctl.signal });
    return { ok: res.status >= 200 && res.status < 300, status: res.status, gone: res.status === 404 || res.status === 410 };
  } catch {
    return { ok: false, status: 0, gone: false };
  } finally {
    clearTimeout(timer);
  }
}
