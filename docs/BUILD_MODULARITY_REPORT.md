# Why the mobile build takes so long, and what detaching the CLI would buy

**Date:** 3 December 2026. **Method:** cold and warm `cargo build --timings` runs on a
copy of the tree (12 cores, host x86_64 target, same flags the Android and iOS scripts
use), plus a prototype with the CLI behind a Cargo feature. Nothing in the real tree was
changed to produce these numbers.

## Status: implemented (3 December 2026)

| Point | Done |
|---|---|
| 1. `fast-release` for development builds | Gradle passes `PARABOLA_BUILD_MODE`; release tasks (store APK/AAB) use `release`, everything else `fast-release`. Xcode Debug uses `fast-release`, Release uses `release`. The jniLibs marker now records the profile, so a store build never reuses a development library. |
| 2. One ABI while developing | Already worked for `flutter run` and `--target-platform` (Gradle narrows `PARABOLA_ANDROID_ABIS`). |
| 3. ABIs in parallel | One cargo run with several `--target` flags, on Android and iOS. |
| 4. CLI behind a feature | `cli` feature (default on); mobile builds pass `--no-default-features`. `format_in_location` moved to `export.rs`. |
| Cargo limited to 8 cores | `.cargo/config.toml`: `[build] jobs = 8` (tracked in git). Measured peak: 8 rustc processes. |
| 5. Split the core into crates | **Not done**, see below. |

**Result:** a cold debug APK for all three ABIs now spends **3 min 41 s** in Rust (was
roughly 18 minutes: three serial ~6-minute builds).

**Why point 5 was not done:** a dependency map of `src/` shows every large module
reaching all 68 others through some chain: the core is one big cycle. Only 15 small
leaf modules (about 3,600 of 119,000 lines, 3%) could move to their own crate today, which
would save about 3%. A real split means breaking those cycles first (for example, intents
and cases calling each other), which is an architecture change, not a move.

## Short answers

1. **Does the APK build compile the CLI program?** No. `scripts/build_android_jni.sh`
   and `scripts/xcode_build_rust_ios.sh` run `cargo build -p parabola_cli --lib`. The
   package is *named* `parabola_cli`, but `--lib` builds only its library
   (`libparabola`), the same one the app loads. So "Compiling parabola_cli" in the build
   log is the app's own core, not the command-line program.
2. **But is CLI code inside that library?** Yes. 22 modules (`cli.rs`, `commands.rs`,
   `dispatcher.rs` and the 19 `*_cli.rs` files, about 13,000 of the library's 109,000
   lines) and the `clap` dependency are compiled into every mobile build, even though
   nothing on mobile calls them.
3. **Does the intent console depend on the CLI?** No. The in-app console calls the
   script engine (`script.rs`) through FFI; intents go through `intent.rs`. Neither
   uses any CLI module. Only one non-CLI file reaches into CLI code at all:
   `export.rs` imports a date-formatting helper, `format_in_location`, from `cli.rs`.
   So modularity failed only at the packaging level (one crate, everything always
   compiled), not in the code's dependencies.
4. **Is it the ephemeris loader at build time?** No. The ephemeris (1.8 GB under
   `core/LaminarOne/ephe`) is runtime data and is not compiled in. `build.rs` only
   copies `location.soa.bin`, which takes well under a second. The ephemeris crate
   `laminar_one`, including its 1.4 MB `moseph.rs` table, compiles in **10 s**.

## Where the time goes

Cold release build of the library (`cargo build --release -p parabola_cli --lib`):

| Unit | Time |
|---|---|
| **Whole build (wall clock)** | **374 s** |
| The core library itself (one crate, one thread) | **346 s** |
| All dependencies together (in parallel, in the first ~30 s) | ~30 s wall |
| `laminar_one` (ephemeris engine) | 10 s |
| `clap` (CLI argument parsing) | 11 s, in parallel, ~0 s added to wall time |

The cause is the release profile in `Cargo.toml`:

```toml
[profile.release]
lto = "thin"
codegen-units = 1
```

