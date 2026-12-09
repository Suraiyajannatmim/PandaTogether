# PandaTogether for iPhone (native SwiftUI)

A real native iOS app for Mim and Ashraful, built in Swift and SwiftUI. It is installed directly from Xcode with a **free Apple Account**: no paid membership, no new services, $0.

It uses the existing v6 system unchanged: the same Supabase database and sign-in, the same Vercel APIs (which still wake the Pandas over MQTT), and the same Pandas and firmware. The web app keeps working alongside it.

## What's in the app

| Area | Details |
|---|---|
| Home | Both Pandas drawn the way their real screens look right now; online/offline status from heartbeats; unread messages; quick-send chips; days together and an anniversary countdown |
| Messages | Text and all 20 expressions; Sent, Delivered and Seen receipts; favorites; mark as seen; clear history (for your account only); a retryable outbox that never duplicates a message |
| Expressions | All 20, animated exactly as the LCD draws them (same geometry as the firmware) |
| Our space | Your dates, birthdays, special dates, countdowns, memories with private photos, favorite pictures, shared and private notes |
| Settings | Every Panda setting the firmware supports; live diagnostics; scheduled messages; a connection check; theme; notifications |
| Real time | A live Supabase connection while the app is open, falling back to checking every 20 s if that connection drops |
| Sign-in | Email and password only (your existing Supabase account). You stay signed in until you sign out; the session lives in the iPhone Keychain. No Face ID or passcode prompts. Only the public Supabase key is in the app |
| Widgets | **Our Pandas** (small and medium, with Love / Miss / Hug buttons) and **Together** (Home Screen plus Lock Screen) |
| Siri and Shortcuts | "Send *love* with PandaTogether", "Check the Pandas in PandaTogether", "How many days together in PandaTogether" |
| Notifications | Anniversary and birthday reminders scheduled on the phone; new-message and seen alerts from background refresh; a reminder before the free signature expires |
| Look | Pink or blue accent per person, light and dark mode, custom icon and launch screen |

## What $0 means, honestly

| Feature | Free Apple Account | What you get instead |
|---|---|---|
| Instant notifications while the app is **closed** (Apple Push) | ❌ needs the $99 membership | Alerts arrive whenever iOS runs a background refresh (iOS decides when; often within an hour, sometimes longer). **For instant alerts, also add the web app to your Home Screen and turn on its notifications** (Settings → "Open the web app"). Both can run side by side. |
| Instant messages while the app is **open** | ✅ | Real time |
| Anniversary and birthday reminders | ✅ | Scheduled on the phone; always arrive |
| Widgets, Siri, Keychain, App Groups, background refresh, local notifications | ✅ | — |
| TestFlight, Ad Hoc and App Store distribution | ❌ needs the membership | Install from Xcode |
| App stays installed | ⚠️ signature lasts 7 days | Press Run in Xcode once a week, which takes about a minute. Data and sign-in are kept. |

## Updating an iPhone that already has the app

You don't need to set anything up again or uninstall anything.

1. Unzip the new project **over your existing PandaTogether folder** (replace files when asked). The ZIP doesn't contain `ios/Config/Secrets.xcconfig`, so your private file with your Team ID and Supabase keys stays as it is. If you unzip somewhere new instead, copy your old `ios/Config/Secrets.xcconfig` into the new `ios/Config/` folder.
2. Open `ios/PandaTogether.xcodeproj`, pick your iPhone and press **Run**.
3. The new version installs over the old one. The bundle ID stays `com.suriyamim.pandatogether`, so your sign-in, cached messages and widgets are kept.

## What you need

- A Mac with **Xcode 16 or later** (free from the Mac App Store).
- Each iPhone on **iOS 17 or later**, plus its USB cable.
- One free Apple Account. The same one can install the app on both iPhones.

## One-time setup

