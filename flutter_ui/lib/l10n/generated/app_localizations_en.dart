// ignore: unused_import
import 'package:intl/intl.dart' as intl;
import 'app_localizations.dart';

// ignore_for_file: type=lint

/// The translations for English (`en`).
class AppLocalizationsEn extends AppLocalizations {
  AppLocalizationsEn([String locale = 'en']) : super(locale);

  @override
  String get appTitle => 'PARABOLA';

  @override
  String get appBrandHeader => 'PARABOLA CASES';

  @override
  String get navDashboard => 'Dashboard';

  @override
  String get navCases => 'Cases';

  @override
  String get navCurrentSky => 'Current Sky';

  @override
  String get navKnowledgebase => 'Knowledgebase';

  @override
  String get navObservatory => 'Observatory';

  @override
  String get navTools => 'Explore & Tools';

  @override
  String get navHereAndNow => 'Here & Now';

  @override
  String get navSettings => 'Settings';

  @override
  String get actionSave => 'Save';

  @override
  String get actionCancel => 'Cancel';

  @override
  String get actionClose => 'Close';

  @override
  String get actionDone => 'Done';

  @override
  String get actionEdit => 'Edit';

  @override
  String get actionDelete => 'Delete';

  @override
  String get actionRetry => 'Retry';

  @override
  String get actionShowAll => 'Show All';

  @override
  String get actionClear => 'Clear';

  @override
  String get actionBack => 'Back';

  @override
  String get actionConfirm => 'Confirm';

  @override
  String get actionOpen => 'Open';

  @override
  String get actionPinToDashboard => 'Pin to Dashboard';

  @override
  String get actionPinnedToDashboard => 'Pinned to Dashboard';

  @override
  String get actionUnpinFromDashboard => 'Unpin from Dashboard';

  @override
  String get actionOpenInObservatory => 'OPEN IN OBSERVATORY';

  @override
  String get dashSearchTooltip => 'Search All Tools & Knowledgebase';

  @override
  String get dashNotificationsTooltip => 'Alerts & Client Check-Ins';

  @override
  String get dashLockVaultTooltip => 'Lock Encrypted Vault';

  @override
  String get dashPinnedSectionTitle => 'Pinned Observatory Tools';

  @override
  String get dashPinnedEmptyHint =>
      'Search any Jyotish, Hellenistic, or research tool to pin it here.';

  @override
  String get dashEmptyCasesTitle => 'No Cases in Vault Yet';

  @override
  String get dashEmptyCasesSubtitle =>
      'Create a natal, event, relationship, or investigation case to begin.';

  @override
  String get dashNewCaseButton => 'New Case';

  @override
  String get dashMassImportButton => 'Mass Import Charts';

  @override
  String get dashLiveSkyBannerTitle => 'Current Sky';

  @override
  String get dashOpenLiveSkyButton => 'Open Live Chart';

  @override
  String get dashRecentCasesTitle => 'Recent Cases';

  @override
  String get dashToolsObservatoryTitle => 'PARABOLA Observatory';

  @override
  String get dashToolsObservatorySubtitle =>
      'All Jyotish, Jaimini, Hellenistic, Medieval & Temporal engines';

  @override
  String get dashToolsChartDefaults => 'Default Chart Settings';

  @override
  String get dashToolsAppearance => 'Appearance & Accessibility';

  @override
  String get dashToolsWidgets => 'Home & Desktop Widgets';

  @override
  String get dashToolsBackup => 'Backup & LAN Sync';

  @override
  String get dashToolsProfile => 'Investigator Profile';

  @override
  String get profileWelcomeTitle => 'Welcome to PARABOLA';

  @override
  String get profileSheetTitle => 'Investigator Profile';

  @override
  String get profileWelcomeSubtitle =>
      'Set up your Investigator Profile, personal natal case & default chart calibration.';

  @override
  String get welcomeSkip => 'Skip';

  @override
  String get welcomeNext => 'Continue';

  @override
  String get welcomeBegin => 'Begin my journey';

  @override
  String get welcomePage1Title => 'Your sky, the moment you arrived';

  @override
  String get welcomePage1Body =>
      'A birth chart is a portrait of the sky from your exact time and place. It is not a verdict. It is a map of tendencies, gifts, tensions, and timing — a language for the weather inside you.';

  @override
  String get welcomePage2Title => 'One circle, many meanings';

  @override
  String get welcomePage2Body =>
      'The zodiac is a 360° stage divided into twelve signs: twelve styles of energy. Twelve houses mark the arenas of life — identity, money, home, love, work, and more. Planets are the actors. Aspects are the conversations between them.';

