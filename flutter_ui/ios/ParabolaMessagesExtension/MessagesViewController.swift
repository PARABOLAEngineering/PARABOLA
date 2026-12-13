import UIKit
import Messages

/// Shared App Group identifier linking the main PARABOLA iOS app and the iMessage Extension.
private let parabolaAppGroupId = "group.science.deptoftheunseen.parabola"

// Same spoken-form table as ParabolaWidgetsExtension/ParabolaWidgetsBundle.swift (separate target); keep in step.
/// VoiceOver reads astrology glyphs as symbol names ("black sun with rays") or not at all,
/// so every widget string gets a spoken form: "☽ 18° Tau 42′" -> "Moon 18 degrees Taurus 42 minutes".
private let parabolaSpokenGlyphs: [(String, String)] = [
    ("☉", "Sun"), ("☽", "Moon"), ("☾", "Moon"), ("☿", "Mercury"), ("♀", "Venus"), ("♂", "Mars"),
    ("♃", "Jupiter"), ("♄", "Saturn"), ("♅", "Uranus"), ("♆", "Neptune"), ("♇", "Pluto"),
    ("⚷", "Chiron"), ("☊", "North Node"), ("☋", "South Node"), ("⊗", "Part of Fortune"),
    ("♈", "Aries"), ("♉", "Taurus"), ("♊", "Gemini"), ("♋", "Cancer"), ("♌", "Leo"), ("♍", "Virgo"),
    ("♎", "Libra"), ("♏", "Scorpio"), ("♐", "Sagittarius"), ("♑", "Capricorn"), ("♒", "Aquarius"), ("♓", "Pisces"),
    ("☌", "conjunct"), ("☍", "opposite"), ("□", "square"), ("△", "trine"), ("⚹", "sextile"), ("✶", "sextile"),
    ("°", " degrees "), ("′", " minutes "), ("″", " seconds "), ("·", ", "), ("→", " to "),
    ("🔒", "locked"), ("★", ""), ("ƒ", ""), ("λ", ""),
]

private let parabolaSpokenPatterns: [(String, String)] = [
    // Sign abbreviations only right after a degree, so ordinary words like "Can" are left alone.
    ("\\s{2,}", " "),
    ("(?<=degrees )Ari\\b", "Aries"), ("(?<=degrees )Tau\\b", "Taurus"), ("(?<=degrees )Gem\\b", "Gemini"),
    ("(?<=degrees )Can\\b", "Cancer"), ("(?<=degrees )Vir\\b", "Virgo"), ("(?<=degrees )Lib\\b", "Libra"),
    ("(?<=degrees )Sco\\b", "Scorpio"), ("(?<=degrees )Sag\\b", "Sagittarius"), ("(?<=degrees )Cap\\b", "Capricorn"),
    ("(?<=degrees )Aqu\\b", "Aquarius"), ("(?<=degrees )Pis\\b", "Pisces"),
    ("\\bRx\\b", "retrograde"), ("\\b(\\d+)h\\b", "$1 hours"), ("\\b(\\d+)m\\b", "$1 minutes"),
    ("^T(\\d+)$", "number $1"), ("^ACT$", "active now"), (" ,", ","),
]

private func parabolaSpoken(_ text: String) -> String {
    var s = text
    for (glyph, word) in parabolaSpokenGlyphs {
        s = s.replacingOccurrences(of: glyph, with: " \(word) ")
    }
    s = s.trimmingCharacters(in: .whitespaces)
    for (pattern, word) in parabolaSpokenPatterns {
        s = s.replacingOccurrences(of: pattern, with: word, options: .regularExpression)
    }
    return s.trimmingCharacters(in: .whitespaces)
}

/// Native iMessage Extension (`MSMessagesAppViewController` + `MSStickerBrowserViewDataSource`)
/// exposing PARABOLA's 512x512 die-cut celestial stickers and interactive `MSMessage` chart cards.
class MessagesViewController: MSMessagesAppViewController, MSStickerBrowserViewDataSource {
    private struct StagedStickerItem {
        let template: String
        let title: String
        let fileUrl: URL
        let altText: String
        let deepLinkUri: String
    }

    private var browserViewController: MSStickerBrowserViewController?
    private var stickers: [MSSticker] = []
    private var items: [StagedStickerItem] = []

    private let headerLabel: UILabel = {
        let lbl = UILabel()
        lbl.text = "PARABOLA Stickers"
        lbl.font = UIFont.preferredFont(forTextStyle: .headline)
        lbl.adjustsFontForContentSizeCategory = true
        lbl.numberOfLines = 0
        lbl.accessibilityTraits = .header
        lbl.textColor = .label
        lbl.translatesAutoresizingMaskIntoConstraints = false
        return lbl
    }()

    private lazy var sendCardButton: UIButton = {
        var cfg = UIButton.Configuration.filled()
        cfg.title = "Send Chart Card"
        cfg.cornerStyle = .capsule
        let btn = UIButton(configuration: cfg, primaryAction: UIAction { [weak self] _ in
            self?.sendInteractiveChartCard()
        })
        btn.accessibilityHint = "Adds a card for your latest chart to the message field."
        btn.translatesAutoresizingMaskIntoConstraints = false
        return btn
    }()

