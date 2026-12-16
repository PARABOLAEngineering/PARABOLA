# Watch integrations: Wear OS and Apple Watch

PARABOLA puts a small, glanceable slice of the sky on the wrist: the Moon's sign and phase, the
planetary hour, the next New or Full Moon, the closest transit to a chart you follow, and the
retrograde count. From the watch you can ask the phone to refresh, show the current sky or the
followed chart, and switch which chart the watch follows. Every surface has a plain-language
description, so TalkBack and VoiceOver read "Moon in Taurus, 18 degrees" rather than a symbol name.

| | Wear OS | Apple Watch |
| :--- | :--- | :--- |
| Code | `flutter_ui/android/wear/` (Gradle module `:wear`) | `flutter_ui/ios/ParabolaWatch/`, `flutter_ui/ios/ParabolaWatchWidgets/` |
| Surfaces | 1 Tile, 2 complications (Moon sign and phase; planetary hour), app screen with actions | Watch app (list with actions), 3 WidgetKit complications (Moon, planetary hour, next event) |
| Phone link | Wearable Data Layer, **store edition only** | WatchConnectivity (always) |
| Without the phone | Computes the Moon, phase, next lunation and (with a location) planetary hours on the watch | Shows "open PARABOLA on your iPhone" until the first sync |
| Languages | English, Spanish | English, Spanish |
| Built here | Yes, with unit tests | No (Linux, no Xcode). Shared logic type-checked and self-tested with `swiftc` |

## The protocol: `parabola-watch-v1`

One definition, in Rust: **`src/watch.rs`**. The phone apps, both watch apps and the tests only
encode or decode its JSON. The transport is separate (Data Layer, WatchConnectivity, a fake in
tests). Shared fixtures in **`tests/fixtures/watch/`** are checked from Rust, Kotlin and Swift.

### Compatibility rules

* `schemaVersion` must be exactly `parabola-watch-v1`; readers reject anything else.
* Readers ignore unknown fields, unknown row ids and unknown image keys. An unknown `chartState`
  reads as `no_chart`. An unknown command decodes as `Unknown` and the phone ignores it.
* Adding fields, rows, images or commands keeps `-v1`. A change that an old reader would misread
  (renaming a field, changing a row's meaning) needs `parabola-watch-v2`.

### Snapshot (phone to watch)

`compute_watch_snapshot_in_root` (FFI `ComputeWatchSnapshot` → `CommandResult::WatchSnapshot`,
Dart `ParabolaBridge.computeWatchSnapshot`) returns:

```json
{
  "schemaVersion": "parabola-watch-v1",
  "generatedAtUtc": "2026-06-15T16:00:00Z",
  "chartState": "ok",
  "chart":  { "caseId": "case_123", "chartId": "natal_1", "label": "Me", "openUri": "parabola://v1/open?case=case_123" },
  "charts": [ { "caseId": "...", "chartId": "...", "label": "...", "openUri": "..." } ],
  "skyUri": "parabola://v1/open?feature=here_and_now",
  "entries": [
    { "t": "2026-06-15T16:00:00Z",
      "rows": {
        "moon_pos":         ["18° TAU 42′", "Rohini P2"],
        "moon_phase":       ["Waxing Gibbous (64%)", "Shukla Navami"],
        "planetary_hour":   ["Venus Hr · Moon Day", "Diurnal #3 · 42m left (10:15–11:20)"],
        "next_lunation":    ["Full Moon (in 4.2d)", "Sagittarius · Jun 19 14:20"],
        "tightest_transit": ["Mars square Sun", "Orb 0.42° (Applying)"],
        "retrograde_list":  ["2 Rx", "☿ Mercury · ♄ Saturn"] } }
  ],
  "images": { }
}
```

| Field | Meaning |
| :--- | :--- |
| `chartState` | `ok` (a chart is followed), `no_chart` (sky only), `vault_locked` (sky only; no names, no chart ids, no transits) |
| `chart` | The followed chart; only when `ok`. Default: the chart marked as yourself (`subjectDesignation == "self"`) |
| `charts` | Up to 24 person natal charts the watch can follow, yourself first. Individually locked cases are left out. Empty while locked |
| `skyUri`, `openUri` | `parabola://` deep links the phone app already handles (`dashboard_screen.dart`, `parabola://v1/open`) |
| `entries[].t` | UTC time the entry takes effect. The watch shows the latest entry at or before now; one more than 90 minutes old with nothing after it is **stale** |
| `entries[].rows` | Slot id → `[value, detail]`, the core's widget strings (`src/widgets.rs`, `evaluate_atomic_slot`) |
| `images` | Optional rendered pictures keyed by slot (`{mime, width, height, base64, description}`). `chart_wheel`: 200 px PNG of the followed chart with transits, or the sky now; see "Chart wheel" below |

Timing comes from the core's widget timeline: hourly ticks, sunrise, sunset and Rahu Kaal, plus
(new) **every planetary-hour boundary up to the next sunrise** whenever the `planetary_hour` slot
is shown, because a planetary hour is a twelfth of the day or night, not a clock hour. A full day is
about 5 KB, inside the Data Layer's 100 KB item limit and the WatchConnectivity context limit.

The snapshot travels inside the widget payload: `WidgetSyncService.syncBundles`
(`flutter_ui/lib/services/widget_sync_service.dart`) adds it as `watch`, so it refreshes whenever
the phone widgets do, and every watch surface re-reads it on the widgets' 15-minute cadence (Tile
freshness, complication `UPDATE_PERIOD_SECONDS = 900`).

