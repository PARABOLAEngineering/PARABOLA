import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:intl/intl.dart' as intl;

import 'app_localizations_ar.dart';
import 'app_localizations_bn.dart';
import 'app_localizations_el.dart';
import 'app_localizations_en.dart';
import 'app_localizations_es.dart';
import 'app_localizations_fr.dart';
import 'app_localizations_hi.dart';
import 'app_localizations_ja.dart';
import 'app_localizations_ko.dart';
import 'app_localizations_mr.dart';
import 'app_localizations_pt.dart';
import 'app_localizations_ru.dart';
import 'app_localizations_ta.dart';
import 'app_localizations_zh.dart';

// ignore_for_file: type=lint

/// Callers can lookup localized strings with an instance of AppLocalizations
/// returned by `AppLocalizations.of(context)`.
///
/// Applications need to include `AppLocalizations.delegate()` in their app's
/// `localizationDelegates` list, and the locales they support in the app's
/// `supportedLocales` list. For example:
///
/// ```dart
/// import 'generated/app_localizations.dart';
///
/// return MaterialApp(
///   localizationsDelegates: AppLocalizations.localizationsDelegates,
///   supportedLocales: AppLocalizations.supportedLocales,
///   home: MyApplicationHome(),
/// );
/// ```
///
/// ## Update pubspec.yaml
///
/// Please make sure to update your pubspec.yaml to include the following
/// packages:
///
/// ```yaml
/// dependencies:
///   # Internationalization support.
///   flutter_localizations:
///     sdk: flutter
///   intl: any # Use the pinned version from flutter_localizations
///
///   # Rest of dependencies
/// ```
///
/// ## iOS Applications
///
/// iOS applications define key application metadata, including supported
/// locales, in an Info.plist file that is built into the application bundle.
/// To configure the locales supported by your app, you’ll need to edit this
/// file.
///
/// First, open your project’s ios/Runner.xcworkspace Xcode workspace file.
/// Then, in the Project Navigator, open the Info.plist file under the Runner
/// project’s Runner folder.
///
/// Next, select the Information Property List item, select Add Item from the
/// Editor menu, then select Localizations from the pop-up menu.
///
/// Select and expand the newly-created Localizations item then, for each
/// locale your application supports, add a new item and select the locale
/// you wish to add from the pop-up menu in the Value field. This list should
/// be consistent with the languages listed in the AppLocalizations.supportedLocales
/// property.
abstract class AppLocalizations {
  AppLocalizations(String locale)
    : localeName = intl.Intl.canonicalizedLocale(locale.toString());

  final String localeName;

  static AppLocalizations? of(BuildContext context) {
    return Localizations.of<AppLocalizations>(context, AppLocalizations);
  }

  static const LocalizationsDelegate<AppLocalizations> delegate =
      _AppLocalizationsDelegate();

  /// A list of this localizations delegate along with the default localizations
  /// delegates.
  ///
  /// Returns a list of localizations delegates containing this delegate along with
  /// GlobalMaterialLocalizations.delegate, GlobalCupertinoLocalizations.delegate,
  /// and GlobalWidgetsLocalizations.delegate.
  ///
  /// Additional delegates can be added by appending to this list in
  /// MaterialApp. This list does not have to be used at all if a custom list
  /// of delegates is preferred or required.
  static const List<LocalizationsDelegate<dynamic>> localizationsDelegates =
      <LocalizationsDelegate<dynamic>>[
        delegate,
        GlobalMaterialLocalizations.delegate,
        GlobalCupertinoLocalizations.delegate,
        GlobalWidgetsLocalizations.delegate,
      ];

  /// A list of this localizations delegate's supported locales.
  static const List<Locale> supportedLocales = <Locale>[
    Locale('ar'),
    Locale('bn'),
    Locale('el'),
    Locale('en'),
    Locale('es'),
    Locale('fr'),
    Locale('hi'),
    Locale('ja'),
    Locale('ko'),
    Locale('mr'),
    Locale('pt'),
    Locale('pt', 'BR'),
    Locale('ru'),
    Locale('ta'),
    Locale('zh'),
    Locale.fromSubtags(languageCode: 'zh', scriptCode: 'Hans'),
    Locale.fromSubtags(languageCode: 'zh', scriptCode: 'Hant'),
  ];

  /// No description provided for @appTitle.
  ///
  /// In en, this message translates to:
  /// **'PARABOLA'**
  String get appTitle;

  /// No description provided for @appBrandHeader.
  ///
  /// In en, this message translates to:
  /// **'PARABOLA CASES'**
  String get appBrandHeader;

  /// No description provided for @navDashboard.
  ///
  /// In en, this message translates to:
  /// **'Dashboard'**
  String get navDashboard;

  /// No description provided for @navCases.
  ///
  /// In en, this message translates to:
  /// **'Cases'**
  String get navCases;

  /// No description provided for @navCurrentSky.
  ///
  /// In en, this message translates to:
  /// **'Current Sky'**
  String get navCurrentSky;

  /// No description provided for @navKnowledgebase.
  ///
  /// In en, this message translates to:
  /// **'Knowledgebase'**
  String get navKnowledgebase;

  /// No description provided for @navObservatory.
  ///
  /// In en, this message translates to:
  /// **'Observatory'**
  String get navObservatory;

  /// No description provided for @navTools.
  ///
  /// In en, this message translates to:
  /// **'Explore & Tools'**
  String get navTools;

