import AVFoundation
import Cocoa
import Contacts
import CoreLocation
import FlutterMacOS
import GameController
import LocalAuthentication
import PDFKit
import Security
import UniformTypeIdentifiers
import UserNotifications
#if canImport(WidgetKit)
import WidgetKit
#endif

/// Native macOS integration manager for `science.deptoftheunseen.parabola/platform`:
/// AirDrop (`NSSharingService(.sendViaAirDrop)`), Share Sheet (`NSSharingServicePicker`),
/// `NSOpenPanel`, `.parabola` / `parabola://` incoming URLs, external display detection,
/// Touch ID/Keychain vault security, notifications, Contacts, and Vault storage setup.
final class ParabolaMacPlatformPlugin: NSObject,
    FlutterPlugin,
    FlutterAppLifecycleDelegate,
    UNUserNotificationCenterDelegate
{
    static let channelName = "science.deptoftheunseen.parabola/platform"
    static let shared = ParabolaMacPlatformPlugin()

    private var channel: FlutterMethodChannel?
    private var registrar: FlutterPluginRegistrar?
    private var initialIncomingPayload: [String: Any]?
    private let speech = AVSpeechSynthesizer()
    private var activeLocationRequesters: [ParabolaMacLocationRequester] = []

    private override init() {
        super.init()
    }

    static func register(with registrar: FlutterPluginRegistrar) {
        let ch = FlutterMethodChannel(name: channelName, binaryMessenger: registrar.messenger)
        shared.channel = ch
        shared.registrar = registrar
        shared.configureVaultEnvironment()
        UNUserNotificationCenter.current().delegate = shared
        registrar.addMethodCallDelegate(shared, channel: ch)
        shared.watchGamepads()
        registrar.addApplicationDelegate(shared)
        if let pending = shared.initialIncomingPayload {
            shared.initialIncomingPayload = nil
            ch.invokeMethod("onIncomingIntent", arguments: pending)
        }
    }

    /// Sends controller readings to Dart, which Flutter on macOS never sees itself.
    private func watchGamepads() {
        let center = NotificationCenter.default
        func watch(_ controller: GCController) {
            controller.extendedGamepad?.valueChangedHandler = { [weak self] pad, _ in
                self?.sendGamepad(pad)
            }
        }
        GCController.controllers().forEach(watch)
        center.addObserver(forName: .GCControllerDidConnect, object: nil, queue: .main) { note in
            if let controller = note.object as? GCController { watch(controller) }
        }
        center.addObserver(forName: .GCControllerDidDisconnect, object: nil, queue: .main) { [weak self] _ in
            self?.channel?.invokeMethod("onGamepad", arguments: [0, 0, 0, 0, 0, 0, 0])
        }
    }

    private func sendGamepad(_ pad: GCExtendedGamepad) {
        // Bits match PadState in Dart (XInput's layout); down is positive there.
        let buttons: [(GCControllerButtonInput?, Int)] = [
            (pad.dpad.up, 0x1), (pad.dpad.down, 0x2), (pad.dpad.left, 0x4), (pad.dpad.right, 0x8),
            (pad.buttonMenu, 0x10), (pad.buttonOptions, 0x20),
            (pad.leftShoulder, 0x100), (pad.rightShoulder, 0x200),
            (pad.buttonA, 0x1000), (pad.buttonB, 0x2000), (pad.buttonX, 0x4000), (pad.buttonY, 0x8000),
        ]
        let held = buttons.reduce(0) { $1.0?.isPressed == true ? $0 | $1.1 : $0 }
        let values: [Any] = [
            held,
            Double(pad.leftThumbstick.xAxis.value), Double(-pad.leftThumbstick.yAxis.value),
            Double(pad.rightThumbstick.xAxis.value), Double(-pad.rightThumbstick.yAxis.value),
            Double(pad.leftTrigger.value), Double(pad.rightTrigger.value),
        ]
        channel?.invokeMethod("onGamepad", arguments: values)
    }

    func configureVaultEnvironment() {
        let fm = FileManager.default
        if let appSupport = fm.urls(for: .applicationSupportDirectory, in: .userDomainMask).first {
            let vault = appSupport.appendingPathComponent("PARABOLA_VAULT", isDirectory: true)
            let cases = vault.appendingPathComponent("cases", isDirectory: true)
            try? fm.createDirectory(at: cases, withIntermediateDirectories: true)
            setenv("PARABOLA_VAULT_DIR", vault.path, 1)
        }
    }

    @objc(handleOpenURLs:)
    func handleOpen(_ urls: [URL]) -> Bool {
        var handled = false
        for url in urls {
            if ingestIncomingURL(url) {
                handled = true
            }
        }
        return handled
    }

    @objc(handleDidChangeScreenParameters:)
    func handleDidChangeScreenParameters(_ notification: Notification) {
        channel?.invokeMethod("onExternalDisplayChanged", arguments: currentExternalDisplayStatus())
    }

    func handle(_ call: FlutterMethodCall, result: @escaping FlutterResult) {
        let args = call.arguments as? [String: Any]
        switch call.method {
        case "pickFiles":
            let allowMultiple = (args?["allowMultiple"] as? Bool) ?? true
            let mimeTypes = args?["mimeTypes"] as? [String]
            presentOpenPanel(allowMultiple: allowMultiple, mimeTypes: mimeTypes, result: result)

        case "saveDocument":
            let sourcePath = (args?["sourcePath"] as? String) ?? ""
            let suggestedName = (args?["suggestedName"] as? String) ?? "parabola_backup.parabola-backup"
            presentSavePanel(sourcePath: sourcePath, suggestedName: suggestedName, result: result)

        case "pickDirectory":
            presentDirectoryPicker(result: result)

        case "icloudStatus":
            result(currentICloudStatus())

        case "icloudSaveBackup":
            let sourcePath = (args?["sourcePath"] as? String) ?? ""
            let fileName = (args?["fileName"] as? String) ?? "parabola_backup.parabola-backup"
            saveBackupToICloud(sourcePath: sourcePath, fileName: fileName, result: result)

        case "icloudListBackups":
            result(listICloudBackups())

        case "icloudDownloadBackup":
            let identifier = (args?["identifier"] as? String) ?? ""
            downloadICloudBackup(identifier: identifier, result: result)

        case "icloudDeleteBackup":
            let identifier = (args?["identifier"] as? String) ?? ""
            result(deleteICloudBackup(identifier: identifier))

        case "shareNearby":
            let rawPath = (args?["path"] as? String) ?? ""
            guard !rawPath.isEmpty, FileManager.default.fileExists(atPath: rawPath) else {
                result(FlutterError(code: "SHARE_NEARBY_FAILED", message: "File does not exist", details: nil))
                return
            }
            let url = URL(fileURLWithPath: rawPath)
            DispatchQueue.main.async {
                if let airDrop = NSSharingService(named: .sendViaAirDrop),
                   airDrop.canPerform(withItems: [url])
                {
                    airDrop.perform(withItems: [url])
                    result(true)
                    return
                }
                self.presentSharingPicker(items: [url], result: result)
            }

        case "shareFile":
            let rawPath = (args?["path"] as? String) ?? ""
            guard !rawPath.isEmpty, FileManager.default.fileExists(atPath: rawPath) else {
                result(FlutterError(code: "SHARE_FAILED", message: "File does not exist", details: nil))
                return
            }
            var items: [Any] = [URL(fileURLWithPath: rawPath)]
            if let extraText = args?["text"] as? String, !extraText.isEmpty {
                items.append(extraText)
            }
            DispatchQueue.main.async {
                self.presentSharingPicker(items: items, result: result)
            }

        case "shareText":
            let text = (args?["text"] as? String) ?? ""
            DispatchQueue.main.async {
                self.presentSharingPicker(items: [text], result: result)
            }

        case "openFile":
            let rawPath = (args?["path"] as? String) ?? ""
            guard !rawPath.isEmpty, FileManager.default.fileExists(atPath: rawPath) else {
                result(false)
                return
            }
            result(NSWorkspace.shared.open(URL(fileURLWithPath: rawPath)))

        case "printPdf":
            let url = URL(fileURLWithPath: (args?["path"] as? String) ?? "")
            guard let doc = PDFDocument(url: url), let first = doc.page(at: 0) else {
                result(false)
                return
            }
            let size = first.bounds(for: .mediaBox).size
            let info = NSPrintInfo(dictionary: [:])
            info.orientation = size.width > size.height ? .landscape : .portrait
            info.horizontalPagination = .fit
            info.verticalPagination = .fit
            (info.leftMargin, info.rightMargin, info.topMargin, info.bottomMargin) = (0, 0, 0, 0)
            guard let op = doc.printOperation(for: info, scalingMode: .pageScaleToFit, autoRotate: true) else {
                result(false)
                return
            }
            op.jobTitle = (args?["title"] as? String) ?? "PARABOLA"
            // Answer first: the dialog runs until the user is done with it.
            result(true)
            DispatchQueue.main.async {
                if let window = NSApp.keyWindow ?? NSApp.mainWindow {
                    op.runModal(for: window, delegate: nil, didRun: nil, contextInfo: nil)
                } else {
                    op.run()
                }
            }

        case "getPlatformCapabilities":
            // Same keys as iOS; camera/touch keys are left out so Dart keeps its current macOS defaults.
            let os = ProcessInfo.processInfo.operatingSystemVersion
            let ws = NSWorkspace.shared
            result([
                "platform": "macos",
                "osVersion": "\(os.majorVersion).\(os.minorVersion).\(os.patchVersion)",
                "voiceOverRunning": ws.isVoiceOverEnabled,
                "switchControlRunning": ws.isSwitchControlEnabled,
                "reduceMotionEnabled": ws.accessibilityDisplayShouldReduceMotion,
                "darkerSystemColorsEnabled": ws.accessibilityDisplayShouldIncreaseContrast,
            ])

        case "getExternalDisplayStatus":
            result(currentExternalDisplayStatus())

        case "openCastPicker":
            if let prefUrl = URL(string: "x-apple.systempreferences:com.apple.Displays-Settings.extension") {
                NSWorkspace.shared.open(prefUrl)
            }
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

        case "openExternalUrl":
            let rawUrl = (args?["url"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
            guard let url = URL(string: rawUrl),
                  let scheme = url.scheme?.lowercased(),
                  scheme == "https" || scheme == "http"
            else {
                result(false)
                return
            }
            result(NSWorkspace.shared.open(url))

        case "getMessagingCapabilities":
            let dir = resolveMacStickerStagingDirectory()
            result([
                "platform": "macos",
                "supportsRichStickers": true,
                "supportsStickerPacks": true,
                "googleMessagesAvailable": false,
                "iMessageExtensionAvailable": false,
                "stagingDir": dir.path,
            ])

        case "shareRichSticker":
            let rawPath = (args?["path"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
            guard !rawPath.isEmpty, FileManager.default.fileExists(atPath: rawPath) else {
                result(false)
                return
            }
            let fileUrl = URL(fileURLWithPath: rawPath)
            let altText = (args?["altText"] as? String) ?? ""
            let deepLinkUri = (args?["deepLinkUri"] as? String) ?? ""
            var shareItems: [Any] = [fileUrl]
            let caption = [altText, deepLinkUri].filter { !$0.isEmpty }.joined(separator: "\n")
            if !caption.isEmpty { shareItems.append(caption) }
            DispatchQueue.main.async { [weak self] in
                if let view = self?.registrar?.view {
                    let picker = NSSharingServicePicker(items: shareItems)
                    let rect = NSRect(x: view.bounds.midX, y: view.bounds.midY, width: 1, height: 1)
                    picker.show(relativeTo: rect, of: view, preferredEdge: .minY)
                    result(true)
                } else {
                    result(NSWorkspace.shared.open(fileUrl))
                }
            }

        case "stageNativeStickerPack":
            result(resolveMacStickerStagingDirectory().path)

        case "openNewWindow":
            let launchArgs = (args?["args"] as? [String]) ?? ["--new-window"]
            DispatchQueue.main.async {
                if #available(macOS 10.15, *) {
                    let config = NSWorkspace.OpenConfiguration()
                    config.createsNewApplicationInstance = true
                    config.arguments = launchArgs
                    NSWorkspace.shared.openApplication(
                        at: Bundle.main.bundleURL,
                        configuration: config
                    ) { app, error in
                        result(app != nil && error == nil)
                    }
                } else {
                    do {
                        _ = try NSWorkspace.shared.launchApplication(
                            at: Bundle.main.bundleURL,
                            options: [.newInstance],
                            configuration: [.arguments: launchArgs]
                        )
                        result(true)
                    } catch {
                        result(false)
                    }
                }
            }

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

        case "dispatchLocalNotification":
            let title = (args?["title"] as? String) ?? "PARABOLA Alert"
            let body = (args?["body"] as? String) ?? ""
            let deepLinkUri = args?["deepLinkUri"] as? String
            let notificationId = (args?["notificationId"] as? Int) ?? 1001
            scheduleMacLocalAlertNotification(
                identifier: "parabola_alert_\(notificationId)",
                title: title,
                body: body,
                triggerAfterSeconds: 1.0,
                deepLinkUri: deepLinkUri,
                result: result
            )

        case "scheduleLocalNotification":
            let notificationId = (args?["notificationId"] as? Int) ?? 2001
            let title = (args?["title"] as? String) ?? "PARABOLA Alert"
            let body = (args?["body"] as? String) ?? ""
            let triggerAtEpochMs = (args?["triggerAtEpochMs"] as? NSNumber)?.doubleValue ?? (Date().timeIntervalSince1970 * 1000.0 + 60_000.0)
            let deepLinkUri = args?["deepLinkUri"] as? String
            let interval = max((triggerAtEpochMs / 1000.0) - Date().timeIntervalSince1970, 2.0)
            scheduleMacLocalAlertNotification(
                identifier: "parabola_scheduled_\(notificationId)",
                title: title,
                body: body,
                triggerAfterSeconds: interval,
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

        case "requestNotificationPermission":
            // Ask up front (and wait) so the bus never posts into a denied
            // permission; answers with the current state if already decided.
            let center = UNUserNotificationCenter.current()
            center.getNotificationSettings { settings in
                if settings.authorizationStatus == .notDetermined {
                    center.requestAuthorization(options: [.alert, .sound, .badge]) { granted, _ in
                        DispatchQueue.main.async {
                            result(["granted": granted, "runtimePermissionRequired": true])
                        }
                    }
                } else {
                    let ok = settings.authorizationStatus == .authorized
                        || settings.authorizationStatus == .provisional
                    DispatchQueue.main.async {
                        result(["granted": ok, "runtimePermissionRequired": true])
                    }
                }
            }

        case "openNotificationSettings":
            let url = URL(string: "x-apple.systempreferences:com.apple.preference.notifications")
            result(url.map { NSWorkspace.shared.open($0) } ?? false)

        case "getContactsCapabilities":
            let status = CNContactStore.authorizationStatus(for: .contacts)
            result([
                "supported": true,
                "canImport": true,
                "canExport": true,
                "hasReadPermission": status == .authorized,
                "hasWritePermission": status == .authorized,
                "supportsVCardFallback": true,
            ])

        case "pickSystemContact":
            pickMacSystemContact(result: result)

        case "exportToSystemContacts":
            exportContactToMacStore(contactMap: args ?? [:], result: result)

        case "getWidgetCapabilities":
            let hasAppGroup = FileManager.default.containerURL(
                forSecurityApplicationGroupIdentifier: "group.science.deptoftheunseen.parabola"
            ) != nil
            result([
                "supported": true,
                "canPinWidgets": false,
                "platformKind": "macos",
                "supportsLockScreen": false,
                "setupSummary": hasAppGroup
                    ? "App Group linked. Click date/time -> Edit Widgets -> PARABOLA."
                    : "Staged in Application Support; link group.science.deptoftheunseen.parabola for Notification Center WidgetKit.",
            ])

        case "syncWidgetTimeline":
            let ok = writeMacWidgetTimelineBundle(payload: args ?? [:])
            result(ok)

        default:
            result(FlutterMethodNotImplemented)
        }
    }

    private func presentOpenPanel(
        allowMultiple: Bool,
        mimeTypes: [String]?,
        result: @escaping FlutterResult
    ) {
        DispatchQueue.main.async {
            let panel = NSOpenPanel()
            panel.canChooseFiles = true
            panel.canChooseDirectories = false
            panel.allowsMultipleSelection = allowMultiple
            if let mimes = mimeTypes, !mimes.isEmpty {
                var allowed: [UTType] = []
                for m in mimes {
                    if m == "image/*" {
                        allowed.append(.image)
                    } else if m == "application/pdf" {
                        allowed.append(.pdf)
                    } else if m == "text/plain" {
                        allowed.append(.plainText)
                    } else if m.contains("parabola") {
                        if let pb = UTType("science.deptoftheunseen.parabola.bundle") {
                            allowed.append(pb)
                        }
                    } else if let ut = UTType(mimeType: m) {
                        allowed.append(ut)
                    }
                }
                if !allowed.isEmpty {
                    panel.allowedContentTypes = allowed
                }
            }
            let resp = panel.runModal()
            guard resp == .OK else {
                result([[String: Any]]())
                return
            }
            let items: [[String: Any]] = panel.urls.compactMap { url in
                let attrs = try? FileManager.default.attributesOfItem(atPath: url.path)
                let sizeBytes = (attrs?[.size] as? NSNumber)?.int64Value ?? 0
                return [
                    "path": url.path,
                    "name": url.lastPathComponent,
                    "sizeBytes": sizeBytes,
                    "mimeType": self.inferMimeType(url.lastPathComponent),
                ]
            }
            result(items)
        }
    }

    private func presentSharingPicker(items: [Any], result: @escaping FlutterResult) {
        guard let window = NSApp.keyWindow ?? NSApp.mainWindow ?? NSApp.windows.first,
              let contentView = window.contentView
        else {
            result(false)
            return
        }
        let picker = NSSharingServicePicker(items: items)
        let anchorRect = NSRect(
            x: contentView.bounds.midX - 1,
            y: contentView.bounds.midY - 1,
            width: 2,
            height: 2
        )
        picker.show(relativeTo: anchorRect, of: contentView, preferredEdge: .minY)
        result(true)
    }

    private func currentExternalDisplayStatus() -> [String: Any] {
        let screens = NSScreen.screens
        let hasExternal = screens.count > 1
        let targetScreen = hasExternal ? screens[1] : screens.first
        let w = Int(targetScreen?.frame.width ?? 0)
        let h = Int(targetScreen?.frame.height ?? 0)
        return [
            "connected": hasExternal,
            "transport": hasExternal ? "airplay" : "none",
            "deviceName": targetScreen?.localizedName ?? "",
            "width": w,
            "height": h,
        ]
    }

    func ingestIncomingURL(_ url: URL) -> Bool {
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

    private func buildIncomingPayload(from url: URL) -> [String: Any]? {
        if url.scheme?.lowercased() == "parabola" {
            return [
                "type": "share_payload",
                "shareText": url.absoluteString,
            ]
        }
        guard url.isFileURL else { return nil }
        let ext = url.pathExtension.lowercased()
        let attrs = try? FileManager.default.attributesOfItem(atPath: url.path)
        let sizeBytes = (attrs?[.size] as? NSNumber)?.int64Value ?? 0
        if sizeBytes > 0 && sizeBytes <= 4 * 1024 * 1024 && (ext == "parabola" || ext == "json") {
            if let text = try? String(contentsOf: url, encoding: .utf8),
               text.contains("parabola-bundle-v1")
            {
                return [
                    "type": "share_payload",
                    "shareText": text,
                ]
            }
        }
        return [
            "type": "media_file",
            "file": [
                "path": url.path,
                "name": url.lastPathComponent,
                "sizeBytes": sizeBytes,
                "mimeType": inferMimeType(url.lastPathComponent),
            ],
        ]
    }

    private func inferMimeType(_ filename: String) -> String {
        let ext = (filename as NSString).pathExtension.lowercased()
        switch ext {
        case "png": return "image/png"
        case "jpg", "jpeg": return "image/jpeg"
        case "webp": return "image/webp"
        case "pdf": return "application/pdf"
        case "parabola": return "application/vnd.parabola+json"
        case "parabola-backup": return "application/vnd.parabola.backup+json"
        case "txt", "md", "toml", "csv": return "text/plain"
        default: return "application/octet-stream"
        }
    }

    private func presentSavePanel(
        sourcePath: String,
        suggestedName: String,
        result: @escaping FlutterResult
    ) {
        let srcUrl = URL(fileURLWithPath: sourcePath)
        guard FileManager.default.fileExists(atPath: srcUrl.path) else {
            result(["saved": false, "error": "Source backup file missing"])
            return
        }
        DispatchQueue.main.async {
            let panel = NSSavePanel()
            panel.nameFieldStringValue = suggestedName
            panel.canCreateDirectories = true
            let resp = panel.runModal()
            guard resp == .OK, let destUrl = panel.url else {
                result(["saved": false])
                return
            }
            do {
                if FileManager.default.fileExists(atPath: destUrl.path) {
                    try FileManager.default.removeItem(at: destUrl)
                }
                try FileManager.default.copyItem(at: srcUrl, to: destUrl)
                result([
                    "saved": true,
                    "path": destUrl.path,
                    "name": destUrl.lastPathComponent,
                ])
            } catch {
                result(["saved": false, "error": error.localizedDescription])
            }
        }
    }

    private func presentDirectoryPicker(result: @escaping FlutterResult) {
        DispatchQueue.main.async {
            let panel = NSOpenPanel()
            panel.canChooseFiles = false
            panel.canChooseDirectories = true
            panel.allowsMultipleSelection = false
            panel.canCreateDirectories = true
            let resp = panel.runModal()
            guard resp == .OK, let dirUrl = panel.url else {
                result(nil)
                return
            }
            result(dirUrl.path)
        }
    }

    private func resolveMacICloudBackupDir() -> URL? {
        let fm = FileManager.default
        if let container = fm.url(forUbiquityContainerIdentifier: "iCloud.science.deptoftheunseen.parabola")
            ?? fm.url(forUbiquityContainerIdentifier: nil)
        {
            return container.appendingPathComponent("Documents/Backups", isDirectory: true)
        }
        let mobileDocs = fm.homeDirectoryForCurrentUser
            .appendingPathComponent("Library/Mobile Documents/com~apple~CloudDocs", isDirectory: true)
        if fm.fileExists(atPath: mobileDocs.path) {
            return mobileDocs.appendingPathComponent("PARABOLA Backups", isDirectory: true)
        }
        return nil
    }

    private func currentICloudStatus() -> [String: Any] {
        let signedIn = FileManager.default.ubiquityIdentityToken != nil
        let dir = resolveMacICloudBackupDir()
        return [
            "available": signedIn || dir != nil,
            "signedIn": signedIn,
            "containerPath": dir?.path ?? "",
            "requiresPickerFallback": dir == nil,
        ]
    }

    private func saveBackupToICloud(
        sourcePath: String,
        fileName: String,
        result: @escaping FlutterResult
    ) {
        guard let dir = resolveMacICloudBackupDir() else {
            presentSavePanel(sourcePath: sourcePath, suggestedName: fileName, result: result)
            return
        }
        let srcUrl = URL(fileURLWithPath: sourcePath)
        guard FileManager.default.fileExists(atPath: srcUrl.path) else {
            result(["saved": false, "error": "Source backup file missing"])
            return
        }
        DispatchQueue.global(qos: .userInitiated).async {
            do {
                try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
                let destUrl = dir.appendingPathComponent(fileName)
                if FileManager.default.fileExists(atPath: destUrl.path) {
                    try FileManager.default.removeItem(at: destUrl)
                }
                try FileManager.default.copyItem(at: srcUrl, to: destUrl)
                DispatchQueue.main.async {
                    result([
                        "saved": true,
                        "identifier": destUrl.path,
                        "name": destUrl.lastPathComponent,
                        "path": destUrl.path,
                    ])
                }
            } catch {
                DispatchQueue.main.async {
                    result(["saved": false, "error": error.localizedDescription])
                }
            }
        }
    }

    private func listICloudBackups() -> [[String: Any]] {
        guard let dir = resolveMacICloudBackupDir(),
              let urls = try? FileManager.default.contentsOfDirectory(
                at: dir,
                includingPropertiesForKeys: [.fileSizeKey, .contentModificationDateKey],
                options: [.skipsHiddenFiles]
              )
        else {
            return []
        }
        let fmt = ISO8601DateFormatter()
        var rows: [[String: Any]] = []
        for url in urls where url.pathExtension.lowercased() == "parabola-backup" {
            let vals = try? url.resourceValues(forKeys: [.fileSizeKey, .contentModificationDateKey])
            let sz = vals?.fileSize ?? 0
            let mod = vals?.contentModificationDate.map { fmt.string(from: $0) } ?? ""
            rows.append([
                "identifier": url.path,
                "name": url.lastPathComponent,
                "sizeBytes": sz,
                "modifiedUtc": mod,
                "path": url.path,
            ])
        }
        return rows.sorted { ($0["modifiedUtc"] as? String ?? "") > ($1["modifiedUtc"] as? String ?? "") }
    }

    private func downloadICloudBackup(identifier: String, result: @escaping FlutterResult) {
        if identifier.isEmpty || !FileManager.default.fileExists(atPath: identifier) {
            result(nil)
            return
        }
        result(identifier)
    }

    private func deleteICloudBackup(identifier: String) -> Bool {
        guard !identifier.isEmpty, FileManager.default.fileExists(atPath: identifier) else {
            return false
        }
        return (try? FileManager.default.removeItem(atPath: identifier)) != nil
    }

    private func resolveMacStickerStagingDirectory() -> URL {
        let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
            ?? FileManager.default.temporaryDirectory
        let dir = base.appendingPathComponent("PARABOLA/Stickers", isDirectory: true)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir
    }

    private func detectCurrentLocation(promptPermission: Bool, result: @escaping FlutterResult) {
        DispatchQueue.main.async {
            var requester: ParabolaMacLocationRequester?
            let instance = ParabolaMacLocationRequester(promptPermission: promptPermission) { [weak self] payload in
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

    // MARK: - macOS Security (Touch ID / Password + Keychain)

    private func currentPlatformSecurityCapabilities() -> [String: Any] {
        let ctx = LAContext()
        let canOwner = ctx.canEvaluatePolicy(.deviceOwnerAuthentication, error: nil)
        let canBio = ctx.canEvaluatePolicy(.deviceOwnerAuthenticationWithBiometrics, error: nil)
        return [
            "supported": canOwner,
            "isDeviceSecure": canOwner,
            "biometricAvailable": canBio,
            "method": canBio ? "biometric_or_screen_lock" : (canOwner ? "screen_lock" : "none"),
            "label": canBio ? "Touch ID / macOS Password" : (canOwner ? "macOS Account Password" : "Keychain Only"),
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
            result(resolveOrCreateKeychainPlatformKey(keyId: keyId))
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
        let delQ: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: effectiveAccount,
        ]
        SecItemDelete(delQ as CFDictionary)
        let addQ: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: effectiveAccount,
            kSecAttrAccessible as String: kSecAttrAccessibleWhenUnlockedThisDeviceOnly,
            kSecValueData as String: rawData,
        ]
        guard SecItemAdd(addQ as CFDictionary, nil) == errSecSuccess else {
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

    // MARK: - macOS Notifications & Contacts

    private func scheduleMacLocalAlertNotification(
        identifier: String,
        title: String,
        body: String,
        triggerAfterSeconds: Double,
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
            let trigger = UNTimeIntervalNotificationTrigger(
                timeInterval: max(triggerAfterSeconds, 1.0),
                repeats: false
            )
            let req = UNNotificationRequest(identifier: identifier, content: content, trigger: trigger)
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
        if #available(macOS 11.0, *) {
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
        if let deepLink = (response.notification.request.content.userInfo["deepLinkUri"] as? String)?
            .trimmingCharacters(in: .whitespacesAndNewlines),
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

    private func pickMacSystemContact(result: @escaping FlutterResult) {
        let store = CNContactStore()
        store.requestAccess(for: .contacts) { granted, _ in
            guard granted else {
                DispatchQueue.main.async { result(nil) }
                return
            }
            ParabolaMacPlatformPlugin.presentMacContactChooser(store: store, result: result)
        }
    }

    private static func presentMacContactChooser(
        store: CNContactStore,
        result: @escaping FlutterResult
    ) {
        let keys: [CNKeyDescriptor] = [
            CNContactGivenNameKey as CNKeyDescriptor,
            CNContactMiddleNameKey as CNKeyDescriptor,
            CNContactFamilyNameKey as CNKeyDescriptor,
            CNContactPhoneNumbersKey as CNKeyDescriptor,
            CNContactEmailAddressesKey as CNKeyDescriptor,
            CNContactPostalAddressesKey as CNKeyDescriptor,
            CNContactOrganizationNameKey as CNKeyDescriptor,
            CNContactBirthdayKey as CNKeyDescriptor,
        ]
        var fetched: [CNContact] = []
        let req = CNContactFetchRequest(keysToFetch: keys)
        try? store.enumerateContacts(with: req) { contact, stop in
            fetched.append(contact)
            if fetched.count >= 300 {
                stop.pointee = true
            }
        }
        DispatchQueue.main.async {
            showMacContactChooserDialog(contacts: fetched, result: result)
        }
    }

    private static func showMacContactChooserDialog(
        contacts: [CNContact],
        result: @escaping FlutterResult
    ) {
        guard !contacts.isEmpty else {
            result(nil)
            return
        }
        let sorted: [CNContact] = contacts.sorted { lhs, rhs in
            let left = lhs.givenName + " " + lhs.familyName
            let right = rhs.givenName + " " + rhs.familyName
            return left.localizedCaseInsensitiveCompare(right) == .orderedAscending
        }
        let alert = NSAlert()
        alert.messageText = "Import Contact to PARABOLA"
        alert.informativeText = "Choose a contact from your macOS Address Book:"
        let popup = NSPopUpButton(frame: NSRect(x: 0, y: 0, width: 320, height: 26), pullsDown: false)
        for contact in sorted {
            let name: String = [contact.givenName, contact.familyName]
                .filter { !$0.isEmpty }
                .joined(separator: " ")
            let email: String = firstEmail(contact)
            let phone: String = firstPhone(contact)
            let detail: String = email.isEmpty ? phone : email
            let label: String = detail.isEmpty ? "Contact" : "\(name) (\(detail))"
            popup.addItem(withTitle: label)
        }
        alert.accessoryView = popup
        alert.addButton(withTitle: "Import")
        alert.addButton(withTitle: "Cancel")
        let resp = alert.runModal()
        guard resp == .alertFirstButtonReturn else {
            result(nil)
            return
        }
        let idx = popup.indexOfSelectedItem
        guard idx >= 0 && idx < sorted.count else {
            result(nil)
            return
        }
        let contact = sorted[idx]
        let fullName = [contact.givenName, contact.middleName, contact.familyName]
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty }
            .joined(separator: " ")
        let addr = contact.postalAddresses.first?.value
        let bdayStr = birthdayString(contact.birthday)
        let payload = contactPayload(
            contact: contact,
            fullName: fullName,
            address: addr,
            birthday: bdayStr
        )
        result(payload)
    }

    private static func firstEmail(_ contact: CNContact) -> String {
        let value = contact.emailAddresses.first?.value as String?
        return value ?? ""
    }

    private static func firstPhone(_ contact: CNContact) -> String {
        let value = contact.phoneNumbers.first?.value.stringValue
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

    private func exportContactToMacStore(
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
                mutable.emailAddresses = [CNLabeledValue(label: CNLabelHome, value: email as NSString)]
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

private final class ParabolaMacLocationRequester: NSObject, CLLocationManagerDelegate {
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
        if !CLLocationManager.locationServicesEnabled() {
            finish(["timezone": tz, "disabled": true])
            return
        }
        if let cached = manager.location, abs(cached.timestamp.timeIntervalSinceNow) < 900 {
            finish([
                "lat": cached.coordinate.latitude,
                "lon": cached.coordinate.longitude,
                "timezone": tz,
                "source": "corelocation",
            ])
            return
        }

        let status: CLAuthorizationStatus
        if #available(macOS 11.0, *) {
            status = manager.authorizationStatus
        } else {
            status = CLLocationManager.authorizationStatus()
        }

        if status == .denied || status == .restricted {
            finish(["timezone": tz, "denied": true])
            return
        }
        if status == .notDetermined && !promptPermission {
            finish(["timezone": tz, "permissionRequired": true])
            return
        }

        manager.startUpdatingLocation()
        DispatchQueue.main.asyncAfter(deadline: .now() + 8.0) { [weak self] in
            guard let self = self, !self.finished else { return }
            self.manager.stopUpdatingLocation()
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

    func locationManager(_ manager: CLLocationManager, didUpdateLocations locations: [CLLocation]) {
        guard let loc = locations.last else { return }
        manager.stopUpdatingLocation()
        finish([
            "lat": loc.coordinate.latitude,
            "lon": loc.coordinate.longitude,
            "timezone": TimeZone.current.identifier,
            "source": "corelocation",
        ])
    }

    func locationManager(_ manager: CLLocationManager, didFailWithError error: Error) {
        manager.stopUpdatingLocation()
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

private func writeMacWidgetTimelineBundle(payload: [String: Any]) -> Bool {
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
        if #available(macOS 11.0, *) {
            WidgetCenter.shared.reloadAllTimelines()
        }
        #endif
        return true
    } catch {
        return false
    }
}
