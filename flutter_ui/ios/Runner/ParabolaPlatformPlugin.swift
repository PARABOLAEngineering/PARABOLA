import AVFoundation
import AVKit
import Contacts
import ContactsUI
import EventKit
import EventKitUI
import CoreLocation
import Flutter
import LinkPresentation
import LocalAuthentication
import PhotosUI
import QuickLook
import Security
import UIKit
import UniformTypeIdentifiers
import UserNotifications
#if canImport(WidgetKit)
// Without SwiftUI, the iOS 27.3 SDK's PhotosUI+WidgetKit overlay hides PHPicker types.
import SwiftUI
import WidgetKit
#endif
#if canImport(WatchConnectivity)
import WatchConnectivity
#endif

private final class ParabolaAirDropItemSource: NSObject, UIActivityItemSource {
    let fileURL: URL
    let shareTitle: String

    init(fileURL: URL, shareTitle: String) {
        self.fileURL = fileURL
        self.shareTitle = shareTitle
        super.init()
    }

    func activityViewControllerPlaceholderItem(_ activityViewController: UIActivityViewController) -> Any {
        fileURL
    }

    func activityViewController(
        _ activityViewController: UIActivityViewController,
        itemForActivityType activityType: UIActivity.ActivityType?
    ) -> Any? {
        fileURL
    }

    func activityViewControllerLinkMetadata(_ activityViewController: UIActivityViewController) -> LPLinkMetadata? {
        let meta = LPLinkMetadata()
        meta.title = shareTitle
        meta.url = fileURL
        if let icon = UIImage(named: "LaunchImage") {
            meta.iconProvider = NSItemProvider(object: icon)
        }
        return meta
    }
}