  @override
  String get welcomePage3Title => 'Meet the characters';

  @override
  String get welcomePage3Body =>
      'The Sun is your core purpose. The Moon is your inner weather. Mercury speaks, Venus attracts, Mars acts. Jupiter expands, Saturn teaches limits. Outer planets mark generational tides.';

  @override
  String get welcomePage4Title => 'The sky never stops moving';

  @override
  String get welcomePage4Body =>
      'Transits compare today\'s sky to your birth chart. Progressions show how you unfold. Returns mark new chapters. Elections help you choose a moment for an important act. A chart is a clock, not a cage.';

  @override
  String get welcomePage5Title => 'Many traditions, one sky';

  @override
  String get welcomePage5Body =>
      'PARABOLA holds Hellenistic, Medieval, Vedic, modern, and experimental lenses side by side. You choose the tradition; the app never forces one. Every reading shows its source and its assumptions.';

  @override
  String get welcomePage6Title => 'Private by design';

  @override
  String get welcomePage6Body =>
      'Everything runs on your device. No account, no tracking, no cloud dependency. Your charts, notes, and research stay in your vault — and the code is free and open source.';

  @override
  String get profileManageSubtitle =>
      'Manage your linked natal case, focus tradition, languages & default chart setup.';

  @override
  String get profileNameLabel => 'Your Name / Investigator Label *';

  @override
  String get profileHandleLabel => 'Handle (optional)';

  @override
  String get profilePronounsLabel => 'Pronouns';

  @override
  String get profileTraditionSection => 'Primary Practice / Focus Tradition';

  @override
  String get profileBioLabel => 'Research Notes / Bio (optional)';

  @override
  String get profileLanguageSection => 'Language Preferences';

  @override
  String get profilePrimaryLanguageLabel => 'Default Language';

  @override
  String get profileSecondaryLanguageLabel =>
      'Second Quick-Toggle Language (optional)';

  @override
  String get profileSecondaryNone => 'None (Single Language)';

  @override
  String get profileQuickToggleHint =>
      'When two languages are set, a compact switch appears in the top bar for instant flipping.';

  @override
  String profileDualToggleTooltip(String lang) {
    return 'Switch UI & Knowledgebase language ($lang)';
  }

  @override
  String get profileNatalCaseSection => 'Personal Natal Case';

  @override
  String get profileCaseCreateNew => 'Create My Natal Case';

  @override
  String get profileCaseLinkExisting => 'Link Existing Case';

  @override
  String get profileCaseProfileOnly => 'Profile Only (Add Chart Later)';

  @override
  String get caseNewTitle => 'NEW CASE';

  @override
  String get caseEditTitle => 'EDIT CASE';

  @override
  String get chartEditScreenTitle => 'EDIT CHART';

  @override
  String chartAddToCaseTitle(String caseTitle) {
    return 'ADD CHART TO $caseTitle';
  }

  @override
  String get chartEditDataHeading => 'EDIT CHART DATA';

  @override
  String get chartSaveChangesButton => 'SAVE CHART CHANGES';

  @override
  String get chartEnterBirthDataHeading => 'ENTER BIRTH DATA';

  @override
  String get chartEnterEventDataHeading => 'ENTER EVENT DATA';

  @override
  String get chartEditTooltip => 'Edit Chart Data';

  @override
  String get chartLabelField => 'Name / Chart Label *';

  @override
  String get chartDateTimeField => 'Date & Time';

  @override
  String get chartLocationField => 'Location (City, Region)';

  @override
  String get chartHouseSystemLabel => 'House System';

  @override
  String get chartZodiacModeLabel => 'Zodiac Mode';

  @override
  String get chartTropicalLabel => 'Tropical';

  @override
  String get chartSiderealLabel => 'Sidereal';

  @override
  String get caseWorkspaceChartsTab => 'Charts';

  @override
  String get caseWorkspaceNotesTab => 'Notes';

  @override
  String get caseWorkspaceMetaTab => 'Case Info';

  @override
  String get caseAddChartButton => 'Add Chart';

  @override
  String get caseEditMetadataButton => 'Edit Case Metadata';

  @override
  String get chartStatusWinding => 'WINDING';

  @override
  String get chartStatusWound => 'WOUND';

  @override
  String get chartStatusNatal => 'NATAL';

  @override
  String get chartRevertToStart => 'REVERT TO START';

  @override
  String get chartRevertCompact => 'Revert';

  @override
  String chartRevertTooltip(String utc) {
    return 'Revert to starting time ($utc)';
  }

