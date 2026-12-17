# Live chart widget

The live chart widget is a big chart wheel that stays on the desktop or the home screen. It can show a saved chart or the sky now. A saved chart can also be drawn as a bi-wheel, with the live transits on an outer ring. Every platform gets the same accessibility summary from the Rust core, so TalkBack, VoiceOver, Orca and NVDA all hear the same text.

## Core renderer (`src/widget_wheel.rs`)

Both commands go through the JSON intent bus (`src/intent.rs`).

### `RenderChartWheelPng`

Request fields (snake_case, all optional):

| field | default | meaning |
|---|---|---|
| `case_id`, `chart_id` | none | Saved chart. With no `case_id`, or with `now_sky`, the wheel shows the sky now. `chart_id` defaults to the case's first chart. |
| `now_sky` | false | Draw the sky at `jd_ut` for the user's location. Houses are drawn only when the location is real, not a fallback. |
| `transits` | false | Bi-wheel: the transits at `jd_ut` go on the outer ring. Ignored for the sky now. |
| `jd_ut` | now | When the frame is for. |
| `size` | 600 | Width and height in pixels, clamped to 120–1600. |
| `theme` | active theme | A theme id, such as `cupertino_dark`, `cupertino_light` or one of the user's themes. The default is the active theme from the UI preferences. |
| `transparent` | false | Leave the disc unfilled. The corners outside the disc are always transparent. |
| `aspects` | true | Draw aspect chords. These are natal aspects on a single wheel and transit-to-natal aspects on a bi-wheel. |
| `skip_png` | false | Return the positions and the summary only. The desktop widget uses this. |
| `privacy_mode` | `sky_only_when_locked` | The same as `WidgetConfig`. A locked vault never decodes the chart: the frame shows the sky now and sets `vault_locked`. |
| `lang` | `en` | `es` makes the summary Spanish. |

The answer is `ChartWheelRendered { frame }`, where `frame` has these fields:

* `png_base64`, `size`
* `summary`: for example, "Natal chart of Ada with transits for 14:05: Moon in Libra conjunct natal Venus, …" or "Sky now at 14:05 for Madrid: Sun in Sagittarius, …". The time is local to the user's timezone.
* `generated_jd`
* `next_change_jd`: the JD at which the fastest point drawn on the wheel will have moved about 1.5 px at its ring, and at least 0.25°. That point is the transiting Moon, or the Ascendant for a located sky-now wheel. The value is clamped to between 1 minute and 1 day after `generated_jd`. It is `null` for a static natal wheel, which never needs a refresh.
* `planets`, `cusps` (13 entries, `[1]` = ASC, empty without houses), `asc`, `mc`, `aspects`, `transit_planets`, `cross_aspects`. The `cross_aspects` field is in the AnalyzedAspect JSON format: `bodyA` is the natal body and `bodyB` is the transiting body. These fields are the inputs that `ChartWheelPainter` expects.
* `title`, `is_bi_wheel`, `has_houses`, `vault_locked`

### `RenderChartWheelTimeline`

This command takes the same request fields plus one of the following:

* `jds: [..]`: frames at those times.
* `count` and `step_minutes`: `count` frames, `step_minutes` apart.
* `count` alone: frames chained on each frame's `next_change_jd`.

A static natal chart stops after one frame. The maximum is 96 frames. The answer is `ChartWheelTimeline { frames }`. For iOS WidgetKit, use each frame's `generated_jd` as the timeline entry date.

### Performance

These numbers are for a 600 px bi-wheel in a release build on the development machine:

| stage | time per frame |
|---|---|
| Chart positions | 0.3 ms |
| Drawing and PNG encoding | 25 ms |
| Total | 25 ms |

A debug build is about 10× slower. For a sample, run `PARABOLA_WHEEL_DUMP=<dir> cargo test --lib widget_wheel::tests::perf -- --nocapture`: it writes sample PNGs to `<dir>`.

### Drawing

* The wheel uses the anti-aliased raster helpers in `crate::stickers`.
* It adds vector zodiac glyphs, coloured by the theme's element colours, and a north-node glyph.
* Planet glyphs are spread out so they don't collide, and a tick marks each planet's true degree.
* House cusps are drawn when the birth time and place are known. ASC and MC are drawn heavier in the theme's primary colour.
* Retrograde markers and the 5° ticks appear from 360 px and 300 px wide.
* On a bi-wheel, the transit glyphs use the theme's gold.

## Desktop widget (Flutter)

