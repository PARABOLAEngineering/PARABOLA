# Watch integrations: Wear OS and Apple Watch

PARABOLA puts a small, glanceable slice of the sky on the wrist: the Moon's sign and phase, the
planetary hour, the next New or Full Moon, your closest transit to your own chart, and the
retrograde count. Every surface has a plain-language description, so TalkBack and VoiceOver read
"Moon in Taurus, 18 degrees" rather than a symbol name.

| | Wear OS | Apple Watch |
| :--- | :--- | :--- |
| Code | `flutter_ui/android/wear/` (Gradle module `:wear`) | `flutter_ui/ios/ParabolaWatch/`, `flutter_ui/ios/ParabolaWatchWidgets/` |
| Surfaces | 1 Tile, 2 complications (Moon sign and phase; planetary hour), a scrolling app screen | Watch app (list), 3 WidgetKit complications (Moon, planetary hour, next event) |
| Phone link | Wearable Data Layer, **store edition only** | WatchConnectivity (always) |
| Without the phone | Computes Moon, phase, next lunation and (with a location) planetary hours on the watch | Shows "open PARABOLA on your iPhone" until the first sync |
| Languages | English, Spanish | English, Spanish |
| Built here | Yes, plus unit tests | No (Linux, no Xcode). The shared logic is type-checked and self-tested with `swiftc` |

## Data: one snapshot, written with the phone widgets

`WidgetSyncService.syncBundles` (`flutter_ui/lib/services/widget_sync_service.dart`) already writes
the `parabola-widget-v1` payload that the Android AppWidgets and the iOS WidgetKit extension read.
It now adds one key, `watch`, a compact `parabola-watch-v1` timeline computed by the same Rust
call (`computeWidgetTimeline`) with six slots:

```json
{
  "schemaVersion": "parabola-watch-v1",
  "entries": [
    { "t": "2026-06-15T16:00:00Z",
      "rows": {
        "moon_pos":        ["18° TAU 42′", "Rohini P2"],
        "moon_phase":      ["Waxing Gibbous (64%)", "Shukla Navami"],
        "planetary_hour":  ["Venus Hr · Moon Day", "Diurnal #3 · 42m left (10:15–11:20)"],
        "next_lunation":   ["Full Moon (in 4.2d)", "Sagittarius · Jun 19 14:20"],
        "tightest_transit":["Mars square Sun", "Orb 0.42° (Applying)"],
        "retrograde_list": ["2 Rx", "☿ Mercury · ♄ Saturn"] } }
  ]
}
```

* **Your chart.** The transit row uses the chart marked as yourself (`subjectDesignation == "self"`,
  the same rule Media Studio uses). The default widget privacy mode applies: while the vault is
  locked the row reads "Vault Locked" instead of a transit. Without a self chart it reads
  "Link a natal chart".
* **Timing.** Entries are the core's widget timeline: hourly ticks plus sunrise, sunset and Rahu Kaal
  boundaries. Because a planetary hour is a twelfth of the day or night rather than a clock hour,
  `compute_widget_timeline_in_root` (`src/widgets.rs`) now also ticks at every planetary-hour
  boundary up to the next sunrise whenever a widget shows the `planetary_hour` slot. The watch picks
  the entry in force now; an entry more than 90 minutes old with no later one counts as stale.
* **Schedule.** The snapshot is refreshed whenever the phone widgets are (Widget Studio save or
  delete), and every watch surface re-reads it on the phone widgets' 15-minute cadence (Tile freshness
  interval, complication `UPDATE_PERIOD_SECONDS = 900`, WidgetKit `.after(15 min)` when empty).
* **Size.** About 5 KB for a full day, well inside the Data Layer's 100 KB item limit and the
  WatchConnectivity application-context limit.

## Wear OS

### The GMS decision

The phone-to-watch channel on Wear OS is the Wearable Data Layer, which lives in Google Play
Services. The FOSS build must stay free of Play Services (`scripts/verify_release_readiness.sh`
scans the manifest and the DEX for `com.google.android.gms`). Options considered:

1. **Data Layer everywhere.** Rejected: puts GMS into the FOSS phone APK.
2. **A GMS-free channel** (Bluetooth RFCOMM socket, LAN sync). Rejected for now: needs the Nearby
   Devices permission or a running phone app, and none of it can be tested on an emulator.
3. **Chosen: a standalone-capable watch app, with the Data Layer added only by the store overlay.**

So:

* **FOSS (repository default).** `flutter_ui/android/app/.../WatchSync.kt` is a no-op. The Wear app
  computes what is pure geometry on the watch (`SkyCalc.kt`): Moon sign and degree, phase and
  illumination, and the next New or Full Moon, from public textbook series (Meeus,
  *Astronomical Algorithms*, ch. 25 and 47, the 25 largest lunar terms; this is not Swiss
  Ephemeris code). The Moon is within about 0.05° of the core, so a sign change is shown within
  about six minutes of the phone. Planetary hours need sunrise and sunset, so they need a location:
  the app screen offers "Use the watch location for planetary hours" (coarse location, platform
  `LocationManager`, no fused provider). Transits and retrogrades need the phone, so they are
  absent in FOSS.
