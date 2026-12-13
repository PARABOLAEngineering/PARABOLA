# Spanish translation audit

Date: 2026-12-09. Branch: `integrate/deepseek-3`.
Scope: `flutter_ui/lib/l10n/app_es.arb`, `flutter_ui/assets/l10n/kb_es.json` (the Dart `KbLocalizer` reads it, and the Rust crate also reads it through `include_str!` in `crates/parabola-store/src/knowledge_i18n.rs`), the hard-coded strings in `flutter_ui/lib`, and how the locale is wired up.

## Short answer

The two translation files themselves are in good shape: every ARB key is translated and every hand-written KB article is translated. **The app is not fully translated, though.** About 2,400 user-visible English string literals in `flutter_ui/lib` bypass localization. Only 39 of 172 Dart files use `AppLocalizations` at all, and 66 of the 202 ARB keys are never referenced (Save, Cancel, Close, Delete and most dashboard and chart labels are defined and translated but never used). A Spanish user sees Spanish navigation, onboarding, profile, the KB shell and the KB articles. Most screens, dialogs, snackbars, tooltips and screen-reader labels are still English, and so are planet, sign and aspect names coming from the core. A claim of "full Spanish translation" would not be honest today.

## 1. ARB coverage (`app_en.arb` vs `app_es.arb`)

| Check | Before | After |
|---|---|---|
| Keys in en | 202 | 202 |
| Keys missing from es | 0 | 0 |
| Extra keys in es | 0 | 0 |
| es value identical to en | 5, all legitimate: `appTitle` PARABOLA, `chartTropicalLabel`/`obsFilterTropical` "Tropical" (the same word in Spanish), `chartStatusNatal` NATAL, `vargaFilterShodasha` "Shodashavarga" (Sanskrit term) | 5, same list |
| Placeholder-name mismatches | 0 | 0 |
| Plural/select defects | 1: `kbSomeLensesActive` gave "1 activas" | 0: now an ICU plural (`one` → "1 activa") |
| Keys defined but never used in `lib/` | 66 of 202 (33%) | 66 (code change, out of scope) |

There are no crash-class ICU problems. All 9 placeholder messages (`{lang}`, `{caseTitle}`, `{utc}`, `{verdict}`, `{count}`, `{visible}/{total}`, `{code}`) carry the same placeholders in both languages.

## 2. Quality review

**Sample size:** I read all 202 ARB values against the English, read 40 randomly sampled KB fields (subtitles, preparation notes, house and sign names, disambiguations), and ran a regex review of every occurrence of each glossary term in `kb_es.json`. That came to about 1,000 hits, with context, for decanato/faz/términos/parte/revolución/Medio Cielo and the rest. In total, well over 150 strings were checked.

**Register:** the files use **tú** throughout. In the KB, the imperatives are Activa ×51, Haz ×12, Usa ×5, Compara ×4, Abre ×3 and so on, with zero *usted* imperatives (Abra/Seleccione/Pulse/Haga). The ARB matches: Busca, Crea, Elige, Configura, Toca. The register stays **neutral international Spanish with tú**. I replaced Spain-only phrasing ("Introducir datos", "Prueba a buscar") and kept forms understood everywhere ("Respaldo", "Haz clic").

### Glossary (the arb and kb_es.json now follow this)

