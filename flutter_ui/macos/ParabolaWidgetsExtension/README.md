# PARABOLA macOS WidgetKit Extension

Provides macOS Notification Center / Desktop widgets (`systemSmall`, `systemMedium`, `systemLarge`) reading `group.science.deptoftheunseen.parabola/Widgets/widget_timeline.json`.

## Wiring in Xcode (macOS)
1. Open `flutter_ui/macos/Runner.xcworkspace`.
2. Add a **Widget Extension** target named `ParabolaWidgetsExtension` (Bundle ID `science.deptoftheunseen.parabola.Widgets`) and replace its sources with `ParabolaMacWidgetsBundle.swift` and `Info.plist`.
3. Enable **App Groups** (`group.science.deptoftheunseen.parabola`) on both `Runner` and the extension target.