    override func viewDidLoad() {
        super.viewDidLoad()
        view.backgroundColor = .systemBackground

        let browser = MSStickerBrowserViewController(stickerSize: .regular)
        browser.stickerBrowserView.dataSource = self
        addChild(browser)
        browser.view.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(headerLabel)
        view.addSubview(sendCardButton)
        view.addSubview(browser.view)
        browser.didMove(toParent: self)
        browserViewController = browser

        NSLayoutConstraint.activate([
            headerLabel.topAnchor.constraint(equalTo: view.safeAreaLayoutGuide.topAnchor, constant: 8),
            headerLabel.leadingAnchor.constraint(equalTo: view.leadingAnchor, constant: 14),
            sendCardButton.centerYAnchor.constraint(equalTo: headerLabel.centerYAnchor),
            sendCardButton.trailingAnchor.constraint(equalTo: view.trailingAnchor, constant: -14),
            sendCardButton.leadingAnchor.constraint(greaterThanOrEqualTo: headerLabel.trailingAnchor, constant: 8),
            sendCardButton.heightAnchor.constraint(greaterThanOrEqualToConstant: 44),
            browser.view.topAnchor.constraint(equalTo: headerLabel.bottomAnchor, constant: 8),
            browser.view.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            browser.view.trailingAnchor.constraint(equalTo: view.trailingAnchor),
            browser.view.bottomAnchor.constraint(equalTo: view.bottomAnchor),
        ])

        reloadStagedStickers()
    }

    override func willBecomeActive(with conversation: MSConversation) {
        super.willBecomeActive(with: conversation)
        reloadStagedStickers()
    }

    private func resolveStickersDirectory() -> URL? {
        if let container = FileManager.default.containerURL(
            forSecurityApplicationGroupIdentifier: parabolaAppGroupId
        ) {
            return container.appendingPathComponent("Stickers", isDirectory: true)
        }
        return FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first?
            .appendingPathComponent("PARABOLA/Stickers", isDirectory: true)
    }

    private func reloadStagedStickers() {
        stickers.removeAll()
        items.removeAll()

        guard let dir = resolveStickersDirectory() else {
            browserViewController?.stickerBrowserView.reloadData()
            return
        }
        let manifestUrl = dir.appendingPathComponent("manifest.json")
        guard let data = try? Data(contentsOf: manifestUrl),
              let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let rawItems = json["items"] as? [[String: Any]]
        else {
            browserViewController?.stickerBrowserView.reloadData()
            return
        }

        for row in rawItems {
            let fileName = (row["fileName"] as? String) ?? ""
            guard !fileName.isEmpty else { continue }
            let fileUrl = dir.appendingPathComponent(fileName)
            guard FileManager.default.fileExists(atPath: fileUrl.path) else { continue }
            let title = (row["title"] as? String) ?? "PARABOLA Chart"
            let altText = (row["altText"] as? String) ?? title
            let template = (row["template"] as? String) ?? "natal_wheel"
            let deepLinkUri = (row["deepLinkUri"] as? String) ?? "parabola://v1/sticker"

            if let msSticker = try? MSSticker(contentsOfFileURL: fileUrl, localizedDescription: parabolaSpoken(altText)) {
                stickers.append(msSticker)
                items.append(
                    StagedStickerItem(
                        template: template,
                        title: title,
                        fileUrl: fileUrl,
                        altText: altText,
                        deepLinkUri: deepLinkUri
                    )
                )
            }
        }
        browserViewController?.stickerBrowserView.reloadData()
    }

    // VoiceOver two-finger scrub (Z) shrinks the expanded drawer back to compact.
    override func accessibilityPerformEscape() -> Bool {
        guard presentationStyle == .expanded else { return false }
        requestPresentationStyle(.compact)
        return true
    }

    func numberOfStickers(in stickerBrowserView: MSStickerBrowserView) -> Int {
        stickers.count
    }

    func stickerBrowserView(
        _ stickerBrowserView: MSStickerBrowserView,
        stickerAt index: Int
    ) -> MSSticker {
        stickers[index]
    }

    private func sendInteractiveChartCard() {
        guard let conversation = activeConversation else { return }
        let layout = MSMessageTemplateLayout()
        if let first = items.first {
            layout.image = UIImage(contentsOfFile: first.fileUrl.path)
            layout.caption = first.title
            layout.subcaption = first.altText
        } else {
            layout.caption = "PARABOLA Astrology"
            layout.subcaption = "Open live chart in PARABOLA"
        }

        var urlComponents = URLComponents(string: items.first?.deepLinkUri ?? "parabola://v1/sticker")
        if urlComponents == nil {
            urlComponents = URLComponents()
            urlComponents?.scheme = "parabola"
            urlComponents?.host = "v1"
            urlComponents?.path = "/sticker"
        }

        let message = MSMessage(session: conversation.selectedMessage?.session ?? MSSession())
        message.layout = layout
        message.url = urlComponents?.url
        message.summaryText = layout.subcaption.map(parabolaSpoken)
        conversation.insert(message) { error in
            let spoken = error == nil
                ? "Chart card added to the message field. Send it when you're ready."
                : "Couldn't add the chart card. Try again."
            DispatchQueue.main.async {
                UIAccessibility.post(notification: .announcement, argument: spoken)
            }
        }
        requestPresentationStyle(.compact)
    }
}
