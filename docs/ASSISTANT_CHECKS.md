# Assistant and screen-reader checks

What voice assistants can do is listed in [LINK_API.md](LINK_API.md#app-actions-and-assistant-links). Automated tests cover the links (`flutter_ui/test/assistant_links_test.dart`, `voice_actions_test.dart`) and control labels (`voiceover_guidelines_test.dart`). They can't show that an assistant understood a sentence, so run this list on a real phone before a release and record the result. Update the store's accessibility claim only after a pass.

## By hand, before a release

1. Ask the assistant to open PARABOLA.
2. Ask it to search PARABOLA for "Moon". The search sheet opens with results. Google Assistant needs the Play (store) edition for this; the default build leaves out every Google Play Services name.
3. Press and hold the icon: Tonight's sky, Moon now, Almanac, Knowledge. Open each one.
4. Ask for the Moon in PARABOLA. The sign and phase are spoken. Then, without closing it, ask for the almanac.
5. With a chart open, ask the assistant what is on the screen.
6. With TalkBack (or VoiceOver) on: open a chart, move through the wheel's summary, open the reading, go back.
7. With Voice Access (or Voice Control) on: say the name of each control on the chart screen.

## Results

| Date | Device | Build | Result |
|---|---|---|---|
| December 2026 | Pixel 10 Pro XL | before in-app search was added | 1 pass; 2 fail ("doesn't support in-app search"); 5 blocked by a screenshot setting; the rest not tried |

## Not used, and why

- **AppFunctions**: needs Android 16, and only system assistants may call another app's functions. Google calls it experimental, and Gemini access needs a developer-preview application. Look again when it is open.
- **AppSearch**: would copy people's names out of the vault into a system index. In-app search answers the same request without that.
- **A link for every intent**: any web page can open a `parabola://` link, so links stay limited to opening, answering and adding. Scripts have the CLI and the local API, which return results.