  /// Title of the Here & Now tab: the live chart of this moment where you are.
  ///
  /// In en, this message translates to:
  /// **'Here & Now'**
  String get navHereAndNow;

  /// No description provided for @navSettings.
  ///
  /// In en, this message translates to:
  /// **'Settings'**
  String get navSettings;

  /// No description provided for @actionSave.
  ///
  /// In en, this message translates to:
  /// **'Save'**
  String get actionSave;

  /// No description provided for @actionCancel.
  ///
  /// In en, this message translates to:
  /// **'Cancel'**
  String get actionCancel;

  /// No description provided for @actionClose.
  ///
  /// In en, this message translates to:
  /// **'Close'**
  String get actionClose;

  /// No description provided for @actionDone.
  ///
  /// In en, this message translates to:
  /// **'Done'**
  String get actionDone;

  /// No description provided for @actionEdit.
  ///
  /// In en, this message translates to:
  /// **'Edit'**
  String get actionEdit;

  /// No description provided for @actionDelete.
  ///
  /// In en, this message translates to:
  /// **'Delete'**
  String get actionDelete;

  /// No description provided for @actionRetry.
  ///
  /// In en, this message translates to:
  /// **'Retry'**
  String get actionRetry;

  /// No description provided for @actionShowAll.
  ///
  /// In en, this message translates to:
  /// **'Show All'**
  String get actionShowAll;

  /// No description provided for @actionClear.
  ///
  /// In en, this message translates to:
  /// **'Clear'**
  String get actionClear;

  /// No description provided for @actionBack.
  ///
  /// In en, this message translates to:
  /// **'Back'**
  String get actionBack;

  /// No description provided for @actionConfirm.
  ///
  /// In en, this message translates to:
  /// **'Confirm'**
  String get actionConfirm;

  /// No description provided for @actionOpen.
  ///
  /// In en, this message translates to:
  /// **'Open'**
  String get actionOpen;

  /// No description provided for @actionPinToDashboard.
  ///
  /// In en, this message translates to:
  /// **'Pin to Dashboard'**
  String get actionPinToDashboard;

  /// No description provided for @actionPinnedToDashboard.
  ///
  /// In en, this message translates to:
  /// **'Pinned to Dashboard'**
  String get actionPinnedToDashboard;

  /// No description provided for @actionUnpinFromDashboard.
  ///
  /// In en, this message translates to:
  /// **'Unpin from Dashboard'**
  String get actionUnpinFromDashboard;

  /// No description provided for @actionOpenInObservatory.
  ///
  /// In en, this message translates to:
  /// **'OPEN IN OBSERVATORY'**
  String get actionOpenInObservatory;

  /// No description provided for @dashSearchTooltip.
  ///
  /// In en, this message translates to:
  /// **'Search All Tools & Knowledgebase'**
  String get dashSearchTooltip;

  /// No description provided for @dashNotificationsTooltip.
  ///
  /// In en, this message translates to:
  /// **'Alerts & Client Check-Ins'**
  String get dashNotificationsTooltip;

  /// No description provided for @dashLockVaultTooltip.
  ///
  /// In en, this message translates to:
  /// **'Lock Encrypted Vault'**
  String get dashLockVaultTooltip;

  /// No description provided for @dashPinnedSectionTitle.
  ///
  /// In en, this message translates to:
  /// **'Pinned Observatory Tools'**
  String get dashPinnedSectionTitle;

  /// No description provided for @dashPinnedEmptyHint.
  ///
  /// In en, this message translates to:
  /// **'Search any Jyotish, Hellenistic, or research tool to pin it here.'**
  String get dashPinnedEmptyHint;

  /// No description provided for @dashEmptyCasesTitle.
  ///
  /// In en, this message translates to:
  /// **'No Cases in Vault Yet'**
  String get dashEmptyCasesTitle;

  /// No description provided for @dashEmptyCasesSubtitle.
  ///
  /// In en, this message translates to:
  /// **'Create a natal, event, relationship, or investigation case to begin.'**
  String get dashEmptyCasesSubtitle;

  /// No description provided for @dashNewCaseButton.
  ///
  /// In en, this message translates to:
  /// **'New Case'**
  String get dashNewCaseButton;

  /// No description provided for @dashMassImportButton.
  ///
  /// In en, this message translates to:
  /// **'Mass Import Charts'**
  String get dashMassImportButton;

  /// No description provided for @dashLiveSkyBannerTitle.
  ///
  /// In en, this message translates to:
  /// **'Current Sky'**
  String get dashLiveSkyBannerTitle;

  /// No description provided for @dashOpenLiveSkyButton.
  ///
  /// In en, this message translates to:
  /// **'Open Live Chart'**
  String get dashOpenLiveSkyButton;

  /// No description provided for @dashRecentCasesTitle.
  ///
  /// In en, this message translates to:
  /// **'Recent Cases'**
  String get dashRecentCasesTitle;

  /// No description provided for @dashToolsObservatoryTitle.
  ///
  /// In en, this message translates to:
  /// **'PARABOLA Observatory'**
  String get dashToolsObservatoryTitle;

  /// No description provided for @dashToolsObservatorySubtitle.
  ///
  /// In en, this message translates to:
  /// **'All Jyotish, Jaimini, Hellenistic, Medieval & Temporal engines'**
  String get dashToolsObservatorySubtitle;

  /// No description provided for @dashToolsChartDefaults.
  ///
  /// In en, this message translates to:
  /// **'Default Chart Settings'**
  String get dashToolsChartDefaults;

