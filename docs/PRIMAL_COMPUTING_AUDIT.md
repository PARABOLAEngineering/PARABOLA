# Primal Computing audit, December 2026

The whole codebase, measured against [PRIMAL_COMPUTING.md](PRIMAL_COMPUTING.md). Code references are to commit `c2f6095`.

## In short

- **Focus is strong, with one big hole: mistakes cannot be taken back.** More than twenty places deleted or reset something at one tap, with no question and no undo. They now offer Undo, or ask first.
- **Wonder is strongest where the sky and the Earth are shown, and weakest where lives are.** The globe and the solar system scored highest. Zodiacal Releasing, which shows a whole life, scored lowest.
- **The sky was not entirely real.** The planetarium mixed 220 randomly placed stars with the real ones. A fix is written but not released.
- **A few readings showed the wrong facts.** Ten messages put the right values in the wrong places, such as a planet's name where a nakshatra belongs. Fixed.
- **Search cannot find most of the app.** It covers 28 research tools, but not the night sky, circles, the calendar, the studios or settings.
- **The words slip most often.** Raw errors, internal names and bare spinners make up nearly half of all findings. A few shared fixes would clear most of them.

## How it was done

1. DeepSeek read the code in 42 parts: the app, its phone, watch and headset companions, the browser extension, the command line and the English wording. It reported 277 findings. A script confirmed that each one quotes real code at the stated line.
2. Gemini reviewed 12 screenshots for mood.
3. All 24 findings rated "breaks the mood" were then checked by hand against the code. Twenty stand, though two of those are in a feature that is not released; three were too harsh and one was wrong.

**Limits.** The 253 milder findings in the appendix were not checked by hand, so expect some to be wrong. Nobody watched a real person use the app, drunk or sober. Gemini judged still pictures, not movement, sound or a screen reader.

## Already fixed with this report

These changes were written alongside the report. They are committed separately and were not yet released when it was.

| What was wrong | Criterion | Now |
| :-- | :-- | :-- |
| 220 invented stars in the night sky, and 80 behind the solar system | W1 | The 8,404 real stars of the Yale Bright Star Catalogue, placed for the moment and the place. More appear as you zoom in. Tests compare them with the astronomy engine in 2026 and 1026. |
| Nearly half of the night sky was empty ground | W1, W2 | The view opens on the sky, with the horizon low in the picture. |
| Zodiacal Releasing was a wall of identical rows | F3, W3 | A bar shows the whole life in proportion, marks now, and opens any period. The screen opens at the current period. |
| A period did not say what it means for this person | F3, W4 | Each row gives the age, the house, and the planets in that sign. |
| Its heading read "LOT OF 8 • TAP TO DRILL DOWN TO LFORTUNE" | W5 | "LOT OF FORTUNE • TAP TO DRILL DOWN TO L8" |
| The home screen showed Ada Lovelace as "Celebrity, 10 charts, 2 notes" | W4 | A portrait or initials, a name, and a birthday in words. |
| The live wheel on the home screen was tiny and crowded | F6 | Larger, seven planets, no aspect lines. |
| The live sky title overflowed at large text sizes | F6 | It wraps. |
| "Rival files & AI" on the import card | W5 | "From other apps" |

## What breaks the mood

### One tap, gone for good (F6): fixed

All confirmed in the code: no question first, no undo after.

| What is lost | Where |
| :-- | :-- |
| A sheet in a case | `widgets/case/case_sheets_view.dart:496` |
| A transit watch | `screens/notifications_screen.dart:1237` |
| A saved pattern search | `screens/pattern_search_screen.dart:1602` |
| A saved widget design | `screens/widget_studio_screen.dart:227` |
| A desktop widget | `screens/desktop_widgets_screen.dart:231` |
| Every chart default, at once | `screens/chart_defaults_screen.dart:1686` |
| A paired device | `screens/lan_sync_screen.dart:550` |
| A Link access token | `screens/link_settings_screen.dart:176` |
| Your own note in the knowledgebase | `widgets/knowledgebase_sheet.dart:1298` |
| An election alert | `widgets/observatory/observatory_tropical_panels.dart:1286` |
| A pinned function, by a 14-pixel cross | `widgets/dashboard/pinned_features_strip.dart:199` |
| A note in the browser extension | `recon/src/panel/panel.js:849` |

**Now:** each deletes at once and offers Undo for eight seconds, or until answered when a screen reader is on (`showUndoToast` in `widgets/app_feedback.dart`). A token, a paired device and a Link data series cannot be restored, so those ask first. So does a note in the browser extension, like its charts and images. Writing the tests also showed that the Desktop Widgets screen never listed saved widgets; that is fixed.

### A typing mistake ends the program (F6)

The command line crashes on a mistyped date or time, and everything typed before it is lost: `src/cli.rs:540`, `:653`, `:656`. **Fix:** say what was wrong and ask again.

### Something untrue is shown (W1)

- **Divisional chart previews show guessed positions** as if they were calculated: `widgets/varga_accordion_sheet.dart:110`. **Fix:** calculate them, or show nothing until they are ready.