| English | Spanish | Note |
|---|---|---|
| Ascendant | Ascendente | Lowercase only as an adjective (nodo ascendente, signo ascendente) |
| Midheaven (MC) | Medio Cielo (MC) | 17 lowercase "medio cielo" normalised |
| IC | Fondo del Cielo (FC/IC) | |
| house / sign | casa / signo | |
| aspect | aspecto | conjunción, oposición, trígono, cuadratura, sextil, quincuncio |
| transit | tránsito | |
| retrograde / station / stationary | retrógrado / estación / estacionario | |
| lot / part | **parte** (Parte de la Fortuna, Parte del Espíritu) | "Parte de (la) Fortuna" is the standard form in Spanish-language software and modern texts, and it avoids the "luck" reading of *suerte*, which the KB also uses in that literal sense. 17 Suerte/Lote occurrences converted |
| sect | secta | |
| decan | **decanato** | "decano" means a university dean in everyday Spanish. 163 decano(s) converted |
| face | **faz** (pl. faces) | 38 "cara(s)" converted. Literal "cara" (body part, "dos caras") kept |
| bounds / terms | **términos** | "límites" is kept only for *Fuera de Límites* (out of bounds, declination) and generic boundaries |
| triplicity | triplicidad | |
| domicile / exaltation | domicilio / exaltación | |
| detriment | **detrimento** | Already used 51 times. "exilio" appears only in its literal sense |
| fall | caída | |
| synastry | sinastría | |
| progressions | progresiones | |
| solar return | **revolución solar** | Traditional term (*revolutio*). The KB title keeps "Revolución Solar / Retorno Solar" so search still finds both |
| planetary return (Saturn, Jupiter…) | retorno (Retorno de Saturno) | Established usage |
| lunation | lunación | |
| profection | profección | |
| zodiacal releasing | Liberación Zodiacal | |
| Master of the Nativity | Señor de la Natividad | The Greek *kurios* is glossed as "señor" in the KB |
| time lord | señor del tiempo | |
| electional astrology | astrología electiva | Bare "elecciones" can be read as political elections |

### Issues found

| Issue | Where | Count | Status |
|---|---|---|---|
| English left in the Spanish KB: nakshatra title and subtitle ("Lord: Moon (10y) • Deity: Vishnu…") | Shatabhisha, Shravana, Swati | 3 articles | fixed |
| English ambiguity headings in expansions ("Use in timing", "Basis of selection", "quartile", "Face", "zodiacal releasing"…) | 14 articles | 23 terms | fixed (Sanskrit headings such as Rohini or Ashtakavarga stay as they are) |
| English descriptors in author labels ("Vedic (…)", "Modern esoteric (…)", "Vedic electional manuals", "and" → "y") | nakshatra expansions | 16 | fixed (book titles stay in English) |
| Inconsistent decan subtitle: "Face caldea" / "Faz Caldea" / "D-3 Triplicidad" | decans | 13 | fixed → "Faz caldea: X • Triplicidad D-3: Y" |
| Wrong plural "las faz" | decan expansions | 11 | fixed → "las faces" |
| Year abbreviations mixed: "(7a)", "(19 a)", "(18y)" | nakshatra subtitles | 19 | fixed → "(7 a.)" |
| "Cuadrada Védica" vs "Cuadrado Védico" | sign prep notes | 2 | fixed |
| Aditi epithet "Madre de Límites Ilimitados" (redundant, and it clashed with the other wording) | Punarvasu | 2 | fixed |
| Gendered "Bienvenido" | `profileWelcomeTitle` | 1 | fixed → "Te damos la bienvenida a PARABOLA" |
| Anglicism "arenas de la vida"; "el código es libre y de código abierto" | onboarding | 2 | fixed |
| "Desfijar", "fronteras" (varga boundaries), "Cielo en vivo" (dropped "Now"), "asteroides NASA" without "de la" | ARB | 6 | fixed |
| Button/tab length blow-ups (es over 1.35× en and over 12 chars) | ARB | 14 flagged | 5 shortened ("GUARDAR CAMBIOS", "Consultar", "Importación masiva", "Datos del caso", "DATOS DE NACIMIENTO"). The rest fit or have no shorter natural form. "Herramientas", "+ GUARDAR PESTAÑA" and similar still need a visual check at 200% text size |
| Title Case in KB titles ("Fase Gibosa Creciente", "Retorno Nodal Lunar"). Spanish uses sentence case | KB titles | ~150 | **remains**: cosmetic, and a large edit |
| Preparation notes name UI controls in Spanish ("Activa Estilo del anillo zodiacal -> 36 decanatos en Valores predeterminados…") while the controls themselves are still hard-coded English | ~60 notes | | **remains**: resolves itself once those screens are localized |
| Code identifiers in prose (`swe_pheno_ut`) | 3 notes | | remains (same in English) |

