import Cocoa
import FlutterMacOS

class MainFlutterWindow: NSWindow {
  private var widgetChannel: FlutterMethodChannel?

  /// Desktop chart widget mode (`--parabola-widget[=<id>]`), see docs/LIVE_CHART_WIDGET.md.
  private static var isWidgetMode: Bool {
    CommandLine.arguments.contains { $0 == "--parabola-widget" || $0.hasPrefix("--parabola-widget=") }
  }

  // Borderless windows refuse key status by default; the widget needs keyboard access.
  override var canBecomeKey: Bool { true }

  override func awakeFromNib() {
    let flutterViewController = FlutterViewController()
    let windowFrame = self.frame
    self.contentViewController = flutterViewController
    self.setFrame(windowFrame, display: true)

    RegisterGeneratedPlugins(registry: flutterViewController)
    ParabolaMacPlatformPlugin.register(
      with: flutterViewController.registrar(forPlugin: "ParabolaMacPlatformPlugin")
    )
    if MainFlutterWindow.isWidgetMode {
      setUpWidgetMode(flutterViewController)
    }

    super.awakeFromNib()
  }

  private func setUpWidgetMode(_ controller: FlutterViewController) {
    styleMask = [.borderless]
    isOpaque = false
    backgroundColor = .clear
    hasShadow = false
    controller.backgroundColor = .clear
    // Just above the desktop picture, on every Space, out of Mission Control / Cmd-Tab.
    level = NSWindow.Level(rawValue: Int(CGWindowLevelForKey(.desktopWindow)) + 1)
    collectionBehavior = [.canJoinAllSpaces, .stationary, .ignoresCycle]
    NSApp.setActivationPolicy(.accessory)  // no Dock icon
    setContentSize(NSSize(width: 360, height: 360))

    let channel = FlutterMethodChannel(
      name: "parabola/desktop_widget", binaryMessenger: controller.engine.binaryMessenger)
    channel.setMethodCallHandler { [weak self] call, result in
      guard let self = self else { return }
      let a = call.arguments as? [String: Any] ?? [:]
      switch call.method {
      case "configure":
        self.configureWidget(a)
        result("desktop_level")
      default:
        result(FlutterMethodNotImplemented)
      }
    }
    widgetChannel = channel
  }

  private func configureWidget(_ args: [String: Any]) {
    let w = CGFloat(args["width"] as? Int ?? 360)
    let h = CGFloat(args["height"] as? Int ?? 360)
    let mx = CGFloat(args["marginX"] as? Int ?? 48)
    let my = CGFloat(args["marginY"] as? Int ?? 48)
    let anchor = args["anchor"] as? String ?? "top_right"
    let idx = args["monitor"] as? Int ?? -1
    let screens = NSScreen.screens
    guard let screen = (idx >= 0 && idx < screens.count) ? screens[idx] : NSScreen.main else { return }
    let vf = screen.visibleFrame  // origin bottom-left
    let x: CGFloat = anchor.contains("left") ? vf.minX + mx
      : anchor.contains("right") ? vf.maxX - w - mx : vf.midX - w / 2
    let y: CGFloat = anchor.contains("top") ? vf.maxY - h - my
      : anchor.contains("bottom") ? vf.minY + my : vf.midY - h / 2
    setFrame(NSRect(x: x, y: y, width: w, height: h), display: true)
    orderFront(nil)
  }
}