### No way to find it (F6)

- **The menu for a group of bodies opens only with a long press**, and nothing says so: `widgets/body_categories.dart:215`. **Fix:** add a visible button.

### Before the live camera sky is released

This feature is switched off in released versions. It falls back to a simulated sky without saying so (`planetarium/ar/ar_sky_bridge.dart:173`), and its exit action is never connected to a button (`planetarium/ar/ar_sky_view.dart:57`).

### Looked worse than they are

- Deleting a calculation, or detaching a chart, can be undone from the Recovery Bin. Nothing on the spot says so.
- Closed workspace tabs can be reopened. A chart's own tabs close without undo, but the chart itself is safe.
- "chart_wheel_placeholder" in the iPhone widget is not a leaked name: it has proper wording in English and Spanish.

## Second reading

A separate pass by DeepSeek over the same commit, in 47 parts, gave 328 findings and rated 82 of them "breaks". The code behind most of those 82 was then read by hand. What held up and is not listed above:

### Something untrue is shown (W5)

- **Swapped values in ten messages: fixed.** Messages with several values expect them in alphabetical order, but these screens pass them in sentence order. Every language was affected.

| Where | What people saw |
| :-- | :-- |
| `screens/dasha_view_screen.dart:871`, `:898` | The pada where the nakshatra belongs, the ruling planet as the pada, the nakshatra as the lord |
| `widgets/observatory/observatory_tropical_panels.dart:1220` | In the illness reading, the severity as the 8th house lord, and the 8th lord as the 6th |
| `screens/motion_studio_screen.dart:605` | Total length and position swapped |
| `widgets/knowledgebase_sheet.dart:1552`, `:1567` | "Enter 30–1" instead of "1–30" |
| `widgets/kb/kb_library_and_editors.dart:645`, `:667` | Title and author swapped, title and file path swapped |
| `widgets/knowledgebase_sheet.dart:668`, `:669`, `screens/media_studio_screen.dart:346` | Wrong picture descriptions for screen readers |

  **Now:** `scripts/l10n_merge.py` declares the sentence order for every such message, so new ones cannot swap either. A test reads each message back.

- **An export says "Saved locally" after the save window is cancelled.** It names a temporary file: `widgets/export_and_send_sheet.dart:261`.
- **A failed Google Drive check looks like an empty Drive,** as if the backups were gone: `screens/backup_sync_screen.dart:127`. A failed alert scan looks like "no alerts" in the same way: `screens/pattern_search_screen.dart:530`.
- **Places are mislabelled.** The cast remote writes N and E for south and west: `widgets/cast_remote_sheet.dart:464`. The timeline says "Greenwich, UK" for any place without a name: `screens/time_scrubber_screen.dart:747`.
- **The Moon and Venus are always lit from the same side,** wherever the Sun is: `planetarium/vector_planetarium_renderer.dart:1434` (W1).
- **Made-up values stand in when a calculation is missing:** planets in `widgets/observatory/observatory_varga_panel.dart:68`, tithi and nakshatra in `widgets/observatory/observatory_jyotish_panels.dart:601`, and a demo sky in `screens/planetarium_screen.dart:296` and `screens/wide_stage_screen.dart:346`.

### A label that promised too much (W5): fixed

When someone chooses to add their chart to a problem report, the switch says honestly that its date, time and place are sent. The report itself then called them "Chart (anonymized)", next to the exact birth moment and coordinates, which can identify a person: `services/report_diagnostics.dart:219`. **Now:** it says "Chart".

### Function search misses most functions (F4)

`crates/parabola-store/src/feature_registry.rs` lists 28 tools. Searching for "night sky", "circles", "calendar", "map", "import", "appearance", "audio", "sticker" or "backup" finds no function. **Fix:** add every screen to the registry, with a test that each route has an entry.

### Work or place is lost (F2, F6)

- Choosing someone as "Me" removes them from their circle, and choosing someone else later does not put them back: `screens/circles_screen.dart:223`.
- A chart derived inside a case can fail to save with no message: `services/case_tab_session.dart:455`. When the current location was used, its tab also loses the coordinates: `:403`.
- The back arrow in Media Studio discards the slides and edited captions: `screens/media_studio_screen.dart:203`.
- A change to only a sheet's title is lost on leaving, without the usual question: `widgets/case/case_sheets_view.dart:602`.
- Opening the Observatory from chart settings drops settings not yet applied: `widgets/chart/chart_settings_sheet.dart:321`.
- Following a link in a knowledgebase article leaves no way back to the first one: `widgets/knowledgebase_sheet.dart:426`.
- In the browser extension, switching to another case drops unsaved charts and notes. The question beforehand only says that media is kept: `recon/src/panel/panel.js:1454`.
- Candlestick view on a price sheet with no complete row causes an error: `widgets/case/case_sheets_view.dart:853`.

### More things gone at one tap (F6): fixed