  @override
  String get chartNowButton => 'NOW';

  @override
  String get chartAddOuterRingButton => '+ OUTER RING';

  @override
  String get chartSaveTabButton => '+ SAVE TAB';

  @override
  String get chartNewTabButton => '+ NEW TAB';

  @override
  String get chartZoomInTooltip => 'Zoom in';

  @override
  String get chartZoomOutTooltip => 'Zoom out';

  @override
  String get chartShrinkTooltip => 'Shrink chart frame';

  @override
  String get chartExpandTooltip => 'Expand chart frame';

  @override
  String get chartSettingsTitle => 'Chart Settings';

  @override
  String get chartOverlaysHeading => 'Research Overlays (wheel & square)';

  @override
  String get chartOverlaysTraditionalHint =>
      'Traditional overlays require the Hellenistic or Medieval Tradition Lens.';

  @override
  String get inspectorMasterCrownBadge => 'Master of the Nativity';

  @override
  String get inspectorMasterWhatIsButton => 'What is Master of the Nativity?';

  @override
  String get inspectorMasterBreakdownButton => 'Full Breakdown';

  @override
  String inspectorMasterCrownTooltip(String verdict) {
    return 'Master of the Nativity: $verdict';
  }

  @override
  String get inspectorBodyFactsTitle => 'Astronomy & Celestial Mechanics';

  @override
  String get inspectorAspectsHeading => 'Aspects';

  @override
  String get inspectorDignityHeading => 'Essential Dignity';

  @override
  String get inspectorObservatoryJumps => 'Observatory Tools';

  @override
  String get kbScreenTitle => 'Knowledgebase & Traditions';

  @override
  String get kbTabScienceTraditions => 'Science & Traditions';

  @override
  String get kbTabClassicalLibrary => 'Classical Library';

  @override
  String get kbSearchHint =>
      'Search Age 29, Profection, Firdaria, Saturn Return, Syzygy...';

  @override
  String get kbAllLensesActive => 'Tradition Lenses: All Active';

  @override
  String kbSomeLensesActive(int count) {
    return 'Tradition Lenses: $count Active';
  }

  @override
  String get kbLensesButton => 'Lenses';

  @override
  String get kbContributeButton => 'Contribute';

  @override
  String get kbTraditionLensesTitle => 'Tradition Lenses';

  @override
  String get kbTraditionLensesSubtitle =>
      'Toggle which astrological & astronomical traditions surface in Knowledgebase articles, tooltips, and terminology notes. Turn on all lenses to view everything together.';

  @override
  String get kbActivateAllLensesTitle => 'Activate Every Tradition Lens';

  @override
  String get kbActivateAllLensesSubtitle =>
      'Displays all facts & terms across astronomy, ancient, Eastern, and modern systems';

  @override
  String get kbIndividualLensesHeader => 'Individual Tradition Lenses';

  @override
  String get kbSectionAstronomy => 'ASTRONOMICAL MECHANICS';

  @override
  String get kbSectionSymbolicImage => 'SYMBOLIC IMAGE & ECLIPTIC SPAN';

  @override
  String get kbSectionAstrologyContext => 'COORDINATE & HISTORICAL CONTEXT';

  @override
  String get kbSectionSabianSynthesis => 'ASTROLOGICAL SYNTHESIS & POLARITY';

  @override
  String get kbSectionObsNotes => 'OBSERVATION & SOFTWARE NOTES';

  @override
  String get kbSectionClarifyingTerms => 'CLARIFYING THE TERMS';

  @override
  String get kbSectionInDepth => 'IN DEPTH';

  @override
  String kbSectionFactoids(int visible, int total) {
    return 'TRADITION FACTOIDS & TERMS ($visible/$total)';
  }

  @override
  String get kbAddFactoidButton => 'Add Factoid';

  @override
  String get kbFactsTelemetryHeading =>
      'NASA / IAU TELEMETRY & PHYSICAL METRICS';

  @override
  String get kbFactsSignHeading =>
      'ZODIAC SIGN DIGNITIES, TRIPLICITIES & SECTOR';

  @override
  String get kbFactsHouseHeading =>
      'HOUSE / BHĀVA DIURNAL GEOMETRY, JOYS & KĀRAKAS';

  @override
  String get kbFactsNakshatraHeading =>
      'NAKSHATRA SPAN, YOGATĀRĀ, VIMSHOTTARI LORD & PADAS';

  @override
  String get kbFactsDecanHeading =>
      'CHALDEAN FACE & DREKKANA (D-3) COORDINATES';

