// Prints fresh random secrets for a rotation. Nothing is written to disk.
// Usage: node scripts/generate-secrets.mjs
import { randomBytes, createECDH } from 'node:crypto';
const token = () => randomBytes(32).toString('base64url');          // 43 chars
const ecdh = createECDH('prime256v1'); ecdh.generateKeys();
const lines = [
  ['PINK_DEVICE_TOKEN (Vercel + PinkPanda/secrets.h DEVICE_TOKEN)', token()],
  ['BLUE_DEVICE_TOKEN (Vercel + BluePanda/secrets.h DEVICE_TOKEN)', token()],
  ['MQTT password for panda_mim (EMQX + PinkPanda/secrets.h)', token().slice(0, 24)],
  ['MQTT password for panda_ashraful (EMQX + BluePanda/secrets.h)', token().slice(0, 24)],
  ['MQTT password for the web publisher (EMQX + Vercel MQTT_PASSWORD)', token().slice(0, 24)],
  ['Setup hotspot password, Pink (PinkPanda/secrets.h)', randomBytes(6).toString('hex')],
  ['Setup hotspot password, Blue (BluePanda/secrets.h)', randomBytes(6).toString('hex')],
  ['CRON_SECRET (Vercel + Supabase vault)', token()],
  ['VAPID_PUBLIC_KEY and NEXT_PUBLIC_VAPID_PUBLIC_KEY (Vercel)', ecdh.getPublicKey().toString('base64url')],
  ['VAPID_PRIVATE_KEY (Vercel, server only)', ecdh.getPrivateKey().toString('base64url')],
];
console.log('Fresh secrets. Store them in a password manager; do not commit or paste them in chats.\n');
for (const [k, v] of lines) console.log(`${k}\n  ${v}\n`);