| What is lost | Where |
| :-- | :-- |
| A person's photo | `widgets/chart_avatar.dart:283` |
| A family link | `widgets/case/family_tree_view.dart:198` |
| Someone's place in your circles (the menu entry had in fact never worked; now it does) | `screens/circles_screen.dart:295` |
| A saved numerology profile | `widgets/numerology_card.dart:359` |
| A saved sidereal preset, or all sidereal settings | `widgets/advanced_sidereal_options_dropdown.dart:692`, `:636` |
| A custom group of bodies | `widgets/body_categories.dart:189` |
| All custom glyphs | `widgets/ios_chrome.dart:1850` |
| A sticker in your pack | `screens/sticker_studio_screen.dart:372` |
| A Link data series | `screens/link_settings_screen.dart:219` |
| Every pinned transit ring | `screens/chart_view_screen.dart:3983` |

### Smaller, also confirmed

- A wheel that fails to cast says "Casting…" for good: `screens/multi_wheel_workspace_screen.dart:250` (W6).
- A case's cross-aspect list stops at 24 while its heading gives the full number: `screens/case_workspace_screen.dart:3037` (F3).
- Cancelling the contact file picker opens a box asking for pasted text: `screens/create_case_screen.dart:2024` (F7).
- The desktop chart widget never shows whose chart it is, except to screen readers: `desktop_widget/desktop_chart_widget_app.dart:314` (F1).

### Checked and wrong

Zodiacal Releasing is not calculated as a day birth (the value is passed but never read). Nakshatra pada signs are correct, as navamsha signs. The "returns" link does open the section with returns. Changing city in the headset app does not leave the sky in the wrong place.

## What weakens it: five patterns, five shared fixes

1. **Raw errors reach people (W5, W6).** About 25 screens print the technical error. *Fix:* one shared message that says what happened and what to do next, with a retry button, and the details one tap away.
2. **Bare spinners and empty screens (W6).** *Fix:* one shared waiting view that says what is being worked out and for whom, and empty screens that offer the next step.
3. **"Whose chart is this?" (F1).** Chart settings, the timeline, the midpoint picker, divisional charts and the print preview do not say. *Fix:* one small header with name and moment, used by every sheet.
4. **Small, crowded targets (F6).** Wheel toolbars, planet chips and tab crosses. *Fix:* at least 48 pixels to the touch, and rarely used buttons in a labelled menu.
5. **People as IDs (W4).** The sync log names devices by code, and some titles fall back to a case ID. *Fix:* use the name, or "Unnamed person".

Also worth doing soon:

- The profile form starts with an invented birth date, 15 June 1995 (`widgets/investigator_profile_sheet.dart:51`).
- The browser extension leaves out a chart without a valid date and does not say so (`recon/src/shared/storage.js:459`), and drops chart notes when a case is loaded back (`recon/src/shared/storage.js:220`).
- Function search ignores non-English letters and stops at 60 results without saying so (`feature_registry.rs:596`, `:684`).
- Course progress and split view are forgotten when the app closes.
- Widget previews on iPhone and watch show invented sky data.

## What already works

- Deleting a case or an item in it goes to a recovery bin, with Undo on the spot.
- Every alert says whose chart it is about, and daily summaries are grouped by person.
- The body details keep a trail, so one question leads to the next and back.
- The wheel and the globe can be used fully by screen reader and keyboard.
- Star colours come from real measurements.
- Movement is shortened or removed for people who ask their device for less.
- The browser extension notices when someone is already in your vault.

## Mood of each screen

Gemini's scores out of 5, from screenshots taken before the fixes above.

| Screen | Mood it gives | Focus | Wonder |
| :-- | :-- | :-: | :-: |
| Home | Office database | 3 | 1 |
| Birth chart | Scholar's workbench | 4 | 3 |
| Progressions | Laboratory | 4 | 3 |
| Decans and stars | Dense old map | 3 | 3 |
| Astrocartography globe | Command of the Earth | 4 | 5 |
| Zodiacal Releasing | Directory listing | 2 | 0 |
| Night sky | Observatory | 3 | 4 |
| Solar system | Clockwork | 4 | 5 |
| Nakshatras | Sacred geometry | 4 | 4 |
| Several wheels | Surveillance wall | 4 | 2 |
| Knowledgebase | Archive | 4 | 4 |
| Liquid glass theme | Night immersion | 3 | 4 |

Three of its ideas stand out:

- The side panel should follow the technique in use: nakshatras next to a nakshatra wheel, not Western aspects.
- The night sky's 14 switches belong in one "Layers" drawer.
- A wallpaper of northern lights is not the sky of the chart. The real one could be.

## Suggested order

1. Done: the swapped values, the "anonymized" label, and Undo for the one-tap deletions.
2. The cases of lost work.
3. The command-line crash, the guessed and made-up positions, and failures that look like "nothing there".
4. Every screen in search.
5. The shared error, waiting and "whose chart" pieces.
6. Target sizes, the side panel and the sky layers.

## Appendix: every other finding

Not checked by hand. "Weakens" first, then "polish".

### Weakens

**F1**

