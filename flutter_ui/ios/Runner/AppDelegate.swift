import Flutter
import UIKit
#if canImport(AppIntents)
import AppIntents
#endif

@main
@objc class AppDelegate: FlutterAppDelegate, FlutterImplicitEngineDelegate {
  override func application(
    _ application: UIApplication,
    didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]?
  ) -> Bool {
    ParabolaPlatformManager.shared.configureVaultEnvironment()
    return super.application(application, didFinishLaunchingWithOptions: launchOptions)
  }

  func didInitializeImplicitFlutterEngine(_ engineBridge: FlutterImplicitEngineBridge) {
    GeneratedPluginRegistrant.register(with: engineBridge.pluginRegistry)
    if let registrar = engineBridge.pluginRegistry.registrar(forPlugin: "ParabolaPlatformPlugin") {
      ParabolaPlatformManager.register(with: registrar)
    } else {
      ParabolaPlatformManager.shared.register(messenger: engineBridge.applicationRegistrar.messenger())
    }
  }
}

#if canImport(AppIntents)
@available(iOS 16.0, *)
struct CastChartAppIntent: AppIntent {
  static var title: LocalizedStringResource = "Cast Birth Chart in PARABOLA"
  static var description = IntentDescription(
    "Open or cast an astrology chart in PARABOLA from birth date, time, and location."
  )
  static var openAppWhenRun: Bool = true

  @Parameter(title: "Subject Name", default: "Quick Chart")
  var name: String

  @Parameter(title: "Birth Date (YYYY-MM-DD)")
  var birthDate: String

  @Parameter(title: "Birth Time (HH:MM)")
  var birthTime: String?

  @Parameter(title: "Location")
  var location: String?

  @Parameter(title: "UTC Offset (e.g. -05:00)")
  var utcOffset: String?

  @Parameter(title: "Notes")
  var notes: String?

  @MainActor
  func perform() async throws -> some IntentResult {
    if var comps = URLComponents(string: "parabola://v1/cast") {
      var items = [
        URLQueryItem(name: "name", value: name),
        URLQueryItem(name: "date", value: birthDate),
      ]
      if let t = birthTime, !t.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
        items.append(URLQueryItem(name: "time", value: t))
      }
      if let loc = location, !loc.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
        items.append(URLQueryItem(name: "location", value: loc))
      }
      if let off = utcOffset, !off.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
        items.append(URLQueryItem(name: "offset", value: off))
      }
      if let n = notes, !n.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
        items.append(URLQueryItem(name: "notes", value: n))
      }
      comps.queryItems = items
      if let url = comps.url {
        _ = ParabolaPlatformManager.shared.handleIncomingURL(url)
      }
    }
    return .result()
  }
}

@available(iOS 16.0, *)
struct ExtractChartsTextAppIntent: AppIntent {
  static var title: LocalizedStringResource = "Extract Astrology Charts in PARABOLA"
  static var description = IntentDescription(
    "Parse one or many birth dates, times, and locations from shared text or webpage content into PARABOLA."
  )
  static var openAppWhenRun: Bool = true

  @Parameter(title: "Birth Data or Page Text")
  var rawText: String

  @MainActor
  func perform() async throws -> some IntentResult {
    if var comps = URLComponents(string: "parabola://v1/extract") {
      comps.queryItems = [URLQueryItem(name: "text", value: rawText)]
      if let url = comps.url {
        _ = ParabolaPlatformManager.shared.handleIncomingURL(url)
      }
    }
    return .result()
  }
}

@available(iOS 17.0, *)
struct ParabolaAppShortcutsProvider: AppShortcutsProvider {
  static var appShortcuts: [AppShortcut] {
    AppShortcut(
      intent: CastChartAppIntent(),
      phrases: [
        "Cast a chart in \(.applicationName)",
        "Open birth chart in \(.applicationName)",
      ],
      shortTitle: "Cast Chart",
      systemImageName: "sparkles"
    )
    AppShortcut(
      intent: ExtractChartsTextAppIntent(),
      phrases: [
        "Extract charts in \(.applicationName)",
        "Import birth data in \(.applicationName)",
      ],
      shortTitle: "Extract Charts",
      systemImageName: "tray.and.arrow.down"
    )
  }
}
#endif
