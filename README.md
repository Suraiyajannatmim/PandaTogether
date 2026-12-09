# PandaTogether 🐼

Two internet-connected panda robots for a couple, plus a private mobile app. A tap on one Panda appears on the other, in another house and on another Wi-Fi network, with delivery and "seen" receipts.

![The app](docs/images/app-screens.jpg)

![The 20 expressions on the Panda’s screen](docs/images/lcd-expressions.png)

## What's here

| Part | Folder | Notes |
|---|---|---|
| **Native iPhone app (SwiftUI)** | `ios/` | Built from Xcode with a free Apple account; widgets, Siri, Face ID, real-time updates. See [ios/README.md](ios/README.md) |
| Mobile app (installable PWA) | `app/`, `components/` | Next.js; Home, Messages, Expressions, Our space, Settings; light and dark mode; push notifications |
| Server API | `app/api/` | Device API (protocol 6, V5-compatible), messages, settings, push, cron, diagnostics |
| Database | `database/` | Supabase schema, the V5 queue migration, the **v6 upgrade** (additive), optional scheduler |
| Firmware | `firmware/PinkPanda`, `firmware/BluePanda` | Complete sketches generated from one template |
| Docs | `docs/` | [Firmware upload](docs/FIRMWARE.md), [deployment and credential rotation](docs/DEPLOYMENT.md), [device API](docs/device-api.md), [test report](docs/TESTING.md) |

## How it works

```
Panda ──HTTPS──▶ /api/device ──▶ Supabase (source of truth, RLS) ◀── app (/api/messages, realtime)
  ▲                                     │
  └──── MQTT over TLS (wake-up hints: QUEUE, SEEN, CONFIG) ◀── server publishes after saving
```

- Every message is saved first and then announced. MQTT only wakes the receiving Panda, and the database is the record, so a lost MQTT packet can't lose a message or create a duplicate.
- Each Panda polls once a minute as its heartbeat. A Panda counts as online only if its last heartbeat is under 150 s old.
- Unread messages stay on the Panda until it is tapped. Taps are stored on the device and synced when the connection returns.
- New expression types are gated by each Panda's reported protocol, so a V5 Panda never receives something it can't draw.

## Hardware

ESP32-S3 SuperMini (4 MB flash), 1.54″ ST7789 240×240 IPS, TTP223B touch, USB-C power. The wiring is unchanged from V5:

| Part | GPIO |
|---|---|
| LCD CS | 10 |
| LCD DC | 9 |
| LCD RST | 8 |
| LCD MOSI | 11 |
| LCD SCLK | 12 |
| Touch SIG | 4 |

Display rotation is 2. The backlight is not wired to a GPIO, so brightness can't be controlled; night mode uses darker colours instead.

## Quick start (web)

1. Node 22+, then `npm install`.
2. `cp .env.example .env.local` and fill in your values. Only `NEXT_PUBLIC_*` values reach the browser.
3. On an existing V5 project, run `database/v6_upgrade.sql` in the Supabase SQL editor. On a fresh project, run `schema.sql`, then `v5_queue.sql`, then `v6_upgrade.sql`, and create the two users and their profiles.
4. `npm run dev`.

To deploy, follow the staged rollout in [docs/DEPLOYMENT.md](docs/DEPLOYMENT.md): database first, then a Preview deployment, then production, then the firmware one Panda at a time.

## Installing the app on a phone

- **iPhone:** open the site in Safari → Share → *Add to Home Screen*. Notifications need iOS 16.4+ and opening the app from the home screen.
- **Android:** open it in Chrome → *Install app* (or ⋮ → *Add to Home screen*).

The app stays signed in on each device. The server is ready for a future native app: everything it needs is behind the same token-authenticated JSON endpoints.

## Commands

| Command | What it does |
|---|---|
| `npm test` | Web Push crypto (RFC 8291 vector), shared logic, gesture engine, consistency checks |
| `npm run test:db` | Applies all migrations to a throwaway local PostgreSQL and checks RLS |
| `npm run firmware` | Regenerates both sketches from the template |
| `npm run check` | Database, app and firmware agree on all 20 expressions; identities are unique; no secrets are tracked |
| `npm run preview:lcd` | Renders the firmware's screens to PNG on your computer |
| `npm run secrets` | Prints fresh tokens, passwords and VAPID keys for a rotation |

## Security

- The repository is public; the system is private. Credentials live only in Vercel environment variables, the Supabase vault and each Panda's git-ignored `secrets.h`.
- Public sign-up should stay disabled. In addition, every table is protected by Row Level Security that requires a linked profile, so a stray account sees nothing.
- The browser gets only the Supabase URL, the publishable key and the VAPID public key. Device tokens, the Supabase secret key and MQTT passwords never leave the server.
- Device tokens are per Panda and compared in constant time. Both firmware and server reject one Panda using the other's credentials, and the server flags two boards using one identity.
- Payloads are validated in the app, the API, the database constraint and the firmware. Sending is rate-limited per Panda. Push endpoints are restricted to known push services.
- TLS is verified everywhere, with pinned root CAs on the Pandas.
- See [credential rotation](docs/DEPLOYMENT.md#credential-rotation).

This is not end-to-end encrypted: the database and broker operators can read message contents.

## License

See LICENSE.
