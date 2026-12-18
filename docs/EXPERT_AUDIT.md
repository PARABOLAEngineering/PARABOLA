# Expert audit, December 2026

**What this is.** Five independent read-only reviews of the whole codebase, run on 2026-12-17. Four reviewers took the personas below, which Gemini designed as a swarm with narrow, non-overlapping lenses. DeepSeek audited PARABOLA's own algorithms, with one eye on improving them and two on security. Nothing was profiled, fuzzed or run on devices. Every DeepSeek security claim marked *verified* was checked against the code before being listed. Interface findings cite [PRIMAL_COMPUTING.md](PRIMAL_COMPUTING.md).

| Reviewer | Lens |
|---|---|
| **The Store Advocate** | Former Apple Human Interface designer and App Reviewer: HIG fit, App Store Review Guidelines, privacy manifests, accessibility |
| **The Resource Sentinel** | Code efficiency: hot paths, UI-thread work, allocation, battery |
| **The Core Integrity Architect** | Systems engineering: FFI boundary, concurrency, durability, lifecycle |
| **The Entropy Reducer** | LoC cutting and modularization: dead code, duplication, god files |
| **DeepSeek** | PARABOLA's own algorithms (ephemeris codec, blobs, MPCORB, Link, LAN sync, vault, backup, sharing, importers) |

## Fixed in the same change as this report

- **Link** (`src/link_api.rs`): stopping and restarting no longer races. Each server has its own stop flag, and `stop()` waits for the server to release its port (Architect 3). A panicking connection handler can no longer leak connection slots until every request gets "Busy" (Architect 4).
- **Importer** (`crates/parabola-store/src/importer.rs`): a subject or case name from an imported file can no longer reach outside `cases/`. A name such as `../../x` used to create folders and write files outside the vault (DeepSeek, verified).
- **LAN sync** (`crates/parabola-store/src/lan_sync.rs`):
  - Browsers are refused before the pairing handshake. Any web page could open a WebSocket to it (DeepSeek, verified).
  - Connections are capped at 32, and writes have a timeout (Architect 9, DeepSeek).
  - A failed read of the config no longer replaces it, which used to wipe every pairing (Architect 2).
  - Unencrypted vault snapshots now live in a fresh folder that only the user can open (0700), removed even when the sync fails (Architect 1).
- **macOS**: camera and microphone purpose strings and entitlements, which the facecam and screen recording need (half of Store Advocate 3).

## The Store Advocate (former Apple HIG designer and App Reviewer)

Likely review outcome today: **rejected** (3.1.1 outside payment links; ATT/manifest mismatch if AdMob is on; macOS missing camera/contacts/calendar entitlements and purpose strings). After findings 1-3: approval with notes.

