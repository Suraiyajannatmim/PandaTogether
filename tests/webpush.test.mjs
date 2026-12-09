// Verifies lib/webpush.js against the RFC 8291 Appendix A test vector and,
// when available, the reference http_ece implementation (ECE_PATH env var).
import assert from 'node:assert/strict';
import { createECDH, createPublicKey, verify, generateKeyPairSync } from 'node:crypto';
import { encryptPayload, vapidAuthorization, b64u } from '../lib/webpush.js';

// RFC 8291 Appendix A
const plaintext = 'When I grow up, I want to be a watermelon';
const asPrivate = b64u.dec('yfWPiYE-n46HLnH0KqZOF1fJJU3MYrct3AELtAQ-oRw');
const uaPublic = 'BCVxsr7N_eNgVRqvHtD0zTZsEc6-VV-JvLexhqUzORcxaOzi6-AYWXvTBHm4bjyPjs7Vd8pZGH6SRpkNtoIAiw4';
const auth = 'BTBZMqHH6r4Tts7J_aSIgg';
const salt = b64u.dec('DGv6ra1nlYgDCS1FRnbzlw');
const expected = 'DGv6ra1nlYgDCS1FRnbzlwAAEABBBP4z9KsN6nGRTbVYI_c7VJSPQTBtkgcy27mlmlMoZIIgDll6e3vCYLocInmYWAmS6TlzAC8wEqKK6PBru3jl7A_yl95bQpu6cVPTpK4Mqgkf1CXztLVBSt2Ks3oZwbuwXPXLWyouBWLVWGNWQexSgSxsj_Qulcy4a-fN';
const out = encryptPayload(plaintext, uaPublic, auth, { asKeys: { privateKey: asPrivate }, salt });
assert.equal(b64u.enc(out), expected, 'RFC 8291 Appendix A ciphertext');
console.log('ok - RFC 8291 test vector matches byte-for-byte');

// Round trip with the reference decrypter, if provided.
if (process.env.ECE_PATH) {
  const ece = await import(process.env.ECE_PATH);
  const ua = createECDH('prime256v1'); ua.generateKeys();
  const authSecret = Buffer.from('0123456789abcdef');
  const msg = JSON.stringify({ title: 'Mim sent a hug', body: '🫂 Big hug' });
  const enc = encryptPayload(msg, b64u.enc(ua.getPublicKey()), b64u.enc(authSecret));
  const dec = ece.decrypt(enc, { version: 'aes128gcm', privateKey: ua, authSecret });
  assert.equal(dec.toString(), msg);
  console.log('ok - reference http_ece decrypts our payload');
}

// VAPID JWT verifies with the public key.
const kp = generateKeyPairSync('ec', { namedCurve: 'P-256' });
const jwk = kp.privateKey.export({ format: 'jwk' });
const pub = Buffer.concat([Buffer.from([4]), b64u.dec(jwk.x), b64u.dec(jwk.y)]);
const header = vapidAuthorization('https://fcm.googleapis.com/fcm/send/abc', { publicKey: b64u.enc(pub), privateKey: jwk.d, subject: 'mailto:x@y.z' });
const m = /^vapid t=([^.]+)\.([^.]+)\.([^,]+), k=(.+)$/.exec(header);
assert.ok(m, 'header shape');
const claims = JSON.parse(b64u.dec(m[2]).toString());
assert.equal(claims.aud, 'https://fcm.googleapis.com');
assert.ok(verify('sha256', Buffer.from(m[1] + '.' + m[2]), { key: kp.publicKey, dsaEncoding: 'ieee-p1363' }, b64u.dec(m[3])));
console.log('ok - VAPID ES256 JWT signature verifies');