- Print preview never says whose chart it is (`print/print_sheet.dart:257`)
- Printing a screen with no document prints a picture with no name (`print/print_sheet.dart:63`)
- The vault match banner hides the save status (`recon/src/panel/panel.js:340`)
- A chart with no date is silently left out of the save (`recon/src/shared/storage.js:459`)
- Timeline screen never says whose chart it is (`screens/time_scrubber_screen.dart:633`)
- Planetarium snapshot shows bare numbers with no place or moment (`src/cli.rs:1928`)
- Case menu does not say whose chart it is (`src/cli.rs:578`)
- Timeline header does not say whose chart or place it is (`timeline/chart_timeline_scrubber.dart:135`)
- Vision Pro sky defaults to Greenwich when no place is saved (`visionos/ParabolaSky/Sources/ParabolaSky/SkyModel.swift:14`)
- Vision Pro controls show no chart or person name (`visionos/ParabolaSky/Sources/ParabolaSky/Views.swift:36`)
- Chart settings sheet never says whose chart it is (`widgets/chart/chart_settings_sheet.dart:153`)
- Midpoint picker does not say whose chart it is for (`widgets/midpoint_picker.dart:51`)
- Varga sheet never says whose chart it is (`widgets/varga_accordion_sheet.dart:178`)

**F2**

- Chart notes are dropped when a case is loaded back (`recon/src/shared/storage.js:220`)
- Reopened tab loses its identity and position (`services/workspace_tab_manager.dart:620`)
- Split view changes are not saved (`services/workspace_tab_manager.dart:792`)
- Course progress is lost when the app closes (`widgets/case/course_view.dart:31`)
- New tab tiles replace the tab instead of opening in it (`widgets/workspace_browser_shell.dart:1269`)

**F3**

- Planet list silently drops everything after the eighth body (`media/production_stage_host.dart:780`)
- Orrery is one opaque label for screen readers (`planetarium/vector_planetarium_renderer.dart:1765`)
- Stage silently drops the rest of the aspects and lots (`services/cast_session_service.dart:2194`)
- Sheet graph has no link back to the rows or sky it came from (`widgets/case/case_sheets_view.dart:862`)
- Asteroid list silently stops at 80 (`widgets/chart/chart_analysis_panel.dart:2117`)
- Observatory tables have no link back to the wheel or sky (`widgets/observatory/observatory_jyotish_panels.dart:92`)
- Varga chart cannot be touched (`widgets/observatory/observatory_varga_panel.dart:236`)
- Karaka badges vanish while scrubbing the timeline (`winding_controller.dart:205`)

**F4**

- Search ignores non-English letters (`crates/parabola-store/src/feature_registry.rs:596`)
- Vision Pro sky has no visible way back to the controls window (`visionos/ParabolaSky/Sources/ParabolaSky/ParabolaSkyApp.swift:15`)
- Hidden experiments are reachable only from one article each (`widgets/knowledgebase_sheet.dart:2217`)

**F5**

- Error state has no retry (`screens/acg_view_screen.dart:1001`)
- Techniques menu silently does nothing for unsaved charts (`screens/chart_view_screen.dart:3017`)
- Error state offers no way forward (`screens/dasha_view_screen.dart:1066`)
- ZR empty and error states are dead ends (`screens/zr_view_screen.dart:671`)
- Compatibility sheet has no visible close action (`services/voice_actions.dart:375`)
- Scrubber preview pill promises a knowledgebase that cannot be tapped (`timeline/chart_timeline_scrubber.dart:764`)
- Export sheet has no single main action (`widgets/export_and_send_sheet.dart:595`)
- Share sheet offers five equal actions (`widgets/qr_share_sheet.dart:904`)

**F6**

