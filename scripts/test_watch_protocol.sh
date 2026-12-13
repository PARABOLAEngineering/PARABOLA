#!/usr/bin/env bash
# Runs every test of the phone <-> watch protocol (parabola-watch-v1) against the
# shared fixtures in tests/fixtures/watch/: Rust (src/watch.rs), Kotlin JVM (Wear
# module: protocol, fake transport, on-watch sky) and, when swiftc exists, the
# Apple Watch glance self-test. See docs/WATCH_INTEGRATIONS.md.
set -euo pipefail
ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
FIX="$ROOT/tests/fixtures/watch"

echo "==> Rust: src/watch.rs"
(cd "$ROOT" && cargo test --lib watch::tests)

echo "==> Kotlin: Wear module unit tests"
(cd "$ROOT/flutter_ui/android" && ./gradlew :wear:testDebugUnitTest --console=plain -q)

if command -v swiftc >/dev/null; then
  echo "==> Swift: Apple Watch glance self-test"
  out="$(mktemp -d)"
  trap 'rm -rf "$out"' EXIT
  mkdir -p "$out/en.lproj"
  cp "$ROOT/flutter_ui/ios/ParabolaWatch/en.lproj/Localizable.strings" "$out/en.lproj/"
  swiftc -o "$out/glance_test" \
    "$ROOT/flutter_ui/ios/ParabolaWatch/ParabolaWatchGlance.swift" \
    "$ROOT/flutter_ui/ios/ParabolaWatch/Tests/GlanceSelfTest.swift"
  (cd "$out" && ./glance_test "$FIX")
else
  echo "==> Swift: skipped (no swiftc)"
fi
echo "==> Watch protocol tests passed"