## 3. Knowledge-base coverage

| KB content | English total | Spanish before | Spanish after |
|---|---|---|---|
| Hand-written articles (`ARTICLES` in knowledge.rs) | 93 | 84 | **93** (added Ophiuchus and all 8 Chara Karaka articles) |
| Generated zodiac articles: signs 12, houses 12, decans 36, nakshatras 27 | 87 | 87 (3 nakshatras partly English) | 87 |
| Expansions (disambiguation, in-depth, ambiguities) | 136 | 136 (39 English fragments) | 136 |
| Categories | 15 | 15 | 15 |
| Tradition lenses | 9 (incl. hidden Human Design) | 8 | **9** |
| Years of Life articles (`kb://years/age-N`, 0–120) | 121 | **0** | 0 |
| Sabian symbol articles (360°) | 360 | **0** | 0 |
| Hidden Human Design articles | ~7 | 0 | 0 |
| Built-in tradition factoids (`bf(...)`) | 31 | 0: the pack format has no field for them | 0 |
| **Built-in articles overall** | **661** | **171 (26%)** | **180 (27%)** |
| Hand-written and zodiac articles only | 180 | 171 (95%) | **180 (100%)** |

**Missing categories:** *Years of Life* and *Sabian Symbols*, which are both generated in Rust from English templates, plus factoids and Human Design. `kb_es.json` already contains `zodiac.templates` (Spanish title patterns for decan, year and Sabian articles) and `zodiac.planets` (17 names), but **nothing reads them**: neither `KbLocalizer` nor `knowledge_i18n.rs`. Wiring the templates in would translate 481 titles and subtitles at once (bodies would still be English).

The Rust test `every_language_pack_translates_the_same_articles` uses Hindi as its reference. Spanish is now a superset of Hindi, so the test still holds. The other 13 packs still lack the 9 articles added here.

## 4. Hard-coded English in `flutter_ui/lib`

Method: a regex scan (script below) of `Text('…')`, `tooltip:`, `labelText/hintText/helperText/errorText:`, `Semantics(label:)`/`semanticLabel:`, and `title:/subtitle:/message:/content:/label:` with string literals containing English words. Generated l10n code is excluded. These are rough counts. They undercount labels built by helper functions or interpolation, such as the sky calendar's spoken day labels.

- **About 2,420 literals** across **109 files**: Text 1,272; title/label/content args 768; tooltip 175; field labels/hints 152; Semantics labels 56.
- **Accessibility-specific:** 174 literal tooltips (read aloud by TalkBack and VoiceOver), at least 45 `Semantics(label: '…')` literals, 9 `semanticLabel` literals, and 131 `Semantics(` widgets in total, most of them composing English labels in code.
- Only **39 of 172** non-l10n Dart files reference `AppLocalizations`.

### Top 25 offenders

