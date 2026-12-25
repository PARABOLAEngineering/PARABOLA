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

  @Parameter(title: "Name", default: "Quick Chart")
  var name: String

  @Parameter(title: "Birth date (year-month-day)", requestValueDialog: "What is the birth date? Say the year, month and day, for example 1990-03-03.")
  var birthDate: String

  @Parameter(title: "Birth time (24-hour, hours:minutes)")
  var birthTime: String?

  @Parameter(title: "Location")
  var location: String?

  @Parameter(title: "UTC offset (for example -05:00)")
  var utcOffset: String?

  @Parameter(title: "Notes")
  var notes: String?

  @MainActor
  func perform() async throws -> some IntentResult & ProvidesDialog {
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
    return .result(dialog: "Opening the chart for \(name) in PARABOLA.")
  }
}

@available(iOS 16.0, *)
struct ExtractChartsTextAppIntent: AppIntent {
  static var title: LocalizedStringResource = "Extract Astrology Charts in PARABOLA"
  static var description = IntentDescription(
    "Parse one or many birth dates, times, and locations from shared text or webpage content into PARABOLA."
  )
  static var openAppWhenRun: Bool = true

  @Parameter(title: "Birth details or page text", requestValueDialog: "What text should I look for birth details in?")
  var rawText: String

  @MainActor
  func perform() async throws -> some IntentResult & ProvidesDialog {
    if var comps = URLComponents(string: "parabola://v1/extract") {
      comps.queryItems = [URLQueryItem(name: "text", value: rawText)]
      if let url = comps.url {
        _ = ParabolaPlatformManager.shared.handleIncomingURL(url)
      }
    }
    return .result(dialog: "Opening PARABOLA to find the birth details in that text.")
  }
}

/// Voice requests open `parabola://v1/voice/...`, which the app runs as an
/// intent and answers out loud.
@available(iOS 16.0, *)
@MainActor
private func openVoiceLink(_ action: String, _ params: [String: String?]) {
  openParabolaLink("voice/" + action, params)
}

@available(iOS 16.0, *)
@MainActor
private func openParabolaLink(_ path: String, _ params: [String: String?]) {
  guard var comps = URLComponents(string: "parabola://v1/" + path) else { return }
  let items = params.compactMap { key, value -> URLQueryItem? in
    guard let v = value?.trimmingCharacters(in: .whitespacesAndNewlines), !v.isEmpty else { return nil }
    return URLQueryItem(name: key, value: v)
  }
  comps.queryItems = items.isEmpty ? nil : items
  if let url = comps.url {
    _ = ParabolaPlatformManager.shared.handleIncomingURL(url)
  }
}

@available(iOS 16.0, *)
struct AddMeAppIntent: AppIntent {
  static var title: LocalizedStringResource = "Add My Birth Details to PARABOLA"
  static var description = IntentDescription("Save your own birth chart from your birth date, time and place.")
  static var openAppWhenRun: Bool = true

  @Parameter(title: "Birth details", requestValueDialog: "When and where were you born? For example: the 3rd of March 1990 at 7:30 pm in Lagos.")
  var details: String

  @MainActor
  func perform() async throws -> some IntentResult & ProvidesDialog {
    openVoiceLink("person", ["details": details, "me": "1"])
    return .result(dialog: "Opening PARABOLA to save your birth chart.")
  }
}

@available(iOS 16.0, *)
struct AddPersonAppIntent: AppIntent {
  static var title: LocalizedStringResource = "Add a Person to PARABOLA"
  static var description = IntentDescription("Save someone's birth chart from their name and birth details.")
  static var openAppWhenRun: Bool = true

  @Parameter(title: "Name", requestValueDialog: "What's their name?")
  var name: String

  @Parameter(title: "Birth details", requestValueDialog: "When and where were they born?")
  var details: String

  @MainActor
  func perform() async throws -> some IntentResult & ProvidesDialog {
    openVoiceLink("person", ["name": name, "details": details])
    return .result(dialog: "Opening PARABOLA to save \(name)'s chart.")
  }
}