  /// No description provided for @dashToolsAppearance.
  ///
  /// In en, this message translates to:
  /// **'Appearance & Accessibility'**
  String get dashToolsAppearance;

  /// No description provided for @dashToolsWidgets.
  ///
  /// In en, this message translates to:
  /// **'Home & Desktop Widgets'**
  String get dashToolsWidgets;

  /// No description provided for @dashToolsBackup.
  ///
  /// In en, this message translates to:
  /// **'Backup & LAN Sync'**
  String get dashToolsBackup;

  /// No description provided for @dashToolsProfile.
  ///
  /// In en, this message translates to:
  /// **'Investigator Profile'**
  String get dashToolsProfile;

  /// No description provided for @profileWelcomeTitle.
  ///
  /// In en, this message translates to:
  /// **'Welcome to PARABOLA'**
  String get profileWelcomeTitle;

  /// No description provided for @profileSheetTitle.
  ///
  /// In en, this message translates to:
  /// **'Investigator Profile'**
  String get profileSheetTitle;

  /// No description provided for @profileWelcomeSubtitle.
  ///
  /// In en, this message translates to:
  /// **'Set up your Investigator Profile, personal natal case & default chart calibration.'**
  String get profileWelcomeSubtitle;

  /// No description provided for @welcomeSkip.
  ///
  /// In en, this message translates to:
  /// **'Skip'**
  String get welcomeSkip;

  /// No description provided for @welcomeNext.
  ///
  /// In en, this message translates to:
  /// **'Continue'**
  String get welcomeNext;

  /// No description provided for @welcomeBegin.
  ///
  /// In en, this message translates to:
  /// **'Begin my journey'**
  String get welcomeBegin;

  /// No description provided for @welcomePage1Title.
  ///
  /// In en, this message translates to:
  /// **'Your sky, the moment you arrived'**
  String get welcomePage1Title;

  /// No description provided for @welcomePage1Body.
  ///
  /// In en, this message translates to:
  /// **'A birth chart is a portrait of the sky from your exact time and place. It is not a verdict. It is a map of tendencies, gifts, tensions, and timing — a language for the weather inside you.'**
  String get welcomePage1Body;

  /// No description provided for @welcomePage2Title.
  ///
  /// In en, this message translates to:
  /// **'One circle, many meanings'**
  String get welcomePage2Title;

  /// No description provided for @welcomePage2Body.
  ///
  /// In en, this message translates to:
  /// **'The zodiac is a 360° stage divided into twelve signs: twelve styles of energy. Twelve houses mark the arenas of life — identity, money, home, love, work, and more. Planets are the actors. Aspects are the conversations between them.'**
  String get welcomePage2Body;

  /// No description provided for @welcomePage3Title.
  ///
  /// In en, this message translates to:
  /// **'Meet the characters'**
  String get welcomePage3Title;

  /// No description provided for @welcomePage3Body.
  ///
  /// In en, this message translates to:
  /// **'The Sun is your core purpose. The Moon is your inner weather. Mercury speaks, Venus attracts, Mars acts. Jupiter expands, Saturn teaches limits. Outer planets mark generational tides.'**
  String get welcomePage3Body;

  /// No description provided for @welcomePage4Title.
  ///
  /// In en, this message translates to:
  /// **'The sky never stops moving'**
  String get welcomePage4Title;

  /// No description provided for @welcomePage4Body.
  ///
  /// In en, this message translates to:
  /// **'Transits compare today\'s sky to your birth chart. Progressions show how you unfold. Returns mark new chapters. Elections help you choose a moment for an important act. A chart is a clock, not a cage.'**
  String get welcomePage4Body;

  /// No description provided for @welcomePage5Title.
  ///
  /// In en, this message translates to:
  /// **'Many traditions, one sky'**
  String get welcomePage5Title;

  /// No description provided for @welcomePage5Body.
  ///
  /// In en, this message translates to:
  /// **'PARABOLA holds Hellenistic, Medieval, Vedic, modern, and experimental lenses side by side. You choose the tradition; the app never forces one. Every reading shows its source and its assumptions.'**
  String get welcomePage5Body;

  /// No description provided for @welcomePage6Title.
  ///
  /// In en, this message translates to:
  /// **'Private by design'**
  String get welcomePage6Title;

  /// No description provided for @welcomePage6Body.
  ///
  /// In en, this message translates to:
  /// **'Everything runs on your device. No account, no tracking, no cloud dependency. Your charts, notes, and research stay in your vault — and the code is free and open source.'**
  String get welcomePage6Body;

  /// No description provided for @profileManageSubtitle.
  ///
  /// In en, this message translates to:
  /// **'Manage your linked natal case, focus tradition, languages & default chart setup.'**
  String get profileManageSubtitle;

  /// No description provided for @profileNameLabel.
  ///
  /// In en, this message translates to:
  /// **'Your Name / Investigator Label *'**
  String get profileNameLabel;

  /// No description provided for @profileHandleLabel.
  ///
  /// In en, this message translates to:
  /// **'Handle (optional)'**
  String get profileHandleLabel;

  /// No description provided for @profilePronounsLabel.
  ///
  /// In en, this message translates to:
  /// **'Pronouns'**
  String get profilePronounsLabel;

  /// No description provided for @profileTraditionSection.
  ///
  /// In en, this message translates to:
  /// **'Primary Practice / Focus Tradition'**
  String get profileTraditionSection;

