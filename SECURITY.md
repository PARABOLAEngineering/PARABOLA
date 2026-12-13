# Security & Privacy Policy

## Offline-First Privacy Guarantee

PARABOLA is designed as a **100% offline-capable research application**:

- All ephemeris calculations (JPL DE441 / legacy ephemeris), city coordinate/timezone lookups (`location.tsv`), chart generation, Zodiacal Releasing, Astrocartography, Knowledgebase browsing, and EPUB library books run locally with **zero network calls**.
- **No analytics, telemetry, crash reporting SDKs, or behavioral profiling** exist anywhere in the codebase.
- Google-free Android (`--fdroid`), Linux, macOS, CLI, portable Windows, and sideloaded builds exclude all ad SDKs and Google Play Services libraries entirely. Official app-store builds never initialize measurement automatically (`DELAY_APP_MEASUREMENT_INIT = true`) and use strictly non-personalized requests unless opted out (1-tap free toggle).
- Android `network_security_config.xml` enforces HTTPS (`cleartextTrafficPermitted="false"`) globally and limits cleartext HTTP strictly to loopback (`localhost` / `127.0.0.1`) for local PKCE OAuth / stage diagnostics when enabled.

## Supported Versions

| Version | Supported |
| :--- | :--- |
| `1.0.x` | Yes |

## Reporting a Vulnerability

If you discover a security issue (for example, path traversal in backup/archive import, unsafe FFI buffer handling, or intent URI sanitization flaws):

1. **Do not** disclose sensitive exploit details publicly before a fix is available.
2. Open a private security advisory on GitHub (**Security → Advisories → Report a vulnerability**) or contact the maintainers via the channels listed in [`README.md`](README.md).
3. Include minimal reproduction steps, affected component (`src/`, `apheliond/`, Android/iOS native bridge, or `flutter_ui/`), and expected vs. observed behavior.