| # | File | Literals |
|---|---|---|
| 1 | screens/case_workspace_screen.dart | 152 |
| 2 | screens/dashboard_screen.dart | 150 |
| 3 | screens/backup_sync_screen.dart | 107 |
| 4 | screens/chart_view_screen.dart | 102 |
| 5 | screens/appearance_settings_screen.dart | 94 |
| 6 | screens/chart_defaults_screen.dart | 83 |
| 7 | theme.dart | 71 |
| 8 | screens/notifications_screen.dart | 64 |
| 9 | widgets/chart/chart_analysis_panel.dart | 64 |
| 10 | widgets/observatory/observatory_tropical_panels.dart | 62 |
| 11 | screens/time_scrubber_screen.dart | 56 |
| 12 | widgets/case/case_sheets_view.dart (case sheets / connected sources) | 53 |
| 13 | screens/pattern_search_screen.dart | 50 |
| 14 | widgets/workspace_browser_shell.dart | 49 |
| 15 | screens/widget_studio_screen.dart | 45 |
| 16 | widgets/kb/kb_library_and_editors.dart | 45 |
| 17 | widgets/ios_chrome.dart | 44 |
| 18 | screens/advanced_analysis_hub_screen.dart | 37 |
| 19 | widgets/cast_remote_sheet.dart | 37 |
| 20 | screens/mass_import_screen.dart | 34 |
| 21 | widgets/export_and_send_sheet.dart | 33 |
| 22 | widgets/astro_info_tooltip.dart | 32 |
| 23 | widgets/observatory/observatory_jyotish_panels.dart | 32 |
| 24 | screens/aphelion_console_screen.dart | 30 |
| 25 | screens/lan_sync_screen.dart | 28 |

### Newest features

Counts are scan hits, followed by a looser count of capitalised English literals in brackets.

| Feature | File | Count |
|---|---|---|
| Case sheets / connected sources | widgets/case/case_sheets_view.dart | 53 |
| Circles | screens/circles_screen.dart | 22 |
| Resource library | screens/resource_library_screen.dart + services/resource_library.dart | 21 + 13 |
| Document presenter | widgets/case/document_presenter.dart | 10 (9) |
| Sky calendar | screens/sky_calendar_screen.dart | 9 (19), plus English dates and "no events" in screen-reader day labels |
| Multi-wheel | screens/multi_wheel_workspace_screen.dart | 7 (21) |
| Asteroid catalog card | widgets/asteroid_catalog_card.dart | 5 (6) |
| Twilight card | widgets/chart/twilight_card.dart | 4 (6) |

None of these new features uses `AppLocalizations`.

### Plan (not done in this task)

1. **Wire up the 66 dead ARB keys first.** They are already translated in every language, so this is pure code: Save, Cancel, Close, Delete, Retry and Done in every dialog, plus dashboard tiles, chart toolbar tooltips and case tabs. It is the largest visible gain per hour.
2. **Screen-reader and tooltip strings everywhere**: the 174 tooltips, every `Semantics(label:)` and `semanticLabel`, and the 13 `SemanticsService.announce` calls. Blind users hear these on every screen, and they are short.
3. **Core astro vocabulary** (planet, sign, aspect and house names from Rust and `utils/astro_symbols.dart`): add ARB keys, or use the already-present `zodiac.planets` map. Every chart readout shows these.
4. **Most-used screens:** dashboard, chart view with inspector and analysis panel, case workspace with case sheets, create case, time scrubber.
5. **Newest features**, while they are small: sky calendar, circles, multi-wheel, resource library, document presenter, twilight and asteroid cards.
6. Settings screens (appearance, chart defaults, backup/LAN sync, notifications, widget studio), then the observatory panels and long-tail tools.
7. Wire `zodiac.templates` into `KbLocalizer` and `knowledge_i18n.rs` for the 481 year and Sabian titles, then decide whether the bodies are worth translating.

Add a CI check (an extension of `test/l10n_arb_parity_test.dart`) that fails on new `Text('…')`/`tooltip: '…'` literals in touched files, so the gap stops growing.

## 5. Locale plumbing

Working:
- Spanish can be selected: Investigator Profile → Default Language (or the second quick-toggle language) lists "Español". `AppThemeController.activeLocale` feeds `MaterialApp.locale`. `normalizeLanguageCode` maps `es`, `es_ES`, `es_419` and `spanish`. `KbLocalizer.ensureLoaded` loads `kb_es.json`.
- `GlobalMaterialLocalizations`, `GlobalWidgetsLocalizations` and `GlobalCupertinoLocalizations` are registered, so system widgets (date and time pickers, text-selection menus, back-button tooltips) are Spanish, and intl date symbols for `es` are loaded.
- `utils/civil_time.dart` formats dates with `Localizations.localeOf(context)`, so dates come out in Spanish wherever a `context` is passed.

