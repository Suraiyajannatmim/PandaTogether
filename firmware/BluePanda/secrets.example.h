// BLUE PANDA (Ashraful's Panda) — private configuration TEMPLATE (placeholders only).
// 1. Copy this file to secrets.h in this same folder.
// 2. Fill in THIS Panda's own values. secrets.h is git-ignored; never commit it.
// 3. The sketch refuses to compile if SECRETS_DEVICE_ID does not match the sketch.
#pragma once

#define SECRETS_DEVICE_ID   "PANDA_02"   // do not change

// Must equal BLUE_DEVICE_TOKEN (or ..._TOKEN_NEXT during rotation) in Vercel.
// 32+ random characters, different from the other Panda. node scripts/generate-secrets.mjs
#define DEVICE_TOKEN        "replace-with-this-pandas-device-token"

// EMQX Cloud: host from the deployment overview; password of user "panda_ashraful".
#define MQTT_HOST           "your-deployment.ala.asia-southeast1.emqxsl.com"
#define MQTT_PASSWORD       "replace-with-mqtt-password"

// Password for the "BluePanda-Setup" setup hotspot (8+ characters, or "" for an open hotspot).
#define SETUP_AP_PASSWORD   "replace-me-8+chars"

// Optional overrides:
// #define API_URL "https://your-app.vercel.app/api/device"
// #define PANDA_SPI_HZ 20000000   // if the screen shows noise at 40 MHz
