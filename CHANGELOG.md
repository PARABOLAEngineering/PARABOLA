# Changelog

All notable changes to PARABOLA are documented in this file following [Keep a Changelog](https://keepachangelog.com/en/1.1.0/) and Semantic Versioning.

## [Unreleased]

### Added
- **Planet Glyph Customisation & Emoji Pack**: Per-body symbol, emoji, imported PNG/SVG artwork and colour, with phase-aware Moon and horizon-aware Sun glyphs (sunrise, sunset, noon, late afternoon, night). Ships exactly two text-based packs — Classic Symbols and Emoji (Sun ☀️ 🌅 🌄 🏜️ 🌇, Moon 🌙 🌑 🌒 🌓 🌔 🌕 🌖 🌗 🌘, Mercury 🦜, Venus 💜, Mars 🔪, Jupiter 🙏, Saturn 🪐, Rahu 🐲, Ketu 🐍) — readable by the intent bus, CLI (`theme glyphs`) and Vault backups. No bundled icon packs.
- **Kawaii Blossom Theme**: Light Material 3 palette with gentle pink surfaces, soft plum type, 24 px rounded cards and sakura borders, passing the same WCAG AA audit as the other built-in themes.

### Changed
- **Laminar One stands alone**: the Rust core now lives in `core/LaminarOne` (formerly `core_rust_rewrite`), internal identifiers and user-facing copy no longer carry a vendor name (`LegacyDefault`, `LegacyCompat`, `PresetId`, `body_id`/`preset_id`), and the parity runner is `scripts/run_legacy_parity_suite.sh`. Saved settings, chunks and chart defaults still deserialize through serde aliases. Legal non-affiliation and "no third-party source" statements remain in `NOTICE` and `docs/PROVENANCE.md`.
- **Blaze-first builds**: all build/release scripts and `scripts/rust_tool.sh` use `blaze` when installed and fall back to `cargo`, with `PARABOLA_FORCE_CARGO=1` as an escape hatch.
- **Portable Unix scripts**: bash 3.2/macOS-safe icon generation and packaging (`install_file`, `cp -R`, version-sort/`objdump`/`nproc` fallbacks), and a multi-platform `flake.nix` devShell (Linux + macOS, x86_64 + arm64).
- **LAN sync copy**: pairs an unlimited number of PARABOLA devices (phones, tablets, desktops, servers) and teases the roadmap of live collaboration and integrated content creation.
- **Inline Create Case validation**: date and location problems render under the field and focus the input instead of raising a blocking bottom snackbar; the format hint and validator share one helper so they cannot drift.
- **Readable accent text**: a new `primaryText` token darkens light-mode accent labels to WCAG AA (≥4.5:1) while fills, pills and icons keep the brighter accent — applied to every coloured text style, the iOS nav bar, tabs and text buttons.
- **Large-text layouts**: Create Case, Dashboard and Chart View now lay out at 1.6× text without overflow — case-type chips wrap, the house-system dropdown expands, zodiac chips and timeline step controls wrap, KB link pills ellipsize. `test/text_scale_audit_test.dart` keeps it that way.
- **Motion tokens & reduce-motion**: wheel chrome and sheet transitions use `AppMotion` instead of per-widget 140–180 ms literals, and the chart honours the platform reduce-motion setting (pulse and drag settle collapse to instant). Every icon-only button now has a spoken tooltip label.

## [1.0.0] - 2026-11-21

### Added
- **Four-Layer FOSS Architecture**: Laminar One (SIMD-accelerated pure-Rust ephemeris + Rust parallelization harness with embedded JPL DE441 ephemeris), Aphelion Daemon & Intent Bus (`apheliond`), full-parity Rust CLI (`parabola`), and Flutter cross-platform GUI.
- **Multi-Tab Browser Mode & Desktop Multi-Window Support**: Toggleable browser-like workspace shell (`ParabolaWorkspaceShell`) with tab bar, split view, time-sync across linked tabs, one-tap biwheel comparisons, desktop pop-out windows (Linux/macOS/Windows), and full `parabola workspace` Intent Bus / CLI parity.
- **Clean Natal Charts with Toggleable Transits (Default OFF)**: Natal charts open cleanly without an outer transit ring or timeline dock by default, with a 1-tap `Transits` toggle (and persistent Chart Defaults preference) restoring full biwheel and timeline scrubber functionality on demand.
- **Liquid Glass, Frosted Glass & Neon Terminal Themes**: Added three built-in WCAG AA themes (`liquid_glass`, `frosted_glass`, `neon_hacker`) alongside Cupertino Midnight, Cupertino Daylight, Okabe-Ito Colorblind Safe, WCAG AAA High Contrast, and Obsidian Classic, plus an expandable Surface Material Style selector.
- **Cross-Platform Location Detection & Presumptive Case Defaults**: Native OS location detection (iOS/macOS CoreLocation, Android `LocationManager`, Windows `GeoCoordinateWatcher` + timezone lookup, Linux `where-am-i` + offline GeoNames/tzdata resolution) powers "Here & Now" skies, first-run investigator setup, and new cases while defaulting charts added inside an existing case to the most recent chart's location in that case.
- **Mass Rival Chart Importer & Recon Readiness**: Batch parsing/import for rival astrology chart formats with tab workflows, quick save/attach flows, and automatic attachment when deriving charts inside cases.
- **Pure-Source City Gazetteer Build**: `build.rs` now compiles `location.soa.bin` directly from plain-text GeoNames `location.tsv` whenever `location.soa.bin` is omitted (such as F-Droid clean builds) or `PARABOLA_REBUILD_LOCATION_SOA=1` is set.
- **Context-Aware Timeline Scrubber**: Smooth multi-decade chart scrubbing across contextual defaults (`±5Y Horizon` for natal/biwheel charts, Full DE441 Ephemeris for live sky and historical charts, opt-in 84Y/100Y/120Y Orbital Cycle Map with calm framing), activity-spike strip, and interactive transit tooltips with Knowledgebase hyperlinks.
- **NASA Knowledgebase, Tradition Lenses & User Contributions**: 16 NASA public-domain celestial photographs paired with verified astronomical articles, toggleable Tradition Lenses (*Astronomy, Hellenistic, Vedic, Modern, Uranian*, etc.), and user-authored articles/factoid notes stored in `PARABOLA_VAULT/` and included in Vault backups.
- **Offline Pre-1929 Public-Domain Classical & Jyotish Library**: 11 validated EPUB 3 volumes (Ptolemy, Lilly 1852 Bohn edition, Bonatti, Galileo, Sepharial, *Surya-Siddhanta*, Varahamihira *Brihat Jataka* & *Brihat Samhita*, Brennand, Allen, Newcomb) launched natively in the OS EPUB/PDF/Browser viewer.
- **iOS-Inspired Personalization & Accessibility**: Frosted bottom navigation bar, custom chart wallpaper presets and photo picker with translucent frosted-glass chart wheel, WCAG AAA high-contrast palettes, geometric aspect dash patterns, and screen-reader chart narration.
- **Offline Sharing & Verified Backups**: 6-theme offline QR cards (`parabola://`), `.parabola` file bundles, BLAKE3-verified `.parabola-backup` archives, Apple iCloud integration, and Android SAF / synced-folder backup.
- **Chart Safety, Recovery Bin & Atomic Persistence**: Added crash-safe atomic writes (`write_atomic`), confirmation dialogs on all chart/case/note/ZR/media/theme/KB/archive deletes, SnackBar Undo on soft-deletes, unsaved-edits `PopScope` guard when leaving chart creation/editing, up to 50 automatic pre-overwrite `chart_revision` snapshots, an in-app **Recovery Bin** tab in Backup & Sync, and full Aphelion Intent Bus (`ListTrash`, `RestoreTrashItem`, `PurgeTrashItem`, `EmptyTrash`) + CLI (`parabola backup trash|restore-trash|purge-trash|empty-trash`) parity.
- **Clean Empty Vault & Multi-Platform Release Workflows**: Excluded personal Vault files from Git and every release artifact, defaulted fresh installs to standard OS user-data directories with an empty-Vault welcome screen, extended [`.github/workflows/release.yml`](.github/workflows/release.yml) to build Linux, Android F-Droid, Windows x64, macOS, and unsigned iOS IPA artifacts (explicitly documenting Windows/macOS/iOS CI builds as currently untested), and enforced [`scripts/run_legacy_parity_suite.sh`](scripts/run_legacy_parity_suite.sh) across CI and releases.
- **F-Droid & GitHub Release Pipeline**: Updated `fdroid/org.deptoftheunseen.PARABOLA.yml`, `fastlane/metadata/android/en-US/` (`512x512` icon, store descriptions, changelog), GitHub Actions CI & release workflows, hardened `network_security_config.xml`, and `scripts/verify_release_readiness.sh`.

### Security & Release Hygiene
- Gated unready post-1.0 UI surfaces (`Casting`, `AR Sky Camera`, `Messaging Stickers`, `Direct Google Drive OAuth PKCE`) behind `ParabolaFeatureGates` and hid raw intent diagnostics behind Developer Options (`false` by default).
- Removed `google_mobile_ads` / AdMob and all advertising codepaths; all mobile and desktop builds are 100% pure-FOSS with voluntary sponsorship links only.
- Restricted cleartext Android HTTP traffic exclusively to `localhost` and `127.0.0.1` while disabling global cleartext traffic.
- Added support for `flutter_ui/android/key.properties` / `PARABOLA_KEYSTORE_*` release signing and `--unsigned` clean APK builds for F-Droid.
