# PandaTogether 🐼

An open-source prototype for paired ESP32-S3 companion robots. A touch on one device sends a reaction to the other over TLS-secured MQTT; a mobile web interface adds custom messages and history.

## Status

- Hardware prototype: touch reactions and ASCII text over MQTT tested on one pair.
- Web MVP: email/password login, paired-account authorization, message storage and live MQTT publishing.
- V5 backend: opt-in offline inbox, durable delivery/read acknowledgments, device authentication and touch-message API. Requires V5 firmware and integration testing before enabling the queue.
- Not yet implemented: V5 device firmware in this repository, offline phone outbox, durable LCD seen notifications and 3D-printable enclosure.

## Architecture

Phone → Next.js API → Supabase (RLS-protected history) → MQTT broker → receiving ESP32.

The backend validates a Supabase access token and derives the recipient from the user's linked device. MQTT credentials never go to the browser. MQTT broker acknowledgment is not a device receipt. Messages are saved before attempting delivery. Queue-enabled devices retrieve unread messages through a token-authenticated HTTPS endpoint; MQTT is a wake hint, not a receipt.

## Hardware

Two ESP32-S3 SuperMini boards, ST7789 240×240 displays, TTP223 capacitive touch sensors and 5 V USB power. For this prototype: display VCC 3.3 V, GND common, SCLK GPIO12, MOSI GPIO11, RST GPIO8, DC GPIO9, CS GPIO10; touch signal GPIO4 and power 3.3 V. Verify your display's backlight and pin labeling before wiring. Wi-Fi must support 2.4 GHz.

## Web setup

1. Install Node.js 22+ and run `npm install`.
2. Copy `.env.example` to `.env.local`; fill values for your own deployment. Only the Supabase URL and publishable key are browser-visible. Do not use a service-role key in the browser.
3. Use the database schema in [database/schema.sql](database/schema.sql) on a fresh Supabase project. Create two Auth users, then insert their UUIDs and display names in the profiles table, assigning PANDA_01 and PANDA_02. Disable public signup.
4. Create a dedicated MQTT web publisher with publish-only permissions for both device inbox topics; deny other actions and topics. Device accounts should publish only to their partner and subscribe only to their own inbox. Use strong unique passwords and TLS.
5. Run `npm run dev`. Open the displayed localhost URL, sign in and send a message while both devices are online. Use `npm run build` before deploying.
6. For Vercel, import the repository and set the environment variables from the example in the dashboard. Never commit real values.

The current wire protocol uses LOVE, MISS, SORRY, KISS, HUG, MORNING, NIGHT or TEXT: followed by up to 80 printable ASCII characters. Messages are not retained on the broker. V5 adds QUEUE and SEEN:<uuid> MQTT hints. See [V5 device API](docs/v5-device-api.md) for the queue retrieval and acknowledgment protocol. Apply [the V5 migration](database/v5_queue.sql) and set the device tokens before enabling queues. The old firmware must stay on legacy mode.

## Security

Keep local firmware credentials and private configuration out of version control. Public source code does not grant access to any specific deployed device or account. Rotate any exposed or weak secrets before deployment. TLS protects transit; the broker/database operators may access plaintext. This prototype does not implement end-to-end encryption.

## License

See LICENSE.
