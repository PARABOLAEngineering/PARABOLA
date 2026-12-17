# Product

<!-- impeccable:product-schema 1 -->

## Platform

web

<!-- Not literally web: a Flutter app for Linux, macOS, Windows, Android and iOS (plus a Rust CLI and an MV3 browser extension). Recorded as `web` because the user chose ONE shared PARABOLA design language on every OS rather than per-OS native idioms (`adaptive`). Layout adapts by form factor (360×800 phone → 1280×800 desktop), not by OS. -->

## Users

The broad public first, with research depth on demand. The everyday person checking the live sky, saving a new friend's chart, or getting an alert is the primary user. Working astrologers and researchers doing multi-chart casework, deep-time searches and technique-heavy analysis are fully served, but their depth sits behind progressive disclosure rather than in everyone's way.

## Product Purpose

PARABOLA is a free, open-source astrology app for every platform. It makes astrological computation at unprecedented scale available to anyone, without needing to be an expert, an account holder, or online. Success means a first-time user gets what they came for without friction, and an expert can go as deep as they like through the same interface.

## Positioning

Research depth at scale. Laminar One is an original pure-Rust, SIMD/Rayon ephemeris core embedding JPL DE441, so PARABOLA can run mass queries and deep-time pattern searches (~13,199 BCE to ~17,191 CE) and support many traditions (22 house systems, 47 ayanamshas, Hellenistic, Jyotish, Uranian). FOSS (Apache-2.0), local-first storage, zero telemetry and GUI/CLI parity back that claim up; they don't lead it.

## Operating Context

- **The worst-conditions scene is the design target.** Someone without their glasses, inebriated, in a loud nightclub, with no signal, must still be able to save a new acquaintance's chart and contact info easily. Apply this principle generously to every flow, not only to capture.
- **No cognitive frustration.** The user should always know what to do next to get what they want. This holds even for advanced operations, such as winding a planet to a target sign and degree to find the next time it will be there (watch-hand winding, `WindChartByAngle`).
- Fully offline: everything works with no network, including the city gazetteer, the ephemeris, the knowledgebase and sharing (offline QR, `.parabola` bundles).
- Local-first Case Vault. Charts live inside Cases with notes, revisions, media and per-chart contact info (`ChartContactInfo` in `src/cases.rs`).
- Use ranges from one-handed phone use to multi-tab, multi-window desktop research with split views and time-linked charts.

## Capabilities and Constraints

- Four layers: the Laminar One core, the aphelion daemon (intent bus), the Rust CLI and the Flutter GUI. Every function, from core to GUI, must be exposed as a single-string intent on the bus. The CLI must keep feature parity with the GUI. The GUI must stay modular so other front ends can replace it.
- Maximum speed and resource efficiency are top priorities, alongside robust architecture and user experience. The app must run well on low-end hardware.
- Clean-room rule: Laminar One must never draw on Swiss Ephemeris source. Parity with it is checked black-box only.
- Release-gated features (off in v1.0.0): TV casting, AR sky camera, messaging stickers, direct Google Drive OAuth and Developer Options (`flutter_ui/lib/feature_gates.dart`).
- Responsive floor: zero layout overflow at 360×800 and 1280×800. Common research workflows must take three meaningful transitions or fewer from the natal chart (`docs/MOBILE_INTERACTION_SPECIFICATION.md`).
- Terminology: Case, Vault, intent, Laminar One, aphelion daemon / apheliond, Here & Now, Recovery Bin, winding.

## Brand Commitments

- The name is always written **PARABOLA**, in capitals.
- The internal layer names Laminar One and the aphelion daemon are part of the product's identity.
- Logo: `logo.png` (and `flutter_ui/assets/images/parabola_logo.png`).
- Theme palettes and contrast audits already ship: Cupertino Midnight/Daylight, Liquid Glass, Frosted Glass, Neon Terminal, Obsidian Classic, Okabe–Ito and WCAG AAA High Contrast, plus custom theme JSON.
- Free and voluntary support only (Ko-fi). The F-Droid build has no ads or GMS. Ads exist only in the opt-in store-edition overlay.

## Evidence on Hand

- Feature and engineering claims in `README.md`, verified by `parity_bench/` against JPL Horizons.
- 11 public-domain classical EPUBs, 16 NASA public-domain photos and 67 knowledgebase articles under `flutter_ui/assets/`.
- An existing design review proposal (`docs/UI_DESIGN_REVIEW.md`, not implemented) and the mobile interaction spec.
- README screenshots are in `docs/screenshots/` (example case only). There are no testimonials, user counts or press. Do not fabricate any.

## Product Principles

The mood comes first: **intense focus and wonder**. [docs/PRIMAL_COMPUTING.md](docs/PRIMAL_COMPUTING.md) is canonical for every interface decision and holds the audit criteria. The principles below serve it.

1. **Works drunk, in the dark, offline.** Every core flow must survive poor eyesight, impairment, noise, distraction and no signal. Big targets, an obvious next step, nothing that depends on hearing or a connection.
2. **Always know what to do next.** No cognitive frustration, even for advanced operations. If a power feature needs explaining, the interface is wrong.
3. **Depth on demand.** Clean by default (for example, transits off and Arabic Parts hidden on new charts). The full research engine is one deliberate step away, never in the way.
4. **Fast and light everywhere.** Speed and resource efficiency are features. Effects degrade gracefully on weak hardware.
5. **Everything is an intent.** Every GUI action maps to a scriptable intent with CLI parity, so the UI stays one front end among many.

## Accessibility & Inclusion

- Screen-reader chart narration, large and legible type (no sub-9 px chart labels), high contrast and colour-blind-safe themes are all required, not optional.
- Never rely on sound. Design for one-handed, low-precision touch in poor light.
- Must work fully offline and on low-end devices.