  /// No description provided for @profileBioLabel.
  ///
  /// In en, this message translates to:
  /// **'Research Notes / Bio (optional)'**
  String get profileBioLabel;

  /// No description provided for @profileLanguageSection.
  ///
  /// In en, this message translates to:
  /// **'Language Preferences'**
  String get profileLanguageSection;

  /// No description provided for @profilePrimaryLanguageLabel.
  ///
  /// In en, this message translates to:
  /// **'Default Language'**
  String get profilePrimaryLanguageLabel;

  /// No description provided for @profileSecondaryLanguageLabel.
  ///
  /// In en, this message translates to:
  /// **'Second Quick-Toggle Language (optional)'**
  String get profileSecondaryLanguageLabel;

  /// No description provided for @profileSecondaryNone.
  ///
  /// In en, this message translates to:
  /// **'None (Single Language)'**
  String get profileSecondaryNone;

  /// No description provided for @profileQuickToggleHint.
  ///
  /// In en, this message translates to:
  /// **'When two languages are set, a compact switch appears in the top bar for instant flipping.'**
  String get profileQuickToggleHint;

  /// No description provided for @profileDualToggleTooltip.
  ///
  /// In en, this message translates to:
  /// **'Switch UI & Knowledgebase language ({lang})'**
  String profileDualToggleTooltip(String lang);

  /// No description provided for @profileNatalCaseSection.
  ///
  /// In en, this message translates to:
  /// **'Personal Natal Case'**
  String get profileNatalCaseSection;

  /// No description provided for @profileCaseCreateNew.
  ///
  /// In en, this message translates to:
  /// **'Create My Natal Case'**
  String get profileCaseCreateNew;

  /// No description provided for @profileCaseLinkExisting.
  ///
  /// In en, this message translates to:
  /// **'Link Existing Case'**
  String get profileCaseLinkExisting;

  /// No description provided for @profileCaseProfileOnly.
  ///
  /// In en, this message translates to:
  /// **'Profile Only (Add Chart Later)'**
  String get profileCaseProfileOnly;

  /// No description provided for @caseNewTitle.
  ///
  /// In en, this message translates to:
  /// **'NEW CASE'**
  String get caseNewTitle;

  /// No description provided for @caseEditTitle.
  ///
  /// In en, this message translates to:
  /// **'EDIT CASE'**
  String get caseEditTitle;

  /// No description provided for @chartEditScreenTitle.
  ///
  /// In en, this message translates to:
  /// **'EDIT CHART'**
  String get chartEditScreenTitle;

  /// No description provided for @chartAddToCaseTitle.
  ///
  /// In en, this message translates to:
  /// **'ADD CHART TO {caseTitle}'**
  String chartAddToCaseTitle(String caseTitle);

  /// No description provided for @chartEditDataHeading.
  ///
  /// In en, this message translates to:
  /// **'EDIT CHART DATA'**
  String get chartEditDataHeading;

  /// No description provided for @chartSaveChangesButton.
  ///
  /// In en, this message translates to:
  /// **'SAVE CHART CHANGES'**
  String get chartSaveChangesButton;

  /// No description provided for @chartEnterBirthDataHeading.
  ///
  /// In en, this message translates to:
  /// **'ENTER BIRTH DATA'**
  String get chartEnterBirthDataHeading;

  /// No description provided for @chartEnterEventDataHeading.
  ///
  /// In en, this message translates to:
  /// **'ENTER EVENT DATA'**
  String get chartEnterEventDataHeading;

  /// No description provided for @chartEditTooltip.
  ///
  /// In en, this message translates to:
  /// **'Edit Chart Data'**
  String get chartEditTooltip;

  /// No description provided for @chartLabelField.
  ///
  /// In en, this message translates to:
  /// **'Name / Chart Label *'**
  String get chartLabelField;

  /// No description provided for @chartDateTimeField.
  ///
  /// In en, this message translates to:
  /// **'Date & Time'**
  String get chartDateTimeField;

  /// No description provided for @chartLocationField.
  ///
  /// In en, this message translates to:
  /// **'Location (City, Region)'**
  String get chartLocationField;

  /// No description provided for @chartHouseSystemLabel.
  ///
  /// In en, this message translates to:
  /// **'House System'**
  String get chartHouseSystemLabel;

  /// No description provided for @chartZodiacModeLabel.
  ///
  /// In en, this message translates to:
  /// **'Zodiac Mode'**
  String get chartZodiacModeLabel;

  /// No description provided for @chartTropicalLabel.
  ///
  /// In en, this message translates to:
  /// **'Tropical'**
  String get chartTropicalLabel;

  /// No description provided for @chartSiderealLabel.
  ///
  /// In en, this message translates to:
  /// **'Sidereal'**
  String get chartSiderealLabel;

  /// No description provided for @caseWorkspaceChartsTab.
  ///
  /// In en, this message translates to:
  /// **'Charts'**
  String get caseWorkspaceChartsTab;

  /// No description provided for @caseWorkspaceNotesTab.
  ///
  /// In en, this message translates to:
  /// **'Notes'**
  String get caseWorkspaceNotesTab;

  /// No description provided for @caseWorkspaceMetaTab.
  ///
  /// In en, this message translates to:
  /// **'Case Info'**
  String get caseWorkspaceMetaTab;

  /// No description provided for @caseAddChartButton.
  ///
  /// In en, this message translates to:
  /// **'Add Chart'**
  String get caseAddChartButton;