  @override
  String get kbFactsYearHeading => 'PROFECTION, FIRDARIA & ORBITAL TELEMETRY';

  @override
  String get kbFactsSabianHeading => 'SABIAN DEGREE COORDINATES & STRUCTURE';

  @override
  String get obsTitle => 'PARABOLA Observatory';

  @override
  String get obsExposureStandard => 'Standard';

  @override
  String get obsExposureAdvanced => 'Advanced';

  @override
  String get obsExposureResearch => 'Research';

  @override
  String get obsFilterAll => 'All';

  @override
  String get obsFilterSidereal => 'Sidereal';

  @override
  String get obsFilterTropical => 'Tropical';

  @override
  String get obsRunQueryButton => 'Run Query';

  @override
  String obsSaveQueryButton(int count) {
    return 'Save ($count)';
  }

  @override
  String get obsExportCsvButton => 'Export CSV';

  @override
  String get obsDocsButton => 'Docs';

  @override
  String get searchModalHint =>
      'Search Jyotish, Hellenistic, Dasha, Nadiamsa, KB articles...';

  @override
  String get searchNoHitsTitle => 'No matching tools or articles';

  @override
  String get searchNoHitsSubtitle =>
      'Try searching for Navamsha, Shadbala, Almuten, Muhurta, Profection, or Nadiamsa.';

  @override
  String get vargaAccordionTitle => 'Vedic Vargas (D1–D150)';

  @override
  String get vargaAccordionSubtitle =>
      'Browse all 22 divisional harmonics, expand live previews & conventions, settle or save.';

  @override
  String get vargaSearchHint => 'Search D1–D150, Rashi, Navamsha, Nadiamsa...';

  @override
  String get vargaFilterAll => 'All';

  @override
  String get vargaFilterShodasha => 'Shodashavarga';

  @override
  String get vargaFilterHigher => 'Sub & Research';

  @override
  String vargaSettleAction(String code) {
    return 'Settle $code';
  }

  @override
  String get vargaSaveChartAction => 'Save Chart';

  @override
  String get chartContextVaultBtn => 'Vault Chart';

  @override
  String get chartContextLiveSkyBtn => 'Live Sky Now';

  @override
  String get chartContextCustomBtn => 'Date / City';

  @override
  String get chartContextOpenMainBtn => 'Open in Main Chart';

  @override
  String get vargaOpenMainChartBtn => 'Open as Main Graphical Chart';

  @override
  String get vargaSensitivityHeading =>
      'Birth-Time Sensitivity (±Δt Rectification)';

  @override
  String get asteroidsOverlayHeading => 'NASA 300-Asteroid Overlay';

  @override
  String get asteroidsShowOnChart => 'Show Asteroids on Chart';

  @override
  String get casePickerHeading => 'Select a Case Workspace';

  @override
  String get casePickerCreateNew => 'Create New Case';

  @override
  String get casePickerSubtitle =>
      'Choose an existing investigative case from the Vault or start a new one.';

  @override
  String get casePickerEmptyHint =>
      'No saved Vault cases yet. Tap \"Create New Case\" to add your first chart or investigation.';

  @override
  String get vargaDivisionHeading => 'VEDIC VARGA DIVISION (D1–D150)';

  @override
  String get vargaAll22AccordionBtn => 'All 22 Vargas Accordion…';

  @override
  String get vargaAll22CardTitle => 'All 22 Vedic Vargas (D1–D150)';

  @override
  String get vargaConventionsTitle =>
      'Varga Lineage Conventions (7 Classical Traditions)';

  @override
  String get vargaConventionsSubtitle =>
      'Configure D2, D3, D24, D30, D60, D108 & D150 rules';

  @override
  String get vargaUnequalD150Label =>
      'Use Unequal Shodashavarga D-150 Boundaries';

  @override
  String get asteroidsEphemSubtitle =>
      'NAIF DE440 + AST300 Chebyshev ephemeris';

  @override
  String get chartMenuAsteroidsShow => 'Show NASA Asteroids (300)';

  @override
  String get chartMenuAsteroidsHide => 'Hide NASA Asteroids on Chart';

  @override
  String get obsOpenFullDashaBtn => 'Open Full Dasha Hierarchy';

  @override
  String get obsOpenFullZrBtn => 'Open Full Zodiacal Releasing';

  @override
  String get zrSaveToCaseLabel => 'SAVE TO CASE';

  @override
  String get zrCurrentButtonLabel => 'CURRENT';

  @override
  String get navBackToDashboard => 'Dashboard';
}
