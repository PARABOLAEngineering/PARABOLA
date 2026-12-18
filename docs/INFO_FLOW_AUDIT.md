# Information-flow audit (F9), December 2026

**What this is.** Gemini audited PARABOLA against [PRIMAL_COMPUTING.md](PRIMAL_COMPUTING.md), especially *Information flows to you* and criterion F9. It worked as a swarm of three personas it designed itself. It read the canon and a digest of the main screens' UI code, covering search fields, hints, labels, taps, navigation and sheets, each with file:line. It did not run the app.

**Checked by Claude against the code.** Every file:line below exists.

- **Confirmed:**
  - Finding 1: the home search field always says "Search cases".
  - Finding 2: the chart view has no suggestion spot.
  - Finding 8: the query builder's subtitle never changes.
- **Not a finding:** 3. The sky loading state is a 2-px skeleton bar, not a bare spinner.
- **Corrected:**
  - 7. The sky is computed offline, so "check your connection" would be untrue. Say why the actual sky isn't shown for that chart (for example, no birth time or place) and offer the fix.
  - Chart view, finding 2: the canon allows one suggestion that changes when what's in view changes, not a line that cycles on a timer.
  - Case workspace: the cited anchor, 902, is the *Edit details* button. A better spot is the case header's search or subtitle line.

## Personas (3 lines)
**Jax (Discovery):** Expert in algorithmic discovery feeds and reducing friction in short-video search-bar injections.
**Dr. Aris (IA):** Researcher in information scent and progressive disclosure, focusing on navigational predictability.
**Sam (A11y):** Accessibility lead specializing in VoiceOver/TalkBack focus management and semantic signaling of dynamic content.

## Verdict
PARABOLA provides a high-density utility but fails the "Information flows to you" mandate; it currently requires users to dive into menus (`screens/chart_view_screen.dart:3012`) rather than receiving suggestions. The search fields are static filters (`screens/dashboard_screen.dart:3471`) rather than reactive discovery anchors. The app is close to the "Intense Focus" mood but lacks the "Wonder" of automated, contextual curiosity.

## Findings
| # | Severity | Criterion | Where | What the person experiences | Smallest fix |
| :-- | :-- | :-- | :-- | :-- | :-- |
| 1 | **Breaks** | F9 | screens/dashboard_screen.dart:3471 | Static search field with a generic "Search cases" hint regardless of time or profile state. | Inject dynamic hints like "Who else has the Moon here?" into the `TextField` decoration. |
| 2 | **Breaks** | F9 | screens/chart_view_screen.dart:2929 | No search or suggestion anchor in the primary chart view; user must know to open "Techniques". | Add a subtle hint line under the `resolveChartTitle` in the AppBar that cycles relevant questions. |
| 3 | **Weakens** | W6 | screens/dashboard_screen.dart:3073 | "Static placeholder: an indeterminate" bare spinner/spinner-like state during sky load. | Replace with a themed "Sky is loading" message or a "Wonder"-aligned astronomical graphic. |
| 4 | **Weakens** | F1 | screens/dashboard_screen.dart:1192 | Fallback to "This Case" if label/title is missing, losing the "Whose chart" context. | Enforce a "Name/Moment Unknown" label that preserves the "People are people" (W4) requirement. |
| 5 | **Weakens** | F6 | screens/dashboard_screen.dart:1840 | Bottom navigation `onTap` index switching requires precise taps with no alternative gesture mentioned. | Ensure `Semantics` on `BottomNavigationBarItem` clearly labels the destination for screen readers. |
| 6 | **Polish** | F3 | screens/case_workspace_screen.dart:1623 | Chart list items have labels but lack a direct "view in wheel" scent until tapped. | Add a "View Wheel" icon/hint to the `ConstrainedBox` label to clarify the path. |
| 7 | **Polish** | W1 | screens/chart_view_screen.dart:1051 | "Actual sky unavailable" is a bare text error, breaking the "Wonder" mood. | Use warmer language: "The stars are hidden for a moment; check your connection." |
| 8 | **Polish** | F9 | screens/advanced_analysis_hub_screen.dart:1115 | Query builder has a static subtitle; it doesn't suggest a query based on the active chart. | Change subtitle to "Try: 'When is the next Lunar Ingress?'" based on the `_jdUt` in view. |

## The suggestion spot, screen by screen
| Screen | Anchor (file:line) | Example Suggestion | One-tap Action |
| :-- | :-- | :-- | :-- |
| **Dashboard** | screens/dashboard_screen.dart:3471 | "Who was born on this day?" | `/pattern_search` |
| **Chart View** | screens/chart_view_screen.dart:2929 | "When is your Saturn Return?" | `/progressions` |
| **Case Workspace** | screens/case_workspace_screen.dart:902 | "Compare with the current sky?" | `/chart_view` (transit overlay) |
| **Timeline** | screens/time_scrubber_screen.dart:315 | "Any Eclipses in this window?" | `tl.loadFullEphemeris` |
| **Planetarium** | screens/planetarium_screen.dart:729 | "Where is Jupiter right now?" | `_selectedHit` (camera fly-to) |
| **Progressions** | screens/progressions_screen.dart:310 | "View these transits on the wheel?" | `/chart_view` |
| **Pattern Search** | screens/pattern_search_screen.dart:468 | "Watch for this Great Conjunct?" | `_saveCurrentAsWatch` |
| **Observatory Hub** | screens/advanced_analysis_hub_screen.dart:637 | "Check Navamsha (D9) dignities?" | `_selectSection('varga_d9')` |
| **Knowledge Base** | screens/knowledgebase_screen.dart:51 | "What is a 'Cazimi'?" | `showKnowledgebaseArticleSheet` |
| **Circles** | screens/circles_screen.dart:436 | "Who is your best match?" | `_openRelationship` |

## Rules the implementation must keep
*   **Contextual Scent:** Suggestions must be derived from the specific chart or JD in `_DashboardScreenState` or `_ChartViewScreenState` (F9).
*   **Crossfade Transitions:** Text changes in search hints must use a crossfade to avoid "motion that competes with the chart" (Primal Computing: Information flows).
*   **Zero-Badge Policy:** No badges or "new" pips; the suggestion is the single best next step, never an interruptive notification (F7).
*   **Semantic Parity:** Dynamic hints must be updated in the `Semantics` label of the search field so screen readers "reach it in the same place" (F9).
*   **Persistence on Return:** If a user follows a suggestion to a new route, `Navigator.pop` must restore the previous search hint state (F2).