  /// No description provided for @caseEditMetadataButton.
  ///
  /// In en, this message translates to:
  /// **'Edit Case Metadata'**
  String get caseEditMetadataButton;

  /// No description provided for @chartStatusWinding.
  ///
  /// In en, this message translates to:
  /// **'WINDING'**
  String get chartStatusWinding;

  /// No description provided for @chartStatusWound.
  ///
  /// In en, this message translates to:
  /// **'WOUND'**
  String get chartStatusWound;

  /// No description provided for @chartStatusNatal.
  ///
  /// In en, this message translates to:
  /// **'NATAL'**
  String get chartStatusNatal;

  /// No description provided for @chartRevertToStart.
  ///
  /// In en, this message translates to:
  /// **'REVERT TO START'**
  String get chartRevertToStart;

  /// No description provided for @chartRevertCompact.
  ///
  /// In en, this message translates to:
  /// **'Revert'**
  String get chartRevertCompact;

  /// No description provided for @chartRevertTooltip.
  ///
  /// In en, this message translates to:
  /// **'Revert to starting time ({utc})'**
  String chartRevertTooltip(String utc);

  /// No description provided for @chartNowButton.
  ///
  /// In en, this message translates to:
  /// **'NOW'**
  String get chartNowButton;

  /// No description provided for @chartAddOuterRingButton.
  ///
  /// In en, this message translates to:
  /// **'+ OUTER RING'**
  String get chartAddOuterRingButton;

  /// No description provided for @chartSaveTabButton.
  ///
  /// In en, this message translates to:
  /// **'+ SAVE TAB'**
  String get chartSaveTabButton;

  /// No description provided for @chartNewTabButton.
  ///
  /// In en, this message translates to:
  /// **'+ NEW TAB'**
  String get chartNewTabButton;

  /// No description provided for @chartZoomInTooltip.
  ///
  /// In en, this message translates to:
  /// **'Zoom in'**
  String get chartZoomInTooltip;

  /// No description provided for @chartZoomOutTooltip.
  ///
  /// In en, this message translates to:
  /// **'Zoom out'**
  String get chartZoomOutTooltip;

  /// No description provided for @chartShrinkTooltip.
  ///
  /// In en, this message translates to:
  /// **'Shrink chart frame'**
  String get chartShrinkTooltip;

  /// No description provided for @chartExpandTooltip.
  ///
  /// In en, this message translates to:
  /// **'Expand chart frame'**
  String get chartExpandTooltip;

  /// No description provided for @chartSettingsTitle.
  ///
  /// In en, this message translates to:
  /// **'Chart Settings'**
  String get chartSettingsTitle;

  /// No description provided for @chartOverlaysHeading.
  ///
  /// In en, this message translates to:
  /// **'Research Overlays (wheel & square)'**
  String get chartOverlaysHeading;

  /// No description provided for @chartOverlaysTraditionalHint.
  ///
  /// In en, this message translates to:
  /// **'Traditional overlays require the Hellenistic or Medieval Tradition Lens.'**
  String get chartOverlaysTraditionalHint;

  /// No description provided for @inspectorMasterCrownBadge.
  ///
  /// In en, this message translates to:
  /// **'Master of the Nativity'**
  String get inspectorMasterCrownBadge;

  /// No description provided for @inspectorMasterWhatIsButton.
  ///
  /// In en, this message translates to:
  /// **'What is Master of the Nativity?'**
  String get inspectorMasterWhatIsButton;

  /// No description provided for @inspectorMasterBreakdownButton.
  ///
  /// In en, this message translates to:
  /// **'Full Breakdown'**
  String get inspectorMasterBreakdownButton;

  /// No description provided for @inspectorMasterCrownTooltip.
  ///
  /// In en, this message translates to:
  /// **'Master of the Nativity: {verdict}'**
  String inspectorMasterCrownTooltip(String verdict);

  /// No description provided for @inspectorBodyFactsTitle.
  ///
  /// In en, this message translates to:
  /// **'Astronomy & Celestial Mechanics'**
  String get inspectorBodyFactsTitle;

  /// No description provided for @inspectorAspectsHeading.
  ///
  /// In en, this message translates to:
  /// **'Aspects'**
  String get inspectorAspectsHeading;

  /// No description provided for @inspectorDignityHeading.
  ///
  /// In en, this message translates to:
  /// **'Essential Dignity'**
  String get inspectorDignityHeading;

  /// No description provided for @inspectorObservatoryJumps.
  ///
  /// In en, this message translates to:
  /// **'Observatory Tools'**
  String get inspectorObservatoryJumps;

  /// No description provided for @kbScreenTitle.
  ///
  /// In en, this message translates to:
  /// **'Knowledgebase & Traditions'**
  String get kbScreenTitle;

  /// No description provided for @kbTabScienceTraditions.
  ///
  /// In en, this message translates to:
  /// **'Science & Traditions'**
  String get kbTabScienceTraditions;

  /// No description provided for @kbTabClassicalLibrary.
  ///
  /// In en, this message translates to:
  /// **'Classical Library'**
  String get kbTabClassicalLibrary;

  /// No description provided for @kbSearchHint.
  ///
  /// In en, this message translates to:
  /// **'Search Age 29, Profection, Firdaria, Saturn Return, Syzygy...'**
  String get kbSearchHint;

  /// No description provided for @kbAllLensesActive.
  ///
  /// In en, this message translates to:
  /// **'Tradition Lenses: All Active'**
  String get kbAllLensesActive;