- Camera permission request gives no way back (`flutter_ui/android/app/src/main/kotlin/science/deptoftheunseen/parabola/ParabolaArSkyBridge.kt:102`)
- Widget keyboard hint assumes memorised keys (`l10n/app_en.arb:8390`)
- Ad hide control is a 16 px unlabeled icon (`monetization/ad_banner.dart:132`)
- AR view has no visible alternative to dragging (`planetarium/ar/ar_sky_view.dart:235`)
- AR view is not reachable by a screen reader (`planetarium/ar/ar_sky_view.dart:302`)
- Removing a chart or media cannot be undone (`recon/src/panel/panel.js:481`)
- Hover-only explainer has no touch equivalent (`screens/acg_view_screen.dart:1044`)
- Globe controls are unlabeled icons (`screens/acg_view_screen.dart:1259`)
- Color swatches are unlabeled tap targets (`screens/appearance_settings_screen.dart:1766`)
- Tiny, tightly packed action chips on each chart card (`screens/case_workspace_screen.dart:2373`)
- Harmonic stepper buttons are tiny and unlabeled (`screens/chart_defaults_screen.dart:798`)
- Asteroid and doctrine chips are set at 11px (`screens/chart_defaults_screen.dart:910`)
- Biwheel swap and clear are tiny text targets (`screens/chart_view_screen.dart:3914`)
- Pinned ring open and remove are icon-only targets (`screens/chart_view_screen.dart:4092`)
- Wheel notes toggle hides sign, decan and nakshatra details (`screens/chart_view_screen.dart:4443`)
- Dasha explorer button shrinks below the tap target (`screens/chart_view_screen.dart:5260`)
- Removing someone from a circle cannot be undone (`screens/circles_screen.dart:283`)
- Dasha rows are unlabeled tap targets (`screens/dasha_view_screen.dart:1157`)
- Tiny unlabeled camera preset buttons (`screens/planetarium_screen.dart:1140`)
- Inspector close button is a tiny unlabeled target (`screens/planetarium_screen.dart:1246`)
- Drift chart has no accessible alternative (`screens/sidereal_observatory_screen.dart:719`)
- Tiny × on each tab is easy to hit by mistake (`screens/tabbed_chart_workspace_screen.dart:586`)
- Scrubber wheel glyphs are 26px targets (`screens/time_scrubber_screen.dart:1066`)
- ZR period rows are tappable with no visible expand control for screen readers (`screens/zr_view_screen.dart:736`)
- Stage planet glyphs are clickable but unlabelled (`services/cast_session_service.dart:1911`)
- Stage canvas can only be panned and zoomed by dragging and scrolling (`services/cast_session_service.dart:2219`)
- Lunation window silently falls back on bad input (`src/cli.rs:468`)
- Timeline scrubber has no visible alternative to dragging (`timeline/chart_timeline_scrubber.dart:811`)
- Timeline lens chips are below the minimum touch height (`timeline/chart_timeline_scrubber.dart:992`)
- Body membership is long-press only (`widgets/body_categories.dart:357`)
- Removing a family link is immediate and silent (`widgets/case/family_tree_view.dart:198`)
- Cast remote trackpad is a gesture with no visible alternative (`widgets/cast_remote_sheet.dart:491`)
- Aspect rows hide the KB badge from screen readers (`widgets/chart/chart_analysis_panel.dart:1789`)
- Step chips are small tap targets with no semantics (`widgets/chart/chart_inspector_panel.dart:1279`)
- Bodygraph channel nodes are fixed 28px targets (`widgets/human_design/bodygraph.dart:138`)
- Glyph row buttons are tiny and unlabelled (`widgets/ios_chrome.dart:2102`)
- Colour swatches are 28px circles with no names (`widgets/ios_chrome.dart:2137`)
- Numerology remove has no undo (`widgets/numerology_card.dart:359`)
- Varga chips are tiny and crowded (`widgets/observatory/observatory_varga_panel.dart:177`)
- Closing a tab is immediate with no undo (`widgets/workspace_browser_shell.dart:435`)

**F8**

- Technique switch drops the current chart's settings (`screens/progressions_screen.dart:394`)

**W1**

- Watch complication placeholder shows invented sky data (`flutter_ui/ios/ParabolaWatchWidgets/ParabolaWatchWidgets.swift:15`)
- Widget placeholder shows invented sky data (`flutter_ui/ios/ParabolaWidgetsExtension/ParabolaWidgetsBundle.swift:27`)
- Orrery backdrop stars are decorative, not the real sky (`planetarium/vector_planetarium_renderer.dart:1488`)
- Investigator profile prefilled with a fake birth date (`widgets/investigator_profile_sheet.dart:51`)

**W2**

- Widget status badge says "Live" even when data is stale (`flutter_ui/ios/ParabolaWidgetsExtension/ParabolaWidgetsBundle.swift:77`)

**W3**

- Search silently stops at 60 results (`crates/parabola-store/src/feature_registry.rs:684`)

**W4**

- Case title falls back to the raw case ID (`screens/desktop_widgets_screen.dart:183`)
- Sync activity log shows peer IDs, not people (`services/lan_sync_service.dart:543`)
- Sync activity log shows peer IDs, not people (`services/lan_sync_service.dart:554`)
- Sync activity log shows peer IDs, not people (`services/lan_sync_service.dart:792`)
- Sync activity log shows peer IDs, not people (`services/lan_sync_service.dart:805`)
- Sync activity log shows peer IDs, not people (`services/lan_sync_service.dart:812`)

**W5**

