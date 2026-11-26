# PARABOLA macOS WidgetKit Extension

Provides macOS Notification Center / Desktop widgets (`systemSmall`, `systemMedium`, `systemLarge`) reading `group.org.deptoftheunseen.PARABOLA/Widgets/widget_timeline.json`.

## Wiring in Xcode (macOS)
1. Open `flutter_ui/macos/Runner.xcworkspace`.
2. Add a **Widget Extension** target named `ParabolaWidgetsExtension` (Bundle ID `org.deptoftheunseen.PARABOLA.Widgets`) and replace its sources with `ParabolaMacWidgetsBundle.swift` and `Info.plist`.
3. Enable **App Groups** (`group.org.deptoftheunseen.PARABOLA`) on both `Runner` and the extension target.
