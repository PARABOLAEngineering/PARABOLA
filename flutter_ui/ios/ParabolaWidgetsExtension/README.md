# PARABOLA iOS WidgetKit Extension

Provides Home Screen (`systemSmall`, `systemMedium`, `systemLarge`) and Lock Screen (`accessoryInline`, `accessoryCircular`, `accessoryRectangular`) WidgetKit widgets fed by `group.science.deptoftheunseen.parabola/Widgets/widget_timeline.json`.

## Wiring in Xcode (macOS)
1. Open `flutter_ui/ios/Runner.xcworkspace`.
2. **File -> New -> Target -> Widget Extension** named `ParabolaWidgetsExtension` (Bundle ID `science.deptoftheunseen.parabola.Widgets`).
3. Replace its generated Swift/Info.plist with `ParabolaWidgetsBundle.swift` and `Info.plist` in this folder. Set its **iOS Deployment Target to 15.0** (Xcode defaults new targets to the newest iOS, which would hide the extension on every older device).
4. Add **App Groups** (`group.science.deptoftheunseen.parabola`) to both `Runner` and `ParabolaWidgetsExtension`.
5. `ParabolaPlatformPlugin.swift` already writes synced JSON timelines to the shared container and reloads `WidgetCenter.shared.reloadAllTimelines()`.

## Chart wheel widget
`ParabolaChartWheelWidget` (same file, same target) shows pre-rendered chart-wheel frames from
`group.science.deptoftheunseen.parabola/Widgets/chart_wheel/` (`index.json` plus `<i>_light.png` /
`<i>_dark.png`), written by the app (`ChartWheelWidgetSync` → `setChartWheelFrames`). Families:
`systemLarge`, plus `systemExtraLarge` on iPad. Extra Xcode step:

6. Add `en.lproj/Localizable.strings` and `es.lproj/Localizable.strings` from this folder to the
   `ParabolaWidgetsExtension` target (drag both folders in, tick only that target). They hold the
   widget's name, description and placeholder. Under **Project → Info → Localizations**, make sure
   Spanish is listed.

See `docs/LIVE_CHART_WIDGET.md`, "Mobile widgets", for how live it is and why.