  /// No description provided for @kbSomeLensesActive.
  ///
  /// In en, this message translates to:
  /// **'Tradition Lenses: {count} Active'**
  String kbSomeLensesActive(int count);

  /// No description provided for @kbLensesButton.
  ///
  /// In en, this message translates to:
  /// **'Lenses'**
  String get kbLensesButton;

  /// No description provided for @kbContributeButton.
  ///
  /// In en, this message translates to:
  /// **'Contribute'**
  String get kbContributeButton;

  /// No description provided for @kbTraditionLensesTitle.
  ///
  /// In en, this message translates to:
  /// **'Tradition Lenses'**
  String get kbTraditionLensesTitle;

  /// No description provided for @kbTraditionLensesSubtitle.
  ///
  /// In en, this message translates to:
  /// **'Toggle which astrological & astronomical traditions surface in Knowledgebase articles, tooltips, and terminology notes. Turn on all lenses to view everything together.'**
  String get kbTraditionLensesSubtitle;

  /// No description provided for @kbActivateAllLensesTitle.
  ///
  /// In en, this message translates to:
  /// **'Activate Every Tradition Lens'**
  String get kbActivateAllLensesTitle;

  /// No description provided for @kbActivateAllLensesSubtitle.
  ///
  /// In en, this message translates to:
  /// **'Displays all facts & terms across astronomy, ancient, Eastern, and modern systems'**
  String get kbActivateAllLensesSubtitle;

  /// No description provided for @kbIndividualLensesHeader.
  ///
  /// In en, this message translates to:
  /// **'Individual Tradition Lenses'**
  String get kbIndividualLensesHeader;

  /// No description provided for @kbSectionAstronomy.
  ///
  /// In en, this message translates to:
  /// **'ASTRONOMICAL MECHANICS'**
  String get kbSectionAstronomy;

  /// No description provided for @kbSectionSymbolicImage.
  ///
  /// In en, this message translates to:
  /// **'SYMBOLIC IMAGE & ECLIPTIC SPAN'**
  String get kbSectionSymbolicImage;

  /// No description provided for @kbSectionAstrologyContext.
  ///
  /// In en, this message translates to:
  /// **'COORDINATE & HISTORICAL CONTEXT'**
  String get kbSectionAstrologyContext;

  /// No description provided for @kbSectionSabianSynthesis.
  ///
  /// In en, this message translates to:
  /// **'ASTROLOGICAL SYNTHESIS & POLARITY'**
  String get kbSectionSabianSynthesis;

  /// No description provided for @kbSectionObsNotes.
  ///
  /// In en, this message translates to:
  /// **'OBSERVATION & SOFTWARE NOTES'**
  String get kbSectionObsNotes;

  /// No description provided for @kbSectionClarifyingTerms.
  ///
  /// In en, this message translates to:
  /// **'CLARIFYING THE TERMS'**
  String get kbSectionClarifyingTerms;

  /// No description provided for @kbSectionInDepth.
  ///
  /// In en, this message translates to:
  /// **'IN DEPTH'**
  String get kbSectionInDepth;

  /// No description provided for @kbSectionFactoids.
  ///
  /// In en, this message translates to:
  /// **'TRADITION FACTOIDS & TERMS ({visible}/{total})'**
  String kbSectionFactoids(int visible, int total);

  /// No description provided for @kbAddFactoidButton.
  ///
  /// In en, this message translates to:
  /// **'Add Factoid'**
  String get kbAddFactoidButton;

  /// No description provided for @kbFactsTelemetryHeading.
  ///
  /// In en, this message translates to:
  /// **'NASA / IAU TELEMETRY & PHYSICAL METRICS'**
  String get kbFactsTelemetryHeading;

  /// No description provided for @kbFactsSignHeading.
  ///
  /// In en, this message translates to:
  /// **'ZODIAC SIGN DIGNITIES, TRIPLICITIES & SECTOR'**
  String get kbFactsSignHeading;

  /// No description provided for @kbFactsHouseHeading.
  ///
  /// In en, this message translates to:
  /// **'HOUSE / BHĀVA DIURNAL GEOMETRY, JOYS & KĀRAKAS'**
  String get kbFactsHouseHeading;

  /// No description provided for @kbFactsNakshatraHeading.
  ///
  /// In en, this message translates to:
  /// **'NAKSHATRA SPAN, YOGATĀRĀ, VIMSHOTTARI LORD & PADAS'**
  String get kbFactsNakshatraHeading;

  /// No description provided for @kbFactsDecanHeading.
  ///
  /// In en, this message translates to:
  /// **'CHALDEAN FACE & DREKKANA (D-3) COORDINATES'**
  String get kbFactsDecanHeading;

  /// No description provided for @kbFactsYearHeading.
  ///
  /// In en, this message translates to:
  /// **'PROFECTION, FIRDARIA & ORBITAL TELEMETRY'**
  String get kbFactsYearHeading;

  /// No description provided for @kbFactsSabianHeading.
  ///
  /// In en, this message translates to:
  /// **'SABIAN DEGREE COORDINATES & STRUCTURE'**
  String get kbFactsSabianHeading;

  /// No description provided for @obsTitle.
  ///
  /// In en, this message translates to:
  /// **'PARABOLA Observatory'**
  String get obsTitle;

  /// No description provided for @obsExposureStandard.
  ///
  /// In en, this message translates to:
  /// **'Standard'**
  String get obsExposureStandard;

  /// No description provided for @obsExposureAdvanced.
  ///
  /// In en, this message translates to:
  /// **'Advanced'**
  String get obsExposureAdvanced;