- Pinned cards fall back to internal IDs (`crates/parabola-store/src/feature_registry.rs:740`)
- AR status leaks internal exception names (`flutter_ui/android/app/src/main/kotlin/science/deptoftheunseen/parabola/ParabolaArSkyBridge.kt:136`)
- Camera error shows a raw error code (`flutter_ui/android/app/src/main/kotlin/science/deptoftheunseen/parabola/QrScannerActivity.kt:521`)
- Chart wheel widget accessibility label uses the raw key (`flutter_ui/ios/ParabolaWidgetsExtension/ParabolaWidgetsBundle.swift:361`)
- Scanner says 'case QR' and 'multipart' to the person (`flutter_ui/ios/Runner/ParabolaQrScannerViewController.swift:181`)
- Scanner status and fallback use internal jargon (`flutter_ui/ios/Runner/ParabolaQrScannerViewController.swift:459`)
- Raw error strings shown to the user (`l10n/app_en.arb:1194`)
- Technical identifiers in user-facing messages (`l10n/app_en.arb:1616`)
- Internal IDs leak into missing-content messages (`l10n/app_en.arb:331`)
- Internal jargon and error codes reach the user (`l10n/app_en.arb:3805`)
- Developer jargon in everyday settings (`l10n/app_en.arb:4370`)
- Internal names and jargon reach the user (`l10n/app_en.arb:5296`)
- Desktop widget settings use raw pixel jargon (`l10n/app_en.arb:8322`)
- Tooltip text is drawn in the astrology-symbol font (`media/production_stage_host.dart:490`)
- AR telemetry is tiny monospace jargon (`planetarium/ar/ar_sky_view.dart:342`)
- Print errors reach the person as raw exception text (`print/print_sheet.dart:123`)
- A failed save shows the raw error text (`recon/src/panel/panel.js:1367`)
- Raw error text shown to the user (`screens/acg_view_screen.dart:192`)
- Raw error text shown to the person (`screens/aphelion_console_screen.dart:186`)
- Script errors shown as raw exception text (`screens/aphelion_console_screen.dart:295`)
- Restore confirmation shows raw internal names (`screens/backup_sync_screen.dart:400`)
- Compare overlay list shows internal field names (`screens/case_workspace_screen.dart:3264`)
- Raw error text shown to the user (`screens/case_workspace_screen.dart:4138`)
- Export sheet is handed a placeholder birth date (`screens/chart_view_screen.dart:2799`)
- Raw error text shown to the user (`screens/dashboard_screen.dart:751`)
- Raw exception text shown to the user (`screens/desktop_widgets_screen.dart:98`)
- Raw error text is shown to the user (`screens/lan_sync_screen.dart:108`)
- Raw error text reaches the user (`screens/notifications_screen.dart:225`)
- Search errors are shown as raw exception strings (`screens/pattern_search_screen.dart:449`)
- Raw error text shown to the person (`screens/sky_calendar_screen.dart:317`)
- Sticker studio errors are shown raw (`screens/sticker_studio_screen.dart:175`)
- Quick-span chips show raw codes (`screens/time_scrubber_screen.dart:881`)
- Raw error text shown to the user (`screens/widget_studio_screen.dart:201`)
- Custom builder size chips show raw internal ids (`screens/widget_studio_screen.dart:766`)
- Stage header shows raw Julian day and internal mode names (`services/cast_session_service.dart:2138`)
- Backup errors reach the person as raw codes (`services/cloud_backup_service.dart:1164`)
- Report failure shows a raw HTTP status (`services/report_service.dart:142`)
- Tab titles fall back to internal route names (`services/workspace_tab_manager.dart:267`)
- Chart view shows raw debug names and numbers (`src/cli.rs:400`)
- Advanced sidereal options are hard-coded English (`widgets/advanced_sidereal_options_dropdown.dart:573`)
- Raw error text shown to the person (`widgets/astro_sticker_sheet.dart:203`)
- Alerts sheet text is hard-coded English (`widgets/case_alerts_sheet.dart:105`)
- Dasha sub-periods show raw internal lord names (`widgets/chart/chart_analysis_panel.dart:639`)
- Raw error text reaches the user in attach and sort sheets (`widgets/chart_case_actions_sheet.dart:292`)
- Search results show internal kind codes (`widgets/dashboard/universal_search_sheet.dart:249`)
- Article tiles show raw internal slugs (`widgets/knowledgebase_sheet.dart:2135`)
- Raw slugs and deep links shown to the user (`widgets/knowledgebase_sheet.dart:833`)
- Numerology errors surface raw exception text (`widgets/numerology_card.dart:183`)
- Raw error text reaches the person (`widgets/qr_import_sheet.dart:180`)
- Import sheet speaks in internal terms (`widgets/qr_import_sheet.dart:366`)
- Internal jargon in the share sheet (`widgets/qr_share_sheet.dart:876`)
- Biwheel picker lists tabs by internal route (`widgets/workspace_browser_shell.dart:219`)
- Raw exception text shown as the chart error (`winding_controller.dart:607`)

**W6**