@available(iOS 16.0, *)
struct CompatibilityAppIntent: AppIntent {
  static var title: LocalizedStringResource = "Check Compatibility in PARABOLA"
  static var description = IntentDescription("Hear how compatible you are with someone, by name. New people can be added with their birth details.")
  static var openAppWhenRun: Bool = true

  @Parameter(title: "With", requestValueDialog: "Who should I compare you with?")
  var person: String

  @Parameter(title: "Their birth details (if new)")
  var details: String?

  @MainActor
  func perform() async throws -> some IntentResult & ProvidesDialog {
    openVoiceLink("compat", ["with": person, "details": details])
    return .result(dialog: "Opening PARABOLA to compare you with \(person). It will read the result aloud.")
  }
}

@available(iOS 16.0, *)
struct SaveMomentAppIntent: AppIntent {
  static var title: LocalizedStringResource = "Save This Moment in PARABOLA"
  static var description = IntentDescription("Name and save the chart of right now, where you are, or any moment you describe.")
  static var openAppWhenRun: Bool = true

  @Parameter(title: "Name")
  var name: String?

  @Parameter(title: "When (for example, 4 July 1776 at noon)")
  var at: String?

  @Parameter(title: "Where")
  var place: String?

  @MainActor
  func perform() async throws -> some IntentResult & ProvidesDialog {
    openVoiceLink("moment", ["name": name, "at": at, "place": place])
    return .result(dialog: "Saving this moment in PARABOLA.")
  }
}

@available(iOS 16.0, *)
struct PublicFigureAppIntent: AppIntent {
  static var title: LocalizedStringResource = "Pull a Public Figure's Chart in PARABOLA"
  static var description = IntentDescription(
    "Find a public figure's birth date, time and place, then open their chart in PARABOLA."
  )
  static var openAppWhenRun: Bool = true

  @Parameter(title: "Name", requestValueDialog: "Who should I pull the chart for?")
  var name: String

  @Parameter(title: "Birth details")
  var details: String?

  @MainActor
  func perform() async throws -> some IntentResult & ProvidesDialog {
    openVoiceLink("figure", ["name": name, "details": details])
    return .result(dialog: "Pulling the chart for \(name) in PARABOLA.")
  }
}

@available(iOS 16.0, *)
struct OpenSavedChartAppIntent: AppIntent {
  static var title: LocalizedStringResource = "Open a Saved Chart in PARABOLA"
  static var description = IntentDescription(
    "Open a chart already saved in PARABOLA, by the person's name."
  )
  static var openAppWhenRun: Bool = true

  @Parameter(title: "Name", requestValueDialog: "Whose chart should I open?")
  var name: String

  @MainActor
  func perform() async throws -> some IntentResult & ProvidesDialog {
    openVoiceLink("open", ["name": name])
    return .result(dialog: "Opening \(name)'s chart in PARABOLA.")
  }
}

@available(iOS 16.0, *)
struct OpenHereAndNowAppIntent: AppIntent {
  static var title: LocalizedStringResource = "Open Here and Now in PARABOLA"
  static var description = IntentDescription("Open the chart of this moment at your location.")
  static var openAppWhenRun: Bool = true

  @MainActor
  func perform() async throws -> some IntentResult & ProvidesDialog {
    if var comps = URLComponents(string: "parabola://v1/open") {
      comps.queryItems = [URLQueryItem(name: "feature", value: "here_and_now")]
      if let url = comps.url {
        _ = ParabolaPlatformManager.shared.handleIncomingURL(url)
      }
    }
    return .result(dialog: "Opening here and now in PARABOLA.")
  }
}

/// The screens an assistant can open by name (`parabola://v1/open?feature=`).
@available(iOS 16.0, *)
enum ParabolaScreen: String, AppEnum {
  case tonight, moon, almanac, knowledge, people
  case hereAndNow = "here_and_now"