Launch the widget with `flutter_ui --parabola-widget=<id>`. Each widget is its own process and window with its own id. The configs live in `vault/widgets/desktop_wheels.json`, which is separate from the mobile `configs.json`, so widget sync never pushes desktop configs to phones. The intents that manage them are `ListDesktopChartWidgets`, `SaveDesktopChartWidget { widget }` and `DeleteDesktopChartWidget { id }`.

A config holds these settings:

* The chart: a case, or no case for the sky now
* Transits and aspects
* `sizePx` and `opacity`
* `refresh`: either `live`, or `interval` with `refreshSeconds`
* `anchor`: `top_left`, `top_right`, `bottom_left`, `bottom_right` or `center`
* `marginX`, `marginY` and `monitor`

In the main app, open Widget Studio and choose the widget icon in the app bar. You can also go to the route `/desktop_widgets`. That screen lists the widgets, shows whether each one is running and how its window was placed, and lets you add, edit (a running widget restarts with the new settings), start, stop or delete a widget. On Linux it also lets you add the widget to session startup.

### Inside the widget process

The code is in `lib/desktop_widget/desktop_chart_widget_app.dart`.

* `ChartWheelPainter` draws the frame from `RenderChartWheelPng` with `skip_png`.
* **Live refresh:** a 1-second tick repaints only when `next_change_jd` has passed or the minute has changed, because the summary carries the time.
* **Interval refresh:** a timer repaints every N seconds.
* Right-click or long-press opens a menu: Refresh now, Show/Hide transits, Open in PARABOLA, Widget settings, Close widget.
* **Keyboard:** Enter, Space, the Menu key or Shift+F10 opens the menu. R or F5 refreshes, and T toggles transits.
* **Screen readers:** the Semantics label is the summary text and the hint lists the keys. A widget announces only on an explicit refresh or toggle, never on a tick. `test/desktop_chart_widget_test.dart` checks this.
* **Running list:** each widget writes `$XDG_RUNTIME_DIR/parabola-widgets/<id>.json` (`{pid, mode}`). It removes the file on Close or SIGTERM. The main app reads these files to show the running widgets.

### Native window per OS

Each runner opens the special window only when `--parabola-widget` is present, so normal launches are untouched. Each runner also answers `configure` on the `parabola/desktop_widget` method channel with how it placed the window.

| OS | Behaviour | Status |
|---|---|---|
| Linux, Wayland with wlr-layer-shell | gtk-layer-shell surface on the **BOTTOM** layer (namespace `parabola-chart-widget`). Anchors and margins come from the config, keyboard mode is on-demand and there is no exclusive zone. Reports `layer_shell`. | Built and run on KDE Plasma (Wayland) |
| Linux, Wayland without layer-shell (GNOME/Mutter), or a build without gtk-layer-shell | Undecorated, skip-taskbar, skip-pager, keep-below, sticky window. The compositor decides where it goes. Reports `keep_below_unpositioned`. | Built and run (layer-shell disabled at build time, on KDE Wayland) |
| Linux, X11 | The same window, moved to the anchor or margins in the monitor's work area. Reports `keep_below`. | Built and run (XWayland) |
| Windows | `WS_POPUP` with `WS_EX_TOOLWINDOW`, so there is no taskbar button. It is pinned to `HWND_BOTTOM` (it stays there through `WM_WINDOWPOSCHANGING`), placed in the monitor's work area at that monitor's DPI, and clipped to a circle with `SetWindowRgn`, because Flutter on Windows has no per-pixel transparent window. Reports `tool_window`. | Written, not built |
| macOS | Borderless, clear, no shadow. Window level `kCGDesktopWindowLevel + 1`, collection behaviour `canJoinAllSpaces`, `stationary` and `ignoresCycle`, and activation policy `.accessory`, so it never appears in the Dock or Cmd-Tab. Reports `desktop_level`. | Written, not built |

Opacity is applied in Flutter. On Windows the window can't be translucent, so a lower opacity darkens the wheel instead.

Single instance: the Linux runner already uses `G_APPLICATION_NON_UNIQUE`, and the Windows and macOS runners have no single-instance lock, so a widget process never blocks on the main app. On macOS the main app starts a widget by running the binary directly, which makes a separate process.

### Linux compositor support

| Desktop | wlr-layer-shell | Widget placement |
|---|---|---|
| KDE Plasma 6 (Wayland) | yes | Desktop layer, anchored (verified here) |
| Sway, Hyprland, niri, COSMIC, labwc, river, Wayfire | yes | Desktop layer, anchored |
| GNOME (Mutter) | no | Fallback: borderless keep-below window that the compositor places |
| Any X11 session | n/a | Fallback: borderless keep-below window at the anchor |

The settings screen guesses which row applies from `WAYLAND_DISPLAY` and `XDG_CURRENT_DESKTOP`, and then shows the placement the running widget reported.

