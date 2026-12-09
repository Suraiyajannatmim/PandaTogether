# Test report — v6.0.0 (2026-12-09)

Results are grouped by how they were obtained. Nothing in group C has been tested yet.

## A. Automated tests (run in this repository)

| Test | Command | Result |
|---|---|---|
| Web Push encryption against the RFC 8291 Appendix A test vector | `node tests/webpush.test.mjs` | **Pass**, byte-for-byte |
| VAPID ES256 JWT signature verifies | same | **Pass** |
| Payload validation, settings sanitising, date math (leap years, Dhaka midnight) | `node tests/logic.test.mjs` | **Pass**, 8/8 |
| Gesture engine: taps, holds, 10 s Wi-Fi hold, bounce, lockout, acknowledge mode | `npm run test:gestures` | **Pass**, 20/20. Two tests initially caught a real bug: a quick double tap could acknowledge two messages. It was fixed. |
| Consistency: database, app and both sketches accept the same 20 types; unique IDs, topics, users, hotspots and MQTT client IDs; no secrets tracked; no version on the startup screen | `npm run check` | **Pass**, 15/15 |
| DB migration applied twice on PostgreSQL 16 with Supabase-like roles; message count preserved | `npm run test:db` | **Pass** |
| RLS: anon and a stranger account see nothing; neither user can forge read receipts, schedule as the partner, edit the other's profile or read private notes; push subscriptions are server-only | same | **Pass** |
| Scheduler: next-run calculation in Dhaka time, atomic claim (no double send), late runs flagged | same | **Pass** |
| Firmware compiles for ESP32-S3 (core 3.3.13, Minimal SPIFFS), `--warnings all` | arduino-cli | **Pass** for both sketches: 0 warnings, 1.24 MB (63%), 17% RAM |
| Firmware refuses the other Panda's `secrets.h`, and refuses a missing `secrets.h` | arduino-cli | **Pass** |
| Baseline: your V5 Pink sketch compiles on the same toolchain | arduino-cli | **Pass** (90% of the default partition) |

## B. Source-level and rendered checks (no hardware, no live services)

- **LCD rendering:** the firmware's actual drawing code was compiled for the desktop and rendered for every expression and screen (`docs/images/lcd-*.png`). This found and fixed overlaps with the status light, caption collisions and props covering the eyes.
- **App UI:** all pages were rendered with React against an in-memory database and screenshotted at 390×844 (iPhone size), in light and dark mode, as Mim and as Ashraful (`docs/images/app-screens.jpg`). This found and fixed bubble alignment, an input border, dark-mode ears and the composer covering the newest message.
- **Syntax:** every Next.js, component and library file parses (esbuild). The routes bundle with all imports resolved.
- **Not run:** `next build` and `npm install` were not run here, because the npm registry is unreachable from this environment. The first real build happens on the Vercel Preview deployment (docs/DEPLOYMENT.md, step 3).
- **Not run:** the real Supabase, EMQX, Vercel and push services were not contacted.

## C. Physical and live tests that need you

Tick these after flashing (docs/FIRMWARE.md) and deploying the preview.

### Connectivity
- [ ] Both Pandas are green at the same time, on different Wi-Fi networks (for example, one on a phone hotspot).
- [ ] `STATUS` on each shows a different *Board ID* and MQTT client ID. The app's Settings shows no identity warning.
- [ ] Unplug the router for 2 minutes: the Panda goes red, then yellow, then green again without a reboot.
- [ ] Power-cycle each Panda: it reconnects and unread messages reappear.
- [ ] Use a wrong `DEVICE_TOKEN` in a test build: yellow light, and `STATUS` says "401: DEVICE_TOKEN does not match Vercel". Restore the token afterwards.
- [ ] `WIFI SETUP`, and a 10 s hold, open the hotspot. The QR code joins it, and the setup page saves a network.

### Messaging
- [ ] Pink → Blue and Blue → Pink by single tap: appears within about 2 s.
- [ ] App → Panda, text and an expression: the app shows Sent, then Delivered, then Seen after a tap on the Panda.
- [ ] With the receiving Panda unplugged, send 3 messages, then plug it in: all 3 show in order, one per tap, with no duplicates.
- [ ] With the sending Panda offline, tap a gesture: the screen says "saved - sends when online", and the message is delivered later exactly once.
- [ ] Turn on airplane mode on the phone, send, and see "Not sent". Turn airplane mode off and retry: one message arrives, not two.
- [ ] "Mark as seen" in the app clears the message from the Panda within about 60 s, or immediately when MQTT is up.

### Gestures
- [ ] Double tap sends MISS, triple tap sends KISS, a 2–3 s hold sends HUG, and a 10 s hold opens setup without sending a Hug.
- [ ] With a message showing, a tap marks it seen and sends nothing.

### App
- [ ] Install on iPhone (Safari → Add to Home Screen) and on Android (Install app). Check the splash screen and icon.
- [ ] Turn on notifications on both phones. Test: a new message, a seen receipt, and a Panda back online.
- [ ] Our space: set your dates, add a memory with a photo, and add a private note. Confirm your partner can't see the private note.
- [ ] Settings: change the idle screen to the clock. The Panda changes within seconds (via MQTT `CONFIG`) or at most 60 s.