1. **Add your account to Xcode.** Open Xcode → Settings → Accounts → **+** → Apple ID. Your *Personal Team* appears; note its **Team ID**.
2. **Fill in your configuration.** Copy `ios/Config/Secrets.example.xcconfig` to `ios/Config/Secrets.xcconfig` and set:
   - `PT_TEAM_ID`: your Team ID.
   - `PT_BUNDLE_ID`: something unique to you, for example `com.ismail.pandatogether`.
   - `PT_SUPABASE_URL` and `PT_SUPABASE_KEY`: the Project URL and **publishable (anon)** key, the same public values the web app uses. Never use the secret key.
   - `PT_API_BASE_URL`: `https:/$()/panda-together.vercel.app`.

   Keep the `https:/$()/` spelling: in these files `//` starts a comment. This file is git-ignored.
3. **Open the project:** `ios/PandaTogether.xcodeproj`.
4. **Check signing.** Select the project → target **PandaTogether** → *Signing & Capabilities*. The team should already be set. Do the same for **PandaWidgetsExtension**. If Xcode mentions the App Group, click **Try Again** and it registers the group for your Personal Team.

## Install on each iPhone

1. Connect the iPhone by USB and tap **Trust** on the phone.
2. On the iPhone, open Settings → Privacy & Security → **Developer Mode** → On. The phone restarts.
3. In Xcode's toolbar, choose the iPhone as the run destination and press **Run** (⌘R).
4. The first time only, on the iPhone, open Settings → General → **VPN & Device Management** → your Apple ID → **Trust**.
5. Open PandaTogether, sign in with that person's existing account, and allow notifications.
6. Optional: in Xcode → Window → Devices and Simulators, tick **Connect via network** for that iPhone. Future renewals then work over Wi-Fi without the cable.

Repeat for the second iPhone. Both phones then use the same app with their own accounts: Mim's shows pink, Ashraful's shows blue.

**Add the widgets:** long-press the Home Screen → **+** → PandaTogether. For the Lock Screen, long-press it → Customize → Lock Screen → add **Together**.

**Siri:** say "Send love with PandaTogether", or find the shortcuts in the Shortcuts app.

## Renewing the free 7-day signature

Free signing expires after 7 days. When it does, the app won't open, but nothing is lost.

- The app notifies you **the day before**, and **Settings → This app** shows how many days are left.
- To renew: open the project in Xcode, choose the iPhone (by cable, or over Wi-Fi if you set that up), and press **Run**. That's all: data, sign-in, widgets and settings stay.
- Free Apple accounts can create a limited number of new app IDs per week. Renewing reuses the same ones, so keep the same `PT_BUNDLE_ID`.

## Checking that it compiles without your Mac

Every push to GitHub runs `.github/workflows/ios-build.yml` on a free GitHub-hosted Mac. It builds the app and widget for the iOS Simulator without signing. A green check means the Swift code compiles with real Xcode.

Locally: `python3 ios/tools/check_swift.py` and `python3 ios/tools/check_pbxproj.py`.

## Project layout

```
ios/
  PandaTogether.xcodeproj      generated by tools/generate_xcodeproj.py (re-run after adding Swift files)
  Config/                      PandaTogether.xcconfig + your git-ignored Secrets.xcconfig
  PandaTogether/
    App/                       app entry, state store, on-disk cache, realtime, notifications, Siri shortcuts
    Features/                  Home, Messages, Expressions, Our space, Settings
    Shared/                    used by the app AND the widget: Supabase client, Keychain session, API,
                               models, expressions, dates, theme, LCD faces, widget snapshot, send intent
    Assets.xcassets            app icon, accent colour, launch screen
  PandaWidgets/                WidgetKit extension (Our Pandas, Together)
  tools/                       project generator and checkers
```

It has no third-party packages: the Supabase sign-in, REST, Storage and Realtime clients are small, readable Swift files in `Shared/` and `App/Realtime.swift`.

## Troubleshooting

| Problem | Fix |
|---|---|
| "Almost there" screen | `Secrets.xcconfig` is missing or still has placeholder values. |
| "Failed to register bundle identifier" | Someone else already uses that bundle ID; choose another `PT_BUNDLE_ID`. |
| "Untrusted Developer" on the iPhone | Settings → General → VPN & Device Management → Trust. |
| App won't open after a week | The free signature expired. Press Run in Xcode again. |
| Widgets say "Open PandaTogether to sign in" | Open the app once after installing or renewing. |
| New-message alerts are late | Expected without paid push. Keep the web app installed for instant alerts. Turn on Settings → General → Background App Refresh for PandaTogether. |