  /// No description provided for @obsExposureResearch.
  ///
  /// In en, this message translates to:
  /// **'Research'**
  String get obsExposureResearch;

  /// No description provided for @obsFilterAll.
  ///
  /// In en, this message translates to:
  /// **'All'**
  String get obsFilterAll;

  /// No description provided for @obsFilterSidereal.
  ///
  /// In en, this message translates to:
  /// **'Sidereal'**
  String get obsFilterSidereal;

  /// No description provided for @obsFilterTropical.
  ///
  /// In en, this message translates to:
  /// **'Tropical'**
  String get obsFilterTropical;

  /// No description provided for @obsRunQueryButton.
  ///
  /// In en, this message translates to:
  /// **'Run Query'**
  String get obsRunQueryButton;

  /// No description provided for @obsSaveQueryButton.
  ///
  /// In en, this message translates to:
  /// **'Save ({count})'**
  String obsSaveQueryButton(int count);

  /// No description provided for @obsExportCsvButton.
  ///
  /// In en, this message translates to:
  /// **'Export CSV'**
  String get obsExportCsvButton;

  /// No description provided for @obsDocsButton.
  ///
  /// In en, this message translates to:
  /// **'Docs'**
  String get obsDocsButton;

  /// No description provided for @searchModalHint.
  ///
  /// In en, this message translates to:
  /// **'Search Jyotish, Hellenistic, Dasha, Nadiamsa, KB articles...'**
  String get searchModalHint;

  /// No description provided for @searchNoHitsTitle.
  ///
  /// In en, this message translates to:
  /// **'No matching tools or articles'**
  String get searchNoHitsTitle;

  /// No description provided for @searchNoHitsSubtitle.
  ///
  /// In en, this message translates to:
  /// **'Try searching for Navamsha, Shadbala, Almuten, Muhurta, Profection, or Nadiamsa.'**
  String get searchNoHitsSubtitle;

  /// No description provided for @vargaAccordionTitle.
  ///
  /// In en, this message translates to:
  /// **'Vedic Vargas (D1–D150)'**
  String get vargaAccordionTitle;

  /// No description provided for @vargaAccordionSubtitle.
  ///
  /// In en, this message translates to:
  /// **'Browse all 22 divisional harmonics, expand live previews & conventions, settle or save.'**
  String get vargaAccordionSubtitle;

  /// No description provided for @vargaSearchHint.
  ///
  /// In en, this message translates to:
  /// **'Search D1–D150, Rashi, Navamsha, Nadiamsa...'**
  String get vargaSearchHint;

  /// No description provided for @vargaFilterAll.
  ///
  /// In en, this message translates to:
  /// **'All'**
  String get vargaFilterAll;

  /// No description provided for @vargaFilterShodasha.
  ///
  /// In en, this message translates to:
  /// **'Shodashavarga'**
  String get vargaFilterShodasha;

  /// No description provided for @vargaFilterHigher.
  ///
  /// In en, this message translates to:
  /// **'Sub & Research'**
  String get vargaFilterHigher;

  /// No description provided for @vargaSettleAction.
  ///
  /// In en, this message translates to:
  /// **'Settle {code}'**
  String vargaSettleAction(String code);

  /// No description provided for @vargaSaveChartAction.
  ///
  /// In en, this message translates to:
  /// **'Save Chart'**
  String get vargaSaveChartAction;

  /// No description provided for @chartContextVaultBtn.
  ///
  /// In en, this message translates to:
  /// **'Vault Chart'**
  String get chartContextVaultBtn;

  /// No description provided for @chartContextLiveSkyBtn.
  ///
  /// In en, this message translates to:
  /// **'Live Sky Now'**
  String get chartContextLiveSkyBtn;

  /// No description provided for @chartContextCustomBtn.
  ///
  /// In en, this message translates to:
  /// **'Date / City'**
  String get chartContextCustomBtn;

  /// No description provided for @chartContextOpenMainBtn.
  ///
  /// In en, this message translates to:
  /// **'Open in Main Chart'**
  String get chartContextOpenMainBtn;

  /// No description provided for @vargaOpenMainChartBtn.
  ///
  /// In en, this message translates to:
  /// **'Open as Main Graphical Chart'**
  String get vargaOpenMainChartBtn;

  /// No description provided for @vargaSensitivityHeading.
  ///
  /// In en, this message translates to:
  /// **'Birth-Time Sensitivity (±Δt Rectification)'**
  String get vargaSensitivityHeading;

  /// No description provided for @asteroidsOverlayHeading.
  ///
  /// In en, this message translates to:
  /// **'NASA 300-Asteroid Overlay'**
  String get asteroidsOverlayHeading;

  /// No description provided for @asteroidsShowOnChart.
  ///
  /// In en, this message translates to:
  /// **'Show Asteroids on Chart'**
  String get asteroidsShowOnChart;

  /// No description provided for @casePickerHeading.
  ///
  /// In en, this message translates to:
  /// **'Select a Case Workspace'**
  String get casePickerHeading;

  /// No description provided for @casePickerCreateNew.
  ///
  /// In en, this message translates to:
  /// **'Create New Case'**
  String get casePickerCreateNew;

  /// No description provided for @casePickerSubtitle.
  ///
  /// In en, this message translates to:
  /// **'Choose an existing investigative case from the Vault or start a new one.'**
  String get casePickerSubtitle;