Broken or missing:
- **Sky calendar** uses `DateFormat('EEEE d MMMM y')` and `DateFormat('MMMM y')` without a locale, and `Intl.defaultLocale` is never set. Day names, month names and the spoken day labels are always English, and those labels also say "no events".
- `civil_time.dart` falls back to the **device** locale, not the app locale, when no `context` is passed (4 call sites). On an English phone with Spanish selected in the app, those dates are English.
- `formatDateTimeForField` deliberately formats in English so the parser can read it back. The date entry field therefore shows "Dec 9, 2026" in the Spanish UI. The parser needs Spanish month names before this can change.
- Hand-rolled English month and day arrays: `widgets/moment_save_bar.dart`, `media/studio/studio_subjects.dart`, `utils/astro_symbols.dart` and the BCE branch in `civil_time.dart`.
- **Numbers:** `NumberFormat` is never used, and there are 227 `toStringAsFixed` calls, so the UI shows "29.53" while the Spanish KB text says "29,53". Degrees and coordinates are arguably fine with a point. Percentages, distances and durations in prose are not.
- iOS `Info.plist` has no `CFBundleLocalizations`, so iOS treats the app as English-only for system-provided strings. Android has no `localeConfig`, so the Android 13+ per-app language setting is not offered. Both are small config additions; I did not make them because they were out of scope for this task.

## What was fixed

- `app_es.arb`: 29 values changed (1 plural fix, 5 length reductions, and 23 wording, register, gender or terminology fixes). `flutter gen-l10n` was re-run. `app_localizations_es.dart` is the only generated file that changed.
- `kb_es.json`:
  - Translation gaps: 9 articles added; 1 lens added; 3 nakshatra titles and subtitles translated from English; 23 expansion terms and 16 author labels translated; the "solar return" disambiguation rewritten to match the glossary.
  - Glossary normalisation: 163 decano → decanato; 38 cara → faz; 17 suerte/lote → parte; 10 retorno solar → revolución solar; 5 términos/límites → términos; 17 medio cielo → Medio Cielo.
  - Consistency fixes: 13 decan subtitles unified; 11 "las faz" plurals fixed; 19 year abbreviations normalised; 4 other consistency fixes.
- Checks: `flutter analyze lib/l10n` shows no errors or warnings; the 4 infos are SDK deprecation notices in untouched files. These tests pass (21 tests): `l10n_arb_parity_test`, `kb_localizer_expansion_test`, `master_crown_edit_chart_and_i18n_test`, `varga_asteroids_observatory_test`. The pack invariants of the Rust i18n tests were checked by script (es ⊇ hi articles, every expansion slug present and non-empty, ambiguity list lengths equal). I did not run `cargo test`.

## Summary

- **Coverage before → after.**
  - ARB: 202/202 → 202/202, with 0 real untranslated strings and 1 → 0 plural bugs.
  - Hand-written and zodiac KB articles: 171/180 (95%) → 180/180 (100%).
  - All built-in KB articles: 171/661 (26%) → 180/661 (27%).
  - English fragments inside the Spanish KB: 42 → 0, excluding book titles and deliberate English glosses.
- **Biggest remaining gap:** UI code that bypasses localization. That is about 2,400 English literals, 66 translated ARB keys that nothing uses, English planet, sign and aspect names from the core, and English screen-reader labels.
- **Plan:** wire up the dead keys, then accessibility labels and tooltips, then core astro vocabulary, then the most-used screens and the new features, then the 481 generated year and Sabian titles using the templates the pack already ships. Add a CI guard against new hard-coded literals.

Scan script used for section 4: `/tmp/claude-1000/s/144876269600/scratchpad/hardcoded.py` (ad hoc, not committed).