/// Native iOS integration manager for PARABOLA's `science.deptoftheunseen.parabola/platform`
/// MethodChannel: Photo Library & Files document picking, AVFoundation+CoreImage
/// QR scanner, OS Share Sheet & AirDrop (`.parabola` bundles), QuickLook viewer,
/// external AirPlay/HDMI wide-display secondary FlutterEngine, and incoming
/// `parabola://` / AirDrop handling.
final class ParabolaPlatformManager: NSObject,
    FlutterPlugin,
    FlutterSceneLifeCycleDelegate,
    UIDocumentPickerDelegate,
    PHPickerViewControllerDelegate,
    QLPreviewControllerDataSource,
    CNContactPickerDelegate,
    UNUserNotificationCenterDelegate,
    EKEventEditViewDelegate
{
    static let shared = ParabolaPlatformManager()
    static let channelName = "science.deptoftheunseen.parabola/platform"
    static let externalStageChannelName = "science.deptoftheunseen.parabola/external_stage"

    private var channel: FlutterMethodChannel?
    private var audioChannel: FlutterMethodChannel?
    private var audioPlayer: AVAudioPlayer?
    private var initialIncomingPayload: [String: Any]?
    private let speech = AVSpeechSynthesizer()

    private var pendingPickResult: FlutterResult?
    private var pendingExportResult: FlutterResult?
    private var pendingContactPickResult: FlutterResult?
    private var activeQuickLookUrl: URL?

    private var externalWindow: UIWindow?
    private var externalEngine: FlutterEngine?
    private var externalStageChannel: FlutterMethodChannel?
    private var latestStageStateJson: String = "{}"
    private var screenObserversInstalled = false
    private var suppressExternalDisplay = false
    private let arSkyBridge = ParabolaArSkyBridge()
    private var activeLocationRequesters: [ParabolaLocationRequester] = []

    private override init() {
        super.init()
    }

    static func register(with registrar: FlutterPluginRegistrar) {
        shared.configureEphemerisBlobEnv()
        shared.register(registrar: registrar)
        #if canImport(WatchConnectivity)
        // Commands from the Apple Watch (refresh, open, follow) tell Dart to drain the queue.
        ParabolaWatchLink.shared.onCommand = {
            shared.channel?.invokeMethod("onWatchCommands", arguments: nil)
        }
        ParabolaWatchLink.shared.start()
        #endif
    }

    /// Points Rust's zero-copy mmap loader at either an upgraded user-installed
    /// `Application Support/ephe/ephe_blob.bin` (excluded from iCloud backup) or
    /// the app-bundle `ephe_blob.{bin,ephe}` resource.
    func configureEphemerisBlobEnv() {
        let fm = FileManager.default
        if let appSupport = fm.urls(for: .applicationSupportDirectory, in: .userDomainMask).first {
            let epheDir = appSupport.appendingPathComponent("ephe", isDirectory: true)
            let extBlob = epheDir.appendingPathComponent("ephe_blob.bin", isDirectory: false)
            if fm.fileExists(atPath: extBlob.path) {
                var dirValues = URLResourceValues()
                dirValues.isExcludedFromBackup = true
                var mutableDir = epheDir
                try? mutableDir.setResourceValues(dirValues)
                setenv("PARABOLA_EPHE_BLOB_PATH", extBlob.path, 1)
                unsetenv("PARABOLA_EPHE_BLOB_OFFSET")
                unsetenv("PARABOLA_EPHE_BLOB_LEN")
                return
            }
        }
        if let bundledPath = Bundle.main.path(forResource: "ephe_blob", ofType: "bin")
            ?? Bundle.main.path(forResource: "ephe_blob", ofType: "ephe")
        {
            setenv("PARABOLA_EPHE_BLOB_PATH", bundledPath, 1)
            unsetenv("PARABOLA_EPHE_BLOB_OFFSET")
            unsetenv("PARABOLA_EPHE_BLOB_LEN")
        }
    }

    /// Ensures `<Documents>/PARABOLA_VAULT/cases` exists, sets `PARABOLA_VAULT_DIR`
    /// and `HOME` for Rust's Case Vault & `init_astrology_engine` fallback, and
    /// keeps all 14 `extern "C"` Rust FFI symbols reachable for Dart `DynamicLibrary.process()`.
    func configureVaultEnvironment() {
        _ = parabola_retain_ffi_symbols()
        configureEphemerisBlobEnv()
        let fm = FileManager.default
        if let docs = fm.urls(for: .documentDirectory, in: .userDomainMask).first {
            let vault = docs.appendingPathComponent("PARABOLA_VAULT", isDirectory: true)
            let cases = vault.appendingPathComponent("cases", isDirectory: true)
            try? fm.createDirectory(at: cases, withIntermediateDirectories: true)
            setenv("PARABOLA_VAULT_DIR", vault.path, 1)
            setenv("HOME", docs.path, 1)
        }
    }

    func register(registrar: FlutterPluginRegistrar) {
        register(messenger: registrar.messenger())
        arSkyBridge.register(registrar: registrar)
        registrar.addApplicationDelegate(self)
        registrar.addSceneDelegate(self)
    }

    /// Audio Studio preview: play(path, startMs), stop(), position() in ms (0 when idle).
    private func handleAudioCall(_ call: FlutterMethodCall, result: @escaping FlutterResult) {
        switch call.method {
        case "play":
            guard let args = call.arguments as? [String: Any], let path = args["path"] as? String else {
                result(FlutterError(code: "BAD_ARGS", message: "path is required", details: nil))
                return
            }
            let startMs = (args["startMs"] as? NSNumber)?.doubleValue ?? 0
            audioPlayer?.stop()
            audioPlayer = nil
            do {
                try AVAudioSession.sharedInstance().setCategory(.playback)
                try AVAudioSession.sharedInstance().setActive(true)
                let player = try AVAudioPlayer(contentsOf: URL(fileURLWithPath: path))
                player.currentTime = startMs / 1000
                player.play()
                audioPlayer = player
                result(true)
            } catch {
                result(FlutterError(code: "PLAY_FAILED", message: error.localizedDescription, details: nil))
            }
        case "stop":
            audioPlayer?.stop()
            audioPlayer = nil
            result(true)
        case "position":
            if let p = audioPlayer, p.isPlaying {
                result(Int(p.currentTime * 1000))
            } else {
                result(0)
            }
        default:
            result(FlutterMethodNotImplemented)
        }
    }

    func register(messenger: FlutterBinaryMessenger) {
        let ch = FlutterMethodChannel(name: Self.channelName, binaryMessenger: messenger)
        channel = ch
        ch.setMethodCallHandler { [weak self] call, result in
            self?.dispatchMethodCall(call, result: result)
        }
        let audioCh = FlutterMethodChannel(name: "parabola/audio", binaryMessenger: messenger)
        audioChannel = audioCh
        audioCh.setMethodCallHandler { [weak self] call, result in
            self?.handleAudioCall(call, result: result)
        }
        UNUserNotificationCenter.current().delegate = self
        installScreenObserversIfNeeded()
        syncExternalDisplayState(notifyFlutter: false)
        if let pending = initialIncomingPayload {
            initialIncomingPayload = nil
            ch.invokeMethod("onIncomingIntent", arguments: pending)
        }
    }

    @discardableResult
    func handleIncomingURL(_ url: URL) -> Bool {
        guard let payload = buildIncomingPayload(from: url) else { return false }
        if let ch = channel {
            DispatchQueue.main.async {
                ch.invokeMethod("onIncomingIntent", arguments: payload)
            }
        } else {
            initialIncomingPayload = payload
        }
        return true
    }

    // MARK: - FlutterApplicationLifeCycleDelegate & FlutterSceneLifeCycleDelegate

    func application(
        _ application: UIApplication,
        open url: URL,
        options: [UIApplication.OpenURLOptionsKey: Any] = [:]
    ) -> Bool {
        handleIncomingURL(url)
    }

    func scene(
        _ scene: UIScene,
        willConnectTo session: UISceneSession,
        options connectionOptions: UIScene.ConnectionOptions?
    ) -> Bool {
        var handled = false
        if let contexts = connectionOptions?.urlContexts {
            for urlContext in contexts {
                if handleIncomingURL(urlContext.url) {
                    handled = true
                }
            }
        }
        return handled
    }

    func scene(_ scene: UIScene, openURLContexts URLContexts: Set<UIOpenURLContext>) -> Bool {
        var handled = false
        for urlContext in URLContexts {
            if handleIncomingURL(urlContext.url) {
                handled = true
            }
        }
        return handled
    }

    private func dispatchMethodCall(_ call: FlutterMethodCall, result: @escaping FlutterResult) {
        let args = call.arguments as? [String: Any]
        switch call.method {
        case "pickFiles":
            let allowMultiple = (args?["allowMultiple"] as? Bool) ?? true
            let mimeTypes = args?["mimeTypes"] as? [String]
            presentFileSourcePicker(allowMultiple: allowMultiple, mimeTypes: mimeTypes, result: result)

        case "scanQrCode":
            presentQrScanner(result: result)

        case "getPlatformCapabilities":
            // Same keys as Android; Dart gates camera-only UI and keeps permissive defaults otherwise.
            let os = ProcessInfo.processInfo.operatingSystemVersion
            var onVision = false
            if #available(iOS 26.1, *) { onVision = ProcessInfo.processInfo.isiOSAppOnVision }
            result([
                "platform": "ios",
                "isVisionPro": onVision,
                "sdkInt": os.majorVersion,
                "osVersion": "\(os.majorVersion).\(os.minorVersion).\(os.patchVersion)",
                "hasCamera": UIImagePickerController.isSourceTypeAvailable(.camera),
                "hasTouchscreen": true,
                "isTelevision": false,
                "isLowRamDevice": ProcessInfo.processInfo.physicalMemory < 3 * 1024 * 1024 * 1024,
                "supportedAbis": ["arm64"],
                "voiceOverRunning": UIAccessibility.isVoiceOverRunning,
                "switchControlRunning": UIAccessibility.isSwitchControlRunning,
                "boldTextEnabled": UIAccessibility.isBoldTextEnabled,
                "reduceMotionEnabled": UIAccessibility.isReduceMotionEnabled,
                "darkerSystemColorsEnabled": UIAccessibility.isDarkerSystemColorsEnabled,
                "preferredContentSizeCategory": UIApplication.shared.preferredContentSizeCategory.rawValue,
            ])

        case "shareText":
            let text = (args?["text"] as? String) ?? ""
            let subject = (args?["subject"] as? String) ?? "PARABOLA Chart Share"
            presentShareSheet(items: [text], subject: subject, result: result)

        case "shareFile":
            let rawPath = (args?["path"] as? String) ?? ""
            let title = (args?["title"] as? String) ?? "Share File"
            let extraText = args?["text"] as? String
            guard !rawPath.isEmpty, FileManager.default.fileExists(atPath: rawPath) else {
                result(FlutterError(code: "SHARE_FAILED", message: "File does not exist", details: nil))
                return
            }
            // Several files (e.g. a slide carousel) share together.
            let many = (args?["paths"] as? [String])?.filter { FileManager.default.fileExists(atPath: $0) } ?? []
            var items: [Any] = many.count > 1
                ? many.map { URL(fileURLWithPath: $0) }
                : [URL(fileURLWithPath: rawPath)]
            if let txt = extraText, !txt.isEmpty {
                items.append(txt)
            }
            presentShareSheet(items: items, subject: title, result: result)

        case "shareNearby":
            let rawPath = (args?["path"] as? String) ?? ""
            let title = (args?["title"] as? String) ?? "AirDrop PARABOLA Bundle"
            guard !rawPath.isEmpty, FileManager.default.fileExists(atPath: rawPath) else {
                result(FlutterError(code: "SHARE_NEARBY_FAILED", message: "File does not exist", details: nil))
                return
            }
            let url = URL(fileURLWithPath: rawPath)
            let item = ParabolaAirDropItemSource(fileURL: url, shareTitle: title)
            presentShareSheet(items: [item], subject: title, result: result)

        case "openFile":
            let rawPath = (args?["path"] as? String) ?? ""
            openQuickLook(path: rawPath, result: result)

        case "printPdf":
            let url = URL(fileURLWithPath: (args?["path"] as? String) ?? "")
            guard UIPrintInteractionController.canPrint(url), let presenter = topViewController() else {
                result(false)
                return
            }
            let info = UIPrintInfo(dictionary: nil)
            info.jobName = (args?["title"] as? String) ?? "PARABOLA"
            info.outputType = .general
            let printer = UIPrintInteractionController.shared
            printer.printInfo = info
            printer.printingItem = url
            // iPad shows the dialog as a popover, which needs an anchor.
            if UIDevice.current.userInterfaceIdiom == .pad {
                let b = presenter.view.bounds
                let anchor = CGRect(x: b.midX, y: b.midY, width: 1, height: 1)
                result(printer.present(from: anchor, in: presenter.view, animated: true))
            } else {
                result(printer.present(animated: true))
            }

        case "getExternalDisplayStatus":
            result(currentExternalDisplayStatus())

        case "openCastPicker":
            suppressExternalDisplay = false
            syncExternalDisplayState(notifyFlutter: true)
            presentAirPlayPicker(result: result)

        case "pushExternalStageState":
            let stateJson = (args?["stateJson"] as? String) ?? "{}"
            latestStageStateJson = stateJson
            externalStageChannel?.invokeMethod("onStageStateUpdated", arguments: stateJson)
            result(externalEngine != nil)

        case "stageInput":
            externalStageChannel?.invokeMethod("onStageInput", arguments: call.arguments)
            result(externalStageChannel != nil)

        case "disconnectExternalDisplay":
            suppressExternalDisplay = true
            teardownExternalDisplay()
            channel?.invokeMethod("onExternalDisplayChanged", arguments: currentExternalDisplayStatus())
            result(true)

        case "consumeInitialIncomingIntent":
            let payload = initialIncomingPayload
            initialIncomingPayload = nil
            result(payload)

        case "speak":
            let text = (args?["text"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
            if !text.isEmpty {
                speech.stopSpeaking(at: .immediate)
                let utterance = AVSpeechUtterance(string: text)
                if let lang = args?["lang"] as? String, let voice = AVSpeechSynthesisVoice(language: lang) {
                    utterance.voice = voice
                }
                speech.speak(utterance)
            }
            result(true)

        case "addCalendarEvent":
            let startMs = (args?["startMs"] as? NSNumber)?.doubleValue ?? 0
            guard startMs > 0 else {
                result(false)
                return
            }
            let endMs = max((args?["endMs"] as? NSNumber)?.doubleValue ?? startMs, startMs)
            presentCalendarEditor(
                title: (args?["title"] as? String) ?? "",
                start: Date(timeIntervalSince1970: startMs / 1000),
                end: Date(timeIntervalSince1970: endMs / 1000),
                notes: (args?["description"] as? String) ?? "",
                link: (args?["url"] as? String).flatMap(URL.init(string:)),
                location: args?["location"] as? String,
                result: result
            )

        case "openExternalUrl":
            let rawUrl = (args?["url"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
            guard let url = URL(string: rawUrl),
                  let scheme = url.scheme?.lowercased(),
                  ["https", "http", "parabola-sky"].contains(scheme)
            else {
                result(false)
                return
            }
            DispatchQueue.main.async {
                UIApplication.shared.open(url, options: [:]) { ok in
                    result(ok)
                }
            }

        case "dispatchLocalNotification":
            let title = (args?["title"] as? String) ?? "PARABOLA Alert"
            let body = (args?["body"] as? String) ?? ""
            let deepLinkUri = args?["deepLinkUri"] as? String
            dispatchLocalAlertNotification(title: title, body: body, deepLinkUri: deepLinkUri, result: result)

        case "saveDocument":
            let sourcePath = (args?["sourcePath"] as? String) ?? ""
            presentExportPicker(sourcePath: sourcePath, result: result)

        case "icloudStatus":
            result(currentICloudStatus())

        case "icloudSaveBackup":
            let sourcePath = (args?["sourcePath"] as? String) ?? ""
            let fileName = (args?["fileName"] as? String) ?? "parabola_backup.parabola-backup"
            saveBackupToICloud(sourcePath: sourcePath, fileName: fileName, result: result)

        case "icloudListBackups":
            DispatchQueue.global(qos: .userInitiated).async { [weak self] in
                let rows = self?.listICloudBackups() ?? []
                DispatchQueue.main.async { result(rows) }
            }

        case "icloudDownloadBackup":
            let identifier = (args?["identifier"] as? String) ?? ""
            downloadICloudBackup(identifier: identifier, result: result)

        case "icloudDeleteBackup":
            let identifier = (args?["identifier"] as? String) ?? ""
            DispatchQueue.global(qos: .userInitiated).async { [weak self] in
                let ok = self?.deleteICloudBackup(identifier: identifier) ?? false
                DispatchQueue.main.async { result(ok) }
            }

        case "getMessagingCapabilities":
            let dir = resolveStickerStagingDirectory()
            let hasAppGroup = FileManager.default.containerURL(
                forSecurityApplicationGroupIdentifier: "group.science.deptoftheunseen.parabola"
            ) != nil
            result([
                "platform": "ios",
                "supportsRichStickers": true,
                "supportsStickerPacks": true,
                "googleMessagesAvailable": false,
                "iMessageExtensionAvailable": hasAppGroup,
                "appGroupIdentifier": "group.science.deptoftheunseen.parabola",
                "stagingDir": dir.path,
            ])

        case "shareRichSticker":
            let rawPath = (args?["path"] as? String) ?? ""
            let title = (args?["title"] as? String) ?? "PARABOLA Sticker"
            let altText = (args?["altText"] as? String) ?? ""
            let deepLinkUri = (args?["deepLinkUri"] as? String) ?? ""
            shareRichStickerFile(path: rawPath, title: title, altText: altText, deepLinkUri: deepLinkUri, result: result)

        case "stageNativeStickerPack":
            let dir = resolveStickerStagingDirectory()
            result(dir.path)

        case "detectCurrentLocation":
            let promptPermission = (args?["promptPermission"] as? Bool) ?? true
            detectCurrentLocation(promptPermission: promptPermission, result: result)

        case "getPlatformSecurityCapabilities":
            result(currentPlatformSecurityCapabilities())

        case "authenticateAndGetPlatformKey":
            let keyId = (args?["keyId"] as? String) ?? "parabola_vault_default"
            let reason = (args?["reason"] as? String) ?? "Unlock your encrypted PARABOLA Vault"
            authenticateAndGetPlatformKey(keyId: keyId, reason: reason, result: result)

        case "deletePlatformKey":
            let keyId = (args?["keyId"] as? String) ?? "parabola_vault_default"
            result(deleteKeychainPlatformKey(keyId: keyId))

        case "scheduleLocalNotification":
            let notificationId = (args?["notificationId"] as? Int) ?? 2001
            let title = (args?["title"] as? String) ?? "PARABOLA Alert"
            let body = (args?["body"] as? String) ?? ""
            let triggerAtEpochMs = (args?["triggerAtEpochMs"] as? NSNumber)?.doubleValue ?? (Date().timeIntervalSince1970 * 1000.0 + 60_000.0)
            let deepLinkUri = args?["deepLinkUri"] as? String
            scheduleLocalAlertNotification(
                notificationId: notificationId,
                title: title,
                body: body,
                triggerAtEpochMs: triggerAtEpochMs,
                deepLinkUri: deepLinkUri,
                result: result
            )

        case "cancelScheduledNotification":
            let notificationId = (args?["notificationId"] as? Int) ?? 2001
            UNUserNotificationCenter.current().removePendingNotificationRequests(
                withIdentifiers: ["parabola_scheduled_\(notificationId)"]
            )
            result(true)

        case "cancelAllScheduledNotifications":
            UNUserNotificationCenter.current().removeAllPendingNotificationRequests()
            result(true)

        case "getContactsCapabilities":
            result(currentContactsCapabilities())

        case "pickSystemContact":
            presentSystemContactPicker(result: result)

        case "exportToSystemContacts":
            exportContactToSystemStore(contactMap: args ?? [:], result: result)

        case "getWidgetCapabilities":
            let hasAppGroup = FileManager.default.containerURL(
                forSecurityApplicationGroupIdentifier: "group.science.deptoftheunseen.parabola"
            ) != nil
            result([
                "supported": true,
                "canPinWidgets": false,
                "platformKind": "ios",
                // Lock Screen (accessory) widgets arrived in iOS 16.
                "supportsLockScreen": ProcessInfo.processInfo.isOperatingSystemAtLeast(
                    OperatingSystemVersion(majorVersion: 16, minorVersion: 0, patchVersion: 0)),
                "setupSummary": hasAppGroup
                    ? "App Group linked. Long-press iOS Home/Lock Screen -> '+' -> PARABOLA."
                    : "Staged in local App Support; link App Group group.science.deptoftheunseen.parabola for Home/Lock Screen WidgetKit.",
            ])

        case "consumeWatchCommands":
            #if canImport(WatchConnectivity)
            result(ParabolaWatchLink.shared.drainCommands())
            #else
            result([String]())
            #endif

        case "syncWidgetTimeline":
            let ok = writeWidgetTimelineBundle(payload: args ?? [:])
            result(ok)

        case "setWidgetWallpaper":
            result(writeWidgetWallpaper((call.arguments as? FlutterStandardTypedData)?.data))

        // Chart-wheel widget (ChartWheelWidgetSync in Dart, ParabolaChartWheelWidget in the extension).
        case "getChartWheelWidgetConfig":
            result(UserDefaults.standard.string(forKey: chartWheelConfigKey) ?? "{}")

        case "setChartWheelWidgetConfig":
            UserDefaults.standard.set((call.arguments as? String) ?? "{}", forKey: chartWheelConfigKey)
            result(true)

        case "chartWheelWidgetInstalled":
            #if canImport(WidgetKit)
            if #available(iOS 14.0, *) {
                WidgetCenter.shared.getCurrentConfigurations { configs in
                    let placed = (try? configs.get())?.contains { $0.kind == chartWheelWidgetKind } ?? false
                    DispatchQueue.main.async { result(placed) }
                }
                return
            }
            #endif
            result(false)

        case "setChartWheelFrames":
            result(writeChartWheelFrames(args ?? [:]))

        default:
            result(FlutterMethodNotImplemented)
        }
    }

    // MARK: - Presentation Helpers (UIScene & iPad Popover Safe)

    private let calendarStore = EKEventStore()

    /// The system event editor, prefilled; the user picks the calendar and
    /// saves. From iOS 17 it runs out of process and needs no calendar access;
    /// older systems ask once.
    private func presentCalendarEditor(
        title: String, start: Date, end: Date, notes: String, link: URL?,
        location: String?, result: @escaping FlutterResult
    ) {
        let present = {
            DispatchQueue.main.async {
                guard let presenter = self.topViewController() else {
                    result(false)
                    return
                }
                let event = EKEvent(eventStore: self.calendarStore)
                event.title = title
                event.startDate = start
                event.endDate = end
                event.notes = notes
                event.url = link
                if let location, !location.isEmpty { event.location = location }
                let editor = EKEventEditViewController()
                editor.eventStore = self.calendarStore
                editor.event = event
                editor.editViewDelegate = self
                presenter.present(editor, animated: true)
                result(true)
            }
        }
        if #available(iOS 17.0, *) {
            present()
        } else {
            calendarStore.requestAccess(to: .event) { granted, _ in
                if granted { present() } else { result(false) }
            }
        }
    }

    func eventEditViewController(
        _ controller: EKEventEditViewController, didCompleteWith action: EKEventEditViewAction
    ) {
        controller.dismiss(animated: true)
    }

    private func topViewController() -> UIViewController? {
        let scenes = UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }
        let orderedScenes = scenes.sorted { a, _ in a.activationState == .foregroundActive }
        var root: UIViewController?
        for scene in orderedScenes {
            if let keyRoot = scene.windows.first(where: \.isKeyWindow)?.rootViewController {
                root = keyRoot
                break
            }
            if let anyRoot = scene.windows.first?.rootViewController {
                root = anyRoot
                break
            }
        }
        while let presented = root?.presentedViewController {
            root = presented
        }
        return root
    }

    private func anchorPopover(_ popover: UIPopoverPresentationController?, in vc: UIViewController) {
        guard let popover = popover else { return }
        popover.sourceView = vc.view
        popover.sourceRect = CGRect(x: vc.view.bounds.midX, y: vc.view.bounds.midY, width: 1, height: 1)
        popover.permittedArrowDirections = []
    }

    // MARK: - Pick Files (Photo Library + Browse Files)

    private func presentFileSourcePicker(
        allowMultiple: Bool,
        mimeTypes: [String]?,
        result: @escaping FlutterResult
    ) {
        guard pendingPickResult == nil else {
            result(FlutterError(code: "BUSY", message: "File picker already open", details: nil))
            return
        }
        guard let presenter = topViewController() else {
            result([Any]())
            return
        }
        pendingPickResult = result

        let sheet = UIAlertController(title: "Attach Case Media / Evidence", message: nil, preferredStyle: .actionSheet)
        sheet.addAction(UIAlertAction(title: "Photo Library", style: .default) { [weak self] _ in
            guard let self = self else { return }
            guard let vc = self.topViewController() else {
                guard let cb = self.pendingPickResult else { return }
                self.pendingPickResult = nil
                cb([[String: Any]]())
                return
            }
            self.presentPhotoPicker(allowMultiple: allowMultiple, from: vc)
        })
        sheet.addAction(UIAlertAction(title: "Browse Files", style: .default) { [weak self] _ in
            guard let self = self else { return }
            guard let vc = self.topViewController() else {
                guard let cb = self.pendingPickResult else { return }
                self.pendingPickResult = nil
                cb([[String: Any]]())
                return
            }
            self.presentDocumentPicker(allowMultiple: allowMultiple, mimeTypes: mimeTypes, from: vc)
        })
        sheet.addAction(UIAlertAction(title: "Cancel", style: .cancel) { [weak self] _ in
            guard let cb = self?.pendingPickResult else { return }
            self?.pendingPickResult = nil
            cb([[String: Any]]())
        })
        anchorPopover(sheet.popoverPresentationController, in: presenter)
        presenter.present(sheet, animated: true)
    }

    private func presentPhotoPicker(allowMultiple: Bool, from presenter: UIViewController) {
        var config = PHPickerConfiguration(photoLibrary: .shared())
        config.selectionLimit = allowMultiple ? 0 : 1
        config.filter = .images
        let picker = PHPickerViewController(configuration: config)
        picker.delegate = self
        presenter.present(picker, animated: true)
    }

    private func presentDocumentPicker(
        allowMultiple: Bool,
        mimeTypes: [String]?,
        from presenter: UIViewController
    ) {
        let contentTypes: [UTType]
        if let mimes = mimeTypes, !mimes.isEmpty {
            var resolved: [UTType] = []
            for m in mimes {
                if m == "image/*" {
                    resolved.append(.image)
                } else if m == "application/pdf" {
                    resolved.append(.pdf)
                } else if m == "text/plain" {
                    resolved.append(.plainText)
                } else if let ut = UTType(mimeType: m) {
                    resolved.append(ut)
                }
            }
            contentTypes = resolved.isEmpty ? [.item] : resolved
        } else {
            contentTypes = [.item]
        }

        let picker = UIDocumentPickerViewController(forOpeningContentTypes: contentTypes, asCopy: true)
        picker.allowsMultipleSelection = allowMultiple
        picker.delegate = self
        presenter.present(picker, animated: true)
    }

    func picker(_ picker: PHPickerViewController, didFinishPicking results: [PHPickerResult]) {
        picker.dismiss(animated: true)
        guard let cb = pendingPickResult else { return }
        pendingPickResult = nil
        if results.isEmpty {
            cb([[String: Any]]())
            return
        }

        let group = DispatchGroup()
        let lock = NSLock()
        var staged: [[String: Any]] = []

        for item in results {
            let provider = item.itemProvider
            if provider.hasItemConformingToTypeIdentifier(UTType.image.identifier) {
                group.enter()
                provider.loadFileRepresentation(forTypeIdentifier: UTType.image.identifier) { [weak self] url, _ in
                    if let url = url,
                       let info = self?.stageUrl(url, preferredName: provider.suggestedName) {
                        lock.lock()
                        staged.append(info)
                        lock.unlock()
                        group.leave()
                        return
                    }
                    provider.loadObject(ofClass: UIImage.self) { [weak self] obj, _ in
                        defer { group.leave() }
                        if let img = obj as? UIImage,
                           let png = img.pngData(),
                           let info = self?.stageData(
                               png,
                               filename: "\(provider.suggestedName ?? "photo").png",
                               mimeType: "image/png"
                           ) {
                            lock.lock()
                            staged.append(info)
                            lock.unlock()
                        }
                    }
                }
            }
        }

        group.notify(queue: .main) {
            cb(staged)
        }
    }

    func documentPickerWasCancelled(_ controller: UIDocumentPickerViewController) {
        if let exportCb = pendingExportResult {
            pendingExportResult = nil
            exportCb(["saved": false])
            return
        }
        guard let cb = pendingPickResult else { return }
        pendingPickResult = nil
        cb([[String: Any]]())
    }

    func documentPicker(_ controller: UIDocumentPickerViewController, didPickDocumentsAt urls: [URL]) {
        if let exportCb = pendingExportResult {
            pendingExportResult = nil
            let picked = urls.first
            exportCb([
                "saved": picked != nil,
                "path": picked?.path ?? "",
                "name": picked?.lastPathComponent ?? "",
            ])
            return
        }
        guard let cb = pendingPickResult else { return }
        pendingPickResult = nil
        DispatchQueue.global(qos: .userInitiated).async { [weak self] in
            let staged = urls.compactMap { self?.stageUrl($0, preferredName: $0.lastPathComponent) }
            DispatchQueue.main.async {
                cb(staged)
            }
        }
    }

    // MARK: - QR Scanner Presentation

    private func presentQrScanner(result: @escaping FlutterResult) {
        guard let presenter = topViewController() else {
            result(nil)
            return
        }
        let scanner = ParabolaQrScannerViewController()
        scanner.modalPresentationStyle = .fullScreen
        scanner.onComplete = { payloads, fallbackPath in
            var dict: [String: Any] = [:]
            if let p = payloads, !p.isEmpty {
                dict["payloads"] = p
            }
            if let fp = fallbackPath, !fp.isEmpty {
                dict["fallbackImagePath"] = fp
            }
            result(dict.isEmpty ? nil : dict)
        }
        presenter.present(scanner, animated: true)
    }

    // MARK: - Share Sheet & QuickLook Open

    private func presentShareSheet(items: [Any], subject: String, result: @escaping FlutterResult) {
        guard let presenter = topViewController() else {
            result(false)
            return
        }
        let activity = UIActivityViewController(activityItems: items, applicationActivities: nil)
        activity.setValue(subject, forKey: "subject")
        anchorPopover(activity.popoverPresentationController, in: presenter)
        presenter.present(activity, animated: true) {
            result(true)
        }
    }

    private func openQuickLook(path: String, result: @escaping FlutterResult) {
        guard !path.isEmpty, FileManager.default.fileExists(atPath: path),
              let presenter = topViewController()
        else {
            result(false)
            return
        }
        activeQuickLookUrl = URL(fileURLWithPath: path)
        let ql = QLPreviewController()
        ql.dataSource = self
        let nav = UINavigationController(rootViewController: ql)
        nav.modalPresentationStyle = .fullScreen
        ql.navigationItem.leftBarButtonItem = UIBarButtonItem(
            barButtonSystemItem: .done,
            target: self,
            action: #selector(closeQuickLook)
        )
        presenter.present(nav, animated: true) {
            result(true)
        }
    }

    @objc private func closeQuickLook() {
        topViewController()?.dismiss(animated: true)
    }

    func numberOfPreviewItems(in controller: QLPreviewController) -> Int {
        activeQuickLookUrl == nil ? 0 : 1
    }

    func previewController(_ controller: QLPreviewController, previewItemAt index: Int) -> QLPreviewItem {
        (activeQuickLookUrl ?? URL(fileURLWithPath: "/")) as NSURL
    }

    // MARK: - Staging & Incoming URL Parsing

    private func buildIncomingPayload(from url: URL) -> [String: Any]? {
        if url.scheme?.lowercased() == "parabola" {
            return [
                "type": "share_payload",
                "shareText": url.absoluteString,
            ]
        }
        guard url.isFileURL else { return nil }

        let accessed = url.startAccessingSecurityScopedResource()
        defer { if accessed { url.stopAccessingSecurityScopedResource() } }

        let attrs = try? FileManager.default.attributesOfItem(atPath: url.path)
        let size = (attrs?[.size] as? NSNumber)?.intValue ?? 0
        let ext = url.pathExtension.lowercased()
        if size > 0 && size <= 4 * 1024 * 1024 && (ext == "parabola" || ext == "json") {
            if let text = try? String(contentsOf: url, encoding: .utf8),
               text.contains("parabola-bundle-v1") {
                return [
                    "type": "share_payload",
                    "shareText": text,
                ]
            }
        }
        if size > 0 && size <= 256 * 1024 && (ext == "txt" || ext == "md" || ext == "url" || ext.isEmpty) {
            if let text = try? String(contentsOf: url, encoding: .utf8),
               (text.contains("parabola://v1/") || text.contains("parabola-bundle-v1")) {
                return [
                    "type": "share_payload",
                    "shareText": text,
                ]
            }
        }

        guard let staged = stageUrlUnchecked(url, preferredName: url.lastPathComponent) else {
            return nil
        }
        return [
            "type": "media_file",
            "file": staged,
        ]
    }

    private func stageUrl(_ url: URL, preferredName: String?) -> [String: Any]? {
        let accessed = url.startAccessingSecurityScopedResource()
        defer { if accessed { url.stopAccessingSecurityScopedResource() } }
        return stageUrlUnchecked(url, preferredName: preferredName)
    }

    private func stageUrlUnchecked(_ url: URL, preferredName: String?) -> [String: Any]? {
        guard let cacheDir = FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask).first else {
            return nil
        }
        let dir = cacheDir.appendingPathComponent("picked_media/\(UUID().uuidString)", isDirectory: true)
        do {
            try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
            let rawName = (preferredName?.isEmpty == false ? preferredName! : url.lastPathComponent)
            let ext = url.pathExtension
            let cleanBase = rawName
                .replacingOccurrences(of: "/", with: "_")
                .replacingOccurrences(of: "\\", with: "_")
                .replacingOccurrences(of: "..", with: "_")
            let fileName: String
            if !cleanBase.contains(".") && !ext.isEmpty {
                fileName = "\(cleanBase).\(ext)"
            } else if cleanBase.isEmpty {
                fileName = "attachment"
            } else {
                fileName = cleanBase
            }
            let dest = dir.appendingPathComponent(fileName)
            if FileManager.default.fileExists(atPath: dest.path) {
                try FileManager.default.removeItem(at: dest)
            }
            try FileManager.default.copyItem(at: url, to: dest)
            let attrs = try FileManager.default.attributesOfItem(atPath: dest.path)
            let sizeBytes = (attrs[.size] as? NSNumber)?.int64Value ?? 0
            return [
                "path": dest.path,
                "name": fileName,
                "sizeBytes": sizeBytes,
                "mimeType": inferMimeType(fileName),
            ]
        } catch {
            return nil
        }
    }

    private func stageData(_ data: Data, filename: String, mimeType: String) -> [String: Any]? {
        guard let cacheDir = FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask).first else {
            return nil
        }
        let dir = cacheDir.appendingPathComponent("picked_media/\(UUID().uuidString)", isDirectory: true)
        do {
            try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
            let clean = filename.replacingOccurrences(of: "/", with: "_").replacingOccurrences(of: "..", with: "_")
            let dest = dir.appendingPathComponent(clean)
            try data.write(to: dest, options: .atomic)
            return [
                "path": dest.path,
                "name": clean,
                "sizeBytes": Int64(data.count),
                "mimeType": mimeType,
            ]
        } catch {
            return nil
        }
    }

    private func inferMimeType(_ filename: String) -> String {
        let ext = (filename as NSString).pathExtension.lowercased()
        if !ext.isEmpty, let ut = UTType(filenameExtension: ext), let mime = ut.preferredMIMEType {
            return mime
        }
        switch ext {
        case "png": return "image/png"
        case "jpg", "jpeg": return "image/jpeg"
        case "webp": return "image/webp"
        case "pdf": return "application/pdf"
        case "parabola": return "application/vnd.parabola+json"
        case "txt", "md", "toml", "csv": return "text/plain"
        default: return "application/octet-stream"
        }
    }

    // MARK: - AirPlay & External Screen Wide Display Engine

    private func installScreenObserversIfNeeded() {
        guard !screenObserversInstalled else { return }
        screenObserversInstalled = true
        let nc = NotificationCenter.default
        nc.addObserver(
            forName: UIScreen.didConnectNotification,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            self?.syncExternalDisplayState(notifyFlutter: true)
        }
        nc.addObserver(
            forName: UIScreen.didDisconnectNotification,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            self?.syncExternalDisplayState(notifyFlutter: true)
        }
        if #available(iOS 16.0, *) {
            nc.addObserver(
                forName: UIScene.willConnectNotification,
                object: nil,
                queue: .main
            ) { [weak self] _ in
                self?.syncExternalDisplayState(notifyFlutter: true)
            }
        }
    }

    private func externalScreen() -> UIScreen? {
        let screens = UIScreen.screens
        guard screens.count > 1 else { return nil }
        return screens[1]
    }

    private func currentExternalDisplayStatus() -> [String: Any] {
        let ext = externalScreen()
        let active = (ext != nil && !suppressExternalDisplay)
        let w = Int(ext?.bounds.width ?? 0)
        let h = Int(ext?.bounds.height ?? 0)
        return [
            "connected": active,
            "transport": active ? "airplay" : "none",
            "deviceName": active ? "AirPlay / External Display" : "",
            "width": w,
            "height": h,
        ]
    }

    private func syncExternalDisplayState(notifyFlutter: Bool) {
        if let screen = externalScreen(), !suppressExternalDisplay {
            if externalEngine == nil || externalWindow == nil {
                setupExternalDisplayEngine(on: screen)
            }
        } else {
            teardownExternalDisplay()
        }
        if notifyFlutter {
            channel?.invokeMethod("onExternalDisplayChanged", arguments: currentExternalDisplayStatus())
        }
    }

    private func setupExternalDisplayEngine(on screen: UIScreen) {
        teardownExternalDisplay()
        let engine = FlutterEngine(
            name: "parabola_external_stage",
            project: nil,
            allowHeadlessExecution: true,
            restorationEnabled: false
        )
        let stageChannel = FlutterMethodChannel(
            name: Self.externalStageChannelName,
            binaryMessenger: engine.binaryMessenger
        )
        stageChannel.setMethodCallHandler { [weak self] call, result in
            guard let self = self else {
                result(nil)
                return
            }
            switch call.method {
            case "getInitialStageState":
                result(self.latestStageStateJson)
            default:
                result(FlutterMethodNotImplemented)
            }
        }

        engine.run(withEntrypoint: "externalDisplayMain")
        let vc = FlutterViewController(engine: engine, nibName: nil, bundle: nil)

        let window: UIWindow
        if let matchedScene = UIApplication.shared.connectedScenes
            .compactMap({ $0 as? UIWindowScene })
            .first(where: { $0.screen == screen })
        {
            window = UIWindow(windowScene: matchedScene)
        } else {
            window = UIWindow(frame: screen.bounds)
            window.screen = screen
        }
        window.rootViewController = vc
        window.isHidden = false
        externalWindow = window
        externalEngine = engine
        externalStageChannel = stageChannel
    }

    private func teardownExternalDisplay() {
        externalWindow?.isHidden = true
        externalWindow?.rootViewController = nil
        externalWindow = nil
        externalEngine?.destroyContext()
        externalEngine = nil
        externalStageChannel = nil
    }

    private func presentAirPlayPicker(result: @escaping FlutterResult) {
        DispatchQueue.main.async { [weak self] in
            guard let presenter = self?.topViewController() else {
                result(false)
                return
            }
            let picker = AVRoutePickerView(frame: CGRect(x: -100, y: -100, width: 1, height: 1))
            picker.prioritizesVideoDevices = true
            presenter.view.addSubview(picker)
            var triggered = false
            for sub in picker.subviews {
                if let btn = sub as? UIButton {
                    btn.sendActions(for: .touchUpInside)
                    triggered = true
                    break
                }
            }
            DispatchQueue.main.asyncAfter(deadline: .now() + 1.0) {
                picker.removeFromSuperview()
            }
            result(triggered)
        }
    }

    private func dispatchLocalAlertNotification(
        title: String,
        body: String,
        deepLinkUri: String?,
        result: @escaping FlutterResult
    ) {
        let center = UNUserNotificationCenter.current()
        center.requestAuthorization(options: [.alert, .sound, .badge]) { granted, _ in
            guard granted else {
                DispatchQueue.main.async { result(false) }
                return
            }
            let content = UNMutableNotificationContent()
            content.title = title
            content.body = body
            content.sound = .default
            if let deepLink = deepLinkUri, !deepLink.isEmpty {
                content.userInfo = ["deepLinkUri": deepLink]
            }
            let trigger = UNTimeIntervalNotificationTrigger(timeInterval: 1.0, repeats: false)
            let req = UNNotificationRequest(
                identifier: "parabola_alert_\(Int(Date().timeIntervalSince1970))",
                content: content,
                trigger: trigger
            )
            center.add(req) { err in
                DispatchQueue.main.async { result(err == nil) }
            }
        }
    }

    // MARK: - Manual File Save-As Export & Apple iCloud Backup

    private func presentExportPicker(sourcePath: String, result: @escaping FlutterResult) {
        guard pendingExportResult == nil else {
            result(FlutterError(code: "BUSY", message: "Export picker already open", details: nil))
            return
        }
        guard !sourcePath.isEmpty, FileManager.default.fileExists(atPath: sourcePath),
              let presenter = topViewController()
        else {
            result(["saved": false, "error": "Source backup file missing"])
            return
        }
        pendingExportResult = result
        let url = URL(fileURLWithPath: sourcePath)
        DispatchQueue.main.async {
            let picker = UIDocumentPickerViewController(forExporting: [url], asCopy: true)
            picker.delegate = self
            self.anchorPopover(picker.popoverPresentationController, in: presenter)
            presenter.present(picker, animated: true)
        }
    }

    private func icloudBackupsDirectory() -> URL? {
        let fm = FileManager.default
        let container = fm.url(forUbiquityContainerIdentifier: "iCloud.science.deptoftheunseen.parabola")
            ?? fm.url(forUbiquityContainerIdentifier: nil)
        return container?.appendingPathComponent("Documents/Backups", isDirectory: true)
    }

    private func currentICloudStatus() -> [String: Any] {
        let signedIn = FileManager.default.ubiquityIdentityToken != nil
        let containerDir = icloudBackupsDirectory()
        return [
            "available": signedIn,
            "signedIn": signedIn,
            "containerPath": containerDir?.path ?? "",
            "requiresPickerFallback": containerDir == nil,
        ]
    }

    private func saveBackupToICloud(
        sourcePath: String,
        fileName: String,
        result: @escaping FlutterResult
    ) {
        guard !sourcePath.isEmpty, FileManager.default.fileExists(atPath: sourcePath) else {
            result(["saved": false, "error": "Source backup file missing"])
            return
        }
        guard let dir = icloudBackupsDirectory() else {
            // Unprovisioned iCloud builds fall back cleanly to Files / iCloud Drive export sheet
            presentExportPicker(sourcePath: sourcePath, result: result)
            return
        }
        let srcUrl = URL(fileURLWithPath: sourcePath)
        DispatchQueue.global(qos: .userInitiated).async {
            let coordinator = NSFileCoordinator(filePresenter: nil)
            var coordErr: NSError?
            var finalError: String?
            let destUrl = dir.appendingPathComponent(fileName)
            coordinator.coordinate(writingItemAt: destUrl, options: .forReplacing, error: &coordErr) { targetUrl in
                do {
                    try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
                    if FileManager.default.fileExists(atPath: targetUrl.path) {
                        try FileManager.default.removeItem(at: targetUrl)
                    }
                    try FileManager.default.copyItem(at: srcUrl, to: targetUrl)
                } catch {
                    finalError = error.localizedDescription
                }
            }
            let errMsg = finalError ?? coordErr?.localizedDescription
            DispatchQueue.main.async {
                if let errMsg = errMsg {
                    result(["saved": false, "error": errMsg])
                } else {
                    result([
                        "saved": true,
                        "identifier": destUrl.path,
                        "name": destUrl.lastPathComponent,
                        "path": destUrl.path,
                    ])
                }
            }
        }
    }

    private func listICloudBackups() -> [[String: Any]] {
        guard let dir = icloudBackupsDirectory(),
              let urls = try? FileManager.default.contentsOfDirectory(
                at: dir,
                includingPropertiesForKeys: [.fileSizeKey, .contentModificationDateKey],
                options: [.skipsHiddenFiles]
              )
        else {
            return []
        }
        let fmt = ISO8601DateFormatter()
        var items: [[String: Any]] = []
        for url in urls {
            let name = url.lastPathComponent
            let cleanName = (name.hasPrefix(".") && name.hasSuffix(".icloud"))
                ? String(name.dropFirst().dropLast(".icloud".count))
                : name
            guard cleanName.lowercased().hasSuffix(".parabola-backup") else { continue }
            let vals = try? url.resourceValues(forKeys: [.fileSizeKey, .contentModificationDateKey])
            items.append([
                "identifier": url.path,
                "name": cleanName,
                "sizeBytes": vals?.fileSize ?? 0,
                "modifiedUtc": vals?.contentModificationDate.map { fmt.string(from: $0) } ?? "",
                "path": url.path,
            ])
        }
        return items.sorted { ($0["modifiedUtc"] as? String ?? "") > ($1["modifiedUtc"] as? String ?? "") }
    }

    private func downloadICloudBackup(identifier: String, result: @escaping FlutterResult) {
        guard !identifier.isEmpty else {
            result(nil)
            return
        }
        let targetUrl = URL(fileURLWithPath: identifier)
        let resolvedUrl: URL
        if identifier.hasSuffix(".icloud") {
            let parent = targetUrl.deletingLastPathComponent()
            let base = targetUrl.lastPathComponent
            let realName = base.hasPrefix(".") && base.hasSuffix(".icloud")
                ? String(base.dropFirst().dropLast(".icloud".count))
                : base
            resolvedUrl = parent.appendingPathComponent(realName)
        } else {
            resolvedUrl = targetUrl
        }

        DispatchQueue.global(qos: .userInitiated).async {
            try? FileManager.default.startDownloadingUbiquitousItem(at: targetUrl)
            let deadline = Date().addingTimeInterval(20.0)
            while !FileManager.default.fileExists(atPath: resolvedUrl.path) && Date() < deadline {
                Thread.sleep(forTimeInterval: 0.25)
            }
            guard FileManager.default.fileExists(atPath: resolvedUrl.path) else {
                DispatchQueue.main.async { result(nil) }
                return
            }
            var stagedPath: String?
            let coordinator = NSFileCoordinator(filePresenter: nil)
            var coordErr: NSError?
            coordinator.coordinate(readingItemAt: resolvedUrl, options: [], error: &coordErr) { readableUrl in
                let tmpDir = FileManager.default.temporaryDirectory
                    .appendingPathComponent("parabola_icloud_restore", isDirectory: true)
                try? FileManager.default.createDirectory(at: tmpDir, withIntermediateDirectories: true)
                let dest = tmpDir.appendingPathComponent(readableUrl.lastPathComponent)
                try? FileManager.default.removeItem(at: dest)
                if (try? FileManager.default.copyItem(at: readableUrl, to: dest)) != nil {
                    stagedPath = dest.path
                }
            }
            DispatchQueue.main.async { result(stagedPath) }
        }
    }

    private func deleteICloudBackup(identifier: String) -> Bool {
        guard !identifier.isEmpty else { return false }
        let url = URL(fileURLWithPath: identifier)
        var ok = false
        let coordinator = NSFileCoordinator(filePresenter: nil)
        var coordErr: NSError?
        coordinator.coordinate(writingItemAt: url, options: .forDeleting, error: &coordErr) { target in
            ok = (try? FileManager.default.removeItem(at: target)) != nil
        }
        return ok
    }

    private func resolveStickerStagingDirectory() -> URL {
        let base: URL
        if let container = FileManager.default.containerURL(
            forSecurityApplicationGroupIdentifier: "group.science.deptoftheunseen.parabola"
        ) {
            base = container.appendingPathComponent("Stickers", isDirectory: true)
        } else {
            let appSupport = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
                ?? FileManager.default.temporaryDirectory
            base = appSupport.appendingPathComponent("PARABOLA/Stickers", isDirectory: true)
        }
        try? FileManager.default.createDirectory(at: base, withIntermediateDirectories: true)
        return base
    }

    private func shareRichStickerFile(
        path: String,
        title: String,
        altText: String,
        deepLinkUri: String,
        result: @escaping FlutterResult
    ) {
        let clean = path.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !clean.isEmpty, FileManager.default.fileExists(atPath: clean) else {
            result(false)
            return
        }
        let fileUrl = URL(fileURLWithPath: clean)
        var items: [Any] = [fileUrl]
        let caption = [altText, deepLinkUri].filter { !$0.isEmpty }.joined(separator: "\n")
        if !caption.isEmpty {
            items.append(caption)
        }
        presentShareSheet(items: items, subject: title, result: result)
    }

    private func detectCurrentLocation(promptPermission: Bool, result: @escaping FlutterResult) {
        DispatchQueue.main.async {
            var requester: ParabolaLocationRequester?
            let instance = ParabolaLocationRequester(promptPermission: promptPermission) { [weak self] payload in
                result(payload)
                if let req = requester {
                    self?.activeLocationRequesters.removeAll { $0 === req }
                }
            }
            requester = instance
            self.activeLocationRequesters.append(instance)
            instance.start()
        }
    }

    // MARK: - iOS Platform Security (LocalAuthentication + Keychain)

    private func currentPlatformSecurityCapabilities() -> [String: Any] {
        let ctx = LAContext()
        var err: NSError?
        let canOwnerAuth = ctx.canEvaluatePolicy(.deviceOwnerAuthentication, error: &err)
        let canBio = ctx.canEvaluatePolicy(.deviceOwnerAuthenticationWithBiometrics, error: nil)
        let label: String
        let method: String
        if canBio {
            if ctx.biometryType == .faceID {
                label = "Face ID / Device Passcode"
            } else if ctx.biometryType == .touchID {
                label = "Touch ID / Device Passcode"
            } else {
                label = "iOS Biometrics / Passcode"
            }
            method = "biometric_or_screen_lock"
        } else if canOwnerAuth {
            label = "iOS Passcode"
            method = "screen_lock"
        } else {
            label = "Device Passcode Not Set"
            method = "none"
        }
        return [
            "supported": canOwnerAuth,
            "isDeviceSecure": canOwnerAuth,
            "biometricAvailable": canBio,
            "method": method,
            "label": label,
        ]
    }

    private func authenticateAndGetPlatformKey(
        keyId: String,
        reason: String,
        result: @escaping FlutterResult
    ) {
        let ctx = LAContext()
        var err: NSError?
        guard ctx.canEvaluatePolicy(.deviceOwnerAuthentication, error: &err) else {
            result(nil)
            return
        }
        ctx.evaluatePolicy(.deviceOwnerAuthentication, localizedReason: reason) { [weak self] ok, _ in
            DispatchQueue.main.async {
                guard ok, let self = self else {
                    result(nil)
                    return
                }
                result(self.resolveOrCreateKeychainPlatformKey(keyId: keyId))
            }
        }
    }

    private func resolveOrCreateKeychainPlatformKey(keyId: String) -> String? {
        let account = keyId.trimmingCharacters(in: .whitespacesAndNewlines)
        let effectiveAccount = account.isEmpty ? "parabola_vault_default" : account
        let service = "science.deptoftheunseen.parabola.vaultkey"
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: effectiveAccount,
            kSecReturnData as String: true,
            kSecMatchLimit as String: kSecMatchLimitOne,
        ]
        var item: CFTypeRef?
        if SecItemCopyMatching(query as CFDictionary, &item) == errSecSuccess,
           let data = item as? Data,
           data.count == 32
        {
            return data.base64EncodedString()
        }

        var bytes = [UInt8](repeating: 0, count: 32)
        guard SecRandomCopyBytes(kSecRandomDefault, bytes.count, &bytes) == errSecSuccess else {
            return nil
        }
        let rawData = Data(bytes)
        let deleteQuery: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: effectiveAccount,
        ]
        SecItemDelete(deleteQuery as CFDictionary)
        let addQuery: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: effectiveAccount,
            kSecAttrAccessible as String: kSecAttrAccessibleWhenUnlockedThisDeviceOnly,
            kSecValueData as String: rawData,
        ]
        guard SecItemAdd(addQuery as CFDictionary, nil) == errSecSuccess else {
            return nil
        }
        return rawData.base64EncodedString()
    }

    private func deleteKeychainPlatformKey(keyId: String) -> Bool {
        let account = keyId.trimmingCharacters(in: .whitespacesAndNewlines)
        let effectiveAccount = account.isEmpty ? "parabola_vault_default" : account
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: "science.deptoftheunseen.parabola.vaultkey",
            kSecAttrAccount as String: effectiveAccount,
        ]
        let status = SecItemDelete(query as CFDictionary)
        return status == errSecSuccess || status == errSecItemNotFound
    }

    // MARK: - iOS Scheduled Notifications & Deep Link Routing

    private func scheduleLocalAlertNotification(
        notificationId: Int,
        title: String,
        body: String,
        triggerAtEpochMs: Double,
        deepLinkUri: String?,
        result: @escaping FlutterResult
    ) {
        let center = UNUserNotificationCenter.current()
        center.requestAuthorization(options: [.alert, .sound, .badge]) { granted, _ in
            guard granted else {
                DispatchQueue.main.async { result(false) }
                return
            }
            let content = UNMutableNotificationContent()
            content.title = title
            content.body = body
            content.sound = .default
            if let deepLink = deepLinkUri, !deepLink.isEmpty {
                content.userInfo = ["deepLinkUri": deepLink]
            }
            let targetDate = Date(timeIntervalSince1970: triggerAtEpochMs / 1000.0)
            let interval = max(targetDate.timeIntervalSinceNow, 2.0)
            let trigger = UNTimeIntervalNotificationTrigger(timeInterval: interval, repeats: false)
            let req = UNNotificationRequest(
                identifier: "parabola_scheduled_\(notificationId)",
                content: content,
                trigger: trigger
            )
            center.add(req) { err in
                DispatchQueue.main.async { result(err == nil) }
            }
        }
    }

    func userNotificationCenter(
        _ center: UNUserNotificationCenter,
        willPresent notification: UNNotification,
        withCompletionHandler completionHandler: @escaping (UNNotificationPresentationOptions) -> Void
    ) {
        if #available(iOS 14.0, *) {
            completionHandler([.banner, .sound, .list])
        } else {
            completionHandler([.alert, .sound])
        }
    }

    func userNotificationCenter(
        _ center: UNUserNotificationCenter,
        didReceive response: UNNotificationResponse,
        withCompletionHandler completionHandler: @escaping () -> Void
    ) {
        let userInfo = response.notification.request.content.userInfo
        if let deepLink = (userInfo["deepLinkUri"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines),
           !deepLink.isEmpty
        {
            let payload: [String: Any] = [
                "type": "share_payload",
                "shareText": deepLink,
            ]
            if let ch = channel {
                DispatchQueue.main.async {
                    ch.invokeMethod("onIncomingIntent", arguments: payload)
                }
            } else {
                initialIncomingPayload = payload
            }
        }
        completionHandler()
    }

    // MARK: - iOS Contacts Import & Export

    private func currentContactsCapabilities() -> [String: Any] {
        let status = CNContactStore.authorizationStatus(for: .contacts)
        return [
            "supported": true,
            "canImport": true,
            "canExport": true,
            "hasReadPermission": status == .authorized,
            "hasWritePermission": status == .authorized,
            "supportsVCardFallback": true,
        ]
    }

    private func presentSystemContactPicker(result: @escaping FlutterResult) {
        guard pendingContactPickResult == nil else {
            result(nil)
            return
        }
        guard let presenter = topViewController() else {
            result(nil)
            return
        }
        pendingContactPickResult = result
        DispatchQueue.main.async {
            let picker = CNContactPickerViewController()
            picker.delegate = self
            presenter.present(picker, animated: true)
        }
    }

    func contactPickerDidCancel(_ picker: CNContactPickerViewController) {
        let cb = pendingContactPickResult
        pendingContactPickResult = nil
        cb?(nil)
    }

    func contactPicker(_ picker: CNContactPickerViewController, didSelect contact: CNContact) {
        let cb = pendingContactPickResult
        pendingContactPickResult = nil
        let fullName = [contact.givenName, contact.middleName, contact.familyName]
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty }
            .joined(separator: " ")
        let addr = contact.postalAddresses.first?.value
        let bdayStr = Self.birthdayString(contact.birthday)
        let payload = Self.contactPayload(
            contact: contact,
            fullName: fullName,
            address: addr,
            birthday: bdayStr
        )
        cb?(payload)
    }

    private static func firstPhone(_ contact: CNContact) -> String {
        let value = contact.phoneNumbers.first?.value.stringValue
        return value ?? ""
    }

    private static func firstEmail(_ contact: CNContact) -> String {
        let value = contact.emailAddresses.first?.value as String?
        return value ?? ""
    }

    private static func birthdayString(_ birthday: DateComponents?) -> String? {
        guard let b = birthday, let y = b.year, let m = b.month, let d = b.day else {
            return nil
        }
        return String(format: "%04d-%02d-%02d", y, m, d)
    }

    private static func contactPayload(
        contact: CNContact,
        fullName: String,
        address: CNPostalAddress?,
        birthday: String?
    ) -> [String: Any] {
        var out: [String: Any] = [:]
        if !fullName.isEmpty { out["fullName"] = fullName }
        let phone = firstPhone(contact).trimmingCharacters(in: .whitespacesAndNewlines)
        if !phone.isEmpty { out["phone"] = phone }
        let email = firstEmail(contact).trimmingCharacters(in: .whitespacesAndNewlines)
        if !email.isEmpty { out["email"] = email }
        if let addr = address {
            let street = addr.street.trimmingCharacters(in: .whitespacesAndNewlines)
            if !street.isEmpty { out["streetAddress"] = street }
            let city = addr.city.trimmingCharacters(in: .whitespacesAndNewlines)
            if !city.isEmpty { out["city"] = city }
            let region = addr.state.trimmingCharacters(in: .whitespacesAndNewlines)
            if !region.isEmpty { out["region"] = region }
            let postalCode = addr.postalCode.trimmingCharacters(in: .whitespacesAndNewlines)
            if !postalCode.isEmpty { out["postalCode"] = postalCode }
            let country = addr.country.trimmingCharacters(in: .whitespacesAndNewlines)
            if !country.isEmpty { out["country"] = country }
        }
        let org = contact.organizationName.trimmingCharacters(in: .whitespacesAndNewlines)
        if !org.isEmpty { out["organization"] = org }
        if let birthday = birthday, !birthday.isEmpty { out["birthday"] = birthday }
        return out
    }

    private func exportContactToSystemStore(
        contactMap: [String: Any],
        result: @escaping FlutterResult
    ) {
        let store = CNContactStore()
        store.requestAccess(for: .contacts) { granted, _ in
            guard granted else {
                DispatchQueue.main.async { result(false) }
                return
            }
            let mutable = CNMutableContact()
            let fullName = (contactMap["fullName"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
            let parts = fullName.split(separator: " ").map(String.init)
            if parts.count >= 2 {
                mutable.givenName = parts.dropLast().joined(separator: " ")
                mutable.familyName = parts.last ?? ""
            } else {
                mutable.givenName = fullName
            }
            if let phone = (contactMap["phone"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines),
               !phone.isEmpty
            {
                mutable.phoneNumbers = [
                    CNLabeledValue(label: CNLabelPhoneNumberMobile, value: CNPhoneNumber(stringValue: phone))
                ]
            }
            if let email = (contactMap["email"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines),
               !email.isEmpty
            {
                mutable.emailAddresses = [
                    CNLabeledValue(label: CNLabelHome, value: email as NSString)
                ]
            }
            let street = (contactMap["streetAddress"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
            let city = (contactMap["city"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
            let region = (contactMap["region"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
            let postalCode = (contactMap["postalCode"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
            let country = (contactMap["country"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
            if !street.isEmpty || !city.isEmpty || !region.isEmpty || !postalCode.isEmpty || !country.isEmpty {
                let postal = CNMutablePostalAddress()
                postal.street = street
                postal.city = city
                postal.state = region
                postal.postalCode = postalCode
                postal.country = country
                mutable.postalAddresses = [CNLabeledValue(label: CNLabelHome, value: postal)]
            }
            if let org = (contactMap["organization"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines),
               !org.isEmpty
            {
                mutable.organizationName = org
            }
            let saveReq = CNSaveRequest()
            saveReq.add(mutable, toContainerWithIdentifier: nil)
            do {
                try store.execute(saveReq)
                DispatchQueue.main.async { result(true) }
            } catch {
                DispatchQueue.main.async { result(false) }
            }
        }
    }
}

private final class ParabolaLocationRequester: NSObject, CLLocationManagerDelegate {
    private let manager = CLLocationManager()
    private let promptPermission: Bool
    private let completion: ([String: Any]) -> Void
    private var finished = false

    init(promptPermission: Bool, completion: @escaping ([String: Any]) -> Void) {
        self.promptPermission = promptPermission
        self.completion = completion
        super.init()
        manager.delegate = self
        manager.desiredAccuracy = kCLLocationAccuracyKilometer
    }

    func start() {
        let tz = TimeZone.current.identifier
        if let cached = manager.location, abs(cached.timestamp.timeIntervalSinceNow) < 900 {
            finish([
                "lat": cached.coordinate.latitude,
                "lon": cached.coordinate.longitude,
                "timezone": tz,
                "source": "corelocation",
            ])
            return
        }

        let status = manager.authorizationStatus
        switch status {
        case .authorizedWhenInUse, .authorizedAlways:
            requestSingleFix()
        case .notDetermined:
            if promptPermission {
                scheduleTimeout()
                manager.requestWhenInUseAuthorization()
            } else {
                finish(["timezone": tz, "permissionRequired": true])
            }
        default:
            finish(["timezone": tz, "denied": true])
        }
    }

    private func requestSingleFix() {
        scheduleTimeout()
        manager.requestLocation()
    }

    private func scheduleTimeout() {
        DispatchQueue.main.asyncAfter(deadline: .now() + 8.0) { [weak self] in
            guard let self = self, !self.finished else { return }
            if let loc = self.manager.location {
                self.finish([
                    "lat": loc.coordinate.latitude,
                    "lon": loc.coordinate.longitude,
                    "timezone": TimeZone.current.identifier,
                    "source": "corelocation",
                ])
            } else {
                self.finish(["timezone": TimeZone.current.identifier, "timeout": true])
            }
        }
    }

    func locationManagerDidChangeAuthorization(_ manager: CLLocationManager) {
        guard !finished else { return }
        switch manager.authorizationStatus {
        case .authorizedWhenInUse, .authorizedAlways:
            manager.requestLocation()
        case .notDetermined:
            break
        default:
            finish(["timezone": TimeZone.current.identifier, "denied": true])
        }
    }

    func locationManager(_ manager: CLLocationManager, didUpdateLocations locations: [CLLocation]) {
        guard let loc = locations.last else { return }
        finish([
            "lat": loc.coordinate.latitude,
            "lon": loc.coordinate.longitude,
            "timezone": TimeZone.current.identifier,
            "source": "corelocation",
        ])
    }

    func locationManager(_ manager: CLLocationManager, didFailWithError error: Error) {
        finish(["timezone": TimeZone.current.identifier, "error": error.localizedDescription])
    }

    private func finish(_ payload: [String: Any]) {
        guard !finished else { return }
        finished = true
        manager.stopUpdatingLocation()
        manager.delegate = nil
        completion(payload)
    }
}

private let chartWheelConfigKey = "parabola.chartWheelWidget.config"
private let chartWheelWidgetKind = "ParabolaChartWheelWidget"

/// Replaces the chart-wheel timeline in the App Group: `Widgets/chart_wheel/<i>_light.png`,
/// `<i>_dark.png` and `index.json` (`frames: [{date (Unix s), summary, light, dark}]`, `deepLink`).
private func writeChartWheelFrames(_ payload: [String: Any]) -> Bool {
    let fm = FileManager.default
    guard let root = fm.containerURL(
        forSecurityApplicationGroupIdentifier: "group.science.deptoftheunseen.parabola"
    ) else { return false }
    let dir = root.appendingPathComponent("Widgets/chart_wheel", isDirectory: true)
    let frames = (payload["frames"] as? [[String: Any]]) ?? []
    do {
        // Old frames go first, so the folder never mixes two timelines.
        if fm.fileExists(atPath: dir.path) { try fm.removeItem(at: dir) }
        try fm.createDirectory(at: dir, withIntermediateDirectories: true)
        var index: [[String: Any]] = []
        for (i, f) in frames.enumerated() {
            guard let light = (f["light"] as? FlutterStandardTypedData)?.data,
                  let dark = (f["dark"] as? FlutterStandardTypedData)?.data,
                  let ms = (f["date"] as? NSNumber)?.doubleValue else { continue }
            try light.write(to: dir.appendingPathComponent("\(i)_light.png"), options: .atomic)
            try dark.write(to: dir.appendingPathComponent("\(i)_dark.png"), options: .atomic)
            index.append([
                "date": ms / 1000,
                "summary": (f["summary"] as? String) ?? "",
                "light": "\(i)_light.png",
                "dark": "\(i)_dark.png",
            ])
        }
        let json = try JSONSerialization.data(withJSONObject: [
            "frames": index,
            "deepLink": (payload["deepLink"] as? String) ?? "parabola://v1/wheel-widget",
        ])
        try json.write(to: dir.appendingPathComponent("index.json"), options: .atomic)
        #if canImport(WidgetKit)
        if #available(iOS 14.0, *) { WidgetCenter.shared.reloadTimelines(ofKind: chartWheelWidgetKind) }
        #endif
        return true
    } catch {
        return false
    }
}

/// Stores (or with nil, removes) the widgets' wallpaper next to the timeline.
private func writeWidgetWallpaper(_ png: Data?) -> Bool {
    let fm = FileManager.default
    guard let root = fm.containerURL(
        forSecurityApplicationGroupIdentifier: "group.science.deptoftheunseen.parabola"
    ) else { return false }
    let dir = root.appendingPathComponent("Widgets", isDirectory: true)
    let url = dir.appendingPathComponent("wallpaper.png")
    do {
        if let png = png, !png.isEmpty {
            try fm.createDirectory(at: dir, withIntermediateDirectories: true)
            try png.write(to: url, options: .atomic)
        } else if fm.fileExists(atPath: url.path) {
            try fm.removeItem(at: url)
        }
        #if canImport(WidgetKit)
        if #available(iOS 14.0, *) { WidgetCenter.shared.reloadAllTimelines() }
        #endif
        return true
    } catch {
        return false
    }
}

private func writeWidgetTimelineBundle(payload: [String: Any]) -> Bool {
    guard JSONSerialization.isValidJSONObject(payload),
          let data = try? JSONSerialization.data(withJSONObject: payload, options: [.prettyPrinted]) else {
        return false
    }
    let fm = FileManager.default
    let baseDir = fm.containerURL(
        forSecurityApplicationGroupIdentifier: "group.science.deptoftheunseen.parabola"
    ) ?? fm.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
    guard let root = baseDir else { return false }
    let widgetsDir = root.appendingPathComponent("Widgets", isDirectory: true)
    do {
        try fm.createDirectory(at: widgetsDir, withIntermediateDirectories: true)
        try data.write(to: widgetsDir.appendingPathComponent("widget_timeline.json"), options: .atomic)
        #if canImport(WidgetKit)
        if #available(iOS 14.0, *) {
            WidgetCenter.shared.reloadAllTimelines()
        }
        #endif
        #if canImport(WatchConnectivity)
        if let watch = payload["watch"] as? [String: Any],
           let watchJson = try? JSONSerialization.data(withJSONObject: watch) {
            ParabolaWatchLink.shared.send(watchJson)
        }
        #endif
        return true
    } catch {
        return false
    }
}

#if canImport(WatchConnectivity)
/// Pushes the compact `watch` snapshot to the paired Apple Watch (docs/WATCH_INTEGRATIONS.md).
/// updateApplicationContext keeps only the newest value and delivers it when the watch can take it.
private final class ParabolaWatchLink: NSObject, WCSessionDelegate {
    static let shared = ParabolaWatchLink()
    private var pending: Data?
    /// Called on the main queue after a watch command is queued.
    var onCommand: (() -> Void)?
    private static let inboxKey = "parabola.watch.commands.v1"

    /// Activates the session at launch so watch commands are received.
    func start() {
        DispatchQueue.main.async {
            guard WCSession.isSupported() else { return }
            let session = WCSession.default
            if session.delegate == nil { session.delegate = self }
            if session.activationState != .activated { session.activate() }
        }
    }

    func send(_ watchJson: Data) {
        DispatchQueue.main.async {
            guard WCSession.isSupported() else { return }
            self.pending = watchJson
            let session = WCSession.default
            if session.delegate == nil { session.delegate = self }
            if session.activationState == .activated { self.flush(session) } else { session.activate() }
        }
    }

    /// Commands (`parabola-watch-v1` JSON) waiting for Dart; empties the queue.
    func drainCommands() -> [String] {
        let all = UserDefaults.standard.stringArray(forKey: Self.inboxKey) ?? []
        UserDefaults.standard.removeObject(forKey: Self.inboxKey)
        return all
    }

    private func enqueue(_ json: String) {
        DispatchQueue.main.async {
            // Bounded, like the Android inbox: a watch cannot flood the phone.
            guard json.utf8.count <= 4096 else { return }
            var all = UserDefaults.standard.stringArray(forKey: Self.inboxKey) ?? []
            all.append(json)
            UserDefaults.standard.set(Array(all.suffix(20)), forKey: Self.inboxKey)
            self.onCommand?()
        }
    }

    // The watch sends `["cmd": json]` by sendMessage when reachable, else transferUserInfo.
    func session(_ session: WCSession, didReceiveMessage message: [String: Any]) {
        if let json = message["cmd"] as? String { enqueue(json) }
    }

    func session(_ session: WCSession, didReceiveMessage message: [String: Any], replyHandler: @escaping ([String: Any]) -> Void) {
        if let json = message["cmd"] as? String { enqueue(json) }
        replyHandler(["queued": true])
    }

    func session(_ session: WCSession, didReceiveUserInfo userInfo: [String: Any] = [:]) {
        if let json = userInfo["cmd"] as? String { enqueue(json) }
    }

    private func flush(_ session: WCSession) {
        guard let data = pending, session.isPaired, session.isWatchAppInstalled else { return }
        if (try? session.updateApplicationContext(["watchJson": data])) != nil { pending = nil }
    }

    func session(_ session: WCSession, activationDidCompleteWith state: WCSessionActivationState, error: Error?) {
        guard state == .activated else { return }
        DispatchQueue.main.async { self.flush(session) }
    }

    func sessionDidBecomeInactive(_ session: WCSession) {}

    // Switching to another watch: reactivate so the next sync reaches it.
    func sessionDidDeactivate(_ session: WCSession) { session.activate() }
}
#endif