- Error state shows the raw exception text (`desktop_widget/desktop_chart_widget_app.dart:212`)
- Chart wheel widget keeps a stale frame with no visible age (`flutter_ui/ios/ParabolaWidgetsExtension/ParabolaWidgetsBundle.swift:313`)
- Raw error text shown to the user (`l10n/app_en.arb:4324`)
- Empty state names a missing library (`l10n/app_en.arb:4405`)
- Tooltip bubbles are never announced to a screen reader (`media/production_stage_host.dart:607`)
- Print failure snackbar also shows the raw error (`print/print_sheet.dart:216`)
- Backup errors show raw exception text (`screens/backup_sync_screen.dart:236`)
- Case load failure shows a bare error with no way forward (`screens/case_workspace_screen.dart:1585`)
- ACG and QR buttons are unlabelled acronyms (`screens/case_workspace_screen.dart:2442`)
- Bare spinner while the chart loads (`screens/chart_view_screen.dart:2944`)
- Wheel preview silently shows nothing when rendering fails (`screens/chart_wheel_widget_screen.dart:57`)
- Empty Circles screen offers no way to add the first person (`screens/circles_screen.dart:472`)
- Empty dasha state is a dead end (`screens/dasha_view_screen.dart:1077`)
- Raw exception shown in the sky error state (`screens/dashboard_screen.dart:776`)
- Raw exception shown for Human Design chart (`screens/human_design_screen.dart:91`)
- Bare spinner while lunations load (`screens/lunations_view_screen.dart:313`)
- Bare spinner while the sky loads (`screens/planetarium_screen.dart:849`)
- Derived chart save failure is swallowed and reported as unsaved without explanation (`services/case_tab_session.dart:455`)
- Stage shows a blank 1x1 pixel when the frame cannot be drawn (`services/cast_session_service.dart:1388`)
- Library download failure surfaces a raw HTTP exception (`services/resource_library.dart:283`)
- Timeline errors are shown as raw exception text (`timeline/timeline_controller.dart:224`)
- Raw error text in the asteroid card (`widgets/asteroid_catalog_card.dart:96`)
- Family tree errors are shown raw (`widgets/case/family_tree_view.dart:307`)
- Chart Code error shows raw exception and a bare spinner (`widgets/chart_code_view.dart:193`)
- Export sheet shows raw error text and a bare spinner (`widgets/export_and_send_sheet.dart:221`)
- Empty library list says nothing (`widgets/kb/kb_library_and_editors.dart:891`)
- Varga suite failures are swallowed silently (`winding_controller.dart:309`)
- Chart error state has no next step (`winding_controller.dart:603`)

### Polish

**F1**

- Semantics label omits the chart (`screens/acg_globe_painter.dart:1288`)

**F2**

- Vision Pro 'Return' does not say what it returns to (`visionos/ParabolaSky/Sources/ParabolaSky/Views.swift:65`)

**F3**

- Aspect list truncated without saying so (`crates/parabola-store/src/accessibility.rs:702`)

**F4**

- Widget start/stop wording is inconsistent (`l10n/app_en.arb:8350`)
- Route table has two names for one screen (`main.dart:124`)

**F5**

- House card is one big tap target with no visible action button (`monetization/ad_banner.dart:169`)
- Cast sheet offers two equal primary actions (`widgets/cast_remote_sheet.dart:1068`)
- Chart Code panel has no way back to the chart (`widgets/chart_code_view.dart:250`)

**F6**

- Widget tap target is the whole background with no visible label (`flutter_ui/android/app/src/main/kotlin/science/deptoftheunseen/parabola/ChartWheelWidget.kt:223`)
- Widget tiles are cut off silently at large text sizes (`flutter_ui/android/app/src/main/kotlin/science/deptoftheunseen/parabola/ParabolaWidgetProvider.kt:382`)
- Wheel tap targets exist only when a callback is supplied (`media/production_stage_host.dart:437`)
- Orientation control is icon-only (`print/print_sheet.dart:342`)
- Print button is a small icon with no visible label (`print/print_sheet.dart:96`)
- Paran list hover highlight is mouse-only (`screens/acg_view_screen.dart:1634`)
- Circle diagram avatars are fixed 48px targets (`screens/circles_screen.dart:557`)
- Cast device connect button is small and unlabeled by icon (`widgets/cast_remote_sheet.dart:941`)
- Varga sheet close button is a small icon-only target (`widgets/varga_accordion_sheet.dart:195`)

**F7**

- Compatibility sheet is a modal that interrupts (`services/voice_actions.dart:295`)

**W1**

- Preview wheel uses invented positions (`screens/chart_defaults_screen.dart:19`)

**W2**

- Widget badge colour is the only signal of a caution state (`flutter_ui/android/app/src/main/kotlin/science/deptoftheunseen/parabola/ParabolaWidgetProvider.kt:325`)
- Decorative pulsing glow behind the chart (`media/production_stage_host.dart:138`)
- Aspect lines are drawn from true longitudes while glyphs are spread (`screens/chart_wheel_painter.dart:2052`)

**W3**

- Bare numbers for vast scale (`l10n/app_en.arb:3590`)
- Bare technical numbers in the search result banner (`l10n/app_en.arb:5379`)
- Compatibility score is a bare number (`services/voice_actions.dart:329`)
- Asteroid catalogue hits show raw orbit class and AU (`widgets/chart/chart_analysis_panel.dart:2093`)
- Factoid counts shown as bare numbers (`widgets/ios_chrome.dart:1397`)

**W4**

- The chart card is labelled by number, not by the person (`recon/src/panel/panel.js:470`)
- Chart title falls back to a generic word in the planetarium (`screens/chart_view_screen.dart:3008`)
- Stage title falls back to a generic label when the chart has no name (`services/cast_session_service.dart:800`)
- Vault picker lists charts as coordinates, not people (`widgets/chart_context_selector_bar.dart:388`)