| # | Sev | Finding | Where | Fix |
|---|---|---|---|---|
| 1 | Critical | Support sheet shows Patreon, Ko-fi, Strike, Cash App in iOS/Mac App Store builds (3.1.1/3.2.1); only Steam hides it | dashboard_screen.dart ~2781; services/support_service.dart:3-7; widgets/support_parabola_sheet.dart:55-110 | Add `AppEdition.isAppleStore`; hide row and links on Apple store builds |
| 2 | Critical | Store overlay sets NSPrivacyTracking=true and adds NSUserTrackingUsageDescription, but no ATT prompt is ever requested (5.1.2) | scripts/apply_store_edition.sh:344; editions/store/README.md:131 | Ship iOS house-only (no AdMob), or request ATT after sponsor opt-in |
| 3 | Critical | macOS sandbox lacks camera/addressbook/calendar entitlements and NSCamera/NSCalendars/NSPhotoLibrary usage strings while those features ship | macos/Runner/Release.entitlements; macos/Runner/Info.plist | Add entitlements + strings, or hide the features on macOS |
| 4 | Major | 4.3 spam risk in a saturated category: first-minute distinctiveness unproven (W7) | welcome_flow_screen.dart | Lead screenshots/review notes with real sky, cases, precision; demo chart |
| 5 | Major | UIFileSharingEnabled + open-in-place + public iCloud container expose the whole vault (birth data) in Files/iCloud Drive, against "stays on your device" | ios/Runner/Info.plist | Make the container non-public, or document it in PRIVACY.md |
| 6 | Major | Privacy manifest declares no collected data despite optional Gemini/Drive uploads; check required-reason APIs (SystemBootTime) | ios/Runner/PrivacyInfo.xcprivacy | Declare user content (not linked, not tracking); audit pods |
| 7 | Major | Material behaviours (SnackBar, showLicensePage, InkWell ripples) inside iOS-styled chrome | dashboard_screen.dart ~2822; support_parabola_sheet.dart:111 | Cupertino equivalents where Apple users would notice |
| 8 | Major | Ad hoc small targets bypass the 44 pt helper; many ≤16 px icons and ≤11 pt text | support_parabola_sheet.dart:111,170; design_tokens.dart:223 | Use the tokens helper; lint fontSize < 12 |
| 9 | Major | Hard-coded English and technical text reach users | support_parabola_sheet.dart:55,71; dashboard licences row; dev options copy | Move to l10n; hide dev options in release |
| 10 | Major | Liquid glass has no Reduce Transparency / Increase Contrast fallback; uses app dark flag | widgets/liquid_glass.dart | Opaque slab when high contrast or reduce transparency |
| 11 | Major | "Store builds are ad-supported" sits next to donation links | support_parabola_sheet.dart:281 | Remove on Apple builds |
| 12 | Minor | `public.data` document type puts PARABOLA in "Open in…" for every file; upside-down portrait on iPhone | ios/Runner/Info.plist | Drop public.data |
| 13 | Minor | visionOS companion has no privacy manifest (fine while it reads no pose data) | visionos/ParabolaSky/Info.plist | Add when it reads pose |
| 14 | Minor | No "for entertainment and reflection" note for astrology (numerology has one) (1.4.1) | about screen | One line in About and the store description |
| 15 | Pass | No account requirement; no background modes; no downloaded code; plain purpose strings; ads opt-in with "No thanks" default | | Keep |

## The Resource Sentinel (code efficiency)

Verdict: heavy chart work and big JSON decodes run synchronously on the UI isolate (timeline player, Actual Sky, chart view), and the "background" path spawns a fresh isolate and reloads the native library per call. Biggest payoff: one persistent worker isolate with latest-wins coalescing, then caching static sky geometry by precession epoch.

| # | Sev | Finding | Where | Fix / measure |
|---|---|---|---|---|
| 1 | Critical | Timeline play runs a full chart analysis 20×/s (and per pointer event while scrubbing) synchronously through FFI + JSON on the UI thread | flutter_ui/lib/timeline/timeline_controller.dart:263-271, 405-413, 491; crates/parabola-store/src/timeline.rs:1194-1230 | Worker isolate, latest-wins; short term 100 ms ticks, skip while in flight, cache spec.toWire() |
| 2 | Critical | Actual Sky recomputed inside build() on every JD change: stars, figures, boundaries and a 21,600-cell label grid that depend on JD only via precession | screens/chart_view_screen.dart:1019-1037; crates/parabola-astro/src/actual_sky.rs:77-211 | Cache statics per precession epoch (≈1 yr); fetch outside build |
| 3 | Major | Every wheel refresh `compute()`s a new isolate and re-opens the native library; superseded drags still compute | winding_controller.dart:543-600; ffi_bridge.dart:772-796 | One persistent worker isolate; coalesce |
| 4 | Major | Many big sync FFI calls with full jsonDecode on the UI thread (getChartAnalysis, buildTransitRing, fixed stars, lots, asteroids, narrate) | chart_view_screen.dart:1533, 1634, 1977-2125, 2604; ffi_bridge.dart:1347 | Route through the worker isolate |
| 5 | Major | 7,071-line ChartViewScreen; the wheel AnimatedBuilder rebuilds the whole wheel subtree every drag frame; no RepaintBoundary around the wheel | chart_view_screen.dart:3605, 4307 | Static parts as `child:`, painter `repaint:` listenable, RepaintBoundary |
| 6 | Major | ACG globe auto-spin setStates the 2,105-line screen at 60 fps; planetarium play ~7 fps setState | acg_view_screen.dart:197-214; planetarium_screen.dart:423-426 | Painter repaint listenable; pause when hidden |
| 7 | Major | Gamepad service polls /dev/input every 2 s for the app's life with sync I/O | services/gamepad/gamepad_service.dart:60-75; pad_reader.dart:49-63 | Back off to ≥10 s or hotplug events |
| 8 | Minor | Sync engine init and a Link intent before runApp; diagnostics O(n) removeAt(0) per dispatch; error log rewritten per error | main.dart:312-340; services/report_diagnostics.dart:95-155 | Defer to first frame; ring buffer; rate-limit |
| 9 | Minor | TextPainter cache clears all at once at 800 entries | screens/chart_wheel_painter.dart:3390-3398 | LRU |

