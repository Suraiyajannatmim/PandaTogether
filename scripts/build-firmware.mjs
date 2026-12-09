// Generates firmware/PinkPanda/PinkPanda.ino and firmware/BluePanda/BluePanda.ino
// from the single template, so both Pandas always run identical logic and differ
// only in identity. Usage: node scripts/build-firmware.mjs [--check]
import { readFileSync, writeFileSync, existsSync } from 'node:fs';

const root = new URL('../', import.meta.url);
const template = readFileSync(new URL('firmware/template/panda_firmware.ino.in', root), 'utf8');
// Arduino's sketch preprocessor can mistake inline struct methods for free
// functions. Emit the gesture engine as a header, as the host tests do.
const gestureBlock = /\/\/ BEGIN GESTURE\n([^\n]*\n)([\s\S]*?)\/\/ END GESTURE/;
const gestureSource = template.match(gestureBlock)[2];
const sketchTemplate = template.replace(gestureBlock, '#include "GestureEngine.h"');

const devices = {
  PinkPanda: {
    title: "PINK PANDA (Mim's Panda)",
    DEVICE_ID: 'PANDA_01', PANDA_OWNER: 'Mim', PANDA_PARTNER: 'Ashraful', PANDA_TITLE: "MIM'S PANDA",
    PANDA_INBOX: 'pandatogether/pink/inbox', PANDA_OUTBOX: 'pandatogether/blue/inbox',
    PANDA_SETUP_AP: 'PinkPanda-Setup', PANDA_MQTT_USER: 'panda_mim', PANDA_V5_NVS: 'panda-v5',
    PANDA_HOSTNAME: 'pink-panda', PANDA_CHEEK: '0xFBB6', PANDA_HEART: '0xFA8A',
  },
  BluePanda: {
    title: "BLUE PANDA (Ashraful's Panda)",
    DEVICE_ID: 'PANDA_02', PANDA_OWNER: 'Ashraful', PANDA_PARTNER: 'Mim', PANDA_TITLE: "ASHRAFUL'S PANDA",
    PANDA_INBOX: 'pandatogether/blue/inbox', PANDA_OUTBOX: 'pandatogether/pink/inbox',
    PANDA_SETUP_AP: 'BluePanda-Setup', PANDA_MQTT_USER: 'panda_ashraful', PANDA_V5_NVS: 'panda-blue',
    PANDA_HOSTNAME: 'blue-panda', PANDA_CHEEK: '0x663F', PANDA_HEART: '0x249F',
  },
};

const check = process.argv.includes('--check');
let stale = false;
for (const [folder, d] of Object.entries(devices)) {
  const lines = Object.entries(d).filter(([k]) => k !== 'title').map(([k, v]) =>
    `#define ${k.padEnd(16)} ${/^0x/.test(v) ? v : JSON.stringify(v)}`);
  const out = sketchTemplate.replace('@@TITLE_COMMENT@@', d.title).replace('@@IDENTITY@@', lines.join('\n'));
  for (const [name, content] of [
    [`${folder}.ino`, out],
    ['GestureEngine.h', '#pragma once\n#include <stdint.h>\n' + gestureSource],
  ]) {
    const path = `firmware/${folder}/${name}`;
    const file = new URL(path, root);
    const current = existsSync(file) ? readFileSync(file, 'utf8') : '';
    if (current !== content) {
      stale = true;
      if (!check) { writeFileSync(file, content); console.log('wrote', path); }
    }
  }
  const ex = new URL(`firmware/${folder}/secrets.example.h`, root);
  const exText = `// ${d.title} — private configuration TEMPLATE (placeholders only).
// 1. Copy this file to secrets.h in this same folder.
// 2. Fill in THIS Panda's own values. secrets.h is git-ignored; never commit it.
// 3. The sketch refuses to compile if SECRETS_DEVICE_ID does not match the sketch.
#pragma once

#define SECRETS_DEVICE_ID   "${d.DEVICE_ID}"   // do not change

// Must equal ${d.DEVICE_ID === 'PANDA_01' ? 'PINK' : 'BLUE'}_DEVICE_TOKEN (or ..._TOKEN_NEXT during rotation) in Vercel.
// 32+ random characters, different from the other Panda. node scripts/generate-secrets.mjs
#define DEVICE_TOKEN        "replace-with-this-pandas-device-token"

// EMQX Cloud: host from the deployment overview; password of user "${d.PANDA_MQTT_USER}".
#define MQTT_HOST           "your-deployment.ala.asia-southeast1.emqxsl.com"
#define MQTT_PASSWORD       "replace-with-mqtt-password"

// Password for the "${d.PANDA_SETUP_AP}" setup hotspot (8+ characters, or "" for an open hotspot).
#define SETUP_AP_PASSWORD   "replace-me-8+chars"

// Optional overrides:
// #define API_URL "https://your-app.vercel.app/api/device"
// #define PANDA_SPI_HZ 20000000   // if the screen shows noise at 40 MHz
`;
  if (!check) writeFileSync(ex, exText);
}
if (check && stale) { console.error('Firmware sketches are out of date: run npm run firmware'); process.exit(1); }
if (check) console.log('ok - both sketches match the template');
