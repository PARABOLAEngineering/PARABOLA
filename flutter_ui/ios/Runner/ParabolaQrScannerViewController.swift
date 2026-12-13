import AVFoundation
import CoreImage
import PhotosUI
import UIKit
import UniformTypeIdentifiers

/// Full-screen FOSS iOS QR scanner powered by AVFoundation + CoreImage.
/// Supports single `parabola://v1/s/...` QR codes, animated multipart
/// `parabola://v1/p/<idx>/<total>/<hash8>/<chunk>` QR streams, Photo Library /
/// Files QR image picking, torch toggle, and Simulator fallback.
final class ParabolaQrScannerViewController: UIViewController,
    AVCaptureMetadataOutputObjectsDelegate,
    PHPickerViewControllerDelegate,
    UIDocumentPickerDelegate
{
    var onComplete: ((_ payloads: [String]?, _ fallbackImagePath: String?) -> Void)?

    private let sessionQueue = DispatchQueue(label: "org.parabola.qr.capture")
    private var captureSession: AVCaptureSession?
    private var previewLayer: AVCaptureVideoPreviewLayer?
    private var videoDevice: AVCaptureDevice?

    private let previewContainer = UIView()
    private let reticleView = ScannerReticleOverlayView()
    private let statusLabel = UILabel()
    private let subStatusLabel = UILabel()
    private let progressView = UIProgressView(progressViewStyle: .bar)
    private let torchButton = UIButton(type: .system)
    private let pickImageButton = UIButton(type: .system)
    private let fallbackContainer = UIStackView()

    private var torchEnabled = false
    private var completed = false

    private var activeMultipartHash: String?
    private var activeMultipartTotal = 0
    private var capturedMultipartFrames: [Int: String] = [:]

    private static let multipartRegex = try! NSRegularExpression(
        pattern: "^parabola://v1/p/(\\d+)/(\\d+)/([0-9a-f]{8})/(.+)$"
    )

    override var preferredStatusBarStyle: UIStatusBarStyle { .lightContent }

    override func viewDidLoad() {
        super.viewDidLoad()
        view.backgroundColor = UIColor(red: 0.027, green: 0.043, blue: 0.071, alpha: 1.0)
        buildUi()
        configureCameraAuthorization()
    }

    override func viewDidLayoutSubviews() {
        super.viewDidLayoutSubviews()
        previewLayer?.frame = previewContainer.bounds
        if let conn = previewLayer?.connection, conn.isVideoOrientationSupported {
            if let orientation = view.window?.windowScene?.interfaceOrientation {
                switch orientation {
                case .landscapeLeft: conn.videoOrientation = .landscapeLeft
                case .landscapeRight: conn.videoOrientation = .landscapeRight
                case .portraitUpsideDown: conn.videoOrientation = .portraitUpsideDown
                default: conn.videoOrientation = .portrait
                }
            } else {
                conn.videoOrientation = .portrait
            }
        }
    }

    override func viewWillDisappear(_ animated: Bool) {
        super.viewWillDisappear(animated)
        stopSession()
    }

    private func buildUi() {
        previewContainer.translatesAutoresizingMaskIntoConstraints = false
        previewContainer.isAccessibilityElement = true
        previewContainer.accessibilityLabel = "Camera viewfinder"
        previewContainer.accessibilityHint = "Point the back camera at a QR code. Scanning is automatic."
        view.addSubview(previewContainer)

        reticleView.translatesAutoresizingMaskIntoConstraints = false
        reticleView.backgroundColor = .clear
        reticleView.isUserInteractionEnabled = false
        view.addSubview(reticleView)

        NSLayoutConstraint.activate([
            previewContainer.topAnchor.constraint(equalTo: view.topAnchor),
            previewContainer.bottomAnchor.constraint(equalTo: view.bottomAnchor),
            previewContainer.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            previewContainer.trailingAnchor.constraint(equalTo: view.trailingAnchor),

            reticleView.topAnchor.constraint(equalTo: view.topAnchor),
            reticleView.bottomAnchor.constraint(equalTo: view.bottomAnchor),
            reticleView.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            reticleView.trailingAnchor.constraint(equalTo: view.trailingAnchor),
        ])

        // Top bar
        let topBar = UIView()
        topBar.translatesAutoresizingMaskIntoConstraints = false
        topBar.backgroundColor = UIColor(red: 0.027, green: 0.043, blue: 0.071, alpha: 0.72)
        view.addSubview(topBar)

        let titleLabel = UILabel()
        titleLabel.text = "PARABOLA QR SCANNER"
        titleLabel.textColor = UIColor(red: 0.929, green: 0.949, blue: 0.980, alpha: 1.0)
        titleLabel.font = Self.scaledFont(15, .heavy, .headline)
        titleLabel.adjustsFontForContentSizeCategory = true
        titleLabel.numberOfLines = 0
        titleLabel.accessibilityLabel = "PARABOLA QR scanner"
        titleLabel.accessibilityTraits = .header

        let subtitle = UILabel()
        subtitle.text = "Point at single or animated case QR"
        subtitle.textColor = UIColor(red: 0.557, green: 0.608, blue: 0.710, alpha: 1.0)
        subtitle.font = Self.scaledFont(12, .medium, .caption1)
        subtitle.adjustsFontForContentSizeCategory = true
        subtitle.numberOfLines = 0

        let titleStack = UIStackView(arrangedSubviews: [titleLabel, subtitle])
        titleStack.axis = .vertical
        titleStack.spacing = 2
        titleStack.translatesAutoresizingMaskIntoConstraints = false

        styleActionButton(
            torchButton,
            title: "FLASH",
            bg: UIColor(red: 0.090, green: 0.129, blue: 0.200, alpha: 1.0),
            fg: UIColor(red: 0.486, green: 0.878, blue: 0.957, alpha: 1.0)
        )
        torchButton.isHidden = true
        torchButton.accessibilityLabel = "Flash"
        torchButton.accessibilityValue = "Off"
        torchButton.addTarget(self, action: #selector(toggleTorch), for: .touchUpInside)

        let closeBtn = UIButton(type: .system)
        styleActionButton(
            closeBtn,
            title: "CLOSE",
            bg: UIColor(red: 0.090, green: 0.129, blue: 0.200, alpha: 1.0),
            fg: UIColor(red: 0.929, green: 0.949, blue: 0.980, alpha: 1.0)
        )
        closeBtn.addTarget(self, action: #selector(cancelScan), for: .touchUpInside)
        closeBtn.accessibilityLabel = "Close scanner"
        closeBtn.accessibilityUserInputLabels = ["Close", "Close scanner"]

        let btnRow = UIStackView(arrangedSubviews: [torchButton, closeBtn])
        btnRow.axis = .horizontal
        btnRow.spacing = 8
        btnRow.translatesAutoresizingMaskIntoConstraints = false

        topBar.addSubview(titleStack)
        topBar.addSubview(btnRow)

        NSLayoutConstraint.activate([
            topBar.topAnchor.constraint(equalTo: view.topAnchor),
            topBar.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            topBar.trailingAnchor.constraint(equalTo: view.trailingAnchor),

            titleStack.topAnchor.constraint(equalTo: view.safeAreaLayoutGuide.topAnchor, constant: 10),
            titleStack.leadingAnchor.constraint(equalTo: topBar.leadingAnchor, constant: 16),
            titleStack.bottomAnchor.constraint(equalTo: topBar.bottomAnchor, constant: -12),
            titleStack.trailingAnchor.constraint(lessThanOrEqualTo: btnRow.leadingAnchor, constant: -12),

            btnRow.centerYAnchor.constraint(equalTo: titleStack.centerYAnchor),
            btnRow.trailingAnchor.constraint(equalTo: topBar.trailingAnchor, constant: -16),
        ])

        // Bottom card
        let bottomBar = UIView()
        bottomBar.translatesAutoresizingMaskIntoConstraints = false
        bottomBar.backgroundColor = UIColor(red: 0.039, green: 0.063, blue: 0.106, alpha: 0.86)
        view.addSubview(bottomBar)

        statusLabel.text = "Align QR code inside frame"
        statusLabel.textColor = UIColor(red: 0.929, green: 0.949, blue: 0.980, alpha: 1.0)
        statusLabel.font = Self.scaledFont(14, .bold, .subheadline)
        statusLabel.adjustsFontForContentSizeCategory = true
        statusLabel.numberOfLines = 0

        subStatusLabel.text = "Supports compressed chart & animated multipart case QR streams"
        subStatusLabel.textColor = UIColor(red: 0.557, green: 0.608, blue: 0.710, alpha: 1.0)
        subStatusLabel.font = Self.scaledFont(12, .regular, .caption1)
        subStatusLabel.adjustsFontForContentSizeCategory = true
        subStatusLabel.numberOfLines = 0

        progressView.isHidden = true
        progressView.progress = 0
        progressView.progressTintColor = UIColor(red: 0.486, green: 0.878, blue: 0.957, alpha: 1.0)
        progressView.trackTintColor = UIColor(red: 0.090, green: 0.129, blue: 0.200, alpha: 1.0)

        styleActionButton(
            pickImageButton,
            title: "PICK QR IMAGE FROM DEVICE",
            bg: UIColor(red: 0.2, green: 0.38, blue: 0.86, alpha: 1.0),
            fg: .white
        )
        pickImageButton.addTarget(self, action: #selector(pickQrImageTapped), for: .touchUpInside)

        let bottomStack = UIStackView(arrangedSubviews: [statusLabel, subStatusLabel, progressView, pickImageButton])
        bottomStack.axis = .vertical
        bottomStack.spacing = 8
        bottomStack.translatesAutoresizingMaskIntoConstraints = false
        bottomBar.addSubview(bottomStack)

        NSLayoutConstraint.activate([
            bottomBar.bottomAnchor.constraint(equalTo: view.bottomAnchor),
            bottomBar.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            bottomBar.trailingAnchor.constraint(equalTo: view.trailingAnchor),

            bottomStack.topAnchor.constraint(equalTo: bottomBar.topAnchor, constant: 14),
            bottomStack.leadingAnchor.constraint(equalTo: bottomBar.leadingAnchor, constant: 18),
            bottomStack.trailingAnchor.constraint(equalTo: bottomBar.trailingAnchor, constant: -18),
            bottomStack.bottomAnchor.constraint(equalTo: view.safeAreaLayoutGuide.bottomAnchor, constant: -14),
            pickImageButton.heightAnchor.constraint(greaterThanOrEqualToConstant: 42),
        ])

        // Permission / Simulator Fallback
        fallbackContainer.axis = .vertical
        fallbackContainer.alignment = .fill
        fallbackContainer.spacing = 12
        fallbackContainer.isHidden = true
        fallbackContainer.translatesAutoresizingMaskIntoConstraints = false
        fallbackContainer.accessibilityViewIsModal = true
        fallbackContainer.backgroundColor = UIColor(red: 0.027, green: 0.043, blue: 0.071, alpha: 0.92)
        fallbackContainer.isLayoutMarginsRelativeArrangement = true
        fallbackContainer.layoutMargins = UIEdgeInsets(top: 28, left: 24, bottom: 28, right: 24)
        fallbackContainer.layer.cornerRadius = 16
        fallbackContainer.layer.borderWidth = 1
        fallbackContainer.layer.borderColor = UIColor(white: 1.0, alpha: 0.15).cgColor

        let fbTitle = UILabel()
        fbTitle.text = "Camera Unavailable or Permission Needed"
        fbTitle.textColor = UIColor(red: 0.929, green: 0.949, blue: 0.980, alpha: 1.0)
        fbTitle.font = Self.scaledFont(16, .bold, .headline)
        fbTitle.adjustsFontForContentSizeCategory = true
        fbTitle.accessibilityTraits = .header
        fbTitle.textAlignment = .center
        fbTitle.numberOfLines = 0

        let fbBody = UILabel()
        fbBody.text = "Allow camera access in Settings to scan live QR codes, or pick a QR screenshot from Photos or Files."
        fbBody.textColor = UIColor(red: 0.557, green: 0.608, blue: 0.710, alpha: 1.0)
        fbBody.font = Self.scaledFont(13, .regular, .footnote)
        fbBody.adjustsFontForContentSizeCategory = true
        fbBody.textAlignment = .center
        fbBody.numberOfLines = 0

        let fbPick = UIButton(type: .system)
        styleActionButton(fbPick, title: "PICK QR IMAGE", bg: UIColor(red: 0.2, green: 0.38, blue: 0.86, alpha: 1.0), fg: .white)
        fbPick.addTarget(self, action: #selector(pickQrImageTapped), for: .touchUpInside)

        let fbSettings = UIButton(type: .system)
        styleActionButton(fbSettings, title: "OPEN SETTINGS", bg: UIColor(red: 0.090, green: 0.129, blue: 0.200, alpha: 1.0), fg: UIColor(red: 0.486, green: 0.878, blue: 0.957, alpha: 1.0))
        fbSettings.addTarget(self, action: #selector(openSettingsTapped), for: .touchUpInside)

        let fbCancel = UIButton(type: .system)
        styleActionButton(fbCancel, title: "CANCEL", bg: UIColor(red: 0.090, green: 0.129, blue: 0.200, alpha: 1.0), fg: UIColor(red: 0.557, green: 0.608, blue: 0.710, alpha: 1.0))
        fbCancel.addTarget(self, action: #selector(cancelScan), for: .touchUpInside)

        [fbTitle, fbBody, fbPick, fbSettings, fbCancel].forEach { fallbackContainer.addArrangedSubview($0) }
        view.addSubview(fallbackContainer)

        NSLayoutConstraint.activate([
            fallbackContainer.centerYAnchor.constraint(equalTo: view.centerYAnchor),
            fallbackContainer.leadingAnchor.constraint(equalTo: view.leadingAnchor, constant: 24),
            fallbackContainer.trailingAnchor.constraint(equalTo: view.trailingAnchor, constant: -24),
            fallbackContainer.topAnchor.constraint(greaterThanOrEqualTo: view.safeAreaLayoutGuide.topAnchor),
            fallbackContainer.bottomAnchor.constraint(lessThanOrEqualTo: view.safeAreaLayoutGuide.bottomAnchor),
        ])
    }

    private func styleActionButton(_ button: UIButton, title: String, bg: UIColor, fg: UIColor) {
        var config = UIButton.Configuration.filled()
        config.title = title
        config.baseBackgroundColor = bg
        config.baseForegroundColor = fg
        config.cornerStyle = .fixed
        config.background.cornerRadius = 10
        config.background.strokeWidth = 1
        config.background.strokeColor = UIColor(white: 1.0, alpha: 0.18)
        config.contentInsets = NSDirectionalEdgeInsets(top: 9, leading: 14, bottom: 9, trailing: 14)
        config.titleTextAttributesTransformer = UIConfigurationTextAttributesTransformer { incoming in
            var outgoing = incoming
            outgoing.font = Self.scaledFont(12, .bold, .footnote)
            return outgoing
        }
        button.configuration = config
        // 44pt minimum touch target (Apple HIG / WCAG 2.5.5).
        button.heightAnchor.constraint(greaterThanOrEqualToConstant: 44).isActive = true
    }

    private static func scaledFont(_ size: CGFloat, _ weight: UIFont.Weight, _ style: UIFont.TextStyle) -> UIFont {
        UIFontMetrics(forTextStyle: style).scaledFont(for: .systemFont(ofSize: size, weight: weight))
    }

    private static var motionAnimated: Bool { !UIAccessibility.isReduceMotionEnabled }

    private static func announce(_ text: String, queued: Bool = false) {
        let message = NSAttributedString(string: text, attributes: [.accessibilitySpeechQueueAnnouncement: queued])
        UIAccessibility.post(notification: .announcement, argument: message)
    }

    private func showFallback() {
        fallbackContainer.isHidden = false
        UIAccessibility.post(notification: .screenChanged, argument: fallbackContainer.arrangedSubviews.first)
    }

    override func viewDidAppear(_ animated: Bool) {
        super.viewDidAppear(animated)
        guard fallbackContainer.isHidden else { return }
        UIAccessibility.post(
            notification: .screenChanged,
            argument: "QR scanner. Hold the back camera about 30 centimetres from a PARABOLA QR code. It scans by itself; animated codes take a few seconds."
        )
    }

    // VoiceOver two-finger scrub (Z) closes the scanner.
    override func accessibilityPerformEscape() -> Bool {
        cancelScan()
        return true
    }

    private func configureCameraAuthorization() {
        if AVCaptureDevice.default(for: .video) == nil {
            showFallback()
            return
        }
        switch AVCaptureDevice.authorizationStatus(for: .video) {
        case .authorized:
            setupCaptureSession()
        case .notDetermined:
            AVCaptureDevice.requestAccess(for: .video) { [weak self] granted in
                DispatchQueue.main.async {
                    guard let self = self else { return }
                    if granted {
                        self.setupCaptureSession()
                    } else {
                        self.showFallback()
                    }
                }
            }
        default:
            showFallback()
        }
    }

    private func setupCaptureSession() {
        sessionQueue.async { [weak self] in
            guard let self = self else { return }
            let session = AVCaptureSession()
            session.beginConfiguration()
            session.sessionPreset = .high

            guard let device = AVCaptureDevice.default(.builtInWideAngleCamera, for: .video, position: .back)
                ?? AVCaptureDevice.default(for: .video),
                let input = try? AVCaptureDeviceInput(device: device),
                session.canAddInput(input)
            else {
                session.commitConfiguration()
                DispatchQueue.main.async { self.showFallback() }
                return
            }
            session.addInput(input)
            self.videoDevice = device

            if device.isFocusModeSupported(.continuousAutoFocus) {
                try? device.lockForConfiguration()
                device.focusMode = .continuousAutoFocus
                device.unlockForConfiguration()
            }

            let output = AVCaptureMetadataOutput()
            guard session.canAddOutput(output) else {
                session.commitConfiguration()
                return
            }
            session.addOutput(output)
            output.setMetadataObjectsDelegate(self, queue: DispatchQueue.main)
            if output.availableMetadataObjectTypes.contains(.qr) {
                output.metadataObjectTypes = [.qr]
            }

            session.commitConfiguration()
            self.captureSession = session

            DispatchQueue.main.async {
                let layer = AVCaptureVideoPreviewLayer(session: session)
                layer.videoGravity = .resizeAspectFill
                layer.frame = self.previewContainer.bounds
                self.previewContainer.layer.addSublayer(layer)
                self.previewLayer = layer
                self.torchButton.isHidden = !device.hasTorch
                self.fallbackContainer.isHidden = true
            }

            session.startRunning()
        }
    }

    private func stopSession() {
        let sess = captureSession
        captureSession = nil
        sessionQueue.async {
            sess?.stopRunning()
        }
    }

    func metadataOutput(
        _ output: AVCaptureMetadataOutput,
        didOutput metadataObjects: [AVMetadataObject],
        from connection: AVCaptureConnection
    ) {
        guard !completed else { return }
        for obj in metadataObjects {
            if let code = obj as? AVMetadataMachineReadableCodeObject,
               let text = code.stringValue?.trimmingCharacters(in: .whitespacesAndNewlines),
               !text.isEmpty {
                handleDecodedText(text)
                if completed { break }
            }
        }
    }

    private func handleDecodedText(_ rawText: String) {
        guard !completed else { return }
        let trimmed = rawText.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }

        let ns = trimmed as NSString
        let range = NSRange(location: 0, length: ns.length)
        guard let match = Self.multipartRegex.firstMatch(in: trimmed, range: range),
              let idx = Int(ns.substring(with: match.range(at: 1))),
              let total = Int(ns.substring(with: match.range(at: 2))),
              total > 0, idx > 0, idx <= total
        else {
            UINotificationFeedbackGenerator().notificationOccurred(.success)
            finish(payloads: [trimmed], fallbackPath: nil)
            return
        }

        let hash8 = ns.substring(with: match.range(at: 3))
        if activeMultipartHash != hash8 || activeMultipartTotal != total {
            activeMultipartHash = hash8
            activeMultipartTotal = total
            capturedMultipartFrames.removeAll()
        }

        let isNew = capturedMultipartFrames[idx] == nil
        capturedMultipartFrames[idx] = trimmed
        if isNew {
            UIImpactFeedbackGenerator(style: .light).impactOccurred()
            Self.announce("Part \(capturedMultipartFrames.count) of \(total)")
        }

        let count = capturedMultipartFrames.count
        progressView.isHidden = false
        progressView.setProgress(Float(count) / Float(total), animated: Self.motionAnimated)
        statusLabel.text = "Animated QR: captured \(count) of \(total) parts"
        subStatusLabel.text = "Keep the camera still while the code cycles through its parts."

        if count >= total {
            let ordered = (1...total).compactMap { capturedMultipartFrames[$0] }
            if ordered.count == total {
                UINotificationFeedbackGenerator().notificationOccurred(.success)
                finish(payloads: ordered, fallbackPath: nil)
            }
        }
    }

    @objc private func toggleTorch() {
        guard let device = videoDevice, device.hasTorch else { return }
        do {
            try device.lockForConfiguration()
            torchEnabled.toggle()
            if torchEnabled {
                try device.setTorchModeOn(level: AVCaptureDevice.maxAvailableTorchLevel)
            } else {
                device.torchMode = .off
            }
            device.unlockForConfiguration()
            var config = torchButton.configuration
            config?.title = torchEnabled ? "FLASH ON" : "FLASH"
            torchButton.configuration = config
            torchButton.accessibilityValue = torchEnabled ? "On" : "Off"
        } catch {}
    }

    @objc private func pickQrImageTapped() {
        let sheet = UIAlertController(title: "Scan QR Image", message: nil, preferredStyle: .actionSheet)
        sheet.addAction(UIAlertAction(title: "Photo Library", style: .default) { [weak self] _ in
            guard let self = self else { return }
            var config = PHPickerConfiguration(photoLibrary: .shared())
            config.selectionLimit = 1
            config.filter = .images
            let picker = PHPickerViewController(configuration: config)
            picker.delegate = self
            self.present(picker, animated: true)
        })
        sheet.addAction(UIAlertAction(title: "Browse Files", style: .default) { [weak self] _ in
            guard let self = self else { return }
            let doc = UIDocumentPickerViewController(forOpeningContentTypes: [.image], asCopy: true)
            doc.allowsMultipleSelection = false
            doc.delegate = self
            self.present(doc, animated: true)
        })
        sheet.addAction(UIAlertAction(title: "Cancel", style: .cancel))
        if let pop = sheet.popoverPresentationController {
            pop.sourceView = pickImageButton
            pop.sourceRect = pickImageButton.bounds
        }
        present(sheet, animated: true)
    }

    @objc private func openSettingsTapped() {
        if let url = URL(string: UIApplication.openSettingsURLString) {
            UIApplication.shared.open(url)
        }
    }

    @objc private func cancelScan() {
        finish(payloads: nil, fallbackPath: nil)
    }

    private func finish(payloads: [String]?, fallbackPath: String?) {
        guard !completed else { return }
        completed = true
        stopSession()
        let cb = onComplete
        onComplete = nil
        let spoken: String? = payloads == nil
            ? (fallbackPath == nil ? nil : "Reading the QR image.")
            : "QR code scanned."
        dismiss(animated: true) {
            if let spoken = spoken { Self.announce(spoken, queued: true) }
            cb?(payloads, fallbackPath)
        }
    }

    func picker(_ picker: PHPickerViewController, didFinishPicking results: [PHPickerResult]) {
        picker.dismiss(animated: true)
        guard let provider = results.first?.itemProvider else { return }
        if provider.hasItemConformingToTypeIdentifier(UTType.image.identifier) {
            provider.loadFileRepresentation(forTypeIdentifier: UTType.image.identifier) { [weak self] url, _ in
                guard let self = self else { return }
                if let url = url, let staged = self.stageTempImage(from: url, suggestedName: provider.suggestedName) {
                    self.processPickedImageFile(path: staged)
                    return
                }
                provider.loadObject(ofClass: UIImage.self) { [weak self] obj, _ in
                    guard let self = self, let img = obj as? UIImage else { return }
                    self.processPickedUiImage(img)
                }
            }
        }
    }

    func documentPicker(_ controller: UIDocumentPickerViewController, didPickDocumentsAt urls: [URL]) {
        guard let url = urls.first else { return }
        if let staged = stageTempImage(from: url, suggestedName: url.lastPathComponent) {
            processPickedImageFile(path: staged)
        }
    }

    private func processPickedImageFile(path: String) {
        if let img = UIImage(contentsOfFile: path), let text = detectQrFromUiImage(img) {
            try? FileManager.default.removeItem(atPath: path)
            DispatchQueue.main.async { self.handleDecodedText(text) }
        } else {
            // Fall back to Rust rqrr in Dart layer, matching Android
            DispatchQueue.main.async { self.finish(payloads: nil, fallbackPath: path) }
        }
    }

    private func processPickedUiImage(_ img: UIImage) {
        if let text = detectQrFromUiImage(img) {
            DispatchQueue.main.async { self.handleDecodedText(text) }
            return
        }
        if let pngData = img.pngData(), let path = writeTempBytes(pngData, filename: "qr_image.png") {
            DispatchQueue.main.async { self.finish(payloads: nil, fallbackPath: path) }
        }
    }

    private func detectQrFromUiImage(_ image: UIImage) -> String? {
        guard let detector = CIDetector(
            ofType: CIDetectorTypeQRCode,
            context: nil,
            options: [CIDetectorAccuracy: CIDetectorAccuracyHigh]
        ) else { return nil }

        let target: UIImage
        let maxDim = max(image.size.width, image.size.height)
        if maxDim > 1600 {
            let scale = 1600.0 / maxDim
            let sz = CGSize(width: image.size.width * scale, height: image.size.height * scale)
            let renderer = UIGraphicsImageRenderer(size: sz)
            target = renderer.image { _ in image.draw(in: CGRect(origin: .zero, size: sz)) }
        } else {
            target = image
        }

        guard let ciImg = CIImage(image: target) else { return nil }
        let features = detector.features(in: ciImg)
        if let msg = features.compactMap({ ($0 as? CIQRCodeFeature)?.messageString?.trimmingCharacters(in: .whitespacesAndNewlines) }).first(where: { !$0.isEmpty }) {
            return msg
        }

        if let invFilter = CIFilter(name: "CIColorInvert") {
            invFilter.setValue(ciImg, forKey: kCIInputImageKey)
            if let invOut = invFilter.outputImage {
                let invFeatures = detector.features(in: invOut)
                if let msg = invFeatures.compactMap({ ($0 as? CIQRCodeFeature)?.messageString?.trimmingCharacters(in: .whitespacesAndNewlines) }).first(where: { !$0.isEmpty }) {
                    return msg
                }
            }
        }
        return nil
    }

    private func stageTempImage(from src: URL, suggestedName: String?) -> String? {
        let accessed = src.startAccessingSecurityScopedResource()
        defer { if accessed { src.stopAccessingSecurityScopedResource() } }
        guard let cacheDir = FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask).first else { return nil }
        let dir = cacheDir.appendingPathComponent("picked_qr/\(UUID().uuidString)", isDirectory: true)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        let rawName = (suggestedName?.isEmpty == false ? suggestedName! : src.lastPathComponent)
        let ext = src.pathExtension.isEmpty ? "png" : src.pathExtension
        let safeBase = rawName.replacingOccurrences(of: "/", with: "_").replacingOccurrences(of: "..", with: "_")
        let finalName = safeBase.contains(".") ? safeBase : "\(safeBase).\(ext)"
        let dest = dir.appendingPathComponent(finalName)
        do {
            if FileManager.default.fileExists(atPath: dest.path) {
                try FileManager.default.removeItem(at: dest)
            }
            try FileManager.default.copyItem(at: src, to: dest)
            return dest.path
        } catch {
            return nil
        }
    }

    private func writeTempBytes(_ data: Data, filename: String) -> String? {
        guard let cacheDir = FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask).first else { return nil }
        let dir = cacheDir.appendingPathComponent("picked_qr/\(UUID().uuidString)", isDirectory: true)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        let dest = dir.appendingPathComponent(filename)
        do {
            try data.write(to: dest, options: .atomic)
            return dest.path
        } catch {
            return nil
        }
    }

    private final class ScannerReticleOverlayView: UIView {
        override func draw(_ rect: CGRect) {
            guard let ctx = UIGraphicsGetCurrentContext() else { return }
            let side = min(max(min(rect.width, rect.height) * 0.68, 220), 420)
            let box = CGRect(
                x: (rect.width - side) / 2,
                y: (rect.height - side) / 2,
                width: side,
                height: side
            )
            ctx.setFillColor(UIColor(red: 0.027, green: 0.043, blue: 0.071, alpha: 0.56).cgColor)
            let outer = UIBezierPath(rect: rect)
            let hole = UIBezierPath(roundedRect: box, cornerRadius: 20)
            outer.append(hole)
            outer.usesEvenOddFillRule = true
            ctx.addPath(outer.cgPath)
            ctx.fillPath(using: .evenOdd)

            let borderPath = UIBezierPath(roundedRect: box, cornerRadius: 20)
            UIColor(red: 0.486, green: 0.878, blue: 0.957, alpha: 0.55).setStroke()
            borderPath.lineWidth = 2.0
            borderPath.stroke()

            let cLen = side * 0.14
            let corners = UIBezierPath()
            corners.lineCapStyle = .round
            corners.lineWidth = 4.0
            let left = box.minX, right = box.maxX, top = box.minY, bottom = box.maxY

            corners.move(to: CGPoint(x: left, y: top + cLen))
            corners.addLine(to: CGPoint(x: left, y: top + 14))
            corners.addQuadCurve(to: CGPoint(x: left + 14, y: top), controlPoint: CGPoint(x: left, y: top))
            corners.addLine(to: CGPoint(x: left + cLen, y: top))

            corners.move(to: CGPoint(x: right - cLen, y: top))
            corners.addLine(to: CGPoint(x: right - 14, y: top))
            corners.addQuadCurve(to: CGPoint(x: right, y: top + 14), controlPoint: CGPoint(x: right, y: top))
            corners.addLine(to: CGPoint(x: right, y: top + cLen))

            corners.move(to: CGPoint(x: left, y: bottom - cLen))
            corners.addLine(to: CGPoint(x: left, y: bottom - 14))
            corners.addQuadCurve(to: CGPoint(x: left + 14, y: bottom), controlPoint: CGPoint(x: left, y: bottom))
            corners.addLine(to: CGPoint(x: left + cLen, y: bottom))

            corners.move(to: CGPoint(x: right - cLen, y: bottom))
            corners.addLine(to: CGPoint(x: right - 14, y: bottom))
            corners.addQuadCurve(to: CGPoint(x: right, y: bottom - 14), controlPoint: CGPoint(x: right, y: bottom))
            corners.addLine(to: CGPoint(x: right, y: bottom - cLen))

            UIColor(red: 0.369, green: 0.545, blue: 1.0, alpha: 1.0).setStroke()
            corners.stroke()
        }
    }
}