### Building

`linux/CMakeLists.txt` finds gtk-layer-shell with `pkg_check_modules(GTK_LAYER_SHELL IMPORTED_TARGET gtk-layer-shell-0)`. When it is found, the runner links it and defines `PARABOLA_HAVE_LAYER_SHELL`. Builds without it still work and use the fallback. The released Linux packages are built without it (`PARABOLA_DISABLE_LAYER_SHELL=1` in `scripts/build_linux_bundle.sh`), because Snap, Flatpak and Steam do not provide the library. To force the fallback, run:

```sh
cmake -DPARABOLA_DISABLE_LAYER_SHELL=ON build/linux/x64/debug && flutter build linux --debug
# Turn it back on afterwards:
cmake -DPARABOLA_DISABLE_LAYER_SHELL=OFF build/linux/x64/debug
```

### Autostart

On Linux, the **Start with my session** chip writes `~/.config/autostart/parabola-chart-widget-<id>.desktop`, or the same file under `$XDG_CONFIG_HOME`. Choosing the chip again removes the file. The entry looks like this:

```ini
[Desktop Entry]
Type=Application
Name=PARABOLA — <widget name>
Exec="/path/to/flutter_ui" --parabola-widget=<id>
NoDisplay=true
X-GNOME-Autostart-enabled=true
```

On Windows, put a shortcut to `parabola.exe --parabola-widget=<id>` in `shell:startup`. On macOS, add a Login Item that runs the binary with the same flag. Neither has a generator yet.

## Mobile widgets

One config drives every phone and tablet wheel. Open Widget Studio and choose the widget icon in the app bar, go to the route `/wheel_widget`, or tap an unconfigured widget (`parabola://v1/wheel-widget`). The screen picks the chart (the sky now or a saved case, whose first chart is used), transits and aspects, and shows a preview whose Semantics label is the frame's summary. The config holds `RenderChartWheelPng` fields (`case_id`, `chart_id`, `now_sky`, `transits`, `aspects`, `privacy_mode`). With no config, the widget shows the sky now.

Strings: Android `res/values{,-es}/chart_wheel_widget_strings.xml`, iOS `ParabolaWidgetsExtension/{en,es}.lproj/Localizable.strings`, and Flutter `lib/l10n/fragments/wheelwidget.{en,es}.json`.

### How live each platform is

| Platform | How it updates | How live |
|---|---|---|
| Android | The widget renders on demand in Kotlin, through JNI into the Rust core. | Fully live whenever the screen is on, even with the app closed. |
| iOS / iPadOS | The app pre-renders a timeline. WidgetKit swaps frames at their dates. | Live for about 12 hours after each app run. Then the last frame stays up until the app runs again. |
| Watch | `images["chart_wheel"]` in the watch snapshot | Refreshes with the phone widgets' sync. |

### Android (`ChartWheelWidget.kt`)

* **Rendering.** `ParabolaChartWheelWidgetProvider` renders every placed wheel with `ChartWheelNative.dispatch`. That is a JNI export in `src/ffi.rs` (`Java_science_deptoftheunseen_parabola_ChartWheelNative_dispatch`, Android only). It takes intent JSON bytes and returns `CommandResult` JSON bytes. It calls the same code as `dispatch_intent_json`, and the JNI function table is indexed by hand, so no `jni` crate is needed. In a cold process, `ParabolaNativeEnv.configure` sets the vault, ephemeris and catalogue environment, the same way `MainActivity` does. The rendering runs on one worker thread under `goAsync`.
* **Size.** Each widget is rendered at its own pixel size: the smaller of `OPTION_APPWIDGET_MAX_WIDTH` and `OPTION_APPWIDGET_MAX_HEIGHT`, times the density. The size is clamped to 120–720 px, and to the RemoteViews bitmap budget on small screens. `onAppWidgetOptionsChanged` re-renders at the new size. The widget is resizable from 2×2 up to the full screen width.
* **Theme.** Each update renders `cupertino_light` and `cupertino_dark`. The light bitmap goes into `layout/parabola_chart_wheel_widget.xml` and the dark one into its `layout-night` twin, so the launcher switches themes at once, with no redraw.
* **Language.** The summary is Spanish when the device language is Spanish, and English otherwise.
* **Timing.** The next redraw is the earliest `next_change_jd` of all the wheels, clamped to between 5 minutes and 6 hours. It is scheduled with `AlarmManager.setWindow(RTC, …)`, which is inexact and does not wake the device, so no exact-alarm permission is needed. The alarm goes to the existing `ParabolaWidgetAlarmReceiver` with the action `ACTION_CHART_WHEEL_TICK`. A tick that falls due while the screen is off is delivered when the device wakes, so the wheel is current as soon as the screen turns on. A static natal wheel schedules no alarm. `updatePeriodMillis` (30 minutes) is only a safety net.
* **Re-arming.** The provider also listens for `TIME_SET`, `TIMEZONE_CHANGED`, `LOCALE_CHANGED`, `BOOT_COMPLETED` and `MY_PACKAGE_REPLACED`. Each one redraws the wheel and re-arms the alarm. The app calls `refreshChartWheelWidgets` at startup (from the dashboard) and when the config is saved.
* **Battery.** The widget uses no wakelock, no foreground service and no WorkManager. A redraw is two renders, light and dark.
* **Accessibility.** The widget is one clickable element whose content description is the frame's `summary`. A tap opens `parabola://v1/cases/<case>/charts/<chart>` (or `parabola://v1/case/<case>`), or Here & Now (`parabola://v1/open?feature=here_and_now`) for the sky.
* **Privacy.** The render uses the config's `privacy_mode` (by default `sky_only_when_locked`). The widget renders in the app's process, so it shares the vault state with the app. An encrypted vault is locked whenever the app isn't running and unlocked. In that case the wheel shows the sky now with no names, and the summary begins "Vault locked". When the app unlocks the vault and runs, its startup refresh brings the natal chart back. An unencrypted vault always shows the chosen chart.
* **Tests.** `app/src/test/.../ChartWheelLogicTest.kt` covers the next-alarm clamps, the pixel-size and bitmap-budget rule, and the deep links. To run them, use `PARABOLA_SKIP_RUST_JNI=1 ./gradlew :app:testDebugUnitTest --tests '*ChartWheelLogicTest*'`. The junit and org.json dependencies are `testImplementation` only, as in `:wear`.