### Commands (watch to phone)

```json
{"v": 1, "cmd": "refresh"}
{"v": 1, "cmd": "open"}                                     // the current sky
{"v": 1, "cmd": "open", "caseId": "case_123"}               // a chart
{"v": 1, "cmd": "follow", "caseId": "case_123", "chartId": "natal_1"}
{"v": 1, "cmd": "follow", "caseId": ""}                     // back to yourself
```

`apply_watch_command_in_root` (FFI `ApplyWatchCommand` → `WatchCommandOutcome`) returns
`{action: "resync" | "open" | "ignored", deepLink?, reason?}`. `follow` is validated against the
chart list and persisted in `PARABOLA_VAULT/widgets/watch_follow.json`. Unknown ids are ignored.

On the phone, every transport hands the raw JSON to a native **inbox** (Android
`WatchCommandInbox`, iOS `ParabolaWatchLink`), capped at 20 commands of 4 KB each. Dart drains it
(`consumeWatchCommands`) when told (`onWatchCommands`) and at startup
(`WidgetSyncService.attachWatch`, called from the dashboard). `resync` reruns
`syncAllActiveWidgets`; `open` goes through the normal incoming-link path. Commands sent while the
phone app is closed wait until it next opens: the phone cannot run the Rust core without the app.

### States on the watch

| Situation | What the watch shows |
| :--- | :--- |
| Fresh snapshot | Phone values, plus "Phone data from 5 minutes ago" |
| Stale snapshot (nothing covers now) | Wear: the watch's own sky + "Phone data is out of date (3 hours ago)". Apple Watch: the out-of-date notice |
| No snapshot ever | Wear: the watch's own sky. Apple Watch: "Open PARABOLA on your iPhone…" |
| `no_chart` | "No chart followed. Choose one…" and the follow list |
| `vault_locked` | "Vault locked. Personal data is hidden." No chart names, no follow list, no transit |
| Command sent / queued / unreachable / no link | Spoken status line (Wear: polite live region; watchOS 10: accessibility announcement) |

## Wear OS

### The GMS decision

The phone-to-watch channel on Wear OS is the Wearable Data Layer, part of Google Play Services. The
FOSS build must stay free of it (`scripts/verify_release_readiness.sh` scans the manifest and DEX
for `com.google.android.gms`). Options considered:

1. **Data Layer everywhere.** Rejected: puts GMS into the FOSS phone APK.
2. **A GMS-free channel** (Bluetooth RFCOMM, LAN sync). Rejected for now: needs the Nearby Devices
   permission or a running phone app, and none of it can be tested on an emulator.
3. **Chosen: a standalone-capable watch app; the Data Layer only through the store overlay.**

* **FOSS (repository default).** `WatchSync.kt` (phone) is a no-op and `PhoneTransportDefault.kt`
  (watch) returns `NoPhoneTransport`, so actions say "This edition has no phone link". The watch
  computes what is pure geometry itself (`SkyCalc.kt`): Moon sign and degree, phase and
  illumination, next New or Full Moon, from public textbook series (Meeus, *Astronomical
  Algorithms*, ch. 25 and 47; not Swiss Ephemeris code). The Moon is within about 0.05° of the core,
  so sign changes show within about six minutes. Planetary hours need a location: the app offers
  "Use the watch location for planetary hours" (coarse, platform `LocationManager`).
* **Store edition.** `scripts/apply_store_edition.sh` (phone overlay, not `--desktop`) copies from
  `editions/store/`:
  * `android/WatchSync.kt` over the phone no-op: puts `watch` at Data Layer path `/parabola/watch`.
  * `android/ParabolaPhoneListenerService.kt` (new): receives `/parabola/cmd` messages into the inbox.
  * `wear/ParabolaDataListenerService.kt` (new): receives the snapshot on the watch.
  * `wear/PhoneTransportDefault.kt` over the watch no-op: `MessageClient` for commands,
    `RemoteActivityHelper` to open `parabola://` links on the phone.
  * It registers both listeners in their manifests and adds `play-services-wearable:20.0.1` (both
    modules) and `wear-remote-interactions:1.2.0` (watch). `--restore` undoes all of it.

  With a snapshot, the planetary hour, lunation (with eclipses), transit and retrogrades come from
  the phone. The Moon line always comes from the watch, so it is always localized.