* **Store edition.** `scripts/apply_store_edition.sh` (phone overlay, not `--desktop`) copies
  `editions/store/android/WatchSync.kt` over the no-op (it puts the `watch` object at Data Layer
  path `/parabola/watch`), copies `editions/store/wear/ParabolaDataListenerService.kt` into the wear
  module, registers it in the wear manifest, and adds
  `com.google.android.gms:play-services-wearable:20.0.1` to both modules. `--restore` puts every
  file back and deletes the listener. When a snapshot entry covers now, the watch uses it for the
  planetary hour (phone location, full core), next lunation (names eclipses), transit and
  retrogrades. The Moon line always comes from the watch, so it is localized.

The trade-off: FOSS watch users get the Moon, the lunations and (with a location) the hours, but
not their personal transits.

The wear module never carries GMS in its default build, and it is a separate APK, so the phone
APK's readiness checks are unaffected. The wear APK uses the phone's application id
(`science.deptoftheunseen.parabola`), because the Data Layer only pairs apps with the same id and
signing key: sign the store wear APK with the phone's release key.

### Files

| File | Purpose |
| :--- | :--- |
| `wear/build.gradle.kts` | AGP 9 built-in Kotlin, minSdk 30 (Wear OS 3), androidx Tiles 1.6 / ProtoLayout 1.4 / complications data source 1.3 |
| `SkyCalc.kt` | On-watch Sun, Moon, lunations, sunrise and sunset, planetary hours |
| `WatchData.kt` | `WatchStore` (snapshot and location in SharedPreferences) and `Glance` (merges snapshot and on-watch values into localized lines) |
| `ParabolaTileService.kt` | The Tile: five lines, one clickable box whose semantics description is the whole glance |
| `Complications.kt` | Moon (short text, long text, ranged value = illumination) and planetary hour (short, long) |
| `WatchActivity.kt` | Scrolling list (labels are accessibility headings), location button, polite live region for its result |
| `res/values{,-es}/strings.xml` | All words, including sign, planet and phase names |
| `src/test/.../SkyCalcTest.kt` | Meeus worked examples, January 2024 lunations, New York sunrise and planetary hours, polar day |

Values that come from the phone (lunation detail, transit, retrogrades) are the core's English
strings, as on the phone widgets; glyphs are stripped before display and speech.

### Build and test

```bash
cd flutter_ui/android
./gradlew :wear:assembleDebug :wear:testDebugUnitTest   # APK: flutter_ui/build/wear/outputs/apk/debug/wear-debug.apk
```

On a Wear OS emulator (needs a Wear system image, for example
`sdkmanager "system-images;android-34;android-wear;x86_64"`):

```bash
avdmanager create avd -n wear34 -k "system-images;android-34;android-wear;x86_64" -d wearos_small_round
emulator -avd wear34 -no-window -no-audio &
adb -s emulator-5554 wait-for-device
adb -s emulator-5554 install -r flutter_ui/build/wear/outputs/apk/debug/wear-debug.apk
adb -s emulator-5554 shell am start -n science.deptoftheunseen.parabola/.wear.WatchActivity
# Show the Tile (Wear OS 4+):
adb -s emulator-5554 shell am broadcast -a com.google.android.wearable.app.DEBUG_SURFACE \
  --es operation add-tile --ecn component science.deptoftheunseen.parabola/.wear.ParabolaTileService
# Turn on TalkBack and swipe through the Tile and the app:
adb -s emulator-5554 shell settings put secure enabled_accessibility_services \
  com.google.android.marvin.talkback/com.google.android.marvin.talkback.TalkBackService
```

To try phone data without the store edition, write a snapshot into the watch's preferences:
`adb shell run-as science.deptoftheunseen.parabola` and edit
`shared_prefs/parabola_watch_v1.xml` (key `snapshot_json`). There is deliberately no exported
receiver for this, because any app could then inject data.

## Apple Watch

### Design

* **iPhone.** `writeWidgetTimelineBundle` in `Runner/ParabolaPlatformPlugin.swift` already writes the
  payload to the App Group for the iPhone widgets. It now also sends `payload["watch"]` to the watch
  with `WCSession.updateApplicationContext(["watchJson": Data])` (newest value wins; delivered when
  the watch can take it). The session is activated lazily on the first sync.
* **Watch app** (`ParabolaWatch/ParabolaWatchApp.swift`). Receives the context (also through
  `.backgroundTask(.watchConnectivity)` when woken in the background), stores it in the **watch's**
  App Group container (same identifier, `group.science.deptoftheunseen.parabola`; the iPhone's
  container is not shared with the watch), and reloads the complications. Its screen is a SwiftUI
  `List`: each label is a header and each value has a spoken label.