  /// No description provided for @casePickerEmptyHint.
  ///
  /// In en, this message translates to:
  /// **'No saved Vault cases yet. Tap \"Create New Case\" to add your first chart or investigation.'**
  String get casePickerEmptyHint;

  /// No description provided for @vargaDivisionHeading.
  ///
  /// In en, this message translates to:
  /// **'VEDIC VARGA DIVISION (D1–D150)'**
  String get vargaDivisionHeading;

  /// No description provided for @vargaAll22AccordionBtn.
  ///
  /// In en, this message translates to:
  /// **'All 22 Vargas Accordion…'**
  String get vargaAll22AccordionBtn;

  /// No description provided for @vargaAll22CardTitle.
  ///
  /// In en, this message translates to:
  /// **'All 22 Vedic Vargas (D1–D150)'**
  String get vargaAll22CardTitle;

  /// No description provided for @vargaConventionsTitle.
  ///
  /// In en, this message translates to:
  /// **'Varga Lineage Conventions (7 Classical Traditions)'**
  String get vargaConventionsTitle;

  /// No description provided for @vargaConventionsSubtitle.
  ///
  /// In en, this message translates to:
  /// **'Configure D2, D3, D24, D30, D60, D108 & D150 rules'**
  String get vargaConventionsSubtitle;

  /// No description provided for @vargaUnequalD150Label.
  ///
  /// In en, this message translates to:
  /// **'Use Unequal Shodashavarga D-150 Boundaries'**
  String get vargaUnequalD150Label;

  /// No description provided for @asteroidsEphemSubtitle.
  ///
  /// In en, this message translates to:
  /// **'NAIF DE440 + AST300 Chebyshev ephemeris'**
  String get asteroidsEphemSubtitle;

  /// No description provided for @chartMenuAsteroidsShow.
  ///
  /// In en, this message translates to:
  /// **'Show NASA Asteroids (300)'**
  String get chartMenuAsteroidsShow;

  /// No description provided for @chartMenuAsteroidsHide.
  ///
  /// In en, this message translates to:
  /// **'Hide NASA Asteroids on Chart'**
  String get chartMenuAsteroidsHide;

  /// No description provided for @obsOpenFullDashaBtn.
  ///
  /// In en, this message translates to:
  /// **'Open Full Dasha Hierarchy'**
  String get obsOpenFullDashaBtn;

  /// No description provided for @obsOpenFullZrBtn.
  ///
  /// In en, this message translates to:
  /// **'Open Full Zodiacal Releasing'**
  String get obsOpenFullZrBtn;

  /// No description provided for @zrSaveToCaseLabel.
  ///
  /// In en, this message translates to:
  /// **'SAVE TO CASE'**
  String get zrSaveToCaseLabel;

  /// No description provided for @zrCurrentButtonLabel.
  ///
  /// In en, this message translates to:
  /// **'CURRENT'**
  String get zrCurrentButtonLabel;

  /// No description provided for @navBackToDashboard.
  ///
  /// In en, this message translates to:
  /// **'Dashboard'**
  String get navBackToDashboard;
}

class _AppLocalizationsDelegate
    extends LocalizationsDelegate<AppLocalizations> {
  const _AppLocalizationsDelegate();

  @override
  Future<AppLocalizations> load(Locale locale) {
    return SynchronousFuture<AppLocalizations>(lookupAppLocalizations(locale));
  }

  @override
  bool isSupported(Locale locale) => <String>[
    'ar',
    'bn',
    'el',
    'en',
    'es',
    'fr',
    'hi',
    'ja',
    'ko',
    'mr',
    'pt',
    'ru',
    'ta',
    'zh',
  ].contains(locale.languageCode);

  @override
  bool shouldReload(_AppLocalizationsDelegate old) => false;
}

AppLocalizations lookupAppLocalizations(Locale locale) {
  // Lookup logic when language+script codes are specified.
  switch (locale.languageCode) {
    case 'zh':
      {
        switch (locale.scriptCode) {
          case 'Hans':
            return AppLocalizationsZhHans();
          case 'Hant':
            return AppLocalizationsZhHant();
        }
        break;
      }
  }

  // Lookup logic when language+country codes are specified.
  switch (locale.languageCode) {
    case 'pt':
      {
        switch (locale.countryCode) {
          case 'BR':
            return AppLocalizationsPtBr();
        }
        break;
      }
  }

  // Lookup logic when only language code is specified.
  switch (locale.languageCode) {
    case 'ar':
      return AppLocalizationsAr();
    case 'bn':
      return AppLocalizationsBn();
    case 'el':
      return AppLocalizationsEl();
    case 'en':
      return AppLocalizationsEn();
    case 'es':
      return AppLocalizationsEs();
    case 'fr':
      return AppLocalizationsFr();
    case 'hi':
      return AppLocalizationsHi();
    case 'ja':
      return AppLocalizationsJa();
    case 'ko':
      return AppLocalizationsKo();
    case 'mr':
      return AppLocalizationsMr();
    case 'pt':
      return AppLocalizationsPt();
    case 'ru':
      return AppLocalizationsRu();
    case 'ta':
      return AppLocalizationsTa();
    case 'zh':
      return AppLocalizationsZh();
  }

  throw FlutterError(
    'AppLocalizations.delegate failed to load unsupported locale "$locale". This is likely '
    'an issue with the localizations generation tool. Please file an issue '
    'on GitHub with a reproducible sample app and the gen-l10n configuration '
    'that was used.',
  );
}
