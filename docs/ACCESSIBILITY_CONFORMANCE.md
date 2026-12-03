# PARABOLA accessibility conformance report

**Standard:** IS 17802 (Part 1, 2021), the Indian adoption of EN 301 549, whose
software clauses follow WCAG 2.1 AA. Clause numbers below also cite
GIGW 3.0 §5.2 (MeitY, 2023), which uses the same success criteria.
**Product:** PARABOLA, all editions (Android, iOS, macOS, Windows, Linux,
command line). **Report date:** 3 December 2026. **Method:** automated
tests in this repository plus code review. No independent audit has been done
yet.

Status words:
- **Supports:** met, and backed by a test that fails if it regresses.
- **Partially supports:** met on the screens named; not yet verified everywhere.
- **Not yet verified:** we have not checked it; this is no claim of failure.

This report claims nothing beyond what its evidence shows. Before it goes to
any authority it must be checked by an auditor empanelled by DEPwD.

## Summary

| Area | Status | Evidence |
|---|---|---|
| Name, role, value of every control (WCAG 4.1.2; GIGW 5.2.49) | Partially supports | `test/voiceover_guidelines_test.dart`: every tappable node on the Cases, Knowledge, Tools and Settings tabs, the chart and the shortcut editor has a spoken label |
| Custom chart wheel operable without sight | Supports | Each body is an adjustable item: double-tap opens its card; swipe up/down (VO-↑/↓) winds it a degree; the rotor's actions wind 10°, by sign, back to now, and read the whole chart (`voiceover_guidelines_test.dart` checks tap/increase/decrease/custom actions) |
| Keyboard operable (WCAG 2.1.1) | Partially supports | ~60 rebindable shortcuts cover navigation and every chart action, including winding (`test/keyboard_shortcuts_test.dart`); full tab-order traversal of every screen not yet verified |
| No keyboard trap; plain keys pause while typing (WCAG 2.1.2, 2.1.4) | Supports | Single-key shortcuts are ignored while a text field has focus, and every shortcut can be remapped or removed (2.1.4 "character key shortcuts") |
| Status messages announced (WCAG 4.1.3; GIGW 5.2.50) | Partially supports | Winding, selection, toggles, shortcut changes and voice answers are announced; not audited on every screen |
| Headings (WCAG 1.3.1, 2.4.6; GIGW 5.2.28/32) | Partially supports | All grouped-settings titles and section headers are semantic headings |
| Timing adjustable (WCAG 2.2.1; GIGW 5.2.24) | Supports | The "save this moment" bar has no countdown while a screen reader is on, and pauses while its name field has focus |
| Pointer gestures have single-pointer alternatives (WCAG 2.5.1; GIGW 5.2.34) | Partially supports | Wheel winding by drag also works by keyboard, by VoiceOver/TalkBack adjust actions, and by step buttons; pinch-zoom has zoom buttons; the chart resize grip is drag-only, with zoom buttons as the alternative |
| Orientation (WCAG 1.3.4; GIGW 5.2.10) | Supports | The app never locks orientation (no `setPreferredOrientations`) |
| Resize text to 200% (WCAG 1.4.4; GIGW 5.2.15) | Partially supports | System text size is honoured, plus an in-app scale up to 2× on top; layout at 2× not verified on every screen |
| Language of page and parts (WCAG 3.1.1/3.1.2; GIGW 5.2.38/39) | Partially supports | App locale is set from the user's language (15 languages, incl. Hindi, Marathi, Bengali, Tamil); spoken answers choose the voice from the script of the text (`test/speech_language_test.dart`) |
| Contrast (WCAG 1.4.3, 1.4.11; GIGW 5.2.14/18) | Not yet verified | A high-visibility mode exists; automated contrast checks not yet added |
| Target size | Not yet verified | |
| Three flashes (WCAG 2.3.1; GIGW 5.2.26) | Not yet verified | No flashing content is known |
| Motion actuation (WCAG 2.5.4; GIGW 5.2.37) | Not yet verified | |
| Command line with screen readers | Supports | With VoiceOver/Orca on (or `PARABOLA_SCREEN_READER=1`) the CLI strips ASCII art, rules, separators and colour codes; piped output is unchanged (`src/screen_reader.rs` tests) |
| Voice operation | Supports | Siri (App Intents) and Google Assistant (App Actions): add yourself or a person from spoken birth details, hear compatibility, save the moment; answers are spoken in English, Hindi or Tamil |

## Next steps to "Supports" across the board

1. Add Flutter's `textContrastGuideline`, `androidTapTargetGuideline` and
   `iOSTapTargetGuideline` to `voiceover_guidelines_test.dart` and fix what
   they find.
2. Extend the label test to every route (create case, case workspace,
   planetarium, timeline, settings sub-screens).
3. Golden tests at 2× text scale at 320 px wide (reflow, WCAG 1.4.10).
4. A focus-order test per screen.
5. An audit by a DEPwD-empanelled auditor; publish their report next to this one.
6. Native-speaker review of the Hindi and Tamil text.