* **Complications** (`ParabolaWatchWidgets/ParabolaWatchWidgets.swift`, WidgetKit, watchOS 9+):
  * Moon: circular gauge of illumination around "TAU 18°", corner, inline, rectangular.
  * Planetary hour: ruling planet and end time; inline and rectangular show the full line.
  * Next event: next lunation and your closest transit (inline, rectangular).
  Each is a single accessibility element with a plain-language label. The timeline has one entry per
  snapshot tick, so the hour flips at the boundary without waking the app.
* **Shared code** (add to both watch targets): `ParabolaWatchGlance.swift` (pure Foundation: parses the
  snapshot, localizes sign, planet and phase names, strips glyphs), `ParabolaWatchStore.swift` (App
  Group file `Watch/watch_snapshot.json`), and `ParabolaWatch/{en,es}.lproj/Localizable.strings`.

### What was verified

`ParabolaWatchGlance.swift` compiles with `swiftc` 6.4 on Linux and passes a self-test (parsing,
current-entry selection, staleness, glyph stripping). The SwiftUI, WidgetKit and WatchConnectivity
files, the iPhone plugin change, and the Info.plists have **not** been compiled; Xcode is not
available here. The plists and entitlements are well-formed XML.

### Xcode steps (macOS)

`Runner.xcodeproj/project.pbxproj` is deliberately unchanged, as for the existing
`ParabolaWidgetsExtension`: a hand-edited project file that cannot be opened to check it is riskier
than these steps.

1. Open `flutter_ui/ios/Runner.xcworkspace`.
2. **File → New → Target → watchOS → App**. Product name `ParabolaWatch`, interface SwiftUI,
   **Watch App for Existing iOS App**, companion `Runner`. Bundle id
   `science.deptoftheunseen.parabola.watchkitapp`. Delete the generated `ContentView.swift` and
   app file; add `ParabolaWatch/ParabolaWatchApp.swift`, `ParabolaWatchGlance.swift`,
   `ParabolaWatchStore.swift` and both `Localizable.strings` (choose "Create groups", target
   ParabolaWatch). Set **Info.plist File** to `ParabolaWatch/Info.plist`.
3. **File → New → Target → watchOS → Widget Extension**. Name `ParabolaWatchWidgets`, embed in
   ParabolaWatch, no configuration intent. Bundle id
   `science.deptoftheunseen.parabola.watchkitapp.widgets`. Replace its generated Swift with
   `ParabolaWatchWidgets/ParabolaWatchWidgets.swift`; add `ParabolaWatchGlance.swift`,
   `ParabolaWatchStore.swift` and the two `Localizable.strings` to this target as well (File
   Inspector → Target Membership). Set **Info.plist File** to `ParabolaWatchWidgets/Info.plist`.
4. Both watch targets: **watchOS Deployment Target 9.0**, **Swift Language Version 5** (as Runner),
   Localizations English and Spanish (Project → Info → Localizations).
5. **Signing & Capabilities**: add **App Groups** → `group.science.deptoftheunseen.parabola` to
   ParabolaWatch and ParabolaWatchWidgets (point **Code Signing Entitlements** at the
   `.entitlements` files in each folder). Runner needs the same group for the iPhone widgets (see
   `ParabolaWidgetsExtension/README.md`). Register the App Group and the two new bundle ids in the
   developer account.
6. Runner needs no new capability for WatchConnectivity; the framework links automatically.
7. Check **Runner → Build Phases → Embed Watch Content** contains `ParabolaWatch.app` (Xcode adds
   it in step 2).
8. Build the `Runner` scheme for a paired iPhone and Watch simulator. Open PARABOLA on the iPhone,
   save a widget in Widget Studio (this triggers the sync), then add a PARABOLA complication to a
   watch face. With VoiceOver on, each complication should read as one sentence.

## Verified vs untested

| Item | Status |
| :--- | :--- |
| Rust planetary-hour ticks | `cargo test widgets::tests` passes; the new test fails without the change |
| Dart `watch` snapshot | `flutter analyze` clean; runs inside the existing widget sync |
| Wear module (FOSS) | Builds; `SkyCalcTest` passes (3 tests) |
| Wear module with store overlay | Builds with the listener and `play-services-wearable` (checked by applying the wear part temporarily) |
| Phone store `WatchSync.kt` | Not compiled (needs a full store-edition build) |
| Wear OS on a device or emulator | Not run: no Wear OS system image is installed on the build machine |
| Apple Watch targets and iPhone push | Written only; glance logic self-tested with `swiftc` on Linux |

## Known limits

* Phone-provided lines (lunation detail, transit, retrogrades) are English, as on the phone widgets.
* Planetary-hour boundary ticks cover the current solar day up to the next sunrise; after that the
  timeline is hourly until the phone syncs again.
* Without a phone snapshot the Wear app's planetary hours use the watch's last known location; it is
  read when the app opens, not in the background.
