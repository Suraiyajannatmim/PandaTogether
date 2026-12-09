# Changelog

## 8.0.0 (clock display): 2026-12-10

### Pandas (firmware 6.1.0, protocol 6, unchanged on the wire)
- The digital clock is now the default resting screen: large rounded seven-segment digits with faint unlit segments, 12-hour time with AM/PM, weekday, full date and signal bars. It is white on black, with pink or blue accents per Panda. NTP time in Asia/Dhaka, as before.
- Before NTP syncs, the clock shows `--:--` instead of falling back to the face.
- Message screen: a header with the sender's name and the time it was sent (from the server's `created_at`). The "1 of N" count moved into the "tap to say seen" hint. The expression art moved down 8 px to make room for the header.
- The day counter and anniversary countdown fall back to the clock when no start date is set.
- Unchanged: all 20 expressions, gestures, the offline outbox, the seen queue, MQTT, authentication and settings storage. Settings were already kept in flash across restarts.

### App and server
- iPhone: a new **Display** screen (Settings → Display) offers Clock, Animated panda face, Relationship day counter, Anniversary countdown and Sleeping mode. A tap saves straight away.
- Web app: the same five options, with Clock first and as the default.
- `database/v8_display.sql`: a one-time, recorded switch of Pandas still on the old default to the clock. No messages or other settings are touched.
- Tests: an ISO timestamp parser host test, and a v8 migration test (applied twice, other settings and messages kept).

## 7.0.0 (iOS): 2026-12-10

### Native iPhone app (`ios/`)
- A SwiftUI app with no third-party packages, signed with a free Apple Personal Team.
- Uses the existing v6 Supabase database, sign-in and Vercel APIs. The backend, the web app and the Panda firmware are unchanged.
- Home, Messages, Expressions, Our space and Settings, at parity with the web app. The LCD faces are redrawn natively with the firmware's geometry.
- Real time while the app is open, through a Supabase Realtime websocket, with 20-second polling as a fallback.
- Face ID or passcode app lock. The session is stored in the Keychain (shared with the widget through the App Group).
- Widgets: **Our Pandas** (small and medium, with interactive Love / Miss / Hug buttons) and **Together** (Home Screen plus Lock Screen).
- Siri and Shortcuts: send any of the 20 expressions, check the Pandas, ask how many days you've been together.
- Local notifications:
  - anniversary and birthday reminders, scheduled on the device;
  - new-message and seen alerts from background refresh;
  - a reminder before the free 7-day signature expires.
- Custom app icon and launch screen, a pink or blue theme per person, and dark mode.
- A GitHub Actions macOS workflow compiles the app on every push at no cost. Project generator and structural checkers are in `ios/tools/`.


## 6.0.0 — 2026-12-09

### Mobile app (PWA)
- New installable app with five sections: Home, Messages, Expressions, Our space and Settings, plus a floating bottom tab bar.
- Home shows both Pandas as they really look: each miniature screen displays what that device is showing. Also on Home: live presence from heartbeats, unread messages, quick-send chips, the days-together counter and an anniversary countdown.
- Messages: text and 20 expressions, Sent, Delivered and Seen receipts, favorites, "mark as seen" from the app, and clearing history for your account only (nothing is deleted from the database). A local outbox keeps failed sends; retrying reuses the same message ID, so a retry can never duplicate. Updates arrive in real time, with polling only while realtime is down.
- Expressions: all 20 with previews that match the LCD exactly. Expressions the partner's Panda can't show yet are locked.
- Our space: dates (day together, anniversary, both birthdays, time zone), special dates, countdowns, a memories timeline with private photos (compressed on the phone before upload), favorite pictures, and notes that are shared or visible only to you.
- Settings, per Panda: name, cheek colour, resting face, idle screen, clock format, time zone, animation level, status light, night mode and touch shortcuts. Also live diagnostics, notification preferences, scheduled messages, install guide, a server connection check and sign out.
- Light and dark mode, a pink or blue accent per user, safe-area support, a splash screen, an app icon, iOS startup images, a service worker that works offline, and reduced-motion support.

### Server
- Device API protocol 6 (still compatible with V5): diagnostic heartbeat, multi-message poll, config sync, identity-conflict detection, protocol gating and rate limits.
- Zero-downtime token rotation (`*_DEVICE_TOKEN_NEXT`).
- Web Push with no dependencies (RFC 8291 and 8292) for new messages, seen receipts, reconnects, birthdays, anniversaries, special dates, water reminders and check-ins. Each notification can be turned off per user and is never sent twice.
- `/api/cron`: scheduled messages (claimed atomically, skipped rather than sent more than 30 minutes late), reminders, and honest offline marking.
- `/api/settings`, `/api/push` and `/api/diagnostics`, which reports which settings are configured without revealing any values.

### Database (`database/v6_upgrade.sql`, additive)
- 13 new expression types behind one shared validation function.
- New tables: favorites, device settings, couple profile, special dates, countdowns, memories, notes, push subscriptions, notification log, scheduled messages.
- New device diagnostic columns and a private photo bucket. RLS on everything; realtime publication.

### Firmware v6 (`PinkPanda.ino`, `BluePanda.ino`)
- One template generates both sketches. The build fails if a sketch is given the other Panda's `secrets.h`.
- Credentials moved to a git-ignored `secrets.h`.
- Unique MQTT client ID per board, which prevents the duplicated-identity green/yellow flapping.
- Networking moved to its own core, so animation and touch stay smooth during TLS handshakes.
- Exponential backoff with jitter for Wi-Fi, MQTT and the API; long backoff after a 401; recovery after router restarts.
- Up to 5 queued messages on screen, shown oldest first. Outbox and seen taps are saved in NVS, and pending V5 data is imported once.
- Gestures: single, double and triple tap, a 2–3 s hold, and a 10 s Wi-Fi setup hold that never also sends a Hug. A tap acknowledges instead of sending while a message is shown. One gesture produces exactly one action.
- 20 unique expression animations, natural blinking and glancing, and six idle modes (face, clock, anniversary countdown, days together, sleeping, rotate) plus night mode. Rendering uses a flicker-free band canvas over hardware SPI.
- Startup shows "MIM'S PANDA" or "ASHRAFUL'S PANDA" with no version number.
- Wi-Fi setup screen with a join QR code, automatic setup when no network is saved, and a timed retry when the saved network can't be reached.
- Serial commands: HELP, STATUS, WIFI, WIFI SETUP, WIFI FORGET, TEST, POLL, SHOW, SEND, RESTART. Secrets are never printed.

### Tooling
- `npm test`, `npm run test:db`, `npm run check`, `npm run firmware`, `npm run preview:lcd` and `npm run secrets`.
