# Firmware v6: install and upload

Both Pandas run the same v6 code. Only the identity block differs (device ID, topics, MQTT user, setup hotspot, colours, startup name). The sketches are **generated** from `firmware/template/panda_firmware.ino.in` by `npm run firmware`, so Pink and Blue can never drift apart again.

```
firmware/
  PinkPanda/PinkPanda.ino       ← Mim's Panda (PANDA_01)
  PinkPanda/secrets.example.h
  BluePanda/BluePanda.ino       ← Ashraful's Panda (PANDA_02)
  BluePanda/secrets.example.h
  template/panda_firmware.ino.in  (edit this, not the generated sketches)
```

## 1. Arduino IDE setup (once)

- **Board package:** esp32 by Espressif **3.x** (tested to compile on 3.3.13).
- **Libraries:** Adafruit GFX Library, Adafruit ST7735 and ST7789 Library, Adafruit BusIO, WiFiManager (tzapu), PubSubClient (Nick O'Leary), ArduinoJson 7. These are the same libraries your V5 sketches already use.
- **Tools menu** for each Panda:
  - Board: *ESP32S3 Dev Module*
  - USB CDC On Boot: *Enabled* (needed for Serial Monitor over USB-C)
  - Flash Size: *4MB*
  - Partition Scheme: **Minimal SPIFFS (1.9MB APP with OTA/128KB SPIFFS)**. v6 uses 1.24 MB: that is 63% of this partition, against 94% of the default. Both schemes keep NVS at the same address, so saved Wi-Fi and any queued messages survive the switch.

## 2. Create each Panda's `secrets.h`

In each sketch folder, copy `secrets.example.h` to `secrets.h` and fill in **that Panda's own** values. `secrets.h` is git-ignored.

| Value | Where it comes from |
|---|---|
| `DEVICE_TOKEN` | Must equal `PINK_DEVICE_TOKEN` (Pink) / `BLUE_DEVICE_TOKEN` (Blue) in Vercel. To keep today's working setup, use the exact token from your current V5 sketch. |
| `MQTT_HOST` | Your EMQX deployment host (the value in your V5 sketch). |
| `MQTT_PASSWORD` | EMQX password for `panda_mim` / `panda_ashraful`. |
| `SETUP_AP_PASSWORD` | Password for the setup hotspot, 8+ characters. |

The sketch **refuses to compile** if a Pink `secrets.h` is used in the Blue folder or the other way round (`SECRETS_DEVICE_ID` check). That prevents the duplicated-identity problem that made one Panda green and the other yellow.

> Your current V5 credentials are weak: both device tokens are keyboard sequences and each MQTT password equals its username. They work, so v6 can be flashed with them first. Rotate them afterwards using the procedure in [DEPLOYMENT.md](DEPLOYMENT.md#credential-rotation).

## 3. Upload safely, one Panda at a time

1. Unplug the **other** Panda so that only one board is on USB.
2. Plug in the Panda you are updating and note the new COM port (Tools → Port). Unplug and replug it if you're not sure which port is which.
3. Open the matching sketch: `PinkPanda.ino` for Mim's Panda, `BluePanda.ino` for Ashraful's.
4. Check the title bar shows the right sketch, then press **Upload**.
5. Open Serial Monitor (115200 baud, Newline). You should see `PandaTogether PANDA_0x (...) firmware 6.1.0 starting`. Type `STATUS`.
6. Confirm that the device ID, MQTT user and *Board ID* are what you expect, and that the status light is GREEN within about 30 seconds.

What carries over automatically: saved Wi-Fi (no setup needed), unsent outgoing messages and pending "seen" taps from V5 (imported once from V5 storage), and unread messages (the server re-sends them).

## Serial commands

| Command | What it does |
|---|---|
| `HELP` | Lists commands |
| `STATUS` | Device ID, board ID, Wi-Fi/RSSI/IP, MQTT state, last API code, queue, outbox, free memory, settings revision (never prints tokens or passwords) |
| `WIFI` | Wi-Fi details |
| `WIFI SETUP` | Opens the setup hotspot |
| `WIFI FORGET` | Erases the saved network and opens the setup hotspot |
| `TEST` | Self-test: touch pin, storage, Wi-Fi, time, MQTT, and an immediate API poll |
| `POLL` | Checks for messages now |
| `SHOW LOVE` | Previews any expression's animation locally (nothing is sent) |
| `SEND HUG` / `SEND hello` | Sends an expression or a text message |
| `RESTART` | Reboots |

## Touch gestures

| Gesture | Action |
|---|---|
| Single tap | LOVE (configurable in the app) |
| Double tap | MISS |
| Triple tap | KISS |
| Hold 2–3 s (1.8–6 s accepted), then release | HUG. The screen shows a progress bar. |
| Hold 10 s | Opens Wi-Fi setup. It never also sends a Hug. |
| Tap while a message is on screen | Marks that message seen. It does not send anything. |

Rules: 30 ms debounce; taps of up to 0.5 s; a 0.42 s gap ends a sequence; four or more taps are ignored; presses of 0.5–1.8 s and 6–10 s are ignored as ambiguous; after any gesture there is a 0.9 s lockout so that one gesture never produces two actions. These rules are covered by 20 host tests (`npm run test:gestures`).

## What the screen shows

- **Clock (default).** A large 12-hour clock with AM/PM, the day of the week and the date. It is white on black, with the colon, weekday and PM in the Panda's own pink or blue. Signal bars in the top right show the connection (see below). Time comes from NTP (`pool.ntp.org`, `time.google.com`, `time.cloudflare.com`) once Wi-Fi connects, in Asia/Dhaka unless changed in the app. Before the first sync, the clock shows `--:--` and "Syncing time...".
- **A message arrives.** It replaces the clock straight away. The screen shows the sender's name and when it was sent ("9:41 PM", "Tue 9:41 PM" or "8 Dec 9:41 PM"), the animated expression or text, and "tap to say seen". It stays until you tap. With more than one waiting, the hint reads "(1 of 3)", and each tap marks one seen and shows the next. After the last one, the clock comes back.
- **Other display modes**, chosen in the app (Settings → Display): Animated panda face, Relationship day counter, Anniversary countdown, Sleeping mode, or Rotate through all. The day counter and the countdown need the relationship start date from Our space. Until it is set, they show the clock.
- **Night mode** (off by default) replaces any of these with a dim sleeping face between the chosen hours. Messages still wake it.
- The chosen mode is kept in flash, so it survives a restart or power cut even without Wi-Fi.

## Status light (top right)

On the clock this is a set of signal bars: in the Panda's colour when everything is connected (more bars means stronger Wi-Fi), yellow when only Wi-Fi works, and grey with a red dot when offline. On other screens it is a dot:


- **Red:** no Wi-Fi.
- **Yellow:** Wi-Fi is connected, but MQTT or the server is not (for example, a wrong token gives HTTP 401).
- **Green:** Wi-Fi, MQTT and an authenticated server call in the last 3 minutes.

## Wi-Fi setup

- If no network is saved, the setup hotspot opens automatically.
- If the saved network can't be reached at boot, the hotspot opens after 45 s and again every 10 minutes until the Panda connects. If Wi-Fi drops later (for example, the router restarts), the Panda reconnects quietly and does not open the hotspot.
- The screen shows a QR code. Scanning it joins `PinkPanda-Setup` / `BluePanda-Setup`, and the setup page opens automatically. You can also open `192.168.4.1`. The hotspot closes after 3 minutes, or as soon as the Panda connects.

## If something is wrong

| Symptom | Likely cause and fix |
|---|---|
| Yellow light, `API: not verified, last HTTP 401` | `DEVICE_TOKEN` doesn't match Vercel. Fix `secrets.h` or the Vercel variable, then redeploy. The Panda waits 5 minutes between attempts so it doesn't burn your quota. |
| `[mqtt] connect failed (state 4/5)` | Wrong MQTT username or password. |
| `[mqtt] connect failed (state -2)` | Network or TLS problem. Check that `MQTT_HOST` is correct and that the clock has synced. |
| Screen noise or tearing | Add `#define PANDA_SPI_HZ 20000000` to `secrets.h`. |
| The app shows "Two different boards used this Panda's identity" | Two boards are flashed as the same Panda. Reflash one with the other sketch. |

## Previewing the LCD on a computer

`npm run preview:lcd` compiles the firmware's real drawing code for the desktop and writes PNGs to `previews/lcd/`. It needs g++, ImageMagick and `GFX_DIR` pointing at the Adafruit GFX library. See `docs/images/` for the current faces.
