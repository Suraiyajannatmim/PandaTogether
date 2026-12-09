# Device API (protocol 6, backward compatible with 5)

`POST /api/device`, HTTPS only. Every request needs:

```
Authorization: Bearer <this Panda's device token>
X-Device-Id: PANDA_01 | PANDA_02
Content-Type: application/json
```

`GET /api/device` returns `{service, version: 6, compatible: [5, 6]}` and no private data.

Each token is valid only for its own device ID. During a rotation, `*_DEVICE_TOKEN_NEXT` is accepted as well. A missing or too-short token, or two Pandas sharing a token, gives `503` and a server log line naming the variable (never its value). A wrong token gives `401`.

## Actions

### `poll` (also the heartbeat, every 60 s)
```json
{"action":"poll","limit":5,"diag":{"fw":"6.0.0","proto":6,"rssi":-61,"heap":180000,"up":3600,"outbox":0,"acks":0,"mqtt":true,"board":"A1B2C3D4E5F6"}}
```
`limit` and `diag` are optional. V5 firmware sends only `{"action":"poll"}` and gets exactly the V5 response.

Response:
```json
{"enabled":true,"message":{...oldest unread...},"pending":2,"messages":[...up to limit...],"time":1765300000,"cfg":"3.2"}
```
- The database is the source of truth: unread queued messages stay until a `read` arrives, across reboots.
- `cfg` changes whenever the Panda's settings or the couple's dates change; the Panda then calls `config`.
- `diag` updates `device_status` for diagnostics in the app. If a different `board` uses the same device ID within 3 minutes, `identity_conflict_at` is set and the app shows a warning.
- If the previous heartbeat is 10 or more minutes old, both users get a "back online" notification (if they turned it on).

### `config`
Returns `{cfg, settings:{cheek,face,idle,clock24,tz,anim,dot,night,nStart,nEnd,g1,g2,g3,gH}, couple:{start,anniv}}`. `tz` is a POSIX timezone string resolved on the server.

### `send`
`{"action":"send","id":"<uuid generated and saved on the device first>","payload":"LOVE"}`

The call is idempotent: resending the same ID returns `duplicate:true`. A reused ID with a different payload returns `409`.

| Status | Meaning |
|---|---|
| `422 partner_outdated` | The partner's Panda runs protocol 5 and can't show this expression. The device drops the message. |
| `429` | Rate limit: 6 sends per 10 s, 20 per minute, 150 per hour. The device keeps the message and retries later. |

### `delivered` / `read`
`{"action":"read","id":"<uuid>"}`

Idempotent; the first timestamp wins, and `read` implies `delivered`. A message unknown to this Panda gives `404`, and the device drops its local acknowledgment. On the first `read`, the sender's Panda gets an `SEEN:<uuid>` MQTT hint and the sender gets a push notification.

## MQTT hints (never the source of truth)

| Payload | Effect on the device |
|---|---|
| `QUEUE` | Poll now |
| `CONFIG` | Fetch settings now |
| `SEEN:<uuid>` | Show "Seen by …" |
| A bare expression code | Only for live-mode (queue disabled) partners, as in V4 |

Messages are never retained on the broker. Each board connects with a unique client ID, `panda-<DEVICE_ID>-<mac suffix>`, so two boards can never knock each other off.

## Firmware duties

- Persist outgoing messages (with their UUID) and seen taps in NVS before acknowledging them on screen; retry after reconnecting.
- Rebuild the on-screen queue from each poll, minus locally acknowledged IDs. This also drops anything marked seen from the app.
- Back off exponentially: 5 s doubling to 2 minutes; 60 s after a 429; 5 minutes after a 401.
- Verify TLS against the pinned root CAs (ISRG Root X1, GTS R1/R4 for Vercel; DigiCert Global Root G2 for EMQX). Never use insecure mode.
