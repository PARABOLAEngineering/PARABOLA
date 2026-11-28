# PARABOLA iOS WidgetKit Extension

Provides Home Screen (`systemSmall`, `systemMedium`, `systemLarge`) and Lock Screen (`accessoryInline`, `accessoryCircular`, `accessoryRectangular`) WidgetKit widgets fed by `group.org.deptoftheunseen.PARABOLA/Widgets/widget_timeline.json`.

## Wiring in Xcode (macOS)
1. Open `flutter_ui/ios/Runner.xcworkspace`.
2. **File -> New -> Target -> Widget Extension** named `ParabolaWidgetsExtension` (Bundle ID `org.deptoftheunseen.PARABOLA.Widgets`).
3. Replace its generated Swift/Info.plist with `ParabolaWidgetsBundle.swift` and `Info.plist` in this folder. Set its **iOS Deployment Target to 15.0** (Xcode defaults new targets to the newest iOS, which would hide the extension on every older device).
4. Add **App Groups** (`group.org.deptoftheunseen.PARABOLA`) to both `Runner` and `ParabolaWidgetsExtension`.
5. `ParabolaPlatformPlugin.swift` already writes synced JSON timelines to the shared container and reloads `WidgetCenter.shared.reloadAllTimelines()`.
