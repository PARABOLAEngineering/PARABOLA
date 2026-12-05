# Flutter UI: stop duplicating the core (brief for the three Dart agents)

The Rust core owns astrology data and logic. The Flutter UI (`flutter_ui/lib`) has grown
its own copies, and some have drifted into bugs: wrong ayanamsha ids, a straight-line
"Moon", a Julian-calendar date formatter. Your job is to delete the copies and use what
the core already sends. Where your assignment says so, add a core command first.

## Facts

- **The app cannot run without the core.** `dart:ffi` doesn't compile for web, and every
  platform ships the native library. So "offline fallback" code in `lib/` runs only in
  host tests, where `ParabolaBridge.isAvailable` is false.
- **Fallbacks are test fixtures living in the wrong place.** Delete them from `lib/`. If
  a test needs data, put a small fake in `test/` (for example under `test/support/`) and
  inject it the way the code already allows. If there is no injection point, add the
  smallest one, such as an optional constructor parameter.
- If a screen can't get data, it shows its existing empty or error state; it doesn't
  invent data. Accessibility labels and semantics stay intact.

## Rules

1. **Behaviour stays the same**, except for the bugs listed in your assignment, which you
   fix. Charts, numbers and labels shown to users must not change, unless the core's label
   is the correct one (say so in your report).
2. **Stay in your files.** Edit only the files your assignment lists, plus new files under
   `test/` and test files that break because of your change. Note any other file you had
   to touch in your report.
3. **Clean-room rule:** never open Swiss Ephemeris source (`core/LaminarOne/reference`,
   any `swe*.c`).
4. **Ponytail:** the smallest complete change. Deletion beats addition. No new
   abstractions nobody asked for.

## Verify (in `flutter_ui/` of your worktree)

Run `flutter pub get` first, the first time.

- `flutter analyze`, with no new issues. Compare against `master`: record the count before
  you start.
- `flutter test`, with all tests passing. The baseline is 378. Tests you delete with a
  fallback, or move, must be accounted for in your report.
- Agents that change Rust also run `CARGO_BUILD_JOBS=3 cargo test --workspace --lib` from
  the repo root, and `python3 tools/layers/check_layers.py`.

Commit in small steps on your branch, ending each message with:

    Co-Authored-By: Claude Opus 5.5 <noreply@anthropic.com>

Don't push, merge or switch branches. Use `CARGO_BUILD_JOBS=3` for any cargo command,
because three agents share the machine.

## Report

Lines removed and added, per file. Bugs fixed, with before and after. Tests moved or
deleted. Anything left undone, and why.
