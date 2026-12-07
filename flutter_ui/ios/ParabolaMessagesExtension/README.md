# PARABOLA iMessage Extension (`ParabolaMessagesExtension`)

This folder contains the native Swift `MSMessagesAppViewController` + `MSStickerBrowserViewDataSource`
and extension `Info.plist` wired to the shared App Group `group.science.deptoftheunseen.parabola`.

## Attaching the Extension Target in Xcode (iOS Build)

1. Open `flutter_ui/ios/Runner.xcworkspace` in Xcode.
2. Choose **File > New > Target > iMessage Extension**, name it `ParabolaMessagesExtension`, and replace its generated `MessagesViewController.swift` and `Info.plist` with the files in this directory. Set its **iOS Deployment Target to 15.0** (Xcode defaults new targets to the newest iOS, which would hide the extension on every older device).
3. Under **Signing & Capabilities** on both **Runner** and **ParabolaMessagesExtension**:
   - Add the **App Groups** capability and enable `group.science.deptoftheunseen.parabola`.
4. Ensure **Embed App Extensions** in the **Runner** target includes `ParabolaMessagesExtension.appex`.

Once linked, tapping **Sync Sticker Pack (iMessage / Keyboard)** in PARABOLA stages transparent `512x512` PNGs, `tray_icon.png`, and `manifest.json` directly into `group.science.deptoftheunseen.parabola/Stickers/`, making every celestial wheel, Big Three crest, lunar orb, and deep-linked `MSMessage` card immediately selectable inside Apple Messages.
