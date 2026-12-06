# V5 device API

Backend implementation, not yet hardware-tested. Legacy operation is retained until a device is explicitly enabled in the database.

## Setup
Apply database/v5_queue.sql. Set SUPABASE_SECRET_KEY (or SUPABASE_SERVICE_ROLE_KEY) and two different, randomly generated device tokens of at least 32 characters as server-only environment variables. Do not commit actual tokens. Deploy. Keep queue_enabled=false until V5 firmware is installed and authenticated for the corresponding device.

## API
GET /api/device returns the protocol version (no private data).
POST /api/device requires HTTPS and headers:
- Authorization: Bearer <device token>
- X-Device-Id: PANDA_01 or PANDA_02
- Content-Type: application/json

Actions:
- {"action":"poll"} returns {"enabled":true,"message":{"id":"uuid","payload":"LOVE","created_at":"...","delivered_at":null},"pending":1}. message is null if no unread messages. A disabled device receives enabled:false and no messages. Poll on MQTT QUEUE, at startup/reconnection, after dismissing a message, and roughly every 60 seconds as fallback. Only the oldest unread message is returned; it remains until read acknowledgment.
- {"action":"delivered","id":"uuid"} only after displaying that message. Idempotent.
- {"action":"read","id":"uuid"} only on user acknowledgment. Idempotent; both timestamps are durable. Persist pending read acknowledgments locally before dismissing, retry after reconnection. Website history shows seen state. Sender LCD receives best-effort SEEN:<uuid> MQTT hint if online and enabled; no offline receipt replay yet.
- {"action":"send","id":"uuid","payload":"LOVE"} saves an outgoing device message. Persist a generated UUID and payload locally before sending; retry the same ID after interruption. For a queue-enabled recipient, database is the delivery source; MQTT QUEUE is a hint. For a legacy recipient, live MQTT is attempted once; no offline replay or receipt guarantee. A duplicate ID returns success only if the same authenticated sender, recipient and payload match.

All actions are scoped to the authenticated device, and failures must not cause the firmware to discard unconfirmed outbox entries. Do not use insecure TLS. Keep a verified CA trust store for the HTTPS hostname as well as the MQTT broker. Do not assume the MQTT CA also validates the website.

The web app refreshes history when visible every 20 seconds. A device heartbeat is stored when polling; use a last_seen freshness threshold rather than treating is_online as permanent truth.

## Rollout
Keep the existing live website working with both queues disabled. Test V5 firmware in disabled mode, then enable one device and send a new web message. Verify delivery timestamp, tap acknowledgment, power-loss recovery and ordered replay. Repeat with the second device. Old legacy rows are intentionally excluded from the queue. If rolling back to V4, disable the recipient queue first; already queued unread messages remain in the database and require V5 to replay.