## The Core Integrity Architect (systems engineering)

Verdict: FFI string/buffer handling is sound (Rust allocates, Dart always frees; calloc pairs matched; poisoned locks handled; Link HTTP gate solid). Risks are lifecycle and durability. Fix 1-4 and 7 before release.

| # | Sev | Finding | Where | Fix |
|---|---|---|---|---|
| 1 | Major | LAN sync writes a plaintext full-vault backup to the shared temp dir (0644), even for encrypted vaults; left behind on error | crates/parabola-store/src/lan_sync.rs:971-993, 1012-1021 | Temp file inside the vault, 0600, create_new; or pass bytes |
| 2 | Major | LAN config treated as first run on ANY IO error: new device id, peers wiped, saved over; reachable pre-auth per connection | lan_sync.rs:189-200, 1607 | Defaults only on NotFound |
| 3 | Major | Link stop()+start() races the global STOP flag: rebind fails, or an old thread keeps serving with a stale gate and rules run twice | src/link_api.rs:883-895, 981-1042 | Per-start flag + join handle; stop joins |
| 4 | Major | Link connection counter leaks on panic or failed spawn → permanent 503 after 32 | link_api.rs:1032-1037 | Drop guard; catch_unwind |
| 5 | Major | link_store::load turns read/parse errors into empty defaults; the next write erases series/tokens/rules | src/link_store.rs:12-17 | Result for mutating paths; move corrupt files aside |
| 6 | Major | 11 of 13 extern "C" functions lack catch_unwind (a panic aborts the app) | src/ffi.rs:50-330 | guard() helper |
| 7 | Major | Backups, cloud sync, media render, LAN snapshots run synchronously on the UI isolate | flutter_ui/lib/ffi_bridge.dart:3035,3165,3306; services/lan_sync_service.dart:202,209 | Async variants via the isolate path |
| 8 | Major | Dart LAN server binds with shared:true (SO_REUSEPORT): a second instance splits connections, pairing fails intermittently | services/lan_sync_service.dart:402 | shared:false, surface the error |
| 9 | Major | Unbounded thread-per-connection pre-auth LAN server on 0.0.0.0, no write timeout | lan_sync.rs:1555-1568; src/lan_cli.rs:231 | Connection cap ~32, write timeout |
| 10 | Major | Release builds fall back to ./PARABOLA_VAULT or ../PARABOLA_VAULT relative to the working directory | crates/parabola-base/src/fsutil.rs:25-33 | Debug-only |
| 11 | Minor | Non-durable writes: Link save() has no fsync and a fixed tmp name; backups written with fs::write then old snapshots pruned | link_api.rs:51-56, 868; backup.rs:1172, 2198-2203 | write_atomic; prune after success |
| 12 | Minor | Engine init failure ignored; CWD-relative data path; blob mount never retried | ffi_bridge.dart:869-871; core/LaminarOne/src/lib.rs:199-205 | Status call; surface failure |
| 13 | Minor | start_if_enabled swallows bind errors (UI says on, nothing listens) | link_api.rs:879 | Record error in status |
| 14 | Minor | Release library search falls back to CWD-relative paths (stale or planted library) | ffi_bridge.dart:732-770 | Debug-only |
| 15 | Minor | FFI unsafe without invariants; unchecked n_jds * bodies.len() | src/ffi.rs:37, 62-68, 146-150, 170-174 | checked_mul, # Safety docs |