`codegen-units = 1` makes LLVM optimise and generate the whole 109k-line crate as one
unit on one core. The other 11 cores sit idle for about five minutes. Android then
builds the three ABIs (`armeabi-v7a`, `arm64-v8a`, `x86_64`) one after another, so a
cold APK pays this about three times: **roughly 18 minutes of Rust**.

## What each fix buys (measured)

| Change | Core library | Whole build | Runtime cost |
|---|---|---|---|
| Today (release, 1 codegen unit) | 346 s | 374 s | — |
| CLI behind a `cli` feature, off for mobile | 303 s (−12%) | 303 s (warm deps) | none |
| `codegen-units = 16`, thin LTO kept | **120 s (−65%)** | **138 s** | ~2% slower on single-threaded planet math, parallel paths within noise (see below) |
| Existing `fast-release` profile (opt 2, no LTO, 16 units) | 111 s | 129 s | not measured; also drops LTO |

Benchmark (`src/bin/benchmark.rs`, 100,000 dates, two runs each):

| | 1 unit | 16 units |
|---|---|---|
| Sequential planets | 19.87 s, 19.79 s | 20.29 s, 20.11 s |
| Parallel planets | 1.31 s, 1.26 s | 1.29 s, 1.28 s |
| Houses | 702 ms, 700 ms | 712 ms, 704 ms |

Library size: 31.8 MB (16 units) vs 30.1 MB (`fast-release`), unstripped.

## How hard is detaching the CLI?

Easy, and already prototyped. It compiles with **zero errors and zero warnings** after
these steps:

1. `Cargo.toml`: make `clap` optional and add
   `[features] default = ["cli"]`, `cli = ["dep:clap"]`.
2. `src/lib.rs`: put `#[cfg(feature = "cli")]` on the 22 CLI modules.
3. Move `format_in_location` from `cli.rs` to `export.rs` (or a small `format.rs`),
   fully qualifying its three `chrono` types.
4. Give `src/main.rs` and `src/bin/parabola.rs` `required-features = ["cli"]` so
   `cargo build --no-default-features` doesn't try to build them.
5. Add `--no-default-features` to the cargo line in `build_android_jni.sh` and
   `xcode_build_rust_ios.sh`.

Desktop and CLI builds stay exactly as they are (the feature is on by default).

**But it saves only about 12%.** The CLI is a small share of the code, and `clap`
already builds in parallel. It's worth doing for tidiness and a slightly smaller mobile
library, but it is not the fix for "forever".

A cleaner long-term layout is a workspace with `parabola-core` (the library), a
`parabola-cli` binary crate, and `apheliond`. That would also let the core be split
further (for example knowledge and l10n tables, media export, scripting) into crates
that compile **in parallel**. That is what actually shortens a cold build of a large
Rust codebase. It's a bigger move (module paths and `crate::` references change), so
I'd do the feature gate first.

## Recommendation, in order of payoff

1. **Use more codegen units for development and test APKs.** Point
   `scripts/build_android_jni.sh` at the existing `fast-release` profile by default
   (`RUST_PROFILE=fast-release`), and keep `release` (1 unit, thin LTO) for store
   builds. That cuts about 18 minutes to about 6 for a cold debug APK, with no change
   to what ships.
2. **Build only the ABI you need while developing:** `PARABOLA_ANDROID_ABIS=arm64-v8a`
   for a phone, `x86_64` for the emulator. That's another 3× on cold builds.
3. **Build the ABIs in parallel** in `build_android_jni.sh`. Each one leaves 11 cores
   idle, so three concurrent builds finish in about the time of one.
4. **Gate the CLI behind a feature** (steps above, about 30 lines): −12% and a cleaner
   mobile library.
5. **Later:** split the core into a few crates so they compile in parallel.

Whether store builds should also move to `codegen-units = 16` is a judgement call. The
measured cost is about 2% on single-threaded calculation and 1.7 MB of library size.

## Not measured

- Android and iOS targets themselves. Times here are for the host target. Cross builds
  run the same LLVM work, so the ratios should hold, but the absolute numbers will
  differ.
- Incremental rebuilds after a one-line change. With `codegen-units = 1` these are
  nearly as slow as cold builds; with 16 units and `incremental = true`
  (`fast-release`) they should be much faster.
- Runtime cost of `fast-release` (no LTO, `opt-level = 2`).