  static var typeDisplayRepresentation: TypeDisplayRepresentation = "Screen"
  static var caseDisplayRepresentations: [ParabolaScreen: DisplayRepresentation] = [
    .tonight: "Tonight's Sky",
    .moon: "The Moon",
    .almanac: "Almanac",
    .knowledge: "Knowledge Base",
    .people: "People",
    .hereAndNow: "Here and Now",
  ]
}

@available(iOS 16.0, *)
struct OpenScreenAppIntent: AppIntent {
  static var title: LocalizedStringResource = "Open a Screen in PARABOLA"
  static var description = IntentDescription("Open tonight's sky, the Moon, the almanac, the knowledge base or your people.")
  static var openAppWhenRun: Bool = true

  @Parameter(title: "Screen", requestValueDialog: "What should I open?")
  var screen: ParabolaScreen

  @MainActor
  func perform() async throws -> some IntentResult & ProvidesDialog {
    openParabolaLink("open", ["feature": screen.rawValue])
    return .result(dialog: "Opening PARABOLA.")
  }
}

@available(iOS 16.0, *)
struct SearchAppIntent: AppIntent {
  static var title: LocalizedStringResource = "Search PARABOLA"
  static var description = IntentDescription("Search your people, the techniques and the knowledge base.")
  static var openAppWhenRun: Bool = true

  @Parameter(title: "Search for", requestValueDialog: "What should I search for?")
  var query: String

  @MainActor
  func perform() async throws -> some IntentResult & ProvidesDialog {
    openParabolaLink("search", ["q": query])
    return .result(dialog: "Searching PARABOLA for \(query).")
  }
}

@available(iOS 17.0, *)
struct ParabolaAppShortcutsProvider: AppShortcutsProvider {
  // Apple allows ten.
  static var appShortcuts: [AppShortcut] {
    AppShortcut(
      intent: CompatibilityAppIntent(),
      phrases: [
        "Check compatibility in \(.applicationName)",
        "Am I compatible with someone in \(.applicationName)",
        "Are we a match in \(.applicationName)",
      ],
      shortTitle: "Compatibility",
      systemImageName: "heart.circle"
    )
    AppShortcut(
      intent: AddPersonAppIntent(),
      phrases: [
        "Add a person to \(.applicationName)",
        "Save someone's birthday in \(.applicationName)",
      ],
      shortTitle: "Add Person",
      systemImageName: "person.badge.plus"
    )
    AppShortcut(
      intent: AddMeAppIntent(),
      phrases: [
        "Add my birth details to \(.applicationName)",
        "Set up my chart in \(.applicationName)",
      ],
      shortTitle: "Add Me",
      systemImageName: "person.crop.circle.badge.plus"
    )
    AppShortcut(
      intent: SaveMomentAppIntent(),
      phrases: [
        "Save this moment in \(.applicationName)",
        "Save the chart of now in \(.applicationName)",
      ],
      shortTitle: "Save Moment",
      systemImageName: "clock.badge.checkmark"
    )
    AppShortcut(
      intent: PublicFigureAppIntent(),
      phrases: [
        "Pull the chart for a public figure in \(.applicationName)",
        "Pull up a public figure's chart in \(.applicationName)",
      ],
      shortTitle: "Public Figure",
      systemImageName: "person.text.rectangle"
    )
    AppShortcut(
      intent: OpenSavedChartAppIntent(),
      phrases: [
        "Open a saved chart in \(.applicationName)",
        "Show a saved chart in \(.applicationName)",
      ],
      shortTitle: "Open Chart",
      systemImageName: "chart.bar"
    )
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
    AppShortcut(
      intent: OpenScreenAppIntent(),
      phrases: [
        "Open \(\.$screen) in \(.applicationName)",
        "Show me \(\.$screen) in \(.applicationName)",
      ],
      shortTitle: "Open Screen",
      systemImageName: "moon.stars"
    )
    AppShortcut(
      intent: SearchAppIntent(),
      phrases: [
        "Search \(.applicationName)",
        "Search in \(.applicationName)",
      ],
      shortTitle: "Search",
      systemImageName: "magnifyingglass"
    )
  }
}
#endif
