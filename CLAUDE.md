

<!-- skilldb:start -->
## SkillDB
Skills available via MCP server. Use `skilldb_search` to find skills and `skilldb_get` to load them.
<!-- skilldb:end -->

## Interface design
`docs/PRIMAL_COMPUTING.md` is canonical: PARABOLA's mood is intense focus and wonder, fun and mainstream. Read it before changing anything a
user sees, and cite its criteria (F1-F11, W1-W7) when designing or reviewing. F10: a chart on screen is the focal point; chrome is icon-first with an accessible name, and advanced options sit one level deeper. F11: as easy as Instagram, TikTok or Spotify, pointed at the craft, not at keeping the session going.
## Emulator tests
Emulators and simulators (Android, simbox, the Windows VM) overload the user's GPU. Run one only when the matching
GitHub build fails and the emulator is needed to find or confirm the fix. Read the GitHub log first, start only the
failing platform, and shut down what you started.

For Android, `scripts/android_matrix_test.sh` boots headless emulators for API 24 (oldest supported) and 36.1 (newest)
one after another and runs `flutter_ui/integration_test/android_smoke_test.dart` on each against the real Rust core.
Pick levels with `scripts/android_matrix_test.sh 24 34 36.1`; another test with `PARABOLA_ANDROID_TEST=integration_test/x_test.dart`.
Logs: `flutter_ui/build/android_matrix/`. Takes several minutes per level; run it in the background.