**W5**

- Cloud folder errors surface raw provider text (`flutter_ui/android/app/src/main/kotlin/science/deptoftheunseen/parabola/MainActivity.kt:1389`)
- Hype and internal names in settings copy (`l10n/app_en.arb:1276`)
- Internal file-format names in the import screen (`l10n/app_en.arb:4477`)
- Error message exposes a code name (`l10n/app_en.arb:5808`)
- Raw frame and timestamp jargon on the stage (`media/production_stage_host.dart:1060`)
- Untranslated English strings in the console (`screens/aphelion_console_screen.dart:418`)
- Untranslated labels in the custom theme editor (`screens/appearance_settings_screen.dart:865`)
- Restore dialog counts are raw English and unlocalized (`screens/backup_sync_screen.dart:414`)
- Saved ZR page subtitle is untranslated and jargon-heavy (`screens/case_workspace_screen.dart:3513`)
- Chart title falls back to a generic English string (`screens/chart_view_screen.dart:3755`)
- Hard-coded English strings in the vCard dialog (`screens/create_case_screen.dart:2032`)
- Monitor list is a fixed guess of four (`screens/desktop_widgets_screen.dart:403`)
- Hard-coded English strings in the assistant tab (`screens/mass_import_screen.dart:1367`)
- Hard-coded English 'Added:' prefix in record section (`screens/motion_studio_screen.dart:721`)
- Unlocalized 'Span' label in results banner (`screens/pattern_search_screen.dart:1063`)
- Internal knowledge-base slug shown in the inspector (`screens/planetarium_screen.dart:1273`)
- Backup failure names an internal folder (`services/cloud_backup_service.dart:1265`)
- Widget setup summary is internal developer text (`services/platform_service.dart:2714`)
- Report cooldown message uses a bare 's' (`services/report_service.dart:130`)
- Preset badges are internal jargon (`theme.dart:2387`)
- Aspect orb pill uses bare letters (`widgets/astro_info_tooltip.dart:779`)
- Slug shown in the tooltip (`widgets/astro_info_tooltip.dart:913`)
- Import dialog uses 'chart(s)' and 'Dump all' (`widgets/import_case_disposition_dialog.dart:263`)
- Library filter tabs are hard-coded English (`widgets/kb/kb_library_and_editors.dart:781`)
- Midpoint picker uses hard-coded English (`widgets/midpoint_picker.dart:61`)
- Varga sheet header and close button are hardcoded English (`widgets/varga_accordion_sheet.dart:197`)
- Tab overview also shows raw routes (`widgets/workspace_browser_shell.dart:557`)

**W6**

- Pinned card shows raw error fallback text (`crates/parabola-store/src/feature_registry.rs:755`)
- Watch complication shows a bare dash when the hour is unknown (`flutter_ui/ios/ParabolaWatchWidgets/ParabolaWatchWidgets.swift:101`)
- Scanner fallback title is cold and technical (`flutter_ui/ios/Runner/ParabolaQrScannerViewController.swift:233`)
- Empty state gives no next step (`l10n/app_en.arb:1313`)
- Ad load failure is silent and never retried (`monetization/ad_banner.dart:59`)
- Print preview page is announced as an image with a truncated script (`print/print_document.dart:183`)
- Bare spinner while the map loads (`screens/acg_view_screen.dart:997`)
- Bare spinner while detecting location (`screens/appearance_settings_screen.dart:1416`)
- Bare spinner in the save-location dialog (`screens/appearance_settings_screen.dart:1696`)
- Restore-from-trash failure is not announced (`screens/backup_sync_screen.dart:1546`)
- Trash restore/purge messages bypass the shared announcer (`screens/backup_sync_screen.dart:1569`)
- Case loading is a bare spinner (`screens/case_workspace_screen.dart:1581`)
- Loading state is a bare spinner (`screens/chart_view_screen.dart:3816`)
- Save failure is a bare snackbar with no way forward (`screens/chart_wheel_widget_screen.dart:71`)
- Bare spinner while dasha periods load (`screens/dasha_view_screen.dart:1059`)
- Empty widget list is a bare line (`screens/desktop_widgets_screen.dart:169`)
- Empty lunation result is a bare 'none' message (`screens/lunations_view_screen.dart:354`)
- Bare spinner while notifications load (`screens/notifications_screen.dart:343`)
- Bare spinner while alerts are scanned (`screens/pattern_search_screen.dart:1484`)
- Sticker preview shows a bare spinner (`screens/sticker_studio_screen.dart:398`)
- Year ephemeris loading is a bare spinner (`screens/year_ephemeris_screen.dart:420`)
- Bare spinner while a sticker renders (`widgets/astro_sticker_sheet.dart:468`)
- Dasha loading is a bare spinner (`widgets/chart/chart_analysis_panel.dart:312`)
- Drag errors are only debug-printed (`winding_controller.dart:415`)