The wear APK uses the phone's application id (`science.deptoftheunseen.parabola`), because the
Data Layer pairs only apps with the same id and signing key. Sign the store wear APK with the
phone's release key.

### Files (`flutter_ui/android/wear/src/main/kotlin/.../wear/`)

| File | Purpose |
| :--- | :--- |
| `WatchProtocol.kt` | Snapshot decoding and command encoding (pure org.json) |
| `PhoneLink.kt` | `PhoneTransport` interface, `SendResult`, `NoPhoneTransport`, link guard (only `parabola://`) |
| `PhoneTransportDefault.kt` | The edition's transport (FOSS: none) |
| `SkyCalc.kt` | On-watch Sun, Moon, lunations, sunrise and sunset, planetary hours |
| `WatchData.kt` | `WatchStore` (snapshot, location) and `Glance` (localized lines, states) |
| `ParabolaTileService.kt` | The Tile; one clickable box whose description is the whole glance |
| `Complications.kt` | Moon (short, long, ranged = illumination) and planetary hour (short, long) |
| `WatchActivity.kt` | List, actions, follow list, location button, live-region status |
| `res/values{,-es}/strings.xml` | All words, including sign, planet and phase names |

### Build and test

```bash
scripts/test_watch_protocol.sh            # Rust + Kotlin + Swift protocol tests
cd flutter_ui/android && ./gradlew :wear:assembleDebug   # flutter_ui/build/wear/outputs/apk/debug/wear-debug.apk
```

On a Wear OS emulator (needs a Wear system image, for example
`sdkmanager "system-images;android-34;android-wear;x86_64"`):

```bash
avdmanager create avd -n wear34 -k "system-images;android-34;android-wear;x86_64" -d wearos_small_round
emulator -avd wear34 -no-window -no-audio &
adb -s emulator-5554 wait-for-device
adb -s emulator-5554 install -r flutter_ui/build/wear/outputs/apk/debug/wear-debug.apk
adb -s emulator-5554 shell am start -n science.deptoftheunseen.parabola/.wear.WatchActivity
adb -s emulator-5554 shell am broadcast -a com.google.android.wearable.app.DEBUG_SURFACE \
  --es operation add-tile --ecn component science.deptoftheunseen.parabola/.wear.ParabolaTileService
adb -s emulator-5554 shell settings put secure enabled_accessibility_services \
  com.google.android.marvin.talkback/com.google.android.marvin.talkback.TalkBackService
```

To try phone data in the FOSS build, write `tests/fixtures/watch/snapshot_v1.json` into
`shared_prefs/parabola_watch_v1.xml` (key `snapshot_json`) with `adb shell run-as
science.deptoftheunseen.parabola`. There is deliberately no exported receiver for this, because
any app could then inject data.

## Apple Watch

* **iPhone** (`Runner/ParabolaPlatformPlugin.swift`, `ParabolaWatchLink`). The session starts at
  launch. `writeWidgetTimelineBundle` sends `payload["watch"]` with
  `updateApplicationContext(["watchJson": Data])` (newest wins). Commands arrive as
  `["cmd": json]` by `sendMessage` or `transferUserInfo` and are queued in `UserDefaults` for Dart
  (`consumeWatchCommands`). iOS never lets a watch bring the iPhone app to the front, so "show on
  iPhone" takes effect when PARABOLA is next opened there; the watch says so.
