import UIKit
import Messages

/// Shared App Group identifier linking the main PARABOLA iOS app and the iMessage Extension.
private let parabolaAppGroupId = "group.org.deptoftheunseen.PARABOLA"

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
        lbl.font = UIFont.systemFont(ofSize: 15, weight: .bold)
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

            if let msSticker = try? MSSticker(contentsOfFileURL: fileUrl, localizedDescription: altText) {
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
        message.summaryText = layout.subcaption
        conversation.insert(message) { _ in }
        requestPresentationStyle(.compact)
    }
}