## The Entropy Reducer (LoC cutting and modularization)

Verdict: no crate cycles and little dead Dart, but two layers hold the same state (Dart and Rust prefs/themes), and single 7,000-17,000-line files carry many responsibilities. Estimated ~5,000-5,500 lines deletable; ~40,000 relocatable. Safest first: 1, 3, 5, 9, 13, 14.

| # | Sev | Finding | Lines saved | Risk |
|---|---|---|---|---|
| 1 | Major | 16 builtin themes and contrast math exist in both Rust (ui_theme.rs:1252-2088) and Dart (theme.dart:23-940, 1083); keep Rust as source | ~1,000 | Medium |
| 2 | Major | ~15 Dart config classes mirror Rust prefs structs (theme.dart:943-2900, 41 copyWith/toJson/fromJson); move AppThemeController/AppTheme to own files | ~900 | Medium |
| 3 | Minor | ~20 Command variants nothing dispatches (AttachCaseMediaBytes, DecodeChartCode, *CalculationProfile, FindPlanetIngress, GetAcgLines, …) | ~400 | Low-medium (DSL users) |
| 4 | Critical | src/intent.rs is 10,475 lines with ≥5 responsibilities (3,100-line match, 1,700-line DSL parser); split, derive DSL from serde | ~1,000 | Medium |
| 5 | Major | Five JD→datetime copies, many angle-normalisation and sign-helper copies in Rust and Dart (geom::mod_360, zodiac.rs exist) | ~250 | Low (check rounding) |
| 6 | Major | Two software rasterizers (share.rs:1329-1440 vs stickers.rs:275-360) | ~200 | Low-medium |
| 7 | Major | Render/studio/prefs code in parabola-store; split parabola-render and parabola-prefs crates | 0 (build time) | Medium |
| 8 | Major | ffi_bridge.dart is 4,638 lines of 510 one-line wrappers; split by domain or generate | 0-800 | Low |
| 9 | Major | Stale docs: ~60 paths to pre-split files; BUILD_MODULARITY says crates not done; old handoffs/audits | ~1,500 | Very low |
| 10 | Critical | God State classes: chart_view (6,900-line State), case_workspace 4,848, dashboard 3,852 | 0 (unblocks) | Medium |
| 11 | Major | moseph.rs 17,793 lines is ~17,400 lines of coefficient tables; split into table modules | 0 | Low |
| 12 | Minor | ~13 unused pub fns in LaminarOne; sidereal/ 4,752 lines with ~6 external uses | 250-1,500 | Low/medium |
| 13 | Minor | Root clutter (zrinstructions.txt, formal/Scratch.lean, bench bins, 7.5 MB location.tsv at root) | ~450 | Low |
| 14 | Minor | Unused `zeroize` dependency in root Cargo.toml | 1 | None |
| 15 | Minor | lib/monetization/ad_provider.dart has no importers (check store overlay first) | 27 | Low |

## DeepSeek: PARABOLA's own algorithms

### Security

Ephemeris and asteroid downloads are checked against pinned SHA-256 hashes before they are parsed. The parser findings below therefore defend against a tampered file on disk, not against the network, and are rated one level lower than DeepSeek rated them.