* **Watch app** (`ParabolaWatch/ParabolaWatchApp.swift`). Stores the context in the watch's own App
  Group container (`group.science.deptoftheunseen.parabola`; the iPhone's container is not shared),
  also from `.backgroundTask(.watchConnectivity)`, and reloads the complications. A SwiftUI `List`
  with header labels, spoken values, the actions, and the follow list. `WatchPhoneLink` is the
  `PhoneTransport`: `sendMessage` when reachable, else `transferUserInfo` (queued).
* **Complications** (`ParabolaWatchWidgets/ParabolaWatchWidgets.swift`, WidgetKit, watchOS 9+):
  Moon (illumination gauge around "TAU 18°", corner, inline, rectangular), planetary hour (lord and
  end time), next event (lunation and transit). Each is one accessibility element. One timeline
  entry per snapshot tick, so the hour flips on time without waking the app.
* **Shared** (add to both watch targets): `ParabolaWatchGlance.swift` (pure Foundation: protocol,
  states, localization), `ParabolaWatchStore.swift` (App Group file `Watch/watch_snapshot.json`),
  `{en,es}.lproj/Localizable.strings`. `Tests/GlanceSelfTest.swift` is not in any target; it runs
  from `scripts/test_watch_protocol.sh`.

### Xcode steps (macOS)

`Runner.xcodeproj/project.pbxproj` is deliberately unchanged, as for the existing
`ParabolaWidgetsExtension`: a hand-edited project file that cannot be opened to check it is riskier
than these steps.

1. Open `flutter_ui/ios/Runner.xcworkspace`.
2. **File → New → Target → watchOS → App**, product `ParabolaWatch`, SwiftUI, **Watch App for
   Existing iOS App** (companion `Runner`), bundle id `science.deptoftheunseen.parabola.watchkitapp`.
   Delete the generated app and `ContentView.swift`; add `ParabolaWatchApp.swift`,
   `ParabolaWatchGlance.swift`, `ParabolaWatchStore.swift` and both `Localizable.strings`. Set
   **Info.plist File** to `ParabolaWatch/Info.plist`. Do not add `Tests/`.
3. **File → New → Target → watchOS → Widget Extension**, name `ParabolaWatchWidgets`, embedded in
   ParabolaWatch, no configuration intent, bundle id
   `science.deptoftheunseen.parabola.watchkitapp.widgets`. Replace its Swift with
   `ParabolaWatchWidgets.swift`; also give this target `ParabolaWatchGlance.swift`,
   `ParabolaWatchStore.swift` and the strings (File Inspector → Target Membership). Set **Info.plist
   File** to `ParabolaWatchWidgets/Info.plist`.
4. Both watch targets: **watchOS Deployment Target 9.0**, **Swift Language Version 5** (as Runner),
   Localizations English and Spanish.
5. **Signing & Capabilities**: **App Groups** → `group.science.deptoftheunseen.parabola` on both
   watch targets (**Code Signing Entitlements** → the `.entitlements` in each folder); Runner needs
   the same group for the iPhone widgets (`ParabolaWidgetsExtension/README.md`). Register the group
   and both bundle ids in the developer account.
6. Runner needs no new capability for WatchConnectivity; the framework links automatically.
7. Check **Runner → Build Phases → Embed Watch Content** lists `ParabolaWatch.app`.
8. Build `Runner` for a paired iPhone + Watch simulator. Save a widget in Widget Studio (this
   syncs), add a PARABOLA complication, turn on VoiceOver: each complication reads as one sentence.
   Tap Refresh and a chart in the follow list on the watch, then open the iPhone app: the snapshot
   should come back with that chart.

## Chart wheel and other rendered images

The snapshot and the phone widgets are renderer-agnostic: rows of text plus optional pictures.
The rendered chart wheel (`src/widget_wheel.rs`) is wired in as follows:

* **Watch:** `compute_watch_snapshot_in_root` (`src/watch.rs`) fills `images["chart_wheel"]` with a
  200 px dark PNG (about 15 KB) and the spoken `description`. Watches that don't know the key
  ignore it. The watch surfaces don't draw it yet.
* **Phone home-screen widgets:** see `docs/LIVE_CHART_WIDGET.md`, "Mobile widgets". Android
  renders on demand through JNI (`ChartWheelWidget.kt`). iOS shows a timeline that the app
  pre-renders (`ParabolaChartWheelWidget` in `ParabolaWidgetsBundle.swift`).

## Verified vs untested

| Item | Status |
| :--- | :--- |
| `src/watch.rs` (snapshot, states, privacy, follow, commands, fixtures) | 3 Rust tests pass |
| Planetary-hour ticks (`src/widgets.rs`) | Test passes and fails without the change |
| Wear module, FOSS | Builds; `WatchProtocolTest` (4, includes the fake-transport test) and `SkyCalcTest` (3) pass |
| Wear module with store overlay | Builds (listener, Data Layer transport, `play-services-wearable`, `wear-remote-interactions`) |
| Phone store files (`WatchSync.kt`, `ParabolaPhoneListenerService.kt`) | Not compiled (needs a full store-edition build) |
| Dart wiring | `flutter analyze` clean; phone debug APK builds |
| Wear OS on a device or emulator | Not run: no Wear OS system image installed |
| Apple Watch targets, iPhone link | Written only; `ParabolaWatchGlance.swift` self-tested with `swiftc` on Linux |

## Known limits

* Phone-provided lines (lunation detail, transit, retrogrades) are English, as on the phone widgets.
* Planetary-hour ticks cover the solar day up to the next sunrise; after that the timeline is hourly.
* Commands wait while the phone app is closed (both platforms). Store-edition Wear "open" starts the
  phone app directly.
* The Wear app reads its location when the app opens, not in the background.