### iOS (`ParabolaWidgetsBundle.swift`, `ParabolaChartWheelWidget`)

The widget extension can't read the vault, because the vault isn't in the App Group, and it doesn't link the Rust core. So the app does the rendering. `ChartWheelWidgetSync.syncIosTimeline` (`lib/services/chart_wheel_widget_sync.dart`) works like this:

1. It renders a probe frame (`skip_png`) to learn how soon the wheel changes.
2. It plans the frames with `plan()`: one frame per visible change, at least 30 minutes apart, covering 12 hours, with at most 24 frames. A static natal wheel gets one frame.
3. It renders `RenderChartWheelTimeline` twice, in light and dark, at 720 px and from the same start JD, so the frames line up. The rendering runs on a background isolate (`dispatchIntentAsync`).
4. It sends `setChartWheelFrames` with `{frames: [{date (Unix ms), summary, light, dark}], deepLink}`. `writeChartWheelFrames` in `ParabolaPlatformPlugin.swift` replaces `Widgets/chart_wheel/` (`index.json`, `<i>_light.png` and `<i>_dark.png`, about 10 MB at most) and reloads that widget kind.

The `TimelineProvider` turns each frame into an entry dated `generated_jd`. It drops the frames before now and uses the reload policy `.after(last frame)`, which is at least 15 minutes away. The view picks the light or dark PNG from `colorScheme` and uses the frame's summary as its accessibility label. A tap goes to the same deep links as on Android.

The app syncs at startup, but only when a chart-wheel widget is placed (`chartWheelWidgetInstalled`, which uses `WidgetCenter.getCurrentConfigurations`), and when the config is saved. The config is stored in `UserDefaults`.

**Limitation:** iOS gives a widget no way to run app code on its own, and background refresh is not guaranteed. The frames therefore stop about 12 hours after the last app run. After that, the last frame stays up and its spoken summary still says what time it shows. Privacy follows the vault state at the time of the sync. A natal timeline rendered while the vault was unlocked stays in the App Group until the next sync, or until it expires (12 hours at most).

Xcode setup: see `ios/ParabolaWidgetsExtension/README.md`, step 6. That step adds the `en.lproj` and `es.lproj` `Localizable.strings` files to the extension target. This code was written without a Mac and has not been built.

### Watch

`compute_watch_snapshot_in_root` (`src/watch.rs`) fills `images["chart_wheel"]` with a 200 px `cupertino_dark` PNG and a `description` (the summary). The image is the followed chart with transits, or the sky now when no chart is followed or the vault is locked. It is about 15 KB. No schema bump is needed.

### Headless alternatives considered

* **Android:** WorkManager or a headless `FlutterEngine` in the receiver. Both are heavier than the JNI call, and a headless engine boots the whole Dart app.
* **iOS:** linking the Rust static library into the widget extension. The extension would still have no vault, so it could only draw the sky now. It would also be close to the extension's memory limit.