| Sev | Finding | Where | Status |
|---|---|---|---|
| High | Importer path traversal through subject and case names | crates/parabola-store/src/importer.rs:400, 521 | **Fixed** (verified) |
| High | LAN WebSocket accepted any Origin: web pages could reach the pairing handshake | lan_sync.rs handshake | **Fixed** (verified) |
| High | `intent_allowed` is a substring denylist: an `intents`-scope token can run any future command whose name avoids 24 words | src/link_api.rs:292-307 | Open. Move to a per-scope allowlist |
| Medium | Vault item paths joined from `case_id`, `item_id` and manifest `relPath` without a segment check | crates/parabola-store/src/vault_crypto.rs:872-957 | Open. Reuse `cases::is_safe_segment` |
| Medium | `delete_local_backup_in_root` checks only the extension | backup.rs:2023-2037 | Open. Confine to the backups folder (the local user only) |
| Medium | Backup restore reads the whole archive and decodes base64 before any size cap; entry count unbounded; Argon2 cost taken from the file (up to ~4 GiB of work) | backup.rs:1241-1364; vault_crypto.rs:419-434 | Open |
| Medium | Blob, codec and MPCORB parsers use unchecked offset arithmetic and `expect` on header fields | core/LaminarOne/src/cz_codec.rs, blob.rs, mpcorb.rs | Open. `checked_add` / `get()` |
| Medium | LAN pairing code compared with `!=` and no attempt limit; replay window per connection only | lan_sync.rs:547-558, 1708-1716 | Open |
| Medium | Panic on a multibyte character after a quote in imported XML (caught at the FFI boundary); quadratic `strip_html_tags` | rival_import.rs:1116, 3353 | Open |
| Medium | Shell wrapper for the browser native host escapes only `"` in the binary path | src/recon.rs:936-940 | Open. Single-quote the path |
| Medium | FFI: unchecked `n_jds * bodies.len()`; JNI allocates the caller's length without a cap; 11 of 13 exports without `catch_unwind` | src/ffi.rs | Open (also Architect 6, 15) |
| Low | Global auth-failure counter lets a local process lock out good Link tokens; audit log stores 16 KiB paths | link_api.rs:1194-1262 | Open |
| Not a bug | LAN `exported_file` traversal: names are reduced to `[A-Za-z0-9._-]`, and `..` resolves to a folder that cannot be written as a file | lan_sync.rs:1185-1205 | Checked, no change |

### Improvements worth doing

| Where | Idea | Expected gain |
|---|---|---|
| core/LaminarOne/src/mpcorb.rs:204-217 | Name index built once, instead of decoding 1.6 M names per keystroke | Search ~100-500 ms → <5 ms |
| mpcorb.rs:369-449 | Cache the 10 perturber positions per RK step; keep several cached states per asteroid | ~30-40 % faster orbit integration |
| spk.rs:487-500 | Step 5e-5 d instead of 2e-3 d for the Moon's velocity in the Moshier fallback | Moon velocity ~1e-6 → ~1e-9 AU/day |
| cz_codec.rs:112-122 | Table-driven CRC-32 | ~8× faster blob verification at mount |
| simd_cheb.rs:247-291 | AVX2 kernel for `eval_cheb3_batch4` | ~3-4× on 4-epoch batches |
| blob.rs:466, 690 | Map from NAIF id to index instead of a linear scan | O(1) lookup per evaluation |
| scripts/pack_mpcorb.py:60-71 | Real JSON parsing instead of splitting on `:` | Correct on names containing `:` or `}` |

## Suggested order

1. **Before any App Store submission:** Store Advocate 1-3 (support links on Apple builds, ATT or house-only, the rest of the macOS entitlements) and 5 (the public iCloud container).
2. **Before release everywhere:**
   - Link's intent allowlist.
   - Vault path segments.
   - Backup size caps.
   - Architect 5 (Link store loads) and 6-7 (`catch_unwind`, sync heavy calls).
   - Architect 10 (CWD vault fallback).
3. **Biggest felt win:** one persistent worker isolate with latest-wins coalescing, which covers Sentinel 1, 3 and 4. Then cache the Actual Sky statics (Sentinel 2).
4. **Then cut:**
   - Entropy 9, 13 and 14 (docs, clutter, `zeroize`).
   - Entropy 1-2 (one source of truth for themes and prefs).
   - Split `intent.rs` and the chart screen (Entropy 4, 10).
