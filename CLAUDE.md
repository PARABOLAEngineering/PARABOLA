

<!-- skilldb:start -->
## SkillDB
Skills available via MCP server. Use `skilldb_search` to find skills and `skilldb_get` to load them.
<!-- skilldb:end -->

## Android emulator tests
For platform-touching changes (Kotlin, manifest, permissions, plugins, JNI, alarms/notifications), run
`scripts/android_matrix_test.sh` — boots headless emulators for API 24 (oldest supported) and 36.1 (newest) one
after another and runs `flutter_ui/integration_test/android_smoke_test.dart` on each against the real Rust core.
Pick levels with `scripts/android_matrix_test.sh 24 34 36.1`; another test with `PARABOLA_ANDROID_TEST=integration_test/x_test.dart`.
Logs: `flutter_ui/build/android_matrix/`. Takes several minutes per level; run it in the background.
