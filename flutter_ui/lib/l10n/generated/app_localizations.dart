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

  /// No description provided for @welcomeImportInviteTitle.
  ///
  /// In en, this message translates to:
  /// **'Bring your charts with you?'**
  String get welcomeImportInviteTitle;

  /// No description provided for @welcomeImportInviteBody.
  ///
  /// In en, this message translates to:
  /// **'Import birth charts from Astro Gold, Solar Fire, TimePassages, or other apps (.sfcht, .chd, .qck, .aaf, .zbs, and more). You can do this anytime from the menu › Import Chart Files.'**
  String get welcomeImportInviteBody;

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

  /// No description provided for @kbSectionDisagreements.
  ///
  /// In en, this message translates to:
  /// **'WHERE PRACTITIONERS DISAGREE'**
  String get kbSectionDisagreements;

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

  /// No description provided for @astroBodySun.
  ///
  /// In en, this message translates to:
  /// **'Sun'**
  String get astroBodySun;

  /// No description provided for @astroBodyMoon.
  ///
  /// In en, this message translates to:
  /// **'Moon'**
  String get astroBodyMoon;

  /// No description provided for @astroBodyMercury.
  ///
  /// In en, this message translates to:
  /// **'Mercury'**
  String get astroBodyMercury;

  /// No description provided for @astroBodyVenus.
  ///
  /// In en, this message translates to:
  /// **'Venus'**
  String get astroBodyVenus;

  /// No description provided for @astroBodyMars.
  ///
  /// In en, this message translates to:
  /// **'Mars'**
  String get astroBodyMars;

  /// No description provided for @astroBodyJupiter.
  ///
  /// In en, this message translates to:
  /// **'Jupiter'**
  String get astroBodyJupiter;

  /// No description provided for @astroBodySaturn.
  ///
  /// In en, this message translates to:
  /// **'Saturn'**
  String get astroBodySaturn;

  /// No description provided for @astroBodyUranus.
  ///
  /// In en, this message translates to:
  /// **'Uranus'**
  String get astroBodyUranus;

  /// No description provided for @astroBodyNeptune.
  ///
  /// In en, this message translates to:
  /// **'Neptune'**
  String get astroBodyNeptune;

  /// No description provided for @astroBodyPluto.
  ///
  /// In en, this message translates to:
  /// **'Pluto'**
  String get astroBodyPluto;

  /// No description provided for @astroBodyEarth.
  ///
  /// In en, this message translates to:
  /// **'Earth'**
  String get astroBodyEarth;

  /// No description provided for @astroBodyChiron.
  ///
  /// In en, this message translates to:
  /// **'Chiron'**
  String get astroBodyChiron;

  /// No description provided for @astroBodyCeres.
  ///
  /// In en, this message translates to:
  /// **'Ceres'**
  String get astroBodyCeres;

  /// No description provided for @astroBodyPallas.
  ///
  /// In en, this message translates to:
  /// **'Pallas'**
  String get astroBodyPallas;

  /// No description provided for @astroBodyJuno.
  ///
  /// In en, this message translates to:
  /// **'Juno'**
  String get astroBodyJuno;

  /// No description provided for @astroBodyVesta.
  ///
  /// In en, this message translates to:
  /// **'Vesta'**
  String get astroBodyVesta;

  /// No description provided for @astroBodyNorthNode.
  ///
  /// In en, this message translates to:
  /// **'North Node'**
  String get astroBodyNorthNode;

  /// No description provided for @astroBodySouthNode.
  ///
  /// In en, this message translates to:
  /// **'South Node'**
  String get astroBodySouthNode;

  /// No description provided for @astroBodyTrueNode.
  ///
  /// In en, this message translates to:
  /// **'True Node'**
  String get astroBodyTrueNode;

  /// No description provided for @astroBodyMeanNode.
  ///
  /// In en, this message translates to:
  /// **'Mean Node'**
  String get astroBodyMeanNode;

  /// No description provided for @astroBodyLilith.
  ///
  /// In en, this message translates to:
  /// **'Lilith'**
  String get astroBodyLilith;

  /// No description provided for @astroBodyAscendant.
  ///
  /// In en, this message translates to:
  /// **'Ascendant'**
  String get astroBodyAscendant;

  /// No description provided for @astroBodyMidheaven.
  ///
  /// In en, this message translates to:
  /// **'Midheaven'**
  String get astroBodyMidheaven;

  /// No description provided for @astroBodyDescendant.
  ///
  /// In en, this message translates to:
  /// **'Descendant'**
  String get astroBodyDescendant;

  /// No description provided for @astroBodyImumCoeli.
  ///
  /// In en, this message translates to:
  /// **'Imum Coeli'**
  String get astroBodyImumCoeli;

  /// No description provided for @astroBodyVertex.
  ///
  /// In en, this message translates to:
  /// **'Vertex'**
  String get astroBodyVertex;

  /// No description provided for @astroBodyFortune.
  ///
  /// In en, this message translates to:
  /// **'Part of Fortune'**
  String get astroBodyFortune;

  /// No description provided for @astroSignAries.
  ///
  /// In en, this message translates to:
  /// **'Aries'**
  String get astroSignAries;

  /// No description provided for @astroSignTaurus.
  ///
  /// In en, this message translates to:
  /// **'Taurus'**
  String get astroSignTaurus;

  /// No description provided for @astroSignGemini.
  ///
  /// In en, this message translates to:
  /// **'Gemini'**
  String get astroSignGemini;

  /// No description provided for @astroSignCancer.
  ///
  /// In en, this message translates to:
  /// **'Cancer'**
  String get astroSignCancer;

  /// No description provided for @astroSignLeo.
  ///
  /// In en, this message translates to:
  /// **'Leo'**
  String get astroSignLeo;

  /// No description provided for @astroSignVirgo.
  ///
  /// In en, this message translates to:
  /// **'Virgo'**
  String get astroSignVirgo;

  /// No description provided for @astroSignLibra.
  ///
  /// In en, this message translates to:
  /// **'Libra'**
  String get astroSignLibra;

  /// No description provided for @astroSignScorpio.
  ///
  /// In en, this message translates to:
  /// **'Scorpio'**
  String get astroSignScorpio;

  /// No description provided for @astroSignSagittarius.
  ///
  /// In en, this message translates to:
  /// **'Sagittarius'**
  String get astroSignSagittarius;

  /// No description provided for @astroSignCapricorn.
  ///
  /// In en, this message translates to:
  /// **'Capricorn'**
  String get astroSignCapricorn;

  /// No description provided for @astroSignAquarius.
  ///
  /// In en, this message translates to:
  /// **'Aquarius'**
  String get astroSignAquarius;

  /// No description provided for @astroSignPisces.
  ///
  /// In en, this message translates to:
  /// **'Pisces'**
  String get astroSignPisces;

  /// No description provided for @astroAspectConjunction.
  ///
  /// In en, this message translates to:
  /// **'Conjunction'**
  String get astroAspectConjunction;

  /// No description provided for @astroAspectOpposition.
  ///
  /// In en, this message translates to:
  /// **'Opposition'**
  String get astroAspectOpposition;

  /// No description provided for @astroAspectTrine.
  ///
  /// In en, this message translates to:
  /// **'Trine'**
  String get astroAspectTrine;

  /// No description provided for @astroAspectSquare.
  ///
  /// In en, this message translates to:
  /// **'Square'**
  String get astroAspectSquare;

  /// No description provided for @astroAspectSextile.
  ///
  /// In en, this message translates to:
  /// **'Sextile'**
  String get astroAspectSextile;

  /// No description provided for @astroAspectQuincunx.
  ///
  /// In en, this message translates to:
  /// **'Quincunx'**
  String get astroAspectQuincunx;

  /// No description provided for @astroAspectSemisextile.
  ///
  /// In en, this message translates to:
  /// **'Semisextile'**
  String get astroAspectSemisextile;

  /// No description provided for @astroAspectSemisquare.
  ///
  /// In en, this message translates to:
  /// **'Semisquare'**
  String get astroAspectSemisquare;

  /// No description provided for @astroAspectSesquiquadrate.
  ///
  /// In en, this message translates to:
  /// **'Sesquiquadrate'**
  String get astroAspectSesquiquadrate;

  /// No description provided for @astroAspectQuintile.
  ///
  /// In en, this message translates to:
  /// **'Quintile'**
  String get astroAspectQuintile;

  /// No description provided for @astroAspectBiquintile.
  ///
  /// In en, this message translates to:
  /// **'Biquintile'**
  String get astroAspectBiquintile;

  /// No description provided for @caseCoursePresent.
  ///
  /// In en, this message translates to:
  /// **'Present course'**
  String get caseCoursePresent;

  /// No description provided for @caseCourseProgress.
  ///
  /// In en, this message translates to:
  /// **'Lessons · {done} of {total} complete'**
  String caseCourseProgress(int done, int total);

  /// No description provided for @caseCourseMissingDoc.
  ///
  /// In en, this message translates to:
  /// **'Missing document ({id})'**
  String caseCourseMissingDoc(String id);

  /// No description provided for @caseCourseLessonComplete.
  ///
  /// In en, this message translates to:
  /// **'Lesson {number} complete'**
  String caseCourseLessonComplete(int number);

  /// No description provided for @caseFamilyKindParent.
  ///
  /// In en, this message translates to:
  /// **'is a parent of'**
  String get caseFamilyKindParent;

  /// No description provided for @caseFamilyKindChild.
  ///
  /// In en, this message translates to:
  /// **'is a child of'**
  String get caseFamilyKindChild;

  /// No description provided for @caseFamilyKindPartner.
  ///
  /// In en, this message translates to:
  /// **'is the partner of'**
  String get caseFamilyKindPartner;

  /// No description provided for @caseFamilyKindSibling.
  ///
  /// In en, this message translates to:
  /// **'is a sibling of'**
  String get caseFamilyKindSibling;

  /// No description provided for @caseFamilyAddRelationship.
  ///
  /// In en, this message translates to:
  /// **'Add relationship'**
  String get caseFamilyAddRelationship;

  /// No description provided for @caseFamilyAdd.
  ///
  /// In en, this message translates to:
  /// **'Add'**
  String get caseFamilyAdd;

  /// No description provided for @caseFamilyOpenChart.
  ///
  /// In en, this message translates to:
  /// **'Open chart'**
  String get caseFamilyOpenChart;

  /// No description provided for @caseFamilyRemoveLink.
  ///
  /// In en, this message translates to:
  /// **'Remove: {relation}'**
  String caseFamilyRemoveLink(String relation);

  /// No description provided for @caseFamilyNamesJoin.
  ///
  /// In en, this message translates to:
  /// **'{first} and {second}'**
  String caseFamilyNamesJoin(String first, String second);

  /// No description provided for @caseFamilyGeneration.
  ///
  /// In en, this message translates to:
  /// **'generation {number}'**
  String caseFamilyGeneration(int number);

  /// No description provided for @caseFamilyChildOf.
  ///
  /// In en, this message translates to:
  /// **'child of {names}'**
  String caseFamilyChildOf(String names);

  /// No description provided for @caseFamilyPartnerOf.
  ///
  /// In en, this message translates to:
  /// **'partner of {names}'**
  String caseFamilyPartnerOf(String names);

  /// No description provided for @caseFamilyParentOf.
  ///
  /// In en, this message translates to:
  /// **'parent of {names}'**
  String caseFamilyParentOf(String names);

  /// No description provided for @caseFamilyEmptyHint.
  ///
  /// In en, this message translates to:
  /// **'Link this case\'s charts as parents, partners and siblings to see the family tree and what repeats down the generations.'**
  String get caseFamilyEmptyHint;

  /// No description provided for @caseFamilyTapHint.
  ///
  /// In en, this message translates to:
  /// **'Tap a person to open their chart or change their links.'**
  String get caseFamilyTapHint;

  /// No description provided for @caseFamilyPatternsHeading.
  ///
  /// In en, this message translates to:
  /// **'Patterns down the generations'**
  String get caseFamilyPatternsHeading;

  /// No description provided for @caseFamilyPatternFallback.
  ///
  /// In en, this message translates to:
  /// **'{body} in {sign}'**
  String caseFamilyPatternFallback(String body, String sign);

  /// No description provided for @chartTwilightTitle.
  ///
  /// In en, this message translates to:
  /// **'TWILIGHT CHART'**
  String get chartTwilightTitle;

  /// No description provided for @chartTwilightSunAbove.
  ///
  /// In en, this message translates to:
  /// **'Twilight chart: the Sun is {deg}° above the horizon, {when} ({phase}).'**
  String chartTwilightSunAbove(String deg, String when, String phase);

  /// No description provided for @chartTwilightSunBelow.
  ///
  /// In en, this message translates to:
  /// **'Twilight chart: the Sun is {deg}° below the horizon, {when} ({phase}).'**
  String chartTwilightSunBelow(String deg, String when, String phase);

  /// No description provided for @chartTwilightAtSunrise.
  ///
  /// In en, this message translates to:
  /// **'at sunrise'**
  String get chartTwilightAtSunrise;

  /// No description provided for @chartTwilightAtSunset.
  ///
  /// In en, this message translates to:
  /// **'at sunset'**
  String get chartTwilightAtSunset;

  /// No description provided for @chartTwilightBeforeSunrise.
  ///
  /// In en, this message translates to:
  /// **'{count, plural, =1{1 minute before sunrise} other{{count} minutes before sunrise}}'**
  String chartTwilightBeforeSunrise(int count);

  /// No description provided for @chartTwilightAfterSunrise.
  ///
  /// In en, this message translates to:
  /// **'{count, plural, =1{1 minute after sunrise} other{{count} minutes after sunrise}}'**
  String chartTwilightAfterSunrise(int count);

  /// No description provided for @chartTwilightBeforeSunset.
  ///
  /// In en, this message translates to:
  /// **'{count, plural, =1{1 minute before sunset} other{{count} minutes before sunset}}'**
  String chartTwilightBeforeSunset(int count);

  /// No description provided for @chartTwilightAfterSunset.
  ///
  /// In en, this message translates to:
  /// **'{count, plural, =1{1 minute after sunset} other{{count} minutes after sunset}}'**
  String chartTwilightAfterSunset(int count);

  /// No description provided for @chartTwilightPhaseCivil.
  ///
  /// In en, this message translates to:
  /// **'civil twilight'**
  String get chartTwilightPhaseCivil;

  /// No description provided for @chartTwilightPhaseNautical.
  ///
  /// In en, this message translates to:
  /// **'nautical twilight'**
  String get chartTwilightPhaseNautical;

  /// No description provided for @chartTwilightPhaseAstronomical.
  ///
  /// In en, this message translates to:
  /// **'astronomical twilight'**
  String get chartTwilightPhaseAstronomical;

  /// No description provided for @chartTwilightByAltitudeDay.
  ///
  /// In en, this message translates to:
  /// **'By altitude this is a day chart'**
  String get chartTwilightByAltitudeDay;

  /// No description provided for @chartTwilightByAltitudeNight.
  ///
  /// In en, this message translates to:
  /// **'By altitude this is a night chart'**
  String get chartTwilightByAltitudeNight;

  /// No description provided for @chartTwilightAmbiguousTail.
  ///
  /// In en, this message translates to:
  /// **', but authors disagree this close to the horizon: compare the lots both ways.'**
  String get chartTwilightAmbiguousTail;

  /// No description provided for @chartTwilightSunriseSunset.
  ///
  /// In en, this message translates to:
  /// **'Sunrise {sunrise} · Sunset {sunset}'**
  String chartTwilightSunriseSunset(String sunrise, String sunset);

  /// No description provided for @chartTwilightDawn.
  ///
  /// In en, this message translates to:
  /// **'Dawn'**
  String get chartTwilightDawn;

  /// No description provided for @chartTwilightDusk.
  ///
  /// In en, this message translates to:
  /// **'Dusk'**
  String get chartTwilightDusk;

  /// No description provided for @chartTwilightLot.
  ///
  /// In en, this message translates to:
  /// **'Lot'**
  String get chartTwilightLot;

  /// No description provided for @chartTwilightAsDayChart.
  ///
  /// In en, this message translates to:
  /// **'As a day chart'**
  String get chartTwilightAsDayChart;

  /// No description provided for @chartTwilightAsNightChart.
  ///
  /// In en, this message translates to:
  /// **'As a night chart'**
  String get chartTwilightAsNightChart;

  /// No description provided for @featSkyKindStations.
  ///
  /// In en, this message translates to:
  /// **'Stations'**
  String get featSkyKindStations;

  /// No description provided for @featSkyKindIngresses.
  ///
  /// In en, this message translates to:
  /// **'Ingresses'**
  String get featSkyKindIngresses;

  /// No description provided for @featSkyKindLunations.
  ///
  /// In en, this message translates to:
  /// **'New & full Moons'**
  String get featSkyKindLunations;

  /// No description provided for @featSkyKindMoonIngress.
  ///
  /// In en, this message translates to:
  /// **'Moon sign changes'**
  String get featSkyKindMoonIngress;

  /// No description provided for @featSkyPhaseNew.
  ///
  /// In en, this message translates to:
  /// **'New Moon phase'**
  String get featSkyPhaseNew;

  /// No description provided for @featSkyPhaseWaxingCrescent.
  ///
  /// In en, this message translates to:
  /// **'waxing crescent Moon'**
  String get featSkyPhaseWaxingCrescent;

  /// No description provided for @featSkyPhaseFirstQuarter.
  ///
  /// In en, this message translates to:
  /// **'first quarter Moon'**
  String get featSkyPhaseFirstQuarter;

  /// No description provided for @featSkyPhaseWaxingGibbous.
  ///
  /// In en, this message translates to:
  /// **'waxing gibbous Moon'**
  String get featSkyPhaseWaxingGibbous;

  /// No description provided for @featSkyPhaseFull.
  ///
  /// In en, this message translates to:
  /// **'Full Moon phase'**
  String get featSkyPhaseFull;

  /// No description provided for @featSkyPhaseWaningGibbous.
  ///
  /// In en, this message translates to:
  /// **'waning gibbous Moon'**
  String get featSkyPhaseWaningGibbous;

  /// No description provided for @featSkyPhaseLastQuarter.
  ///
  /// In en, this message translates to:
  /// **'last quarter Moon'**
  String get featSkyPhaseLastQuarter;

  /// No description provided for @featSkyPhaseWaningCrescent.
  ///
  /// In en, this message translates to:
  /// **'waning crescent Moon'**
  String get featSkyPhaseWaningCrescent;

  /// No description provided for @featSkyJournalEntry.
  ///
  /// In en, this message translates to:
  /// **'journal entry {entry}'**
  String featSkyJournalEntry(Object entry);

  /// No description provided for @featSkyNoEventsShort.
  ///
  /// In en, this message translates to:
  /// **'no events'**
  String get featSkyNoEventsShort;

  /// No description provided for @featSkyDayLabel.
  ///
  /// In en, this message translates to:
  /// **'{date}: {events}; {phase}'**
  String featSkyDayLabel(Object date, Object events, Object phase);

  /// No description provided for @featSkyExportedSnack.
  ///
  /// In en, this message translates to:
  /// **'Copied {count} events for {month} as an .ics calendar'**
  String featSkyExportedSnack(int count, String month);

  /// No description provided for @featSkyExportedSavedSuffix.
  ///
  /// In en, this message translates to:
  /// **' and saved to {path} — open it to add them to your calendar app'**
  String featSkyExportedSavedSuffix(Object path);

  /// No description provided for @featSkyTitle.
  ///
  /// In en, this message translates to:
  /// **'Sky Calendar'**
  String get featSkyTitle;

  /// No description provided for @featSkyShowGrid.
  ///
  /// In en, this message translates to:
  /// **'Show month grid'**
  String get featSkyShowGrid;

  /// No description provided for @featSkyShowAgenda.
  ///
  /// In en, this message translates to:
  /// **'Show agenda list'**
  String get featSkyShowAgenda;

  /// No description provided for @featSkyExportTooltip.
  ///
  /// In en, this message translates to:
  /// **'Export .ics (copies to clipboard)'**
  String get featSkyExportTooltip;

  /// No description provided for @featSkyLoading.
  ///
  /// In en, this message translates to:
  /// **'Loading sky events'**
  String get featSkyLoading;

  /// No description provided for @featPreviousMonth.
  ///
  /// In en, this message translates to:
  /// **'Previous month'**
  String get featPreviousMonth;

  /// No description provided for @featNextMonth.
  ///
  /// In en, this message translates to:
  /// **'Next month'**
  String get featNextMonth;

  /// No description provided for @featToday.
  ///
  /// In en, this message translates to:
  /// **'Today'**
  String get featToday;

  /// No description provided for @featSkyNoEventsDay.
  ///
  /// In en, this message translates to:
  /// **'No events this day.'**
  String get featSkyNoEventsDay;

  /// No description provided for @featSkyNoEventsMonth.
  ///
  /// In en, this message translates to:
  /// **'No events this month.'**
  String get featSkyNoEventsMonth;

  /// No description provided for @featSkyCaseFallback.
  ///
  /// In en, this message translates to:
  /// **'Case'**
  String get featSkyCaseFallback;

  /// No description provided for @featSkyDayPattern.
  ///
  /// In en, this message translates to:
  /// **'EEEE d MMMM y'**
  String get featSkyDayPattern;

  /// No description provided for @setKeysTitle.
  ///
  /// In en, this message translates to:
  /// **'Keyboard Shortcuts'**
  String get setKeysTitle;

  /// No description provided for @setKeysExportTooltip.
  ///
  /// In en, this message translates to:
  /// **'Export shortcuts'**
  String get setKeysExportTooltip;

  /// No description provided for @setKeysImportTooltip.
  ///
  /// In en, this message translates to:
  /// **'Import shortcuts'**
  String get setKeysImportTooltip;

  /// No description provided for @setMoreTooltip.
  ///
  /// In en, this message translates to:
  /// **'More'**
  String get setMoreTooltip;

  /// No description provided for @setKeysResetAllDone.
  ///
  /// In en, this message translates to:
  /// **'All shortcuts reset to their defaults.'**
  String get setKeysResetAllDone;

  /// No description provided for @setKeysResetAll.
  ///
  /// In en, this message translates to:
  /// **'Reset all to defaults'**
  String get setKeysResetAll;

  /// No description provided for @setKeysChartGroupPrefix.
  ///
  /// In en, this message translates to:
  /// **'Chart · '**
  String get setKeysChartGroupPrefix;

  /// No description provided for @setKeysIntro.
  ///
  /// In en, this message translates to:
  /// **'\"Mod\" is ⌘ on a Mac and Ctrl elsewhere. Chart shortcuts work while a chart is open; plain keys pause while you type in a text field.'**
  String get setKeysIntro;

  /// No description provided for @setKeysExportedShared.
  ///
  /// In en, this message translates to:
  /// **'Shortcuts exported, and copied to the clipboard.'**
  String get setKeysExportedShared;

  /// No description provided for @setKeysExportedClipboard.
  ///
  /// In en, this message translates to:
  /// **'Shortcuts copied to the clipboard as JSON.'**
  String get setKeysExportedClipboard;

  /// No description provided for @setKeysFromFile.
  ///
  /// In en, this message translates to:
  /// **'From a file'**
  String get setKeysFromFile;

  /// No description provided for @setKeysFromClipboard.
  ///
  /// In en, this message translates to:
  /// **'From the clipboard'**
  String get setKeysFromClipboard;

  /// No description provided for @setKeysImported.
  ///
  /// In en, this message translates to:
  /// **'Shortcuts imported.'**
  String get setKeysImported;

  /// No description provided for @setKeysNoShortcut.
  ///
  /// In en, this message translates to:
  /// **'no shortcut'**
  String get setKeysNoShortcut;

  /// No description provided for @setKeysOrSeparator.
  ///
  /// In en, this message translates to:
  /// **', or '**
  String get setKeysOrSeparator;

  /// No description provided for @setKeysRemoveTooltip.
  ///
  /// In en, this message translates to:
  /// **'Remove {key}'**
  String setKeysRemoveTooltip(String key);

  /// No description provided for @setKeysAddTooltip.
  ///
  /// In en, this message translates to:
  /// **'Add a shortcut for {action}'**
  String setKeysAddTooltip(String action);

  /// No description provided for @setKeysResetActionTooltip.
  ///
  /// In en, this message translates to:
  /// **'Reset {action} to default'**
  String setKeysResetActionTooltip(String action);

  /// No description provided for @setKeysInUseTitle.
  ///
  /// In en, this message translates to:
  /// **'Already in use'**
  String get setKeysInUseTitle;

  /// No description provided for @setKeysInUseBody.
  ///
  /// In en, this message translates to:
  /// **'{key} is used by {actions}. Use it here too?'**
  String setKeysInUseBody(String key, String actions);

  /// No description provided for @setKeysUseIt.
  ///
  /// In en, this message translates to:
  /// **'Use it'**
  String get setKeysUseIt;

  /// No description provided for @setKeysAdded.
  ///
  /// In en, this message translates to:
  /// **'{action}: {key} added.'**
  String setKeysAdded(String action, String key);

  /// No description provided for @setKeysRecordTitle.
  ///
  /// In en, this message translates to:
  /// **'New shortcut for {action}'**
  String setKeysRecordTitle(String action);

  /// No description provided for @setKeysPressNow.
  ///
  /// In en, this message translates to:
  /// **'Press the keys now.'**
  String get setKeysPressNow;

  /// No description provided for @shellMomentSavingAs.
  ///
  /// In en, this message translates to:
  /// **'Saving this moment as'**
  String get shellMomentSavingAs;

  /// No description provided for @shellMomentSaveAsQuestion.
  ///
  /// In en, this message translates to:
  /// **'Save this moment as?'**
  String get shellMomentSaveAsQuestion;

  /// No description provided for @shellTabNewTab.
  ///
  /// In en, this message translates to:
  /// **'New Tab'**
  String get shellTabNewTab;

  /// No description provided for @shellTabChart.
  ///
  /// In en, this message translates to:
  /// **'Chart'**
  String get shellTabChart;

  /// No description provided for @shellTabCase.
  ///
  /// In en, this message translates to:
  /// **'Case'**
  String get shellTabCase;

  /// No description provided for @shellTabPlanetarium.
  ///
  /// In en, this message translates to:
  /// **'Planetarium'**
  String get shellTabPlanetarium;

  /// No description provided for @shellTabTimeline.
  ///
  /// In en, this message translates to:
  /// **'Timeline'**
  String get shellTabTimeline;

  /// No description provided for @shellTabPatternSearch.
  ///
  /// In en, this message translates to:
  /// **'Pattern Search'**
  String get shellTabPatternSearch;

  /// No description provided for @shellTabSiderealLab.
  ///
  /// In en, this message translates to:
  /// **'Sidereal Lab'**
  String get shellTabSiderealLab;

  /// No description provided for @shellTabMassImport.
  ///
  /// In en, this message translates to:
  /// **'Mass Import'**
  String get shellTabMassImport;

  /// No description provided for @shellTabYearEphemeris.
  ///
  /// In en, this message translates to:
  /// **'Year Ephemeris'**
  String get shellTabYearEphemeris;

  /// No description provided for @shellTabZodiacalReleasing.
  ///
  /// In en, this message translates to:
  /// **'Zodiacal Releasing'**
  String get shellTabZodiacalReleasing;

  /// No description provided for @shellTabAstrocartography.
  ///
  /// In en, this message translates to:
  /// **'Astrocartography'**
  String get shellTabAstrocartography;

  /// No description provided for @shellTabLunations.
  ///
  /// In en, this message translates to:
  /// **'Lunations'**
  String get shellTabLunations;

  /// No description provided for @shellTabSkyCalendar.
  ///
  /// In en, this message translates to:
  /// **'Sky Calendar'**
  String get shellTabSkyCalendar;

  /// No description provided for @shellTabAppearance.
  ///
  /// In en, this message translates to:
  /// **'Appearance'**
  String get shellTabAppearance;

  /// No description provided for @shellTabChartDefaults.
  ///
  /// In en, this message translates to:
  /// **'Chart Defaults'**
  String get shellTabChartDefaults;

  /// No description provided for @shellTabBackupSync.
  ///
  /// In en, this message translates to:
  /// **'Backup & Sync'**
  String get shellTabBackupSync;

  /// No description provided for @casePresenterSlideLabel.
  ///
  /// In en, this message translates to:
  /// **'Slide {number} of {total}: {heading}'**
  String casePresenterSlideLabel(int number, int total, String heading);

  /// No description provided for @casePresenterScreenBlanked.
  ///
  /// In en, this message translates to:
  /// **'Screen blanked'**
  String get casePresenterScreenBlanked;

  /// No description provided for @casePresenterBlankedLabel.
  ///
  /// In en, this message translates to:
  /// **'Screen blanked. Press F to return.'**
  String get casePresenterBlankedLabel;

  /// No description provided for @casePresenterEmpty.
  ///
  /// In en, this message translates to:
  /// **'This document is empty'**
  String get casePresenterEmpty;

  /// No description provided for @casePresenterElapsed.
  ///
  /// In en, this message translates to:
  /// **'Elapsed {clock}'**
  String casePresenterElapsed(String clock);

  /// No description provided for @casePresenterSpeakerNotes.
  ///
  /// In en, this message translates to:
  /// **'Speaker notes'**
  String get casePresenterSpeakerNotes;

  /// No description provided for @casePresenterNoNotes.
  ///
  /// In en, this message translates to:
  /// **'None'**
  String get casePresenterNoNotes;

  /// No description provided for @casePresenterLastSlide.
  ///
  /// In en, this message translates to:
  /// **'Last slide'**
  String get casePresenterLastSlide;

  /// No description provided for @casePresenterNextSlide.
  ///
  /// In en, this message translates to:
  /// **'Next: {heading}'**
  String casePresenterNextSlide(String heading);

  /// No description provided for @casePresenterExitTooltip.
  ///
  /// In en, this message translates to:
  /// **'Exit presenter (Esc)'**
  String get casePresenterExitTooltip;

  /// No description provided for @casePresenterPrevTooltip.
  ///
  /// In en, this message translates to:
  /// **'Previous slide (Left arrow)'**
  String get casePresenterPrevTooltip;

  /// No description provided for @casePresenterNextTooltip.
  ///
  /// In en, this message translates to:
  /// **'Next slide (Right arrow)'**
  String get casePresenterNextTooltip;

  /// No description provided for @casePresenterShowTooltip.
  ///
  /// In en, this message translates to:
  /// **'Show slide (F)'**
  String get casePresenterShowTooltip;

  /// No description provided for @casePresenterBlankTooltip.
  ///
  /// In en, this message translates to:
  /// **'Blank screen (F)'**
  String get casePresenterBlankTooltip;

  /// No description provided for @chartContextPickerTitle.
  ///
  /// In en, this message translates to:
  /// **'Select Saved Vault Chart'**
  String get chartContextPickerTitle;

  /// No description provided for @chartContextPickerEmpty.
  ///
  /// In en, this message translates to:
  /// **'No saved charts in Vault yet. Try Live Sky Now or create a New Case.'**
  String get chartContextPickerEmpty;

  /// No description provided for @chartContextCustomTitle.
  ///
  /// In en, this message translates to:
  /// **'Custom Date, Time & City'**
  String get chartContextCustomTitle;

  /// No description provided for @chartContextMomentLabel.
  ///
  /// In en, this message translates to:
  /// **'Chart / Moment Label'**
  String get chartContextMomentLabel;

  /// No description provided for @chartContextCitySearchLabel.
  ///
  /// In en, this message translates to:
  /// **'Search Offline City (GeoNames)'**
  String get chartContextCitySearchLabel;

  /// No description provided for @chartContextCitySearchHint.
  ///
  /// In en, this message translates to:
  /// **'e.g. Varanasi, Athens, New York'**
  String get chartContextCitySearchHint;

  /// No description provided for @chartContextSearchCitiesTooltip.
  ///
  /// In en, this message translates to:
  /// **'Search cities'**
  String get chartContextSearchCitiesTooltip;

  /// No description provided for @chartContextLatLabel.
  ///
  /// In en, this message translates to:
  /// **'Lat (°)'**
  String get chartContextLatLabel;

  /// No description provided for @chartContextLonLabel.
  ///
  /// In en, this message translates to:
  /// **'Lon (°)'**
  String get chartContextLonLabel;

  /// No description provided for @chartContextApply.
  ///
  /// In en, this message translates to:
  /// **'Apply Context'**
  String get chartContextApply;

  /// No description provided for @chartContextBadgeVault.
  ///
  /// In en, this message translates to:
  /// **'VAULT'**
  String get chartContextBadgeVault;

  /// No description provided for @chartContextBadgeTab.
  ///
  /// In en, this message translates to:
  /// **'TAB'**
  String get chartContextBadgeTab;

  /// No description provided for @chartContextBadgeLiveSky.
  ///
  /// In en, this message translates to:
  /// **'LIVE SKY'**
  String get chartContextBadgeLiveSky;

  /// No description provided for @chartContextBadgeCustom.
  ///
  /// In en, this message translates to:
  /// **'CUSTOM'**
  String get chartContextBadgeCustom;

  /// No description provided for @chartContextBadgeChart.
  ///
  /// In en, this message translates to:
  /// **'CHART'**
  String get chartContextBadgeChart;

  /// No description provided for @setLinkNewTokenTitle.
  ///
  /// In en, this message translates to:
  /// **'New access token'**
  String get setLinkNewTokenTitle;

  /// No description provided for @setLinkTokenNameLabel.
  ///
  /// In en, this message translates to:
  /// **'Name'**
  String get setLinkTokenNameLabel;

  /// No description provided for @setLinkTokenNameHint.
  ///
  /// In en, this message translates to:
  /// **'e.g. Bitcoin script'**
  String get setLinkTokenNameHint;

  /// No description provided for @setLinkCreate.
  ///
  /// In en, this message translates to:
  /// **'Create'**
  String get setLinkCreate;

  /// No description provided for @setLinkTokenCreatedAnnounce.
  ///
  /// In en, this message translates to:
  /// **'Token created and copied. It will not be shown again.'**
  String get setLinkTokenCreatedAnnounce;

  /// No description provided for @setLinkCopyTokenTitle.
  ///
  /// In en, this message translates to:
  /// **'Copy your token now'**
  String get setLinkCopyTokenTitle;

  /// No description provided for @setLinkCopyTokenBody.
  ///
  /// In en, this message translates to:
  /// **'It is on your clipboard. PARABOLA keeps only a fingerprint of it, so it cannot show it again.'**
  String get setLinkCopyTokenBody;

  /// No description provided for @setLinkHeaderLocalApi.
  ///
  /// In en, this message translates to:
  /// **'LOCAL API'**
  String get setLinkHeaderLocalApi;

  /// No description provided for @setLinkEnabledTitle.
  ///
  /// In en, this message translates to:
  /// **'Let scripts and apps on this device connect'**
  String get setLinkEnabledTitle;

  /// No description provided for @setLinkEnabledOn.
  ///
  /// In en, this message translates to:
  /// **'On at http://127.0.0.1:{port}. Nothing outside this device can reach it.'**
  String setLinkEnabledOn(String port);

  /// No description provided for @setLinkEnabledOff.
  ///
  /// In en, this message translates to:
  /// **'Off. PARABOLA never connects out; scripts you run send data in.'**
  String get setLinkEnabledOff;

  /// No description provided for @setLinkHeaderTokens.
  ///
  /// In en, this message translates to:
  /// **'ACCESS TOKENS'**
  String get setLinkHeaderTokens;

  /// No description provided for @setLinkTokenScopes.
  ///
  /// In en, this message translates to:
  /// **'Can: {scopes}'**
  String setLinkTokenScopes(String scopes);

  /// No description provided for @setLinkRevokeTooltip.
  ///
  /// In en, this message translates to:
  /// **'Revoke {name}'**
  String setLinkRevokeTooltip(String name);

  /// No description provided for @setLinkRevokedAnnounce.
  ///
  /// In en, this message translates to:
  /// **'Revoked {name}.'**
  String setLinkRevokedAnnounce(String name);

  /// No description provided for @setLinkNewToken.
  ///
  /// In en, this message translates to:
  /// **'New token'**
  String get setLinkNewToken;

  /// No description provided for @setLinkNewTokenSubtitle.
  ///
  /// In en, this message translates to:
  /// **'One per script or app, with only what it needs'**
  String get setLinkNewTokenSubtitle;

  /// No description provided for @setLinkHeaderRules.
  ///
  /// In en, this message translates to:
  /// **'RULES'**
  String get setLinkHeaderRules;

  /// No description provided for @setLinkDeleteRuleTooltip.
  ///
  /// In en, this message translates to:
  /// **'Delete rule {name}'**
  String setLinkDeleteRuleTooltip(String name);

  /// No description provided for @setLinkHeaderSeries.
  ///
  /// In en, this message translates to:
  /// **'DATA FROM SCRIPTS'**
  String get setLinkHeaderSeries;

  /// No description provided for @setLinkSeriesPoints.
  ///
  /// In en, this message translates to:
  /// **'{count} points'**
  String setLinkSeriesPoints(int count);

  /// No description provided for @setDeleteNamedTooltip.
  ///
  /// In en, this message translates to:
  /// **'Delete {name}'**
  String setDeleteNamedTooltip(String name);

  /// No description provided for @setLinkHeaderAlerts.
  ///
  /// In en, this message translates to:
  /// **'RECENT ALERTS'**
  String get setLinkHeaderAlerts;

  /// No description provided for @setLinkTryIt.
  ///
  /// In en, this message translates to:
  /// **'Try it'**
  String get setLinkTryIt;

  /// No description provided for @setLinkCopyExample.
  ///
  /// In en, this message translates to:
  /// **'Copy example'**
  String get setLinkCopyExample;

  /// No description provided for @setLinkExampleCopied.
  ///
  /// In en, this message translates to:
  /// **'Example copied.'**
  String get setLinkExampleCopied;

  /// No description provided for @setLinkReference.
  ///
  /// In en, this message translates to:
  /// **'Full reference: docs/LINK_API.md. A Bitcoin example that relates prices to transits to its genesis chart is in examples/link/.'**
  String get setLinkReference;

  /// No description provided for @caseDocUntitled.
  ///
  /// In en, this message translates to:
  /// **'Untitled Document'**
  String get caseDocUntitled;

  /// No description provided for @caseDocHtmlCopied.
  ///
  /// In en, this message translates to:
  /// **'HTML copied to the clipboard'**
  String get caseDocHtmlCopied;

  /// No description provided for @caseDocHtmlCopiedSaved.
  ///
  /// In en, this message translates to:
  /// **'HTML copied and saved to {path}'**
  String caseDocHtmlCopiedSaved(String path);

  /// No description provided for @caseDocInsertChart.
  ///
  /// In en, this message translates to:
  /// **'Insert chart'**
  String get caseDocInsertChart;

  /// No description provided for @caseDocInsertSheet.
  ///
  /// In en, this message translates to:
  /// **'Insert sheet'**
  String get caseDocInsertSheet;

  /// No description provided for @caseDocInsertDoc.
  ///
  /// In en, this message translates to:
  /// **'Insert doc'**
  String get caseDocInsertDoc;

  /// No description provided for @caseDocSaveFailed.
  ///
  /// In en, this message translates to:
  /// **'Could not save the document'**
  String get caseDocSaveFailed;

  /// No description provided for @caseDocSaved.
  ///
  /// In en, this message translates to:
  /// **'Document saved'**
  String get caseDocSaved;

  /// No description provided for @caseDocBodyHint.
  ///
  /// In en, this message translates to:
  /// **'# Heading\n\nWrite here. **bold**, *italic*, - lists, > quotes.\nInsert a chart or sheet from the toolbar to embed it.'**
  String get caseDocBodyHint;

  /// No description provided for @caseDocDiscardTitle.
  ///
  /// In en, this message translates to:
  /// **'Discard unsaved changes?'**
  String get caseDocDiscardTitle;

  /// No description provided for @caseDocKeepEditing.
  ///
  /// In en, this message translates to:
  /// **'Keep editing'**
  String get caseDocKeepEditing;

  /// No description provided for @caseDocDiscard.
  ///
  /// In en, this message translates to:
  /// **'Discard'**
  String get caseDocDiscard;

  /// No description provided for @caseDocTitleHint.
  ///
  /// In en, this message translates to:
  /// **'Document title'**
  String get caseDocTitleHint;

  /// No description provided for @caseDocUnpinTooltip.
  ///
  /// In en, this message translates to:
  /// **'Unpin from top'**
  String get caseDocUnpinTooltip;

  /// No description provided for @caseDocPinTooltip.
  ///
  /// In en, this message translates to:
  /// **'Pin to top'**
  String get caseDocPinTooltip;

  /// No description provided for @caseDocPreviewTooltip.
  ///
  /// In en, this message translates to:
  /// **'Preview'**
  String get caseDocPreviewTooltip;

  /// No description provided for @caseDocCopyMarkdownTooltip.
  ///
  /// In en, this message translates to:
  /// **'Copy as Markdown'**
  String get caseDocCopyMarkdownTooltip;

  /// No description provided for @caseDocCopiedMarkdown.
  ///
  /// In en, this message translates to:
  /// **'Copied as Markdown'**
  String get caseDocCopiedMarkdown;

  /// No description provided for @caseDocPresentTooltip.
  ///
  /// In en, this message translates to:
  /// **'Present'**
  String get caseDocPresentTooltip;

  /// No description provided for @caseDocCourseTooltip.
  ///
  /// In en, this message translates to:
  /// **'Course view'**
  String get caseDocCourseTooltip;

  /// No description provided for @caseDocExportHtmlTooltip.
  ///
  /// In en, this message translates to:
  /// **'Export HTML'**
  String get caseDocExportHtmlTooltip;

  /// No description provided for @caseDocToolHeading.
  ///
  /// In en, this message translates to:
  /// **'Heading'**
  String get caseDocToolHeading;

  /// No description provided for @caseDocToolBold.
  ///
  /// In en, this message translates to:
  /// **'Bold'**
  String get caseDocToolBold;

  /// No description provided for @caseDocToolItalic.
  ///
  /// In en, this message translates to:
  /// **'Italic'**
  String get caseDocToolItalic;

  /// No description provided for @caseDocToolBulleted.
  ///
  /// In en, this message translates to:
  /// **'Bulleted list'**
  String get caseDocToolBulleted;

  /// No description provided for @caseDocToolNumbered.
  ///
  /// In en, this message translates to:
  /// **'Numbered list'**
  String get caseDocToolNumbered;

  /// No description provided for @caseDocToolQuote.
  ///
  /// In en, this message translates to:
  /// **'Quote'**
  String get caseDocToolQuote;

  /// No description provided for @caseDocToolDivider.
  ///
  /// In en, this message translates to:
  /// **'Divider'**
  String get caseDocToolDivider;

  /// No description provided for @caseDocChartButton.
  ///
  /// In en, this message translates to:
  /// **'Chart'**
  String get caseDocChartButton;

  /// No description provided for @caseDocSheetButton.
  ///
  /// In en, this message translates to:
  /// **'Sheet'**
  String get caseDocSheetButton;

  /// No description provided for @caseDocInsertLesson.
  ///
  /// In en, this message translates to:
  /// **'Insert lesson'**
  String get caseDocInsertLesson;

  /// No description provided for @caseDocUntitledShort.
  ///
  /// In en, this message translates to:
  /// **'Untitled'**
  String get caseDocUntitledShort;

  /// No description provided for @caseDocWordCount.
  ///
  /// In en, this message translates to:
  /// **'{count, plural, other{{count} words}}'**
  String caseDocWordCount(int count);

  /// No description provided for @caseDocWordCountUnsaved.
  ///
  /// In en, this message translates to:
  /// **'{words} · unsaved'**
  String caseDocWordCountUnsaved(String words);

  /// No description provided for @caseDocMissingChart.
  ///
  /// In en, this message translates to:
  /// **'Missing chart ({id})'**
  String caseDocMissingChart(String id);

  /// No description provided for @caseDocChartSemantics.
  ///
  /// In en, this message translates to:
  /// **'Chart: {label}. {when}. {facts}'**
  String caseDocChartSemantics(String label, String when, String facts);

  /// No description provided for @caseDocLesson.
  ///
  /// In en, this message translates to:
  /// **'Lesson'**
  String get caseDocLesson;

  /// No description provided for @caseDocMissingSheet.
  ///
  /// In en, this message translates to:
  /// **'Missing sheet ({id})'**
  String caseDocMissingSheet(String id);

  /// No description provided for @caseDocMoreRows.
  ///
  /// In en, this message translates to:
  /// **'… {count} more rows in the sheet'**
  String caseDocMoreRows(int count);

  /// No description provided for @toolKbRemoveFactoidTooltip.
  ///
  /// In en, this message translates to:
  /// **'Remove Contributed Factoid'**
  String get toolKbRemoveFactoidTooltip;

  /// No description provided for @toolKbPublicDomainPlateCredit.
  ///
  /// In en, this message translates to:
  /// **'Public Domain Plate • {credit}'**
  String toolKbPublicDomainPlateCredit(Object credit);

  /// No description provided for @toolKbCloseFullscreenTooltip.
  ///
  /// In en, this message translates to:
  /// **'Close Fullscreen'**
  String get toolKbCloseFullscreenTooltip;

  /// No description provided for @toolKbNasaImagery.
  ///
  /// In en, this message translates to:
  /// **'NASA Imagery'**
  String get toolKbNasaImagery;

  /// No description provided for @toolKbPublicDomainPlate.
  ///
  /// In en, this message translates to:
  /// **'Public Domain Plate'**
  String get toolKbPublicDomainPlate;

  /// No description provided for @toolKbNasaPhotoSemantics.
  ///
  /// In en, this message translates to:
  /// **'NASA Public Domain photography: {title} ({id})'**
  String toolKbNasaPhotoSemantics(Object title, Object id);

  /// No description provided for @toolKbIllustrationSemantics.
  ///
  /// In en, this message translates to:
  /// **'Public Domain illustration: {title} ({id})'**
  String toolKbIllustrationSemantics(Object title, Object id);

  /// No description provided for @toolKbArchive.
  ///
  /// In en, this message translates to:
  /// **'Archive'**
  String get toolKbArchive;

  /// No description provided for @toolKbNasaPublicDomain.
  ///
  /// In en, this message translates to:
  /// **'NASA Public Domain'**
  String get toolKbNasaPublicDomain;

  /// No description provided for @toolKbEditEntryTooltip.
  ///
  /// In en, this message translates to:
  /// **'Edit Entry'**
  String get toolKbEditEntryTooltip;

  /// No description provided for @toolKbDeleteEntryTooltip.
  ///
  /// In en, this message translates to:
  /// **'Delete Entry'**
  String get toolKbDeleteEntryTooltip;

  /// No description provided for @toolKbDeleteEntryTitle.
  ///
  /// In en, this message translates to:
  /// **'Delete Knowledgebase Entry?'**
  String get toolKbDeleteEntryTitle;

  /// No description provided for @toolKbDeleteEntryMessage.
  ///
  /// In en, this message translates to:
  /// **'Delete \"{title}\" from your personal Knowledgebase?'**
  String toolKbDeleteEntryMessage(Object title);

  /// No description provided for @toolKbDeletedEntry.
  ///
  /// In en, this message translates to:
  /// **'Deleted \"{title}\"'**
  String toolKbDeletedEntry(Object title);

  /// No description provided for @toolKbNasaPortal.
  ///
  /// In en, this message translates to:
  /// **'NASA Portal'**
  String get toolKbNasaPortal;

  /// No description provided for @toolKbSourcePlate.
  ///
  /// In en, this message translates to:
  /// **'Source Plate'**
  String get toolKbSourcePlate;

  /// No description provided for @toolKbMyContribution.
  ///
  /// In en, this message translates to:
  /// **'MY CONTRIBUTION'**
  String get toolKbMyContribution;

  /// No description provided for @toolKbAgeLabel.
  ///
  /// In en, this message translates to:
  /// **'Age {age}'**
  String toolKbAgeLabel(Object age);

  /// No description provided for @toolKbBirthZero.
  ///
  /// In en, this message translates to:
  /// **'Birth (0)'**
  String get toolKbBirthZero;

  /// No description provided for @toolKbEntryNotesHeading.
  ///
  /// In en, this message translates to:
  /// **'ENTRY NOTES & CONTENT'**
  String get toolKbEntryNotesHeading;

  /// No description provided for @toolKbPracticalNotesHeading.
  ///
  /// In en, this message translates to:
  /// **'PRACTICAL / STUDY NOTES'**
  String get toolKbPracticalNotesHeading;

  /// No description provided for @toolKbChartApplicationHeading.
  ///
  /// In en, this message translates to:
  /// **'CHART APPLICATION & STUDY NOTES'**
  String get toolKbChartApplicationHeading;

  /// No description provided for @toolKbAllLenses.
  ///
  /// In en, this message translates to:
  /// **'All Lenses'**
  String get toolKbAllLenses;

  /// No description provided for @toolKbNoFactoids.
  ///
  /// In en, this message translates to:
  /// **'No tradition factoids yet. Tap \"Add Factoid\" to contribute one under any tradition lens.'**
  String get toolKbNoFactoids;

  /// No description provided for @toolKbFactoidsHidden.
  ///
  /// In en, this message translates to:
  /// **'{count, plural, other{{count} factoid(s) hidden by active tradition lenses.}}'**
  String toolKbFactoidsHidden(num count);

  /// No description provided for @toolKbRunPatternButton.
  ///
  /// In en, this message translates to:
  /// **'RUN THIS PATTERN ACROSS ALL OF TIME'**
  String get toolKbRunPatternButton;

  /// No description provided for @toolKbRelatedHeading.
  ///
  /// In en, this message translates to:
  /// **'RELATED KNOWLEDGEBASE ENTRIES'**
  String get toolKbRelatedHeading;

  /// No description provided for @toolKbSourcesHeading.
  ///
  /// In en, this message translates to:
  /// **'SOURCES & ATTRIBUTION'**
  String get toolKbSourcesHeading;

  /// No description provided for @toolKbEnterRange.
  ///
  /// In en, this message translates to:
  /// **'Enter {min}–{max}'**
  String toolKbEnterRange(Object min, Object max);

  /// No description provided for @toolKbJumpToAgeHint.
  ///
  /// In en, this message translates to:
  /// **'Jump to Age (0–{max})'**
  String toolKbJumpToAgeHint(Object max);

  /// No description provided for @toolKbAllSigns360.
  ///
  /// In en, this message translates to:
  /// **'All Signs (360)'**
  String get toolKbAllSigns360;

  /// No description provided for @toolKbSabianDegreeHint.
  ///
  /// In en, this message translates to:
  /// **'Degree 1–30 in {sign}'**
  String toolKbSabianDegreeHint(Object sign);

  /// No description provided for @toolKbAboutSabian.
  ///
  /// In en, this message translates to:
  /// **'About Sabian Symbols'**
  String get toolKbAboutSabian;

  /// No description provided for @toolKbNoEntriesMatch.
  ///
  /// In en, this message translates to:
  /// **'No entries match the current tradition lenses or filters.'**
  String get toolKbNoEntriesMatch;

  /// No description provided for @toolKbActivateAllLenses.
  ///
  /// In en, this message translates to:
  /// **'Activate All Lenses'**
  String get toolKbActivateAllLenses;

  /// No description provided for @toolKbAddCustomEntry.
  ///
  /// In en, this message translates to:
  /// **'Add Custom Entry'**
  String get toolKbAddCustomEntry;

  /// No description provided for @toolKbMyNote.
  ///
  /// In en, this message translates to:
  /// **'MY NOTE'**
  String get toolKbMyNote;

  /// No description provided for @toolExperimentalBadge.
  ///
  /// In en, this message translates to:
  /// **'EXPERIMENTAL'**
  String get toolExperimentalBadge;

  /// No description provided for @toolExpHumanDesignBlurb.
  ///
  /// In en, this message translates to:
  /// **'An experimental lens adds Human Design readings next to the astrology. It is a separate system and is labelled as such.'**
  String get toolExpHumanDesignBlurb;

  /// No description provided for @toolExpHumanDesignTurnOn.
  ///
  /// In en, this message translates to:
  /// **'Turn on the Human Design lens'**
  String get toolExpHumanDesignTurnOn;

  /// No description provided for @toolExpHumanDesignTurnOff.
  ///
  /// In en, this message translates to:
  /// **'Turn off the Human Design lens'**
  String get toolExpHumanDesignTurnOff;

  /// No description provided for @toolExpHumanDesignOnMessage.
  ///
  /// In en, this message translates to:
  /// **'The Human Design lens is on.'**
  String get toolExpHumanDesignOnMessage;

  /// No description provided for @toolExpHumanDesignOffMessage.
  ///
  /// In en, this message translates to:
  /// **'The Human Design lens is off.'**
  String get toolExpHumanDesignOffMessage;

  /// No description provided for @toolExpTarotBlurb.
  ///
  /// In en, this message translates to:
  /// **'An optional lens adds the Golden Dawn tarot correspondences: tables of the trumps, the 36 decan cards and the court cards, and the matching card on decan, sign and planet articles. Tarot is a separate system and is labelled as such.'**
  String get toolExpTarotBlurb;

  /// No description provided for @toolExpTarotTurnOn.
  ///
  /// In en, this message translates to:
  /// **'Turn on the Tarot lens'**
  String get toolExpTarotTurnOn;

  /// No description provided for @toolExpTarotTurnOff.
  ///
  /// In en, this message translates to:
  /// **'Turn off the Tarot lens'**
  String get toolExpTarotTurnOff;

  /// No description provided for @toolExpTarotOnMessage.
  ///
  /// In en, this message translates to:
  /// **'The Tarot lens is on.'**
  String get toolExpTarotOnMessage;

  /// No description provided for @toolExpTarotOffMessage.
  ///
  /// In en, this message translates to:
  /// **'The Tarot lens is off.'**
  String get toolExpTarotOffMessage;

  /// No description provided for @chartTabsOpenNewTitle.
  ///
  /// In en, this message translates to:
  /// **'Open New Chart Tab'**
  String get chartTabsOpenNewTitle;

  /// No description provided for @chartTabsCurrentSkyNow.
  ///
  /// In en, this message translates to:
  /// **'Current Sky (Now)'**
  String get chartTabsCurrentSkyNow;

  /// No description provided for @chartTabsCurrentSkyCaseHint.
  ///
  /// In en, this message translates to:
  /// **'Opens unsaved transit/moment tab or save into case'**
  String get chartTabsCurrentSkyCaseHint;

  /// No description provided for @chartTabsCurrentSkyScratchHint.
  ///
  /// In en, this message translates to:
  /// **'Opens in a new unsaved scratch tab'**
  String get chartTabsCurrentSkyScratchHint;

  /// No description provided for @chartTabsMassImport.
  ///
  /// In en, this message translates to:
  /// **'Mass Import / Paste / AI Extract'**
  String get chartTabsMassImport;

  /// No description provided for @chartTabsMassImportHint.
  ///
  /// In en, this message translates to:
  /// **'Import from rival apps, URLs, or text into tabs'**
  String get chartTabsMassImportHint;

  /// No description provided for @chartTabsChartsInCase.
  ///
  /// In en, this message translates to:
  /// **'CHARTS IN THIS CASE'**
  String get chartTabsChartsInCase;

  /// No description provided for @chartTabsOpenTabsTitle.
  ///
  /// In en, this message translates to:
  /// **'Open Chart Tabs ({count})'**
  String chartTabsOpenTabsTitle(int count);

  /// No description provided for @chartTabsSavedIn.
  ///
  /// In en, this message translates to:
  /// **'Saved in {caseTitle}'**
  String chartTabsSavedIn(String caseTitle);

  /// No description provided for @chartTabsCaseFallback.
  ///
  /// In en, this message translates to:
  /// **'Case'**
  String get chartTabsCaseFallback;

  /// No description provided for @chartTabsUnsavedTab.
  ///
  /// In en, this message translates to:
  /// **'Unsaved chart tab'**
  String get chartTabsUnsavedTab;

  /// No description provided for @chartTabsCloseTab.
  ///
  /// In en, this message translates to:
  /// **'Close tab'**
  String get chartTabsCloseTab;

  /// No description provided for @chartTabsCaseSubtitle.
  ///
  /// In en, this message translates to:
  /// **'Case: {caseTitle}'**
  String chartTabsCaseSubtitle(String caseTitle);

  /// No description provided for @chartTabsScratchWorkspace.
  ///
  /// In en, this message translates to:
  /// **'Unsaved Scratch Workspace'**
  String get chartTabsScratchWorkspace;

  /// No description provided for @chartTabsTitle.
  ///
  /// In en, this message translates to:
  /// **'Chart Tabs'**
  String get chartTabsTitle;

  /// No description provided for @chartTabsMoveAttach.
  ///
  /// In en, this message translates to:
  /// **'Move / Attach / Unattach'**
  String get chartTabsMoveAttach;

  /// No description provided for @chartTabsSaveToCase.
  ///
  /// In en, this message translates to:
  /// **'Save Chart to Case'**
  String get chartTabsSaveToCase;

  /// No description provided for @chartTabsSwitchTooltip.
  ///
  /// In en, this message translates to:
  /// **'Switch open chart tabs ({count})'**
  String chartTabsSwitchTooltip(int count);

  /// No description provided for @chartTabsOpenNewTooltip.
  ///
  /// In en, this message translates to:
  /// **'Open new chart tab'**
  String get chartTabsOpenNewTooltip;

  /// No description provided for @chartTabsNoneOpen.
  ///
  /// In en, this message translates to:
  /// **'No chart tabs open.'**
  String get chartTabsNoneOpen;

  /// No description provided for @chartTabsOpenTab.
  ///
  /// In en, this message translates to:
  /// **'Open Chart Tab'**
  String get chartTabsOpenTab;

  /// No description provided for @shellAssignTabGroupTitle.
  ///
  /// In en, this message translates to:
  /// **'Assign Tab Group'**
  String get shellAssignTabGroupTitle;

  /// No description provided for @shellGroupNameLabel.
  ///
  /// In en, this message translates to:
  /// **'Group Name (leave blank to clear)'**
  String get shellGroupNameLabel;

  /// No description provided for @shellGroupNameHint.
  ///
  /// In en, this message translates to:
  /// **'e.g. Case Study, Transits, Synod'**
  String get shellGroupNameHint;

  /// No description provided for @shellClearGroup.
  ///
  /// In en, this message translates to:
  /// **'Clear Group'**
  String get shellClearGroup;

  /// No description provided for @shellApply.
  ///
  /// In en, this message translates to:
  /// **'Apply'**
  String get shellApply;

  /// No description provided for @shellBiwheelNeedsAnotherTab.
  ///
  /// In en, this message translates to:
  /// **'Open another chart tab first to compare in a Biwheel.'**
  String get shellBiwheelNeedsAnotherTab;

  /// No description provided for @shellCompareWith.
  ///
  /// In en, this message translates to:
  /// **'Compare \"{title}\" with...'**
  String shellCompareWith(String title);

  /// No description provided for @shellDuplicateTab.
  ///
  /// In en, this message translates to:
  /// **'Duplicate Tab'**
  String get shellDuplicateTab;

  /// No description provided for @shellUnpinTab.
  ///
  /// In en, this message translates to:
  /// **'Unpin Tab'**
  String get shellUnpinTab;

  /// No description provided for @shellPinTab.
  ///
  /// In en, this message translates to:
  /// **'Pin Tab'**
  String get shellPinTab;

  /// No description provided for @shellEditTabGroup.
  ///
  /// In en, this message translates to:
  /// **'Assign / Edit Tab Group'**
  String get shellEditTabGroup;

  /// No description provided for @shellUnlinkEpochSync.
  ///
  /// In en, this message translates to:
  /// **'Unlink Epoch Time Sync'**
  String get shellUnlinkEpochSync;

  /// No description provided for @shellLinkEpochSync.
  ///
  /// In en, this message translates to:
  /// **'Link Epoch Time Across Panes'**
  String get shellLinkEpochSync;

  /// No description provided for @shellLinkEpochSyncHint.
  ///
  /// In en, this message translates to:
  /// **'Scrubbing/winding one linked chart updates sibling linked charts'**
  String get shellLinkEpochSyncHint;

  /// No description provided for @shellOpenInSplitView.
  ///
  /// In en, this message translates to:
  /// **'Open Alongside in Split View'**
  String get shellOpenInSplitView;

  /// No description provided for @shellCompareInBiwheel.
  ///
  /// In en, this message translates to:
  /// **'Compare in Biwheel...'**
  String get shellCompareInBiwheel;

  /// No description provided for @shellPopOutWindow.
  ///
  /// In en, this message translates to:
  /// **'Pop Out to New Desktop Window'**
  String get shellPopOutWindow;

  /// No description provided for @shellMoveTabLeft.
  ///
  /// In en, this message translates to:
  /// **'Move Tab Left'**
  String get shellMoveTabLeft;

  /// No description provided for @shellMoveTabRight.
  ///
  /// In en, this message translates to:
  /// **'Move Tab Right'**
  String get shellMoveTabRight;

  /// No description provided for @shellCloseTab.
  ///
  /// In en, this message translates to:
  /// **'Close Tab'**
  String get shellCloseTab;

  /// No description provided for @shellCloseOtherTabs.
  ///
  /// In en, this message translates to:
  /// **'Close Other Unpinned Tabs'**
  String get shellCloseOtherTabs;

  /// No description provided for @shellWorkspaceTabsCount.
  ///
  /// In en, this message translates to:
  /// **'Workspace Tabs ({count})'**
  String shellWorkspaceTabsCount(int count);

  /// No description provided for @shellTabOptions.
  ///
  /// In en, this message translates to:
  /// **'Tab options'**
  String get shellTabOptions;

  /// No description provided for @shellCloseTabTooltip.
  ///
  /// In en, this message translates to:
  /// **'Close tab'**
  String get shellCloseTabTooltip;

  /// No description provided for @shellRecentlyClosedHeading.
  ///
  /// In en, this message translates to:
  /// **'RECENTLY CLOSED'**
  String get shellRecentlyClosedHeading;

  /// No description provided for @shellReopen.
  ///
  /// In en, this message translates to:
  /// **'Reopen'**
  String get shellReopen;

  /// No description provided for @shellToggleSplitView.
  ///
  /// In en, this message translates to:
  /// **'Toggle Split View'**
  String get shellToggleSplitView;

  /// No description provided for @shellAllTabsTooltip.
  ///
  /// In en, this message translates to:
  /// **'All Tabs & Recently Closed ({count})'**
  String shellAllTabsTooltip(int count);

  /// No description provided for @shellOpenNewWindow.
  ///
  /// In en, this message translates to:
  /// **'Open New Desktop Window'**
  String get shellOpenNewWindow;

  /// No description provided for @shellNewWindow.
  ///
  /// In en, this message translates to:
  /// **'New Window'**
  String get shellNewWindow;

  /// No description provided for @shellSplitBanner.
  ///
  /// In en, this message translates to:
  /// **'Split: {left}  |  {right}'**
  String shellSplitBanner(String left, String right);

  /// No description provided for @shellBiwheel.
  ///
  /// In en, this message translates to:
  /// **'Biwheel'**
  String get shellBiwheel;

  /// No description provided for @shellSyncPanesTooltip.
  ///
  /// In en, this message translates to:
  /// **'Sync epoch winding across both panes'**
  String get shellSyncPanesTooltip;

  /// No description provided for @shellSwapPanes.
  ///
  /// In en, this message translates to:
  /// **'Swap Left & Right Panes'**
  String get shellSwapPanes;

  /// No description provided for @shellExitSplitView.
  ///
  /// In en, this message translates to:
  /// **'Exit Split View'**
  String get shellExitSplitView;

  /// No description provided for @shellNewTabLiveSky.
  ///
  /// In en, this message translates to:
  /// **'Live Sky Chart'**
  String get shellNewTabLiveSky;

  /// No description provided for @shellNewTabLiveSkySub.
  ///
  /// In en, this message translates to:
  /// **'Current UTC sky wheel & transits'**
  String get shellNewTabLiveSkySub;

  /// No description provided for @shellNewTabCastChart.
  ///
  /// In en, this message translates to:
  /// **'Cast New Chart'**
  String get shellNewTabCastChart;

  /// No description provided for @shellNewTabCastChartSub.
  ///
  /// In en, this message translates to:
  /// **'Natal, event, horary or sparse date'**
  String get shellNewTabCastChartSub;

  /// No description provided for @shellNewTabCasesVault.
  ///
  /// In en, this message translates to:
  /// **'Cases Vault'**
  String get shellNewTabCasesVault;

  /// No description provided for @shellNewTabCasesVaultSub.
  ///
  /// In en, this message translates to:
  /// **'Browse all saved subjects & files'**
  String get shellNewTabCasesVaultSub;

  /// No description provided for @shellNewTabPlanetarium.
  ///
  /// In en, this message translates to:
  /// **'Live Planetarium'**
  String get shellNewTabPlanetarium;

  /// No description provided for @shellNewTabPlanetariumSub.
  ///
  /// In en, this message translates to:
  /// **'Local horizon, alt/az & bodies'**
  String get shellNewTabPlanetariumSub;

  /// No description provided for @shellNewTabTimeline.
  ///
  /// In en, this message translates to:
  /// **'Timeline Scrubber'**
  String get shellNewTabTimeline;

  /// No description provided for @shellNewTabTimelineSub.
  ///
  /// In en, this message translates to:
  /// **'Peak ZR, transits & progressions'**
  String get shellNewTabTimelineSub;

  /// No description provided for @shellNewTabSkyCalendarSub.
  ///
  /// In en, this message translates to:
  /// **'Stations, ingresses & Moons by month; export .ics'**
  String get shellNewTabSkyCalendarSub;

  /// No description provided for @shellNewTabPatternsSub.
  ///
  /// In en, this message translates to:
  /// **'Exact synods, stations & signatures'**
  String get shellNewTabPatternsSub;

  /// No description provided for @shellNewTabMassImportSub.
  ///
  /// In en, this message translates to:
  /// **'Import AAF, Astro.com, Solar Fire, URLs'**
  String get shellNewTabMassImportSub;

  /// No description provided for @shellNewTabKbSub.
  ///
  /// In en, this message translates to:
  /// **'Houses, dignities, profections & firdaria'**
  String get shellNewTabKbSub;

  /// No description provided for @shellNewTabSiderealSub.
  ///
  /// In en, this message translates to:
  /// **'Precession, ayanamsha & benchmarks'**
  String get shellNewTabSiderealSub;

  /// No description provided for @shellNewTabHeading.
  ///
  /// In en, this message translates to:
  /// **'PARABOLA WORKSPACE • NEW TAB'**
  String get shellNewTabHeading;

  /// No description provided for @shellRecentlyClosedTabsHeading.
  ///
  /// In en, this message translates to:
  /// **'RECENTLY CLOSED TABS'**
  String get shellRecentlyClosedTabsHeading;

  /// No description provided for @shellRecentCasesHeading.
  ///
  /// In en, this message translates to:
  /// **'RECENT CASES'**
  String get shellRecentCasesHeading;

  /// No description provided for @shellRecentCaseSubtitle.
  ///
  /// In en, this message translates to:
  /// **'{category} • {count} chart(s)'**
  String shellRecentCaseSubtitle(String category, int count);

  /// No description provided for @shellOpenCaseInNewWindow.
  ///
  /// In en, this message translates to:
  /// **'Open Case in New Window'**
  String get shellOpenCaseInNewWindow;

  /// No description provided for @featCirclesRingInner.
  ///
  /// In en, this message translates to:
  /// **'Inner circle'**
  String get featCirclesRingInner;

  /// No description provided for @featCirclesRingClose.
  ///
  /// In en, this message translates to:
  /// **'Close'**
  String get featCirclesRingClose;

  /// No description provided for @featCirclesRingWider.
  ///
  /// In en, this message translates to:
  /// **'Wider'**
  String get featCirclesRingWider;

  /// No description provided for @featCirclesUnnamed.
  ///
  /// In en, this message translates to:
  /// **'Unnamed'**
  String get featCirclesUnnamed;

  /// No description provided for @featCirclesNobodyYetShort.
  ///
  /// In en, this message translates to:
  /// **'nobody yet'**
  String get featCirclesNobodyYetShort;

  /// No description provided for @featCirclesRingSummary.
  ///
  /// In en, this message translates to:
  /// **'{ring}: {names}.'**
  String featCirclesRingSummary(Object ring, Object names);

  /// No description provided for @featCirclesAspect.
  ///
  /// In en, this message translates to:
  /// **'your {bodyA} {aspect} {name}\'s {bodyB}'**
  String featCirclesAspect(
    Object bodyA,
    Object aspect,
    Object name,
    Object bodyB,
  );

  /// No description provided for @featCirclesSaveFailed.
  ///
  /// In en, this message translates to:
  /// **'Could not save the change to {name}.'**
  String featCirclesSaveFailed(Object name);

  /// No description provided for @featCirclesRemoved.
  ///
  /// In en, this message translates to:
  /// **'{name} removed from your circles.'**
  String featCirclesRemoved(Object name);

  /// No description provided for @featCirclesMoved.
  ///
  /// In en, this message translates to:
  /// **'{name} moved to {ring}.'**
  String featCirclesMoved(Object name, Object ring);

  /// No description provided for @featCirclesEveryoneAdded.
  ///
  /// In en, this message translates to:
  /// **'Everyone saved is already in your circles. Add a person first.'**
  String get featCirclesEveryoneAdded;

  /// No description provided for @featCirclesAddTitle.
  ///
  /// In en, this message translates to:
  /// **'Add to your circles'**
  String get featCirclesAddTitle;

  /// No description provided for @featCirclesWhichCircle.
  ///
  /// In en, this message translates to:
  /// **'Which circle for {name}?'**
  String featCirclesWhichCircle(Object name);

  /// No description provided for @featCirclesMoveOrRemove.
  ///
  /// In en, this message translates to:
  /// **'Move or remove {name}'**
  String featCirclesMoveOrRemove(Object name);

  /// No description provided for @featCirclesMoveTo.
  ///
  /// In en, this message translates to:
  /// **'Move to {ring}'**
  String featCirclesMoveTo(Object ring);

  /// No description provided for @featCirclesRemove.
  ///
  /// In en, this message translates to:
  /// **'Remove from circles'**
  String get featCirclesRemove;

  /// No description provided for @featCirclesYouAnd.
  ///
  /// In en, this message translates to:
  /// **'You and {name}'**
  String featCirclesYouAnd(Object name);

  /// No description provided for @featCirclesCompatibility.
  ///
  /// In en, this message translates to:
  /// **'Compatibility {score}/100 — {verdict}'**
  String featCirclesCompatibility(Object score, Object verdict);

  /// No description provided for @featCirclesWhereCross.
  ///
  /// In en, this message translates to:
  /// **'Where your charts cross'**
  String get featCirclesWhereCross;

  /// No description provided for @featCirclesNoCross.
  ///
  /// In en, this message translates to:
  /// **'No close cross-aspects.'**
  String get featCirclesNoCross;

  /// No description provided for @featCirclesAspectOrb.
  ///
  /// In en, this message translates to:
  /// **'{aspect}, orb {orb}°'**
  String featCirclesAspectOrb(Object aspect, Object orb);

  /// No description provided for @featCirclesDependsOnBirthTime.
  ///
  /// In en, this message translates to:
  /// **' (depends on birth time)'**
  String get featCirclesDependsOnBirthTime;

  /// No description provided for @featCirclesActiveNow.
  ///
  /// In en, this message translates to:
  /// **'Active now for you both'**
  String get featCirclesActiveNow;

  /// No description provided for @featCirclesNoSharedTransit.
  ///
  /// In en, this message translates to:
  /// **'No transit is touching both charts right now.'**
  String get featCirclesNoSharedTransit;

  /// No description provided for @featCirclesOpenSynastry.
  ///
  /// In en, this message translates to:
  /// **'Open synastry biwheel'**
  String get featCirclesOpenSynastry;

  /// No description provided for @featCirclesSharedTransit.
  ///
  /// In en, this message translates to:
  /// **'Transiting {body}: {mine} for you, {theirs} for {name}'**
  String featCirclesSharedTransit(
    Object body,
    Object mine,
    Object theirs,
    Object name,
  );

  /// No description provided for @featCirclesTitle.
  ///
  /// In en, this message translates to:
  /// **'Circles'**
  String get featCirclesTitle;

  /// No description provided for @featCirclesAddPerson.
  ///
  /// In en, this message translates to:
  /// **'Add a person'**
  String get featCirclesAddPerson;

  /// No description provided for @featCirclesList.
  ///
  /// In en, this message translates to:
  /// **'List'**
  String get featCirclesList;

  /// No description provided for @featCirclesDiagram.
  ///
  /// In en, this message translates to:
  /// **'Diagram'**
  String get featCirclesDiagram;

  /// No description provided for @featCirclesEmpty.
  ///
  /// In en, this message translates to:
  /// **'Save a chart for yourself and the people you love to start.'**
  String get featCirclesEmpty;

  /// No description provided for @featCirclesMeLabel.
  ///
  /// In en, this message translates to:
  /// **'Me (your chart)'**
  String get featCirclesMeLabel;

  /// No description provided for @featCirclesNobodyYet.
  ///
  /// In en, this message translates to:
  /// **'Nobody yet.'**
  String get featCirclesNobodyYet;

  /// No description provided for @featCirclesMe.
  ///
  /// In en, this message translates to:
  /// **'Me'**
  String get featCirclesMe;

  /// No description provided for @featCirclesOpensHint.
  ///
  /// In en, this message translates to:
  /// **'Opens how your charts cross'**
  String get featCirclesOpensHint;

  /// No description provided for @setLanListening.
  ///
  /// In en, this message translates to:
  /// **'LAN WebSocket listening on port {port} ({url})'**
  String setLanListening(String port, String url);

  /// No description provided for @setLanServerStopped.
  ///
  /// In en, this message translates to:
  /// **'LAN WebSocket server stopped.'**
  String get setLanServerStopped;

  /// No description provided for @setLanServerError.
  ///
  /// In en, this message translates to:
  /// **'Server error: {error}'**
  String setLanServerError(String error);

  /// No description provided for @setLanPairingOpen.
  ///
  /// In en, this message translates to:
  /// **'Pairing window open for 120s — verification code {code}'**
  String setLanPairingOpen(String code);

  /// No description provided for @setLanPairingOpenFailed.
  ///
  /// In en, this message translates to:
  /// **'Could not open pairing window: {error}'**
  String setLanPairingOpenFailed(String error);

  /// No description provided for @setLanPastePairUri.
  ///
  /// In en, this message translates to:
  /// **'Paste a parabola-pair://v1 URI or scan the host QR.'**
  String get setLanPastePairUri;

  /// No description provided for @setLanPairedWith.
  ///
  /// In en, this message translates to:
  /// **'Paired with {name} ({fingerprint})'**
  String setLanPairedWith(String name, String fingerprint);

  /// No description provided for @setLanPairingFailed.
  ///
  /// In en, this message translates to:
  /// **'Pairing failed: {error}'**
  String setLanPairingFailed(String error);

  /// No description provided for @setLanSyncComplete.
  ///
  /// In en, this message translates to:
  /// **'2-Way Sync with {name} complete (local +{local} cases, remote +{remote} cases)'**
  String setLanSyncComplete(String name, String local, String remote);

  /// No description provided for @setLanSyncFailed.
  ///
  /// In en, this message translates to:
  /// **'Vault sync failed: {error}'**
  String setLanSyncFailed(String error);

  /// No description provided for @setLanTitle.
  ///
  /// In en, this message translates to:
  /// **'LAN Sync & Unlimited Device Pairing'**
  String get setLanTitle;

  /// No description provided for @setLanRefreshTooltip.
  ///
  /// In en, this message translates to:
  /// **'Refresh LAN Status'**
  String get setLanRefreshTooltip;

  /// No description provided for @setLanServerTitle.
  ///
  /// In en, this message translates to:
  /// **'Local-Network WebSocket Server'**
  String get setLanServerTitle;

  /// No description provided for @setLanListeningOn.
  ///
  /// In en, this message translates to:
  /// **'Listening on {url}'**
  String setLanListeningOn(String url);

  /// No description provided for @setLanServerStoppedHint.
  ///
  /// In en, this message translates to:
  /// **'Server stopped. Paired devices require this server running to push charts or sync Vaults.'**
  String get setLanServerStoppedHint;

  /// No description provided for @setLanDeviceName.
  ///
  /// In en, this message translates to:
  /// **'This Device Name'**
  String get setLanDeviceName;

  /// No description provided for @setLanWsPort.
  ///
  /// In en, this message translates to:
  /// **'WS Port'**
  String get setLanWsPort;

  /// No description provided for @setLanSettingsSaved.
  ///
  /// In en, this message translates to:
  /// **'Saved LAN device settings.'**
  String get setLanSettingsSaved;

  /// No description provided for @setLanAutoStart.
  ///
  /// In en, this message translates to:
  /// **'Auto-start WebSocket server on desktop launch'**
  String get setLanAutoStart;

  /// No description provided for @setLanPairingTitle.
  ///
  /// In en, this message translates to:
  /// **'Intentional Zero-Trust Device Pairing'**
  String get setLanPairingTitle;

  /// No description provided for @setLanPairingClosedHint.
  ///
  /// In en, this message translates to:
  /// **'Pairing is strictly CLOSED unless you explicitly open a temporary single-use window below — preventing unauthorized LAN vault access.'**
  String get setLanPairingClosedHint;

  /// No description provided for @setLanPairNewDevice.
  ///
  /// In en, this message translates to:
  /// **'Pair New Device (Open Temporary Window)'**
  String get setLanPairNewDevice;

  /// No description provided for @setLanCodeLeft.
  ///
  /// In en, this message translates to:
  /// **'Code: {code} • {seconds}s left'**
  String setLanCodeLeft(String code, int seconds);

  /// No description provided for @setLanCodeOpen.
  ///
  /// In en, this message translates to:
  /// **'Code: {code} • Open'**
  String setLanCodeOpen(String code);

  /// No description provided for @setLanCopiedUri.
  ///
  /// In en, this message translates to:
  /// **'Copied pairing URI'**
  String get setLanCopiedUri;

  /// No description provided for @setLanCopyUri.
  ///
  /// In en, this message translates to:
  /// **'Copy URI'**
  String get setLanCopyUri;

  /// No description provided for @setLanCloseWindow.
  ///
  /// In en, this message translates to:
  /// **'Close Window'**
  String get setLanCloseWindow;

  /// No description provided for @setLanPairAsClient.
  ///
  /// In en, this message translates to:
  /// **'Pair This Instance as Client'**
  String get setLanPairAsClient;

  /// No description provided for @setLanScanQrTooltip.
  ///
  /// In en, this message translates to:
  /// **'Scan Host QR'**
  String get setLanScanQrTooltip;

  /// No description provided for @setLanPair.
  ///
  /// In en, this message translates to:
  /// **'Pair'**
  String get setLanPair;

  /// No description provided for @setLanPairedInstances.
  ///
  /// In en, this message translates to:
  /// **'Paired PARABOLA Instances ({count})'**
  String setLanPairedInstances(int count);

  /// No description provided for @setLanUnlimitedHint.
  ///
  /// In en, this message translates to:
  /// **'Unlimited paired instances supported — each peer holds its own independent 256-bit XChaCha20-Poly1305 shared key and permissions.'**
  String get setLanUnlimitedHint;

  /// No description provided for @setLanNoPeers.
  ///
  /// In en, this message translates to:
  /// **'No paired instances yet.'**
  String get setLanNoPeers;

  /// No description provided for @setLanKeyFingerprint.
  ///
  /// In en, this message translates to:
  /// **'Key Fingerprint: {fingerprint} • {url}'**
  String setLanKeyFingerprint(String fingerprint, String url);

  /// No description provided for @setLanIncomingClient.
  ///
  /// In en, this message translates to:
  /// **'incoming client'**
  String get setLanIncomingClient;

  /// No description provided for @setLanRevokeDevice.
  ///
  /// In en, this message translates to:
  /// **'Revoke Device'**
  String get setLanRevokeDevice;

  /// No description provided for @setLanAllowRemoteOpen.
  ///
  /// In en, this message translates to:
  /// **'Allow remote open on this screen'**
  String get setLanAllowRemoteOpen;

  /// No description provided for @setLanAllowVaultSync.
  ///
  /// In en, this message translates to:
  /// **'Allow Vault synchronization'**
  String get setLanAllowVaultSync;

  /// No description provided for @setLanTwoWaySync.
  ///
  /// In en, this message translates to:
  /// **'2-Way Vault Sync'**
  String get setLanTwoWaySync;

  /// No description provided for @setLanRoadmapTitle.
  ///
  /// In en, this message translates to:
  /// **'On the roadmap: live collaboration'**
  String get setLanRoadmapTitle;

  /// No description provided for @setLanRoadmapBody.
  ///
  /// In en, this message translates to:
  /// **'Paired devices already exchange sealed chart handoffs and Vault snapshots over this session channel. Next it grows into shared live charts, co-edited notes and research boards, and integrated content creation — your observatory, occupied.'**
  String get setLanRoadmapBody;

  /// No description provided for @caseSheetUntitled.
  ///
  /// In en, this message translates to:
  /// **'Untitled sheet'**
  String get caseSheetUntitled;

  /// No description provided for @caseSheetChartsTitle.
  ///
  /// In en, this message translates to:
  /// **'Charts: {fields}'**
  String caseSheetChartsTitle(String fields);

  /// No description provided for @caseSheetColumnsFromCharts.
  ///
  /// In en, this message translates to:
  /// **'Columns from charts'**
  String get caseSheetColumnsFromCharts;

  /// No description provided for @caseSheetBuild.
  ///
  /// In en, this message translates to:
  /// **'Build'**
  String get caseSheetBuild;

  /// No description provided for @caseSheetImportCsv.
  ///
  /// In en, this message translates to:
  /// **'Import CSV'**
  String get caseSheetImportCsv;

  /// No description provided for @caseSheetCsvHint.
  ///
  /// In en, this message translates to:
  /// **'Paste CSV here. The first row names the columns.\nPrice history from a broker or Yahoo Finance works as is.'**
  String get caseSheetCsvHint;

  /// No description provided for @caseSheetImport.
  ///
  /// In en, this message translates to:
  /// **'Import'**
  String get caseSheetImport;

  /// No description provided for @caseSheetImported.
  ///
  /// In en, this message translates to:
  /// **'Imported sheet'**
  String get caseSheetImported;

  /// No description provided for @caseSheetNewFromCharts.
  ///
  /// In en, this message translates to:
  /// **'New sheet from charts'**
  String get caseSheetNewFromCharts;

  /// No description provided for @caseSheetBlank.
  ///
  /// In en, this message translates to:
  /// **'Blank sheet'**
  String get caseSheetBlank;

  /// No description provided for @caseSheetConnectSource.
  ///
  /// In en, this message translates to:
  /// **'Connect a source'**
  String get caseSheetConnectSource;

  /// No description provided for @caseSheetTemplateTooltip.
  ///
  /// In en, this message translates to:
  /// **'Start from a template'**
  String get caseSheetTemplateTooltip;

  /// No description provided for @caseSheetTemplates.
  ///
  /// In en, this message translates to:
  /// **'Templates'**
  String get caseSheetTemplates;

  /// No description provided for @caseSheetTemplatePriceHistory.
  ///
  /// In en, this message translates to:
  /// **'Price history'**
  String get caseSheetTemplatePriceHistory;

  /// No description provided for @caseSheetTemplateTradeLedger.
  ///
  /// In en, this message translates to:
  /// **'Trade ledger'**
  String get caseSheetTemplateTradeLedger;

  /// No description provided for @caseSheetTemplateEventLog.
  ///
  /// In en, this message translates to:
  /// **'Event log'**
  String get caseSheetTemplateEventLog;

  /// No description provided for @caseSheetEmptyHint.
  ///
  /// In en, this message translates to:
  /// **'Spreadsheets live inside the case: tabulate your charts, track events, graph a column.'**
  String get caseSheetEmptyHint;

  /// No description provided for @caseSheetConnectedSemantics.
  ///
  /// In en, this message translates to:
  /// **'Connected sheet'**
  String get caseSheetConnectedSemantics;

  /// No description provided for @caseSheetSemantics.
  ///
  /// In en, this message translates to:
  /// **'Sheet'**
  String get caseSheetSemantics;

  /// No description provided for @caseSheetRowsColumns.
  ///
  /// In en, this message translates to:
  /// **'{rows} rows · {columns} columns'**
  String caseSheetRowsColumns(int rows, int columns);

  /// No description provided for @caseSheetYourLocation.
  ///
  /// In en, this message translates to:
  /// **'Your location'**
  String get caseSheetYourLocation;

  /// No description provided for @caseSheetOk.
  ///
  /// In en, this message translates to:
  /// **'OK'**
  String get caseSheetOk;

  /// No description provided for @caseSheetSaved.
  ///
  /// In en, this message translates to:
  /// **'Sheet saved'**
  String get caseSheetSaved;

  /// No description provided for @caseSheetRefreshed.
  ///
  /// In en, this message translates to:
  /// **'Refreshed: {count} rows'**
  String caseSheetRefreshed(int count);

  /// No description provided for @caseSheetRefreshFailed.
  ///
  /// In en, this message translates to:
  /// **'Could not refresh: {error}'**
  String caseSheetRefreshFailed(String error);

  /// No description provided for @caseSheetFilled.
  ///
  /// In en, this message translates to:
  /// **'{count} filled'**
  String caseSheetFilled(int count);

  /// No description provided for @caseSheetStats.
  ///
  /// In en, this message translates to:
  /// **'Σ {sum} · avg {avg} · min {min} · max {max}'**
  String caseSheetStats(String sum, String avg, String min, String max);

  /// No description provided for @caseSheetRefreshTooltip.
  ///
  /// In en, this message translates to:
  /// **'Refresh from source'**
  String get caseSheetRefreshTooltip;

  /// No description provided for @caseSheetCopyCsvTooltip.
  ///
  /// In en, this message translates to:
  /// **'Copy as CSV'**
  String get caseSheetCopyCsvTooltip;

  /// No description provided for @caseSheetCopiedCsv.
  ///
  /// In en, this message translates to:
  /// **'Copied as CSV'**
  String get caseSheetCopiedCsv;

  /// No description provided for @caseSheetDeleteTooltip.
  ///
  /// In en, this message translates to:
  /// **'Delete sheet'**
  String get caseSheetDeleteTooltip;

  /// No description provided for @caseSheetConnectedTo.
  ///
  /// In en, this message translates to:
  /// **'Connected to {host} ({format})'**
  String caseSheetConnectedTo(String host, String format);

  /// No description provided for @caseSheetFetchedAt.
  ///
  /// In en, this message translates to:
  /// **' · fetched {time} UTC'**
  String caseSheetFetchedAt(String time);

  /// No description provided for @caseSheetCastPlaceTooltip.
  ///
  /// In en, this message translates to:
  /// **'Where charts are cast: {place}'**
  String caseSheetCastPlaceTooltip(String place);

  /// No description provided for @caseSheetChartColumn.
  ///
  /// In en, this message translates to:
  /// **'Chart'**
  String get caseSheetChartColumn;

  /// No description provided for @caseSheetCellPrompt.
  ///
  /// In en, this message translates to:
  /// **'{column} · row {number}'**
  String caseSheetCellPrompt(String column, int number);

  /// No description provided for @caseSheetCastTooltip.
  ///
  /// In en, this message translates to:
  /// **'Cast {date} as a chart'**
  String caseSheetCastTooltip(String date);

  /// No description provided for @caseSheetAddRow.
  ///
  /// In en, this message translates to:
  /// **'Row'**
  String get caseSheetAddRow;

  /// No description provided for @caseSheetAddColumn.
  ///
  /// In en, this message translates to:
  /// **'Column'**
  String get caseSheetAddColumn;

  /// No description provided for @caseSheetRemoveLastRow.
  ///
  /// In en, this message translates to:
  /// **'Last row'**
  String get caseSheetRemoveLastRow;

  /// No description provided for @caseSheetColumnsHeading.
  ///
  /// In en, this message translates to:
  /// **'Columns'**
  String get caseSheetColumnsHeading;

  /// No description provided for @caseSheetRenameColumn.
  ///
  /// In en, this message translates to:
  /// **'Rename column'**
  String get caseSheetRenameColumn;

  /// No description provided for @caseSheetGraph.
  ///
  /// In en, this message translates to:
  /// **'Graph'**
  String get caseSheetGraph;

  /// No description provided for @caseSheetModeBars.
  ///
  /// In en, this message translates to:
  /// **'Bars'**
  String get caseSheetModeBars;

  /// No description provided for @caseSheetModeLine.
  ///
  /// In en, this message translates to:
  /// **'Line'**
  String get caseSheetModeLine;

  /// No description provided for @caseSheetModeCandles.
  ///
  /// In en, this message translates to:
  /// **'Candles'**
  String get caseSheetModeCandles;

  /// No description provided for @caseSheetSkyEvents.
  ///
  /// In en, this message translates to:
  /// **'Sky events'**
  String get caseSheetSkyEvents;

  /// No description provided for @caseSheetSkyStations.
  ///
  /// In en, this message translates to:
  /// **'Stations'**
  String get caseSheetSkyStations;

  /// No description provided for @caseSheetSkyIngresses.
  ///
  /// In en, this message translates to:
  /// **'Ingresses'**
  String get caseSheetSkyIngresses;

  /// No description provided for @caseSheetSkyLunations.
  ///
  /// In en, this message translates to:
  /// **'New & full Moons'**
  String get caseSheetSkyLunations;

  /// No description provided for @caseSheetSkyEventsInRange.
  ///
  /// In en, this message translates to:
  /// **'Sky events in this range ({count})'**
  String caseSheetSkyEventsInRange(int count);

  /// No description provided for @caseSheetGraphCandles.
  ///
  /// In en, this message translates to:
  /// **'Candlestick graph of {column}'**
  String caseSheetGraphCandles(String column);

  /// No description provided for @caseSheetGraphLine.
  ///
  /// In en, this message translates to:
  /// **'Line graph of {column}'**
  String caseSheetGraphLine(String column);

  /// No description provided for @caseSheetGraphBars.
  ///
  /// In en, this message translates to:
  /// **'Bar graph of {column}'**
  String caseSheetGraphBars(String column);

  /// No description provided for @caseSheetGraphCandleSummary.
  ///
  /// In en, this message translates to:
  /// **'{count} periods, {rising} closed higher than they opened. From {first} at {firstValue} to {last} at {lastValue}.'**
  String caseSheetGraphCandleSummary(
    int count,
    int rising,
    String first,
    String firstValue,
    String last,
    String lastValue,
  );

  /// No description provided for @caseSheetGraphSkyMarked.
  ///
  /// In en, this message translates to:
  /// **'{count} sky events marked, listed below.'**
  String caseSheetGraphSkyMarked(int count);

  /// No description provided for @caseFeedErrorUnreachable.
  ///
  /// In en, this message translates to:
  /// **'could not reach the address (offline, or the address is wrong)'**
  String get caseFeedErrorUnreachable;

  /// No description provided for @caseFeedErrorTimeout.
  ///
  /// In en, this message translates to:
  /// **'the source took too long to answer'**
  String get caseFeedErrorTimeout;

  /// No description provided for @caseFeedErrorScheme.
  ///
  /// In en, this message translates to:
  /// **'Enter an address starting with https://'**
  String get caseFeedErrorScheme;

  /// No description provided for @caseFeedErrorStatus.
  ///
  /// In en, this message translates to:
  /// **'The source answered {status}'**
  String caseFeedErrorStatus(String status);

  /// No description provided for @caseFeedErrorTooLarge.
  ///
  /// In en, this message translates to:
  /// **'The source is larger than 20 MB'**
  String get caseFeedErrorTooLarge;

  /// No description provided for @caseFeedErrorEmpty.
  ///
  /// In en, this message translates to:
  /// **'The source is empty'**
  String get caseFeedErrorEmpty;

  /// No description provided for @caseFeedErrorNoItems.
  ///
  /// In en, this message translates to:
  /// **'No items found: is this an RSS or Atom feed?'**
  String get caseFeedErrorNoItems;

  /// No description provided for @caseFeedErrorNoRecords.
  ///
  /// In en, this message translates to:
  /// **'No list of records found in the JSON'**
  String get caseFeedErrorNoRecords;

  /// No description provided for @caseFeedFormatCsv.
  ///
  /// In en, this message translates to:
  /// **'CSV table'**
  String get caseFeedFormatCsv;

  /// No description provided for @caseFeedFormatRss.
  ///
  /// In en, this message translates to:
  /// **'RSS / Atom feed'**
  String get caseFeedFormatRss;

  /// No description provided for @caseFeedExampleAlphaName.
  ///
  /// In en, this message translates to:
  /// **'Daily prices (Alpha Vantage, CSV)'**
  String get caseFeedExampleAlphaName;

  /// No description provided for @caseFeedExampleAlphaHelp.
  ///
  /// In en, this message translates to:
  /// **'The demo key only serves IBM. Get a free key at alphavantage.co, then change symbol= and apikey=. Columns arrive as timestamp, open, high, low, close, volume, so candles and sky events work at once.'**
  String get caseFeedExampleAlphaHelp;

  /// No description provided for @caseFeedExampleRssName.
  ///
  /// In en, this message translates to:
  /// **'A news or blog feed (RSS)'**
  String get caseFeedExampleRssName;

  /// No description provided for @caseFeedExampleRssHelp.
  ///
  /// In en, this message translates to:
  /// **'Any RSS or Atom address (blogs, podcasts, news, YouTube channels). Each item becomes a dated row.'**
  String get caseFeedExampleRssHelp;

  /// No description provided for @caseFeedExampleJsonName.
  ///
  /// In en, this message translates to:
  /// **'A JSON API'**
  String get caseFeedExampleJsonName;

  /// No description provided for @caseFeedExampleJsonHelp.
  ///
  /// In en, this message translates to:
  /// **'A list of records, or [[timestamp, value], …] pairs; timestamps become dates.'**
  String get caseFeedExampleJsonHelp;

  /// No description provided for @caseSourceIntro.
  ///
  /// In en, this message translates to:
  /// **'A connected sheet loads its rows from an address on the internet and refreshes when you tap Refresh. PARABOLA contacts only the address you enter, and only when you connect or refresh. Anything with dates can be graphed and overlaid with stations, ingresses and lunations.'**
  String get caseSourceIntro;

  /// No description provided for @caseSourceAddress.
  ///
  /// In en, this message translates to:
  /// **'Address (https://…)'**
  String get caseSourceAddress;

  /// No description provided for @caseSourceSheetName.
  ///
  /// In en, this message translates to:
  /// **'Sheet name (optional)'**
  String get caseSourceSheetName;

  /// No description provided for @caseSourceDetectFormat.
  ///
  /// In en, this message translates to:
  /// **'Detect format'**
  String get caseSourceDetectFormat;

  /// No description provided for @caseSourceConnectFailed.
  ///
  /// In en, this message translates to:
  /// **'Could not connect: {error}'**
  String caseSourceConnectFailed(String error);

  /// No description provided for @caseSourceExamples.
  ///
  /// In en, this message translates to:
  /// **'Examples'**
  String get caseSourceExamples;

  /// No description provided for @caseSourceUse.
  ///
  /// In en, this message translates to:
  /// **'Use'**
  String get caseSourceUse;

  /// No description provided for @caseSourceOwnData.
  ///
  /// In en, this message translates to:
  /// **'Your own data: any address that returns CSV works — a published Google Sheet (File → Share → Publish to web → CSV), a broker or exchange export link, a file on your own server. Addresses that need a login or an API key in a header aren\'t supported; keys passed in the address are.'**
  String get caseSourceOwnData;

  /// No description provided for @caseSourceConnect.
  ///
  /// In en, this message translates to:
  /// **'Connect'**
  String get caseSourceConnect;

  /// No description provided for @toolKbFactoidTextHint.
  ///
  /// In en, this message translates to:
  /// **'Historical definition, geometric formula, or study note...'**
  String get toolKbFactoidTextHint;

  /// No description provided for @toolKbArticleBodyHint.
  ///
  /// In en, this message translates to:
  /// **'Document definitions, formulas, primary historical citations, or observation notes...'**
  String get toolKbArticleBodyHint;

  /// No description provided for @toolLibNoArchiveUrl.
  ///
  /// In en, this message translates to:
  /// **'No external archival URL registered for {title}.'**
  String toolLibNoArchiveUrl(Object title);

  /// No description provided for @toolLibOpenedArchiveRef.
  ///
  /// In en, this message translates to:
  /// **'Opened archival reference for \"{title}\" in browser.'**
  String toolLibOpenedArchiveRef(Object title);

  /// No description provided for @toolLibBrowserFailed.
  ///
  /// In en, this message translates to:
  /// **'Could not launch external browser for {url}.'**
  String toolLibBrowserFailed(Object url);

  /// No description provided for @toolLibViewerEpub.
  ///
  /// In en, this message translates to:
  /// **'EPUB Reader'**
  String get toolLibViewerEpub;

  /// No description provided for @toolLibViewerPdf.
  ///
  /// In en, this message translates to:
  /// **'PDF / Drive Viewer'**
  String get toolLibViewerPdf;

  /// No description provided for @toolLibViewerBrowser.
  ///
  /// In en, this message translates to:
  /// **'System Browser'**
  String get toolLibViewerBrowser;

  /// No description provided for @toolLibOpenedIn.
  ///
  /// In en, this message translates to:
  /// **'Opened \"{title}\" ({author}) in {viewer}.'**
  String toolLibOpenedIn(Object title, Object author, Object viewer);

  /// No description provided for @toolLibOpenedIaRecord.
  ///
  /// In en, this message translates to:
  /// **'Opened Internet Archive record for \"{title}\" in browser.'**
  String toolLibOpenedIaRecord(Object title);

  /// No description provided for @toolLibNoViewer.
  ///
  /// In en, this message translates to:
  /// **'No configured ebook, PDF, or browser viewer handled \"{title}\" (staged at {path}).'**
  String toolLibNoViewer(Object title, Object path);

  /// No description provided for @toolLibIntro.
  ///
  /// In en, this message translates to:
  /// **'Opens directly in your configured ebook reader, Google Drive / PDF viewer, or desktop browser ({count} offline EPUBs bundled).'**
  String toolLibIntro(Object count);

  /// No description provided for @toolLibEditionLicense.
  ///
  /// In en, this message translates to:
  /// **'Edition & License: {edition} ({license})'**
  String toolLibEditionLicense(Object edition, Object license);

  /// No description provided for @toolLibOpenInViewer.
  ///
  /// In en, this message translates to:
  /// **'Open in Viewer'**
  String get toolLibOpenInViewer;

  /// No description provided for @toolLibOpenArchive.
  ///
  /// In en, this message translates to:
  /// **'Open Archive'**
  String get toolLibOpenArchive;

  /// No description provided for @toolLibOfflineEpub.
  ///
  /// In en, this message translates to:
  /// **'OFFLINE EPUB'**
  String get toolLibOfflineEpub;

  /// No description provided for @toolLibCatalogRef.
  ///
  /// In en, this message translates to:
  /// **'CATALOG REF'**
  String get toolLibCatalogRef;

  /// No description provided for @toolLibClassical.
  ///
  /// In en, this message translates to:
  /// **'Classical'**
  String get toolLibClassical;

  /// No description provided for @toolLibJyotishSidereal.
  ///
  /// In en, this message translates to:
  /// **'Jyotish & Sidereal'**
  String get toolLibJyotishSidereal;

  /// No description provided for @toolLibHellenistic.
  ///
  /// In en, this message translates to:
  /// **'Hellenistic'**
  String get toolLibHellenistic;

  /// No description provided for @toolLibMedievalRen.
  ///
  /// In en, this message translates to:
  /// **'Medieval & Ren.'**
  String get toolLibMedievalRen;

  /// No description provided for @toolLibAstronomy.
  ///
  /// In en, this message translates to:
  /// **'Astronomy'**
  String get toolLibAstronomy;

  /// No description provided for @toolLibEarlyModern.
  ///
  /// In en, this message translates to:
  /// **'Early Modern'**
  String get toolLibEarlyModern;

  /// No description provided for @toolLibFormatAuto.
  ///
  /// In en, this message translates to:
  /// **'Auto'**
  String get toolLibFormatAuto;

  /// No description provided for @toolLibFormatBrowserHtml.
  ///
  /// In en, this message translates to:
  /// **'Browser HTML'**
  String get toolLibFormatBrowserHtml;

  /// No description provided for @toolKbAddFactoidTitle.
  ///
  /// In en, this message translates to:
  /// **'Add Factoid or Note'**
  String get toolKbAddFactoidTitle;

  /// No description provided for @toolKbAddFactoidIntro.
  ///
  /// In en, this message translates to:
  /// **'Tag this note under a tradition lens so users can filter by it.'**
  String get toolKbAddFactoidIntro;

  /// No description provided for @toolKbCustomTradLabel.
  ///
  /// In en, this message translates to:
  /// **'Or Custom Tradition Tag (optional)'**
  String get toolKbCustomTradLabel;

  /// No description provided for @toolKbCustomTradHint.
  ///
  /// In en, this message translates to:
  /// **'e.g. horary, electional'**
  String get toolKbCustomTradHint;

  /// No description provided for @toolKbTermLabel.
  ///
  /// In en, this message translates to:
  /// **'Term / Header (optional)'**
  String get toolKbTermLabel;

  /// No description provided for @toolKbTermHint.
  ///
  /// In en, this message translates to:
  /// **'e.g. Almuten, Nakshatra Lord, 90° Axis'**
  String get toolKbTermHint;

  /// No description provided for @toolKbFactoidTextLabel.
  ///
  /// In en, this message translates to:
  /// **'Factoid / Knowledge Note *'**
  String get toolKbFactoidTextLabel;

  /// No description provided for @toolKbTagsLabel.
  ///
  /// In en, this message translates to:
  /// **'Tags (comma separated)'**
  String get toolKbTagsLabel;

  /// No description provided for @toolKbTagsHint.
  ///
  /// In en, this message translates to:
  /// **'research, historical'**
  String get toolKbTagsHint;

  /// No description provided for @toolKbSaveFactoid.
  ///
  /// In en, this message translates to:
  /// **'Save Factoid'**
  String get toolKbSaveFactoid;

  /// No description provided for @toolKbEditEntryTitle.
  ///
  /// In en, this message translates to:
  /// **'Edit Knowledgebase Entry'**
  String get toolKbEditEntryTitle;

  /// No description provided for @toolKbContributeTitle.
  ///
  /// In en, this message translates to:
  /// **'Contribute to Knowledgebase'**
  String get toolKbContributeTitle;

  /// No description provided for @toolKbStoredInVault.
  ///
  /// In en, this message translates to:
  /// **'Stored in your Vault (knowledge_user.json) and included automatically in all PARABOLA backups.'**
  String get toolKbStoredInVault;

  /// No description provided for @toolKbSymbolLabel.
  ///
  /// In en, this message translates to:
  /// **'Sym'**
  String get toolKbSymbolLabel;

  /// No description provided for @toolKbCustomTitleLabel.
  ///
  /// In en, this message translates to:
  /// **'Custom Title *'**
  String get toolKbCustomTitleLabel;

  /// No description provided for @toolKbCustomTitleHint.
  ///
  /// In en, this message translates to:
  /// **'e.g. Egyptian Bounds / Profection Notes'**
  String get toolKbCustomTitleHint;

  /// No description provided for @toolKbSubtitleLabel.
  ///
  /// In en, this message translates to:
  /// **'Subtitle (optional)'**
  String get toolKbSubtitleLabel;

  /// No description provided for @toolKbSubtitleHint.
  ///
  /// In en, this message translates to:
  /// **'Short summary line'**
  String get toolKbSubtitleHint;

  /// No description provided for @toolKbCategoryHeading.
  ///
  /// In en, this message translates to:
  /// **'CATEGORY'**
  String get toolKbCategoryHeading;

  /// No description provided for @toolKbLensesHeading.
  ///
  /// In en, this message translates to:
  /// **'TRADITION LENSES (SELECT ALL THAT APPLY)'**
  String get toolKbLensesHeading;

  /// No description provided for @toolKbCustomTradsLabel.
  ///
  /// In en, this message translates to:
  /// **'Custom Tradition Tag(s) (optional, comma-separated)'**
  String get toolKbCustomTradsLabel;

  /// No description provided for @toolKbCustomTradsHint.
  ///
  /// In en, this message translates to:
  /// **'e.g. horary, electional, cosmobiology'**
  String get toolKbCustomTradsHint;

  /// No description provided for @toolKbKeywordsLabel.
  ///
  /// In en, this message translates to:
  /// **'Keywords / Custom Tags (comma-separated)'**
  String get toolKbKeywordsLabel;

  /// No description provided for @toolKbKeywordsHint.
  ///
  /// In en, this message translates to:
  /// **'e.g. dignity, reception, midterm'**
  String get toolKbKeywordsHint;

  /// No description provided for @toolKbArticleBodyLabel.
  ///
  /// In en, this message translates to:
  /// **'Article Content / Notes *'**
  String get toolKbArticleBodyLabel;

  /// No description provided for @toolKbStudyNotesLabel.
  ///
  /// In en, this message translates to:
  /// **'Study / Reference Notes (optional)'**
  String get toolKbStudyNotesLabel;

  /// No description provided for @toolKbTitleBodyRequired.
  ///
  /// In en, this message translates to:
  /// **'Title and article content are required.'**
  String get toolKbTitleBodyRequired;

  /// No description provided for @toolKbUpdateEntry.
  ///
  /// In en, this message translates to:
  /// **'Update Entry'**
  String get toolKbUpdateEntry;

  /// No description provided for @toolKbSaveContribution.
  ///
  /// In en, this message translates to:
  /// **'Save Contribution'**
  String get toolKbSaveContribution;

  /// No description provided for @toolLibTitle.
  ///
  /// In en, this message translates to:
  /// **'Public-Domain Classical, Jyotish & Sidereal Library'**
  String get toolLibTitle;

  /// No description provided for @toolLibViewerHeading.
  ///
  /// In en, this message translates to:
  /// **'VIEWER:'**
  String get toolLibViewerHeading;

  /// No description provided for @toolLibMenuTooltip.
  ///
  /// In en, this message translates to:
  /// **'Viewer Format & Share Options'**
  String get toolLibMenuTooltip;

  /// No description provided for @toolLibOpenAsEpub.
  ///
  /// In en, this message translates to:
  /// **'Open as EPUB (Ebook App)'**
  String get toolLibOpenAsEpub;

  /// No description provided for @toolLibOpenAsPdf.
  ///
  /// In en, this message translates to:
  /// **'Open as PDF (Google Drive / Preview)'**
  String get toolLibOpenAsPdf;

  /// No description provided for @toolLibOpenInBrowser.
  ///
  /// In en, this message translates to:
  /// **'Open in Browser (HTML)'**
  String get toolLibOpenInBrowser;

  /// No description provided for @toolLibShareEpub.
  ///
  /// In en, this message translates to:
  /// **'Share / Send EPUB File'**
  String get toolLibShareEpub;

  /// No description provided for @toolLibOpenArchiveOrg.
  ///
  /// In en, this message translates to:
  /// **'Open Archive.org Source Page'**
  String get toolLibOpenArchiveOrg;

  /// No description provided for @chartHouseN.
  ///
  /// In en, this message translates to:
  /// **'House {n}'**
  String chartHouseN(String n);

  /// No description provided for @chartStageModeAcgGlobe.
  ///
  /// In en, this message translates to:
  /// **'ASTROCARTOGRAPHY GLOBE'**
  String get chartStageModeAcgGlobe;

  /// No description provided for @chartStageModeNightSky.
  ///
  /// In en, this message translates to:
  /// **'NIGHT SKY PLANETARIUM'**
  String get chartStageModeNightSky;

  /// No description provided for @chartStageModeOrrery.
  ///
  /// In en, this message translates to:
  /// **'SOLAR SYSTEM ORRERY'**
  String get chartStageModeOrrery;

  /// No description provided for @chartStageModeSynastry.
  ///
  /// In en, this message translates to:
  /// **'SYNASTRY STAGE'**
  String get chartStageModeSynastry;

  /// No description provided for @chartStageModeZr.
  ///
  /// In en, this message translates to:
  /// **'ZODIACAL RELEASING'**
  String get chartStageModeZr;

  /// No description provided for @chartStageModeYearEphemeris.
  ///
  /// In en, this message translates to:
  /// **'ANNUAL EPHEMERIS'**
  String get chartStageModeYearEphemeris;

  /// No description provided for @chartStageModeWheel.
  ///
  /// In en, this message translates to:
  /// **'NATAL & TRANSIT WHEEL'**
  String get chartStageModeWheel;

  /// No description provided for @chartStageDefaultTitle.
  ///
  /// In en, this message translates to:
  /// **'PARABOLA STAGE'**
  String get chartStageDefaultTitle;

  /// No description provided for @chartStageFrozen.
  ///
  /// In en, this message translates to:
  /// **'FROZEN'**
  String get chartStageFrozen;

  /// No description provided for @chartStageWideDisplay.
  ///
  /// In en, this message translates to:
  /// **'WIDE DISPLAY'**
  String get chartStageWideDisplay;

  /// No description provided for @chartStageClosePreview.
  ///
  /// In en, this message translates to:
  /// **'Close Preview'**
  String get chartStageClosePreview;

  /// No description provided for @chartStageZrEmpty.
  ///
  /// In en, this message translates to:
  /// **'Select a chart with location & birth time to display L1 Zodiacal Releasing chapters.'**
  String get chartStageZrEmpty;

  /// No description provided for @chartStageSpotlight.
  ///
  /// In en, this message translates to:
  /// **'SPOTLIGHT: {name}'**
  String chartStageSpotlight(String name);

  /// No description provided for @chartStagePlanetaryPositions.
  ///
  /// In en, this message translates to:
  /// **'PLANETARY POSITIONS'**
  String get chartStagePlanetaryPositions;

  /// No description provided for @chartStageGeometryReady.
  ///
  /// In en, this message translates to:
  /// **'Chart geometry ready ({where}) • Adjust via phone remote.'**
  String chartStageGeometryReady(String where);

  /// No description provided for @chartStageHouseless.
  ///
  /// In en, this message translates to:
  /// **'Houseless'**
  String get chartStageHouseless;

  /// No description provided for @chartStageBody.
  ///
  /// In en, this message translates to:
  /// **'Body'**
  String get chartStageBody;

  /// No description provided for @chartStageKeyAspects.
  ///
  /// In en, this message translates to:
  /// **'KEY ASPECTS'**
  String get chartStageKeyAspects;

  /// No description provided for @chartStageHermeticLots.
  ///
  /// In en, this message translates to:
  /// **'HERMETIC LOTS'**
  String get chartStageHermeticLots;

  /// No description provided for @chartStageNoBirthplace.
  ///
  /// In en, this message translates to:
  /// **'No birthplace (sky only)'**
  String get chartStageNoBirthplace;

  /// No description provided for @chartStageSkyRightNow.
  ///
  /// In en, this message translates to:
  /// **'The sky right now'**
  String get chartStageSkyRightNow;

  /// No description provided for @chartStagePaused.
  ///
  /// In en, this message translates to:
  /// **'PAUSED'**
  String get chartStagePaused;

  /// No description provided for @chartStageSwitchViewsHint.
  ///
  /// In en, this message translates to:
  /// **'← → on your phone to switch views'**
  String get chartStageSwitchViewsHint;

  /// No description provided for @chartStageBigSun.
  ///
  /// In en, this message translates to:
  /// **'SUN'**
  String get chartStageBigSun;

  /// No description provided for @chartStageBigMoon.
  ///
  /// In en, this message translates to:
  /// **'MOON'**
  String get chartStageBigMoon;

  /// No description provided for @chartStageBigRising.
  ///
  /// In en, this message translates to:
  /// **'RISING'**
  String get chartStageBigRising;

  /// No description provided for @chartStagePlanets.
  ///
  /// In en, this message translates to:
  /// **'PLANETS'**
  String get chartStagePlanets;

  /// No description provided for @chartStageTightestAspects.
  ///
  /// In en, this message translates to:
  /// **'TIGHTEST ASPECTS'**
  String get chartStageTightestAspects;

  /// No description provided for @chartStageTvChart.
  ///
  /// In en, this message translates to:
  /// **'Chart'**
  String get chartStageTvChart;

  /// No description provided for @chartStageTvGlobe.
  ///
  /// In en, this message translates to:
  /// **'Globe'**
  String get chartStageTvGlobe;

  /// No description provided for @chartStageTvNightSky.
  ///
  /// In en, this message translates to:
  /// **'Night Sky'**
  String get chartStageTvNightSky;

  /// No description provided for @chartStageTvOrrery.
  ///
  /// In en, this message translates to:
  /// **'Orrery'**
  String get chartStageTvOrrery;

  /// No description provided for @chartStageTvReleasing.
  ///
  /// In en, this message translates to:
  /// **'Releasing'**
  String get chartStageTvReleasing;

  /// No description provided for @shellExportSavedLocally.
  ///
  /// In en, this message translates to:
  /// **'Saved locally -> {path}'**
  String shellExportSavedLocally(String path);

  /// No description provided for @shellExportLocalSaveFailed.
  ///
  /// In en, this message translates to:
  /// **'Local save failed: {error}'**
  String shellExportLocalSaveFailed(String error);

  /// No description provided for @shellConnectGoogleDrive.
  ///
  /// In en, this message translates to:
  /// **'Connect Google Drive'**
  String get shellConnectGoogleDrive;

  /// No description provided for @shellConnectGoogleDriveBody.
  ///
  /// In en, this message translates to:
  /// **'Sign in to Google Drive in Vault Backup & Sync to upload exported files directly into your \"PARABOLA Exports\" folder.'**
  String get shellConnectGoogleDriveBody;

  /// No description provided for @shellOpenCloudSync.
  ///
  /// In en, this message translates to:
  /// **'Open Cloud Sync'**
  String get shellOpenCloudSync;

  /// No description provided for @shellUploadedToDrive.
  ///
  /// In en, this message translates to:
  /// **'Uploaded to Google Drive -> {file}'**
  String shellUploadedToDrive(String file);

  /// No description provided for @shellDriveUploadFailed.
  ///
  /// In en, this message translates to:
  /// **'Google Drive upload failed: {error}'**
  String shellDriveUploadFailed(String error);

  /// No description provided for @shellShareOpened.
  ///
  /// In en, this message translates to:
  /// **'Opened share sheet for {file}'**
  String shellShareOpened(String file);

  /// No description provided for @shellShareUnavailable.
  ///
  /// In en, this message translates to:
  /// **'Share unavailable on this platform.'**
  String get shellShareUnavailable;

  /// No description provided for @shellShareFailed.
  ///
  /// In en, this message translates to:
  /// **'Share failed: {error}'**
  String shellShareFailed(String error);

  /// No description provided for @shellSentToPeer.
  ///
  /// In en, this message translates to:
  /// **'Sent to peer -> {message}'**
  String shellSentToPeer(String message);

  /// No description provided for @shellDelivered.
  ///
  /// In en, this message translates to:
  /// **'Delivered'**
  String get shellDelivered;

  /// No description provided for @shellLanDeliveryFailed.
  ///
  /// In en, this message translates to:
  /// **'LAN delivery failed: {error}'**
  String shellLanDeliveryFailed(String error);

  /// No description provided for @shellExportSendTitle.
  ///
  /// In en, this message translates to:
  /// **'Export & Send Document'**
  String get shellExportSendTitle;

  /// No description provided for @shellExportFormatHeading.
  ///
  /// In en, this message translates to:
  /// **'Format (CLI Parity)'**
  String get shellExportFormatHeading;

  /// No description provided for @shellFormatText.
  ///
  /// In en, this message translates to:
  /// **'Text'**
  String get shellFormatText;

  /// No description provided for @shellSaveLocally.
  ///
  /// In en, this message translates to:
  /// **'Save Locally'**
  String get shellSaveLocally;

  /// No description provided for @shellExportToDrive.
  ///
  /// In en, this message translates to:
  /// **'Export to Google Drive'**
  String get shellExportToDrive;

  /// No description provided for @shellConnectExportToDrive.
  ///
  /// In en, this message translates to:
  /// **'Connect & Export to Drive'**
  String get shellConnectExportToDrive;

  /// No description provided for @shellShare.
  ///
  /// In en, this message translates to:
  /// **'Share'**
  String get shellShare;

  /// No description provided for @shellSendToPairedHeading.
  ///
  /// In en, this message translates to:
  /// **'Send to Paired Desktop / LAN Device'**
  String get shellSendToPairedHeading;

  /// No description provided for @shellPairManage.
  ///
  /// In en, this message translates to:
  /// **'Pair / Manage'**
  String get shellPairManage;

  /// No description provided for @shellNoPairedPeers.
  ///
  /// In en, this message translates to:
  /// **'No paired PARABOLA instances yet. Tap \"Pair / Manage\" to intentionally pair with desktop over LAN WebSocket.'**
  String get shellNoPairedPeers;

  /// No description provided for @shellDestinationDevice.
  ///
  /// In en, this message translates to:
  /// **'Destination Paired Device'**
  String get shellDestinationDevice;

  /// No description provided for @shellOpenImmediately.
  ///
  /// In en, this message translates to:
  /// **'Open immediately on destination screen'**
  String get shellOpenImmediately;

  /// No description provided for @shellOpenOnPairedNow.
  ///
  /// In en, this message translates to:
  /// **'Open on Paired Device Now'**
  String get shellOpenOnPairedNow;

  /// No description provided for @shellSendToPaired.
  ///
  /// In en, this message translates to:
  /// **'Send to Paired Device'**
  String get shellSendToPaired;

  /// No description provided for @featMwModeNatal.
  ///
  /// In en, this message translates to:
  /// **'Natal'**
  String get featMwModeNatal;

  /// No description provided for @featMwModeTransits.
  ///
  /// In en, this message translates to:
  /// **'Transits'**
  String get featMwModeTransits;

  /// No description provided for @featMwModeProgressed.
  ///
  /// In en, this message translates to:
  /// **'Progressed'**
  String get featMwModeProgressed;

  /// No description provided for @featMwModeSolarReturn.
  ///
  /// In en, this message translates to:
  /// **'Solar Return'**
  String get featMwModeSolarReturn;

  /// No description provided for @featMwHereNow.
  ///
  /// In en, this message translates to:
  /// **'Here & Now'**
  String get featMwHereNow;

  /// No description provided for @featMwNotCast.
  ///
  /// In en, this message translates to:
  /// **'{chart}, {mode} wheel, {date}. Not cast yet.'**
  String featMwNotCast(Object chart, Object mode, Object date);

  /// No description provided for @featMwSummary.
  ///
  /// In en, this message translates to:
  /// **'{chart}, {mode} wheel for {date}. {parts}. Double tap to open in the full chart view.'**
  String featMwSummary(Object chart, Object mode, Object date, Object parts);

  /// No description provided for @featMwSolarReturnTitle.
  ///
  /// In en, this message translates to:
  /// **'{chart} — Solar Return'**
  String featMwSolarReturnTitle(Object chart);

  /// No description provided for @featMwTitle.
  ///
  /// In en, this message translates to:
  /// **'Multi-Wheel'**
  String get featMwTitle;

  /// No description provided for @featMwWheels.
  ///
  /// In en, this message translates to:
  /// **'{count, plural, =1{1 wheel} other{{count} wheels}}'**
  String featMwWheels(int count);

  /// No description provided for @featMwBackOne.
  ///
  /// In en, this message translates to:
  /// **'Back one {unit}'**
  String featMwBackOne(Object unit);

  /// No description provided for @featMwForwardOne.
  ///
  /// In en, this message translates to:
  /// **'Forward one {unit}'**
  String featMwForwardOne(Object unit);

  /// No description provided for @featMwUnitHour.
  ///
  /// In en, this message translates to:
  /// **'hour'**
  String get featMwUnitHour;

  /// No description provided for @featMwUnitDay.
  ///
  /// In en, this message translates to:
  /// **'day'**
  String get featMwUnitDay;

  /// No description provided for @featMwUnitMonth.
  ///
  /// In en, this message translates to:
  /// **'month'**
  String get featMwUnitMonth;

  /// No description provided for @featMwUnitYear.
  ///
  /// In en, this message translates to:
  /// **'year'**
  String get featMwUnitYear;

  /// No description provided for @featMwHour.
  ///
  /// In en, this message translates to:
  /// **'Hour'**
  String get featMwHour;

  /// No description provided for @featMwDay.
  ///
  /// In en, this message translates to:
  /// **'Day'**
  String get featMwDay;

  /// No description provided for @featMwMonth.
  ///
  /// In en, this message translates to:
  /// **'Month'**
  String get featMwMonth;

  /// No description provided for @featMwYear.
  ///
  /// In en, this message translates to:
  /// **'Year'**
  String get featMwYear;

  /// No description provided for @featMwSharedMoment.
  ///
  /// In en, this message translates to:
  /// **'Shared moment {date}'**
  String featMwSharedMoment(Object date);

  /// No description provided for @featNow.
  ///
  /// In en, this message translates to:
  /// **'Now'**
  String get featNow;

  /// No description provided for @featCasting.
  ///
  /// In en, this message translates to:
  /// **'Casting…'**
  String get featCasting;

  /// No description provided for @featEngineUnavailable.
  ///
  /// In en, this message translates to:
  /// **'Engine unavailable'**
  String get featEngineUnavailable;

  /// No description provided for @setWsSavedSynced.
  ///
  /// In en, this message translates to:
  /// **'Saved widget \"{title}\" & synced OS timeline.'**
  String setWsSavedSynced(String title);

  /// No description provided for @setWsPinOpened.
  ///
  /// In en, this message translates to:
  /// **'Launcher pin dialog opened for {size} widget.'**
  String setWsPinOpened(String size);

  /// No description provided for @setWsPinUnsupported.
  ///
  /// In en, this message translates to:
  /// **'Launcher pinning not supported here — long-press home screen to add PARABOLA widget.'**
  String get setWsPinUnsupported;

  /// No description provided for @setWsBodiesSheetTitle.
  ///
  /// In en, this message translates to:
  /// **'Bodies on this widget'**
  String get setWsBodiesSheetTitle;

  /// No description provided for @setWsTabPresets.
  ///
  /// In en, this message translates to:
  /// **'Presets'**
  String get setWsTabPresets;

  /// No description provided for @setWsTabMine.
  ///
  /// In en, this message translates to:
  /// **'My Widgets'**
  String get setWsTabMine;

  /// No description provided for @setWsTabCustom.
  ///
  /// In en, this message translates to:
  /// **'Custom Builder'**
  String get setWsTabCustom;

  /// No description provided for @setWsTabShare.
  ///
  /// In en, this message translates to:
  /// **'Share & Install'**
  String get setWsTabShare;

  /// No description provided for @setWsTitle.
  ///
  /// In en, this message translates to:
  /// **'OS Widgets & Custom Studio'**
  String get setWsTitle;

  /// No description provided for @setWsSyncAllTooltip.
  ///
  /// In en, this message translates to:
  /// **'Sync all timelines to OS'**
  String get setWsSyncAllTooltip;

  /// No description provided for @setWsSyncedTo.
  ///
  /// In en, this message translates to:
  /// **'Widget timelines synced to {platform}.'**
  String setWsSyncedTo(String platform);

  /// No description provided for @setWsEvaluatedLocally.
  ///
  /// In en, this message translates to:
  /// **'Evaluated timelines locally ({platform}).'**
  String setWsEvaluatedLocally(String platform);

  /// No description provided for @setWsSizeLockInline.
  ///
  /// In en, this message translates to:
  /// **'Lock Inline'**
  String get setWsSizeLockInline;

  /// No description provided for @setWsSizeLockRing.
  ///
  /// In en, this message translates to:
  /// **'Lock Ring'**
  String get setWsSizeLockRing;

  /// No description provided for @setWsSizeLockRect.
  ///
  /// In en, this message translates to:
  /// **'Lock Rect'**
  String get setWsSizeLockRect;

  /// No description provided for @setWsSizeSmall.
  ///
  /// In en, this message translates to:
  /// **'Small 2x2'**
  String get setWsSizeSmall;

  /// No description provided for @setWsSizeMedium.
  ///
  /// In en, this message translates to:
  /// **'Medium 4x2'**
  String get setWsSizeMedium;

  /// No description provided for @setWsSizeLarge.
  ///
  /// In en, this message translates to:
  /// **'Large 4x4'**
  String get setWsSizeLarge;

  /// No description provided for @setWsFilterAll.
  ///
  /// In en, this message translates to:
  /// **'All ({count})'**
  String setWsFilterAll(int count);

  /// No description provided for @setWsTradVedic.
  ///
  /// In en, this message translates to:
  /// **'VEDIC'**
  String get setWsTradVedic;

  /// No description provided for @setWsTradTropical.
  ///
  /// In en, this message translates to:
  /// **'TROPICAL'**
  String get setWsTradTropical;

  /// No description provided for @setWsTradHybrid.
  ///
  /// In en, this message translates to:
  /// **'HYBRID'**
  String get setWsTradHybrid;

  /// No description provided for @setWsTradCustom.
  ///
  /// In en, this message translates to:
  /// **'CUSTOM'**
  String get setWsTradCustom;

  /// No description provided for @setWsSaveSync.
  ///
  /// In en, this message translates to:
  /// **'Save & Sync'**
  String get setWsSaveSync;

  /// No description provided for @setWsCard.
  ///
  /// In en, this message translates to:
  /// **'Card'**
  String get setWsCard;

  /// No description provided for @setWsNoSavedTitle.
  ///
  /// In en, this message translates to:
  /// **'No Saved Widgets Yet'**
  String get setWsNoSavedTitle;

  /// No description provided for @setWsNoSavedBody.
  ///
  /// In en, this message translates to:
  /// **'Save any preset or craft your own mix of 26 Vedic/Tropical slots or PowerGlove formulas.'**
  String get setWsNoSavedBody;

  /// No description provided for @setWsDeleteWidget.
  ///
  /// In en, this message translates to:
  /// **'Delete widget'**
  String get setWsDeleteWidget;

  /// No description provided for @setWsDeleteSavedWidget.
  ///
  /// In en, this message translates to:
  /// **'Delete saved widget'**
  String get setWsDeleteSavedWidget;

  /// No description provided for @setWsWallpaperLabel.
  ///
  /// In en, this message translates to:
  /// **'Widget wallpaper: {name}'**
  String setWsWallpaperLabel(String name);

  /// No description provided for @setWsWallpaperHeader.
  ///
  /// In en, this message translates to:
  /// **'WALLPAPER'**
  String get setWsWallpaperHeader;

  /// No description provided for @setWsTheme.
  ///
  /// In en, this message translates to:
  /// **'Theme'**
  String get setWsTheme;

  /// No description provided for @setWsModeSlots.
  ///
  /// In en, this message translates to:
  /// **'No-Code Modular Slots'**
  String get setWsModeSlots;

  /// No description provided for @setWsModeFormula.
  ///
  /// In en, this message translates to:
  /// **'Custom PowerGlove Formula'**
  String get setWsModeFormula;

  /// No description provided for @setWsWidgetTitle.
  ///
  /// In en, this message translates to:
  /// **'Widget Title'**
  String get setWsWidgetTitle;

  /// No description provided for @setWsPrivacyRedact.
  ///
  /// In en, this message translates to:
  /// **'Redact Personal if Locked'**
  String get setWsPrivacyRedact;

  /// No description provided for @setWsPrivacyNatal.
  ///
  /// In en, this message translates to:
  /// **'Show Linked Natal Always'**
  String get setWsPrivacyNatal;

  /// No description provided for @setWsPrivacySky.
  ///
  /// In en, this message translates to:
  /// **'Sky Only'**
  String get setWsPrivacySky;

  /// No description provided for @setWsLinkedCase.
  ///
  /// In en, this message translates to:
  /// **'Optional Linked Case (Dasha / Transits / ZR)'**
  String get setWsLinkedCase;

  /// No description provided for @setWsNoneSkyOnly.
  ///
  /// In en, this message translates to:
  /// **'None (Sky Only)'**
  String get setWsNoneSkyOnly;

  /// No description provided for @setWsPickSlots.
  ///
  /// In en, this message translates to:
  /// **'Pick up to 6 calculation metrics ({count}/6 selected):'**
  String setWsPickSlots(int count);

  /// No description provided for @setWsBodies.
  ///
  /// In en, this message translates to:
  /// **'Bodies'**
  String get setWsBodies;

  /// No description provided for @setWsMidpoint.
  ///
  /// In en, this message translates to:
  /// **'Midpoint'**
  String get setWsMidpoint;

  /// No description provided for @setWsFormulaHeader.
  ///
  /// In en, this message translates to:
  /// **'Sandboxed PowerGlove Formula (max 512 evaluation steps, offline & deterministic):'**
  String get setWsFormulaHeader;

  /// No description provided for @setWsEvaluateFormula.
  ///
  /// In en, this message translates to:
  /// **'Evaluate Formula'**
  String get setWsEvaluateFormula;

  /// No description provided for @setWsLivePreview.
  ///
  /// In en, this message translates to:
  /// **'LIVE PREVIEW'**
  String get setWsLivePreview;

  /// No description provided for @setWsSaveCustom.
  ///
  /// In en, this message translates to:
  /// **'Save Custom Widget & Sync OS'**
  String get setWsSaveCustom;

  /// No description provided for @setWsCustomItem.
  ///
  /// In en, this message translates to:
  /// **'Custom: {title}'**
  String setWsCustomItem(String title);

  /// No description provided for @setWsExportTarget.
  ///
  /// In en, this message translates to:
  /// **'Widget to Export / Pin'**
  String get setWsExportTarget;

  /// No description provided for @setWsShareCardHeader.
  ///
  /// In en, this message translates to:
  /// **'Social / Stories PNG Share Card (Offline Rasterizer)'**
  String get setWsShareCardHeader;

  /// No description provided for @setWsAspectStory.
  ///
  /// In en, this message translates to:
  /// **'9:16 Story'**
  String get setWsAspectStory;

  /// No description provided for @setWsAspectSquare.
  ///
  /// In en, this message translates to:
  /// **'1:1 Square'**
  String get setWsAspectSquare;

  /// No description provided for @setWsAspectWide.
  ///
  /// In en, this message translates to:
  /// **'16:9 Wide'**
  String get setWsAspectWide;

  /// No description provided for @setWsRenderCard.
  ///
  /// In en, this message translates to:
  /// **'Render Card PNG'**
  String get setWsRenderCard;

  /// No description provided for @setWsShareCard.
  ///
  /// In en, this message translates to:
  /// **'Share / Save PNG'**
  String get setWsShareCard;

  /// No description provided for @setWsPlatformInstall.
  ///
  /// In en, this message translates to:
  /// **'Platform Installation ({platform})'**
  String setWsPlatformInstall(String platform);

  /// No description provided for @setWsSupportsSummary.
  ///
  /// In en, this message translates to:
  /// **'Supports Android AppWidgets (Small/Medium/Large), iOS/macOS WidgetKit App Groups, Windows Adaptive Cards, and Web <parabola-widget>.'**
  String get setWsSupportsSummary;

  /// No description provided for @setWsPinAndroidSmall.
  ///
  /// In en, this message translates to:
  /// **'Pin Android Small'**
  String get setWsPinAndroidSmall;

  /// No description provided for @setWsPinMedium.
  ///
  /// In en, this message translates to:
  /// **'Medium'**
  String get setWsPinMedium;

  /// No description provided for @setWsPinLarge.
  ///
  /// In en, this message translates to:
  /// **'Large'**
  String get setWsPinLarge;

  /// No description provided for @setWsCopyAdaptive.
  ///
  /// In en, this message translates to:
  /// **'Copy Windows 11 Adaptive Card v1.5 JSON'**
  String get setWsCopyAdaptive;

  /// No description provided for @setWsCopyAdaptiveTooltip.
  ///
  /// In en, this message translates to:
  /// **'Copy Adaptive Card JSON'**
  String get setWsCopyAdaptiveTooltip;

  /// No description provided for @setWsCopiedAdaptive.
  ///
  /// In en, this message translates to:
  /// **'Copied Adaptive Card v1.5 JSON.'**
  String get setWsCopiedAdaptive;

  /// No description provided for @setWsCopyEmbed.
  ///
  /// In en, this message translates to:
  /// **'Copy Web <parabola-widget> Embed Snippet'**
  String get setWsCopyEmbed;

  /// No description provided for @setWsCopyEmbedTooltip.
  ///
  /// In en, this message translates to:
  /// **'Copy HTML snippet'**
  String get setWsCopyEmbedTooltip;

  /// No description provided for @setWsCopiedEmbed.
  ///
  /// In en, this message translates to:
  /// **'Copied <parabola-widget> HTML snippet.'**
  String get setWsCopiedEmbed;

  /// No description provided for @featLibResults.
  ///
  /// In en, this message translates to:
  /// **'{count, plural, =0{No results for \"{query}\"} =1{1 result for \"{query}\"} other{{count} results for \"{query}\"}}'**
  String featLibResults(int count, String query);

  /// No description provided for @featLibFirst200.
  ///
  /// In en, this message translates to:
  /// **'First 200 results for \"{query}\"'**
  String featLibFirst200(Object query);

  /// No description provided for @featLibDownloaded.
  ///
  /// In en, this message translates to:
  /// **'{title} downloaded'**
  String featLibDownloaded(Object title);

  /// No description provided for @featLibDownloadFailed.
  ///
  /// In en, this message translates to:
  /// **'Download failed: {error}'**
  String featLibDownloadFailed(Object error);

  /// No description provided for @featLibDownloadOfFailed.
  ///
  /// In en, this message translates to:
  /// **'Download of {title} failed'**
  String featLibDownloadOfFailed(Object title);

  /// No description provided for @featLibRemoved.
  ///
  /// In en, this message translates to:
  /// **'{title} removed'**
  String featLibRemoved(Object title);

  /// No description provided for @featLibTitle.
  ///
  /// In en, this message translates to:
  /// **'Resource Library'**
  String get featLibTitle;

  /// No description provided for @featLibSearchLabel.
  ///
  /// In en, this message translates to:
  /// **'Search all downloaded texts'**
  String get featLibSearchLabel;

  /// No description provided for @featSearch.
  ///
  /// In en, this message translates to:
  /// **'Search'**
  String get featSearch;

  /// No description provided for @featLibIntro.
  ///
  /// In en, this message translates to:
  /// **'Classic texts in the public domain. Downloads come straight from Project Gutenberg or the Internet Archive into this device; nothing passes through PARABOLA.'**
  String get featLibIntro;

  /// No description provided for @featLibByline.
  ///
  /// In en, this message translates to:
  /// **'{author}, trans. {translator}'**
  String featLibByline(Object author, Object translator);

  /// No description provided for @featLibLicencePg.
  ///
  /// In en, this message translates to:
  /// **'Public domain in the USA (Project Gutenberg).'**
  String get featLibLicencePg;

  /// No description provided for @featLibLicenceIa.
  ///
  /// In en, this message translates to:
  /// **'Published before 1929: public domain in the USA. OCR text from the scan; expect typos.'**
  String get featLibLicenceIa;

  /// No description provided for @featLibDownloadedState.
  ///
  /// In en, this message translates to:
  /// **'Downloaded'**
  String get featLibDownloadedState;

  /// No description provided for @featLibRead.
  ///
  /// In en, this message translates to:
  /// **'Read'**
  String get featLibRead;

  /// No description provided for @featLibRemove.
  ///
  /// In en, this message translates to:
  /// **'Remove'**
  String get featLibRemove;

  /// No description provided for @featLibDownloading.
  ///
  /// In en, this message translates to:
  /// **'Downloading…'**
  String get featLibDownloading;

  /// No description provided for @featLibDownload.
  ///
  /// In en, this message translates to:
  /// **'Download ({size})'**
  String featLibDownload(Object size);

  /// No description provided for @featLibFrontMatter.
  ///
  /// In en, this message translates to:
  /// **'Front matter'**
  String get featLibFrontMatter;

  /// No description provided for @featLibPart.
  ///
  /// In en, this message translates to:
  /// **'Part {n}'**
  String featLibPart(Object n);

  /// No description provided for @featLibBookmarkAdded.
  ///
  /// In en, this message translates to:
  /// **'Bookmark added'**
  String get featLibBookmarkAdded;

  /// No description provided for @featLibBookmarkRemoved.
  ///
  /// In en, this message translates to:
  /// **'Bookmark removed'**
  String get featLibBookmarkRemoved;

  /// No description provided for @featLibCitationCopied.
  ///
  /// In en, this message translates to:
  /// **'Citation copied'**
  String get featLibCitationCopied;

  /// No description provided for @featLibBookmarks.
  ///
  /// In en, this message translates to:
  /// **'Bookmarks'**
  String get featLibBookmarks;

  /// No description provided for @featLibContents.
  ///
  /// In en, this message translates to:
  /// **'Contents'**
  String get featLibContents;

  /// No description provided for @featLibBookmarked.
  ///
  /// In en, this message translates to:
  /// **'Bookmarked'**
  String get featLibBookmarked;

  /// No description provided for @featLibCurrent.
  ///
  /// In en, this message translates to:
  /// **'Current'**
  String get featLibCurrent;

  /// No description provided for @featLibNotDownloaded.
  ///
  /// In en, this message translates to:
  /// **'This text is not downloaded.'**
  String get featLibNotDownloaded;

  /// No description provided for @featLibContentsTooltip.
  ///
  /// In en, this message translates to:
  /// **'Contents and bookmarks'**
  String get featLibContentsTooltip;

  /// No description provided for @featLibRemoveBookmark.
  ///
  /// In en, this message translates to:
  /// **'Remove bookmark'**
  String get featLibRemoveBookmark;

  /// No description provided for @featLibBookmarkSection.
  ///
  /// In en, this message translates to:
  /// **'Bookmark this section'**
  String get featLibBookmarkSection;

  /// No description provided for @featLibSmallerText.
  ///
  /// In en, this message translates to:
  /// **'Smaller text'**
  String get featLibSmallerText;

  /// No description provided for @featLibLargerText.
  ///
  /// In en, this message translates to:
  /// **'Larger text'**
  String get featLibLargerText;

  /// No description provided for @featLibCopyCitation.
  ///
  /// In en, this message translates to:
  /// **'Copy citation'**
  String get featLibCopyCitation;

  /// No description provided for @featLibSectionOf.
  ///
  /// In en, this message translates to:
  /// **'Section {n} of {total}'**
  String featLibSectionOf(int n, int total);

  /// No description provided for @featLibShowFromStart.
  ///
  /// In en, this message translates to:
  /// **'Show from the start of this section'**
  String get featLibShowFromStart;

  /// No description provided for @featLibPrevSection.
  ///
  /// In en, this message translates to:
  /// **'Previous section'**
  String get featLibPrevSection;

  /// No description provided for @featLibNextSection.
  ///
  /// In en, this message translates to:
  /// **'Next section'**
  String get featLibNextSection;

  /// No description provided for @chartActualSkyUnavailable.
  ///
  /// In en, this message translates to:
  /// **'The actual sky is not available for this chart.'**
  String get chartActualSkyUnavailable;

  /// No description provided for @chartDashaAlertsSubscribed.
  ///
  /// In en, this message translates to:
  /// **'Subscribed to {system} Dasha alerts for this chart.'**
  String chartDashaAlertsSubscribed(String system);

  /// No description provided for @chartDashaAlertsUnsubscribed.
  ///
  /// In en, this message translates to:
  /// **'Unsubscribed from Dasha alerts for this chart.'**
  String get chartDashaAlertsUnsubscribed;

  /// No description provided for @chartDashaAlertsError.
  ///
  /// In en, this message translates to:
  /// **'Could not update Dasha alert subscription: {error}'**
  String chartDashaAlertsError(String error);

  /// No description provided for @chartOuterRingAdded.
  ///
  /// In en, this message translates to:
  /// **'Added {utc} as outer transit ring on original chart'**
  String chartOuterRingAdded(String utc);

  /// No description provided for @chartSaved.
  ///
  /// In en, this message translates to:
  /// **'Saved'**
  String get chartSaved;

  /// No description provided for @chartOuterRingSaved.
  ///
  /// In en, this message translates to:
  /// **'Saved outer transit ring \"{label}\" to Case'**
  String chartOuterRingSaved(String label);

  /// No description provided for @chartVargaSaved.
  ///
  /// In en, this message translates to:
  /// **'Saved {varga} to chart'**
  String chartVargaSaved(String varga);

  /// No description provided for @chartOpenDesktopWindow.
  ///
  /// In en, this message translates to:
  /// **'Open in New Desktop Window'**
  String get chartOpenDesktopWindow;

  /// No description provided for @chartSpokenBriefingTooltip.
  ///
  /// In en, this message translates to:
  /// **'Spoken Chart Briefing & Clock-Face Wheel'**
  String get chartSpokenBriefingTooltip;

  /// No description provided for @chartCastTooltip.
  ///
  /// In en, this message translates to:
  /// **'Cast / Wide TV Stage'**
  String get chartCastTooltip;

  /// No description provided for @chartTechniquesTooltip.
  ///
  /// In en, this message translates to:
  /// **'Astrological Techniques'**
  String get chartTechniquesTooltip;

  /// No description provided for @chartTechZr.
  ///
  /// In en, this message translates to:
  /// **'Zodiacal Releasing'**
  String get chartTechZr;

  /// No description provided for @chartTechDashas.
  ///
  /// In en, this message translates to:
  /// **'Vedic Dashas (Vimshottari)'**
  String get chartTechDashas;

  /// No description provided for @chartTechAcg.
  ///
  /// In en, this message translates to:
  /// **'Astrocartography'**
  String get chartTechAcg;

  /// No description provided for @chartTechLunations.
  ///
  /// In en, this message translates to:
  /// **'Lunations & Eclipses'**
  String get chartTechLunations;

  /// No description provided for @chartTechPlanetarium.
  ///
  /// In en, this message translates to:
  /// **'Live Planetarium'**
  String get chartTechPlanetarium;

  /// No description provided for @chartTechPatterns.
  ///
  /// In en, this message translates to:
  /// **'Pattern & Aspect Search'**
  String get chartTechPatterns;

  /// No description provided for @chartTechTimeline.
  ///
  /// In en, this message translates to:
  /// **'Full Timeline Scrubber'**
  String get chartTechTimeline;

  /// No description provided for @chartTechSidereal.
  ///
  /// In en, this message translates to:
  /// **'Sidereal Observatory'**
  String get chartTechSidereal;

  /// No description provided for @chartTechYearEphemeris.
  ///
  /// In en, this message translates to:
  /// **'Year Ephemeris (Last Resort)'**
  String get chartTechYearEphemeris;

  /// No description provided for @chartTechExport.
  ///
  /// In en, this message translates to:
  /// **'Export / Send to Drive or LAN'**
  String get chartTechExport;

  /// No description provided for @chartTechHumanDesign.
  ///
  /// In en, this message translates to:
  /// **'Human Design'**
  String get chartTechHumanDesign;

  /// No description provided for @chartMoreMenuTooltip.
  ///
  /// In en, this message translates to:
  /// **'Chart Style, Lenses & Options'**
  String get chartMoreMenuTooltip;

  /// No description provided for @chartMenuWallpaper.
  ///
  /// In en, this message translates to:
  /// **'Wallpaper & Frosted Glass'**
  String get chartMenuWallpaper;

  /// No description provided for @chartMenuContributeKb.
  ///
  /// In en, this message translates to:
  /// **'Contribute to KB'**
  String get chartMenuContributeKb;

  /// No description provided for @chartMenuHideLots.
  ///
  /// In en, this message translates to:
  /// **'Hide Lots (Fortune/Spirit)'**
  String get chartMenuHideLots;

  /// No description provided for @chartMenuShowLots.
  ///
  /// In en, this message translates to:
  /// **'Show Lots (Fortune/Spirit)'**
  String get chartMenuShowLots;

  /// No description provided for @chartMenuHideArabicParts.
  ///
  /// In en, this message translates to:
  /// **'Hide Arabic Parts Catalog'**
  String get chartMenuHideArabicParts;

  /// No description provided for @chartMenuShowArabicParts.
  ///
  /// In en, this message translates to:
  /// **'Arabic Parts Catalog (150+)'**
  String get chartMenuShowArabicParts;

  /// No description provided for @chartMenuHideFixedStars.
  ///
  /// In en, this message translates to:
  /// **'Hide Fixed Stars on Wheel'**
  String get chartMenuHideFixedStars;

  /// No description provided for @chartMenuShowFixedStars.
  ///
  /// In en, this message translates to:
  /// **'Show Fixed Stars on Wheel'**
  String get chartMenuShowFixedStars;

  /// No description provided for @chartMenuHideMidpoints.
  ///
  /// In en, this message translates to:
  /// **'Hide All Midpoints'**
  String get chartMenuHideMidpoints;

  /// No description provided for @chartMenuShowMidpoints.
  ///
  /// In en, this message translates to:
  /// **'Show All Midpoints'**
  String get chartMenuShowMidpoints;

  /// No description provided for @chartMenuHideAspectLines.
  ///
  /// In en, this message translates to:
  /// **'Hide Aspect Lines'**
  String get chartMenuHideAspectLines;

  /// No description provided for @chartMenuShowAspectLines.
  ///
  /// In en, this message translates to:
  /// **'Show Aspect Lines'**
  String get chartMenuShowAspectLines;

  /// No description provided for @chartHideTransits.
  ///
  /// In en, this message translates to:
  /// **'Hide Transits'**
  String get chartHideTransits;

  /// No description provided for @chartShowTransits.
  ///
  /// In en, this message translates to:
  /// **'Show Transits'**
  String get chartShowTransits;

  /// No description provided for @chartMenuAddWoundRing.
  ///
  /// In en, this message translates to:
  /// **'Add Wound as Outer Transit Ring'**
  String get chartMenuAddWoundRing;

  /// No description provided for @chartMenuSaveWound.
  ///
  /// In en, this message translates to:
  /// **'Save Wound Chart to Case / Tab'**
  String get chartMenuSaveWound;

  /// No description provided for @chartMenuShareQr.
  ///
  /// In en, this message translates to:
  /// **'Share via QR'**
  String get chartMenuShareQr;

  /// No description provided for @chartMenuHouseZodiac.
  ///
  /// In en, this message translates to:
  /// **'House & Zodiac Settings'**
  String get chartMenuHouseZodiac;

  /// No description provided for @chartMenuOpenNewTab.
  ///
  /// In en, this message translates to:
  /// **'Open in New Tab'**
  String get chartMenuOpenNewTab;

  /// No description provided for @chartMenuDefaultSettings.
  ///
  /// In en, this message translates to:
  /// **'Default Chart Settings (35+)'**
  String get chartMenuDefaultSettings;

  /// No description provided for @chartMenuAlertsRole.
  ///
  /// In en, this message translates to:
  /// **'Alerts, Client Role & Contact'**
  String get chartMenuAlertsRole;

  /// No description provided for @chartToggleShown.
  ///
  /// In en, this message translates to:
  /// **'{what} shown'**
  String chartToggleShown(String what);

  /// No description provided for @chartToggleHidden.
  ///
  /// In en, this message translates to:
  /// **'{what} hidden'**
  String chartToggleHidden(String what);

  /// No description provided for @chartAnnounceNow.
  ///
  /// In en, this message translates to:
  /// **'Now'**
  String get chartAnnounceNow;

  /// No description provided for @chartToggleLots.
  ///
  /// In en, this message translates to:
  /// **'Lots'**
  String get chartToggleLots;

  /// No description provided for @chartToggleAsteroids.
  ///
  /// In en, this message translates to:
  /// **'Asteroids'**
  String get chartToggleAsteroids;

  /// No description provided for @chartToggleFixedStars.
  ///
  /// In en, this message translates to:
  /// **'Fixed stars'**
  String get chartToggleFixedStars;

  /// No description provided for @chartToggleMidpoints.
  ///
  /// In en, this message translates to:
  /// **'Midpoints'**
  String get chartToggleMidpoints;

  /// No description provided for @chartUncertaintyWindow.
  ///
  /// In en, this message translates to:
  /// **'TIME UNCERTAINTY WINDOW (±{hours}h)'**
  String chartUncertaintyWindow(String hours);

  /// No description provided for @chartHouselessWindow.
  ///
  /// In en, this message translates to:
  /// **'HOUSELESS CHART • ±{hours}h WINDOW'**
  String chartHouselessWindow(String hours);

  /// No description provided for @chartBiwheelBanner.
  ///
  /// In en, this message translates to:
  /// **'BIWHEEL: {inner} × {outer}'**
  String chartBiwheelBanner(String inner, String outer);

  /// No description provided for @chartSwap.
  ///
  /// In en, this message translates to:
  /// **'Swap'**
  String get chartSwap;

  /// No description provided for @chartOuterRingBanner.
  ///
  /// In en, this message translates to:
  /// **'OUTER TRANSIT RING: {inner} × {utc}'**
  String chartOuterRingBanner(String inner, String utc);

  /// No description provided for @chartOuterRingsBanner.
  ///
  /// In en, this message translates to:
  /// **'{count} OUTER RINGS • {inner}'**
  String chartOuterRingsBanner(int count, String inner);

  /// No description provided for @chartClearAll.
  ///
  /// In en, this message translates to:
  /// **'Clear All'**
  String get chartClearAll;

  /// No description provided for @chartRingOuter.
  ///
  /// In en, this message translates to:
  /// **'Outer'**
  String get chartRingOuter;

  /// No description provided for @chartRingN.
  ///
  /// In en, this message translates to:
  /// **'Ring {n}'**
  String chartRingN(int n);

  /// No description provided for @chartRingOpenTooltip.
  ///
  /// In en, this message translates to:
  /// **'Open transit ring in standalone tab'**
  String get chartRingOpenTooltip;

  /// No description provided for @chartRingRemoveTooltip.
  ///
  /// In en, this message translates to:
  /// **'Remove outer transit ring'**
  String get chartRingRemoveTooltip;

  /// No description provided for @chartLiveTransitsRing.
  ///
  /// In en, this message translates to:
  /// **'Live Transits Ring: {utc}'**
  String chartLiveTransitsRing(String utc);

  /// No description provided for @chartHideLive.
  ///
  /// In en, this message translates to:
  /// **'Hide Live'**
  String get chartHideLive;

  /// No description provided for @chartRingLive.
  ///
  /// In en, this message translates to:
  /// **'Live {moment}'**
  String chartRingLive(String moment);

  /// No description provided for @toolObsSectionOverview.
  ///
  /// In en, this message translates to:
  /// **'Overview'**
  String get toolObsSectionOverview;

  /// No description provided for @toolObsSectionVargaExplorer.
  ///
  /// In en, this message translates to:
  /// **'Varga Explorer (D1–D150)'**
  String get toolObsSectionVargaExplorer;

  /// No description provided for @toolObsSectionShadbala.
  ///
  /// In en, this message translates to:
  /// **'Shadbala & Avasthas'**
  String get toolObsSectionShadbala;

  /// No description provided for @toolObsSectionAshtakavarga.
  ///
  /// In en, this message translates to:
  /// **'Ashtakavarga & Kakshyas'**
  String get toolObsSectionAshtakavarga;

  /// No description provided for @toolObsSectionYogas.
  ///
  /// In en, this message translates to:
  /// **'Classical Yogas'**
  String get toolObsSectionYogas;

  /// No description provided for @toolObsSectionSpecialLagnas.
  ///
  /// In en, this message translates to:
  /// **'Special Lagnas & Upagrahas'**
  String get toolObsSectionSpecialLagnas;

  /// No description provided for @toolObsSectionDashaExplorer.
  ///
  /// In en, this message translates to:
  /// **'Dasha Explorer'**
  String get toolObsSectionDashaExplorer;

  /// No description provided for @toolObsSectionJaimini.
  ///
  /// In en, this message translates to:
  /// **'Jaimini Sutras'**
  String get toolObsSectionJaimini;

  /// No description provided for @toolObsSectionNakshatra.
  ///
  /// In en, this message translates to:
  /// **'Nakshatra & Ashtakoota'**
  String get toolObsSectionNakshatra;

  /// No description provided for @toolObsSectionPanchanga.
  ///
  /// In en, this message translates to:
  /// **'Daily Panchanga'**
  String get toolObsSectionPanchanga;

  /// No description provided for @toolObsSectionMuhurta.
  ///
  /// In en, this message translates to:
  /// **'Electional Muhurta'**
  String get toolObsSectionMuhurta;

  /// No description provided for @toolObsSectionVarshaphala.
  ///
  /// In en, this message translates to:
  /// **'Varshaphala & KP 249'**
  String get toolObsSectionVarshaphala;

  /// No description provided for @toolObsSectionDignities.
  ///
  /// In en, this message translates to:
  /// **'Dignities & Bounds'**
  String get toolObsSectionDignities;

  /// No description provided for @toolObsSectionMasterOfNativity.
  ///
  /// In en, this message translates to:
  /// **'Master of the Nativity'**
  String get toolObsSectionMasterOfNativity;

  /// No description provided for @toolObsSectionAntiscia.
  ///
  /// In en, this message translates to:
  /// **'Antiscia & Mirrors'**
  String get toolObsSectionAntiscia;

  /// No description provided for @toolObsSectionOverlays.
  ///
  /// In en, this message translates to:
  /// **'Chart Overlays Control'**
  String get toolObsSectionOverlays;

  /// No description provided for @toolObsSectionZr.
  ///
  /// In en, this message translates to:
  /// **'Zodiacal Releasing Bridge'**
  String get toolObsSectionZr;

  /// No description provided for @toolObsSectionProfections.
  ///
  /// In en, this message translates to:
  /// **'Profections & Firdaria'**
  String get toolObsSectionProfections;

  /// No description provided for @toolObsSectionDirections.
  ///
  /// In en, this message translates to:
  /// **'Distributions & Directions'**
  String get toolObsSectionDirections;

  /// No description provided for @toolObsSectionTropicalCharts.
  ///
  /// In en, this message translates to:
  /// **'Returns, Harmonics & 90° Dial'**
  String get toolObsSectionTropicalCharts;

  /// No description provided for @toolObsSectionProgressions.
  ///
  /// In en, this message translates to:
  /// **'Progressions, Solar Arc & Returns'**
  String get toolObsSectionProgressions;

  /// No description provided for @toolObsSectionElectional.
  ///
  /// In en, this message translates to:
  /// **'Electional, Horary & Hours'**
  String get toolObsSectionElectional;

  /// No description provided for @toolObsSectionTemporalLab.
  ///
  /// In en, this message translates to:
  /// **'Temporal Query Lab'**
  String get toolObsSectionTemporalLab;

  /// No description provided for @toolObsLiveResearchEpoch.
  ///
  /// In en, this message translates to:
  /// **'Live Research Epoch'**
  String get toolObsLiveResearchEpoch;

  /// No description provided for @toolObsChartFallback.
  ///
  /// In en, this message translates to:
  /// **'Observatory Chart'**
  String get toolObsChartFallback;

  /// No description provided for @toolObsBothTraditions.
  ///
  /// In en, this message translates to:
  /// **'Both'**
  String get toolObsBothTraditions;

  /// No description provided for @toolObsNativeActive.
  ///
  /// In en, this message translates to:
  /// **'DE441 Native Active'**
  String get toolObsNativeActive;

  /// No description provided for @toolObsOfflinePreview.
  ///
  /// In en, this message translates to:
  /// **'Offline / Test Preview'**
  String get toolObsOfflinePreview;

  /// No description provided for @toolObsComputationNotice.
  ///
  /// In en, this message translates to:
  /// **'Computation Notice'**
  String get toolObsComputationNotice;

  /// No description provided for @toolObsQueryBuilderTitle.
  ///
  /// In en, this message translates to:
  /// **'Smith-Rule Temporal Query Builder'**
  String get toolObsQueryBuilderTitle;

  /// No description provided for @toolObsQueryBuilderSubtitle.
  ///
  /// In en, this message translates to:
  /// **'Combines Dasha, ZR, Firdaria, Profection & Hermite DE441 Transits'**
  String get toolObsQueryBuilderSubtitle;

  /// No description provided for @toolObsProfectionCondition.
  ///
  /// In en, this message translates to:
  /// **'Profection House Condition:'**
  String get toolObsProfectionCondition;

  /// No description provided for @toolObsTraceTitle.
  ///
  /// In en, this message translates to:
  /// **'Query Execution Trace (Smith-Rule Cost Pushdown)'**
  String get toolObsTraceTitle;

  /// No description provided for @toolObsColPredicate.
  ///
  /// In en, this message translates to:
  /// **'Predicate'**
  String get toolObsColPredicate;

  /// No description provided for @toolObsColSmithCost.
  ///
  /// In en, this message translates to:
  /// **'Smith Cost'**
  String get toolObsColSmithCost;

  /// No description provided for @toolObsColInput.
  ///
  /// In en, this message translates to:
  /// **'Input (d)'**
  String get toolObsColInput;

  /// No description provided for @toolObsColOut.
  ///
  /// In en, this message translates to:
  /// **'Out (d)'**
  String get toolObsColOut;

  /// No description provided for @toolObsColIntervals.
  ///
  /// In en, this message translates to:
  /// **'Intervals'**
  String get toolObsColIntervals;

  /// No description provided for @toolObsMatchingIntervals.
  ///
  /// In en, this message translates to:
  /// **'Matching Time Intervals ({count})'**
  String toolObsMatchingIntervals(Object count);

  /// No description provided for @toolObsTapRunQuery.
  ///
  /// In en, this message translates to:
  /// **'Tap \"{button}\" to compute matching intervals.'**
  String toolObsTapRunQuery(Object button);

  /// No description provided for @toolObsExportedCsv.
  ///
  /// In en, this message translates to:
  /// **'Exported CSV (Copied to Clipboard)'**
  String get toolObsExportedCsv;

  /// No description provided for @caseCreateLocationDetectFailed.
  ///
  /// In en, this message translates to:
  /// **'Could not detect your location. Try setting it manually in Settings.'**
  String get caseCreateLocationDetectFailed;

  /// No description provided for @caseCreateDiscardMessage.
  ///
  /// In en, this message translates to:
  /// **'You have unsaved chart details that have not been saved yet.'**
  String get caseCreateDiscardMessage;

  /// No description provided for @caseCreateDiscardConfirm.
  ///
  /// In en, this message translates to:
  /// **'Discard Changes'**
  String get caseCreateDiscardConfirm;

  /// No description provided for @caseCreateAddChartHeading.
  ///
  /// In en, this message translates to:
  /// **'ADD CHART TO CASE'**
  String get caseCreateAddChartHeading;

  /// No description provided for @caseCreateCaseTypeSection.
  ///
  /// In en, this message translates to:
  /// **'CASE TYPE'**
  String get caseCreateCaseTypeSection;

  /// No description provided for @caseCreateTypeNatal.
  ///
  /// In en, this message translates to:
  /// **'NATAL CHART'**
  String get caseCreateTypeNatal;

  /// No description provided for @caseCreateTypeCelebrity.
  ///
  /// In en, this message translates to:
  /// **'CELEBRITY'**
  String get caseCreateTypeCelebrity;

  /// No description provided for @caseCreateTypeEvent.
  ///
  /// In en, this message translates to:
  /// **'EVENT CHART'**
  String get caseCreateTypeEvent;

  /// No description provided for @caseCreateTypeElection.
  ///
  /// In en, this message translates to:
  /// **'ELECTION'**
  String get caseCreateTypeElection;

  /// No description provided for @caseCreateTypeRelationship.
  ///
  /// In en, this message translates to:
  /// **'RELATIONSHIP'**
  String get caseCreateTypeRelationship;

  /// No description provided for @caseCreateTypeInvestigation.
  ///
  /// In en, this message translates to:
  /// **'INVESTIGATION'**
  String get caseCreateTypeInvestigation;

  /// No description provided for @caseCreateChartRoleSection.
  ///
  /// In en, this message translates to:
  /// **'CHART ROLE IN CASE'**
  String get caseCreateChartRoleSection;

  /// No description provided for @caseCreateRoleNatal.
  ///
  /// In en, this message translates to:
  /// **'Natal'**
  String get caseCreateRoleNatal;

  /// No description provided for @caseCreateRolePartner.
  ///
  /// In en, this message translates to:
  /// **'Partner'**
  String get caseCreateRolePartner;

  /// No description provided for @caseCreateRoleEvent.
  ///
  /// In en, this message translates to:
  /// **'Event'**
  String get caseCreateRoleEvent;

  /// No description provided for @caseCreateRoleTransit.
  ///
  /// In en, this message translates to:
  /// **'Transit'**
  String get caseCreateRoleTransit;

  /// No description provided for @caseCreateRoleYearProfile.
  ///
  /// In en, this message translates to:
  /// **'Year Profile'**
  String get caseCreateRoleYearProfile;

  /// No description provided for @caseCreateElectionTitle.
  ///
  /// In en, this message translates to:
  /// **'ELECTION TITLE'**
  String get caseCreateElectionTitle;

  /// No description provided for @caseCreateEventTitle.
  ///
  /// In en, this message translates to:
  /// **'EVENT TITLE'**
  String get caseCreateEventTitle;

  /// No description provided for @caseCreateNativeName.
  ///
  /// In en, this message translates to:
  /// **'NATIVE NAME'**
  String get caseCreateNativeName;

  /// No description provided for @caseCreateChartLabelHint.
  ///
  /// In en, this message translates to:
  /// **'e.g. Partner Natal or Solar Return'**
  String get caseCreateChartLabelHint;

  /// No description provided for @caseCreateElectionHint.
  ///
  /// In en, this message translates to:
  /// **'e.g. Shop opening'**
  String get caseCreateElectionHint;

  /// No description provided for @caseCreateEventHint.
  ///
  /// In en, this message translates to:
  /// **'e.g. Solar Eclipse'**
  String get caseCreateEventHint;

  /// No description provided for @caseCreateNameHint.
  ///
  /// In en, this message translates to:
  /// **'e.g. Aileen'**
  String get caseCreateNameHint;

  /// No description provided for @caseCreatePronounsLabel.
  ///
  /// In en, this message translates to:
  /// **'PRONOUNS (OPTIONAL)'**
  String get caseCreatePronounsLabel;

  /// No description provided for @caseCreatePronounsHint.
  ///
  /// In en, this message translates to:
  /// **'e.g. she/her, he/him, they/them'**
  String get caseCreatePronounsHint;

  /// No description provided for @caseCreateDesignationSection.
  ///
  /// In en, this message translates to:
  /// **'SUBJECT DESIGNATION & ALERTS'**
  String get caseCreateDesignationSection;

  /// No description provided for @caseCreateAlertsSelf.
  ///
  /// In en, this message translates to:
  /// **'Auto-receive personal guidance alerts'**
  String get caseCreateAlertsSelf;

  /// No description provided for @caseCreateAlertsClient.
  ///
  /// In en, this message translates to:
  /// **'Opt-in to client check-in alerts (e.g. Saturn Return)'**
  String get caseCreateAlertsClient;

  /// No description provided for @caseCreateAlertsOther.
  ///
  /// In en, this message translates to:
  /// **'Opt-in to transit & return alerts for this chart'**
  String get caseCreateAlertsOther;

  /// No description provided for @caseCreateContactSection.
  ///
  /// In en, this message translates to:
  /// **'CONTACT INFO & ADDRESS (OPTIONAL)'**
  String get caseCreateContactSection;

  /// No description provided for @caseCreateContactSubtitle.
  ///
  /// In en, this message translates to:
  /// **'Phone, email, mailing address & OS Contacts / .vcf import'**
  String get caseCreateContactSubtitle;

  /// No description provided for @caseCreateImportOsContacts.
  ///
  /// In en, this message translates to:
  /// **'Import from OS Contacts'**
  String get caseCreateImportOsContacts;

  /// No description provided for @caseCreateImportVcf.
  ///
  /// In en, this message translates to:
  /// **'Import .vcf Card'**
  String get caseCreateImportVcf;

  /// No description provided for @caseCreateFullContactName.
  ///
  /// In en, this message translates to:
  /// **'Full Contact Name'**
  String get caseCreateFullContactName;

  /// No description provided for @caseCreateEmptyFolder.
  ///
  /// In en, this message translates to:
  /// **'Create empty case folder first (add charts later)'**
  String get caseCreateEmptyFolder;

  /// No description provided for @caseCreateDatePrecisionSection.
  ///
  /// In en, this message translates to:
  /// **'DATE PRECISION'**
  String get caseCreateDatePrecisionSection;

  /// No description provided for @caseCreateDateFull.
  ///
  /// In en, this message translates to:
  /// **'Full Date'**
  String get caseCreateDateFull;

  /// No description provided for @caseCreateDateYearMonth.
  ///
  /// In en, this message translates to:
  /// **'Year + Month'**
  String get caseCreateDateYearMonth;

  /// No description provided for @caseCreateDateYearOnly.
  ///
  /// In en, this message translates to:
  /// **'Year Only'**
  String get caseCreateDateYearOnly;

  /// No description provided for @caseCreateTimePrecisionSection.
  ///
  /// In en, this message translates to:
  /// **'TIME PRECISION'**
  String get caseCreateTimePrecisionSection;

  /// No description provided for @caseCreateTimeExact.
  ///
  /// In en, this message translates to:
  /// **'Exact Time'**
  String get caseCreateTimeExact;

  /// No description provided for @caseCreateTimeSunrise.
  ///
  /// In en, this message translates to:
  /// **'Sunrise'**
  String get caseCreateTimeSunrise;

  /// No description provided for @caseCreateTimeNoon.
  ///
  /// In en, this message translates to:
  /// **'Noon'**
  String get caseCreateTimeNoon;

  /// No description provided for @caseCreateTimeUnknown.
  ///
  /// In en, this message translates to:
  /// **'Unknown'**
  String get caseCreateTimeUnknown;

  /// No description provided for @caseCreateYearSection.
  ///
  /// In en, this message translates to:
  /// **'YEAR (YYYY)'**
  String get caseCreateYearSection;

  /// No description provided for @caseCreateYearMonthSection.
  ///
  /// In en, this message translates to:
  /// **'YEAR & MONTH (YYYY-MM)'**
  String get caseCreateYearMonthSection;

  /// No description provided for @caseCreateLocalDateTimeSection.
  ///
  /// In en, this message translates to:
  /// **'LOCAL DATE & TIME'**
  String get caseCreateLocalDateTimeSection;

  /// No description provided for @caseCreateYearHint.
  ///
  /// In en, this message translates to:
  /// **'e.g. 1995'**
  String get caseCreateYearHint;

  /// No description provided for @caseCreateMonthHint.
  ///
  /// In en, this message translates to:
  /// **'e.g. July 1995'**
  String get caseCreateMonthHint;

  /// No description provided for @caseCreateDateTimeHint.
  ///
  /// In en, this message translates to:
  /// **'e.g. Jul 14 1995 6:12 pm'**
  String get caseCreateDateTimeHint;

  /// No description provided for @caseCreateDateHint.
  ///
  /// In en, this message translates to:
  /// **'e.g. Jul 14 1995'**
  String get caseCreateDateHint;

  /// No description provided for @caseCreatePickDate.
  ///
  /// In en, this message translates to:
  /// **'Pick Date'**
  String get caseCreatePickDate;

  /// No description provided for @caseCreatePickTime.
  ///
  /// In en, this message translates to:
  /// **'Pick Time'**
  String get caseCreatePickTime;

  /// No description provided for @caseCreateLocationSection.
  ///
  /// In en, this message translates to:
  /// **'LOCATION (OPTIONAL — BLANK FOR HOUSELESS)'**
  String get caseCreateLocationSection;

  /// No description provided for @caseCreateLocationHint.
  ///
  /// In en, this message translates to:
  /// **'City, State, Country (or leave blank)'**
  String get caseCreateLocationHint;

  /// No description provided for @caseCreateDetectLocationTooltip.
  ///
  /// In en, this message translates to:
  /// **'Use Current Detected Location'**
  String get caseCreateDetectLocationTooltip;

  /// No description provided for @caseCreateClearLocationTooltip.
  ///
  /// In en, this message translates to:
  /// **'Clear location'**
  String get caseCreateClearLocationTooltip;

  /// No description provided for @caseCreateUseManualLocation.
  ///
  /// In en, this message translates to:
  /// **'Use Manual Location ({name})'**
  String caseCreateUseManualLocation(String name);

  /// No description provided for @caseCreateManualLocationSet.
  ///
  /// In en, this message translates to:
  /// **'set'**
  String get caseCreateManualLocationSet;

  /// No description provided for @caseCreateUseCurrentLocation.
  ///
  /// In en, this message translates to:
  /// **'Use My Current Location'**
  String get caseCreateUseCurrentLocation;

  /// No description provided for @caseCreateYearOnlyNote.
  ///
  /// In en, this message translates to:
  /// **'Year-only entries generate a 12-month Ephemeris Breakdown + sparse planet ranges.'**
  String get caseCreateYearOnlyNote;

  /// No description provided for @caseCreateMonthOnlyNote.
  ///
  /// In en, this message translates to:
  /// **'Month-only entries produce a houseless sparse chart with uncertainty arcs.'**
  String get caseCreateMonthOnlyNote;

  /// No description provided for @caseCreateBlankLocationNote.
  ///
  /// In en, this message translates to:
  /// **'Blank location computes a houseless chart with ±12h timezone uncertainty.'**
  String get caseCreateBlankLocationNote;

  /// No description provided for @caseCreateResolvedLocationNote.
  ///
  /// In en, this message translates to:
  /// **'Resolved coordinates anchor Placidus/Whole Sign houses & local sky.'**
  String get caseCreateResolvedLocationNote;

  /// No description provided for @caseCreateHouseSystemSection.
  ///
  /// In en, this message translates to:
  /// **'HOUSE SYSTEM'**
  String get caseCreateHouseSystemSection;

  /// No description provided for @caseCreateSelectHouseSystem.
  ///
  /// In en, this message translates to:
  /// **'Select house system'**
  String get caseCreateSelectHouseSystem;

  /// No description provided for @caseCreateZodiacSection.
  ///
  /// In en, this message translates to:
  /// **'ZODIAC SYSTEM'**
  String get caseCreateZodiacSection;

  /// No description provided for @caseCreateWorkspaceButton.
  ///
  /// In en, this message translates to:
  /// **'CREATE CASE WORKSPACE'**
  String get caseCreateWorkspaceButton;

  /// No description provided for @caseCreateSaveChangesButton.
  ///
  /// In en, this message translates to:
  /// **'SAVE CHANGES'**
  String get caseCreateSaveChangesButton;

  /// No description provided for @caseCreateCalculateButton.
  ///
  /// In en, this message translates to:
  /// **'CALCULATE CHART'**
  String get caseCreateCalculateButton;

  /// No description provided for @caseCreateReadAs.
  ///
  /// In en, this message translates to:
  /// **'Read as {when}'**
  String caseCreateReadAs(String when);

  /// No description provided for @caseCreateFormatYear.
  ///
  /// In en, this message translates to:
  /// **'a year, like 1995'**
  String get caseCreateFormatYear;

  /// No description provided for @caseCreateFormatMonth.
  ///
  /// In en, this message translates to:
  /// **'a month and year, like July 1995'**
  String get caseCreateFormatMonth;

  /// No description provided for @caseCreateFormatDateTime.
  ///
  /// In en, this message translates to:
  /// **'a date and time, like Jul 14, 1995 6:12 PM'**
  String get caseCreateFormatDateTime;

  /// No description provided for @caseCreateFormatDate.
  ///
  /// In en, this message translates to:
  /// **'a date, like Jul 14, 1995'**
  String get caseCreateFormatDate;

  /// No description provided for @caseCreateTryFormat.
  ///
  /// In en, this message translates to:
  /// **'Try {format}'**
  String caseCreateTryFormat(String format);

  /// No description provided for @caseCreateReasonTryFormat.
  ///
  /// In en, this message translates to:
  /// **'{reason}. Try {format}'**
  String caseCreateReasonTryFormat(String reason, String format);

  /// No description provided for @caseCreateCreateFailed.
  ///
  /// In en, this message translates to:
  /// **'Could not create case: {error}'**
  String caseCreateCreateFailed(String error);

  /// No description provided for @caseCreateEnterDateAs.
  ///
  /// In en, this message translates to:
  /// **'Enter the date & time as {format}'**
  String caseCreateEnterDateAs(String format);

  /// No description provided for @caseCreateLocationNotFound.
  ///
  /// In en, this message translates to:
  /// **'Could not find \"{place}\" — select from city suggestions'**
  String caseCreateLocationNotFound(String place);

  /// No description provided for @caseCreateLocationNotFoundOrBlank.
  ///
  /// In en, this message translates to:
  /// **'Could not find \"{place}\" — select from city suggestions or leave blank'**
  String caseCreateLocationNotFoundOrBlank(String place);

  /// No description provided for @caseCreateSaveFailed.
  ///
  /// In en, this message translates to:
  /// **'Could not save case: {error}'**
  String caseCreateSaveFailed(String error);

  /// No description provided for @setNotifUpdateFailed.
  ///
  /// In en, this message translates to:
  /// **'Could not update alert settings: {error}'**
  String setNotifUpdateFailed(String error);

  /// No description provided for @setNotifCaseLoadFailed.
  ///
  /// In en, this message translates to:
  /// **'Case could not be loaded (check lock status).'**
  String get setNotifCaseLoadFailed;

  /// No description provided for @setNotifTitle.
  ///
  /// In en, this message translates to:
  /// **'Notification Bus & Client Alerts'**
  String get setNotifTitle;

  /// No description provided for @setNotifEvaluateTooltip.
  ///
  /// In en, this message translates to:
  /// **'Evaluate Transits & Alerts Now'**
  String get setNotifEvaluateTooltip;

  /// No description provided for @setNotifTabAlerts.
  ///
  /// In en, this message translates to:
  /// **'Alerts ({count})'**
  String setNotifTabAlerts(int count);

  /// No description provided for @setNotifTabSettings.
  ///
  /// In en, this message translates to:
  /// **'Subscriptions & Settings'**
  String get setNotifTabSettings;

  /// No description provided for @setNotifBlocked.
  ///
  /// In en, this message translates to:
  /// **'System notifications are off for PARABOLA. Alerts are kept here until you allow them.'**
  String get setNotifBlocked;

  /// No description provided for @setNotifAllow.
  ///
  /// In en, this message translates to:
  /// **'Allow'**
  String get setNotifAllow;

  /// No description provided for @setNotifLoadFailed.
  ///
  /// In en, this message translates to:
  /// **'Failed loading notifications'**
  String get setNotifLoadFailed;

  /// No description provided for @setNotifEmptyTitle.
  ///
  /// In en, this message translates to:
  /// **'No upcoming alerts in the current window.'**
  String get setNotifEmptyTitle;

  /// No description provided for @setNotifEmptyBody.
  ///
  /// In en, this message translates to:
  /// **'Your own investigator chart is monitored automatically unless opted out. Other human & client charts appear here when opted in.'**
  String get setNotifEmptyBody;

  /// No description provided for @setNotifToday.
  ///
  /// In en, this message translates to:
  /// **'Today'**
  String get setNotifToday;

  /// No description provided for @setNotifInDays.
  ///
  /// In en, this message translates to:
  /// **'In {days}d'**
  String setNotifInDays(int days);

  /// No description provided for @setNotifDaysAgo.
  ///
  /// In en, this message translates to:
  /// **'{days}d ago'**
  String setNotifDaysAgo(int days);

  /// No description provided for @setNotifBadgeClient.
  ///
  /// In en, this message translates to:
  /// **'CLIENT CHECK-IN'**
  String get setNotifBadgeClient;

  /// No description provided for @setNotifBadgePersonal.
  ///
  /// In en, this message translates to:
  /// **'PERSONAL'**
  String get setNotifBadgePersonal;

  /// No description provided for @setNotifBadgeDasha.
  ///
  /// In en, this message translates to:
  /// **'DASHA'**
  String get setNotifBadgeDasha;

  /// No description provided for @setNotifAlertActions.
  ///
  /// In en, this message translates to:
  /// **'Alert actions'**
  String get setNotifAlertActions;

  /// No description provided for @setNotifSnooze24h.
  ///
  /// In en, this message translates to:
  /// **'Snooze 24 hours'**
  String get setNotifSnooze24h;

  /// No description provided for @setNotifSnooze3d.
  ///
  /// In en, this message translates to:
  /// **'Snooze 3 days'**
  String get setNotifSnooze3d;

  /// No description provided for @setNotifSnooze7d.
  ///
  /// In en, this message translates to:
  /// **'Snooze 7 days'**
  String get setNotifSnooze7d;

  /// No description provided for @setNotifDismissAlert.
  ///
  /// In en, this message translates to:
  /// **'Dismiss alert'**
  String get setNotifDismissAlert;

  /// No description provided for @setNotifHouse.
  ///
  /// In en, this message translates to:
  /// **'House {n}'**
  String setNotifHouse(int n);

  /// No description provided for @setNotifDismiss.
  ///
  /// In en, this message translates to:
  /// **'Dismiss'**
  String get setNotifDismiss;

  /// No description provided for @setNotifBehavior.
  ///
  /// In en, this message translates to:
  /// **'Notification Bus Behavior'**
  String get setNotifBehavior;

  /// No description provided for @setNotifEnable.
  ///
  /// In en, this message translates to:
  /// **'Enable Proactive Notification Bus'**
  String get setNotifEnable;

  /// No description provided for @setNotifEnableSubtitle.
  ///
  /// In en, this message translates to:
  /// **'Evaluate upcoming lunations, transits, lifecycle returns, and ZR shifts in the background.'**
  String get setNotifEnableSubtitle;

  /// No description provided for @setNotifInvestigatorAuto.
  ///
  /// In en, this message translates to:
  /// **'Auto-Alert on Investigator Chart'**
  String get setNotifInvestigatorAuto;

  /// No description provided for @setNotifInvestigatorAutoSubtitle.
  ///
  /// In en, this message translates to:
  /// **'Your own chart receives advance alerts automatically unless you opt out here (or override per chart below).'**
  String get setNotifInvestigatorAutoSubtitle;

  /// No description provided for @setNotifAdvanceLead.
  ///
  /// In en, this message translates to:
  /// **'Advance Lead'**
  String get setNotifAdvanceLead;

  /// No description provided for @setNotifSameDay.
  ///
  /// In en, this message translates to:
  /// **'Same day'**
  String get setNotifSameDay;

  /// No description provided for @setNotifDaysBefore.
  ///
  /// In en, this message translates to:
  /// **'{days} days before'**
  String setNotifDaysBefore(int days);

  /// No description provided for @setNotifScanHorizon.
  ///
  /// In en, this message translates to:
  /// **'Scan Horizon'**
  String get setNotifScanHorizon;

  /// No description provided for @setNotifNextDays.
  ///
  /// In en, this message translates to:
  /// **'Next {days} days'**
  String setNotifNextDays(int days);

  /// No description provided for @setNotifCheckCadence.
  ///
  /// In en, this message translates to:
  /// **'Check Cadence'**
  String get setNotifCheckCadence;

  /// No description provided for @setNotifEveryHours.
  ///
  /// In en, this message translates to:
  /// **'Every {hours}h'**
  String setNotifEveryHours(int hours);

  /// No description provided for @setNotifEveryMinutes.
  ///
  /// In en, this message translates to:
  /// **'Every {minutes}m'**
  String setNotifEveryMinutes(int minutes);

  /// No description provided for @setNotifQuietHours.
  ///
  /// In en, this message translates to:
  /// **'Quiet Hours ({start}:00–{end}:00)'**
  String setNotifQuietHours(String start, String end);

  /// No description provided for @setNotifExtraPoints.
  ///
  /// In en, this message translates to:
  /// **'Extra Natal Points'**
  String get setNotifExtraPoints;

  /// No description provided for @setNotifExtraPointsBody.
  ///
  /// In en, this message translates to:
  /// **'Outer-planet transit alerts watch natal Sun, Moon, Venus, Mars and the angles. Add any other points you want watched: planets, asteroids, lots or midpoints.'**
  String get setNotifExtraPointsBody;

  /// No description provided for @setNotifWatchMidpoint.
  ///
  /// In en, this message translates to:
  /// **'Watch a midpoint'**
  String get setNotifWatchMidpoint;

  /// No description provided for @setNotifChoosePoints.
  ///
  /// In en, this message translates to:
  /// **'Choose points'**
  String get setNotifChoosePoints;

  /// No description provided for @setNotifExtraPointsSheet.
  ///
  /// In en, this message translates to:
  /// **'Extra natal points to watch'**
  String get setNotifExtraPointsSheet;

  /// No description provided for @setNotifCategories.
  ///
  /// In en, this message translates to:
  /// **'Alert Categories & Zodiacal Releasing Lots'**
  String get setNotifCategories;

  /// No description provided for @setNotifCatLunations.
  ///
  /// In en, this message translates to:
  /// **'New & Full Moons (with natal house)'**
  String get setNotifCatLunations;

  /// No description provided for @setNotifCatEclipses.
  ///
  /// In en, this message translates to:
  /// **'Solar & Lunar Eclipses'**
  String get setNotifCatEclipses;

  /// No description provided for @setNotifCatReturns.
  ///
  /// In en, this message translates to:
  /// **'Lifecycle Returns (Saturn, Jupiter, Uranus Opposition, Chiron, Nodal)'**
  String get setNotifCatReturns;

  /// No description provided for @setNotifCatTransits.
  ///
  /// In en, this message translates to:
  /// **'Major Outer-to-Inner Transits & Profection Time Lord Hits'**
  String get setNotifCatTransits;

  /// No description provided for @setNotifCatZr.
  ///
  /// In en, this message translates to:
  /// **'Major Zodiacal Releasing L1 / L2 Chapter Shifts'**
  String get setNotifCatZr;

  /// No description provided for @setNotifCatStations.
  ///
  /// In en, this message translates to:
  /// **'Planetary Retrograde & Direct Stations'**
  String get setNotifCatStations;

  /// No description provided for @setNotifCatWatches.
  ///
  /// In en, this message translates to:
  /// **'Custom Celestial Pattern Watches'**
  String get setNotifCatWatches;

  /// No description provided for @setNotifCatDashas.
  ///
  /// In en, this message translates to:
  /// **'Vedic Dasha Transitions (MD / AD / PD)'**
  String get setNotifCatDashas;

  /// No description provided for @setNotifCatElections.
  ///
  /// In en, this message translates to:
  /// **'Custom Election Reminders (Electional Lab / CLI)'**
  String get setNotifCatElections;

  /// No description provided for @setNotifZrLots.
  ///
  /// In en, this message translates to:
  /// **'Monitored ZR Lots:'**
  String get setNotifZrLots;

  /// No description provided for @setNotifLotFortune.
  ///
  /// In en, this message translates to:
  /// **'Fortune'**
  String get setNotifLotFortune;

  /// No description provided for @setNotifLotSpirit.
  ///
  /// In en, this message translates to:
  /// **'Spirit'**
  String get setNotifLotSpirit;

  /// No description provided for @setNotifLotEros.
  ///
  /// In en, this message translates to:
  /// **'Eros'**
  String get setNotifLotEros;

  /// No description provided for @setNotifLotNecessity.
  ///
  /// In en, this message translates to:
  /// **'Necessity'**
  String get setNotifLotNecessity;

  /// No description provided for @setNotifLotCourage.
  ///
  /// In en, this message translates to:
  /// **'Courage'**
  String get setNotifLotCourage;

  /// No description provided for @setNotifLotVictory.
  ///
  /// In en, this message translates to:
  /// **'Victory'**
  String get setNotifLotVictory;

  /// No description provided for @setNotifLotNemesis.
  ///
  /// In en, this message translates to:
  /// **'Nemesis'**
  String get setNotifLotNemesis;

  /// No description provided for @setNotifDashaSystem.
  ///
  /// In en, this message translates to:
  /// **'Dasha Alert System'**
  String get setNotifDashaSystem;

  /// No description provided for @setNotifDashaYogini.
  ///
  /// In en, this message translates to:
  /// **'Yogini (36y)'**
  String get setNotifDashaYogini;

  /// No description provided for @setNotifDashaBoth.
  ///
  /// In en, this message translates to:
  /// **'Both (Vimshottari + Yogini)'**
  String get setNotifDashaBoth;

  /// No description provided for @setNotifDashaVimshottari.
  ///
  /// In en, this message translates to:
  /// **'Vimshottari (120y)'**
  String get setNotifDashaVimshottari;

  /// No description provided for @setNotifDashaDepth.
  ///
  /// In en, this message translates to:
  /// **'Dasha Alert Depth'**
  String get setNotifDashaDepth;

  /// No description provided for @setNotifDashaL1.
  ///
  /// In en, this message translates to:
  /// **'Mahadasha Only (L1)'**
  String get setNotifDashaL1;

  /// No description provided for @setNotifDashaL2.
  ///
  /// In en, this message translates to:
  /// **'Mahadasha + Antardasha (L1–L2)'**
  String get setNotifDashaL2;

  /// No description provided for @setNotifDashaL3.
  ///
  /// In en, this message translates to:
  /// **'Down to Pratyantardasha (L1–L3)'**
  String get setNotifDashaL3;

  /// No description provided for @setNotifDashaYearBasis.
  ///
  /// In en, this message translates to:
  /// **'Dasha Year Basis'**
  String get setNotifDashaYearBasis;

  /// No description provided for @setNotifYearJulian.
  ///
  /// In en, this message translates to:
  /// **'365.25d Julian'**
  String get setNotifYearJulian;

  /// No description provided for @setNotifYearSidereal.
  ///
  /// In en, this message translates to:
  /// **'365.2564d Sidereal'**
  String get setNotifYearSidereal;

  /// No description provided for @setNotifYearSavana.
  ///
  /// In en, this message translates to:
  /// **'360d Savana'**
  String get setNotifYearSavana;

  /// No description provided for @setNotifYearSolar.
  ///
  /// In en, this message translates to:
  /// **'365.2422d Solar (BPHS)'**
  String get setNotifYearSolar;

  /// No description provided for @setNotifSubscriptions.
  ///
  /// In en, this message translates to:
  /// **'Chart Subscriptions (Client & Other Charts are Opt-In)'**
  String get setNotifSubscriptions;

  /// No description provided for @setNotifNoCharts.
  ///
  /// In en, this message translates to:
  /// **'No unlocked charts found in the Vault.'**
  String get setNotifNoCharts;

  /// No description provided for @setNotifPeopleIn.
  ///
  /// In en, this message translates to:
  /// **'People in {caseTitle}'**
  String setNotifPeopleIn(String caseTitle);

  /// No description provided for @setNotifBadgeSelf.
  ///
  /// In en, this message translates to:
  /// **'SELF'**
  String get setNotifBadgeSelf;

  /// No description provided for @setNotifChartLocked.
  ///
  /// In en, this message translates to:
  /// **'Chart is locked — unlock to evaluate alerts.'**
  String get setNotifChartLocked;

  /// No description provided for @setNotifClientPrompt.
  ///
  /// In en, this message translates to:
  /// **'Opt-in practitioner prompt (e.g. \"{name}\'s Saturn Return is coming up; check in?\")'**
  String setNotifClientPrompt(String name);

  /// No description provided for @setNotifAutoPersonal.
  ///
  /// In en, this message translates to:
  /// **'Automatic personal actionable alerts (unless opted out).'**
  String get setNotifAutoPersonal;

  /// No description provided for @setNotifOptInPersonal.
  ///
  /// In en, this message translates to:
  /// **'Opt-in personal chart tracking.'**
  String get setNotifOptInPersonal;

  /// No description provided for @setNotifAlertTypesFor.
  ///
  /// In en, this message translates to:
  /// **'Alert types for {name}'**
  String setNotifAlertTypesFor(String name);

  /// No description provided for @setNotifWatchesTitle.
  ///
  /// In en, this message translates to:
  /// **'Transit Watches — Any Upcoming Aspect'**
  String get setNotifWatchesTitle;

  /// No description provided for @setNotifWatchesBody.
  ///
  /// In en, this message translates to:
  /// **'Watch any transit you want, with or without a saved chart. Sky-only watches compare two moving bodies, or a body crossing a fixed zodiac degree, so you can track Jupiter trine Saturn, Mars entering Aries, or anything else. Chart-linked watches are created from Pattern Search.'**
  String get setNotifWatchesBody;

  /// No description provided for @setNotifNoWatches.
  ///
  /// In en, this message translates to:
  /// **'No transit watches yet.'**
  String get setNotifNoWatches;

  /// No description provided for @setNotifNewTransitAlert.
  ///
  /// In en, this message translates to:
  /// **'New transit alert'**
  String get setNotifNewTransitAlert;

  /// No description provided for @setNotifChartBadge.
  ///
  /// In en, this message translates to:
  /// **'Chart'**
  String get setNotifChartBadge;

  /// No description provided for @setNotifLookaheadDays.
  ///
  /// In en, this message translates to:
  /// **'Lookahead {days} days'**
  String setNotifLookaheadDays(int days);

  /// No description provided for @setNotifDeleteWatch.
  ///
  /// In en, this message translates to:
  /// **'Delete watch'**
  String get setNotifDeleteWatch;

  /// No description provided for @setNotifNoClauses.
  ///
  /// In en, this message translates to:
  /// **'No clauses'**
  String get setNotifNoClauses;

  /// No description provided for @setNotifBody.
  ///
  /// In en, this message translates to:
  /// **'Body'**
  String get setNotifBody;

  /// No description provided for @setNotifFixedDegree.
  ///
  /// In en, this message translates to:
  /// **'fixed degree'**
  String get setNotifFixedDegree;

  /// No description provided for @setNotifMoreClauses.
  ///
  /// In en, this message translates to:
  /// **' +{count} more'**
  String setNotifMoreClauses(int count);

  /// No description provided for @setNotifWatchSummary.
  ///
  /// In en, this message translates to:
  /// **'{a} {aspect} {b} (orb {orb}°){extra}'**
  String setNotifWatchSummary(
    String a,
    String aspect,
    String b,
    String orb,
    String extra,
  );

  /// No description provided for @setNotifTransitSaved.
  ///
  /// In en, this message translates to:
  /// **'Transit alert saved.'**
  String get setNotifTransitSaved;

  /// No description provided for @setNotifTransitSaveFailed.
  ///
  /// In en, this message translates to:
  /// **'Could not save transit alert: {error}'**
  String setNotifTransitSaveFailed(String error);

  /// No description provided for @setNotifTransitUpdateFailed.
  ///
  /// In en, this message translates to:
  /// **'Could not update transit alert: {error}'**
  String setNotifTransitUpdateFailed(String error);

  /// No description provided for @setNotifTransitDeleteFailed.
  ///
  /// In en, this message translates to:
  /// **'Could not delete transit alert: {error}'**
  String setNotifTransitDeleteFailed(String error);

  /// No description provided for @setNotifErrAngle.
  ///
  /// In en, this message translates to:
  /// **'Enter an aspect angle between 0° and 360°.'**
  String get setNotifErrAngle;

  /// No description provided for @setNotifErrOrb.
  ///
  /// In en, this message translates to:
  /// **'Enter an orb between 0° and 30°.'**
  String get setNotifErrOrb;

  /// No description provided for @setNotifErrDegree.
  ///
  /// In en, this message translates to:
  /// **'Enter a degree from 0 to 29.999°.'**
  String get setNotifErrDegree;

  /// No description provided for @setNotifDialogTitle.
  ///
  /// In en, this message translates to:
  /// **'New Transit Alert'**
  String get setNotifDialogTitle;

  /// No description provided for @setNotifAlertName.
  ///
  /// In en, this message translates to:
  /// **'Alert name (optional)'**
  String get setNotifAlertName;

  /// No description provided for @setNotifTransitingBody.
  ///
  /// In en, this message translates to:
  /// **'Transiting body'**
  String get setNotifTransitingBody;

  /// No description provided for @setNotifAspectAngle.
  ///
  /// In en, this message translates to:
  /// **'Aspect angle (°)'**
  String get setNotifAspectAngle;

  /// No description provided for @setNotifTarget.
  ///
  /// In en, this message translates to:
  /// **'Target'**
  String get setNotifTarget;

  /// No description provided for @setNotifTargetSky.
  ///
  /// In en, this message translates to:
  /// **'Another sky body'**
  String get setNotifTargetSky;

  /// No description provided for @setNotifTargetFixed.
  ///
  /// In en, this message translates to:
  /// **'Fixed zodiac degree'**
  String get setNotifTargetFixed;

  /// No description provided for @setNotifTargetBody.
  ///
  /// In en, this message translates to:
  /// **'Target body'**
  String get setNotifTargetBody;

  /// No description provided for @setNotifSign.
  ///
  /// In en, this message translates to:
  /// **'Sign'**
  String get setNotifSign;

  /// No description provided for @setNotifDegreeField.
  ///
  /// In en, this message translates to:
  /// **'Degree 0–29.999'**
  String get setNotifDegreeField;

  /// No description provided for @setNotifOrb.
  ///
  /// In en, this message translates to:
  /// **'Orb (°)'**
  String get setNotifOrb;

  /// No description provided for @setNotifLookahead.
  ///
  /// In en, this message translates to:
  /// **'Lookahead'**
  String get setNotifLookahead;

  /// No description provided for @setNotifDaysN.
  ///
  /// In en, this message translates to:
  /// **'{days} days'**
  String setNotifDaysN(int days);

  /// No description provided for @setNotifOneYear.
  ///
  /// In en, this message translates to:
  /// **'1 year'**
  String get setNotifOneYear;

  /// No description provided for @setNotifTwoYears.
  ///
  /// In en, this message translates to:
  /// **'2 years'**
  String get setNotifTwoYears;

  /// No description provided for @setNotifEnabled.
  ///
  /// In en, this message translates to:
  /// **'Enabled'**
  String get setNotifEnabled;

  /// No description provided for @setNotifSaveAlert.
  ///
  /// In en, this message translates to:
  /// **'Save alert'**
  String get setNotifSaveAlert;

  /// No description provided for @shellCastingTo.
  ///
  /// In en, this message translates to:
  /// **'Casting to {device}'**
  String shellCastingTo(String device);

  /// No description provided for @shellWideDisplay.
  ///
  /// In en, this message translates to:
  /// **'Wide Display'**
  String get shellWideDisplay;

  /// No description provided for @shellRemote.
  ///
  /// In en, this message translates to:
  /// **'Remote'**
  String get shellRemote;

  /// No description provided for @shellUnfreeze.
  ///
  /// In en, this message translates to:
  /// **'Unfreeze'**
  String get shellUnfreeze;

  /// No description provided for @shellFreeze.
  ///
  /// In en, this message translates to:
  /// **'Freeze'**
  String get shellFreeze;

  /// No description provided for @shellDisconnectCast.
  ///
  /// In en, this message translates to:
  /// **'Disconnect cast'**
  String get shellDisconnectCast;

  /// No description provided for @shellParabolaWideDisplay.
  ///
  /// In en, this message translates to:
  /// **'PARABOLA Wide Display'**
  String get shellParabolaWideDisplay;

  /// No description provided for @shellPeekPhoneUi.
  ///
  /// In en, this message translates to:
  /// **'Peek Phone UI'**
  String get shellPeekPhoneUi;

  /// No description provided for @shellUnfreezeTv.
  ///
  /// In en, this message translates to:
  /// **'Unfreeze TV'**
  String get shellUnfreezeTv;

  /// No description provided for @shellFreezeTv.
  ///
  /// In en, this message translates to:
  /// **'Freeze TV'**
  String get shellFreezeTv;

  /// No description provided for @shellHideCases.
  ///
  /// In en, this message translates to:
  /// **'Hide Cases'**
  String get shellHideCases;

  /// No description provided for @shellLoadCase.
  ///
  /// In en, this message translates to:
  /// **'Load Case'**
  String get shellLoadCase;

  /// No description provided for @shellDisconnect.
  ///
  /// In en, this message translates to:
  /// **'Disconnect'**
  String get shellDisconnect;

  /// No description provided for @shellVaultCasesOnStage.
  ///
  /// In en, this message translates to:
  /// **'VAULT CASES ON STAGE'**
  String get shellVaultCasesOnStage;

  /// No description provided for @shellCast3dGlobe.
  ///
  /// In en, this message translates to:
  /// **'3D Globe'**
  String get shellCast3dGlobe;

  /// No description provided for @shellCastNightSky.
  ///
  /// In en, this message translates to:
  /// **'Night Sky'**
  String get shellCastNightSky;

  /// No description provided for @shellCastOrrery.
  ///
  /// In en, this message translates to:
  /// **'Orrery'**
  String get shellCastOrrery;

  /// No description provided for @shellTvStageView.
  ///
  /// In en, this message translates to:
  /// **'TV STAGE VIEW'**
  String get shellTvStageView;

  /// No description provided for @shellPrevious.
  ///
  /// In en, this message translates to:
  /// **'Previous'**
  String get shellPrevious;

  /// No description provided for @shellNext.
  ///
  /// In en, this message translates to:
  /// **'Next'**
  String get shellNext;

  /// No description provided for @shellStageTrackpad.
  ///
  /// In en, this message translates to:
  /// **'STAGE TRACKPAD'**
  String get shellStageTrackpad;

  /// No description provided for @shellTrackpadHint.
  ///
  /// In en, this message translates to:
  /// **'Drag to rotate TV Globe or Sky camera'**
  String get shellTrackpadHint;

  /// No description provided for @shellTvTrackpadHint.
  ///
  /// In en, this message translates to:
  /// **'Move the pointer with one finger, tap to click. Scroll or zoom with two.'**
  String get shellTvTrackpadHint;

  /// No description provided for @shellTvType.
  ///
  /// In en, this message translates to:
  /// **'Type on the TV'**
  String get shellTvType;

  /// No description provided for @shellZoomOut.
  ///
  /// In en, this message translates to:
  /// **'Zoom Out'**
  String get shellZoomOut;

  /// No description provided for @shellZoomIn.
  ///
  /// In en, this message translates to:
  /// **'Zoom In'**
  String get shellZoomIn;

  /// No description provided for @shellTimeWinding.
  ///
  /// In en, this message translates to:
  /// **'TIME WINDING'**
  String get shellTimeWinding;

  /// No description provided for @shellPlanetSpotlight.
  ///
  /// In en, this message translates to:
  /// **'PLANET SPOTLIGHT & OVERLAYS'**
  String get shellPlanetSpotlight;

  /// No description provided for @shellLots.
  ///
  /// In en, this message translates to:
  /// **'Lots'**
  String get shellLots;

  /// No description provided for @shellSpotlightEmpty.
  ///
  /// In en, this message translates to:
  /// **'Step time or load a chart to spotlight planetary telemetry.'**
  String get shellSpotlightEmpty;

  /// No description provided for @shellCastPickerOpened.
  ///
  /// In en, this message translates to:
  /// **'System cast / wireless display picker opened.'**
  String get shellCastPickerOpened;

  /// No description provided for @shellCastPickerMissing.
  ///
  /// In en, this message translates to:
  /// **'No native OS cast picker returned — use the LAN Smart-TV URL or Simulated TV Stage below.'**
  String get shellCastPickerMissing;

  /// No description provided for @shellCastStageTitle.
  ///
  /// In en, this message translates to:
  /// **'WIDE DISPLAY & TV CAST STAGE'**
  String get shellCastStageTitle;

  /// No description provided for @shellCastStageSubtitle.
  ///
  /// In en, this message translates to:
  /// **'Cast full desktop view to a TV/Monitor & use your phone as a remote'**
  String get shellCastStageSubtitle;

  /// No description provided for @shellCastSystemDisplay.
  ///
  /// In en, this message translates to:
  /// **'Chromecast / AirPlay / System Display'**
  String get shellCastSystemDisplay;

  /// No description provided for @shellCastReceiversHeading.
  ///
  /// In en, this message translates to:
  /// **'WIFI CHROMECAST & AIRPLAY RECEIVERS'**
  String get shellCastReceiversHeading;

  /// No description provided for @shellCastScanTooltip.
  ///
  /// In en, this message translates to:
  /// **'Scan LAN for Chromecast & AirPlay TVs'**
  String get shellCastScanTooltip;

  /// No description provided for @shellCastScanning.
  ///
  /// In en, this message translates to:
  /// **'Scanning subnet (mDNS _googlecast._tcp & _airplay._tcp)...'**
  String get shellCastScanning;

  /// No description provided for @shellCastNoDevices.
  ///
  /// In en, this message translates to:
  /// **'No mDNS TVs answered yet. Tap Refresh or ensure phone & TV share one Wi-Fi subnet, or open the LAN TV URL below.'**
  String get shellCastNoDevices;

  /// No description provided for @shellCastConnecting.
  ///
  /// In en, this message translates to:
  /// **'Connecting to {device}...'**
  String shellCastConnecting(String device);

  /// No description provided for @shellCast.
  ///
  /// In en, this message translates to:
  /// **'Cast'**
  String get shellCast;

  /// No description provided for @shellStopLanReceiver.
  ///
  /// In en, this message translates to:
  /// **'Stop LAN Smart-TV Web Receiver'**
  String get shellStopLanReceiver;

  /// No description provided for @shellStartLanReceiver.
  ///
  /// In en, this message translates to:
  /// **'Start LAN Smart-TV Web Receiver (FOSS)'**
  String get shellStartLanReceiver;

  /// No description provided for @shellLanUrlHint.
  ///
  /// In en, this message translates to:
  /// **'Open or scan in any Smart TV, Chromecast Google-TV browser, or Desktop on Wi-Fi:'**
  String get shellLanUrlHint;

  /// No description provided for @shellConnectedWebTvs.
  ///
  /// In en, this message translates to:
  /// **'Connected Web TVs: {count}'**
  String shellConnectedWebTvs(int count);

  /// No description provided for @shellCopyUrl.
  ///
  /// In en, this message translates to:
  /// **'Copy URL'**
  String get shellCopyUrl;

  /// No description provided for @shellCopiedUrl.
  ///
  /// In en, this message translates to:
  /// **'Copied {url}'**
  String shellCopiedUrl(String url);

  /// No description provided for @shellDisconnectStage.
  ///
  /// In en, this message translates to:
  /// **'Disconnect Active Stage'**
  String get shellDisconnectStage;

  /// No description provided for @shellPairWsUrlLabel.
  ///
  /// In en, this message translates to:
  /// **'Pair Receiver WebSocket URL (optional)'**
  String get shellPairWsUrlLabel;

  /// No description provided for @shellConnectedAsRemote.
  ///
  /// In en, this message translates to:
  /// **'Connected as remote to {url}'**
  String shellConnectedAsRemote(String url);

  /// No description provided for @shellCouldNotReach.
  ///
  /// In en, this message translates to:
  /// **'Could not reach {url}'**
  String shellCouldNotReach(String url);

  /// No description provided for @shellPair.
  ///
  /// In en, this message translates to:
  /// **'Pair'**
  String get shellPair;

  /// No description provided for @chartHubTitle.
  ///
  /// In en, this message translates to:
  /// **'Computation Hub'**
  String get chartHubTitle;

  /// No description provided for @chartHubSubtitle.
  ///
  /// In en, this message translates to:
  /// **'Releasing · Dashas · ACG · Lunations · Planetarium · Ephemeris'**
  String get chartHubSubtitle;

  /// No description provided for @chartHubZrSubtitle.
  ///
  /// In en, this message translates to:
  /// **'L1–L8 periods, loosing of the bond and peak years'**
  String get chartHubZrSubtitle;

  /// No description provided for @chartHubDashas.
  ///
  /// In en, this message translates to:
  /// **'Dashas'**
  String get chartHubDashas;

  /// No description provided for @chartHubDashasSubtitle.
  ///
  /// In en, this message translates to:
  /// **'Vimshottari and other life-period timelines'**
  String get chartHubDashasSubtitle;

  /// No description provided for @chartHubAcgSubtitle.
  ///
  /// In en, this message translates to:
  /// **'MC/IC/ASC/DSC lines and spherical parans'**
  String get chartHubAcgSubtitle;

  /// No description provided for @chartHubLunations.
  ///
  /// In en, this message translates to:
  /// **'Lunations'**
  String get chartHubLunations;

  /// No description provided for @chartHubLunationsSubtitle.
  ///
  /// In en, this message translates to:
  /// **'New and full moons, eclipses, void-of-course windows'**
  String get chartHubLunationsSubtitle;

  /// No description provided for @chartHubPlanetarium.
  ///
  /// In en, this message translates to:
  /// **'Planetarium'**
  String get chartHubPlanetarium;

  /// No description provided for @chartHubPlanetariumSubtitle.
  ///
  /// In en, this message translates to:
  /// **'Local sky dome and 3D heliocentric orbit view'**
  String get chartHubPlanetariumSubtitle;

  /// No description provided for @chartHubYearEphemeris.
  ///
  /// In en, this message translates to:
  /// **'Year Ephemeris'**
  String get chartHubYearEphemeris;

  /// No description provided for @chartHubYearEphemerisSubtitle.
  ///
  /// In en, this message translates to:
  /// **'Twelve months of positions for this location'**
  String get chartHubYearEphemerisSubtitle;

  /// No description provided for @chartHubPatternSearch.
  ///
  /// In en, this message translates to:
  /// **'Pattern Search'**
  String get chartHubPatternSearch;

  /// No description provided for @chartHubPatternSearchSubtitle.
  ///
  /// In en, this message translates to:
  /// **'Multi-condition temporal research queries'**
  String get chartHubPatternSearchSubtitle;

  /// No description provided for @chartHubTimeline.
  ///
  /// In en, this message translates to:
  /// **'Timeline Scrubber'**
  String get chartHubTimeline;

  /// No description provided for @chartHubTimelineSubtitle.
  ///
  /// In en, this message translates to:
  /// **'Scrub epochs and broadcast them across linked tabs'**
  String get chartHubTimelineSubtitle;

  /// No description provided for @chartStyleWheel.
  ///
  /// In en, this message translates to:
  /// **'Wheel'**
  String get chartStyleWheel;

  /// No description provided for @chartStyleWheelSemantic.
  ///
  /// In en, this message translates to:
  /// **'Wheel chart'**
  String get chartStyleWheelSemantic;

  /// No description provided for @chartStyleNorthSq.
  ///
  /// In en, this message translates to:
  /// **'North Sq'**
  String get chartStyleNorthSq;

  /// No description provided for @chartStyleNorthSqSemantic.
  ///
  /// In en, this message translates to:
  /// **'North Indian square chart'**
  String get chartStyleNorthSqSemantic;

  /// No description provided for @chartStyleSouthSq.
  ///
  /// In en, this message translates to:
  /// **'South Sq'**
  String get chartStyleSouthSq;

  /// No description provided for @chartStyleSouthSqSemantic.
  ///
  /// In en, this message translates to:
  /// **'South Indian square chart'**
  String get chartStyleSouthSqSemantic;

  /// No description provided for @chartStyleSky.
  ///
  /// In en, this message translates to:
  /// **'Sky'**
  String get chartStyleSky;

  /// No description provided for @chartStyleSkySemantic.
  ///
  /// In en, this message translates to:
  /// **'Actual sky, constellations along the ecliptic'**
  String get chartStyleSkySemantic;

  /// No description provided for @chartNakshatras.
  ///
  /// In en, this message translates to:
  /// **'Nakshatras'**
  String get chartNakshatras;

  /// No description provided for @chartVedicLabelAbbr.
  ///
  /// In en, this message translates to:
  /// **'Planet abbreviations'**
  String get chartVedicLabelAbbr;

  /// No description provided for @chartVedicLabelGlyphs.
  ///
  /// In en, this message translates to:
  /// **'Planet glyphs'**
  String get chartVedicLabelGlyphs;

  /// No description provided for @chartVedicLabelBoth.
  ///
  /// In en, this message translates to:
  /// **'Glyphs and abbreviations'**
  String get chartVedicLabelBoth;

  /// No description provided for @chartVargaBackToD1.
  ///
  /// In en, this message translates to:
  /// **'Back to the birth chart, D1'**
  String get chartVargaBackToD1;

  /// No description provided for @chartVargaCurrentSemantic.
  ///
  /// In en, this message translates to:
  /// **'Divisional chart {code}, {name}. Choose another'**
  String chartVargaCurrentSemantic(String code, String name);

  /// No description provided for @chartVargaChooseSemantic.
  ///
  /// In en, this message translates to:
  /// **'Choose a divisional chart, D1 to D150'**
  String get chartVargaChooseSemantic;

  /// No description provided for @chartDashaBalance.
  ///
  /// In en, this message translates to:
  /// **'Balance: {balance}'**
  String chartDashaBalance(String balance);

  /// No description provided for @chartLahiriSidereal.
  ///
  /// In en, this message translates to:
  /// **'Lahiri Sidereal'**
  String get chartLahiriSidereal;

  /// No description provided for @featAudioToneEarthDay.
  ///
  /// In en, this message translates to:
  /// **'Earth day'**
  String get featAudioToneEarthDay;

  /// No description provided for @featAudioToneEarthYear.
  ///
  /// In en, this message translates to:
  /// **'Earth year (Sun)'**
  String get featAudioToneEarthYear;

  /// No description provided for @featAudioBasisSolarDay.
  ///
  /// In en, this message translates to:
  /// **'mean solar day, {value}'**
  String featAudioBasisSolarDay(Object value);

  /// No description provided for @featAudioBasisTropicalYear.
  ///
  /// In en, this message translates to:
  /// **'tropical year, {value}'**
  String featAudioBasisTropicalYear(Object value);

  /// No description provided for @featAudioBasisSynodicMonth.
  ///
  /// In en, this message translates to:
  /// **'synodic month, {value}'**
  String featAudioBasisSynodicMonth(Object value);

  /// No description provided for @featAudioBasisSiderealOrbit.
  ///
  /// In en, this message translates to:
  /// **'sidereal orbit, {value}'**
  String featAudioBasisSiderealOrbit(Object value);

  /// No description provided for @featAudioClipRange.
  ///
  /// In en, this message translates to:
  /// **'{start} to {end}'**
  String featAudioClipRange(Object start, Object end);

  /// No description provided for @featAudioGain.
  ///
  /// In en, this message translates to:
  /// **'gain {value}'**
  String featAudioGain(Object value);

  /// No description provided for @featAudioFadeInSec.
  ///
  /// In en, this message translates to:
  /// **'fade in {value} s'**
  String featAudioFadeInSec(Object value);

  /// No description provided for @featAudioFadeOutSec.
  ///
  /// In en, this message translates to:
  /// **'fade out {value} s'**
  String featAudioFadeOutSec(Object value);

  /// No description provided for @featAudioOverlaidAt.
  ///
  /// In en, this message translates to:
  /// **'overlaid at {time}'**
  String featAudioOverlaidAt(Object time);

  /// No description provided for @featAudioClipLabel.
  ///
  /// In en, this message translates to:
  /// **'Clip {n} of {count}: {label}, {details}'**
  String featAudioClipLabel(int n, int count, String label, String details);

  /// No description provided for @featAudioSineLabel.
  ///
  /// In en, this message translates to:
  /// **'Sine tone at {hz} Hz, {length} long'**
  String featAudioSineLabel(Object hz, Object length);

  /// No description provided for @featAudioWaveLoading.
  ///
  /// In en, this message translates to:
  /// **'Waveform loading, source {length} long'**
  String featAudioWaveLoading(Object length);

  /// No description provided for @featAudioSilent.
  ///
  /// In en, this message translates to:
  /// **'silent'**
  String get featAudioSilent;

  /// No description provided for @featAudioPeakDbfs.
  ///
  /// In en, this message translates to:
  /// **'peak {value} dBFS'**
  String featAudioPeakDbfs(Object value);

  /// No description provided for @featAudioWaveLabel.
  ///
  /// In en, this message translates to:
  /// **'Waveform: source {length} long, {level}, keeping {start} to {end}'**
  String featAudioWaveLabel(
    Object length,
    Object level,
    Object start,
    Object end,
  );

  /// No description provided for @featAudioKeySpace.
  ///
  /// In en, this message translates to:
  /// **'Space'**
  String get featAudioKeySpace;

  /// No description provided for @featAudioKeyDelete.
  ///
  /// In en, this message translates to:
  /// **'Delete / Backspace'**
  String get featAudioKeyDelete;

  /// No description provided for @featAudioKeyRedo.
  ///
  /// In en, this message translates to:
  /// **'Ctrl+Shift+Z or Ctrl+Y'**
  String get featAudioKeyRedo;

  /// No description provided for @featAudioKeyLeftRight.
  ///
  /// In en, this message translates to:
  /// **'Left / Right'**
  String get featAudioKeyLeftRight;

  /// No description provided for @featAudioKeyDownUp.
  ///
  /// In en, this message translates to:
  /// **'Down / Up'**
  String get featAudioKeyDownUp;

  /// No description provided for @featAudioKeyShiftArrows.
  ///
  /// In en, this message translates to:
  /// **'Shift + arrows'**
  String get featAudioKeyShiftArrows;

  /// No description provided for @featAudioKeyAltUpDown.
  ///
  /// In en, this message translates to:
  /// **'Alt+Up / Alt+Down'**
  String get featAudioKeyAltUpDown;

  /// No description provided for @featAudioKeyF1.
  ///
  /// In en, this message translates to:
  /// **'F1 or ?'**
  String get featAudioKeyF1;

  /// No description provided for @featAudioDoPlay.
  ///
  /// In en, this message translates to:
  /// **'Play or stop (Enter activates the focused button)'**
  String get featAudioDoPlay;

  /// No description provided for @featAudioDoSplit.
  ///
  /// In en, this message translates to:
  /// **'Split the clip under the playhead'**
  String get featAudioDoSplit;

  /// No description provided for @featAudioDoDelete.
  ///
  /// In en, this message translates to:
  /// **'Delete the selected clip'**
  String get featAudioDoDelete;

  /// No description provided for @featAudioDoUndo.
  ///
  /// In en, this message translates to:
  /// **'Undo'**
  String get featAudioDoUndo;

  /// No description provided for @featAudioDoRedo.
  ///
  /// In en, this message translates to:
  /// **'Redo'**
  String get featAudioDoRedo;

  /// No description provided for @featAudioDoIn.
  ///
  /// In en, this message translates to:
  /// **'Move the in-point 0.1 s earlier / later'**
  String get featAudioDoIn;

  /// No description provided for @featAudioDoOut.
  ///
  /// In en, this message translates to:
  /// **'Move the out-point 0.1 s earlier / later'**
  String get featAudioDoOut;

  /// No description provided for @featAudioDoNudge.
  ///
  /// In en, this message translates to:
  /// **'Nudge by 1 s instead'**
  String get featAudioDoNudge;

  /// No description provided for @featAudioDoMove.
  ///
  /// In en, this message translates to:
  /// **'Move the selected clip up / down'**
  String get featAudioDoMove;

  /// No description provided for @featAudioDoTab.
  ///
  /// In en, this message translates to:
  /// **'Go to the next clip or control'**
  String get featAudioDoTab;

  /// No description provided for @featAudioDoHelp.
  ///
  /// In en, this message translates to:
  /// **'Show this list'**
  String get featAudioDoHelp;

  /// No description provided for @featAudioUntitled.
  ///
  /// In en, this message translates to:
  /// **'Untitled'**
  String get featAudioUntitled;

  /// No description provided for @featAudioNothingUndo.
  ///
  /// In en, this message translates to:
  /// **'Nothing to undo'**
  String get featAudioNothingUndo;

  /// No description provided for @featAudioUndone.
  ///
  /// In en, this message translates to:
  /// **'Undone'**
  String get featAudioUndone;

  /// No description provided for @featAudioNothingRedo.
  ///
  /// In en, this message translates to:
  /// **'Nothing to redo'**
  String get featAudioNothingRedo;

  /// No description provided for @featAudioRedone.
  ///
  /// In en, this message translates to:
  /// **'Redone'**
  String get featAudioRedone;

  /// No description provided for @featAudioAddedLong.
  ///
  /// In en, this message translates to:
  /// **'Added {label}, {length} long'**
  String featAudioAddedLong(Object label, Object length);

  /// No description provided for @featAudioCouldNotAdd.
  ///
  /// In en, this message translates to:
  /// **'Could not add {path}: {error}'**
  String featAudioCouldNotAdd(Object path, Object error);

  /// No description provided for @featAudioAdded.
  ///
  /// In en, this message translates to:
  /// **'Added {label}'**
  String featAudioAdded(Object label);

  /// No description provided for @featAudioNoClipAt.
  ///
  /// In en, this message translates to:
  /// **'No clip under the playhead at {time}'**
  String featAudioNoClipAt(Object time);

  /// No description provided for @featAudioSplitAt.
  ///
  /// In en, this message translates to:
  /// **'Split {label} at {time}'**
  String featAudioSplitAt(Object label, Object time);

  /// No description provided for @featAudioDeleted.
  ///
  /// In en, this message translates to:
  /// **'Deleted {label}'**
  String featAudioDeleted(Object label);

  /// No description provided for @featAudioDuplicated.
  ///
  /// In en, this message translates to:
  /// **'Duplicated {label}'**
  String featAudioDuplicated(Object label);

  /// No description provided for @featAudioMovedTo.
  ///
  /// In en, this message translates to:
  /// **'Moved to position {n} of {count}'**
  String featAudioMovedTo(int n, int count);

  /// No description provided for @featAudioIn.
  ///
  /// In en, this message translates to:
  /// **'In {time}'**
  String featAudioIn(Object time);

  /// No description provided for @featAudioOut.
  ///
  /// In en, this message translates to:
  /// **'Out {time}'**
  String featAudioOut(Object time);

  /// No description provided for @featAudioSaveProject.
  ///
  /// In en, this message translates to:
  /// **'Save project'**
  String get featAudioSaveProject;

  /// No description provided for @featAudioProjectName.
  ///
  /// In en, this message translates to:
  /// **'Project name'**
  String get featAudioProjectName;

  /// No description provided for @featAudioSavedTo.
  ///
  /// In en, this message translates to:
  /// **'Saved \"{name}\" to {path}'**
  String featAudioSavedTo(Object name, Object path);

  /// No description provided for @featAudioCouldNotSave.
  ///
  /// In en, this message translates to:
  /// **'Could not save: {error}'**
  String featAudioCouldNotSave(Object error);

  /// No description provided for @featAudioSavedProjects.
  ///
  /// In en, this message translates to:
  /// **'Saved audio projects'**
  String get featAudioSavedProjects;

  /// No description provided for @featAudioNoSaved.
  ///
  /// In en, this message translates to:
  /// **'No saved projects yet. Use Save to keep one.'**
  String get featAudioNoSaved;

  /// No description provided for @featAudioSavedAt.
  ///
  /// In en, this message translates to:
  /// **'Saved {when}'**
  String featAudioSavedAt(Object when);

  /// No description provided for @featAudioOpened.
  ///
  /// In en, this message translates to:
  /// **'Opened \"{name}\", {count} clips'**
  String featAudioOpened(String name, int count);

  /// No description provided for @featAudioCouldNotOpen.
  ///
  /// In en, this message translates to:
  /// **'Could not open: {error}'**
  String featAudioCouldNotOpen(Object error);

  /// No description provided for @featAudioStoppedAt.
  ///
  /// In en, this message translates to:
  /// **'Stopped at {time}'**
  String featAudioStoppedAt(Object time);

  /// No description provided for @featAudioPlayingFrom.
  ///
  /// In en, this message translates to:
  /// **'Playing from {time}'**
  String featAudioPlayingFrom(Object time);

  /// No description provided for @featAudioCouldNotPlay.
  ///
  /// In en, this message translates to:
  /// **'Could not play: {error}'**
  String featAudioCouldNotPlay(Object error);

  /// No description provided for @featAudioExported.
  ///
  /// In en, this message translates to:
  /// **'Exported {length}, peak {peak} dBFS, to {path}'**
  String featAudioExported(Object length, Object peak, Object path);

  /// No description provided for @featAudioExportFailed.
  ///
  /// In en, this message translates to:
  /// **'Export failed: {error}'**
  String featAudioExportFailed(Object error);

  /// No description provided for @featAudioShortcuts.
  ///
  /// In en, this message translates to:
  /// **'Keyboard shortcuts'**
  String get featAudioShortcuts;

  /// No description provided for @featAudioShortcutsNote.
  ///
  /// In en, this message translates to:
  /// **'Shortcuts work when a text field is not focused. Arrow keys act on the selected clip.'**
  String get featAudioShortcutsNote;

  /// No description provided for @featAudioTitle.
  ///
  /// In en, this message translates to:
  /// **'Audio Studio · {name}'**
  String featAudioTitle(Object name);

  /// No description provided for @featAudioUndoTip.
  ///
  /// In en, this message translates to:
  /// **'Undo (Ctrl+Z)'**
  String get featAudioUndoTip;

  /// No description provided for @featAudioRedoTip.
  ///
  /// In en, this message translates to:
  /// **'Redo (Ctrl+Shift+Z)'**
  String get featAudioRedoTip;

  /// No description provided for @featAudioOpenSaved.
  ///
  /// In en, this message translates to:
  /// **'Open saved project'**
  String get featAudioOpenSaved;

  /// No description provided for @featAudioShortcutsTip.
  ///
  /// In en, this message translates to:
  /// **'Keyboard shortcuts (F1)'**
  String get featAudioShortcutsTip;

  /// No description provided for @featAudioNoClips.
  ///
  /// In en, this message translates to:
  /// **'No clips yet. Add an audio file, a tone or a planetary tone.'**
  String get featAudioNoClips;

  /// No description provided for @featAudioAddAudio.
  ///
  /// In en, this message translates to:
  /// **'Add audio'**
  String get featAudioAddAudio;

  /// No description provided for @featAudioFilePath.
  ///
  /// In en, this message translates to:
  /// **'Audio file path'**
  String get featAudioFilePath;

  /// No description provided for @featAudioAdd.
  ///
  /// In en, this message translates to:
  /// **'Add'**
  String get featAudioAdd;

  /// No description provided for @featAudioBrowse.
  ///
  /// In en, this message translates to:
  /// **'Browse…'**
  String get featAudioBrowse;

  /// No description provided for @featAudioToneLabel.
  ///
  /// In en, this message translates to:
  /// **'Tone {hz} Hz'**
  String featAudioToneLabel(Object hz);

  /// No description provided for @featAudioAddTone.
  ///
  /// In en, this message translates to:
  /// **'Add tone'**
  String get featAudioAddTone;

  /// No description provided for @featAudioToneMenu.
  ///
  /// In en, this message translates to:
  /// **'{name} · {hz} Hz · {octaves} octaves above 1 / {basis}'**
  String featAudioToneMenu(
    Object name,
    Object hz,
    Object octaves,
    Object basis,
  );

  /// No description provided for @featAudioAddPlanetary.
  ///
  /// In en, this message translates to:
  /// **'Add planetary tone'**
  String get featAudioAddPlanetary;

  /// No description provided for @featAudioRecent.
  ///
  /// In en, this message translates to:
  /// **'Recent renders'**
  String get featAudioRecent;

  /// No description provided for @featAudioAddAsClip.
  ///
  /// In en, this message translates to:
  /// **'Add {path} as a clip'**
  String featAudioAddAsClip(Object path);

  /// No description provided for @featAudioPlayback.
  ///
  /// In en, this message translates to:
  /// **'Playback'**
  String get featAudioPlayback;

  /// No description provided for @featAudioStopTip.
  ///
  /// In en, this message translates to:
  /// **'Stop (Space)'**
  String get featAudioStopTip;

  /// No description provided for @featAudioPlayTip.
  ///
  /// In en, this message translates to:
  /// **'Play (Space)'**
  String get featAudioPlayTip;

  /// No description provided for @featAudioPlayhead.
  ///
  /// In en, this message translates to:
  /// **'Playhead {time} of {total}'**
  String featAudioPlayhead(Object time, Object total);

  /// No description provided for @featAudioSplitBtn.
  ///
  /// In en, this message translates to:
  /// **'Split at playhead (S)'**
  String get featAudioSplitBtn;

  /// No description provided for @featAudioWorking.
  ///
  /// In en, this message translates to:
  /// **'Working'**
  String get featAudioWorking;

  /// No description provided for @featAudioNoPlayback.
  ///
  /// In en, this message translates to:
  /// **'Playback is not available here; export the file to play it.'**
  String get featAudioNoPlayback;

  /// No description provided for @featAudioAt.
  ///
  /// In en, this message translates to:
  /// **'at {time}'**
  String featAudioAt(Object time);

  /// No description provided for @featAudioOverlay.
  ///
  /// In en, this message translates to:
  /// **' (overlay)'**
  String get featAudioOverlay;

  /// No description provided for @featAudioMoveUp.
  ///
  /// In en, this message translates to:
  /// **'Move up'**
  String get featAudioMoveUp;

  /// No description provided for @featAudioMoveDown.
  ///
  /// In en, this message translates to:
  /// **'Move down'**
  String get featAudioMoveDown;

  /// No description provided for @featAudioDuplicate.
  ///
  /// In en, this message translates to:
  /// **'Duplicate'**
  String get featAudioDuplicate;

  /// No description provided for @featAudioToneHz.
  ///
  /// In en, this message translates to:
  /// **'Tone (Hz)'**
  String get featAudioToneHz;

  /// No description provided for @featAudioStartS.
  ///
  /// In en, this message translates to:
  /// **'Start (s)'**
  String get featAudioStartS;

  /// No description provided for @featAudioInS.
  ///
  /// In en, this message translates to:
  /// **'In (s)'**
  String get featAudioInS;

  /// No description provided for @featAudioEndS.
  ///
  /// In en, this message translates to:
  /// **'End (s)'**
  String get featAudioEndS;

  /// No description provided for @featAudioOutS.
  ///
  /// In en, this message translates to:
  /// **'Out (s)'**
  String get featAudioOutS;

  /// No description provided for @featAudioOverlayAtS.
  ///
  /// In en, this message translates to:
  /// **'Overlay at (s)'**
  String get featAudioOverlayAtS;

  /// No description provided for @featAudioAppendHint.
  ///
  /// In en, this message translates to:
  /// **'append'**
  String get featAudioAppendHint;

  /// No description provided for @featAudioGainLabel.
  ///
  /// In en, this message translates to:
  /// **'Gain'**
  String get featAudioGainLabel;

  /// No description provided for @featAudioFadeIn.
  ///
  /// In en, this message translates to:
  /// **'Fade in'**
  String get featAudioFadeIn;

  /// No description provided for @featAudioFadeOut.
  ///
  /// In en, this message translates to:
  /// **'Fade out'**
  String get featAudioFadeOut;

  /// No description provided for @featAudioProject.
  ///
  /// In en, this message translates to:
  /// **'Project'**
  String get featAudioProject;

  /// No description provided for @featAudioNormalize.
  ///
  /// In en, this message translates to:
  /// **'Normalize to −1 dBFS'**
  String get featAudioNormalize;

  /// No description provided for @featAudioMasterGain.
  ///
  /// In en, this message translates to:
  /// **'Master gain'**
  String get featAudioMasterGain;

  /// No description provided for @featAudioLength.
  ///
  /// In en, this message translates to:
  /// **'Length {length} (limit 2 hours)'**
  String featAudioLength(Object length);

  /// No description provided for @featAudioExport.
  ///
  /// In en, this message translates to:
  /// **'Export'**
  String get featAudioExport;

  /// No description provided for @featAudioNeedsFfmpeg.
  ///
  /// In en, this message translates to:
  /// **'{format} (needs ffmpeg)'**
  String featAudioNeedsFfmpeg(Object format);

  /// No description provided for @featAudioExportSavedTo.
  ///
  /// In en, this message translates to:
  /// **'Saved to {path}'**
  String featAudioExportSavedTo(Object path);

  /// No description provided for @featAudioNoPlayer.
  ///
  /// In en, this message translates to:
  /// **'No audio player found. Install pulseaudio-utils (paplay), pipewire (pw-play) or alsa-utils (aplay), or export the file to play it.'**
  String get featAudioNoPlayer;

  /// No description provided for @chartWheelNotesOnTooltip.
  ///
  /// In en, this message translates to:
  /// **'Wheel notes appear when you point at or tap the wheel — tap to hide them'**
  String get chartWheelNotesOnTooltip;

  /// No description provided for @chartWheelNotesOffTooltip.
  ///
  /// In en, this message translates to:
  /// **'Wheel notes are hidden — tap to show them'**
  String get chartWheelNotesOffTooltip;

  /// No description provided for @chartWheelNotes.
  ///
  /// In en, this message translates to:
  /// **'Wheel notes'**
  String get chartWheelNotes;

  /// No description provided for @chartWheelNotesOff.
  ///
  /// In en, this message translates to:
  /// **'Wheel notes off'**
  String get chartWheelNotesOff;

  /// No description provided for @chartSettingsSourceReceivedTooltip.
  ///
  /// In en, this message translates to:
  /// **'{source} active — tap to preview with My Defaults'**
  String chartSettingsSourceReceivedTooltip(String source);

  /// No description provided for @chartSettingsSourceMineTooltip.
  ///
  /// In en, this message translates to:
  /// **'Using My Defaults — tap to restore {source}'**
  String chartSettingsSourceMineTooltip(String source);

  /// No description provided for @chartSettingsReceived.
  ///
  /// In en, this message translates to:
  /// **'Received'**
  String get chartSettingsReceived;

  /// No description provided for @chartSettingsMyDefaults.
  ///
  /// In en, this message translates to:
  /// **'My Defaults'**
  String get chartSettingsMyDefaults;

  /// No description provided for @chartSettingsReceivedDefaults.
  ///
  /// In en, this message translates to:
  /// **'Received Defaults'**
  String get chartSettingsReceivedDefaults;

  /// No description provided for @chartTransitsHideTooltip.
  ///
  /// In en, this message translates to:
  /// **'Hide transits to view clean primary chart'**
  String get chartTransitsHideTooltip;

  /// No description provided for @chartTransitsShowTooltip.
  ///
  /// In en, this message translates to:
  /// **'Show transits on natal chart'**
  String get chartTransitsShowTooltip;

  /// No description provided for @chartTransits.
  ///
  /// In en, this message translates to:
  /// **'Transits'**
  String get chartTransits;

  /// No description provided for @chartQuickSettingsSemantic.
  ///
  /// In en, this message translates to:
  /// **'Chart settings: {houses} houses, {zodiac}, {count, plural, =1{1 body} other{{count} bodies}}'**
  String chartQuickSettingsSemantic(String houses, String zodiac, int count);

  /// No description provided for @chartBodiesCount.
  ///
  /// In en, this message translates to:
  /// **'{count, plural, =1{1 body} other{{count} bodies}}'**
  String chartBodiesCount(int count);

  /// No description provided for @toolObsStrongestWeakest.
  ///
  /// In en, this message translates to:
  /// **'Strongest: {strongest} • Weakest: {weakest}'**
  String toolObsStrongestWeakest(Object strongest, Object weakest);

  /// No description provided for @toolObsSavTotal.
  ///
  /// In en, this message translates to:
  /// **'SAV Total: {total}'**
  String toolObsSavTotal(Object total);

  /// No description provided for @toolObsSarvaChancha.
  ///
  /// In en, this message translates to:
  /// **'Sarva Chancha (with Lagna): {value}'**
  String toolObsSarvaChancha(Object value);

  /// No description provided for @toolObsActiveYogas.
  ///
  /// In en, this message translates to:
  /// **'Active Yogas detected: {count}'**
  String toolObsActiveYogas(Object count);

  /// No description provided for @toolObsPada.
  ///
  /// In en, this message translates to:
  /// **'Pada {pada}'**
  String toolObsPada(Object pada);

  /// No description provided for @toolObsYearsShort.
  ///
  /// In en, this message translates to:
  /// **'{years} yrs'**
  String toolObsYearsShort(Object years);

  /// No description provided for @toolObsActivePartnerMoon.
  ///
  /// In en, this message translates to:
  /// **'Active Moon: {active}° • Partner/Target Moon: {partner}°'**
  String toolObsActivePartnerMoon(Object active, Object partner);

  /// No description provided for @toolObsWaterSide.
  ///
  /// In en, this message translates to:
  /// **'water side'**
  String get toolObsWaterSide;

  /// No description provided for @toolObsFireSide.
  ///
  /// In en, this message translates to:
  /// **'fire side'**
  String get toolObsFireSide;

  /// No description provided for @toolObsOutsideJunctionOrb.
  ///
  /// In en, this message translates to:
  /// **'{name} (outside junction orb)'**
  String toolObsOutsideJunctionOrb(Object name);

  /// No description provided for @toolObsPartnerMoonDeg.
  ///
  /// In en, this message translates to:
  /// **'Partner Moon (°): {deg}°'**
  String toolObsPartnerMoonDeg(Object deg);

  /// No description provided for @toolObsMuhurtaGeneral.
  ///
  /// In en, this message translates to:
  /// **'general_auspicious'**
  String get toolObsMuhurtaGeneral;

  /// No description provided for @toolObsMuhurtaTravel.
  ///
  /// In en, this message translates to:
  /// **'travel'**
  String get toolObsMuhurtaTravel;

  /// No description provided for @toolObsMuhurtaMarriage.
  ///
  /// In en, this message translates to:
  /// **'marriage'**
  String get toolObsMuhurtaMarriage;

  /// No description provided for @toolObsMuhurtaBusiness.
  ///
  /// In en, this message translates to:
  /// **'business'**
  String get toolObsMuhurtaBusiness;

  /// No description provided for @toolObsSixFoldShadbalaVirupas.
  ///
  /// In en, this message translates to:
  /// **'Six-Fold Shadbala Virupas'**
  String get toolObsSixFoldShadbalaVirupas;

  /// No description provided for @toolObsComputeWithTheNativeLaminarOneCoreForExact6F.
  ///
  /// In en, this message translates to:
  /// **'Compute with the native Laminar One core for exact 6-fold planetary Virupas.'**
  String get toolObsComputeWithTheNativeLaminarOneCoreForExact6F;

  /// No description provided for @toolObsTotal.
  ///
  /// In en, this message translates to:
  /// **'Total'**
  String get toolObsTotal;

  /// No description provided for @toolObsSarvashtakavargaSav12RashiBindus.
  ///
  /// In en, this message translates to:
  /// **'Sarvashtakavarga (SAV) — 12 Rashi Bindus'**
  String get toolObsSarvashtakavargaSav12RashiBindus;

  /// No description provided for @toolObsAshtakavargaMatrixEvaluates7PlanetsAcross12S.
  ///
  /// In en, this message translates to:
  /// **'Ashtakavarga matrix evaluates 7 planets across 12 signs (337 Bindus).'**
  String get toolObsAshtakavargaMatrixEvaluates7PlanetsAcross12S;

  /// No description provided for @toolObsBhinnashtakavargaShodhanaPinda.
  ///
  /// In en, this message translates to:
  /// **'Bhinnashtakavarga & Shodhana Pinda'**
  String get toolObsBhinnashtakavargaShodhanaPinda;

  /// No description provided for @toolObsClassicalParashariNabhasaYogas.
  ///
  /// In en, this message translates to:
  /// **'Classical Parashari & Nabhasa Yogas'**
  String get toolObsClassicalParashariNabhasaYogas;

  /// No description provided for @toolObsEvaluatesPanchaMahapurushaRajayogaDhanaKemad.
  ///
  /// In en, this message translates to:
  /// **'Evaluates Pancha-Mahapurusha, Rajayoga, Dhana, Kemadruma, Gajakesari & Nabhasa combinations natively.'**
  String get toolObsEvaluatesPanchaMahapurushaRajayogaDhanaKemad;

  /// No description provided for @toolObsSpecialLagnasUpagrahasArudhaPadas.
  ///
  /// In en, this message translates to:
  /// **'Special Lagnas, Upagrahas & Arudha Padas'**
  String get toolObsSpecialLagnasUpagrahasArudhaPadas;

  /// No description provided for @toolObsPoint.
  ///
  /// In en, this message translates to:
  /// **'Point'**
  String get toolObsPoint;

  /// No description provided for @toolObsSign.
  ///
  /// In en, this message translates to:
  /// **'Sign'**
  String get toolObsSign;

  /// No description provided for @toolObsDeg.
  ///
  /// In en, this message translates to:
  /// **'Deg'**
  String get toolObsDeg;

  /// No description provided for @toolObsEvaluatesHoraGhatiBhavaVarnadaInduLagnaGulik.
  ///
  /// In en, this message translates to:
  /// **'Evaluates Hora, Ghati, Bhava, Varnada, Indu Lagna, Gulika/Mandi and A1..A12 natively.'**
  String get toolObsEvaluatesHoraGhatiBhavaVarnadaInduLagnaGulik;

  /// No description provided for @toolObsKalachakraVimshottariDashaExplorer.
  ///
  /// In en, this message translates to:
  /// **'Kalachakra & Vimshottari Dasha Explorer'**
  String get toolObsKalachakraVimshottariDashaExplorer;

  /// No description provided for @toolObsRashiBasedKalachakra5LevelVimshottariYogini.
  ///
  /// In en, this message translates to:
  /// **'Rashi-based Kalachakra & 5-level Vimshottari / Yogini'**
  String get toolObsRashiBasedKalachakra5LevelVimshottariYogini;

  /// No description provided for @toolObsDehaSign.
  ///
  /// In en, this message translates to:
  /// **'Deha Sign'**
  String get toolObsDehaSign;

  /// No description provided for @toolObsJeevaSign.
  ///
  /// In en, this message translates to:
  /// **'Jeeva Sign'**
  String get toolObsJeevaSign;

  /// No description provided for @toolObsYears.
  ///
  /// In en, this message translates to:
  /// **'Years'**
  String get toolObsYears;

  /// No description provided for @toolObsStart.
  ///
  /// In en, this message translates to:
  /// **'Start'**
  String get toolObsStart;

  /// No description provided for @toolObsEnd.
  ///
  /// In en, this message translates to:
  /// **'End'**
  String get toolObsEnd;

  /// No description provided for @toolObsJaiminiCharaKarakasKarakamshaCharaDasha.
  ///
  /// In en, this message translates to:
  /// **'Jaimini Chara Karakas, Karakamsha & Chara Dasha'**
  String get toolObsJaiminiCharaKarakasKarakamshaCharaDasha;

  /// No description provided for @toolObsCharaKarakasArudhaPadasRashiDashas.
  ///
  /// In en, this message translates to:
  /// **'Chara Karakas, Arudha Padas & Rashi Dashas'**
  String get toolObsCharaKarakasArudhaPadasRashiDashas;

  /// No description provided for @toolObsComputes78CharaKarakasAkDkAlUlArudhasAndChar.
  ///
  /// In en, this message translates to:
  /// **'Computes 7/8 Chara Karakas (AK..DK), AL/UL Arudhas, and Chara Dasha spans natively.'**
  String get toolObsComputes78CharaKarakasAkDkAlUlArudhasAndChar;

  /// No description provided for @toolObsRole.
  ///
  /// In en, this message translates to:
  /// **'Role'**
  String get toolObsRole;

  /// No description provided for @toolObsDegInSign.
  ///
  /// In en, this message translates to:
  /// **'Deg in Sign'**
  String get toolObsDegInSign;

  /// No description provided for @toolObsSthiraFixedKarakas.
  ///
  /// In en, this message translates to:
  /// **'Sthira (fixed) karakas'**
  String get toolObsSthiraFixedKarakas;

  /// No description provided for @toolObsSignifies.
  ///
  /// In en, this message translates to:
  /// **'Signifies'**
  String get toolObsSignifies;

  /// No description provided for @toolObsNaisargikaNaturalKarakas.
  ///
  /// In en, this message translates to:
  /// **'Naisargika (natural) karakas'**
  String get toolObsNaisargikaNaturalKarakas;

  /// No description provided for @toolObsBhavaHouseKarakas.
  ///
  /// In en, this message translates to:
  /// **'Bhava (house) karakas'**
  String get toolObsBhavaHouseKarakas;

  /// No description provided for @toolObsHouse.
  ///
  /// In en, this message translates to:
  /// **'House'**
  String get toolObsHouse;

  /// No description provided for @toolObsNakshatraMicroMetrics36PointAshtakoota.
  ///
  /// In en, this message translates to:
  /// **'Nakshatra Micro-Metrics & 36-Point Ashtakoota'**
  String get toolObsNakshatraMicroMetrics36PointAshtakoota;

  /// No description provided for @toolObsActiveSiderealMoon.
  ///
  /// In en, this message translates to:
  /// **'Active Sidereal Moon'**
  String get toolObsActiveSiderealMoon;

  /// No description provided for @toolObsAshtakootaScore.
  ///
  /// In en, this message translates to:
  /// **'Ashtakoota Score'**
  String get toolObsAshtakootaScore;

  /// No description provided for @toolObsNadiDoshaCancelled.
  ///
  /// In en, this message translates to:
  /// **'Nadi Dosha (Cancelled)'**
  String get toolObsNadiDoshaCancelled;

  /// No description provided for @toolObsNadiDoshaPresent.
  ///
  /// In en, this message translates to:
  /// **'Nadi Dosha Present'**
  String get toolObsNadiDoshaPresent;

  /// No description provided for @toolObsNoNadiDosha.
  ///
  /// In en, this message translates to:
  /// **'No Nadi Dosha'**
  String get toolObsNoNadiDosha;

  /// No description provided for @toolObsCompareWithVaultChartMoon.
  ///
  /// In en, this message translates to:
  /// **'Compare with Vault Chart Moon'**
  String get toolObsCompareWithVaultChartMoon;

  /// No description provided for @toolObsPoints.
  ///
  /// In en, this message translates to:
  /// **'Points'**
  String get toolObsPoints;

  /// No description provided for @toolObsMax.
  ///
  /// In en, this message translates to:
  /// **'Max'**
  String get toolObsMax;

  /// No description provided for @toolObsNote.
  ///
  /// In en, this message translates to:
  /// **'Note'**
  String get toolObsNote;

  /// No description provided for @toolObsDailyPanchangaLimbs.
  ///
  /// In en, this message translates to:
  /// **'Daily Panchanga & Limbs'**
  String get toolObsDailyPanchangaLimbs;

  /// No description provided for @toolObsTraditional5LimbSiderealEphemeris.
  ///
  /// In en, this message translates to:
  /// **'Traditional 5-Limb Sidereal Ephemeris'**
  String get toolObsTraditional5LimbSiderealEphemeris;

  /// No description provided for @toolObsVaraRuler.
  ///
  /// In en, this message translates to:
  /// **'Vara / Ruler'**
  String get toolObsVaraRuler;

  /// No description provided for @toolObsElectionalMuhurtaScanner7DayWindow.
  ///
  /// In en, this message translates to:
  /// **'Electional Muhurta Scanner (7-Day Window)'**
  String get toolObsElectionalMuhurtaScanner7DayWindow;

  /// No description provided for @toolObsUtcStart.
  ///
  /// In en, this message translates to:
  /// **'UTC Start'**
  String get toolObsUtcStart;

  /// No description provided for @toolObsScore.
  ///
  /// In en, this message translates to:
  /// **'Score'**
  String get toolObsScore;

  /// No description provided for @toolObsEvaluatesPanchangaLimbsAbhijitRahuKalamTarab.
  ///
  /// In en, this message translates to:
  /// **'Evaluates Panchanga limbs, Abhijit/Rahu Kalam & Tarabala cleanly.'**
  String get toolObsEvaluatesPanchangaLimbsAbhijitRahuKalamTarab;

  /// No description provided for @toolObsKp249SubLordsTajikaVarshaphala.
  ///
  /// In en, this message translates to:
  /// **'KP 249 Sub-Lords & Tajika Varshaphala'**
  String get toolObsKp249SubLordsTajikaVarshaphala;

  /// No description provided for @toolObsKpPrashnaSeed1249.
  ///
  /// In en, this message translates to:
  /// **'KP Prashna Seed (1–249)'**
  String get toolObsKpPrashnaSeed1249;

  /// No description provided for @toolObsCast.
  ///
  /// In en, this message translates to:
  /// **'Cast'**
  String get toolObsCast;

  /// No description provided for @toolObsSolarReturnTajika.
  ///
  /// In en, this message translates to:
  /// **'Solar Return (Tajika)'**
  String get toolObsSolarReturnTajika;

  /// No description provided for @toolObsCusp.
  ///
  /// In en, this message translates to:
  /// **'Cusp'**
  String get toolObsCusp;

  /// No description provided for @toolObsStarLord.
  ///
  /// In en, this message translates to:
  /// **'Star Lord'**
  String get toolObsStarLord;

  /// No description provided for @toolObsSubLord.
  ///
  /// In en, this message translates to:
  /// **'Sub Lord'**
  String get toolObsSubLord;

  /// No description provided for @toolObsSubSub.
  ///
  /// In en, this message translates to:
  /// **'Sub-Sub'**
  String get toolObsSubSub;

  /// No description provided for @toolObsTotalBala.
  ///
  /// In en, this message translates to:
  /// **'Total Bala'**
  String get toolObsTotalBala;

  /// No description provided for @toolObsStrength.
  ///
  /// In en, this message translates to:
  /// **'Strength'**
  String get toolObsStrength;

  /// No description provided for @chartPanelBiwheelCrossAspects.
  ///
  /// In en, this message translates to:
  /// **'BIWHEEL CROSS-ASPECTS'**
  String get chartPanelBiwheelCrossAspects;

  /// No description provided for @chartPanelOuterRingAspects.
  ///
  /// In en, this message translates to:
  /// **'OUTER TRANSIT RING ASPECTS'**
  String get chartPanelOuterRingAspects;

  /// No description provided for @chartPanelRelevantTransits.
  ///
  /// In en, this message translates to:
  /// **'RELEVANT TRANSITS & CYCLES'**
  String get chartPanelRelevantTransits;

  /// No description provided for @chartPanelActiveAspects.
  ///
  /// In en, this message translates to:
  /// **'ACTIVE ASPECTS & KNOWLEDGEBASE'**
  String get chartPanelActiveAspects;

  /// No description provided for @chartPanelAddTransits.
  ///
  /// In en, this message translates to:
  /// **'+ Transits'**
  String get chartPanelAddTransits;

  /// No description provided for @chartPanelTapCardHint.
  ///
  /// In en, this message translates to:
  /// **'Tap card or link'**
  String get chartPanelTapCardHint;

  /// No description provided for @chartPanelNoCrossAspects.
  ///
  /// In en, this message translates to:
  /// **'No tight cross-aspects within orb ({date})'**
  String chartPanelNoCrossAspects(String date);

  /// No description provided for @chartPanelClearHorizon.
  ///
  /// In en, this message translates to:
  /// **'Clear geometric horizon ({date})'**
  String chartPanelClearHorizon(String date);

  /// No description provided for @chartPanelScrubHint.
  ///
  /// In en, this message translates to:
  /// **'Scrub across highlighted spikes on the timeline or explore planetary cycles below.'**
  String get chartPanelScrubHint;

  /// No description provided for @chartPanelPlanetaryCycles.
  ///
  /// In en, this message translates to:
  /// **'Planetary Cycles'**
  String get chartPanelPlanetaryCycles;

  /// No description provided for @chartTransitingToNatal.
  ///
  /// In en, this message translates to:
  /// **'Transiting {bodyA} {aspect} natal {bodyB} • {date}'**
  String chartTransitingToNatal(
    String bodyA,
    String aspect,
    String bodyB,
    String date,
  );

  /// No description provided for @chartTimelineBiwheelHeader.
  ///
  /// In en, this message translates to:
  /// **'BIWHEEL TRANSIT TIMELINE • {title}'**
  String chartTimelineBiwheelHeader(String title);

  /// No description provided for @chartTimelineEphemerisHeader.
  ///
  /// In en, this message translates to:
  /// **'EPHEMERIS TIMELINE • {title}'**
  String chartTimelineEphemerisHeader(String title);

  /// No description provided for @chartTimelineSaveMomentSemantic.
  ///
  /// In en, this message translates to:
  /// **'Save this moment to the case'**
  String get chartTimelineSaveMomentSemantic;

  /// No description provided for @chartTimelineOpenMomentSemantic.
  ///
  /// In en, this message translates to:
  /// **'Open this moment in a new tab'**
  String get chartTimelineOpenMomentSemantic;

  /// No description provided for @chartTimelineMomentLabel.
  ///
  /// In en, this message translates to:
  /// **'Timeline {moment}'**
  String chartTimelineMomentLabel(String moment);

  /// No description provided for @chartTimelineSaveMoment.
  ///
  /// In en, this message translates to:
  /// **'+ Save Moment'**
  String get chartTimelineSaveMoment;

  /// No description provided for @chartTimelineAddTab.
  ///
  /// In en, this message translates to:
  /// **'+ Tab'**
  String get chartTimelineAddTab;

  /// No description provided for @chartTimelineExpand.
  ///
  /// In en, this message translates to:
  /// **'Expand Timeline Scrubber'**
  String get chartTimelineExpand;

  /// No description provided for @chartTimelineCollapse.
  ///
  /// In en, this message translates to:
  /// **'Collapse Timeline Scrubber'**
  String get chartTimelineCollapse;

  /// No description provided for @chartTimelineHorizonChip.
  ///
  /// In en, this message translates to:
  /// **'±{years}Y Horizon'**
  String chartTimelineHorizonChip(int years);

  /// No description provided for @chartTimelineCycleMapChip.
  ///
  /// In en, this message translates to:
  /// **'{years}Y Cycle Map ▾'**
  String chartTimelineCycleMapChip(int years);

  /// No description provided for @chartTimelineFullEphemeris.
  ///
  /// In en, this message translates to:
  /// **'Full Ephemeris'**
  String get chartTimelineFullEphemeris;

  /// No description provided for @chartTimelineBiwheelTransits.
  ///
  /// In en, this message translates to:
  /// **'Biwheel Transits'**
  String get chartTimelineBiwheelTransits;

  /// No description provided for @chartTimelineDirectWheel.
  ///
  /// In en, this message translates to:
  /// **'Direct Wheel'**
  String get chartTimelineDirectWheel;

  /// No description provided for @chartHorizonDialogTitle.
  ///
  /// In en, this message translates to:
  /// **'Transit Horizon Window'**
  String get chartHorizonDialogTitle;

  /// No description provided for @chartHorizonDialogBody.
  ///
  /// In en, this message translates to:
  /// **'Center the symmetric orbital track around today with your chosen half-width.'**
  String get chartHorizonDialogBody;

  /// No description provided for @chartApply.
  ///
  /// In en, this message translates to:
  /// **'Apply'**
  String get chartApply;

  /// No description provided for @chartCycleMapTitle.
  ///
  /// In en, this message translates to:
  /// **'Orbital Cycle Map'**
  String get chartCycleMapTitle;

  /// No description provided for @chartCycleMapAdjustTitle.
  ///
  /// In en, this message translates to:
  /// **'Adjust Orbital Cycle Map'**
  String get chartCycleMapAdjustTitle;

  /// No description provided for @chartCycleMapBody.
  ///
  /// In en, this message translates to:
  /// **'Plots slow planetary orbital returns (Saturn ~29.5y, Chiron ~50y, Uranus ~84y) across a selectable astronomical window from this chart. This is strictly a geometric cycle map — not a lifespan estimate or countdown. You can return to the centered ±5Y Horizon anytime.'**
  String get chartCycleMapBody;

  /// No description provided for @chartCycleMapCustomYears.
  ///
  /// In en, this message translates to:
  /// **'Custom Years (1 - 200)'**
  String get chartCycleMapCustomYears;

  /// No description provided for @chartCycleMapOpen.
  ///
  /// In en, this message translates to:
  /// **'Open Cycle Map'**
  String get chartCycleMapOpen;

  /// No description provided for @chartGlyphSemanticHint.
  ///
  /// In en, this message translates to:
  /// **'Double tap for its card. Swipe up or down to wind it one degree; more winding in the actions rotor.'**
  String get chartGlyphSemanticHint;

  /// No description provided for @chartActionWindForward10.
  ///
  /// In en, this message translates to:
  /// **'Wind forward 10 degrees'**
  String get chartActionWindForward10;

  /// No description provided for @chartActionWindBack10.
  ///
  /// In en, this message translates to:
  /// **'Wind back 10 degrees'**
  String get chartActionWindBack10;

  /// No description provided for @chartActionWindNextSign.
  ///
  /// In en, this message translates to:
  /// **'Wind into the next sign'**
  String get chartActionWindNextSign;

  /// No description provided for @chartActionWindPrevSign.
  ///
  /// In en, this message translates to:
  /// **'Wind into the previous sign'**
  String get chartActionWindPrevSign;

  /// No description provided for @chartActionBackToNow.
  ///
  /// In en, this message translates to:
  /// **'Back to now'**
  String get chartActionBackToNow;

  /// No description provided for @chartActionReadChart.
  ///
  /// In en, this message translates to:
  /// **'Read the whole chart'**
  String get chartActionReadChart;

  /// No description provided for @chartHouseLower.
  ///
  /// In en, this message translates to:
  /// **'house {n}'**
  String chartHouseLower(String n);

  /// No description provided for @chartRoleDialogTitle.
  ///
  /// In en, this message translates to:
  /// **'Chart Role, Alerts & Contact'**
  String get chartRoleDialogTitle;

  /// No description provided for @chartRoleSelf.
  ///
  /// In en, this message translates to:
  /// **'Self (Investigator)'**
  String get chartRoleSelf;

  /// No description provided for @chartRolePersonal.
  ///
  /// In en, this message translates to:
  /// **'Personal'**
  String get chartRolePersonal;

  /// No description provided for @chartRoleClient.
  ///
  /// In en, this message translates to:
  /// **'Client'**
  String get chartRoleClient;

  /// No description provided for @chartRoleEvent.
  ///
  /// In en, this message translates to:
  /// **'Event'**
  String get chartRoleEvent;

  /// No description provided for @chartRoleClientAlerts.
  ///
  /// In en, this message translates to:
  /// **'Opt-in to Client Check-In Alerts'**
  String get chartRoleClientAlerts;

  /// No description provided for @chartRoleEnableAlerts.
  ///
  /// In en, this message translates to:
  /// **'Enable Alerts for this Chart'**
  String get chartRoleEnableAlerts;

  /// No description provided for @chartRoleContactInfo.
  ///
  /// In en, this message translates to:
  /// **'Contact Info'**
  String get chartRoleContactInfo;

  /// No description provided for @chartRolePhone.
  ///
  /// In en, this message translates to:
  /// **'Phone: {value}'**
  String chartRolePhone(String value);

  /// No description provided for @chartRoleEmail.
  ///
  /// In en, this message translates to:
  /// **'Email: {value}'**
  String chartRoleEmail(String value);

  /// No description provided for @chartRoleAddress.
  ///
  /// In en, this message translates to:
  /// **'Address: {value}'**
  String chartRoleAddress(String value);

  /// No description provided for @chartRoleExportVcf.
  ///
  /// In en, this message translates to:
  /// **'Export .vcf'**
  String get chartRoleExportVcf;

  /// No description provided for @shellAllLenses.
  ///
  /// In en, this message translates to:
  /// **'All Lenses'**
  String get shellAllLenses;

  /// No description provided for @shellCustomize.
  ///
  /// In en, this message translates to:
  /// **'Customize'**
  String get shellCustomize;

  /// No description provided for @shellLensAstronomyOnly.
  ///
  /// In en, this message translates to:
  /// **'Astronomy Only'**
  String get shellLensAstronomyOnly;

  /// No description provided for @shellLensHellenistic.
  ///
  /// In en, this message translates to:
  /// **'Hellenistic + Astronomy'**
  String get shellLensHellenistic;

  /// No description provided for @shellLensVedic.
  ///
  /// In en, this message translates to:
  /// **'Vedic + Astronomy'**
  String get shellLensVedic;

  /// No description provided for @shellLensModern.
  ///
  /// In en, this message translates to:
  /// **'Modern + Uranian'**
  String get shellLensModern;

  /// No description provided for @shellAdjacentSystems.
  ///
  /// In en, this message translates to:
  /// **'Adjacent Systems'**
  String get shellAdjacentSystems;

  /// No description provided for @shellLensCounts.
  ///
  /// In en, this message translates to:
  /// **'{description} ({articles} entries • {notes} notes)'**
  String shellLensCounts(String description, int articles, int notes);

  /// No description provided for @shellAdjacentSystemsNote.
  ///
  /// In en, this message translates to:
  /// **'Neighbouring systems such as Human Design and tarot are labelled separately from astrology and stay off until you switch them on from their article under Traditions in the Knowledgebase.'**
  String get shellAdjacentSystemsNote;

  /// No description provided for @shellWallpaperSheetTitle.
  ///
  /// In en, this message translates to:
  /// **'Chart Wallpaper & Frosted Glass'**
  String get shellWallpaperSheetTitle;

  /// No description provided for @shellReset.
  ///
  /// In en, this message translates to:
  /// **'Reset'**
  String get shellReset;

  /// No description provided for @shellWallpaperIntro.
  ///
  /// In en, this message translates to:
  /// **'Set a NASA sky backdrop or personal photo behind charts with optional iOS frosted-glass blur inside the chart wheel.'**
  String get shellWallpaperIntro;

  /// No description provided for @shellWallpaperPresets.
  ///
  /// In en, this message translates to:
  /// **'COSMIC & STUDIO PRESETS'**
  String get shellWallpaperPresets;

  /// No description provided for @shellYourWallpapers.
  ///
  /// In en, this message translates to:
  /// **'YOUR WALLPAPERS'**
  String get shellYourWallpapers;

  /// No description provided for @shellRemoveWallpaperTitle.
  ///
  /// In en, this message translates to:
  /// **'Remove wallpaper'**
  String get shellRemoveWallpaperTitle;

  /// No description provided for @shellRemoveWallpaperMessage.
  ///
  /// In en, this message translates to:
  /// **'Remove \"{name}\" from your wallpaper library?'**
  String shellRemoveWallpaperMessage(String name);

  /// No description provided for @shellRemove.
  ///
  /// In en, this message translates to:
  /// **'Remove'**
  String get shellRemove;

  /// No description provided for @shellAddWallpaper.
  ///
  /// In en, this message translates to:
  /// **'Add wallpaper'**
  String get shellAddWallpaper;

  /// No description provided for @shellFrostedGlassHeader.
  ///
  /// In en, this message translates to:
  /// **'Frosted Glass Wheel & Readability'**
  String get shellFrostedGlassHeader;

  /// No description provided for @shellFrostedGlassBlur.
  ///
  /// In en, this message translates to:
  /// **'Frosted Glass Wheel Blur'**
  String get shellFrostedGlassBlur;

  /// No description provided for @shellFrostedGlassBlurSub.
  ///
  /// In en, this message translates to:
  /// **'Applies live Gaussian glass blur behind chart wheel geometry'**
  String get shellFrostedGlassBlurSub;

  /// No description provided for @shellGlassBlurRadius.
  ///
  /// In en, this message translates to:
  /// **'Glass Blur Radius'**
  String get shellGlassBlurRadius;

  /// No description provided for @shellWheelSurfaceTint.
  ///
  /// In en, this message translates to:
  /// **'Wheel Surface Tint'**
  String get shellWheelSurfaceTint;

  /// No description provided for @shellWallpaperDimming.
  ///
  /// In en, this message translates to:
  /// **'Wallpaper Dimming'**
  String get shellWallpaperDimming;

  /// No description provided for @shellGlyphSheetTitle.
  ///
  /// In en, this message translates to:
  /// **'Planet Glyphs & Colors'**
  String get shellGlyphSheetTitle;

  /// No description provided for @shellResetAll.
  ///
  /// In en, this message translates to:
  /// **'Reset all'**
  String get shellResetAll;

  /// No description provided for @shellGlyphIntro.
  ///
  /// In en, this message translates to:
  /// **'Keep the classic symbols, type any Unicode or emoji character, or import your own artwork (PNG, JPG, WebP, SVG). Colours, phases and sunrise/sunset stay live on the wheel; glyph hit targets never move.'**
  String get shellGlyphIntro;

  /// No description provided for @shellGlyphPackHeader.
  ///
  /// In en, this message translates to:
  /// **'GLYPH PACK'**
  String get shellGlyphPackHeader;

  /// No description provided for @shellGlyphClassic.
  ///
  /// In en, this message translates to:
  /// **'Classic Symbols'**
  String get shellGlyphClassic;

  /// No description provided for @shellGlyphClassicSub.
  ///
  /// In en, this message translates to:
  /// **'Unicode planets, aspects and nodes'**
  String get shellGlyphClassicSub;

  /// No description provided for @shellGlyphEmojiPack.
  ///
  /// In en, this message translates to:
  /// **'Emoji Pack'**
  String get shellGlyphEmojiPack;

  /// No description provided for @shellGlyphEmojiPackSub.
  ///
  /// In en, this message translates to:
  /// **'🦜 Mercury · 🔪 Mars · 🐲 Rahu · 🐍 Ketu'**
  String get shellGlyphEmojiPackSub;

  /// No description provided for @shellGlyphEmojiPaired.
  ///
  /// In en, this message translates to:
  /// **'Emoji + Glyphs'**
  String get shellGlyphEmojiPaired;

  /// No description provided for @shellGlyphEmojiPairedSub.
  ///
  /// In en, this message translates to:
  /// **'Classic symbols in their emoji\'s colour, emoji beside them'**
  String get shellGlyphEmojiPairedSub;

  /// No description provided for @shellDynamicSunMoonHeader.
  ///
  /// In en, this message translates to:
  /// **'DYNAMIC SUN & MOON'**
  String get shellDynamicSunMoonHeader;

  /// No description provided for @shellDynamicSunMoon.
  ///
  /// In en, this message translates to:
  /// **'Phase-aware Moon · horizon-aware Sun'**
  String get shellDynamicSunMoon;

  /// No description provided for @shellDynamicSunMoonSub.
  ///
  /// In en, this message translates to:
  /// **'Moon waxes and wanes from the true Sun–Moon angle. The Sun shows sunrise/sunset glyphs within ±6° of the horizon.'**
  String get shellDynamicSunMoonSub;

  /// No description provided for @shellBodyGlyphsHeader.
  ///
  /// In en, this message translates to:
  /// **'CELESTIAL BODY GLYPHS'**
  String get shellBodyGlyphsHeader;

  /// No description provided for @shellIcons8Credit.
  ///
  /// In en, this message translates to:
  /// **'Sunrise and sunset glyphs © Icons8 (icons8.com), used under the Icons8 free licence with attribution in Open Source Licenses.'**
  String get shellIcons8Credit;

  /// No description provided for @shellGlyphSymbolValue.
  ///
  /// In en, this message translates to:
  /// **'Symbol {symbol}'**
  String shellGlyphSymbolValue(String symbol);

  /// No description provided for @shellGlyphCustomArtwork.
  ///
  /// In en, this message translates to:
  /// **'Custom artwork'**
  String get shellGlyphCustomArtwork;

  /// No description provided for @shellGlyphCustomColour.
  ///
  /// In en, this message translates to:
  /// **'Custom colour'**
  String get shellGlyphCustomColour;

  /// No description provided for @shellGlyphClassicOne.
  ///
  /// In en, this message translates to:
  /// **'Classic glyph'**
  String get shellGlyphClassicOne;

  /// No description provided for @shellGlyphEmojiOne.
  ///
  /// In en, this message translates to:
  /// **'Emoji pack'**
  String get shellGlyphEmojiOne;

  /// No description provided for @shellGlyphPairedOne.
  ///
  /// In en, this message translates to:
  /// **'Glyph + emoji'**
  String get shellGlyphPairedOne;

  /// No description provided for @shellGlyphTypeSymbol.
  ///
  /// In en, this message translates to:
  /// **'Type a symbol or emoji'**
  String get shellGlyphTypeSymbol;

  /// No description provided for @shellGlyphImport.
  ///
  /// In en, this message translates to:
  /// **'Import PNG or SVG'**
  String get shellGlyphImport;

  /// No description provided for @shellGlyphResetBody.
  ///
  /// In en, this message translates to:
  /// **'Reset this body'**
  String get shellGlyphResetBody;

  /// No description provided for @shellGlyphColourTitle.
  ///
  /// In en, this message translates to:
  /// **'Glyph Colour'**
  String get shellGlyphColourTitle;

  /// No description provided for @shellUseThemeColour.
  ///
  /// In en, this message translates to:
  /// **'Use theme colour'**
  String get shellUseThemeColour;

  /// No description provided for @shellGlyphSymbolTitle.
  ///
  /// In en, this message translates to:
  /// **'Glyph Symbol'**
  String get shellGlyphSymbolTitle;

  /// No description provided for @shellGlyphSymbolLabel.
  ///
  /// In en, this message translates to:
  /// **'Unicode character, emoji or short text'**
  String get shellGlyphSymbolLabel;

  /// No description provided for @shellGlyphArtworkPathTitle.
  ///
  /// In en, this message translates to:
  /// **'Glyph Artwork Path'**
  String get shellGlyphArtworkPathTitle;

  /// No description provided for @shellGlyphArtworkPathLabel.
  ///
  /// In en, this message translates to:
  /// **'Path to .png / .jpg / .webp / .svg artwork'**
  String get shellGlyphArtworkPathLabel;

  /// No description provided for @shellUseArtwork.
  ///
  /// In en, this message translates to:
  /// **'Use Artwork'**
  String get shellUseArtwork;

  /// No description provided for @shellWallpaperPathTitle.
  ///
  /// In en, this message translates to:
  /// **'Custom Wallpaper Image Path'**
  String get shellWallpaperPathTitle;

  /// No description provided for @shellWallpaperPathLabel.
  ///
  /// In en, this message translates to:
  /// **'Path to .jpg / .png / .webp image'**
  String get shellWallpaperPathLabel;

  /// No description provided for @shellUsePhoto.
  ///
  /// In en, this message translates to:
  /// **'Use Photo'**
  String get shellUsePhoto;

  /// No description provided for @shellMoveToRecoveryBin.
  ///
  /// In en, this message translates to:
  /// **'Move to Recovery Bin'**
  String get shellMoveToRecoveryBin;

  /// No description provided for @chartFallbackChart.
  ///
  /// In en, this message translates to:
  /// **'Chart'**
  String get chartFallbackChart;

  /// No description provided for @chartFallbackNatal.
  ///
  /// In en, this message translates to:
  /// **'Natal Chart'**
  String get chartFallbackNatal;

  /// No description provided for @chartFallbackInner.
  ///
  /// In en, this message translates to:
  /// **'Inner'**
  String get chartFallbackInner;

  /// No description provided for @featAstDownloading.
  ///
  /// In en, this message translates to:
  /// **'Downloading'**
  String get featAstDownloading;

  /// No description provided for @featAstVerifying.
  ///
  /// In en, this message translates to:
  /// **'Verifying and installing'**
  String get featAstVerifying;

  /// No description provided for @featAstCompiled.
  ///
  /// In en, this message translates to:
  /// **' · compiled {date}'**
  String featAstCompiled(Object date);

  /// No description provided for @featAstTitle.
  ///
  /// In en, this message translates to:
  /// **'Every Known Asteroid'**
  String get featAstTitle;

  /// No description provided for @featAstInstalled.
  ///
  /// In en, this message translates to:
  /// **'{count} minor planets from the Minor Planet Center{built}. Search any of them in a chart\'s Asteroids tab and pin it to the wheel.'**
  String featAstInstalled(Object count, Object built);

  /// No description provided for @featAstAbout.
  ///
  /// In en, this message translates to:
  /// **'About 1.6 million minor planets from the Minor Planet Center: TNOs, centaurs, near-Earth objects, every named asteroid. Positions are integrated under the planets\' gravity, within about an arcsecond of JPL for 1950–2050. {mb} MB download.'**
  String featAstAbout(Object mb);

  /// No description provided for @featAstPhaseLabel.
  ///
  /// In en, this message translates to:
  /// **'{phase} asteroid catalogue'**
  String featAstPhaseLabel(Object phase);

  /// No description provided for @featPercent.
  ///
  /// In en, this message translates to:
  /// **'{n} percent'**
  String featPercent(int n);

  /// No description provided for @featAstDownload.
  ///
  /// In en, this message translates to:
  /// **'Download ({mb} MB)'**
  String featAstDownload(Object mb);

  /// No description provided for @featAstRemove.
  ///
  /// In en, this message translates to:
  /// **'Remove download'**
  String get featAstRemove;

  /// No description provided for @chartTechniquesShort.
  ///
  /// In en, this message translates to:
  /// **'Techniques'**
  String get chartTechniquesShort;

  /// No description provided for @chartClientBadge.
  ///
  /// In en, this message translates to:
  /// **'CLIENT'**
  String get chartClientBadge;

  /// No description provided for @chartDashaExplorer.
  ///
  /// In en, this message translates to:
  /// **'Explorer'**
  String get chartDashaExplorer;

  /// No description provided for @toolObsLotOfFortune.
  ///
  /// In en, this message translates to:
  /// **'Lot of Fortune'**
  String get toolObsLotOfFortune;

  /// No description provided for @toolObsLotOfSpirit.
  ///
  /// In en, this message translates to:
  /// **'Lot of Spirit'**
  String get toolObsLotOfSpirit;

  /// No description provided for @toolObsLotOfEros.
  ///
  /// In en, this message translates to:
  /// **'Lot of Eros'**
  String get toolObsLotOfEros;

  /// No description provided for @toolObsLotOfNecessity.
  ///
  /// In en, this message translates to:
  /// **'Lot of Necessity'**
  String get toolObsLotOfNecessity;

  /// No description provided for @toolObsLotOfCourage.
  ///
  /// In en, this message translates to:
  /// **'Lot of Courage'**
  String get toolObsLotOfCourage;

  /// No description provided for @toolObsLotOfVictory.
  ///
  /// In en, this message translates to:
  /// **'Lot of Victory'**
  String get toolObsLotOfVictory;

  /// No description provided for @toolObsLotOfNemesis.
  ///
  /// In en, this message translates to:
  /// **'Lot of Nemesis'**
  String get toolObsLotOfNemesis;

  /// No description provided for @toolObsDisqualifications.
  ///
  /// In en, this message translates to:
  /// **'Disqualifications & Transfers ({count})'**
  String toolObsDisqualifications(Object count);

  /// No description provided for @toolObsSub.
  ///
  /// In en, this message translates to:
  /// **'Sub: {name}'**
  String toolObsSub(Object name);

  /// No description provided for @toolObsHouses.
  ///
  /// In en, this message translates to:
  /// **'{hsys} houses'**
  String toolObsHouses(Object hsys);

  /// No description provided for @toolObsBestElection.
  ///
  /// In en, this message translates to:
  /// **'Best election ({category})'**
  String toolObsBestElection(Object category);

  /// No description provided for @toolObsAlertNote.
  ///
  /// In en, this message translates to:
  /// **'Auto-saved from Electional Lab with {lead} lead time.'**
  String toolObsAlertNote(Object lead);

  /// No description provided for @toolObsAlertSaved.
  ///
  /// In en, this message translates to:
  /// **'Election alert saved ({lead} lead).'**
  String toolObsAlertSaved(Object lead);

  /// No description provided for @toolObsChartsScanned.
  ///
  /// In en, this message translates to:
  /// **'{charts} charts scanned • {count, plural, other{{count} candidate(s)}}'**
  String toolObsChartsScanned(Object charts, num count);

  /// No description provided for @toolObsPolarRegime.
  ///
  /// In en, this message translates to:
  /// **'Polar regime — hours undefined'**
  String get toolObsPolarRegime;

  /// No description provided for @toolObsDayRulerSunrise.
  ///
  /// In en, this message translates to:
  /// **'Day ruler: {ruler} • sunrise-anchored'**
  String toolObsDayRulerSunrise(Object ruler);

  /// No description provided for @toolObsDecumbitureSubtitle.
  ///
  /// In en, this message translates to:
  /// **'Severity: {severity} • 6th lord {sixth} • 8th lord {eighth} • 12th lord {twelfth}'**
  String toolObsDecumbitureSubtitle(
    Object severity,
    Object sixth,
    Object eighth,
    Object twelfth,
  );

  /// No description provided for @toolObsAlertsSaved.
  ///
  /// In en, this message translates to:
  /// **'{count} saved • lead time configurable per alert'**
  String toolObsAlertsSaved(Object count);

  /// No description provided for @toolObsLeadMinutes.
  ///
  /// In en, this message translates to:
  /// **'lead {minutes}m'**
  String toolObsLeadMinutes(Object minutes);

  /// No description provided for @toolObsDecennialsSubtitle.
  ///
  /// In en, this message translates to:
  /// **'Valens\' 129-month periods, the Persian annual orb lord, and diurnal-arc sectors'**
  String get toolObsDecennialsSubtitle;

  /// No description provided for @toolObsBirthHour.
  ///
  /// In en, this message translates to:
  /// **'Birth hour: {hour}'**
  String toolObsBirthHour(Object hour);

  /// No description provided for @toolObsSubLordHyphen.
  ///
  /// In en, this message translates to:
  /// **'Sub-lord'**
  String get toolObsSubLordHyphen;

  /// No description provided for @toolObsUnifiedEpochBrief.
  ///
  /// In en, this message translates to:
  /// **'Unified Epoch Brief'**
  String get toolObsUnifiedEpochBrief;

  /// No description provided for @toolObsSiderealPanchangaCrossSystemAnchors.
  ///
  /// In en, this message translates to:
  /// **'Sidereal Panchanga + Cross-System Anchors'**
  String get toolObsSiderealPanchangaCrossSystemAnchors;

  /// No description provided for @toolObsTithiPhase.
  ///
  /// In en, this message translates to:
  /// **'Tithi / Phase'**
  String get toolObsTithiPhase;

  /// No description provided for @toolObsJanmaActiveNakshatra.
  ///
  /// In en, this message translates to:
  /// **'Janma / Active Nakshatra'**
  String get toolObsJanmaActiveNakshatra;

  /// No description provided for @toolObsVaraHoraLord.
  ///
  /// In en, this message translates to:
  /// **'Vara / Hora Lord'**
  String get toolObsVaraHoraLord;

  /// No description provided for @toolObsMainGraphicalChart.
  ///
  /// In en, this message translates to:
  /// **'Main Graphical Chart'**
  String get toolObsMainGraphicalChart;

  /// No description provided for @toolObsDashaTimeline.
  ///
  /// In en, this message translates to:
  /// **'Dasha Timeline'**
  String get toolObsDashaTimeline;

  /// No description provided for @toolObsZodiacalReleasing.
  ///
  /// In en, this message translates to:
  /// **'Zodiacal Releasing'**
  String get toolObsZodiacalReleasing;

  /// No description provided for @toolObsLiveChartWheelVedicSquareOverlays.
  ///
  /// In en, this message translates to:
  /// **'Live Chart Wheel & Vedic Square Overlays'**
  String get toolObsLiveChartWheelVedicSquareOverlays;

  /// No description provided for @toolObsPersistedCleanlyInsideDefaultChartSettings.
  ///
  /// In en, this message translates to:
  /// **'Persisted cleanly inside Default Chart Settings'**
  String get toolObsPersistedCleanlyInsideDefaultChartSettings;

  /// No description provided for @toolObsAntisciaMirrorChords180.
  ///
  /// In en, this message translates to:
  /// **'Antiscia Mirror Chords (180° − λ)'**
  String get toolObsAntisciaMirrorChords180;

  /// No description provided for @toolObsContraAntisciaReflections360.
  ///
  /// In en, this message translates to:
  /// **'Contra-Antiscia Reflections (360° − λ)'**
  String get toolObsContraAntisciaReflections360;

  /// No description provided for @toolObsEgyptianBoundsTermsTickRing.
  ///
  /// In en, this message translates to:
  /// **'Egyptian Bounds / Terms Tick Ring'**
  String get toolObsEgyptianBoundsTermsTickRing;

  /// No description provided for @toolObsSpecialLagnasUpagrahaMarkers.
  ///
  /// In en, this message translates to:
  /// **'Special Lagnas & Upagraha Markers'**
  String get toolObsSpecialLagnasUpagrahaMarkers;

  /// No description provided for @toolObsJaiminiArudhaPadasAlUl.
  ///
  /// In en, this message translates to:
  /// **'Jaimini Arudha Padas (AL / UL)'**
  String get toolObsJaiminiArudhaPadasAlUl;

  /// No description provided for @toolObsMasterAlmutenHighlightRing.
  ///
  /// In en, this message translates to:
  /// **'Master / Almuten Highlight Ring'**
  String get toolObsMasterAlmutenHighlightRing;

  /// No description provided for @toolObsEssentialDignitiesBoundsSect.
  ///
  /// In en, this message translates to:
  /// **'Essential Dignities, Bounds & Sect'**
  String get toolObsEssentialDignitiesBoundsSect;

  /// No description provided for @toolObsPlanet.
  ///
  /// In en, this message translates to:
  /// **'Planet'**
  String get toolObsPlanet;

  /// No description provided for @toolObsPeregrine.
  ///
  /// In en, this message translates to:
  /// **'Peregrine'**
  String get toolObsPeregrine;

  /// No description provided for @toolObsBoundsConvention.
  ///
  /// In en, this message translates to:
  /// **'Bounds Convention'**
  String get toolObsBoundsConvention;

  /// No description provided for @toolObsMasterOfTheNativityOikodespotesAlmutenFiguri.
  ///
  /// In en, this message translates to:
  /// **'Master of the Nativity (Oikodespotes / Almuten Figuris / Kurios)'**
  String get toolObsMasterOfTheNativityOikodespotesAlmutenFiguri;

  /// No description provided for @toolObsModernOuterCoRulersOptedInUranusNeptunePluto.
  ///
  /// In en, this message translates to:
  /// **'Modern outer co-rulers opted in (Uranus/Neptune/Pluto) — Sun is never Master'**
  String get toolObsModernOuterCoRulersOptedInUranusNeptunePluto;

  /// No description provided for @toolObsClassicalStewardSelectionSunIsNeverMasterOfT.
  ///
  /// In en, this message translates to:
  /// **'Classical steward selection — Sun is never Master of the Nativity'**
  String get toolObsClassicalStewardSelectionSunIsNeverMasterOfT;

  /// No description provided for @toolObsPorphyryAntiochus.
  ///
  /// In en, this message translates to:
  /// **'Porphyry / Antiochus'**
  String get toolObsPorphyryAntiochus;

  /// No description provided for @toolObsValensBound.
  ///
  /// In en, this message translates to:
  /// **'Valens Bound'**
  String get toolObsValensBound;

  /// No description provided for @toolObsStrict5PlanetRuleExcludeSunMoon.
  ///
  /// In en, this message translates to:
  /// **'Strict 5-Planet Rule (Exclude Sun & Moon)'**
  String get toolObsStrict5PlanetRuleExcludeSunMoon;

  /// No description provided for @toolObsAllowModernOuters.
  ///
  /// In en, this message translates to:
  /// **'Allow Modern Outers (♅ ♆ ♇)'**
  String get toolObsAllowModernOuters;

  /// No description provided for @toolObsModernOuterCoRulersEnabledUranusNeptunePluto.
  ///
  /// In en, this message translates to:
  /// **'Modern outer co-rulers enabled (Uranus/Neptune/Pluto)'**
  String get toolObsModernOuterCoRulersEnabledUranusNeptunePluto;

  /// No description provided for @toolObsMasterOfTheNativity.
  ///
  /// In en, this message translates to:
  /// **'Master of the Nativity'**
  String get toolObsMasterOfTheNativity;

  /// No description provided for @toolObsPredominatorEpikratetor.
  ///
  /// In en, this message translates to:
  /// **'Predominator (Epikratetor)'**
  String get toolObsPredominatorEpikratetor;

  /// No description provided for @toolObsOikodespotesBound.
  ///
  /// In en, this message translates to:
  /// **'Oikodespotes / Bound'**
  String get toolObsOikodespotesBound;

  /// No description provided for @toolObsFirmicusIv19Dominus.
  ///
  /// In en, this message translates to:
  /// **'Firmicus IV.19 Dominus'**
  String get toolObsFirmicusIv19Dominus;

  /// No description provided for @toolObsKuriosCaptain.
  ///
  /// In en, this message translates to:
  /// **'Kurios (Captain)'**
  String get toolObsKuriosCaptain;

  /// No description provided for @toolObsAlmutenFigurisWinner.
  ///
  /// In en, this message translates to:
  /// **'Almuten Figuris Winner'**
  String get toolObsAlmutenFigurisWinner;

  /// No description provided for @toolObsAntiscia180ContraAntiscia360.
  ///
  /// In en, this message translates to:
  /// **'Antiscia (180° − λ) & Contra-Antiscia (360° − λ)'**
  String get toolObsAntiscia180ContraAntiscia360;

  /// No description provided for @toolObsSolsticeAxisMirrorsDeclinationalParallels.
  ///
  /// In en, this message translates to:
  /// **'Solstice axis mirrors & declinational parallels'**
  String get toolObsSolsticeAxisMirrorsDeclinationalParallels;

  /// No description provided for @toolObsComputesAntisciaMirrorsContraAntisciaCloseOr.
  ///
  /// In en, this message translates to:
  /// **'Computes Antiscia mirrors, Contra-Antiscia & close orb contacts natively.'**
  String get toolObsComputesAntisciaMirrorsContraAntisciaCloseOr;

  /// No description provided for @toolObsBody.
  ///
  /// In en, this message translates to:
  /// **'Body'**
  String get toolObsBody;

  /// No description provided for @toolObsLongitude.
  ///
  /// In en, this message translates to:
  /// **'Longitude'**
  String get toolObsLongitude;

  /// No description provided for @toolObsAntiscion.
  ///
  /// In en, this message translates to:
  /// **'Antiscion'**
  String get toolObsAntiscion;

  /// No description provided for @toolObsContraAntiscion.
  ///
  /// In en, this message translates to:
  /// **'Contra-Antiscion'**
  String get toolObsContraAntiscion;

  /// No description provided for @toolObsBodyA.
  ///
  /// In en, this message translates to:
  /// **'Body A'**
  String get toolObsBodyA;

  /// No description provided for @toolObsKind.
  ///
  /// In en, this message translates to:
  /// **'Kind'**
  String get toolObsKind;

  /// No description provided for @toolObsBodyB.
  ///
  /// In en, this message translates to:
  /// **'Body B'**
  String get toolObsBodyB;

  /// No description provided for @toolObsOrb.
  ///
  /// In en, this message translates to:
  /// **'Orb'**
  String get toolObsOrb;

  /// No description provided for @toolObsZodiacalReleasingHellenisticTimeLords.
  ///
  /// In en, this message translates to:
  /// **'Zodiacal Releasing (Hellenistic Time-Lords)'**
  String get toolObsZodiacalReleasingHellenisticTimeLords;

  /// No description provided for @toolObsOpensHellenisticL1L8ZodiacalReleasingWithLoo.
  ///
  /// In en, this message translates to:
  /// **'Opens Hellenistic L1–L8 Zodiacal Releasing with Loosing of the Bond detection.'**
  String get toolObsOpensHellenisticL1L8ZodiacalReleasingWithLoo;

  /// No description provided for @toolObsLoosingOfBond.
  ///
  /// In en, this message translates to:
  /// **'Loosing of Bond'**
  String get toolObsLoosingOfBond;

  /// No description provided for @toolObsAnnualProfectionsPersianFirdaria.
  ///
  /// In en, this message translates to:
  /// **'Annual Profections & Persian Firdaria'**
  String get toolObsAnnualProfectionsPersianFirdaria;

  /// No description provided for @toolObsProfectedHouseSign.
  ///
  /// In en, this message translates to:
  /// **'Profected House / Sign'**
  String get toolObsProfectedHouseSign;

  /// No description provided for @toolObsLordOfTheYear.
  ///
  /// In en, this message translates to:
  /// **'Lord of the Year'**
  String get toolObsLordOfTheYear;

  /// No description provided for @toolObsActiveFirdariaMajor.
  ///
  /// In en, this message translates to:
  /// **'Active Firdaria Major'**
  String get toolObsActiveFirdariaMajor;

  /// No description provided for @toolObsMajor.
  ///
  /// In en, this message translates to:
  /// **'Major'**
  String get toolObsMajor;

  /// No description provided for @toolObsStartAge.
  ///
  /// In en, this message translates to:
  /// **'Start Age'**
  String get toolObsStartAge;

  /// No description provided for @toolObsEndAge.
  ///
  /// In en, this message translates to:
  /// **'End Age'**
  String get toolObsEndAge;

  /// No description provided for @toolObsPrimaryDirectionsDistributionsThroughBounds.
  ///
  /// In en, this message translates to:
  /// **'Primary Directions & Distributions Through Bounds'**
  String get toolObsPrimaryDirectionsDistributionsThroughBounds;

  /// No description provided for @toolObsSignificator.
  ///
  /// In en, this message translates to:
  /// **'Significator'**
  String get toolObsSignificator;

  /// No description provided for @toolObsAspect.
  ///
  /// In en, this message translates to:
  /// **'Aspect'**
  String get toolObsAspect;

  /// No description provided for @toolObsPromissor.
  ///
  /// In en, this message translates to:
  /// **'Promissor'**
  String get toolObsPromissor;

  /// No description provided for @toolObsArc.
  ///
  /// In en, this message translates to:
  /// **'Arc'**
  String get toolObsArc;

  /// No description provided for @toolObsAge.
  ///
  /// In en, this message translates to:
  /// **'Age'**
  String get toolObsAge;

  /// No description provided for @toolObsObliqueAscensionDescensionPrimaryDirectionsP.
  ///
  /// In en, this message translates to:
  /// **'Oblique ascension / descension Primary Directions (Ptolemy, Naibod, Placidus).'**
  String get toolObsObliqueAscensionDescensionPrimaryDirectionsP;

  /// No description provided for @toolObsBoundLord.
  ///
  /// In en, this message translates to:
  /// **'Bound Lord'**
  String get toolObsBoundLord;

  /// No description provided for @toolObsAges.
  ///
  /// In en, this message translates to:
  /// **'Ages'**
  String get toolObsAges;

  /// No description provided for @toolObsAddeyHarmonicsLocalSpaceAzimuths90Dial.
  ///
  /// In en, this message translates to:
  /// **'Addey Harmonics, Local Space Azimuths & 90° Dial'**
  String get toolObsAddeyHarmonicsLocalSpaceAzimuths90Dial;

  /// No description provided for @toolObsHarmonic.
  ///
  /// In en, this message translates to:
  /// **'Harmonic'**
  String get toolObsHarmonic;

  /// No description provided for @toolObsStrengthSN.
  ///
  /// In en, this message translates to:
  /// **'Strength S(n)'**
  String get toolObsStrengthSN;

  /// No description provided for @toolObsAzimuth.
  ///
  /// In en, this message translates to:
  /// **'Azimuth'**
  String get toolObsAzimuth;

  /// No description provided for @toolObsAltitude.
  ///
  /// In en, this message translates to:
  /// **'Altitude'**
  String get toolObsAltitude;

  /// No description provided for @toolObsCardinalBearing.
  ///
  /// In en, this message translates to:
  /// **'Cardinal Bearing'**
  String get toolObsCardinalBearing;

  /// No description provided for @toolObsEntry.
  ///
  /// In en, this message translates to:
  /// **'Entry'**
  String get toolObsEntry;

  /// No description provided for @toolObs90Dial.
  ///
  /// In en, this message translates to:
  /// **'90° Dial'**
  String get toolObs90Dial;

  /// No description provided for @toolObsModulusAxis.
  ///
  /// In en, this message translates to:
  /// **'Modulus / Axis'**
  String get toolObsModulusAxis;

  /// No description provided for @toolObsComputesH1H12HarmonicResonanceTopocentricHor.
  ///
  /// In en, this message translates to:
  /// **'Computes H1–H12 harmonic resonance, topocentric horizon azimuths & Uranian 90° dial midpoints natively.'**
  String get toolObsComputesH1H12HarmonicResonanceTopocentricHor;

  /// No description provided for @toolObsUnavailableForThisChartMoment.
  ///
  /// In en, this message translates to:
  /// **'Unavailable for this chart moment.'**
  String get toolObsUnavailableForThisChartMoment;

  /// No description provided for @toolObsEpochUtc.
  ///
  /// In en, this message translates to:
  /// **'Epoch (UTC)'**
  String get toolObsEpochUtc;

  /// No description provided for @toolObsDignity.
  ///
  /// In en, this message translates to:
  /// **'Dignity'**
  String get toolObsDignity;

  /// No description provided for @toolObsNoReturnFoundInTheSearchWindow.
  ///
  /// In en, this message translates to:
  /// **'No return found in the search window.'**
  String get toolObsNoReturnFoundInTheSearchWindow;

  /// No description provided for @toolObsExplicitReturnInstantNotApproximate.
  ///
  /// In en, this message translates to:
  /// **'Explicit return instant (not approximate)'**
  String get toolObsExplicitReturnInstantNotApproximate;

  /// No description provided for @toolObsReturnUtc.
  ///
  /// In en, this message translates to:
  /// **'Return UTC'**
  String get toolObsReturnUtc;

  /// No description provided for @toolObsNatalTarget.
  ///
  /// In en, this message translates to:
  /// **'Natal Target'**
  String get toolObsNatalTarget;

  /// No description provided for @toolObsSecondaryProgressionDayForAYear.
  ///
  /// In en, this message translates to:
  /// **'Secondary Progression (day-for-a-year)'**
  String get toolObsSecondaryProgressionDayForAYear;

  /// No description provided for @toolObsOneEphemerisDayAfterBirthMapsToOneYearOfLife.
  ///
  /// In en, this message translates to:
  /// **'One ephemeris day after birth maps to one year of life'**
  String get toolObsOneEphemerisDayAfterBirthMapsToOneYearOfLife;

  /// No description provided for @toolObsTertiaryProgressionDayForAMonth.
  ///
  /// In en, this message translates to:
  /// **'Tertiary Progression (day-for-a-month)'**
  String get toolObsTertiaryProgressionDayForAMonth;

  /// No description provided for @toolObsOneEphemerisDayAfterBirthMapsToOneSiderealMo.
  ///
  /// In en, this message translates to:
  /// **'One ephemeris day after birth maps to one sidereal month of life'**
  String get toolObsOneEphemerisDayAfterBirthMapsToOneSiderealMo;

  /// No description provided for @toolObsMinorProgressionMonthForAYear.
  ///
  /// In en, this message translates to:
  /// **'Minor Progression (month-for-a-year)'**
  String get toolObsMinorProgressionMonthForAYear;

  /// No description provided for @toolObsOneSiderealMonthAfterBirthMapsToOneYearOfLif.
  ///
  /// In en, this message translates to:
  /// **'One sidereal month after birth maps to one year of life'**
  String get toolObsOneSiderealMonthAfterBirthMapsToOneYearOfLif;

  /// No description provided for @toolObsSolarArcDirections.
  ///
  /// In en, this message translates to:
  /// **'Solar Arc Directions'**
  String get toolObsSolarArcDirections;

  /// No description provided for @toolObsArcOfTheProgressedSunAppliedToEveryBody.
  ///
  /// In en, this message translates to:
  /// **'Arc of the progressed Sun applied to every body'**
  String get toolObsArcOfTheProgressedSunAppliedToEveryBody;

  /// No description provided for @toolObsSolarReturn.
  ///
  /// In en, this message translates to:
  /// **'Solar Return'**
  String get toolObsSolarReturn;

  /// No description provided for @toolObsLunarReturn.
  ///
  /// In en, this message translates to:
  /// **'Lunar Return'**
  String get toolObsLunarReturn;

  /// No description provided for @toolObsElectionalSearchFitnessRankedWindows.
  ///
  /// In en, this message translates to:
  /// **'Electional Search — Fitness-Ranked Windows'**
  String get toolObsElectionalSearchFitnessRankedWindows;

  /// No description provided for @toolObsNoWindowClearedThe55100ThresholdShowingBestA.
  ///
  /// In en, this message translates to:
  /// **'No window cleared the 55/100 threshold — showing best available instead'**
  String get toolObsNoWindowClearedThe55100ThresholdShowingBestA;

  /// No description provided for @toolObsNoCandidateScoredAboveTheThresholdWidenTheDa.
  ///
  /// In en, this message translates to:
  /// **'No candidate scored above the threshold. Widen the date range, lower the score threshold, or relax the void-of-course veto in the CLI.'**
  String get toolObsNoCandidateScoredAboveTheThresholdWidenTheDa;

  /// No description provided for @toolObsGrade.
  ///
  /// In en, this message translates to:
  /// **'Grade'**
  String get toolObsGrade;

  /// No description provided for @toolObsDayRuler.
  ///
  /// In en, this message translates to:
  /// **'Day Ruler'**
  String get toolObsDayRuler;

  /// No description provided for @toolObsHourRuler.
  ///
  /// In en, this message translates to:
  /// **'Hour Ruler'**
  String get toolObsHourRuler;

  /// No description provided for @toolObsMoon.
  ///
  /// In en, this message translates to:
  /// **'Moon'**
  String get toolObsMoon;

  /// No description provided for @toolObsPhase.
  ///
  /// In en, this message translates to:
  /// **'Phase'**
  String get toolObsPhase;

  /// No description provided for @toolObsAlert2hBeforeBest.
  ///
  /// In en, this message translates to:
  /// **'Alert 2h before best'**
  String get toolObsAlert2hBeforeBest;

  /// No description provided for @toolObsAlert1hBefore.
  ///
  /// In en, this message translates to:
  /// **'Alert 1h before'**
  String get toolObsAlert1hBefore;

  /// No description provided for @toolObsAlert1DayBefore.
  ///
  /// In en, this message translates to:
  /// **'Alert 1 day before'**
  String get toolObsAlert1DayBefore;

  /// No description provided for @toolObsUnequalPlanetaryHours.
  ///
  /// In en, this message translates to:
  /// **'Unequal Planetary Hours'**
  String get toolObsUnequalPlanetaryHours;

  /// No description provided for @toolObsPlanetaryHoursAreUndefinedAtThisLatitudeDate.
  ///
  /// In en, this message translates to:
  /// **'Planetary hours are undefined at this latitude/date (Sun does not rise or set).'**
  String get toolObsPlanetaryHoursAreUndefinedAtThisLatitudeDate;

  /// No description provided for @toolObsDayNight.
  ///
  /// In en, this message translates to:
  /// **'Day/Night'**
  String get toolObsDayNight;

  /// No description provided for @toolObsRuler.
  ///
  /// In en, this message translates to:
  /// **'Ruler'**
  String get toolObsRuler;

  /// No description provided for @toolObsStartUtc.
  ///
  /// In en, this message translates to:
  /// **'Start UTC'**
  String get toolObsStartUtc;

  /// No description provided for @toolObsEndUtc.
  ///
  /// In en, this message translates to:
  /// **'End UTC'**
  String get toolObsEndUtc;

  /// No description provided for @toolObsDay.
  ///
  /// In en, this message translates to:
  /// **'Day'**
  String get toolObsDay;

  /// No description provided for @toolObsNight.
  ///
  /// In en, this message translates to:
  /// **'Night'**
  String get toolObsNight;

  /// No description provided for @toolObsMundaneCycles.
  ///
  /// In en, this message translates to:
  /// **'Mundane Cycles'**
  String get toolObsMundaneCycles;

  /// No description provided for @toolObsYear.
  ///
  /// In en, this message translates to:
  /// **'Year'**
  String get toolObsYear;

  /// No description provided for @toolObsIngressUtc.
  ///
  /// In en, this message translates to:
  /// **'Ingress UTC'**
  String get toolObsIngressUtc;

  /// No description provided for @toolObsIngressSign.
  ///
  /// In en, this message translates to:
  /// **'Ingress Sign'**
  String get toolObsIngressSign;

  /// No description provided for @toolObsCycle.
  ///
  /// In en, this message translates to:
  /// **'Cycle'**
  String get toolObsCycle;

  /// No description provided for @toolObsTrigonShift.
  ///
  /// In en, this message translates to:
  /// **'Trigon Shift'**
  String get toolObsTrigonShift;

  /// No description provided for @toolObsNoAriesIngressOrJupiterSaturnConjunctionInsi.
  ///
  /// In en, this message translates to:
  /// **'No Aries ingress or Jupiter–Saturn conjunction inside the searched window.'**
  String get toolObsNoAriesIngressOrJupiterSaturnConjunctionInsi;

  /// No description provided for @toolObsDecumbitureCrisisDays.
  ///
  /// In en, this message translates to:
  /// **'Decumbiture — Crisis Days'**
  String get toolObsDecumbitureCrisisDays;

  /// No description provided for @toolObsNoDecumbitureReportForThisMoment.
  ///
  /// In en, this message translates to:
  /// **'No decumbiture report for this moment'**
  String get toolObsNoDecumbitureReportForThisMoment;

  /// No description provided for @toolObsCastAChartToReadTheIllnessSignificatorsAndTh.
  ///
  /// In en, this message translates to:
  /// **'Cast a chart to read the illness significators and the septenary crisis days.'**
  String get toolObsCastAChartToReadTheIllnessSignificatorsAndTh;

  /// No description provided for @toolObsSavedElectionAlerts.
  ///
  /// In en, this message translates to:
  /// **'Saved Election Alerts'**
  String get toolObsSavedElectionAlerts;

  /// No description provided for @toolObsSaveACandidateAboveOrUseParabolaElectionsAle.
  ///
  /// In en, this message translates to:
  /// **'Save a candidate above, or use `parabola elections alert-set` from the CLI.'**
  String get toolObsSaveACandidateAboveOrUseParabolaElectionsAle;

  /// No description provided for @toolObsDeleteAlert.
  ///
  /// In en, this message translates to:
  /// **'Delete alert'**
  String get toolObsDeleteAlert;

  /// No description provided for @toolObsDecennialsLordOfTheOrbGauquelinSectors.
  ///
  /// In en, this message translates to:
  /// **'Decennials, Lord of the Orb & Gauquelin Sectors'**
  String get toolObsDecennialsLordOfTheOrbGauquelinSectors;

  /// No description provided for @toolObsDecennialLordNow.
  ///
  /// In en, this message translates to:
  /// **'Decennial lord now'**
  String get toolObsDecennialLordNow;

  /// No description provided for @toolObsLordOfTheOrbThisYear.
  ///
  /// In en, this message translates to:
  /// **'Lord of the orb this year'**
  String get toolObsLordOfTheOrbThisYear;

  /// No description provided for @toolObsSector.
  ///
  /// In en, this message translates to:
  /// **'Sector'**
  String get toolObsSector;

  /// No description provided for @toolObsPlusZone.
  ///
  /// In en, this message translates to:
  /// **'Plus zone'**
  String get toolObsPlusZone;

  /// No description provided for @setCdFilterHouses.
  ///
  /// In en, this message translates to:
  /// **'Filter 22 house systems...'**
  String get setCdFilterHouses;

  /// No description provided for @setCdFilterAyanamsas.
  ///
  /// In en, this message translates to:
  /// **'Filter ayanamsas (Lahiri, Fagan, Rohini...)'**
  String get setCdFilterAyanamsas;

  /// No description provided for @setCdCustomBodySet.
  ///
  /// In en, this message translates to:
  /// **'Custom Celestial Body Set'**
  String get setCdCustomBodySet;

  /// No description provided for @setCdApply.
  ///
  /// In en, this message translates to:
  /// **'Apply'**
  String get setCdApply;

  /// No description provided for @setCdTitle.
  ///
  /// In en, this message translates to:
  /// **'DEFAULT CHART SETTINGS'**
  String get setCdTitle;

  /// No description provided for @setCdReset.
  ///
  /// In en, this message translates to:
  /// **'Reset'**
  String get setCdReset;

  /// No description provided for @setCdTagClockwise.
  ///
  /// In en, this message translates to:
  /// **'Clockwise'**
  String get setCdTagClockwise;

  /// No description provided for @setCdTagDeclinations.
  ///
  /// In en, this message translates to:
  /// **'Declinations'**
  String get setCdTagDeclinations;

  /// No description provided for @setCdFilterOptions.
  ///
  /// In en, this message translates to:
  /// **'Filter 35+ chart options (e.g. harmonic, uranian, bounds, clockwise)...'**
  String get setCdFilterOptions;

  /// No description provided for @setCdClearSearch.
  ///
  /// In en, this message translates to:
  /// **'Clear search'**
  String get setCdClearSearch;

  /// No description provided for @setCdSecHouses.
  ///
  /// In en, this message translates to:
  /// **'1. HOUSES & ZODIAC SYSTEM'**
  String get setCdSecHouses;

  /// No description provided for @setCdHouseSystem.
  ///
  /// In en, this message translates to:
  /// **'House System (22 Systems)'**
  String get setCdHouseSystem;

  /// No description provided for @setCdZodiacMode.
  ///
  /// In en, this message translates to:
  /// **'Zodiac Mode'**
  String get setCdZodiacMode;

  /// No description provided for @setCdTropical.
  ///
  /// In en, this message translates to:
  /// **'Tropical'**
  String get setCdTropical;

  /// No description provided for @setCdSidereal.
  ///
  /// In en, this message translates to:
  /// **'Sidereal'**
  String get setCdSidereal;

  /// No description provided for @setCdDraconic.
  ///
  /// In en, this message translates to:
  /// **'Draconic (0°♈ = Node)'**
  String get setCdDraconic;

  /// No description provided for @setCdCustomOffset.
  ///
  /// In en, this message translates to:
  /// **'Custom Offset °'**
  String get setCdCustomOffset;

  /// No description provided for @setCdActualSky.
  ///
  /// In en, this message translates to:
  /// **'Actual sky'**
  String get setCdActualSky;

  /// No description provided for @setCdAyanamsa.
  ///
  /// In en, this message translates to:
  /// **'Ayanamsa (47 Built-in Choices)'**
  String get setCdAyanamsa;

  /// No description provided for @setCdPrecessionPreset.
  ///
  /// In en, this message translates to:
  /// **'Precession & Reference Frame Preset'**
  String get setCdPrecessionPreset;

  /// No description provided for @setCdSecFrame.
  ///
  /// In en, this message translates to:
  /// **'2. ASTRONOMICAL FRAME & ODD MECHANICS'**
  String get setCdSecFrame;

  /// No description provided for @setCdObserverCenter.
  ///
  /// In en, this message translates to:
  /// **'Observer Coordinate Center'**
  String get setCdObserverCenter;

  /// No description provided for @setCdGeocentric.
  ///
  /// In en, this message translates to:
  /// **'Geocentric'**
  String get setCdGeocentric;

  /// No description provided for @setCdTopocentric.
  ///
  /// In en, this message translates to:
  /// **'Topocentric (Surface)'**
  String get setCdTopocentric;

  /// No description provided for @setCdHeliocentric.
  ///
  /// In en, this message translates to:
  /// **'Heliocentric (Sun Center)'**
  String get setCdHeliocentric;

  /// No description provided for @setCdBarycentric.
  ///
  /// In en, this message translates to:
  /// **'Solar Barycentric'**
  String get setCdBarycentric;

  /// No description provided for @setCdPositionCalc.
  ///
  /// In en, this message translates to:
  /// **'Position Calculation & Plane'**
  String get setCdPositionCalc;

  /// No description provided for @setCdApparent.
  ///
  /// In en, this message translates to:
  /// **'Apparent (Light-Time + Aberr)'**
  String get setCdApparent;

  /// No description provided for @setCdTrueGeometric.
  ///
  /// In en, this message translates to:
  /// **'True Geometric (SEFLG_TRUEPOS)'**
  String get setCdTrueGeometric;

  /// No description provided for @setCdAstrometric.
  ///
  /// In en, this message translates to:
  /// **'Astrometric J2000-style'**
  String get setCdAstrometric;

  /// No description provided for @setCdEclipticLon.
  ///
  /// In en, this message translates to:
  /// **'Ecliptic Longitude'**
  String get setCdEclipticLon;

  /// No description provided for @setCdEquatorialRa.
  ///
  /// In en, this message translates to:
  /// **'Equatorial Right Ascension'**
  String get setCdEquatorialRa;

  /// No description provided for @setCdDecreaseHarmonic.
  ///
  /// In en, this message translates to:
  /// **'Decrease harmonic number'**
  String get setCdDecreaseHarmonic;

  /// No description provided for @setCdIncreaseHarmonic.
  ///
  /// In en, this message translates to:
  /// **'Increase harmonic number'**
  String get setCdIncreaseHarmonic;

  /// No description provided for @setCdNutation.
  ///
  /// In en, this message translates to:
  /// **'Include Nutation (True Equinox)'**
  String get setCdNutation;

  /// No description provided for @setCdNutationSub.
  ///
  /// In en, this message translates to:
  /// **'Disable for Mean Equinox (SEFLG_NONUT)'**
  String get setCdNutationSub;

  /// No description provided for @setCdLunarParallax.
  ///
  /// In en, this message translates to:
  /// **'Topocentric Lunar Parallax'**
  String get setCdLunarParallax;

  /// No description provided for @setCdLunarParallaxSub.
  ///
  /// In en, this message translates to:
  /// **'Adjust Moon longitude for surface parallax (Jyotish/Observatory)'**
  String get setCdLunarParallaxSub;

  /// No description provided for @setCdBodyCollection.
  ///
  /// In en, this message translates to:
  /// **'Default Body Collection'**
  String get setCdBodyCollection;

  /// No description provided for @setCdBodiesStandard.
  ///
  /// In en, this message translates to:
  /// **'Standard (Sun–Pluto + Chiron)'**
  String get setCdBodiesStandard;

  /// No description provided for @setCdBodiesClassical.
  ///
  /// In en, this message translates to:
  /// **'Classical 7 Only'**
  String get setCdBodiesClassical;

  /// No description provided for @setCdBodiesModern.
  ///
  /// In en, this message translates to:
  /// **'Modern + 4 Asteroids'**
  String get setCdBodiesModern;

  /// No description provided for @setCdBodiesUranian.
  ///
  /// In en, this message translates to:
  /// **'Uranian (8 Hamburg TNPs)'**
  String get setCdBodiesUranian;

  /// No description provided for @setCdBodiesMax.
  ///
  /// In en, this message translates to:
  /// **'Maximalist (28 Points)'**
  String get setCdBodiesMax;

  /// No description provided for @setCdBodiesCustom.
  ///
  /// In en, this message translates to:
  /// **'Custom Checklist...'**
  String get setCdBodiesCustom;

  /// No description provided for @setCdNodesLilith.
  ///
  /// In en, this message translates to:
  /// **'Lunar Nodes & Black Moon Lilith Flavor'**
  String get setCdNodesLilith;

  /// No description provided for @setCdTrueNode.
  ///
  /// In en, this message translates to:
  /// **'True Node'**
  String get setCdTrueNode;

  /// No description provided for @setCdMeanNode.
  ///
  /// In en, this message translates to:
  /// **'Mean Node'**
  String get setCdMeanNode;

  /// No description provided for @setCdNoLilith.
  ///
  /// In en, this message translates to:
  /// **'No Lilith'**
  String get setCdNoLilith;

  /// No description provided for @setCdMeanLilith.
  ///
  /// In en, this message translates to:
  /// **'Mean Lilith'**
  String get setCdMeanLilith;

  /// No description provided for @setCdTrueLilith.
  ///
  /// In en, this message translates to:
  /// **'True/Osc. Lilith'**
  String get setCdTrueLilith;

  /// No description provided for @setCdInterpLilith.
  ///
  /// In en, this message translates to:
  /// **'Interp. Lilith'**
  String get setCdInterpLilith;

  /// No description provided for @setCdMidpoints.
  ///
  /// In en, this message translates to:
  /// **'Midpoints'**
  String get setCdMidpoints;

  /// No description provided for @setCdAdd.
  ///
  /// In en, this message translates to:
  /// **'Add'**
  String get setCdAdd;

  /// No description provided for @setCdSouthNode.
  ///
  /// In en, this message translates to:
  /// **'Include South Node (Ketu ☋)'**
  String get setCdSouthNode;

  /// No description provided for @setCdMajorAsteroids.
  ///
  /// In en, this message translates to:
  /// **'Include Major Asteroids (Ceres, Pallas, Juno, Vesta)'**
  String get setCdMajorAsteroids;

  /// No description provided for @setCdPholus.
  ///
  /// In en, this message translates to:
  /// **'Include Centaur Pholus (Φ)'**
  String get setCdPholus;

  /// No description provided for @setCdSelena.
  ///
  /// In en, this message translates to:
  /// **'Include White Moon Selena (☾)'**
  String get setCdSelena;

  /// No description provided for @setCdTnps.
  ///
  /// In en, this message translates to:
  /// **'Include All 8 Hamburg School TNPs (Cupido..Poseidon)'**
  String get setCdTnps;

  /// No description provided for @setCdAsteroidRim.
  ///
  /// In en, this message translates to:
  /// **'Show NASA 300-Asteroid Rim Overlay by Default'**
  String get setCdAsteroidRim;

  /// No description provided for @setCdAsteroidRimSub.
  ///
  /// In en, this message translates to:
  /// **'Computes minor planet positions from NAIF codes_300ast_20100725.'**
  String get setCdAsteroidRimSub;

  /// No description provided for @setCdAsteroidTier.
  ///
  /// In en, this message translates to:
  /// **'NASA 300-Asteroid Tier'**
  String get setCdAsteroidTier;

  /// No description provided for @setCdTierGoddess.
  ///
  /// In en, this message translates to:
  /// **'Goddess 4'**
  String get setCdTierGoddess;

  /// No description provided for @setCdTierClassic.
  ///
  /// In en, this message translates to:
  /// **'Classic 16'**
  String get setCdTierClassic;

  /// No description provided for @setCdTierExtended.
  ///
  /// In en, this message translates to:
  /// **'Extended 50'**
  String get setCdTierExtended;

  /// No description provided for @setCdTierAll.
  ///
  /// In en, this message translates to:
  /// **'All 300'**
  String get setCdTierAll;

  /// No description provided for @setCdAsteroidOrb.
  ///
  /// In en, this message translates to:
  /// **'Asteroid Orb'**
  String get setCdAsteroidOrb;

  /// No description provided for @setCdAsteroidConjOnly.
  ///
  /// In en, this message translates to:
  /// **'Conjunctions Only for Rim Asteroids'**
  String get setCdAsteroidConjOnly;

  /// No description provided for @setCdSecAspects.
  ///
  /// In en, this message translates to:
  /// **'4. ASPECTS, ORBS & DECLINATIONS'**
  String get setCdSecAspects;

  /// No description provided for @setCdAspectSet.
  ///
  /// In en, this message translates to:
  /// **'Aspect Tradition Set'**
  String get setCdAspectSet;

  /// No description provided for @setCdAspPtolemaic.
  ///
  /// In en, this message translates to:
  /// **'Ptolemaic (5 Major)'**
  String get setCdAspPtolemaic;

  /// No description provided for @setCdAspStandard.
  ///
  /// In en, this message translates to:
  /// **'Standard (+ Quincunx)'**
  String get setCdAspStandard;

  /// No description provided for @setCdAspModern.
  ///
  /// In en, this message translates to:
  /// **'Modern (+ 30°/45°/135°)'**
  String get setCdAspModern;

  /// No description provided for @setCdAspKepler.
  ///
  /// In en, this message translates to:
  /// **'Kepler Harmonics (Q/S/N/D)'**
  String get setCdAspKepler;

  /// No description provided for @setCdAspWholeSign.
  ///
  /// In en, this message translates to:
  /// **'Whole-Sign Hellenistic'**
  String get setCdAspWholeSign;

  /// No description provided for @setCdAspUranian.
  ///
  /// In en, this message translates to:
  /// **'Uranian Hard (8th Harmonic)'**
  String get setCdAspUranian;

  /// No description provided for @setCdOrbProfile.
  ///
  /// In en, this message translates to:
  /// **'Orb Tolerance Profile'**
  String get setCdOrbProfile;

  /// No description provided for @setCdOrbStandard.
  ///
  /// In en, this message translates to:
  /// **'Standard'**
  String get setCdOrbStandard;

  /// No description provided for @setCdOrbTight.
  ///
  /// In en, this message translates to:
  /// **'Tight (0.6×)'**
  String get setCdOrbTight;

  /// No description provided for @setCdOrbWide.
  ///
  /// In en, this message translates to:
  /// **'Wide (1.35×)'**
  String get setCdOrbWide;

  /// No description provided for @setCdOrbLuminary.
  ///
  /// In en, this message translates to:
  /// **'Luminary Boost (+2°)'**
  String get setCdOrbLuminary;

  /// No description provided for @setCdOrbMoiety.
  ///
  /// In en, this message translates to:
  /// **'Classical Moiety (Planetary Orbs)'**
  String get setCdOrbMoiety;

  /// No description provided for @setCdOrbHellenistic.
  ///
  /// In en, this message translates to:
  /// **'Hellenistic Flat 3°'**
  String get setCdOrbHellenistic;

  /// No description provided for @setCdOrbUranian.
  ///
  /// In en, this message translates to:
  /// **'Uranian Flat 1.5°'**
  String get setCdOrbUranian;

  /// No description provided for @setCdOrbCustom.
  ///
  /// In en, this message translates to:
  /// **'Custom Scale'**
  String get setCdOrbCustom;

  /// No description provided for @setCdApplyingOnly.
  ///
  /// In en, this message translates to:
  /// **'Applying Aspects Only'**
  String get setCdApplyingOnly;

  /// No description provided for @setCdApplyingOnlySub.
  ///
  /// In en, this message translates to:
  /// **'Hide separating aspects in list & analysis'**
  String get setCdApplyingOnlySub;

  /// No description provided for @setCdParallels.
  ///
  /// In en, this message translates to:
  /// **'Include Parallel & Contra-Parallel (Declination)'**
  String get setCdParallels;

  /// No description provided for @setCdSecDoctrines.
  ///
  /// In en, this message translates to:
  /// **'5. TRADITIONAL DOCTRINES & TIME-LORDS'**
  String get setCdSecDoctrines;

  /// No description provided for @setCdLotsSect.
  ///
  /// In en, this message translates to:
  /// **'Hermetic Lots Sect Rule'**
  String get setCdLotsSect;

  /// No description provided for @setCdLotsDayNight.
  ///
  /// In en, this message translates to:
  /// **'Day / Night Reverse (Valens)'**
  String get setCdLotsDayNight;

  /// No description provided for @setCdLotsAlwaysDay.
  ///
  /// In en, this message translates to:
  /// **'Always Day Formula (Ptolemy)'**
  String get setCdLotsAlwaysDay;

  /// No description provided for @setCdLotsAlwaysNight.
  ///
  /// In en, this message translates to:
  /// **'Always Night Formula'**
  String get setCdLotsAlwaysNight;

  /// No description provided for @setCdSectBoundary.
  ///
  /// In en, this message translates to:
  /// **'Sect Day / Night Boundary'**
  String get setCdSectBoundary;

  /// No description provided for @setCdSectHorizon.
  ///
  /// In en, this message translates to:
  /// **'True Horizon (ASC/DSC)'**
  String get setCdSectHorizon;

  /// No description provided for @setCdSectCivil.
  ///
  /// In en, this message translates to:
  /// **'Civil Twilight (-6°)'**
  String get setCdSectCivil;

  /// No description provided for @setCdSectWholeSign.
  ///
  /// In en, this message translates to:
  /// **'Whole-Sign 7H–12H Above'**
  String get setCdSectWholeSign;

  /// No description provided for @setCdDignitiesFirdaria.
  ///
  /// In en, this message translates to:
  /// **'Planetary Dignities & Night Firdaria Rule'**
  String get setCdDignitiesFirdaria;

  /// No description provided for @setCdRulersTraditional.
  ///
  /// In en, this message translates to:
  /// **'Traditional Rulers (7)'**
  String get setCdRulersTraditional;

  /// No description provided for @setCdRulersModern.
  ///
  /// In en, this message translates to:
  /// **'Modern Outers First'**
  String get setCdRulersModern;

  /// No description provided for @setCdRulersBoth.
  ///
  /// In en, this message translates to:
  /// **'Co-Rulership (Both)'**
  String get setCdRulersBoth;

  /// No description provided for @setCdFirdariaAbuMashar.
  ///
  /// In en, this message translates to:
  /// **'Firdaria: Abu Ma\'shar Nodes'**
  String get setCdFirdariaAbuMashar;

  /// No description provided for @setCdFirdariaBonatti.
  ///
  /// In en, this message translates to:
  /// **'Firdaria: Bonatti Variant'**
  String get setCdFirdariaBonatti;

  /// No description provided for @setCdDashaYear.
  ///
  /// In en, this message translates to:
  /// **'Vedic Dasha System & Year Length Basis'**
  String get setCdDashaYear;

  /// No description provided for @setCdVimshottari.
  ///
  /// In en, this message translates to:
  /// **'Vimshottari (120y)'**
  String get setCdVimshottari;

  /// No description provided for @setCdYogini.
  ///
  /// In en, this message translates to:
  /// **'Yogini (36y)'**
  String get setCdYogini;

  /// No description provided for @setCdYearSolar.
  ///
  /// In en, this message translates to:
  /// **'365.2422d Solar'**
  String get setCdYearSolar;

  /// No description provided for @setCdYearJulian.
  ///
  /// In en, this message translates to:
  /// **'365.25d Julian'**
  String get setCdYearJulian;

  /// No description provided for @setCdYearSidereal.
  ///
  /// In en, this message translates to:
  /// **'365.2564d Sidereal'**
  String get setCdYearSidereal;

  /// No description provided for @setCdYearSavana.
  ///
  /// In en, this message translates to:
  /// **'360d Savana'**
  String get setCdYearSavana;

  /// No description provided for @setCdModernMaster.
  ///
  /// In en, this message translates to:
  /// **'Allow modern outer planets as Master of the Nativity'**
  String get setCdModernMaster;

  /// No description provided for @setCdModernMasterSub.
  ///
  /// In en, this message translates to:
  /// **'Off by default (traditional). Allows Uranus, Neptune, and Pluto as co-rulers in Almuten, Oikodespotes, and Kurios. The Sun can never be Master.'**
  String get setCdModernMasterSub;

  /// No description provided for @setCdReadDashas.
  ///
  /// In en, this message translates to:
  /// **'Read Knowledgebase: Vimshottari & Yogini Dashas'**
  String get setCdReadDashas;

  /// No description provided for @setCdSecWheel.
  ///
  /// In en, this message translates to:
  /// **'6. WHEEL GEOMETRY & VISUAL QUIRKS'**
  String get setCdSecWheel;

  /// No description provided for @setCdLayoutStyle.
  ///
  /// In en, this message translates to:
  /// **'Chart Layout Style'**
  String get setCdLayoutStyle;

  /// No description provided for @setCdLayoutWheel.
  ///
  /// In en, this message translates to:
  /// **'Circular Wheel'**
  String get setCdLayoutWheel;

  /// No description provided for @setCdLayoutNorth.
  ///
  /// In en, this message translates to:
  /// **'North Indian Square'**
  String get setCdLayoutNorth;

  /// No description provided for @setCdLayoutSouth.
  ///
  /// In en, this message translates to:
  /// **'South Indian 4×4'**
  String get setCdLayoutSouth;

  /// No description provided for @setCdVedicSymbols.
  ///
  /// In en, this message translates to:
  /// **'Vedic Planet Symbols'**
  String get setCdVedicSymbols;

  /// No description provided for @setCdVedicAbbr.
  ///
  /// In en, this message translates to:
  /// **'Jyotish Codes (Su, Mo)'**
  String get setCdVedicAbbr;

  /// No description provided for @setCdWesternGlyphs.
  ///
  /// In en, this message translates to:
  /// **'Western Symbols (☉, ☽)'**
  String get setCdWesternGlyphs;

  /// No description provided for @setCdBothGlyphs.
  ///
  /// In en, this message translates to:
  /// **'Both (☉Su, ☽Mo)'**
  String get setCdBothGlyphs;

  /// No description provided for @setCdVargaDefault.
  ///
  /// In en, this message translates to:
  /// **'Default Vedic Varga Division (D1–D150)'**
  String get setCdVargaDefault;

  /// No description provided for @setCdReadSquare.
  ///
  /// In en, this message translates to:
  /// **'Read Knowledgebase: North & South Indian Square Charts'**
  String get setCdReadSquare;

  /// No description provided for @setCdAnchor.
  ///
  /// In en, this message translates to:
  /// **'Wheel Anchor Orientation'**
  String get setCdAnchor;

  /// No description provided for @setCdAscLeft.
  ///
  /// In en, this message translates to:
  /// **'ASC at Left (Standard)'**
  String get setCdAscLeft;

  /// No description provided for @setCdAriesLeft.
  ///
  /// In en, this message translates to:
  /// **'0° Aries at Left'**
  String get setCdAriesLeft;

  /// No description provided for @setCdMcTop.
  ///
  /// In en, this message translates to:
  /// **'MC at 12 O\'Clock'**
  String get setCdMcTop;

  /// No description provided for @setCdAscTop.
  ///
  /// In en, this message translates to:
  /// **'ASC at Top'**
  String get setCdAscTop;

  /// No description provided for @setCdSouthUp.
  ///
  /// In en, this message translates to:
  /// **'Astronomical South-Up'**
  String get setCdSouthUp;

  /// No description provided for @setCdCustomRotation.
  ///
  /// In en, this message translates to:
  /// **'Custom Rotation °'**
  String get setCdCustomRotation;

  /// No description provided for @setCdClockwise.
  ///
  /// In en, this message translates to:
  /// **'Clockwise Zodiac Direction'**
  String get setCdClockwise;

  /// No description provided for @setCdClockwiseSub.
  ///
  /// In en, this message translates to:
  /// **'Invert wheel progression so signs advance clockwise'**
  String get setCdClockwiseSub;

  /// No description provided for @setCdRingStyle.
  ///
  /// In en, this message translates to:
  /// **'Zodiac Ring Subdivisions & Style'**
  String get setCdRingStyle;

  /// No description provided for @setCdRingStandard.
  ///
  /// In en, this message translates to:
  /// **'Standard 5° Ticks'**
  String get setCdRingStandard;

  /// No description provided for @setCdRingElement.
  ///
  /// In en, this message translates to:
  /// **'Element Tints'**
  String get setCdRingElement;

  /// No description provided for @setCdRingDecans.
  ///
  /// In en, this message translates to:
  /// **'36 Decans (10°)'**
  String get setCdRingDecans;

  /// No description provided for @setCdRingBounds.
  ///
  /// In en, this message translates to:
  /// **'Egyptian Terms / Bounds'**
  String get setCdRingBounds;

  /// No description provided for @setCdRingNakshatras.
  ///
  /// In en, this message translates to:
  /// **'27 Nakshatras (13°20\')'**
  String get setCdRingNakshatras;

  /// No description provided for @setCdWhatDecans.
  ///
  /// In en, this message translates to:
  /// **'What are Decans?'**
  String get setCdWhatDecans;

  /// No description provided for @setCdDegreeFormat.
  ///
  /// In en, this message translates to:
  /// **'On-Chart Degree Format'**
  String get setCdDegreeFormat;

  /// No description provided for @setCdDegWhole.
  ///
  /// In en, this message translates to:
  /// **'15° Whole'**
  String get setCdDegWhole;

  /// No description provided for @setCdDegDecimal.
  ///
  /// In en, this message translates to:
  /// **'15.50° Decimal'**
  String get setCdDegDecimal;

  /// No description provided for @setCdShowAspectLines.
  ///
  /// In en, this message translates to:
  /// **'Show Aspect Lines on New Charts'**
  String get setCdShowAspectLines;

  /// No description provided for @setCdShowLots.
  ///
  /// In en, this message translates to:
  /// **'Show Hermetic Lots on New Charts'**
  String get setCdShowLots;

  /// No description provided for @setCdShowTransits.
  ///
  /// In en, this message translates to:
  /// **'Show Transits by Default on Natal Charts'**
  String get setCdShowTransits;

  /// No description provided for @setCdShowTransitsSub.
  ///
  /// In en, this message translates to:
  /// **'Off by default so natal charts open clean; toggle Transits anytime on the chart.'**
  String get setCdShowTransitsSub;

  /// No description provided for @setCdShowDegreeRuler.
  ///
  /// In en, this message translates to:
  /// **'Show On-Chart Degree Indicators & Ruler'**
  String get setCdShowDegreeRuler;

  /// No description provided for @setCdShowNakshatras.
  ///
  /// In en, this message translates to:
  /// **'Show 27 Nakshatra Boundaries & Pictograms'**
  String get setCdShowNakshatras;

  /// No description provided for @setCdShowNakshatrasSub.
  ///
  /// In en, this message translates to:
  /// **'Draws exact 13°20\' Nakshatra sectors and pictograms on Circular, North, and South charts.'**
  String get setCdShowNakshatrasSub;

  /// No description provided for @setCdShowRetro.
  ///
  /// In en, this message translates to:
  /// **'Show Retrograde (℞) Badge on Wheel'**
  String get setCdShowRetro;

  /// No description provided for @setCdShowOob.
  ///
  /// In en, this message translates to:
  /// **'Show Out-of-Bounds (⁺) Badge on Wheel'**
  String get setCdShowOob;

  /// No description provided for @setCdShowKarakas.
  ///
  /// In en, this message translates to:
  /// **'Show Jaimini Karaka Badges (AK … DK) on Wheel'**
  String get setCdShowKarakas;

  /// No description provided for @setCdShowKarakasSub.
  ///
  /// In en, this message translates to:
  /// **'Atmakaraka, Darakaraka and the rest, ranked on sidereal degrees. Tap a planet to read about its role.'**
  String get setCdShowKarakasSub;

  /// No description provided for @setCdKarakaEight.
  ///
  /// In en, this message translates to:
  /// **'Eight Karakas (Rank Rahu Too)'**
  String get setCdKarakaEight;

  /// No description provided for @setCdKarakaEightSub.
  ///
  /// In en, this message translates to:
  /// **'Off: seven karakas, Sun to Saturn. On: eight, with Rahu ranked on its degrees counted back from the end of its sign, adding the Pitrikaraka (father).'**
  String get setCdKarakaEightSub;

  /// No description provided for @chartKarakasChip.
  ///
  /// In en, this message translates to:
  /// **'Karakas'**
  String get chartKarakasChip;

  /// No description provided for @setCdShowArabicParts.
  ///
  /// In en, this message translates to:
  /// **'Show Arabic Parts Catalog by Default'**
  String get setCdShowArabicParts;

  /// No description provided for @setCdShowArabicPartsSub.
  ///
  /// In en, this message translates to:
  /// **'Off by default so charts stay clean; toggle per chart anytime in Lots.'**
  String get setCdShowArabicPartsSub;

  /// No description provided for @setCdShowStars.
  ///
  /// In en, this message translates to:
  /// **'Show Fixed Stars on New Charts'**
  String get setCdShowStars;

  /// No description provided for @setCdShowStarsSub.
  ///
  /// In en, this message translates to:
  /// **'Off by default; enable Fixed Stars anytime from the Stars tab or menu.'**
  String get setCdShowStarsSub;

  /// No description provided for @setCdStarCatalog.
  ///
  /// In en, this message translates to:
  /// **'Default Fixed Star Catalog'**
  String get setCdStarCatalog;

  /// No description provided for @setCdStarsRoyal.
  ///
  /// In en, this message translates to:
  /// **'Royal 4'**
  String get setCdStarsRoyal;

  /// No description provided for @setCdStarsBehenian.
  ///
  /// In en, this message translates to:
  /// **'Behenian 15'**
  String get setCdStarsBehenian;

  /// No description provided for @setCdStarsMajor.
  ///
  /// In en, this message translates to:
  /// **'Major 30'**
  String get setCdStarsMajor;

  /// No description provided for @setCdStarsAll.
  ///
  /// In en, this message translates to:
  /// **'All Stars'**
  String get setCdStarsAll;

  /// No description provided for @setCdStarsConjOnly.
  ///
  /// In en, this message translates to:
  /// **'Fixed Stars: Conjunctions Only by Default'**
  String get setCdStarsConjOnly;

  /// No description provided for @setCdStarsConjOnlySub.
  ///
  /// In en, this message translates to:
  /// **'Show only stars tightly conjunct a natal planet or angle within orb.'**
  String get setCdStarsConjOnlySub;

  /// No description provided for @setCdSecWorkflow.
  ///
  /// In en, this message translates to:
  /// **'7. WORKFLOW & INVESTIGATOR PROFILE'**
  String get setCdSecWorkflow;

  /// No description provided for @setCdTimePrecision.
  ///
  /// In en, this message translates to:
  /// **'Default Birth Time Precision'**
  String get setCdTimePrecision;

  /// No description provided for @setCdTimelineSpan.
  ///
  /// In en, this message translates to:
  /// **'Default Embedded Timeline Span'**
  String get setCdTimelineSpan;

  /// No description provided for @setCdSpan5y.
  ///
  /// In en, this message translates to:
  /// **'±5Y Horizon'**
  String get setCdSpan5y;

  /// No description provided for @setCdSpan120y.
  ///
  /// In en, this message translates to:
  /// **'120Y Cycle Map'**
  String get setCdSpan120y;

  /// No description provided for @setCdSetupProfile.
  ///
  /// In en, this message translates to:
  /// **'Set Up Investigator Profile'**
  String get setCdSetupProfile;

  /// No description provided for @setCdLinkNatal.
  ///
  /// In en, this message translates to:
  /// **'Link or create your personal natal chart case'**
  String get setCdLinkNatal;

  /// No description provided for @setCdResetAll.
  ///
  /// In en, this message translates to:
  /// **'Reset All Chart Defaults to Standard'**
  String get setCdResetAll;

  /// No description provided for @toolObsVargaFlips.
  ///
  /// In en, this message translates to:
  /// **'{count} cusp/planet flips across {vargas}'**
  String toolObsVargaFlips(Object count, Object vargas);

  /// No description provided for @toolObsVargaMatrix.
  ///
  /// In en, this message translates to:
  /// **'22-Varga Lagna & Domain Matrix ({count})'**
  String toolObsVargaMatrix(Object count);

  /// No description provided for @toolObsCliSquareGrid.
  ///
  /// In en, this message translates to:
  /// **'{varga} CLI Square Reference Grid'**
  String toolObsCliSquareGrid(Object varga);

  /// No description provided for @toolObsChartStyle.
  ///
  /// In en, this message translates to:
  /// **'Chart Style:'**
  String get toolObsChartStyle;

  /// No description provided for @toolObsNorthSq.
  ///
  /// In en, this message translates to:
  /// **'North Sq'**
  String get toolObsNorthSq;

  /// No description provided for @toolObsSouthSq.
  ///
  /// In en, this message translates to:
  /// **'South Sq'**
  String get toolObsSouthSq;

  /// No description provided for @toolObsDetectsSignBoundaryFlipsInFastVargasD60D150.
  ///
  /// In en, this message translates to:
  /// **'Detects sign boundary flips in fast Vargas (D60–D150)'**
  String get toolObsDetectsSignBoundaryFlipsInFastVargasD60D150;

  /// No description provided for @toolObsNoTSensitivityFlipsDetectedYetForTheActiveOf.
  ///
  /// In en, this message translates to:
  /// **'No ±Δt sensitivity flips detected yet for the active offsets.'**
  String get toolObsNoTSensitivityFlipsDetectedYetForTheActiveOf;

  /// No description provided for @toolObsTSec.
  ///
  /// In en, this message translates to:
  /// **'Δt (sec)'**
  String get toolObsTSec;

  /// No description provided for @toolObsShifted.
  ///
  /// In en, this message translates to:
  /// **'Shifted'**
  String get toolObsShifted;

  /// No description provided for @toolObsSanskritDomain.
  ///
  /// In en, this message translates to:
  /// **'Sanskrit / Domain'**
  String get toolObsSanskritDomain;

  /// No description provided for @toolObsLagnaSign.
  ///
  /// In en, this message translates to:
  /// **'Lagna Sign'**
  String get toolObsLagnaSign;

  /// No description provided for @chartNoLocationGeneralSky.
  ///
  /// In en, this message translates to:
  /// **'No location — general sky'**
  String get chartNoLocationGeneralSky;

  /// No description provided for @chartBirthMoment.
  ///
  /// In en, this message translates to:
  /// **'Birth: {moment}'**
  String chartBirthMoment(String moment);

  /// No description provided for @chartOuterRingAction.
  ///
  /// In en, this message translates to:
  /// **'Outer ring'**
  String get chartOuterRingAction;

  /// No description provided for @chartSaveAsTab.
  ///
  /// In en, this message translates to:
  /// **'Save as tab'**
  String get chartSaveAsTab;

  /// No description provided for @chartNewTab.
  ///
  /// In en, this message translates to:
  /// **'New tab'**
  String get chartNewTab;

  /// No description provided for @chartNoHouses.
  ///
  /// In en, this message translates to:
  /// **'No houses'**
  String get chartNoHouses;

  /// No description provided for @chartDaySect.
  ///
  /// In en, this message translates to:
  /// **'Day sect'**
  String get chartDaySect;

  /// No description provided for @chartNightSect.
  ///
  /// In en, this message translates to:
  /// **'Night sect'**
  String get chartNightSect;

  /// No description provided for @chartSavedChart.
  ///
  /// In en, this message translates to:
  /// **'Saved chart'**
  String get chartSavedChart;

  /// No description provided for @chartTapToManage.
  ///
  /// In en, this message translates to:
  /// **'{status}. Tap to manage.'**
  String chartTapToManage(String status);

  /// No description provided for @chartManageSavedChart.
  ///
  /// In en, this message translates to:
  /// **'Manage saved chart'**
  String get chartManageSavedChart;

  /// No description provided for @chartSaveChart.
  ///
  /// In en, this message translates to:
  /// **'Save chart'**
  String get chartSaveChart;

  /// No description provided for @chartWindingOverlay.
  ///
  /// In en, this message translates to:
  /// **'WINDING {body} ({direction} • {delta}°)'**
  String chartWindingOverlay(String body, String direction, String delta);

  /// No description provided for @chartWindingForward.
  ///
  /// In en, this message translates to:
  /// **'FORWARD'**
  String get chartWindingForward;

  /// No description provided for @chartWindingBackward.
  ///
  /// In en, this message translates to:
  /// **'BACKWARD'**
  String get chartWindingBackward;

  /// No description provided for @chartWindingHint.
  ///
  /// In en, this message translates to:
  /// **'Smooth watch-hand winding · Houses normalize on release'**
  String get chartWindingHint;

  /// No description provided for @chartSpeed.
  ///
  /// In en, this message translates to:
  /// **'Speed {value}°/d'**
  String chartSpeed(String value);

  /// No description provided for @chartCloseInspector.
  ///
  /// In en, this message translates to:
  /// **'Close inspector'**
  String get chartCloseInspector;

  /// No description provided for @chartUncertaintyChip.
  ///
  /// In en, this message translates to:
  /// **'UNCERTAINTY ±{deg}°'**
  String chartUncertaintyChip(String deg);

  /// No description provided for @chartSignsChip.
  ///
  /// In en, this message translates to:
  /// **'SIGNS: {signs}'**
  String chartSignsChip(String signs);

  /// No description provided for @chartRetrogradeBadge.
  ///
  /// In en, this message translates to:
  /// **'RETROGRADE ℞'**
  String get chartRetrogradeBadge;

  /// No description provided for @chartRetrogradeSummary.
  ///
  /// In en, this message translates to:
  /// **'Apparent backward motion from Earth-planet orbital parallax (dλ/dt < 0).'**
  String get chartRetrogradeSummary;

  /// No description provided for @chartOobBadge.
  ///
  /// In en, this message translates to:
  /// **'OUT OF BOUNDS'**
  String get chartOobBadge;

  /// No description provided for @chartOobSummary.
  ///
  /// In en, this message translates to:
  /// **'Declination exceeds Earth’s ±23.44° solstice obliquity due to orbital inclination.'**
  String get chartOobSummary;

  /// No description provided for @chartActiveMahadasha.
  ///
  /// In en, this message translates to:
  /// **'ACTIVE MAHADASHA'**
  String get chartActiveMahadasha;

  /// No description provided for @chartActiveAntardasha.
  ///
  /// In en, this message translates to:
  /// **'ACTIVE ANTARDASHA'**
  String get chartActiveAntardasha;

  /// No description provided for @chartActivePratyantardasha.
  ///
  /// In en, this message translates to:
  /// **'ACTIVE PRATYANTARDASHA'**
  String get chartActivePratyantardasha;

  /// No description provided for @chartPhaseSummary.
  ///
  /// In en, this message translates to:
  /// **'Laminar One optical phase & illumination.'**
  String get chartPhaseSummary;

  /// No description provided for @chartApparentMag.
  ///
  /// In en, this message translates to:
  /// **'Apparent mag: {value}'**
  String chartApparentMag(String value);

  /// No description provided for @chartGeocentricDist.
  ///
  /// In en, this message translates to:
  /// **'Geocentric dist: {value} AU'**
  String chartGeocentricDist(String value);

  /// No description provided for @chartApsisSummary.
  ///
  /// In en, this message translates to:
  /// **'Live Keplerian orbital distance position between closest apsis (Periapsis/Perigee) and farthest apsis (Apoapsis/Apogee).'**
  String get chartApsisSummary;

  /// No description provided for @chartSeasonSummary.
  ///
  /// In en, this message translates to:
  /// **'Computed live from Laminar One J2000 equatorial vectors + IAU/NASA spin-pole orientation.'**
  String get chartSeasonSummary;

  /// No description provided for @chartNasaScience.
  ///
  /// In en, this message translates to:
  /// **'NASA {body} Science'**
  String chartNasaScience(String body);

  /// No description provided for @chartNasaScienceSummary.
  ///
  /// In en, this message translates to:
  /// **'View Full-HD NASA imagery, physical orbital stats, and reference links for {body}.'**
  String chartNasaScienceSummary(String body);

  /// No description provided for @chartActualSkyNotDefined.
  ///
  /// In en, this message translates to:
  /// **'Sign, decan, nakshatra and dignity are not defined in Actual-Sky mode.'**
  String get chartActualSkyNotDefined;

  /// No description provided for @chartDecanPill.
  ///
  /// In en, this message translates to:
  /// **'Decan {roman} ({ruler})'**
  String chartDecanPill(String roman, String ruler);

  /// No description provided for @chartJumpDignities.
  ///
  /// In en, this message translates to:
  /// **'Dignities'**
  String get chartJumpDignities;

  /// No description provided for @chartJumpAntiscia.
  ///
  /// In en, this message translates to:
  /// **'Antiscia'**
  String get chartJumpAntiscia;

  /// No description provided for @chartJumpMaster.
  ///
  /// In en, this message translates to:
  /// **'Master of Nativity'**
  String get chartJumpMaster;

  /// No description provided for @chartAspectsToBody.
  ///
  /// In en, this message translates to:
  /// **'ASPECTS TO BODY'**
  String get chartAspectsToBody;

  /// No description provided for @chartStepBackward.
  ///
  /// In en, this message translates to:
  /// **'Step chart backward'**
  String get chartStepBackward;

  /// No description provided for @chartWoundBackwardTo.
  ///
  /// In en, this message translates to:
  /// **'Wound backward to {moment}'**
  String chartWoundBackwardTo(String moment);

  /// No description provided for @chartStepForward.
  ///
  /// In en, this message translates to:
  /// **'Step chart forward'**
  String get chartStepForward;

  /// No description provided for @chartWoundForwardTo.
  ///
  /// In en, this message translates to:
  /// **'Wound forward to {moment}'**
  String chartWoundForwardTo(String moment);

  /// No description provided for @setCdTagBodies.
  ///
  /// In en, this message translates to:
  /// **'{count} bodies'**
  String setCdTagBodies(int count);

  /// No description provided for @setCdCustomShift.
  ///
  /// In en, this message translates to:
  /// **'Custom Zodiac Shift: {deg}°'**
  String setCdCustomShift(String deg);

  /// No description provided for @setCdElevation.
  ///
  /// In en, this message translates to:
  /// **'Observer Elevation Above Sea Level: {m} m'**
  String setCdElevation(String m);

  /// No description provided for @setCdHarmonic.
  ///
  /// In en, this message translates to:
  /// **'Harmonic Chart Multiplier: H{h}'**
  String setCdHarmonic(String h);

  /// No description provided for @setCdSecBodies.
  ///
  /// In en, this message translates to:
  /// **'3. CELESTIAL BODIES & ODD POINTS ({count} ACTIVE)'**
  String setCdSecBodies(int count);

  /// No description provided for @setCdOrbMultiplier.
  ///
  /// In en, this message translates to:
  /// **'Custom Orb Multiplier: {x}×'**
  String setCdOrbMultiplier(String x);

  /// No description provided for @setCdParallelsSub.
  ///
  /// In en, this message translates to:
  /// **'Detects declination matches within ±{deg}°'**
  String setCdParallelsSub(String deg);

  /// No description provided for @setCdWheelOffset.
  ///
  /// In en, this message translates to:
  /// **'Custom Wheel Offset: {deg}°'**
  String setCdWheelOffset(String deg);

  /// No description provided for @setCdSpread.
  ///
  /// In en, this message translates to:
  /// **'Planet Anti-Collision Spread: {deg}°'**
  String setCdSpread(String deg);

  /// No description provided for @setCdStarOrb.
  ///
  /// In en, this message translates to:
  /// **'Fixed Star Orb: {deg}°'**
  String setCdStarOrb(String deg);

  /// No description provided for @setCdPrecExact.
  ///
  /// In en, this message translates to:
  /// **'EXACT'**
  String get setCdPrecExact;

  /// No description provided for @setCdPrecNoon.
  ///
  /// In en, this message translates to:
  /// **'NOON'**
  String get setCdPrecNoon;

  /// No description provided for @setCdPrecSunrise.
  ///
  /// In en, this message translates to:
  /// **'SUNRISE'**
  String get setCdPrecSunrise;

  /// No description provided for @setCdPrecUnknown.
  ///
  /// In en, this message translates to:
  /// **'UNKNOWN'**
  String get setCdPrecUnknown;

  /// No description provided for @setCdInvestigator.
  ///
  /// In en, this message translates to:
  /// **'Investigator: {name}'**
  String setCdInvestigator(String name);

  /// No description provided for @setCdTradition.
  ///
  /// In en, this message translates to:
  /// **'Tradition: {name}'**
  String setCdTradition(String name);

  /// No description provided for @featTsQuickTitle.
  ///
  /// In en, this message translates to:
  /// **'{code} Sky Timeline'**
  String featTsQuickTitle(Object code);

  /// No description provided for @featTsSelectCity.
  ///
  /// In en, this message translates to:
  /// **'Select Observer City'**
  String get featTsSelectCity;

  /// No description provided for @featTsSearchCity.
  ///
  /// In en, this message translates to:
  /// **'Search city'**
  String get featTsSearchCity;

  /// No description provided for @featTsNoCities.
  ///
  /// In en, this message translates to:
  /// **'No matching cities found'**
  String get featTsNoCities;

  /// No description provided for @featTsUnknown.
  ///
  /// In en, this message translates to:
  /// **'Unknown'**
  String get featTsUnknown;

  /// No description provided for @featTsCustomTitleDefault.
  ///
  /// In en, this message translates to:
  /// **'Custom Sky Timeline'**
  String get featTsCustomTitleDefault;

  /// No description provided for @featTsCustomSpanTitle.
  ///
  /// In en, this message translates to:
  /// **'Custom Timeline Span'**
  String get featTsCustomSpanTitle;

  /// No description provided for @featTsCustomHelp.
  ///
  /// In en, this message translates to:
  /// **'Enter ISO dates (2026-01-01), BCE years (500 BCE or -0499-01-01), whole years (1969), JD (2451545), or \"now\".'**
  String get featTsCustomHelp;

  /// No description provided for @featTsTimelineTitle.
  ///
  /// In en, this message translates to:
  /// **'Timeline Title'**
  String get featTsTimelineTitle;

  /// No description provided for @featTsStartDate.
  ///
  /// In en, this message translates to:
  /// **'Start Date / Epoch'**
  String get featTsStartDate;

  /// No description provided for @featTsStartHint.
  ///
  /// In en, this message translates to:
  /// **'e.g. 500 BCE or 2020-01-01'**
  String get featTsStartHint;

  /// No description provided for @featTsEndDate.
  ///
  /// In en, this message translates to:
  /// **'End Date / Epoch'**
  String get featTsEndDate;

  /// No description provided for @featTsEndHint.
  ///
  /// In en, this message translates to:
  /// **'e.g. 2026-01-01 or now'**
  String get featTsEndHint;

  /// No description provided for @featTsParseError.
  ///
  /// In en, this message translates to:
  /// **'Could not parse one or both dates. Try YYYY-MM-DD or \"500 BCE\".'**
  String get featTsParseError;

  /// No description provided for @featTsDatesMustDiffer.
  ///
  /// In en, this message translates to:
  /// **'Start and end dates must differ.'**
  String get featTsDatesMustDiffer;

  /// No description provided for @featTsCustomSpan.
  ///
  /// In en, this message translates to:
  /// **'Custom Span'**
  String get featTsCustomSpan;

  /// No description provided for @featTsApplySpan.
  ///
  /// In en, this message translates to:
  /// **'Apply Span'**
  String get featTsApplySpan;

  /// No description provided for @featTsPresetYearTitle.
  ///
  /// In en, this message translates to:
  /// **'Current Year Overview'**
  String get featTsPresetYearTitle;

  /// No description provided for @featTsPresetYearSub.
  ///
  /// In en, this message translates to:
  /// **'All solar ingresses, stations, and Full/New Moons'**
  String get featTsPresetYearSub;

  /// No description provided for @featTsPresetLunationTitle.
  ///
  /// In en, this message translates to:
  /// **'Lunation Window (32 Days)'**
  String get featTsPresetLunationTitle;

  /// No description provided for @featTsPresetLunationSub.
  ///
  /// In en, this message translates to:
  /// **'Full synodic lunar cycle around scrubbed date'**
  String get featTsPresetLunationSub;

  /// No description provided for @featTsPresetDecadeTitle.
  ///
  /// In en, this message translates to:
  /// **'Decade Overview (10 Years)'**
  String get featTsPresetDecadeTitle;

  /// No description provided for @featTsPresetDecadeSub.
  ///
  /// In en, this message translates to:
  /// **'Outer planet ingresses and major conjunctions'**
  String get featTsPresetDecadeSub;

  /// No description provided for @featTsPresetCenturyTitle.
  ///
  /// In en, this message translates to:
  /// **'Century Sweeper (100 Years)'**
  String get featTsPresetCenturyTitle;

  /// No description provided for @featTsPresetCenturySub.
  ///
  /// In en, this message translates to:
  /// **'Long-wave secular Jupiter-Saturn-Pluto cycles'**
  String get featTsPresetCenturySub;

  /// No description provided for @featTsPresetSaturnTitle.
  ///
  /// In en, this message translates to:
  /// **'Saturn Return Window'**
  String get featTsPresetSaturnTitle;

  /// No description provided for @featTsPresetSaturnSub.
  ///
  /// In en, this message translates to:
  /// **'Biwheel reference at {anchor} across ~29.5y cycle'**
  String featTsPresetSaturnSub(Object anchor);

  /// No description provided for @featTsPresetHorizonTitle.
  ///
  /// In en, this message translates to:
  /// **'Transit Horizon (±5Y Centered)'**
  String get featTsPresetHorizonTitle;

  /// No description provided for @featTsPresetHorizonSub.
  ///
  /// In en, this message translates to:
  /// **'Symmetric orbital window around current sky without countdown framing'**
  String get featTsPresetHorizonSub;

  /// No description provided for @featTsPresetFullTitle.
  ///
  /// In en, this message translates to:
  /// **'Full DE441 Ephemeris (~30,000 Years)'**
  String get featTsPresetFullTitle;

  /// No description provided for @featTsPresetFullSub.
  ///
  /// In en, this message translates to:
  /// **'Explore the entire JPL DE441 deep-time horizon'**
  String get featTsPresetFullSub;

  /// No description provided for @featTsAnchorCase.
  ///
  /// In en, this message translates to:
  /// **'case chart'**
  String get featTsAnchorCase;

  /// No description provided for @featTsAnchorJd.
  ///
  /// In en, this message translates to:
  /// **'scrubbed JD'**
  String get featTsAnchorJd;

  /// No description provided for @featTsAutoTimelines.
  ///
  /// In en, this message translates to:
  /// **'AUTO-GENERATED TIMELINES'**
  String get featTsAutoTimelines;

  /// No description provided for @featTsCaseMaps.
  ///
  /// In en, this message translates to:
  /// **'CASE ORBITAL CYCLE MAPS'**
  String get featTsCaseMaps;

  /// No description provided for @featTsCaseMapTitle.
  ///
  /// In en, this message translates to:
  /// **'{title} — 120Y Orbital Cycle Map'**
  String featTsCaseMapTitle(Object title);

  /// No description provided for @featTsCaseMapSub.
  ///
  /// In en, this message translates to:
  /// **'Scrub with case chart pinned on outer wheel'**
  String get featTsCaseMapSub;

  /// No description provided for @featTsLocation.
  ///
  /// In en, this message translates to:
  /// **'Location'**
  String get featTsLocation;

  /// No description provided for @featTsGeneralSky.
  ///
  /// In en, this message translates to:
  /// **'General Sky'**
  String get featTsGeneralSky;

  /// No description provided for @featTsTitle.
  ///
  /// In en, this message translates to:
  /// **'Time Scrubber'**
  String get featTsTitle;

  /// No description provided for @featTsApply.
  ///
  /// In en, this message translates to:
  /// **'APPLY'**
  String get featTsApply;

  /// No description provided for @featTsOpenChart.
  ///
  /// In en, this message translates to:
  /// **'Open full chart at scrubbed time'**
  String get featTsOpenChart;

  /// No description provided for @featTsLocationChip.
  ///
  /// In en, this message translates to:
  /// **'Location: {place}'**
  String featTsLocationChip(Object place);

  /// No description provided for @featTsCity.
  ///
  /// In en, this message translates to:
  /// **'City'**
  String get featTsCity;

  /// No description provided for @featTsHouseSystem.
  ///
  /// In en, this message translates to:
  /// **'House System'**
  String get featTsHouseSystem;

  /// No description provided for @featTsWholeSign.
  ///
  /// In en, this message translates to:
  /// **'Whole Sign (W)'**
  String get featTsWholeSign;

  /// No description provided for @featTsEqual.
  ///
  /// In en, this message translates to:
  /// **'Equal (E)'**
  String get featTsEqual;

  /// No description provided for @featTsHouses.
  ///
  /// In en, this message translates to:
  /// **'Houses: {hsys}'**
  String featTsHouses(Object hsys);

  /// No description provided for @featTsAuto.
  ///
  /// In en, this message translates to:
  /// **'Auto'**
  String get featTsAuto;

  /// No description provided for @featTsQuickSpan.
  ///
  /// In en, this message translates to:
  /// **'Quick span preset {code}'**
  String featTsQuickSpan(Object code);

  /// No description provided for @featTsLocatedDial.
  ///
  /// In en, this message translates to:
  /// **'LOCATED DIAL'**
  String get featTsLocatedDial;

  /// No description provided for @featTsHouselessSky.
  ///
  /// In en, this message translates to:
  /// **'HOUSELESS SKY'**
  String get featTsHouselessSky;

  /// No description provided for @featTsAspectsOn.
  ///
  /// In en, this message translates to:
  /// **'ASPECTS ON'**
  String get featTsAspectsOn;

  /// No description provided for @featTsAspectsOff.
  ///
  /// In en, this message translates to:
  /// **'ASPECTS OFF'**
  String get featTsAspectsOff;

  /// No description provided for @featTsScrubHint.
  ///
  /// In en, this message translates to:
  /// **'Scrub timeline to inspect planetary telemetry'**
  String get featTsScrubHint;

  /// No description provided for @featTsTelemetry.
  ///
  /// In en, this message translates to:
  /// **'TIMELINE TELEMETRY'**
  String get featTsTelemetry;

  /// No description provided for @featTsRelevant.
  ///
  /// In en, this message translates to:
  /// **'RELEVANT TRANSITS & ASPECTS'**
  String get featTsRelevant;

  /// No description provided for @featTsBodies.
  ///
  /// In en, this message translates to:
  /// **'BODIES'**
  String get featTsBodies;

  /// No description provided for @featTsHouseAbbr.
  ///
  /// In en, this message translates to:
  /// **'H{n}'**
  String featTsHouseAbbr(Object n);

  /// No description provided for @featTsCrossAspects.
  ///
  /// In en, this message translates to:
  /// **'CROSS-ASPECTS TO REFERENCE'**
  String get featTsCrossAspects;

  /// No description provided for @featTsActiveAspects.
  ///
  /// In en, this message translates to:
  /// **'ACTIVE ASPECTS ({count})'**
  String featTsActiveAspects(int count);

  /// No description provided for @featTsRefConnector.
  ///
  /// In en, this message translates to:
  /// **'ref '**
  String get featTsRefConnector;

  /// No description provided for @shellCrashPrompt.
  ///
  /// In en, this message translates to:
  /// **'{count, plural, =1{PARABOLA ran into a problem last time.} other{PARABOLA ran into {count} problems last time.}}'**
  String shellCrashPrompt(int count);

  /// No description provided for @shellReport.
  ///
  /// In en, this message translates to:
  /// **'Report'**
  String get shellReport;

  /// No description provided for @shellNoChartMatches.
  ///
  /// In en, this message translates to:
  /// **'No saved chart matches \"{query}\".'**
  String shellNoChartMatches(String query);

  /// No description provided for @shellAttachFileTitle.
  ///
  /// In en, this message translates to:
  /// **'Attach Received File to Case'**
  String get shellAttachFileTitle;

  /// No description provided for @shellAttachCreateNewCase.
  ///
  /// In en, this message translates to:
  /// **'Create new Case for this file'**
  String get shellAttachCreateNewCase;

  /// No description provided for @shellAttachNewCaseTitle.
  ///
  /// In en, this message translates to:
  /// **'New Case Title'**
  String get shellAttachNewCaseTitle;

  /// No description provided for @shellAttachNewCaseHint.
  ///
  /// In en, this message translates to:
  /// **'e.g. Incoming Evidence'**
  String get shellAttachNewCaseHint;

  /// No description provided for @shellAttachTargetCase.
  ///
  /// In en, this message translates to:
  /// **'Target Case'**
  String get shellAttachTargetCase;

  /// No description provided for @shellAttachCaption.
  ///
  /// In en, this message translates to:
  /// **'Caption (optional)'**
  String get shellAttachCaption;

  /// No description provided for @shellAttach.
  ///
  /// In en, this message translates to:
  /// **'Attach'**
  String get shellAttach;

  /// No description provided for @shellAttachedToCase.
  ///
  /// In en, this message translates to:
  /// **'Attached \"{file}\" to case'**
  String shellAttachedToCase(String file);

  /// No description provided for @shellThisCase.
  ///
  /// In en, this message translates to:
  /// **'this case'**
  String get shellThisCase;

  /// No description provided for @shellMoveCaseToBinTitle.
  ///
  /// In en, this message translates to:
  /// **'Move \"{title}\" to Recovery Bin?'**
  String shellMoveCaseToBinTitle(String title);

  /// No description provided for @shellMoveCaseToBinMessage.
  ///
  /// In en, this message translates to:
  /// **'This case and its charts, notes, ZR pages, and media will be moved to the Recovery Bin so you can restore them anytime.'**
  String get shellMoveCaseToBinMessage;

  /// No description provided for @shellCouldNotDeleteCase.
  ///
  /// In en, this message translates to:
  /// **'Could not delete case: {error}'**
  String shellCouldNotDeleteCase(String error);

  /// No description provided for @shellMovedCaseToBin.
  ///
  /// In en, this message translates to:
  /// **'Moved \"{title}\" to Recovery Bin.'**
  String shellMovedCaseToBin(String title);

  /// No description provided for @shellUndo.
  ///
  /// In en, this message translates to:
  /// **'UNDO'**
  String get shellUndo;

  /// No description provided for @shellAppearanceTooltip.
  ///
  /// In en, this message translates to:
  /// **'Appearance, Accessibility & Advanced'**
  String get shellAppearanceTooltip;

  /// No description provided for @shellDiagnosticsTooltip.
  ///
  /// In en, this message translates to:
  /// **'System Diagnostics & Intent Bus'**
  String get shellDiagnosticsTooltip;

  /// No description provided for @shellMoreOptionsTooltip.
  ///
  /// In en, this message translates to:
  /// **'More Options & Lenses'**
  String get shellMoreOptionsTooltip;

  /// No description provided for @shellMenuCreateShare.
  ///
  /// In en, this message translates to:
  /// **'Create & Share: Stickers, Videos, Posts'**
  String get shellMenuCreateShare;

  /// No description provided for @shellMenuReportProblem.
  ///
  /// In en, this message translates to:
  /// **'Report a Problem'**
  String get shellMenuReportProblem;

  /// No description provided for @shellSupportParabola.
  ///
  /// In en, this message translates to:
  /// **'Support PARABOLA'**
  String get shellSupportParabola;

  /// No description provided for @shellMenuQrImport.
  ///
  /// In en, this message translates to:
  /// **'Scan or Import Chart QR'**
  String get shellMenuQrImport;

  /// No description provided for @shellMenuMassImport.
  ///
  /// In en, this message translates to:
  /// **'Import Chart Files'**
  String get shellMenuMassImport;

  /// No description provided for @shellMenuCast.
  ///
  /// In en, this message translates to:
  /// **'Cast / Wide TV Stage'**
  String get shellMenuCast;

  /// No description provided for @shellMenuWallpaper.
  ///
  /// In en, this message translates to:
  /// **'Chart Wallpaper & Glass'**
  String get shellMenuWallpaper;

  /// No description provided for @shellMenuContribute.
  ///
  /// In en, this message translates to:
  /// **'Contribute to KB'**
  String get shellMenuContribute;

  /// No description provided for @shellMenuBackup.
  ///
  /// In en, this message translates to:
  /// **'Vault Backup & Sync'**
  String get shellMenuBackup;

  /// No description provided for @shellRecoveryBin.
  ///
  /// In en, this message translates to:
  /// **'Recovery Bin'**
  String get shellRecoveryBin;

  /// No description provided for @shellMenuThemes.
  ///
  /// In en, this message translates to:
  /// **'Themes & Accessibility'**
  String get shellMenuThemes;

  /// No description provided for @shellMenuDisableMultiTab.
  ///
  /// In en, this message translates to:
  /// **'Disable Multi-Tab Browser'**
  String get shellMenuDisableMultiTab;

  /// No description provided for @shellMenuEnableMultiTab.
  ///
  /// In en, this message translates to:
  /// **'Enable Multi-Tab Browser'**
  String get shellMenuEnableMultiTab;

  /// No description provided for @shellMenuNewDesktopWindow.
  ///
  /// In en, this message translates to:
  /// **'New Desktop Window'**
  String get shellMenuNewDesktopWindow;

  /// No description provided for @shellMenuIntentBus.
  ///
  /// In en, this message translates to:
  /// **'Aphelion Intent Bus'**
  String get shellMenuIntentBus;

  /// No description provided for @shellEmptyVaultTitle.
  ///
  /// In en, this message translates to:
  /// **'Your PARABOLA Vault is Empty'**
  String get shellEmptyVaultTitle;

  /// No description provided for @shellEmptyVaultBody.
  ///
  /// In en, this message translates to:
  /// **'Create your first natal, event, relationship, or investigation chart — or restore from a .parabola-backup archive.'**
  String get shellEmptyVaultBody;

  /// No description provided for @shellCreateFirstChart.
  ///
  /// In en, this message translates to:
  /// **'Create First Chart'**
  String get shellCreateFirstChart;

  /// No description provided for @shellRestoreBackup.
  ///
  /// In en, this message translates to:
  /// **'Restore Backup'**
  String get shellRestoreBackup;

  /// No description provided for @shellSetUpProfile.
  ///
  /// In en, this message translates to:
  /// **'Set Up Investigator Profile'**
  String get shellSetUpProfile;

  /// No description provided for @shellImportRivalCharts.
  ///
  /// In en, this message translates to:
  /// **'Import Rival Charts'**
  String get shellImportRivalCharts;

  /// No description provided for @shellNoCasesMatch.
  ///
  /// In en, this message translates to:
  /// **'No cases match \"{query}\".'**
  String shellNoCasesMatch(String query);

  /// No description provided for @shellNavNow.
  ///
  /// In en, this message translates to:
  /// **'Now'**
  String get shellNavNow;

  /// No description provided for @shellNewCaseTooltip.
  ///
  /// In en, this message translates to:
  /// **'New case'**
  String get shellNewCaseTooltip;

  /// No description provided for @shellContributeEntry.
  ///
  /// In en, this message translates to:
  /// **'Contribute Knowledge Entry'**
  String get shellContributeEntry;

  /// No description provided for @shellKbArticlesLenses.
  ///
  /// In en, this message translates to:
  /// **'Articles & Lenses'**
  String get shellKbArticlesLenses;

  /// No description provided for @caseImportNativeMissing.
  ///
  /// In en, this message translates to:
  /// **'Native astrology core library is not loaded; build libparabola_cli to import files.'**
  String get caseImportNativeMissing;

  /// No description provided for @caseImportSelectedFiles.
  ///
  /// In en, this message translates to:
  /// **'{count} selected files'**
  String caseImportSelectedFiles(int count);

  /// No description provided for @caseImportNoChartsInFiles.
  ///
  /// In en, this message translates to:
  /// **'No valid birth/event charts found in selected file(s).'**
  String get caseImportNoChartsInFiles;

  /// No description provided for @caseImportPreviewFailed.
  ///
  /// In en, this message translates to:
  /// **'Preview failed: {error}'**
  String caseImportPreviewFailed(String error);

  /// No description provided for @caseImportEnterPath.
  ///
  /// In en, this message translates to:
  /// **'Enter a file path or pick a file.'**
  String get caseImportEnterPath;

  /// No description provided for @caseImportPasteFirst.
  ///
  /// In en, this message translates to:
  /// **'Paste or extract chart text first.'**
  String get caseImportPasteFirst;

  /// No description provided for @caseImportNoDateRows.
  ///
  /// In en, this message translates to:
  /// **'Could not detect valid birth/event date rows in input.'**
  String get caseImportNoDateRows;

  /// No description provided for @caseImportParseFailed.
  ///
  /// In en, this message translates to:
  /// **'Parse failed: {error}'**
  String caseImportParseFailed(String error);

  /// No description provided for @caseImportEnterUrl.
  ///
  /// In en, this message translates to:
  /// **'Enter a webpage URL to fetch.'**
  String get caseImportEnterUrl;

  /// No description provided for @caseImportUrlFailed.
  ///
  /// In en, this message translates to:
  /// **'URL extraction failed: {error}'**
  String caseImportUrlFailed(String error);

  /// No description provided for @caseImportGeminiFailed.
  ///
  /// In en, this message translates to:
  /// **'Gemini extraction failed: {error}'**
  String caseImportGeminiFailed(String error);

  /// No description provided for @caseImportPromptCopied.
  ///
  /// In en, this message translates to:
  /// **'Copied Assistant Extraction Prompt! Paste it into Gemini / Apple Intelligence / ChatGPT and paste or share the JSON back.'**
  String get caseImportPromptCopied;

  /// No description provided for @caseImportDetailsCopied.
  ///
  /// In en, this message translates to:
  /// **'Import details copied. Describe the issue and send the report.'**
  String get caseImportDetailsCopied;

  /// No description provided for @caseImportImported.
  ///
  /// In en, this message translates to:
  /// **'Imported {count} chart(s)'**
  String caseImportImported(int count);

  /// No description provided for @caseImportImportedInbox.
  ///
  /// In en, this message translates to:
  /// **'Imported {count} chart(s) into Inbox for sorting'**
  String caseImportImportedInbox(int count);

  /// No description provided for @caseImportFailed.
  ///
  /// In en, this message translates to:
  /// **'Import failed: {error}'**
  String caseImportFailed(String error);

  /// No description provided for @caseImportTitle.
  ///
  /// In en, this message translates to:
  /// **'RIVAL IMPORT & AI EXTRACT'**
  String get caseImportTitle;

  /// No description provided for @caseImportTabFiles.
  ///
  /// In en, this message translates to:
  /// **'Files'**
  String get caseImportTabFiles;

  /// No description provided for @caseImportTabPaste.
  ///
  /// In en, this message translates to:
  /// **'Paste'**
  String get caseImportTabPaste;

  /// No description provided for @caseImportTabAi.
  ///
  /// In en, this message translates to:
  /// **'AI & Web'**
  String get caseImportTabAi;

  /// No description provided for @caseImportFilesHeading.
  ///
  /// In en, this message translates to:
  /// **'Mass-Import Rival Chart Files'**
  String get caseImportFilesHeading;

  /// No description provided for @caseImportFilesIntro.
  ///
  /// In en, this message translates to:
  /// **'Pick one or multiple exports from Janus (.chd), AstroDataBank (.xml/.json), Quick*Chart (.qck), AAF (.aaf), Astrolog (.as), ZET (.zbs), Solar Fire / Astro Gold (.sfcht / text), Astro-Seek URLs, or CSV/TSV/JSON.'**
  String get caseImportFilesIntro;

  /// No description provided for @caseImportPickFiles.
  ///
  /// In en, this message translates to:
  /// **'Pick Rival Files or Exports'**
  String get caseImportPickFiles;

  /// No description provided for @caseImportPathLabel.
  ///
  /// In en, this message translates to:
  /// **'Or enter file path directly'**
  String get caseImportPathLabel;

  /// No description provided for @caseImportPreview.
  ///
  /// In en, this message translates to:
  /// **'Preview'**
  String get caseImportPreview;

  /// No description provided for @caseImportSelected.
  ///
  /// In en, this message translates to:
  /// **'Selected: {files}'**
  String caseImportSelected(String files);

  /// No description provided for @caseImportFormatsHeading.
  ///
  /// In en, this message translates to:
  /// **'SUPPORTED RIVAL & STANDARD FORMATS ({count})'**
  String caseImportFormatsHeading(int count);

  /// No description provided for @caseImportFormatAuto.
  ///
  /// In en, this message translates to:
  /// **'Auto-detect any format'**
  String get caseImportFormatAuto;

  /// No description provided for @caseImportFormatSmartText.
  ///
  /// In en, this message translates to:
  /// **'Smart Webpage HTML / Natural Text'**
  String get caseImportFormatSmartText;

  /// No description provided for @caseImportFormatHintLabel.
  ///
  /// In en, this message translates to:
  /// **'Format Hint'**
  String get caseImportFormatHintLabel;

  /// No description provided for @caseImportPasteLabel.
  ///
  /// In en, this message translates to:
  /// **'Paste XML, JSON, QCK, AAF, Astrolog script, Astro-Seek URL(s), or plain text bio'**
  String get caseImportPasteLabel;

  /// No description provided for @caseImportParsePreview.
  ///
  /// In en, this message translates to:
  /// **'Parse & Preview'**
  String get caseImportParsePreview;

  /// No description provided for @caseImportUrlHeading.
  ///
  /// In en, this message translates to:
  /// **'Webpage & URL Extractor (Offline Heuristic + AI)'**
  String get caseImportUrlHeading;

  /// No description provided for @caseImportUrlIntro.
  ///
  /// In en, this message translates to:
  /// **'Fetch an Astro-Seek, Astrotheme, Astrodienst, or Wikipedia bio page and extract birth date, time, and city directly into PARABOLA.'**
  String get caseImportUrlIntro;

  /// No description provided for @caseImportFetchUrl.
  ///
  /// In en, this message translates to:
  /// **'Fetch URL & Extract Offline'**
  String get caseImportFetchUrl;

  /// No description provided for @caseImportAssistantHeading.
  ///
  /// In en, this message translates to:
  /// **'Assistant Task Handoff (Gemini / Apple Intelligence / Siri)'**
  String get caseImportAssistantHeading;

  /// No description provided for @caseImportAssistantIntro.
  ///
  /// In en, this message translates to:
  /// **'Ask Gemini, Apple Intelligence, or Siri Shortcuts to read what is on your screen using our structured `parabola-extract-v1` task prompt, or highlight text on Android and choose \"Cast in PARABOLA\".'**
  String get caseImportAssistantIntro;

  /// No description provided for @caseImportCopyPrompt.
  ///
  /// In en, this message translates to:
  /// **'Copy Task Prompt for Assistant'**
  String get caseImportCopyPrompt;

  /// No description provided for @caseImportGeminiHeading.
  ///
  /// In en, this message translates to:
  /// **'Direct Gemini Vision / Text Extraction (BYOK)'**
  String get caseImportGeminiHeading;

  /// No description provided for @caseImportGeminiKey.
  ///
  /// In en, this message translates to:
  /// **'Gemini API Key (stored locally only)'**
  String get caseImportGeminiKey;

  /// No description provided for @caseImportRememberKey.
  ///
  /// In en, this message translates to:
  /// **'Remember key locally'**
  String get caseImportRememberKey;

  /// No description provided for @caseImportGeminiModel.
  ///
  /// In en, this message translates to:
  /// **'Gemini Model'**
  String get caseImportGeminiModel;

  /// No description provided for @caseImportGeminiFast.
  ///
  /// In en, this message translates to:
  /// **'gemini-2.5-flash (Fast Multimodal)'**
  String get caseImportGeminiFast;

  /// No description provided for @caseImportGeminiPro.
  ///
  /// In en, this message translates to:
  /// **'gemini-2.5-pro (High Precision)'**
  String get caseImportGeminiPro;

  /// No description provided for @caseImportPickScreenshot.
  ///
  /// In en, this message translates to:
  /// **'Pick Screenshot'**
  String get caseImportPickScreenshot;

  /// No description provided for @caseImportExtractGemini.
  ///
  /// In en, this message translates to:
  /// **'Extract with Gemini'**
  String get caseImportExtractGemini;

  /// No description provided for @caseImportEditSource.
  ///
  /// In en, this message translates to:
  /// **'Edit Source'**
  String get caseImportEditSource;

  /// No description provided for @caseImportPreviewCount.
  ///
  /// In en, this message translates to:
  /// **'{count} chart(s) • {format}'**
  String caseImportPreviewCount(int count, String format);

  /// No description provided for @caseImportDetected.
  ///
  /// In en, this message translates to:
  /// **'detected'**
  String get caseImportDetected;

  /// No description provided for @caseImportDestinationMode.
  ///
  /// In en, this message translates to:
  /// **'Destination Mode'**
  String get caseImportDestinationMode;

  /// No description provided for @caseImportModeSmart.
  ///
  /// In en, this message translates to:
  /// **'Smart (1 opens unsaved • 2+ saves to Import Inbox)'**
  String get caseImportModeSmart;

  /// No description provided for @caseImportModeInbox.
  ///
  /// In en, this message translates to:
  /// **'Always Import into Inbox Case for Sorting'**
  String get caseImportModeInbox;

  /// No description provided for @caseImportModeExisting.
  ///
  /// In en, this message translates to:
  /// **'Add All to Existing Case'**
  String get caseImportModeExisting;

  /// No description provided for @caseImportModeSeparate.
  ///
  /// In en, this message translates to:
  /// **'Create Separate Case per Chart'**
  String get caseImportModeSeparate;

  /// No description provided for @caseImportTargetCase.
  ///
  /// In en, this message translates to:
  /// **'Target Case'**
  String get caseImportTargetCase;

  /// No description provided for @caseImportCaseFallback.
  ///
  /// In en, this message translates to:
  /// **'Case'**
  String get caseImportCaseFallback;

  /// No description provided for @caseImportInboxTitle.
  ///
  /// In en, this message translates to:
  /// **'Optional Import Inbox Case Title'**
  String get caseImportInboxTitle;

  /// No description provided for @caseImportOpenNow.
  ///
  /// In en, this message translates to:
  /// **'Open Chart Now (Unsaved Tab)'**
  String get caseImportOpenNow;

  /// No description provided for @caseImportCommit.
  ///
  /// In en, this message translates to:
  /// **'Import {count} Chart(s)'**
  String caseImportCommit(int count);

  /// No description provided for @caseImportReportIssue.
  ///
  /// In en, this message translates to:
  /// **'Report an Import Issue'**
  String get caseImportReportIssue;

  /// No description provided for @caseImportChartFallback.
  ///
  /// In en, this message translates to:
  /// **'Chart'**
  String get caseImportChartFallback;

  /// No description provided for @caseImportLocationUnknown.
  ///
  /// In en, this message translates to:
  /// **'Location Unknown'**
  String get caseImportLocationUnknown;

  /// No description provided for @caseImportMoreCharts.
  ///
  /// In en, this message translates to:
  /// **'+ {count} more charts in batch…'**
  String caseImportMoreCharts(int count);

  /// No description provided for @chartUnpinFromWheel.
  ///
  /// In en, this message translates to:
  /// **'Unpin from wheel'**
  String get chartUnpinFromWheel;

  /// No description provided for @chartTabPlanets.
  ///
  /// In en, this message translates to:
  /// **'Planets ({count})'**
  String chartTabPlanets(int count);

  /// No description provided for @chartTabHouses.
  ///
  /// In en, this message translates to:
  /// **'Houses'**
  String get chartTabHouses;

  /// No description provided for @chartTabLots.
  ///
  /// In en, this message translates to:
  /// **'Lots ({count})'**
  String chartTabLots(int count);

  /// No description provided for @chartTabAspects.
  ///
  /// In en, this message translates to:
  /// **'Aspects ({count})'**
  String chartTabAspects(int count);

  /// No description provided for @chartTabMidpoints.
  ///
  /// In en, this message translates to:
  /// **'Midpoints ({count})'**
  String chartTabMidpoints(int count);

  /// No description provided for @chartTabStarsCount.
  ///
  /// In en, this message translates to:
  /// **'Stars ({count})'**
  String chartTabStarsCount(int count);

  /// No description provided for @chartTabStars.
  ///
  /// In en, this message translates to:
  /// **'Stars'**
  String get chartTabStars;

  /// No description provided for @chartTabAsteroidsCount.
  ///
  /// In en, this message translates to:
  /// **'Asteroids ({count})'**
  String chartTabAsteroidsCount(int count);

  /// No description provided for @chartLotsNotInActualSky.
  ///
  /// In en, this message translates to:
  /// **'Lots are not defined in Actual-Sky mode: they are read by 30° sign.'**
  String get chartLotsNotInActualSky;

  /// No description provided for @chartDashasNotInActualSky.
  ///
  /// In en, this message translates to:
  /// **'Dashas are not defined in Actual-Sky mode: they are counted from nakshatras.'**
  String get chartDashasNotInActualSky;

  /// No description provided for @chartDashaTabEmpty.
  ///
  /// In en, this message translates to:
  /// **'Open the full Vimshottari & Yogini Dasha Explorer or wait for Sidereal ephemeris analysis.'**
  String get chartDashaTabEmpty;

  /// No description provided for @chartOpenDashaExplorer.
  ///
  /// In en, this message translates to:
  /// **'Open Dasha Explorer (L1–L5)'**
  String get chartOpenDashaExplorer;

  /// No description provided for @chartBakedDasha.
  ///
  /// In en, this message translates to:
  /// **'BAKED {system} DASHA'**
  String chartBakedDasha(String system);

  /// No description provided for @chartDashaAlertsActive.
  ///
  /// In en, this message translates to:
  /// **'Dasha Alerts Active'**
  String get chartDashaAlertsActive;

  /// No description provided for @chartDashaAlertsSubscribe.
  ///
  /// In en, this message translates to:
  /// **'Subscribe Dasha Alerts'**
  String get chartDashaAlertsSubscribe;

  /// No description provided for @chartDashaGuideTooltip.
  ///
  /// In en, this message translates to:
  /// **'Vimshottari Dasha Guide'**
  String get chartDashaGuideTooltip;

  /// No description provided for @chartNakshatraPadaLord.
  ///
  /// In en, this message translates to:
  /// **'{nakshatra} (Pada {pada}) • Lord: {lord}'**
  String chartNakshatraPadaLord(String nakshatra, String pada, String lord);

  /// No description provided for @chartNakshatraPadaLordAyanamsa.
  ///
  /// In en, this message translates to:
  /// **'{nakshatra} (Pada {pada}) • Lord: {lord} • Ayanamsa: {ayanamsa}'**
  String chartNakshatraPadaLordAyanamsa(
    String nakshatra,
    String pada,
    String lord,
    String ayanamsa,
  );

  /// No description provided for @chartBirthBalanceActive.
  ///
  /// In en, this message translates to:
  /// **'Birth Balance: {balance} • Active: {active}'**
  String chartBirthBalanceActive(String balance, String active);

  /// No description provided for @chartOpenFullDashaExplorer.
  ///
  /// In en, this message translates to:
  /// **'Open Full Dasha Explorer (L1–L5)'**
  String get chartOpenFullDashaExplorer;

  /// No description provided for @chartDashaBalanceSuffix.
  ///
  /// In en, this message translates to:
  /// **' (bal)'**
  String get chartDashaBalanceSuffix;

  /// No description provided for @chartActiveBadge.
  ///
  /// In en, this message translates to:
  /// **'ACTIVE'**
  String get chartActiveBadge;

  /// No description provided for @chartNoPlanetaryData.
  ///
  /// In en, this message translates to:
  /// **'No planetary data.'**
  String get chartNoPlanetaryData;

  /// No description provided for @chartActualSkyPlanetsNote.
  ///
  /// In en, this message translates to:
  /// **'Actual sky: each body is in the IAU constellation it appears in, placed by right ascension and declination as seen from the chart\'s place. Aspects and star contacts are real angles across the sky. Signs, dignity, rulership, bounds, decans and nakshatras are not defined in Actual-Sky mode.'**
  String get chartActualSkyPlanetsNote;

  /// No description provided for @chartDegFrom.
  ///
  /// In en, this message translates to:
  /// **'{deg}° from {name}'**
  String chartDegFrom(String deg, String name);

  /// No description provided for @chartSignsList.
  ///
  /// In en, this message translates to:
  /// **'Signs: {signs}'**
  String chartSignsList(String signs);

  /// No description provided for @chartHousesOmitted.
  ///
  /// In en, this message translates to:
  /// **'Omitted (Houseless)'**
  String get chartHousesOmitted;

  /// No description provided for @chartMetaZodiac.
  ///
  /// In en, this message translates to:
  /// **'Zodiac'**
  String get chartMetaZodiac;

  /// No description provided for @chartMetaAyanamsa.
  ///
  /// In en, this message translates to:
  /// **'Ayanamsa'**
  String get chartMetaAyanamsa;

  /// No description provided for @chartMetaObliquity.
  ///
  /// In en, this message translates to:
  /// **'Obliquity'**
  String get chartMetaObliquity;

  /// No description provided for @chartHouselessNote.
  ///
  /// In en, this message translates to:
  /// **'House cusps and local horizon angles (Ascendant, Midheaven) are omitted because exact birth time or geographic coordinates are unknown. Planetary longitudes reflect the uncertain window.'**
  String get chartHouselessNote;

  /// No description provided for @chartAngleAsc.
  ///
  /// In en, this message translates to:
  /// **'Ascendant (ASC)'**
  String get chartAngleAsc;

  /// No description provided for @chartAngleMc.
  ///
  /// In en, this message translates to:
  /// **'Midheaven (MC)'**
  String get chartAngleMc;

  /// No description provided for @chartAngleDsc.
  ///
  /// In en, this message translates to:
  /// **'Descendant (DSC)'**
  String get chartAngleDsc;

  /// No description provided for @chartAngleIc.
  ///
  /// In en, this message translates to:
  /// **'Imum Coeli (IC)'**
  String get chartAngleIc;

  /// No description provided for @chartMetaSect.
  ///
  /// In en, this message translates to:
  /// **'Sect'**
  String get chartMetaSect;

  /// No description provided for @chartSectDay.
  ///
  /// In en, this message translates to:
  /// **'Day'**
  String get chartSectDay;

  /// No description provided for @chartSectNight.
  ///
  /// In en, this message translates to:
  /// **'Night'**
  String get chartSectNight;

  /// No description provided for @chartCardinalAngles.
  ///
  /// In en, this message translates to:
  /// **'CARDINAL ANGLES'**
  String get chartCardinalAngles;

  /// No description provided for @chartHouseCusps.
  ///
  /// In en, this message translates to:
  /// **'HOUSE CUSPS'**
  String get chartHouseCusps;

  /// No description provided for @chartSiderealFingerprint.
  ///
  /// In en, this message translates to:
  /// **'SIDEREAL REPRODUCIBILITY FINGERPRINT'**
  String get chartSiderealFingerprint;

  /// No description provided for @chartObservatoryButton.
  ///
  /// In en, this message translates to:
  /// **'OBSERVATORY'**
  String get chartObservatoryButton;

  /// No description provided for @chartLotsUnavailable.
  ///
  /// In en, this message translates to:
  /// **'Hermetic Lots unavailable (requires Sun & classical planets).'**
  String get chartLotsUnavailable;

  /// No description provided for @chartLotOf.
  ///
  /// In en, this message translates to:
  /// **'Lot of {name} (H{house})'**
  String chartLotOf(String name, String house);

  /// No description provided for @chartLotFortune.
  ///
  /// In en, this message translates to:
  /// **'Fortune'**
  String get chartLotFortune;

  /// No description provided for @chartLotSpirit.
  ///
  /// In en, this message translates to:
  /// **'Spirit'**
  String get chartLotSpirit;

  /// No description provided for @chartLotEros.
  ///
  /// In en, this message translates to:
  /// **'Eros'**
  String get chartLotEros;

  /// No description provided for @chartLotNecessity.
  ///
  /// In en, this message translates to:
  /// **'Necessity'**
  String get chartLotNecessity;

  /// No description provided for @chartLotCourage.
  ///
  /// In en, this message translates to:
  /// **'Courage'**
  String get chartLotCourage;

  /// No description provided for @chartLotVictory.
  ///
  /// In en, this message translates to:
  /// **'Victory'**
  String get chartLotVictory;

  /// No description provided for @chartLotNemesis.
  ///
  /// In en, this message translates to:
  /// **'Nemesis'**
  String get chartLotNemesis;

  /// No description provided for @toolPlanSearchCityLabel.
  ///
  /// In en, this message translates to:
  /// **'Search city (changes elevation & skyline)'**
  String get toolPlanSearchCityLabel;

  /// No description provided for @toolPlanCase.
  ///
  /// In en, this message translates to:
  /// **'Case'**
  String get toolPlanCase;

  /// No description provided for @toolPlanSuperimposedAnnounce.
  ///
  /// In en, this message translates to:
  /// **'{label} superimposed on the sky.'**
  String toolPlanSuperimposedAnnounce(Object label);

  /// No description provided for @toolPlanSkyOfAnnounce.
  ///
  /// In en, this message translates to:
  /// **'Sky of {label}, {moment}.'**
  String toolPlanSkyOfAnnounce(Object label, Object moment);

  /// No description provided for @toolPlanTitle.
  ///
  /// In en, this message translates to:
  /// **'PLANETARIUM'**
  String get toolPlanTitle;

  /// No description provided for @toolPlanObserver.
  ///
  /// In en, this message translates to:
  /// **'Observer'**
  String get toolPlanObserver;

  /// No description provided for @toolPlanGeocentric.
  ///
  /// In en, this message translates to:
  /// **'Geocentric Ephemeris'**
  String get toolPlanGeocentric;

  /// No description provided for @toolPlanWindingTo.
  ///
  /// In en, this message translates to:
  /// **'Winding to {label}'**
  String toolPlanWindingTo(Object label);

  /// No description provided for @toolPlanTranslucentGround.
  ///
  /// In en, this message translates to:
  /// **'Translucent Ground'**
  String get toolPlanTranslucentGround;

  /// No description provided for @toolPlanRaDecDome.
  ///
  /// In en, this message translates to:
  /// **'RA/Dec Dome • Equator Horizontal'**
  String get toolPlanRaDecDome;

  /// No description provided for @toolPlanOrreryPitch.
  ///
  /// In en, this message translates to:
  /// **'Orrery Pitch {deg}°'**
  String toolPlanOrreryPitch(Object deg);

  /// No description provided for @toolPlanLogAu.
  ///
  /// In en, this message translates to:
  /// **'Log AU'**
  String get toolPlanLogAu;

  /// No description provided for @toolPlanLinearAu.
  ///
  /// In en, this message translates to:
  /// **'Linear AU'**
  String get toolPlanLinearAu;

  /// No description provided for @toolPlanWindBackTo.
  ///
  /// In en, this message translates to:
  /// **'Wind back to {label}'**
  String toolPlanWindBackTo(Object label);

  /// No description provided for @toolPlanWindForwardTo.
  ///
  /// In en, this message translates to:
  /// **'Wind forward to {label}'**
  String toolPlanWindForwardTo(Object label);

  /// No description provided for @toolPlanPause.
  ///
  /// In en, this message translates to:
  /// **'Pause'**
  String get toolPlanPause;

  /// No description provided for @toolPlanAnimate.
  ///
  /// In en, this message translates to:
  /// **'Animate'**
  String get toolPlanAnimate;

  /// No description provided for @toolPlanWind.
  ///
  /// In en, this message translates to:
  /// **'Wind'**
  String get toolPlanWind;

  /// No description provided for @toolPlanSuperimpose.
  ///
  /// In en, this message translates to:
  /// **'Superimpose {label}'**
  String toolPlanSuperimpose(Object label);

  /// No description provided for @toolPlanFromCentre.
  ///
  /// In en, this message translates to:
  /// **'{offset} from the centre moment'**
  String toolPlanFromCentre(Object offset);

  /// No description provided for @toolPlanChartsHeading.
  ///
  /// In en, this message translates to:
  /// **'CHARTS IN THIS CASE'**
  String get toolPlanChartsHeading;

  /// No description provided for @toolPlanObserverHorizonLocation.
  ///
  /// In en, this message translates to:
  /// **'Observer Horizon Location'**
  String get toolPlanObserverHorizonLocation;

  /// No description provided for @toolPlanTypeACityNameEGDenverTokyoZermatt.
  ///
  /// In en, this message translates to:
  /// **'Type a city name (e.g. Denver, Tokyo, Zermatt)'**
  String get toolPlanTypeACityNameEGDenverTokyoZermatt;

  /// No description provided for @toolPlanTapToSetObserverHorizonLocation.
  ///
  /// In en, this message translates to:
  /// **'Tap to set Observer Horizon Location'**
  String get toolPlanTapToSetObserverHorizonLocation;

  /// No description provided for @toolPlanCastPlanetariumToWideDisplay.
  ///
  /// In en, this message translates to:
  /// **'Cast Planetarium to Wide Display'**
  String get toolPlanCastPlanetariumToWideDisplay;

  /// No description provided for @toolPlanChartsInThisCase.
  ///
  /// In en, this message translates to:
  /// **'Charts in this case'**
  String get toolPlanChartsInThisCase;

  /// No description provided for @toolPlanResetCameraView.
  ///
  /// In en, this message translates to:
  /// **'Reset Camera View'**
  String get toolPlanResetCameraView;

  /// No description provided for @toolPlanNightSky.
  ///
  /// In en, this message translates to:
  /// **'NIGHT SKY'**
  String get toolPlanNightSky;

  /// No description provided for @toolPlanSolarSystem.
  ///
  /// In en, this message translates to:
  /// **'SOLAR SYSTEM'**
  String get toolPlanSolarSystem;

  /// No description provided for @toolPlanArCamera.
  ///
  /// In en, this message translates to:
  /// **'AR CAMERA'**
  String get toolPlanArCamera;

  /// No description provided for @toolPlanZenith.
  ///
  /// In en, this message translates to:
  /// **'Zenith'**
  String get toolPlanZenith;

  /// No description provided for @toolPlanTop.
  ///
  /// In en, this message translates to:
  /// **'Top'**
  String get toolPlanTop;

  /// No description provided for @toolPlanOblique.
  ///
  /// In en, this message translates to:
  /// **'Oblique'**
  String get toolPlanOblique;

  /// No description provided for @toolPlanEdge.
  ///
  /// In en, this message translates to:
  /// **'Edge'**
  String get toolPlanEdge;

  /// No description provided for @toolPlanClickToInspect.
  ///
  /// In en, this message translates to:
  /// **'Click to inspect'**
  String get toolPlanClickToInspect;

  /// No description provided for @toolPlanClearSelection.
  ///
  /// In en, this message translates to:
  /// **'Clear selection'**
  String get toolPlanClearSelection;

  /// No description provided for @toolPlanNoEarlierChartInThisCase.
  ///
  /// In en, this message translates to:
  /// **'No earlier chart in this case'**
  String get toolPlanNoEarlierChartInThisCase;

  /// No description provided for @toolPlanWindTheSkyBackward.
  ///
  /// In en, this message translates to:
  /// **'Wind the sky backward'**
  String get toolPlanWindTheSkyBackward;

  /// No description provided for @toolPlanNow.
  ///
  /// In en, this message translates to:
  /// **'Now'**
  String get toolPlanNow;

  /// No description provided for @toolPlanChartTime.
  ///
  /// In en, this message translates to:
  /// **'Chart Time'**
  String get toolPlanChartTime;

  /// No description provided for @toolPlanNoLaterChartInThisCase.
  ///
  /// In en, this message translates to:
  /// **'No later chart in this case'**
  String get toolPlanNoLaterChartInThisCase;

  /// No description provided for @toolPlanTranslucentGroundEnabledBelowHorizonPlanetsA.
  ///
  /// In en, this message translates to:
  /// **'Translucent ground enabled. Below-horizon planets are visible underfoot.'**
  String get toolPlanTranslucentGroundEnabledBelowHorizonPlanetsA;

  /// No description provided for @toolPlanOpaqueDarkSkyHorizonRestored.
  ///
  /// In en, this message translates to:
  /// **'Opaque dark-sky horizon restored.'**
  String get toolPlanOpaqueDarkSkyHorizonRestored;

  /// No description provided for @toolPlanConstellations.
  ///
  /// In en, this message translates to:
  /// **'Constellations'**
  String get toolPlanConstellations;

  /// No description provided for @toolPlanStarLabels.
  ///
  /// In en, this message translates to:
  /// **'Star Labels'**
  String get toolPlanStarLabels;

  /// No description provided for @toolPlanEcliptic.
  ///
  /// In en, this message translates to:
  /// **'Ecliptic'**
  String get toolPlanEcliptic;

  /// No description provided for @toolPlanEquator.
  ///
  /// In en, this message translates to:
  /// **'Equator'**
  String get toolPlanEquator;

  /// No description provided for @toolPlanHorizon.
  ///
  /// In en, this message translates to:
  /// **'Horizon'**
  String get toolPlanHorizon;

  /// No description provided for @toolPlanHouses.
  ///
  /// In en, this message translates to:
  /// **'Houses'**
  String get toolPlanHouses;

  /// No description provided for @toolPlanDarkSky.
  ///
  /// In en, this message translates to:
  /// **'Dark Sky'**
  String get toolPlanDarkSky;

  /// No description provided for @toolPlanAnglesVertex.
  ///
  /// In en, this message translates to:
  /// **'Angles & Vertex'**
  String get toolPlanAnglesVertex;

  /// No description provided for @toolPlanLots.
  ///
  /// In en, this message translates to:
  /// **'Lots'**
  String get toolPlanLots;

  /// No description provided for @toolPlanAtlasFigures.
  ///
  /// In en, this message translates to:
  /// **'Atlas Figures'**
  String get toolPlanAtlasFigures;

  /// No description provided for @toolPlanSignFigures.
  ///
  /// In en, this message translates to:
  /// **'Sign Figures'**
  String get toolPlanSignFigures;

  /// No description provided for @toolPlanNakshatras.
  ///
  /// In en, this message translates to:
  /// **'Nakshatras'**
  String get toolPlanNakshatras;

  /// No description provided for @toolPlanOrbits.
  ///
  /// In en, this message translates to:
  /// **'Orbits'**
  String get toolPlanOrbits;

  /// No description provided for @toolPlanZodiacSightline.
  ///
  /// In en, this message translates to:
  /// **'Zodiac Sightline'**
  String get toolPlanZodiacSightline;

  /// No description provided for @toolPlanScrubWindow.
  ///
  /// In en, this message translates to:
  /// **'Scrub window'**
  String get toolPlanScrubWindow;

  /// No description provided for @toolPlanSuperimposeThisChartOnTheSky.
  ///
  /// In en, this message translates to:
  /// **'Superimpose this chart on the sky'**
  String get toolPlanSuperimposeThisChartOnTheSky;

  /// No description provided for @shellAllTraditionsShown.
  ///
  /// In en, this message translates to:
  /// **'All traditions shown'**
  String get shellAllTraditionsShown;

  /// No description provided for @shellLensesActive.
  ///
  /// In en, this message translates to:
  /// **'{count} tradition lenses active'**
  String shellLensesActive(int count);

  /// No description provided for @shellToolsEphemerisHeader.
  ///
  /// In en, this message translates to:
  /// **'EPHEMERIS & SKY TOOLS'**
  String get shellToolsEphemerisHeader;

  /// No description provided for @shellToolHereNow.
  ///
  /// In en, this message translates to:
  /// **'Here & Now Sky Chart'**
  String get shellToolHereNow;

  /// No description provided for @shellToolHereNowSub.
  ///
  /// In en, this message translates to:
  /// **'Open real-time sky ephemeris with Timeline Scrubber'**
  String get shellToolHereNowSub;

  /// No description provided for @shellToolPlanetariumSub.
  ///
  /// In en, this message translates to:
  /// **'Sky positions, altitude/azimuth & NASA body cards'**
  String get shellToolPlanetariumSub;

  /// No description provided for @shellToolTimelineSub.
  ///
  /// In en, this message translates to:
  /// **'Scrub arbitrary time spans with transit activity spikes'**
  String get shellToolTimelineSub;

  /// No description provided for @shellToolPatterns.
  ///
  /// In en, this message translates to:
  /// **'Aspect & Pattern Search'**
  String get shellToolPatterns;

  /// No description provided for @shellToolPatternsSub.
  ///
  /// In en, this message translates to:
  /// **'Find exact synods, retrogrades & harmonic aspects'**
  String get shellToolPatternsSub;

  /// No description provided for @shellToolSidereal.
  ///
  /// In en, this message translates to:
  /// **'Sidereal Observatory'**
  String get shellToolSidereal;

  /// No description provided for @shellToolSiderealSub.
  ///
  /// In en, this message translates to:
  /// **'Precession, ayanamsha models & fixed star alignment'**
  String get shellToolSiderealSub;

  /// No description provided for @shellToolObservatory.
  ///
  /// In en, this message translates to:
  /// **'Advanced Observatory Hub (Jyotish & Tropical)'**
  String get shellToolObservatory;

  /// No description provided for @shellToolObservatorySub.
  ///
  /// In en, this message translates to:
  /// **'Shodashavarga D1–D150, Shadbala, Ashtakavarga, Jaimini, KP, Almuten & Query Lab'**
  String get shellToolObservatorySub;

  /// No description provided for @shellToolCreateShare.
  ///
  /// In en, this message translates to:
  /// **'Create & Share'**
  String get shellToolCreateShare;

  /// No description provided for @shellToolCreateShareSub.
  ///
  /// In en, this message translates to:
  /// **'Sticker Studio, scripted chart videos, carousels & share defaults'**
  String get shellToolCreateShareSub;

  /// No description provided for @shellToolWidgets.
  ///
  /// In en, this message translates to:
  /// **'OS Widgets & Custom Studio'**
  String get shellToolWidgets;

  /// No description provided for @shellToolWidgetsSub.
  ///
  /// In en, this message translates to:
  /// **'Vedic & Tropical widgets, custom slots, PowerGlove & PNG cards'**
  String get shellToolWidgetsSub;

  /// No description provided for @shellToolCircles.
  ///
  /// In en, this message translates to:
  /// **'Circles'**
  String get shellToolCircles;

  /// No description provided for @shellToolCirclesSub.
  ///
  /// In en, this message translates to:
  /// **'The people closest to you, and how your charts cross'**
  String get shellToolCirclesSub;

  /// No description provided for @shellToolMultiWheel.
  ///
  /// In en, this message translates to:
  /// **'Multi-Wheel Workspace'**
  String get shellToolMultiWheel;

  /// No description provided for @shellToolMultiWheelSub.
  ///
  /// In en, this message translates to:
  /// **'Up to six wheels on one shared timeline'**
  String get shellToolMultiWheelSub;

  /// No description provided for @shellToolYearEphemeris.
  ///
  /// In en, this message translates to:
  /// **'Year Ephemeris (Last Resort)'**
  String get shellToolYearEphemeris;

  /// No description provided for @shellToolYearEphemerisSub.
  ///
  /// In en, this message translates to:
  /// **'Fallback table when exact birth time is unavailable'**
  String get shellToolYearEphemerisSub;

  /// No description provided for @shellToolLanSync.
  ///
  /// In en, this message translates to:
  /// **'LAN Sync & Unlimited Device Pairing'**
  String get shellToolLanSync;

  /// No description provided for @shellToolLanServing.
  ///
  /// In en, this message translates to:
  /// **'Serving • {count} paired'**
  String shellToolLanServing(int count);

  /// No description provided for @shellToolLanSyncSub.
  ///
  /// In en, this message translates to:
  /// **'Pair unlimited PARABOLA devices over local WebSocket'**
  String get shellToolLanSyncSub;

  /// No description provided for @shellToolsKnowledgeHeader.
  ///
  /// In en, this message translates to:
  /// **'KNOWLEDGE & PERSONALIZATION'**
  String get shellToolsKnowledgeHeader;

  /// No description provided for @shellToolContributeSub.
  ///
  /// In en, this message translates to:
  /// **'Add custom articles & tradition-tagged notes to Vault'**
  String get shellToolContributeSub;

  /// No description provided for @shellFrostedWheelOn.
  ///
  /// In en, this message translates to:
  /// **'{wallpaper} • Frosted Wheel ON'**
  String shellFrostedWheelOn(String wallpaper);

  /// No description provided for @shellToolIntentBus.
  ///
  /// In en, this message translates to:
  /// **'Aphelion System Intent Bus'**
  String get shellToolIntentBus;

  /// No description provided for @shellToolIntentBusSub.
  ///
  /// In en, this message translates to:
  /// **'Execute CLI / daemon intent commands directly'**
  String get shellToolIntentBusSub;

  /// No description provided for @shellToolPowerGlove.
  ///
  /// In en, this message translates to:
  /// **'PARABOLA PowerGlove Studio'**
  String get shellToolPowerGlove;

  /// No description provided for @shellToolPowerGloveSub.
  ///
  /// In en, this message translates to:
  /// **'Run multi-century queries & save `.pcalc.json` into Cases'**
  String get shellToolPowerGloveSub;

  /// No description provided for @shellToolPowerGloveGuide.
  ///
  /// In en, this message translates to:
  /// **'PARABOLA PowerGlove Guide'**
  String get shellToolPowerGloveGuide;

  /// No description provided for @shellToolPowerGloveGuideSub.
  ///
  /// In en, this message translates to:
  /// **'Syntax reference, predicates & example recipes'**
  String get shellToolPowerGloveGuideSub;

  /// No description provided for @shellEclectic.
  ///
  /// In en, this message translates to:
  /// **'ECLECTIC'**
  String get shellEclectic;

  /// No description provided for @shellMyCase.
  ///
  /// In en, this message translates to:
  /// **'My Case'**
  String get shellMyCase;

  /// No description provided for @shellEditProfile.
  ///
  /// In en, this message translates to:
  /// **'Edit Profile'**
  String get shellEditProfile;

  /// No description provided for @setApTitle.
  ///
  /// In en, this message translates to:
  /// **'APPEARANCE & ACCESSIBILITY'**
  String get setApTitle;

  /// No description provided for @setApTabThemes.
  ///
  /// In en, this message translates to:
  /// **'Themes'**
  String get setApTabThemes;

  /// No description provided for @setApTabCustom.
  ///
  /// In en, this message translates to:
  /// **'Custom Theme'**
  String get setApTabCustom;

  /// No description provided for @setApTabReader.
  ///
  /// In en, this message translates to:
  /// **'Screen Reader'**
  String get setApTabReader;

  /// No description provided for @setApWallpaperHeader.
  ///
  /// In en, this message translates to:
  /// **'CHART WALLPAPER & FROSTED GLASS'**
  String get setApWallpaperHeader;

  /// No description provided for @setApFrosted.
  ///
  /// In en, this message translates to:
  /// **'Frosted Glass Chart Wheel'**
  String get setApFrosted;

  /// No description provided for @setApFrostedSub.
  ///
  /// In en, this message translates to:
  /// **'Translucent iOS BackdropFilter blur behind the chart wheel.'**
  String get setApFrostedSub;

  /// No description provided for @setApWallpaperControls.
  ///
  /// In en, this message translates to:
  /// **'Wallpaper, Photo & Blur Controls'**
  String get setApWallpaperControls;

  /// No description provided for @setApGlyphs.
  ///
  /// In en, this message translates to:
  /// **'Planet Glyphs & Colors'**
  String get setApGlyphs;

  /// No description provided for @setApGlyphsDefault.
  ///
  /// In en, this message translates to:
  /// **'Theme symbols • Dynamic Sun & Moon on'**
  String get setApGlyphsDefault;

  /// No description provided for @setApLensesHeader.
  ///
  /// In en, this message translates to:
  /// **'KNOWLEDGEBASE TRADITION LENSES'**
  String get setApLensesHeader;

  /// No description provided for @setApLenses.
  ///
  /// In en, this message translates to:
  /// **'Active Tradition Lenses'**
  String get setApLenses;

  /// No description provided for @setApLensesAll.
  ///
  /// In en, this message translates to:
  /// **'Showing all traditions & terms'**
  String get setApLensesAll;

  /// No description provided for @setApTypeface.
  ///
  /// In en, this message translates to:
  /// **'Typeface'**
  String get setApTypeface;

  /// No description provided for @setApSystem.
  ///
  /// In en, this message translates to:
  /// **'System'**
  String get setApSystem;

  /// No description provided for @setApColorblindSafe.
  ///
  /// In en, this message translates to:
  /// **'Colorblind Safe'**
  String get setApColorblindSafe;

  /// No description provided for @setApAspectDash.
  ///
  /// In en, this message translates to:
  /// **'Aspect Dash Geometry'**
  String get setApAspectDash;

  /// No description provided for @setApDashPatterns.
  ///
  /// In en, this message translates to:
  /// **'Geometric Aspect Line Patterns'**
  String get setApDashPatterns;

  /// No description provided for @setApDashPatternsSub.
  ///
  /// In en, this message translates to:
  /// **'Draws solid, dashed, dotted & dot-dash geometry on aspect chords so color is never the sole indicator.'**
  String get setApDashPatternsSub;

  /// No description provided for @setApDashOn.
  ///
  /// In en, this message translates to:
  /// **'Geometric aspect dash patterns enabled'**
  String get setApDashOn;

  /// No description provided for @setApDashDefault.
  ///
  /// In en, this message translates to:
  /// **'Geometric aspect dash patterns set to theme default'**
  String get setApDashDefault;

  /// No description provided for @setApSelectTheme.
  ///
  /// In en, this message translates to:
  /// **'SELECT THEME'**
  String get setApSelectTheme;

  /// No description provided for @setApBadgeDefault.
  ///
  /// In en, this message translates to:
  /// **'DEFAULT'**
  String get setApBadgeDefault;

  /// No description provided for @setApBadgeLiquid.
  ///
  /// In en, this message translates to:
  /// **'LIQUID GLASS'**
  String get setApBadgeLiquid;

  /// No description provided for @setApBadgeFrosted.
  ///
  /// In en, this message translates to:
  /// **'FROSTED GLASS'**
  String get setApBadgeFrosted;

  /// No description provided for @setApBadgeTerminal.
  ///
  /// In en, this message translates to:
  /// **'TERMINAL'**
  String get setApBadgeTerminal;

  /// No description provided for @setApBadgeColorblind.
  ///
  /// In en, this message translates to:
  /// **'COLORBLIND'**
  String get setApBadgeColorblind;

  /// No description provided for @setApBadgeCustom.
  ///
  /// In en, this message translates to:
  /// **'CUSTOM'**
  String get setApBadgeCustom;

  /// No description provided for @setApDeleteThemeTitle.
  ///
  /// In en, this message translates to:
  /// **'Delete Custom Theme?'**
  String get setApDeleteThemeTitle;

  /// No description provided for @setApDeleteTheme.
  ///
  /// In en, this message translates to:
  /// **'Delete Theme'**
  String get setApDeleteTheme;

  /// No description provided for @setApDuplicate.
  ///
  /// In en, this message translates to:
  /// **'Duplicate Active Theme Into Custom Studio'**
  String get setApDuplicate;

  /// No description provided for @setApBackup.
  ///
  /// In en, this message translates to:
  /// **'Backup & Cloud Sync (Manual File / iCloud / Drive)'**
  String get setApBackup;

  /// No description provided for @setApContrastAudit.
  ///
  /// In en, this message translates to:
  /// **'LIVE WCAG 2.1 CONTRAST AUDIT'**
  String get setApContrastAudit;

  /// No description provided for @setApAaaPass.
  ///
  /// In en, this message translates to:
  /// **'AAA PASS'**
  String get setApAaaPass;

  /// No description provided for @setApAaPass.
  ///
  /// In en, this message translates to:
  /// **'AA PASS'**
  String get setApAaPass;

  /// No description provided for @setApCheckContrast.
  ///
  /// In en, this message translates to:
  /// **'CHECK CONTRAST'**
  String get setApCheckContrast;

  /// No description provided for @setApThemeName.
  ///
  /// In en, this message translates to:
  /// **'Theme Display Name'**
  String get setApThemeName;

  /// No description provided for @setApThemeSlug.
  ///
  /// In en, this message translates to:
  /// **'Theme ID Slug'**
  String get setApThemeSlug;

  /// No description provided for @setApThemeSlugHint.
  ///
  /// In en, this message translates to:
  /// **'e.g. midnight_amber'**
  String get setApThemeSlugHint;

  /// No description provided for @setApDarkMode.
  ///
  /// In en, this message translates to:
  /// **'Dark Brightness Mode'**
  String get setApDarkMode;

  /// No description provided for @setApColorblindDash.
  ///
  /// In en, this message translates to:
  /// **'Colorblind Safe & Aspect Dash Geometry'**
  String get setApColorblindDash;

  /// No description provided for @setApSurfaceStyle.
  ///
  /// In en, this message translates to:
  /// **'Surface Material Style'**
  String get setApSurfaceStyle;

  /// No description provided for @setApSurfApple.
  ///
  /// In en, this message translates to:
  /// **'Apple Frosted'**
  String get setApSurfApple;

  /// No description provided for @setApSurfLiquid.
  ///
  /// In en, this message translates to:
  /// **'Liquid Glass (Specular)'**
  String get setApSurfLiquid;

  /// No description provided for @setApSurfHeavy.
  ///
  /// In en, this message translates to:
  /// **'Frosted Glass (Heavy)'**
  String get setApSurfHeavy;

  /// No description provided for @setApSurfTerminal.
  ///
  /// In en, this message translates to:
  /// **'Terminal / Matrix'**
  String get setApSurfTerminal;

  /// No description provided for @setApSurfClassic.
  ///
  /// In en, this message translates to:
  /// **'Classic Observatory'**
  String get setApSurfClassic;

  /// No description provided for @setApSurfFlat.
  ///
  /// In en, this message translates to:
  /// **'Flat High Contrast'**
  String get setApSurfFlat;

  /// No description provided for @setApColBackground.
  ///
  /// In en, this message translates to:
  /// **'Background'**
  String get setApColBackground;

  /// No description provided for @setApColSurface.
  ///
  /// In en, this message translates to:
  /// **'Card Surface'**
  String get setApColSurface;

  /// No description provided for @setApColHighlight.
  ///
  /// In en, this message translates to:
  /// **'Highlight Surface'**
  String get setApColHighlight;

  /// No description provided for @setApColPrimary.
  ///
  /// In en, this message translates to:
  /// **'Primary Accent'**
  String get setApColPrimary;

  /// No description provided for @setApColSecondary.
  ///
  /// In en, this message translates to:
  /// **'Secondary Accent'**
  String get setApColSecondary;

  /// No description provided for @setApColText.
  ///
  /// In en, this message translates to:
  /// **'Body Text'**
  String get setApColText;

  /// No description provided for @setApColMuted.
  ///
  /// In en, this message translates to:
  /// **'Muted Text'**
  String get setApColMuted;

  /// No description provided for @setApColFire.
  ///
  /// In en, this message translates to:
  /// **'Fire Element'**
  String get setApColFire;

  /// No description provided for @setApColWater.
  ///
  /// In en, this message translates to:
  /// **'Water Element'**
  String get setApColWater;

  /// No description provided for @setApSaveActivate.
  ///
  /// In en, this message translates to:
  /// **'Save & Activate Custom Theme'**
  String get setApSaveActivate;

  /// No description provided for @setApCopiedJson.
  ///
  /// In en, this message translates to:
  /// **'Copied custom theme JSON'**
  String get setApCopiedJson;

  /// No description provided for @setApExportJson.
  ///
  /// In en, this message translates to:
  /// **'Export JSON'**
  String get setApExportJson;

  /// No description provided for @setApDisplayReading.
  ///
  /// In en, this message translates to:
  /// **'DISPLAY & READING'**
  String get setApDisplayReading;

  /// No description provided for @setApDisplayReadingSub.
  ///
  /// In en, this message translates to:
  /// **'Saved on this device. These add to your phone\'s own text and display size settings.'**
  String get setApDisplayReadingSub;

  /// No description provided for @setApHighVis.
  ///
  /// In en, this message translates to:
  /// **'High visibility'**
  String get setApHighVis;

  /// No description provided for @setApHighVisSub.
  ///
  /// In en, this message translates to:
  /// **'Solid surfaces instead of glass, stronger text and borders, bigger icons and tap targets, and line patterns on aspects.'**
  String get setApHighVisSub;

  /// No description provided for @setApSystemContrastOn.
  ///
  /// In en, this message translates to:
  /// **'System (on: phone asks for more contrast)'**
  String get setApSystemContrastOn;

  /// No description provided for @setApSystemContrast.
  ///
  /// In en, this message translates to:
  /// **'System (follows phone contrast)'**
  String get setApSystemContrast;

  /// No description provided for @setApOn.
  ///
  /// In en, this message translates to:
  /// **'On'**
  String get setApOn;

  /// No description provided for @setApOff.
  ///
  /// In en, this message translates to:
  /// **'Off'**
  String get setApOff;

  /// No description provided for @setApIntelMono.
  ///
  /// In en, this message translates to:
  /// **'Intel One Mono typeface'**
  String get setApIntelMono;

  /// No description provided for @setApIntelMonoSub.
  ///
  /// In en, this message translates to:
  /// **'Monospaced letters with very distinct shapes: Il1 O0 rn m'**
  String get setApIntelMonoSub;

  /// No description provided for @setApDisplaySizeSub.
  ///
  /// In en, this message translates to:
  /// **'Enlarges everything: icons, buttons, spacing and text.'**
  String get setApDisplaySizeSub;

  /// No description provided for @setApClock.
  ///
  /// In en, this message translates to:
  /// **'Clock'**
  String get setApClock;

  /// No description provided for @setApClockPhone.
  ///
  /// In en, this message translates to:
  /// **'Phone setting'**
  String get setApClockPhone;

  /// No description provided for @setApClock12.
  ///
  /// In en, this message translates to:
  /// **'12-hour (6:12 PM)'**
  String get setApClock12;

  /// No description provided for @setApClock24.
  ///
  /// In en, this message translates to:
  /// **'24-hour (18:12)'**
  String get setApClock24;

  /// No description provided for @setApResetDisplay.
  ///
  /// In en, this message translates to:
  /// **'Reset display & reading'**
  String get setApResetDisplay;

  /// No description provided for @setApBlindHeader.
  ///
  /// In en, this message translates to:
  /// **'BLIND & SCREEN-READER ASTROLOGY'**
  String get setApBlindHeader;

  /// No description provided for @setApBlindIntro.
  ///
  /// In en, this message translates to:
  /// **'Spoken narration converts zodiac/planet symbols (☉ ♄ △ ℞) and degrees into natural speech, maps chart wheels onto a 12-hour analog clock (9 o\'clock = Ascendant), and exposes live planetarium targets to VoiceOver, TalkBack, Orca & NVDA.'**
  String get setApBlindIntro;

  /// No description provided for @setApReaderMode.
  ///
  /// In en, this message translates to:
  /// **'Screen Reader Astrology Mode'**
  String get setApReaderMode;

  /// No description provided for @setApReaderModeSub.
  ///
  /// In en, this message translates to:
  /// **'Enables full semantic trees on charts, wheels, globes & planetarium domes.'**
  String get setApReaderModeSub;

  /// No description provided for @setApReaderModeOn.
  ///
  /// In en, this message translates to:
  /// **'Screen reader astrology mode enabled.'**
  String get setApReaderModeOn;

  /// No description provided for @setApReaderModeOff.
  ///
  /// In en, this message translates to:
  /// **'Screen reader astrology mode disabled.'**
  String get setApReaderModeOff;

  /// No description provided for @setApClockFace.
  ///
  /// In en, this message translates to:
  /// **'12-Hour Clock-Face Wheel Orientation'**
  String get setApClockFace;

  /// No description provided for @setApClockFaceSub.
  ///
  /// In en, this message translates to:
  /// **'Speaks wheel position as clock hours (9 o\'clock rising, 12 o\'clock meridian).'**
  String get setApClockFaceSub;

  /// No description provided for @setApAnnounceWinding.
  ///
  /// In en, this message translates to:
  /// **'Announce Time Winding & Planet Changes'**
  String get setApAnnounceWinding;

  /// No description provided for @setApHoverTooltips.
  ///
  /// In en, this message translates to:
  /// **'Wheel Hover Tooltips'**
  String get setApHoverTooltips;

  /// No description provided for @setApHoverTooltipsSub.
  ///
  /// In en, this message translates to:
  /// **'Show planet, sign and decan notes when you point at or tap the wheel. Turn off for a clean chart.'**
  String get setApHoverTooltipsSub;

  /// No description provided for @setApReduceMotion.
  ///
  /// In en, this message translates to:
  /// **'Reduce Motion Animations'**
  String get setApReduceMotion;

  /// No description provided for @setApVerbosity.
  ///
  /// In en, this message translates to:
  /// **'Spoken Narration Verbosity'**
  String get setApVerbosity;

  /// No description provided for @setApConcise.
  ///
  /// In en, this message translates to:
  /// **'Concise'**
  String get setApConcise;

  /// No description provided for @setApStandard.
  ///
  /// In en, this message translates to:
  /// **'Standard'**
  String get setApStandard;

  /// No description provided for @setApDetailed.
  ///
  /// In en, this message translates to:
  /// **'Detailed'**
  String get setApDetailed;

  /// No description provided for @setApTestAnnouncementText.
  ///
  /// In en, this message translates to:
  /// **'PARABOLA Screen Reader test: Sun at 10 degrees 28 minutes Capricorn, in the 10th House, at 12 o\'clock on the wheel.'**
  String get setApTestAnnouncementText;

  /// No description provided for @setApTestSent.
  ///
  /// In en, this message translates to:
  /// **'Sent test screen-reader announcement'**
  String get setApTestSent;

  /// No description provided for @setApTestAnnouncement.
  ///
  /// In en, this message translates to:
  /// **'Test Screen Reader Announcement'**
  String get setApTestAnnouncement;

  /// No description provided for @setApDevOptions.
  ///
  /// In en, this message translates to:
  /// **'Developer Options'**
  String get setApDevOptions;

  /// No description provided for @setApDevIntro.
  ///
  /// In en, this message translates to:
  /// **'Developer tools are hidden by default to keep everyday charts uncluttered. Enable Developer Options to inspect the Aphelion Daemon IPC console, intent bus logs, and sidereal benchmarks.'**
  String get setApDevIntro;

  /// No description provided for @setApDevOptionsSub.
  ///
  /// In en, this message translates to:
  /// **'Show System Diagnostics, Aphelion Intent Console, and advanced debug tools.'**
  String get setApDevOptionsSub;

  /// No description provided for @setApDiagnostics.
  ///
  /// In en, this message translates to:
  /// **'DIAGNOSTICS & BENCHMARKS'**
  String get setApDiagnostics;

  /// No description provided for @setApOpenDiagnostics.
  ///
  /// In en, this message translates to:
  /// **'Open System Diagnostics & Intent Bus'**
  String get setApOpenDiagnostics;

  /// No description provided for @setApOpenStudio.
  ///
  /// In en, this message translates to:
  /// **'Open PARABOLA PowerGlove Studio'**
  String get setApOpenStudio;

  /// No description provided for @setApOpenGuide.
  ///
  /// In en, this message translates to:
  /// **'Open PARABOLA PowerGlove Language Guide'**
  String get setApOpenGuide;

  /// No description provided for @setApOpenSidereal.
  ///
  /// In en, this message translates to:
  /// **'Open Sidereal Diagnostics & Benchmarks'**
  String get setApOpenSidereal;

  /// No description provided for @setApTabsHeader.
  ///
  /// In en, this message translates to:
  /// **'BROWSER TABS & DESKTOP WINDOWS'**
  String get setApTabsHeader;

  /// No description provided for @setApMultiTab.
  ///
  /// In en, this message translates to:
  /// **'Multi-Tab Browser Mode'**
  String get setApMultiTab;

  /// No description provided for @setApMultiTabSub.
  ///
  /// In en, this message translates to:
  /// **'Open charts, cases, and tools in parallel tabs with Split View & epoch sync.'**
  String get setApMultiTabSub;

  /// No description provided for @setApMultiWindow.
  ///
  /// In en, this message translates to:
  /// **'Multiple Desktop Windows'**
  String get setApMultiWindow;

  /// No description provided for @setApMultiWindowSub.
  ///
  /// In en, this message translates to:
  /// **'Allow popping tabs, charts, and cases into independent desktop OS windows.'**
  String get setApMultiWindowSub;

  /// No description provided for @setApLocationHeader.
  ///
  /// In en, this message translates to:
  /// **'LOCATION & TIMEZONE'**
  String get setApLocationHeader;

  /// No description provided for @setApCurrentLocation.
  ///
  /// In en, this message translates to:
  /// **'Current Location'**
  String get setApCurrentLocation;

  /// No description provided for @setApLocationUnavailable.
  ///
  /// In en, this message translates to:
  /// **'Location not available'**
  String get setApLocationUnavailable;

  /// No description provided for @setApDetectFailed.
  ///
  /// In en, this message translates to:
  /// **'Could not detect location. Try setting it manually below.'**
  String get setApDetectFailed;

  /// No description provided for @setApResetLocationTitle.
  ///
  /// In en, this message translates to:
  /// **'Reset Location to Auto-Detect?'**
  String get setApResetLocationTitle;

  /// No description provided for @setApResetAuto.
  ///
  /// In en, this message translates to:
  /// **'Reset to Auto-Detect'**
  String get setApResetAuto;

  /// No description provided for @setApEditManual.
  ///
  /// In en, this message translates to:
  /// **'Edit Manual Location'**
  String get setApEditManual;

  /// No description provided for @setApSetManual.
  ///
  /// In en, this message translates to:
  /// **'Set Manual Location'**
  String get setApSetManual;

  /// No description provided for @setApLocName.
  ///
  /// In en, this message translates to:
  /// **'Location Name (e.g. Brooklyn, NY)'**
  String get setApLocName;

  /// No description provided for @setApLatitude.
  ///
  /// In en, this message translates to:
  /// **'Latitude'**
  String get setApLatitude;

  /// No description provided for @setApLongitude.
  ///
  /// In en, this message translates to:
  /// **'Longitude'**
  String get setApLongitude;

  /// No description provided for @setApTimezone.
  ///
  /// In en, this message translates to:
  /// **'Timezone (e.g. America/New_York)'**
  String get setApTimezone;

  /// No description provided for @setApErrName.
  ///
  /// In en, this message translates to:
  /// **'Please enter a location name.'**
  String get setApErrName;

  /// No description provided for @setApErrLat.
  ///
  /// In en, this message translates to:
  /// **'Enter a valid latitude (-90 to 90).'**
  String get setApErrLat;

  /// No description provided for @setApErrLon.
  ///
  /// In en, this message translates to:
  /// **'Enter a valid longitude (-180 to 180).'**
  String get setApErrLon;

  /// No description provided for @setApErrTz.
  ///
  /// In en, this message translates to:
  /// **'Please enter a timezone.'**
  String get setApErrTz;

  /// No description provided for @setApManualSaved.
  ///
  /// In en, this message translates to:
  /// **'Manual location saved.'**
  String get setApManualSaved;

  /// No description provided for @setApHex.
  ///
  /// In en, this message translates to:
  /// **'Hex (#RRGGBB)'**
  String get setApHex;

  /// No description provided for @toolSidComparisonError.
  ///
  /// In en, this message translates to:
  /// **'Comparison error: {error}'**
  String toolSidComparisonError(Object error);

  /// No description provided for @toolSidBody.
  ///
  /// In en, this message translates to:
  /// **'Body'**
  String get toolSidBody;

  /// No description provided for @toolSidOps.
  ///
  /// In en, this message translates to:
  /// **'{count} ops'**
  String toolSidOps(Object count);

  /// No description provided for @toolSidSiderealObservatory.
  ///
  /// In en, this message translates to:
  /// **'SIDEREAL OBSERVATORY'**
  String get toolSidSiderealObservatory;

  /// No description provided for @toolSidReload.
  ///
  /// In en, this message translates to:
  /// **'Reload'**
  String get toolSidReload;

  /// No description provided for @toolSidCompare.
  ///
  /// In en, this message translates to:
  /// **'Compare'**
  String get toolSidCompare;

  /// No description provided for @toolSidDrift.
  ///
  /// In en, this message translates to:
  /// **'Drift'**
  String get toolSidDrift;

  /// No description provided for @toolSidDiagnostics.
  ///
  /// In en, this message translates to:
  /// **'Diagnostics'**
  String get toolSidDiagnostics;

  /// No description provided for @toolSidBenchmarks.
  ///
  /// In en, this message translates to:
  /// **'Benchmarks'**
  String get toolSidBenchmarks;

  /// No description provided for @toolSidComparedConfigurations.
  ///
  /// In en, this message translates to:
  /// **'COMPARED CONFIGURATIONS'**
  String get toolSidComparedConfigurations;

  /// No description provided for @toolSidNativeLibparabolaSoNotLoadedShowingPreviewSa.
  ///
  /// In en, this message translates to:
  /// **'Native libparabola.so not loaded — showing preview sample coordinates.'**
  String get toolSidNativeLibparabolaSoNotLoadedShowingPreviewSa;

  /// No description provided for @toolSidEpochSweepHorizon.
  ///
  /// In en, this message translates to:
  /// **'EPOCH SWEEP HORIZON'**
  String get toolSidEpochSweepHorizon;

  /// No description provided for @toolSidModern18002200.
  ///
  /// In en, this message translates to:
  /// **'Modern (1800–2200)'**
  String get toolSidModern18002200;

  /// No description provided for @toolSidHistorical10002500.
  ///
  /// In en, this message translates to:
  /// **'Historical (-1000–2500)'**
  String get toolSidHistorical10002500;

  /// No description provided for @toolSidDeepTime50005000.
  ///
  /// In en, this message translates to:
  /// **'Deep Time (-5000–5000)'**
  String get toolSidDeepTime50005000;

  /// No description provided for @toolSidNoDriftSeriesLoaded.
  ///
  /// In en, this message translates to:
  /// **'No drift series loaded.'**
  String get toolSidNoDriftSeriesLoaded;

  /// No description provided for @toolSidAyanamshaProgressionPrecessionalDivergence.
  ///
  /// In en, this message translates to:
  /// **'AYANAMSHA PROGRESSION & PRECESSIONAL DIVERGENCE'**
  String get toolSidAyanamshaProgressionPrecessionalDivergence;

  /// No description provided for @toolSidReproducibilityFingerprint.
  ///
  /// In en, this message translates to:
  /// **'REPRODUCIBILITY FINGERPRINT'**
  String get toolSidReproducibilityFingerprint;

  /// No description provided for @toolSidCopyFingerprint.
  ///
  /// In en, this message translates to:
  /// **'Copy Fingerprint'**
  String get toolSidCopyFingerprint;

  /// No description provided for @toolSidFingerprintCopied.
  ///
  /// In en, this message translates to:
  /// **'Fingerprint copied'**
  String get toolSidFingerprintCopied;

  /// No description provided for @toolSidEphemeris.
  ///
  /// In en, this message translates to:
  /// **'Ephemeris'**
  String get toolSidEphemeris;

  /// No description provided for @toolSidDeSpan.
  ///
  /// In en, this message translates to:
  /// **'DE Span'**
  String get toolSidDeSpan;

  /// No description provided for @toolSidPrecession.
  ///
  /// In en, this message translates to:
  /// **'Precession'**
  String get toolSidPrecession;

  /// No description provided for @toolSidCitation.
  ///
  /// In en, this message translates to:
  /// **'Citation'**
  String get toolSidCitation;

  /// No description provided for @toolSidNutation.
  ///
  /// In en, this message translates to:
  /// **'Nutation'**
  String get toolSidNutation;

  /// No description provided for @toolSidFrameBias.
  ///
  /// In en, this message translates to:
  /// **'Frame Bias'**
  String get toolSidFrameBias;

  /// No description provided for @toolSidRefFrame.
  ///
  /// In en, this message translates to:
  /// **'Ref Frame'**
  String get toolSidRefFrame;

  /// No description provided for @toolSidProjection.
  ///
  /// In en, this message translates to:
  /// **'Projection'**
  String get toolSidProjection;

  /// No description provided for @toolSidValidSpan.
  ///
  /// In en, this message translates to:
  /// **'Valid Span'**
  String get toolSidValidSpan;

  /// No description provided for @toolSidOrthogonality.
  ///
  /// In en, this message translates to:
  /// **'Orthogonality'**
  String get toolSidOrthogonality;

  /// No description provided for @toolSidFlags.
  ///
  /// In en, this message translates to:
  /// **'Flags'**
  String get toolSidFlags;

  /// No description provided for @toolSidRunning7WorkloadSuite.
  ///
  /// In en, this message translates to:
  /// **'RUNNING 7-WORKLOAD SUITE...'**
  String get toolSidRunning7WorkloadSuite;

  /// No description provided for @toolSidRun7WorkloadSiderealBenchmark.
  ///
  /// In en, this message translates to:
  /// **'RUN 7-WORKLOAD SIDEREAL BENCHMARK'**
  String get toolSidRun7WorkloadSiderealBenchmark;

  /// No description provided for @toolSidMeasuresTlsCachedSingleTransforms10BodyChart.
  ///
  /// In en, this message translates to:
  /// **'Measures TLS-cached single transforms, 10-body charts, 1k & 1M parallel Rayon 3D frame batches, multi-epoch DE441 sweeps, 6,000-day ayanamsha evaluations, and 5x5 matrix comparisons.'**
  String get toolSidMeasuresTlsCachedSingleTransforms10BodyChart;

  /// No description provided for @shellCustomPhoto.
  ///
  /// In en, this message translates to:
  /// **'Custom Photo'**
  String get shellCustomPhoto;

  /// No description provided for @shellSettingsHomeHeader.
  ///
  /// In en, this message translates to:
  /// **'HOME'**
  String get shellSettingsHomeHeader;

  /// No description provided for @shellSetKeyboard.
  ///
  /// In en, this message translates to:
  /// **'Keyboard Shortcuts'**
  String get shellSetKeyboard;

  /// No description provided for @shellSetKeyboardSub.
  ///
  /// In en, this message translates to:
  /// **'Every action, rebindable; export and import your keys (press ? anywhere)'**
  String get shellSetKeyboardSub;

  /// No description provided for @shellSetLink.
  ///
  /// In en, this message translates to:
  /// **'PARABOLA Link'**
  String get shellSetLink;

  /// No description provided for @shellSetLinkSub.
  ///
  /// In en, this message translates to:
  /// **'Let your scripts and apps use PARABOLA on this device: data in, astrology out'**
  String get shellSetLinkSub;

  /// No description provided for @shellSetHomeNow.
  ///
  /// In en, this message translates to:
  /// **'Open to Here & Now'**
  String get shellSetHomeNow;

  /// No description provided for @shellSetHomeNowSub.
  ///
  /// In en, this message translates to:
  /// **'Start on the live chart of this moment where you are; cases get their own tab'**
  String get shellSetHomeNowSub;

  /// No description provided for @shellSettingsAppearanceHeader.
  ///
  /// In en, this message translates to:
  /// **'APPEARANCE & CHART GLASS'**
  String get shellSettingsAppearanceHeader;

  /// No description provided for @shellSetThemes.
  ///
  /// In en, this message translates to:
  /// **'Themes, Accessibility & Screen Reader'**
  String get shellSetThemes;

  /// No description provided for @shellSetThemesSub.
  ///
  /// In en, this message translates to:
  /// **'Palettes, custom colors, high contrast & spoken wheel'**
  String get shellSetThemesSub;

  /// No description provided for @shellWallpaperBlurSummary.
  ///
  /// In en, this message translates to:
  /// **'{wallpaper} • Blur {blur}'**
  String shellWallpaperBlurSummary(String wallpaper, int blur);

  /// No description provided for @shellSettingsKnowledgeHeader.
  ///
  /// In en, this message translates to:
  /// **'KNOWLEDGE & ALERTS'**
  String get shellSettingsKnowledgeHeader;

  /// No description provided for @shellAllLensesEnabled.
  ///
  /// In en, this message translates to:
  /// **'All lenses enabled'**
  String get shellAllLensesEnabled;

  /// No description provided for @shellSetOpenKb.
  ///
  /// In en, this message translates to:
  /// **'Open Knowledgebase Screen'**
  String get shellSetOpenKb;

  /// No description provided for @shellSetOpenKbSub.
  ///
  /// In en, this message translates to:
  /// **'Browse NASA reference, traditions & custom articles'**
  String get shellSetOpenKbSub;

  /// No description provided for @shellSetNotifications.
  ///
  /// In en, this message translates to:
  /// **'Notification Bus & Client Alerts'**
  String get shellSetNotifications;

  /// No description provided for @shellSetNotificationsSub.
  ///
  /// In en, this message translates to:
  /// **'Advance transits, lunations, ZR shifts & opt-in client check-ins'**
  String get shellSetNotificationsSub;

  /// No description provided for @shellSetBackup.
  ///
  /// In en, this message translates to:
  /// **'Vault Backup, Encryption & Sync'**
  String get shellSetBackup;

  /// No description provided for @shellSetBackupSub.
  ///
  /// In en, this message translates to:
  /// **'Full-vault or selective encryption, encrypted backups & Recovery Bin'**
  String get shellSetBackupSub;

  /// No description provided for @shellSetRecoveryBinSub.
  ///
  /// In en, this message translates to:
  /// **'Restore deleted cases, notes, media & overwritten chart revisions'**
  String get shellSetRecoveryBinSub;

  /// No description provided for @shellSettingsDevHeader.
  ///
  /// In en, this message translates to:
  /// **'DEVELOPER & DIAGNOSTICS'**
  String get shellSettingsDevHeader;

  /// No description provided for @shellSetDevOptions.
  ///
  /// In en, this message translates to:
  /// **'Developer Options'**
  String get shellSetDevOptions;

  /// No description provided for @shellSetDevOptionsSub.
  ///
  /// In en, this message translates to:
  /// **'Show daemon & ephemeris diagnostic controls'**
  String get shellSetDevOptionsSub;

  /// No description provided for @shellSetIntentConsole.
  ///
  /// In en, this message translates to:
  /// **'Aphelion Intent Bus Console'**
  String get shellSetIntentConsole;

  /// No description provided for @shellSetIntentConsoleSub.
  ///
  /// In en, this message translates to:
  /// **'Run raw daemon intent commands'**
  String get shellSetIntentConsoleSub;

  /// No description provided for @shellSetPowerGlove.
  ///
  /// In en, this message translates to:
  /// **'PARABOLA PowerGlove Studio & Guide'**
  String get shellSetPowerGlove;

  /// No description provided for @shellSetPowerGloveSub.
  ///
  /// In en, this message translates to:
  /// **'Complex cross-time queries & `.pcalc.json` Case scripts'**
  String get shellSetPowerGloveSub;

  /// No description provided for @shellSettingsInvestigatorHeader.
  ///
  /// In en, this message translates to:
  /// **'INVESTIGATOR & CHART DEFAULTS'**
  String get shellSettingsInvestigatorHeader;

  /// No description provided for @shellProfile.
  ///
  /// In en, this message translates to:
  /// **'Profile'**
  String get shellProfile;

  /// No description provided for @shellSetProfileSub.
  ///
  /// In en, this message translates to:
  /// **'Set up your personal profile & natal case'**
  String get shellSetProfileSub;

  /// No description provided for @shellSetLocation.
  ///
  /// In en, this message translates to:
  /// **'Here & Now Location'**
  String get shellSetLocation;

  /// No description provided for @shellSettingsWorkspaceHeader.
  ///
  /// In en, this message translates to:
  /// **'WORKSPACE, TABS & WINDOWS'**
  String get shellSettingsWorkspaceHeader;

  /// No description provided for @shellSetMultiTab.
  ///
  /// In en, this message translates to:
  /// **'Multi-Tab Browser Mode'**
  String get shellSetMultiTab;

  /// No description provided for @shellSetMultiTabSub.
  ///
  /// In en, this message translates to:
  /// **'Open charts, cases, and tools in parallel tabs & Split View'**
  String get shellSetMultiTabSub;

  /// No description provided for @shellSetMultiWindow.
  ///
  /// In en, this message translates to:
  /// **'Multiple Desktop Windows'**
  String get shellSetMultiWindow;

  /// No description provided for @shellSetMultiWindowSub.
  ///
  /// In en, this message translates to:
  /// **'Pop charts & cases into independent OS windows on desktop'**
  String get shellSetMultiWindowSub;

  /// No description provided for @shellSetReopenTabs.
  ///
  /// In en, this message translates to:
  /// **'Reopen Tabs on Startup'**
  String get shellSetReopenTabs;

  /// No description provided for @shellSetReopenTabsSub.
  ///
  /// In en, this message translates to:
  /// **'Restore saved workspace tabs between sessions'**
  String get shellSetReopenTabsSub;

  /// No description provided for @shellSetTabBarPosition.
  ///
  /// In en, this message translates to:
  /// **'Tab Bar Position'**
  String get shellSetTabBarPosition;

  /// No description provided for @shellTop.
  ///
  /// In en, this message translates to:
  /// **'Top'**
  String get shellTop;

  /// No description provided for @shellBottom.
  ///
  /// In en, this message translates to:
  /// **'Bottom'**
  String get shellBottom;

  /// No description provided for @shellSetNewWindowSub.
  ///
  /// In en, this message translates to:
  /// **'Launch an independent PARABOLA workspace window'**
  String get shellSetNewWindowSub;

  /// No description provided for @shellSettingsAboutHeader.
  ///
  /// In en, this message translates to:
  /// **'ABOUT & OPEN SOURCE'**
  String get shellSettingsAboutHeader;

  /// No description provided for @shellSetSupportSub.
  ///
  /// In en, this message translates to:
  /// **'Voluntary sponsorships & community links'**
  String get shellSetSupportSub;

  /// No description provided for @shellSetReport.
  ///
  /// In en, this message translates to:
  /// **'Report a Problem or Idea'**
  String get shellSetReport;

  /// No description provided for @shellSetReportSub.
  ///
  /// In en, this message translates to:
  /// **'Goes to the developer. Anonymous unless you add your email.'**
  String get shellSetReportSub;

  /// No description provided for @shellVersion.
  ///
  /// In en, this message translates to:
  /// **'Version'**
  String get shellVersion;

  /// No description provided for @shellSetLicenses.
  ///
  /// In en, this message translates to:
  /// **'Open-Source Licenses & Attributions'**
  String get shellSetLicenses;

  /// No description provided for @setApCustomImageDim.
  ///
  /// In en, this message translates to:
  /// **'Custom image • Dim {percent}%'**
  String setApCustomImageDim(int percent);

  /// No description provided for @setApPresetBlur.
  ///
  /// In en, this message translates to:
  /// **'{name} • Blur {blur}'**
  String setApPresetBlur(String name, String blur);

  /// No description provided for @setApGlyphsCustomOn.
  ///
  /// In en, this message translates to:
  /// **'{count} customised • Dynamic Sun & Moon on'**
  String setApGlyphsCustomOn(int count);

  /// No description provided for @setApGlyphsCustomOff.
  ///
  /// In en, this message translates to:
  /// **'{count} customised • Dynamic Sun & Moon off'**
  String setApGlyphsCustomOff(int count);

  /// No description provided for @setApLensesActive.
  ///
  /// In en, this message translates to:
  /// **'{count} lenses active ({names})'**
  String setApLensesActive(int count, String names);

  /// No description provided for @setApWcagAaa.
  ///
  /// In en, this message translates to:
  /// **'WCAG AAA ({ratio}:1)'**
  String setApWcagAaa(String ratio);

  /// No description provided for @setApWcagAa.
  ///
  /// In en, this message translates to:
  /// **'WCAG AA ({ratio}:1)'**
  String setApWcagAa(String ratio);

  /// No description provided for @setApLowContrast.
  ///
  /// In en, this message translates to:
  /// **'Low Contrast ({ratio}:1)'**
  String setApLowContrast(String ratio);

  /// No description provided for @setApThemeCardActive.
  ///
  /// In en, this message translates to:
  /// **'{name} theme. {subtitle}. Currently active.'**
  String setApThemeCardActive(String name, String subtitle);

  /// No description provided for @setApThemeCardInactive.
  ///
  /// In en, this message translates to:
  /// **'{name} theme. {subtitle}. Double tap to activate.'**
  String setApThemeCardInactive(String name, String subtitle);

  /// No description provided for @setApThemeActivated.
  ///
  /// In en, this message translates to:
  /// **'Activated {name} theme.'**
  String setApThemeActivated(String name);

  /// No description provided for @setApDeleteThemeTooltip.
  ///
  /// In en, this message translates to:
  /// **'Delete custom theme {name}'**
  String setApDeleteThemeTooltip(String name);

  /// No description provided for @setApDeleteThemeBody.
  ///
  /// In en, this message translates to:
  /// **'Delete custom theme \"{name}\" from your Vault?'**
  String setApDeleteThemeBody(String name);

  /// No description provided for @setApAuditTextBg.
  ///
  /// In en, this message translates to:
  /// **'Text/Bg {ratio}:1'**
  String setApAuditTextBg(String ratio);

  /// No description provided for @setApAuditTextCard.
  ///
  /// In en, this message translates to:
  /// **'Text/Card {ratio}:1'**
  String setApAuditTextCard(String ratio);

  /// No description provided for @setApAuditMuted.
  ///
  /// In en, this message translates to:
  /// **'Muted {ratio}:1'**
  String setApAuditMuted(String ratio);

  /// No description provided for @setApThemeSavedAnnounce.
  ///
  /// In en, this message translates to:
  /// **'Saved and activated custom theme {name}.'**
  String setApThemeSavedAnnounce(String name);

  /// No description provided for @setApThemeSavedSnack.
  ///
  /// In en, this message translates to:
  /// **'Saved & activated \"{name}\"'**
  String setApThemeSavedSnack(String name);

  /// No description provided for @setApTextSize.
  ///
  /// In en, this message translates to:
  /// **'Text size: {percent}%'**
  String setApTextSize(int percent);

  /// No description provided for @setApDisplaySize.
  ///
  /// In en, this message translates to:
  /// **'Display size: {percent}%'**
  String setApDisplaySize(int percent);

  /// No description provided for @setApPercentSpoken.
  ///
  /// In en, this message translates to:
  /// **'{percent} percent'**
  String setApPercentSpoken(int percent);

  /// No description provided for @setApDisplayCapped.
  ///
  /// In en, this message translates to:
  /// **'This screen fits up to {max}%, so {applied}% is used here. Larger screens use the full size.'**
  String setApDisplayCapped(String max, String applied);

  /// No description provided for @setApLocSource.
  ///
  /// In en, this message translates to:
  /// **'Source: {source}'**
  String setApLocSource(String source);

  /// No description provided for @setApLocFallback.
  ///
  /// In en, this message translates to:
  /// **' (fallback)'**
  String get setApLocFallback;

  /// No description provided for @setApLocManualActive.
  ///
  /// In en, this message translates to:
  /// **' • Manual override active'**
  String get setApLocManualActive;

  /// No description provided for @setApDetecting.
  ///
  /// In en, this message translates to:
  /// **'Detecting…'**
  String get setApDetecting;

  /// No description provided for @setApUseCurrent.
  ///
  /// In en, this message translates to:
  /// **'Use Current Location'**
  String get setApUseCurrent;

  /// No description provided for @setApResetLocationBody.
  ///
  /// In en, this message translates to:
  /// **'This will clear your manual location override and let PARABOLA detect your location automatically again.'**
  String get setApResetLocationBody;

  /// No description provided for @setApManualNote.
  ///
  /// In en, this message translates to:
  /// **'The manual override is used for “Here & Now” skies and as the default location when creating new charts. Auto-detection is resumed when you clear the override.'**
  String get setApManualNote;

  /// No description provided for @setApManualDialogIntro.
  ///
  /// In en, this message translates to:
  /// **'Enter your location coordinates. PARABOLA will use this instead of auto-detected GPS for “Here & Now” charts.'**
  String get setApManualDialogIntro;

  /// No description provided for @setApSetLocationFailed.
  ///
  /// In en, this message translates to:
  /// **'Failed to set location: {error}'**
  String setApSetLocationFailed(String error);

  /// No description provided for @setApPickColor.
  ///
  /// In en, this message translates to:
  /// **'Pick {name} Color'**
  String setApPickColor(String name);

  /// No description provided for @featPsPhaseNewMoon.
  ///
  /// In en, this message translates to:
  /// **'New Moon'**
  String get featPsPhaseNewMoon;

  /// No description provided for @featPsPhaseWaxingCrescent.
  ///
  /// In en, this message translates to:
  /// **'Waxing Crescent'**
  String get featPsPhaseWaxingCrescent;

  /// No description provided for @featPsPhaseFirstQuarter.
  ///
  /// In en, this message translates to:
  /// **'First Quarter'**
  String get featPsPhaseFirstQuarter;

  /// No description provided for @featPsPhaseWaxingGibbous.
  ///
  /// In en, this message translates to:
  /// **'Waxing Gibbous'**
  String get featPsPhaseWaxingGibbous;

  /// No description provided for @featPsPhaseFullMoon.
  ///
  /// In en, this message translates to:
  /// **'Full Moon'**
  String get featPsPhaseFullMoon;

  /// No description provided for @featPsPhaseWaningGibbous.
  ///
  /// In en, this message translates to:
  /// **'Waning Gibbous'**
  String get featPsPhaseWaningGibbous;

  /// No description provided for @featPsPhaseLastQuarter.
  ///
  /// In en, this message translates to:
  /// **'Last Quarter'**
  String get featPsPhaseLastQuarter;

  /// No description provided for @featPsPhaseWaningCrescent.
  ///
  /// In en, this message translates to:
  /// **'Waning Crescent'**
  String get featPsPhaseWaningCrescent;

  /// No description provided for @featPsEngineUnavailable.
  ///
  /// In en, this message translates to:
  /// **'Laminar One / Rust engine is unavailable in this environment.'**
  String get featPsEngineUnavailable;

  /// No description provided for @featPsWatchDefaultCase.
  ///
  /// In en, this message translates to:
  /// **'Watch • {title}'**
  String featPsWatchDefaultCase(Object title);

  /// No description provided for @featPsWatchDefault.
  ///
  /// In en, this message translates to:
  /// **'Custom Celestial Pattern Watch'**
  String get featPsWatchDefault;

  /// No description provided for @featPsSaveWatchTitle.
  ///
  /// In en, this message translates to:
  /// **'Save Pattern Alert Watch'**
  String get featPsSaveWatchTitle;

  /// No description provided for @featPsWatchLabel.
  ///
  /// In en, this message translates to:
  /// **'Watch Label'**
  String get featPsWatchLabel;

  /// No description provided for @featPsWatchFallback.
  ///
  /// In en, this message translates to:
  /// **'Celestial Watch'**
  String get featPsWatchFallback;

  /// No description provided for @featPsWatchSaved.
  ///
  /// In en, this message translates to:
  /// **'Saved Pattern Watch rule for push monitoring.'**
  String get featPsWatchSaved;

  /// No description provided for @featPsWatchSaveFailed.
  ///
  /// In en, this message translates to:
  /// **'Could not save watch: {error}'**
  String featPsWatchSaveFailed(Object error);

  /// No description provided for @featPsDispatched.
  ///
  /// In en, this message translates to:
  /// **'Dispatched notification for {title} ({link})'**
  String featPsDispatched(Object title, Object link);

  /// No description provided for @featPsQueued.
  ///
  /// In en, this message translates to:
  /// **'Alert queued in-app (OS notification permission/daemon unavailable)'**
  String get featPsQueued;

  /// No description provided for @featPsPushSent.
  ///
  /// In en, this message translates to:
  /// **'Push notification sent: {title}'**
  String featPsPushSent(Object title);

  /// No description provided for @featPsPreview.
  ///
  /// In en, this message translates to:
  /// **'Notification preview prepared (tap KB link to read guide)'**
  String get featPsPreview;

  /// No description provided for @featPsTitle.
  ///
  /// In en, this message translates to:
  /// **'PATTERN & RETURN SEARCH'**
  String get featPsTitle;

  /// No description provided for @featPsTabAspect.
  ///
  /// In en, this message translates to:
  /// **'ASPECT & EPOCH SEARCH'**
  String get featPsTabAspect;

  /// No description provided for @featPsTabReturns.
  ///
  /// In en, this message translates to:
  /// **'RETURNS & PUSH ALERTS'**
  String get featPsTabReturns;

  /// No description provided for @featPsTabKb.
  ///
  /// In en, this message translates to:
  /// **'KNOWLEDGEBASE'**
  String get featPsTabKb;

  /// No description provided for @featPsContext.
  ///
  /// In en, this message translates to:
  /// **'CHART / SUBJECT CONTEXT (OPTIONAL FOR RETURNS & TWIN SEARCH)'**
  String get featPsContext;

  /// No description provided for @featPsSelectCase.
  ///
  /// In en, this message translates to:
  /// **'Select Saved Case (for Saturn Return, etc.)'**
  String get featPsSelectCase;

  /// No description provided for @featPsNoCase.
  ///
  /// In en, this message translates to:
  /// **'None (Sky-Only Global Search)'**
  String get featPsNoCase;

  /// No description provided for @featPsMatchChart.
  ///
  /// In en, this message translates to:
  /// **'Match Chart\'s Sky Pattern'**
  String get featPsMatchChart;

  /// No description provided for @featPsPresetGreatConj.
  ///
  /// In en, this message translates to:
  /// **'Great Conjunction (♃☌♄)'**
  String get featPsPresetGreatConj;

  /// No description provided for @featPsPresetSaturnPluto.
  ///
  /// In en, this message translates to:
  /// **'Saturn–Pluto (♄☌♇)'**
  String get featPsPresetSaturnPluto;

  /// No description provided for @featPsPresetUranusPluto.
  ///
  /// In en, this message translates to:
  /// **'Uranus–Pluto □'**
  String get featPsPresetUranusPluto;

  /// No description provided for @featPsPresetOuterTriple.
  ///
  /// In en, this message translates to:
  /// **'Outer Triple (♅☌♆☌♇)'**
  String get featPsPresetOuterTriple;

  /// No description provided for @featPsPresetFullMoonT.
  ///
  /// In en, this message translates to:
  /// **'Full Moon ♂□♄'**
  String get featPsPresetFullMoonT;

  /// No description provided for @featPsPresetSaturnReturn.
  ///
  /// In en, this message translates to:
  /// **'Saturn Return (5° Approaching)'**
  String get featPsPresetSaturnReturn;

  /// No description provided for @featPsPresetJupiterReturn.
  ///
  /// In en, this message translates to:
  /// **'Jupiter Return'**
  String get featPsPresetJupiterReturn;

  /// No description provided for @featPsPresetUranusOpp.
  ///
  /// In en, this message translates to:
  /// **'Uranus Opposition'**
  String get featPsPresetUranusOpp;

  /// No description provided for @featPsPresetNodalReturn.
  ///
  /// In en, this message translates to:
  /// **'Nodal Return'**
  String get featPsPresetNodalReturn;

  /// No description provided for @featPsCombination.
  ///
  /// In en, this message translates to:
  /// **'ASPECT COMBINATION'**
  String get featPsCombination;

  /// No description provided for @featPsAll.
  ///
  /// In en, this message translates to:
  /// **'ALL (AND)'**
  String get featPsAll;

  /// No description provided for @featPsAny.
  ///
  /// In en, this message translates to:
  /// **'ANY (OR)'**
  String get featPsAny;

  /// No description provided for @featPsAddClause.
  ///
  /// In en, this message translates to:
  /// **'Add Clause'**
  String get featPsAddClause;

  /// No description provided for @featPsSeparatePhases.
  ///
  /// In en, this message translates to:
  /// **'Separate Results by Moon Phases'**
  String get featPsSeparatePhases;

  /// No description provided for @featPsSeparatePhasesSub.
  ///
  /// In en, this message translates to:
  /// **'Splits multi-week/multi-month transits at exact 45° lunar octants and groups matches by Moon phase.'**
  String get featPsSeparatePhasesSub;

  /// No description provided for @featPsPhaseFilter.
  ///
  /// In en, this message translates to:
  /// **'{phase} Moon phase filter'**
  String featPsPhaseFilter(Object phase);

  /// No description provided for @featPsEclipseOnly.
  ///
  /// In en, this message translates to:
  /// **'Eclipse Only'**
  String get featPsEclipseOnly;

  /// No description provided for @featPsHorizon.
  ///
  /// In en, this message translates to:
  /// **'TIME HORIZON & SCAN ORDER (DE441 FULL 30,390-YEAR RANGE)'**
  String get featPsHorizon;

  /// No description provided for @featPsAllTime.
  ///
  /// In en, this message translates to:
  /// **'All Time (13,200 BCE – 17,191 CE)'**
  String get featPsAllTime;

  /// No description provided for @featPsPm500.
  ///
  /// In en, this message translates to:
  /// **'±500 Years'**
  String get featPsPm500;

  /// No description provided for @featPsCustomYears.
  ///
  /// In en, this message translates to:
  /// **'Custom Years'**
  String get featPsCustomYears;

  /// No description provided for @featPsStartYear.
  ///
  /// In en, this message translates to:
  /// **'Start Year (neg = BCE)'**
  String get featPsStartYear;

  /// No description provided for @featPsEndYear.
  ///
  /// In en, this message translates to:
  /// **'End Year'**
  String get featPsEndYear;

  /// No description provided for @featPsNearest.
  ///
  /// In en, this message translates to:
  /// **'Nearest'**
  String get featPsNearest;

  /// No description provided for @featPsChronological.
  ///
  /// In en, this message translates to:
  /// **'Chronological'**
  String get featPsChronological;

  /// No description provided for @featPsReverse.
  ///
  /// In en, this message translates to:
  /// **'Reverse'**
  String get featPsReverse;

  /// No description provided for @featPsMax.
  ///
  /// In en, this message translates to:
  /// **'Max {n}'**
  String featPsMax(int n);

  /// No description provided for @featPsScanning.
  ///
  /// In en, this message translates to:
  /// **'SCANNING DE441...'**
  String get featPsScanning;

  /// No description provided for @featPsSearchTime.
  ///
  /// In en, this message translates to:
  /// **'SEARCH ACROSS TIME'**
  String get featPsSearchTime;

  /// No description provided for @featPsSaveWatch.
  ///
  /// In en, this message translates to:
  /// **'Save Alert Watch'**
  String get featPsSaveWatch;

  /// No description provided for @featPsMatchesBanner.
  ///
  /// In en, this message translates to:
  /// **'{count} MATCHES  •  {ms} ms  •  {evals} evals'**
  String featPsMatchesBanner(Object count, Object ms, Object evals);

  /// No description provided for @featPsGroupLabel.
  ///
  /// In en, this message translates to:
  /// **'{phase} lunar phase, {count} matches'**
  String featPsGroupLabel(Object phase, Object count);

  /// No description provided for @featPsReadGuide.
  ///
  /// In en, this message translates to:
  /// **'Read {phase} Knowledgebase Guide'**
  String featPsReadGuide(Object phase);

  /// No description provided for @featPsNoPhaseMatches.
  ///
  /// In en, this message translates to:
  /// **'No matches in this lunar phase.'**
  String get featPsNoPhaseMatches;

  /// No description provided for @featPsMidpoint.
  ///
  /// In en, this message translates to:
  /// **'Midpoint…'**
  String get featPsMidpoint;

  /// No description provided for @featPsNatalFixed.
  ///
  /// In en, this message translates to:
  /// **'Natal/Fixed°'**
  String get featPsNatalFixed;

  /// No description provided for @featPsSkyBody.
  ///
  /// In en, this message translates to:
  /// **'Sky Body'**
  String get featPsSkyBody;

  /// No description provided for @featPsLon.
  ///
  /// In en, this message translates to:
  /// **'Lon °'**
  String get featPsLon;

  /// No description provided for @featPsOrb.
  ///
  /// In en, this message translates to:
  /// **'Orb °'**
  String get featPsOrb;

  /// No description provided for @featPsApplyingOnly.
  ///
  /// In en, this message translates to:
  /// **'Applying Only'**
  String get featPsApplyingOnly;

  /// No description provided for @featPsRemoveClause.
  ///
  /// In en, this message translates to:
  /// **'Remove clause'**
  String get featPsRemoveClause;

  /// No description provided for @featPsEclipse.
  ///
  /// In en, this message translates to:
  /// **'ECLIPSE: {kind}'**
  String featPsEclipse(Object kind);

  /// No description provided for @featPsWindow.
  ///
  /// In en, this message translates to:
  /// **'Window: {start}  →  {end}  ({days}d, peak orb {orb}°)'**
  String featPsWindow(Object start, Object end, Object days, Object orb);

  /// No description provided for @featPsApplying.
  ///
  /// In en, this message translates to:
  /// **'applying'**
  String get featPsApplying;

  /// No description provided for @featPsSeparating.
  ///
  /// In en, this message translates to:
  /// **'separating'**
  String get featPsSeparating;

  /// No description provided for @featPsPass.
  ///
  /// In en, this message translates to:
  /// **'Pass {n}: {date}'**
  String featPsPass(Object n, Object date);

  /// No description provided for @featPsOpenChart.
  ///
  /// In en, this message translates to:
  /// **'Open Chart'**
  String get featPsOpenChart;

  /// No description provided for @featPsUpcoming.
  ///
  /// In en, this message translates to:
  /// **'UPCOMING LIFECYCLE RETURNS & PUSH NOTIFICATIONS'**
  String get featPsUpcoming;

  /// No description provided for @featPsUpcomingSub.
  ///
  /// In en, this message translates to:
  /// **'Automatically scans saved Vault Cases for approaching Saturn Returns (5° applying orb), Saturn Oppositions/Squares, Jupiter Returns, Uranus Oppositions, Nodal/Chiron Returns, plus custom Watch Rules—each linked to Knowledgebase preparation guides.'**
  String get featPsUpcomingSub;

  /// No description provided for @featPsNext30d.
  ///
  /// In en, this message translates to:
  /// **'Next 30 days'**
  String get featPsNext30d;

  /// No description provided for @featPsNext6m.
  ///
  /// In en, this message translates to:
  /// **'Next 6 months'**
  String get featPsNext6m;

  /// No description provided for @featPsNext1y.
  ///
  /// In en, this message translates to:
  /// **'Next 1 year'**
  String get featPsNext1y;

  /// No description provided for @featPsNext2y.
  ///
  /// In en, this message translates to:
  /// **'Next 2 years'**
  String get featPsNext2y;

  /// No description provided for @featPsNext5y.
  ///
  /// In en, this message translates to:
  /// **'Next 5 years'**
  String get featPsNext5y;

  /// No description provided for @featPsScanAlerts.
  ///
  /// In en, this message translates to:
  /// **'Scan Alerts'**
  String get featPsScanAlerts;

  /// No description provided for @featPsNoAlerts.
  ///
  /// In en, this message translates to:
  /// **'No lifecycle returns or custom watches fall inside the selected lookahead window. Increase lookahead (e.g. 2–5 years) or save a custom Pattern Watch.'**
  String get featPsNoAlerts;

  /// No description provided for @featPsAboutToBegin.
  ///
  /// In en, this message translates to:
  /// **'ABOUT TO BEGIN'**
  String get featPsAboutToBegin;

  /// No description provided for @featPsExactImminent.
  ///
  /// In en, this message translates to:
  /// **'EXACT IMMINENT'**
  String get featPsExactImminent;

  /// No description provided for @featPsActiveWindow.
  ///
  /// In en, this message translates to:
  /// **'ACTIVE WINDOW'**
  String get featPsActiveWindow;

  /// No description provided for @featPsAlertDates.
  ///
  /// In en, this message translates to:
  /// **'Enters orb: {start}  •  Peak: {peak}  •  Exits: {end}'**
  String featPsAlertDates(Object start, Object peak, Object end);

  /// No description provided for @featPsSendPush.
  ///
  /// In en, this message translates to:
  /// **'Send Push Notification'**
  String get featPsSendPush;

  /// No description provided for @featPsSavedRules.
  ///
  /// In en, this message translates to:
  /// **'SAVED CUSTOM PATTERN WATCH RULES'**
  String get featPsSavedRules;

  /// No description provided for @featPsWatch.
  ///
  /// In en, this message translates to:
  /// **'Watch'**
  String get featPsWatch;

  /// No description provided for @featPsLookahead.
  ///
  /// In en, this message translates to:
  /// **'Lookahead: {days} days'**
  String featPsLookahead(int days);

  /// No description provided for @featPsDeleteWatch.
  ///
  /// In en, this message translates to:
  /// **'Delete saved watch'**
  String get featPsDeleteWatch;

  /// No description provided for @shellRefreshSky.
  ///
  /// In en, this message translates to:
  /// **'Refresh Current Sky'**
  String get shellRefreshSky;

  /// No description provided for @shellOpenLiveSkyWheel.
  ///
  /// In en, this message translates to:
  /// **'Open Live Sky Chart Wheel'**
  String get shellOpenLiveSkyWheel;

  /// No description provided for @shellLiveTransitMoment.
  ///
  /// In en, this message translates to:
  /// **'{place} • Live Transit Moment'**
  String shellLiveTransitMoment(String place);

  /// No description provided for @shellInspectTransitsHint.
  ///
  /// In en, this message translates to:
  /// **'Inspect transits, angles & exact positions now.'**
  String get shellInspectTransitsHint;

  /// No description provided for @shellPlanetariumCardHint.
  ///
  /// In en, this message translates to:
  /// **'Sky dome, altitude & horizon view'**
  String get shellPlanetariumCardHint;

  /// No description provided for @shellPlanetariumButton.
  ///
  /// In en, this message translates to:
  /// **'PLANETARIUM'**
  String get shellPlanetariumButton;

  /// No description provided for @shellExploreKbSubBooks.
  ///
  /// In en, this message translates to:
  /// **'NASA science & books'**
  String get shellExploreKbSubBooks;

  /// No description provided for @shellExploreKbSub.
  ///
  /// In en, this message translates to:
  /// **'NASA science & concepts'**
  String get shellExploreKbSub;

  /// No description provided for @shellExploreLibrary.
  ///
  /// In en, this message translates to:
  /// **'Resource Library'**
  String get shellExploreLibrary;

  /// No description provided for @shellExploreLibrarySub.
  ///
  /// In en, this message translates to:
  /// **'Classic texts, public domain'**
  String get shellExploreLibrarySub;

  /// No description provided for @shellExploreTimeScrubber.
  ///
  /// In en, this message translates to:
  /// **'Time Scrubber'**
  String get shellExploreTimeScrubber;

  /// No description provided for @shellExploreTimeScrubberSub.
  ///
  /// In en, this message translates to:
  /// **'Deep-time dial'**
  String get shellExploreTimeScrubberSub;

  /// No description provided for @shellExploreAspectSearch.
  ///
  /// In en, this message translates to:
  /// **'Aspect Search'**
  String get shellExploreAspectSearch;

  /// No description provided for @shellExploreAspectSearchSub.
  ///
  /// In en, this message translates to:
  /// **'All-time patterns'**
  String get shellExploreAspectSearchSub;

  /// No description provided for @shellExploreBackupSub.
  ///
  /// In en, this message translates to:
  /// **'Cloud & vault'**
  String get shellExploreBackupSub;

  /// No description provided for @shellExploreAppearanceSub.
  ///
  /// In en, this message translates to:
  /// **'Themes & accessibility'**
  String get shellExploreAppearanceSub;

  /// No description provided for @shellExploreMassImportSub.
  ///
  /// In en, this message translates to:
  /// **'From other apps'**
  String get shellExploreMassImportSub;

  /// No description provided for @shellExploreHeader.
  ///
  /// In en, this message translates to:
  /// **'EXPLORE & TOOLS'**
  String get shellExploreHeader;

  /// No description provided for @chartPinOntoWheel.
  ///
  /// In en, this message translates to:
  /// **'Pin onto wheel'**
  String get chartPinOntoWheel;

  /// No description provided for @chartPinStar.
  ///
  /// In en, this message translates to:
  /// **'Pin star onto wheel'**
  String get chartPinStar;

  /// No description provided for @chartPinNamed.
  ///
  /// In en, this message translates to:
  /// **'Pin {name} onto the wheel'**
  String chartPinNamed(String name);

  /// No description provided for @chartPinAsteroid.
  ///
  /// In en, this message translates to:
  /// **'Pin asteroid onto wheel'**
  String get chartPinAsteroid;

  /// No description provided for @chartArabicPartsTitle.
  ///
  /// In en, this message translates to:
  /// **'Arabic Parts Catalog (150+ Parts)'**
  String get chartArabicPartsTitle;

  /// No description provided for @chartArabicPartsSubtitle.
  ///
  /// In en, this message translates to:
  /// **'Off by default to keep charts uncluttered; browse & pin parts to the wheel.'**
  String get chartArabicPartsSubtitle;

  /// No description provided for @chartArabicPartsPlotPinned.
  ///
  /// In en, this message translates to:
  /// **'Plot Pinned Parts on Wheel ({count})'**
  String chartArabicPartsPlotPinned(int count);

  /// No description provided for @chartArabicPartsPinHint.
  ///
  /// In en, this message translates to:
  /// **'Tap any pin icon below to toggle its ◇ diamond marker on the chart.'**
  String get chartArabicPartsPinHint;

  /// No description provided for @chartArabicPartsSearchHint.
  ///
  /// In en, this message translates to:
  /// **'Search Arabic parts, formulas, topics...'**
  String get chartArabicPartsSearchHint;

  /// No description provided for @chartArabicPartsTraditional.
  ///
  /// In en, this message translates to:
  /// **'Traditional'**
  String get chartArabicPartsTraditional;

  /// No description provided for @chartArabicPartsShowing.
  ///
  /// In en, this message translates to:
  /// **'Showing {count} parts'**
  String chartArabicPartsShowing(int count);

  /// No description provided for @chartArabicPartsShowingOf.
  ///
  /// In en, this message translates to:
  /// **'Showing {count} of {total} parts'**
  String chartArabicPartsShowingOf(int count, int total);

  /// No description provided for @chartArabicPartsDayFormulas.
  ///
  /// In en, this message translates to:
  /// **' • Day formulas'**
  String get chartArabicPartsDayFormulas;

  /// No description provided for @chartArabicPartsNightFormulas.
  ///
  /// In en, this message translates to:
  /// **' • Night formulas'**
  String get chartArabicPartsNightFormulas;

  /// No description provided for @chartArabicPartsNoMatch.
  ///
  /// In en, this message translates to:
  /// **'No Arabic parts match this filter.'**
  String get chartArabicPartsNoMatch;

  /// No description provided for @chartArabicCatAll.
  ///
  /// In en, this message translates to:
  /// **'All'**
  String get chartArabicCatAll;

  /// No description provided for @chartArabicCatHermetic.
  ///
  /// In en, this message translates to:
  /// **'Hermetic'**
  String get chartArabicCatHermetic;

  /// No description provided for @chartArabicCatLove.
  ///
  /// In en, this message translates to:
  /// **'Love & Family'**
  String get chartArabicCatLove;

  /// No description provided for @chartArabicCatCareer.
  ///
  /// In en, this message translates to:
  /// **'Career & Wealth'**
  String get chartArabicCatCareer;

  /// No description provided for @chartArabicCatMind.
  ///
  /// In en, this message translates to:
  /// **'Mind & Spirit'**
  String get chartArabicCatMind;

  /// No description provided for @chartArabicCatHealth.
  ///
  /// In en, this message translates to:
  /// **'Health & Crisis'**
  String get chartArabicCatHealth;

  /// No description provided for @chartArabicCatTravel.
  ///
  /// In en, this message translates to:
  /// **'Travel & Destiny'**
  String get chartArabicCatTravel;

  /// No description provided for @chartArabicCatGeneral.
  ///
  /// In en, this message translates to:
  /// **'General'**
  String get chartArabicCatGeneral;

  /// No description provided for @chartStarsCatalogSubtitle.
  ///
  /// In en, this message translates to:
  /// **'Precessed J2000 catalog ({count} stars); off by default.'**
  String chartStarsCatalogSubtitle(int count);

  /// No description provided for @chartStarsPreset.
  ///
  /// In en, this message translates to:
  /// **'Star Catalog Preset'**
  String get chartStarsPreset;

  /// No description provided for @chartStarsAll.
  ///
  /// In en, this message translates to:
  /// **'All Stars'**
  String get chartStarsAll;

  /// No description provided for @chartStarsConjunctionOrb.
  ///
  /// In en, this message translates to:
  /// **'Conjunction Orb'**
  String get chartStarsConjunctionOrb;

  /// No description provided for @chartConjunctionsOnly.
  ///
  /// In en, this message translates to:
  /// **'Conjunctions Only (≤ {deg}°)'**
  String chartConjunctionsOnly(String deg);

  /// No description provided for @chartStarsPinnedHint.
  ///
  /// In en, this message translates to:
  /// **'Pinned stars remain visible even without a tight contact.'**
  String get chartStarsPinnedHint;

  /// No description provided for @chartStarsFilterHint.
  ///
  /// In en, this message translates to:
  /// **'Filter stars, Bayer designation, nature...'**
  String get chartStarsFilterHint;

  /// No description provided for @chartStarsNoneWithinOrb.
  ///
  /// In en, this message translates to:
  /// **'No fixed stars within {deg}° of planets or angles. Turn off Conjunctions Only or widen orb to browse all stars.'**
  String chartStarsNoneWithinOrb(String deg);

  /// No description provided for @chartStarsNoMatch.
  ///
  /// In en, this message translates to:
  /// **'No fixed stars match the current search.'**
  String get chartStarsNoMatch;

  /// No description provided for @chartRoyalStarPrefix.
  ///
  /// In en, this message translates to:
  /// **'Royal Star • '**
  String get chartRoyalStarPrefix;

  /// No description provided for @chartMag.
  ///
  /// In en, this message translates to:
  /// **'Mag {value}'**
  String chartMag(String value);

  /// No description provided for @chartNoAspectsWithinOrb.
  ///
  /// In en, this message translates to:
  /// **'No major aspects within orb.'**
  String get chartNoAspectsWithinOrb;

  /// No description provided for @chartApplying.
  ///
  /// In en, this message translates to:
  /// **'Applying'**
  String get chartApplying;

  /// No description provided for @chartSeparating.
  ///
  /// In en, this message translates to:
  /// **'Separating'**
  String get chartSeparating;

  /// No description provided for @chartAspectInfoTooltip.
  ///
  /// In en, this message translates to:
  /// **'{aspect} angle geometry & astronomy info'**
  String chartAspectInfoTooltip(String aspect);

  /// No description provided for @chartAspectCertain.
  ///
  /// In en, this message translates to:
  /// **'CERTAIN'**
  String get chartAspectCertain;

  /// No description provided for @chartAspectTimeDependent.
  ///
  /// In en, this message translates to:
  /// **'TIME-DEP {percent}%'**
  String chartAspectTimeDependent(int percent);

  /// No description provided for @chartApplyingShort.
  ///
  /// In en, this message translates to:
  /// **'APP'**
  String get chartApplyingShort;

  /// No description provided for @chartSeparatingShort.
  ///
  /// In en, this message translates to:
  /// **'SEP'**
  String get chartSeparatingShort;

  /// No description provided for @chartNoMidpoints.
  ///
  /// In en, this message translates to:
  /// **'No midpoints available.'**
  String get chartNoMidpoints;

  /// No description provided for @chartMidpointSemantic.
  ///
  /// In en, this message translates to:
  /// **'{pair} midpoint at {deg} degrees {min} minutes {sign}'**
  String chartMidpointSemantic(String pair, int deg, int min, String sign);

  /// No description provided for @chartAsteroidsShowOnWheel.
  ///
  /// In en, this message translates to:
  /// **'Show Asteroids on Wheel'**
  String get chartAsteroidsShowOnWheel;

  /// No description provided for @chartAsteroidsFullCatalog.
  ///
  /// In en, this message translates to:
  /// **'Every known minor planet: {count} from the Minor Planet Center, with JPL fits for the largest 300.'**
  String chartAsteroidsFullCatalog(int count);

  /// No description provided for @chartAsteroids300Catalog.
  ///
  /// In en, this message translates to:
  /// **'NASA/JPL NAIF 300-Asteroid Ephemeris (300 bodies). Get the full catalogue in Chart Defaults.'**
  String get chartAsteroids300Catalog;

  /// No description provided for @chartAsteroidsTier.
  ///
  /// In en, this message translates to:
  /// **'Asteroid Catalog Tier'**
  String get chartAsteroidsTier;

  /// No description provided for @chartAsteroidsAll300.
  ///
  /// In en, this message translates to:
  /// **'All 300'**
  String get chartAsteroidsAll300;

  /// No description provided for @chartAsteroidsAspectOrb.
  ///
  /// In en, this message translates to:
  /// **'Aspect Orb ({deg}°)'**
  String chartAsteroidsAspectOrb(String deg);

  /// No description provided for @chartAsteroidsSearchAll.
  ///
  /// In en, this message translates to:
  /// **'Search {count} minor planets by name, number or designation…'**
  String chartAsteroidsSearchAll(int count);

  /// No description provided for @chartAsteroidsFilterHint.
  ///
  /// In en, this message translates to:
  /// **'Filter by name, MPC number, or orbit class...'**
  String get chartAsteroidsFilterHint;

  /// No description provided for @chartAsteroidsAddFromCatalogue.
  ///
  /// In en, this message translates to:
  /// **'Add from the catalogue'**
  String get chartAsteroidsAddFromCatalogue;

  /// No description provided for @chartAsteroidsNoneWithinOrb.
  ///
  /// In en, this message translates to:
  /// **'No asteroid conjunctions within {deg}°. Turn off Conjunctions Only or widen orb to browse.'**
  String chartAsteroidsNoneWithinOrb(String deg);

  /// No description provided for @chartAsteroidsEnableHint.
  ///
  /// In en, this message translates to:
  /// **'Enable asteroids or widen catalog tier to inspect positions.'**
  String get chartAsteroidsEnableHint;

  /// No description provided for @chartAsteroid.
  ///
  /// In en, this message translates to:
  /// **'Asteroid'**
  String get chartAsteroid;

  /// No description provided for @shellSearchCasesHint.
  ///
  /// In en, this message translates to:
  /// **'Search cases by name, city, or date...'**
  String get shellSearchCasesHint;

  /// No description provided for @shellFilterAll.
  ///
  /// In en, this message translates to:
  /// **'All ({count})'**
  String shellFilterAll(int count);

  /// No description provided for @shellFilterNatal.
  ///
  /// In en, this message translates to:
  /// **'Natal ({count})'**
  String shellFilterNatal(int count);

  /// No description provided for @shellFilterEvent.
  ///
  /// In en, this message translates to:
  /// **'Event ({count})'**
  String shellFilterEvent(int count);

  /// No description provided for @shellClientBadge.
  ///
  /// In en, this message translates to:
  /// **'CLIENT'**
  String get shellClientBadge;

  /// No description provided for @shellLockedCaseHint.
  ///
  /// In en, this message translates to:
  /// **'Encrypted & Locked Case • Tap to unlock inside workspace'**
  String get shellLockedCaseHint;

  /// No description provided for @shellChartCount.
  ///
  /// In en, this message translates to:
  /// **'{count, plural, =1{{count} chart} other{{count} charts}}'**
  String shellChartCount(int count);

  /// No description provided for @shellNoteCount.
  ///
  /// In en, this message translates to:
  /// **'{count, plural, =1{{count} note} other{{count} notes}}'**
  String shellNoteCount(int count);

  /// No description provided for @shellZrCount.
  ///
  /// In en, this message translates to:
  /// **'{count} ZR'**
  String shellZrCount(int count);

  /// No description provided for @shellMediaCount.
  ///
  /// In en, this message translates to:
  /// **'{count} media'**
  String shellMediaCount(int count);

  /// No description provided for @shellOpenPrimaryChart.
  ///
  /// In en, this message translates to:
  /// **'Open Primary Chart Wheel'**
  String get shellOpenPrimaryChart;

  /// No description provided for @shellOpenCaseWorkspace.
  ///
  /// In en, this message translates to:
  /// **'Open Case Workspace'**
  String get shellOpenCaseWorkspace;

  /// No description provided for @shellOpenInBrowserTab.
  ///
  /// In en, this message translates to:
  /// **'Open in Browser Tab'**
  String get shellOpenInBrowserTab;

  /// No description provided for @shellOpenInNewWindow.
  ///
  /// In en, this message translates to:
  /// **'Open in New Window'**
  String get shellOpenInNewWindow;

  /// No description provided for @shellAddChartToCase.
  ///
  /// In en, this message translates to:
  /// **'Add Chart to Case'**
  String get shellAddChartToCase;

  /// No description provided for @shellShareViaQr.
  ///
  /// In en, this message translates to:
  /// **'Share via QR Code'**
  String get shellShareViaQr;

  /// No description provided for @shellEditLegacyEntry.
  ///
  /// In en, this message translates to:
  /// **'Edit Legacy Entry'**
  String get shellEditLegacyEntry;

  /// No description provided for @toolDashaFailed.
  ///
  /// In en, this message translates to:
  /// **'Failed to compute Dashas: {error}'**
  String toolDashaFailed(Object error);

  /// No description provided for @toolDashaSubscribed.
  ///
  /// In en, this message translates to:
  /// **'Subscribed to {system} Dasha transition alerts for this chart.'**
  String toolDashaSubscribed(Object system);

  /// No description provided for @toolDashaSubscribeFailed.
  ///
  /// In en, this message translates to:
  /// **'Could not update Dasha alert subscription: {error}'**
  String toolDashaSubscribeFailed(Object error);

  /// No description provided for @toolDashaNakLine.
  ///
  /// In en, this message translates to:
  /// **'{nakshatra} (Pada {pada}) • Lord: {lord}'**
  String toolDashaNakLine(Object nakshatra, Object pada, Object lord);

  /// No description provided for @toolDashaTraversed.
  ///
  /// In en, this message translates to:
  /// **'{pct}% trav.'**
  String toolDashaTraversed(Object pct);

  /// No description provided for @toolDashaBirthBalance.
  ///
  /// In en, this message translates to:
  /// **'Birth Balance: {balance}'**
  String toolDashaBirthBalance(Object balance);

  /// No description provided for @toolDashaActive.
  ///
  /// In en, this message translates to:
  /// **'ACTIVE DASHA: {summary}'**
  String toolDashaActive(Object summary);

  /// No description provided for @toolDashaNextAd.
  ///
  /// In en, this message translates to:
  /// **'Next AD -> {lord}'**
  String toolDashaNextAd(Object lord);

  /// No description provided for @toolDashaNextMd.
  ///
  /// In en, this message translates to:
  /// **'Next MD -> {lord}'**
  String toolDashaNextMd(Object lord);

  /// No description provided for @toolDashaDrillHint.
  ///
  /// In en, this message translates to:
  /// **'TAP ANY PERIOD TO DRILL DOWN TO L{level} (PRANADASHA)'**
  String toolDashaDrillHint(Object level);

  /// No description provided for @toolDashaBalanceBadge.
  ///
  /// In en, this message translates to:
  /// **'BALANCE'**
  String get toolDashaBalanceBadge;

  /// No description provided for @toolDashaActiveBadge.
  ///
  /// In en, this message translates to:
  /// **'ACTIVE'**
  String get toolDashaActiveBadge;

  /// No description provided for @toolDashaCouldNotComputeDashaPeriodsForThisChart.
  ///
  /// In en, this message translates to:
  /// **'Could not compute Dasha periods for this chart.'**
  String get toolDashaCouldNotComputeDashaPeriodsForThisChart;

  /// No description provided for @toolDashaParabolaCoreEngineUnavailableInThisEnvironme.
  ///
  /// In en, this message translates to:
  /// **'PARABOLA core engine unavailable in this environment.'**
  String get toolDashaParabolaCoreEngineUnavailableInThisEnvironme;

  /// No description provided for @toolDashaUnsubscribedFromDashaAlertsForThisChart.
  ///
  /// In en, this message translates to:
  /// **'Unsubscribed from Dasha alerts for this chart.'**
  String get toolDashaUnsubscribedFromDashaAlertsForThisChart;

  /// No description provided for @toolDashaJumpToActiveDashaNow.
  ///
  /// In en, this message translates to:
  /// **'Jump to Active Dasha (Now)'**
  String get toolDashaJumpToActiveDashaNow;

  /// No description provided for @toolDashaDashaTransitionAlertsEnabled.
  ///
  /// In en, this message translates to:
  /// **'Dasha Transition Alerts Enabled'**
  String get toolDashaDashaTransitionAlertsEnabled;

  /// No description provided for @toolDashaSubscribeToDashaTransitionAlerts.
  ///
  /// In en, this message translates to:
  /// **'Subscribe to Dasha Transition Alerts'**
  String get toolDashaSubscribeToDashaTransitionAlerts;

  /// No description provided for @toolDashaExportDashaTimeline.
  ///
  /// In en, this message translates to:
  /// **'Export Dasha Timeline'**
  String get toolDashaExportDashaTimeline;

  /// No description provided for @toolDashaVimshottari120y.
  ///
  /// In en, this message translates to:
  /// **'Vimshottari (120y)'**
  String get toolDashaVimshottari120y;

  /// No description provided for @toolDashaYogini36y.
  ///
  /// In en, this message translates to:
  /// **'Yogini (36y)'**
  String get toolDashaYogini36y;

  /// No description provided for @toolDashaMoon.
  ///
  /// In en, this message translates to:
  /// **'Moon'**
  String get toolDashaMoon;

  /// No description provided for @toolDashaYearLengthBasis.
  ///
  /// In en, this message translates to:
  /// **'Year Length Basis'**
  String get toolDashaYearLengthBasis;

  /// No description provided for @toolDashaBphsGuide.
  ///
  /// In en, this message translates to:
  /// **'BPHS Guide'**
  String get toolDashaBphsGuide;

  /// No description provided for @toolDashaLahiriSiderealAutoApplied.
  ///
  /// In en, this message translates to:
  /// **'Lahiri Sidereal Auto-Applied'**
  String get toolDashaLahiriSiderealAutoApplied;

  /// No description provided for @toolDashaVimshottariYoginiDashasAlwaysRequireSidereal.
  ///
  /// In en, this message translates to:
  /// **'Vimshottari/Yogini Dashas always require sidereal Nakshatras; Lahiri (SE_SIDM_LAHIRI=1) is automatically applied on tropical charts.'**
  String get toolDashaVimshottariYoginiDashasAlwaysRequireSidereal;

  /// No description provided for @chartApplyingLetter.
  ///
  /// In en, this message translates to:
  /// **'A'**
  String get chartApplyingLetter;

  /// No description provided for @chartSeparatingLetter.
  ///
  /// In en, this message translates to:
  /// **'S'**
  String get chartSeparatingLetter;

  /// No description provided for @chartZodiacSystemHeading.
  ///
  /// In en, this message translates to:
  /// **'ZODIAC SYSTEM'**
  String get chartZodiacSystemHeading;

  /// No description provided for @chartFilterAyanamsas.
  ///
  /// In en, this message translates to:
  /// **'Filter {count} ayanamsas...'**
  String chartFilterAyanamsas(int count);

  /// No description provided for @chartTrackedBodies.
  ///
  /// In en, this message translates to:
  /// **'TRACKED BODIES'**
  String get chartTrackedBodies;

  /// No description provided for @chartTrackedBodiesHint.
  ///
  /// In en, this message translates to:
  /// **'Tap a category to show or hide it. Long-press it to show only that category, or long-press a body to sort it into your own.'**
  String get chartTrackedBodiesHint;

  /// No description provided for @chartFewerPoints.
  ///
  /// In en, this message translates to:
  /// **'Fewer points'**
  String get chartFewerPoints;

  /// No description provided for @chartAdvancedPoints.
  ///
  /// In en, this message translates to:
  /// **'Advanced points: angles, lots, asteroids…'**
  String get chartAdvancedPoints;

  /// No description provided for @chartMidpointsHint.
  ///
  /// In en, this message translates to:
  /// **'Add only the midpoints you work with; each one then shows on the wheel, in aspects, ACG and everywhere this chart is used.'**
  String get chartMidpointsHint;

  /// No description provided for @chartAddMidpoint.
  ///
  /// In en, this message translates to:
  /// **'Add midpoint'**
  String get chartAddMidpoint;

  /// No description provided for @chartConjunctionOrbValue.
  ///
  /// In en, this message translates to:
  /// **'Conjunction Orb: {deg}°'**
  String chartConjunctionOrbValue(String deg);

  /// No description provided for @chartOverlayAntiscia.
  ///
  /// In en, this message translates to:
  /// **'Antiscia (180° − λ)'**
  String get chartOverlayAntiscia;

  /// No description provided for @chartOverlayContraAntiscia.
  ///
  /// In en, this message translates to:
  /// **'Contra-Antiscia'**
  String get chartOverlayContraAntiscia;

  /// No description provided for @chartOverlayBounds.
  ///
  /// In en, this message translates to:
  /// **'Bounds Ring'**
  String get chartOverlayBounds;

  /// No description provided for @chartOverlaySpecialLagnas.
  ///
  /// In en, this message translates to:
  /// **'Special Lagnas'**
  String get chartOverlaySpecialLagnas;

  /// No description provided for @chartOverlayArudha.
  ///
  /// In en, this message translates to:
  /// **'Arudha Padas'**
  String get chartOverlayArudha;

  /// No description provided for @chartOverlayAlmuten.
  ///
  /// In en, this message translates to:
  /// **'Almuten Ring'**
  String get chartOverlayAlmuten;

  /// No description provided for @toolZrLotSpan.
  ///
  /// In en, this message translates to:
  /// **'Lot of {lot} ({years}y)'**
  String toolZrLotSpan(Object lot, Object years);

  /// No description provided for @toolZrSavedPage.
  ///
  /// In en, this message translates to:
  /// **'Saved ZR page \"{title}\" to case.'**
  String toolZrSavedPage(Object title);

  /// No description provided for @toolZrComputeUnavailable.
  ///
  /// In en, this message translates to:
  /// **'Could not compute Zodiacal Releasing — houses/Ascendant or classical planets unavailable for this chart.'**
  String get toolZrComputeUnavailable;

  /// No description provided for @toolZrComputeFailed.
  ///
  /// In en, this message translates to:
  /// **'Failed to compute Zodiacal Releasing: {error}'**
  String toolZrComputeFailed(Object error);

  /// No description provided for @toolZrSubperiodsFailed.
  ///
  /// In en, this message translates to:
  /// **'Failed to load subperiods: {error}'**
  String toolZrSubperiodsFailed(Object error);

  /// No description provided for @toolZrExpandFailed.
  ///
  /// In en, this message translates to:
  /// **'Could not expand active period: {error}'**
  String toolZrExpandFailed(Object error);

  /// No description provided for @toolZrDrillHint.
  ///
  /// In en, this message translates to:
  /// **'LOT OF {lot} • TAP TO DRILL DOWN TO L{level}'**
  String toolZrDrillHint(String lot, int level);

  /// No description provided for @toolZrRuledBy.
  ///
  /// In en, this message translates to:
  /// **'ruled by {ruler}'**
  String toolZrRuledBy(Object ruler);

  /// No description provided for @toolZrVaultStorageRequiresNativeCoreLibrary.
  ///
  /// In en, this message translates to:
  /// **'Vault storage requires native core library.'**
  String get toolZrVaultStorageRequiresNativeCoreLibrary;

  /// No description provided for @toolZrSaveZrInvestigationToCase.
  ///
  /// In en, this message translates to:
  /// **'Save ZR Investigation to Case'**
  String get toolZrSaveZrInvestigationToCase;

  /// No description provided for @toolZrTargetCaseChart.
  ///
  /// In en, this message translates to:
  /// **'Target Case & Chart'**
  String get toolZrTargetCaseChart;

  /// No description provided for @toolZrCreateCaseFirst.
  ///
  /// In en, this message translates to:
  /// **'Create Case First'**
  String get toolZrCreateCaseFirst;

  /// No description provided for @toolZrBookmarkTitle.
  ///
  /// In en, this message translates to:
  /// **'Bookmark Title'**
  String get toolZrBookmarkTitle;

  /// No description provided for @toolZrResearchNotesOptional.
  ///
  /// In en, this message translates to:
  /// **'Research Notes (Optional)'**
  String get toolZrResearchNotesOptional;

  /// No description provided for @toolZrSaveToCase.
  ///
  /// In en, this message translates to:
  /// **'Save to Case'**
  String get toolZrSaveToCase;

  /// No description provided for @toolZrFailedToSaveZrPage.
  ///
  /// In en, this message translates to:
  /// **'Failed to save ZR page.'**
  String get toolZrFailedToSaveZrPage;

  /// No description provided for @toolZrNoChartSelected.
  ///
  /// In en, this message translates to:
  /// **'No chart selected.'**
  String get toolZrNoChartSelected;

  /// No description provided for @toolZrCurrentDateIsOutsideThis100YearZrSpan.
  ///
  /// In en, this message translates to:
  /// **'Current date is outside this 100-year ZR span.'**
  String get toolZrCurrentDateIsOutsideThis100YearZrSpan;

  /// No description provided for @toolZrZodiacalReleasing.
  ///
  /// In en, this message translates to:
  /// **'ZODIACAL RELEASING'**
  String get toolZrZodiacalReleasing;

  /// No description provided for @toolZrExportZrReport.
  ///
  /// In en, this message translates to:
  /// **'Export ZR Report'**
  String get toolZrExportZrReport;

  /// No description provided for @toolZrNoPeriodsComputed.
  ///
  /// In en, this message translates to:
  /// **'No periods computed.'**
  String get toolZrNoPeriodsComputed;

  /// No description provided for @toolZrActive.
  ///
  /// In en, this message translates to:
  /// **'ACTIVE'**
  String get toolZrActive;

  /// No description provided for @caseWsNativeUnavailable.
  ///
  /// In en, this message translates to:
  /// **'Parabola native library is unavailable.'**
  String get caseWsNativeUnavailable;

  /// No description provided for @caseWsLoadFailed.
  ///
  /// In en, this message translates to:
  /// **'Could not load case \"{caseId}\".'**
  String caseWsLoadFailed(String caseId);

  /// No description provided for @caseWsMoveToBin.
  ///
  /// In en, this message translates to:
  /// **'Move to Recovery Bin'**
  String get caseWsMoveToBin;

  /// No description provided for @caseWsMovedToBin.
  ///
  /// In en, this message translates to:
  /// **'Moved \"{label}\" to Recovery Bin.'**
  String caseWsMovedToBin(String label);

  /// No description provided for @caseWsUndo.
  ///
  /// In en, this message translates to:
  /// **'UNDO'**
  String get caseWsUndo;

  /// No description provided for @caseWsCaseTitleLabel.
  ///
  /// In en, this message translates to:
  /// **'Case Title'**
  String get caseWsCaseTitleLabel;

  /// No description provided for @caseWsCategoryLabel.
  ///
  /// In en, this message translates to:
  /// **'Category'**
  String get caseWsCategoryLabel;

  /// No description provided for @caseWsTagsLabel.
  ///
  /// In en, this message translates to:
  /// **'Tags (comma separated)'**
  String get caseWsTagsLabel;

  /// No description provided for @caseWsTagsHint.
  ///
  /// In en, this message translates to:
  /// **'client, synastry, career'**
  String get caseWsTagsHint;

  /// No description provided for @caseWsSummaryLabel.
  ///
  /// In en, this message translates to:
  /// **'Summary / Research Question'**
  String get caseWsSummaryLabel;

  /// No description provided for @caseWsAttachMediaTitle.
  ///
  /// In en, this message translates to:
  /// **'Attach Case Media / Document'**
  String get caseWsAttachMediaTitle;

  /// No description provided for @caseWsChooseFiles.
  ///
  /// In en, this message translates to:
  /// **'Choose Files from Device'**
  String get caseWsChooseFiles;

  /// No description provided for @caseWsRemoveAttachment.
  ///
  /// In en, this message translates to:
  /// **'Remove attachment'**
  String get caseWsRemoveAttachment;

  /// No description provided for @caseWsCaptionLabel.
  ///
  /// In en, this message translates to:
  /// **'Caption / Description'**
  String get caseWsCaptionLabel;

  /// No description provided for @caseWsCaptionHint.
  ///
  /// In en, this message translates to:
  /// **'e.g. Birth certificate scan'**
  String get caseWsCaptionHint;

  /// No description provided for @caseWsHideManualPath.
  ///
  /// In en, this message translates to:
  /// **'Hide manual path'**
  String get caseWsHideManualPath;

  /// No description provided for @caseWsShowManualPath.
  ///
  /// In en, this message translates to:
  /// **'Or enter local file path manually'**
  String get caseWsShowManualPath;

  /// No description provided for @caseWsSourcePathLabel.
  ///
  /// In en, this message translates to:
  /// **'Source File Path'**
  String get caseWsSourcePathLabel;

  /// No description provided for @caseWsSelectFileOrPath.
  ///
  /// In en, this message translates to:
  /// **'Select a file or enter a path.'**
  String get caseWsSelectFileOrPath;

  /// No description provided for @caseWsFileMissing.
  ///
  /// In en, this message translates to:
  /// **'File does not exist on disk.'**
  String get caseWsFileMissing;

  /// No description provided for @caseWsAttach.
  ///
  /// In en, this message translates to:
  /// **'Attach'**
  String get caseWsAttach;

  /// No description provided for @caseWsOpenPlanetarium.
  ///
  /// In en, this message translates to:
  /// **'Open in Planetarium'**
  String get caseWsOpenPlanetarium;

  /// No description provided for @caseWsOpenNewWindow.
  ///
  /// In en, this message translates to:
  /// **'Open Case in New Window'**
  String get caseWsOpenNewWindow;

  /// No description provided for @caseWsShareMenuTooltip.
  ///
  /// In en, this message translates to:
  /// **'Share, Wallpaper & Lenses'**
  String get caseWsShareMenuTooltip;

  /// No description provided for @caseWsMenuShareCase.
  ///
  /// In en, this message translates to:
  /// **'Share Case (QR / Quick Share / AirDrop)'**
  String get caseWsMenuShareCase;

  /// No description provided for @caseWsMenuExportCase.
  ///
  /// In en, this message translates to:
  /// **'Export Case / Send to Drive / LAN'**
  String get caseWsMenuExportCase;

  /// No description provided for @caseWsMenuImportQr.
  ///
  /// In en, this message translates to:
  /// **'Import QR or .parabola Bundle'**
  String get caseWsMenuImportQr;

  /// No description provided for @caseWsMenuMassImport.
  ///
  /// In en, this message translates to:
  /// **'Mass Import Rival Charts'**
  String get caseWsMenuMassImport;

  /// No description provided for @caseWsMenuMakePost.
  ///
  /// In en, this message translates to:
  /// **'Make a Post (Media Studio)'**
  String get caseWsMenuMakePost;

  /// No description provided for @caseWsMenuAlerts.
  ///
  /// In en, this message translates to:
  /// **'Alerts for People in This Case'**
  String get caseWsMenuAlerts;

  /// No description provided for @caseWsMenuCast.
  ///
  /// In en, this message translates to:
  /// **'Cast to Wide Display'**
  String get caseWsMenuCast;

  /// No description provided for @caseWsMenuWallpaper.
  ///
  /// In en, this message translates to:
  /// **'Wallpaper & Glass'**
  String get caseWsMenuWallpaper;

  /// No description provided for @caseWsMenuLenses.
  ///
  /// In en, this message translates to:
  /// **'Tradition Lenses'**
  String get caseWsMenuLenses;

  /// No description provided for @caseWsMenuImportContact.
  ///
  /// In en, this message translates to:
  /// **'Import Contact / .vcf Card'**
  String get caseWsMenuImportContact;

  /// No description provided for @caseWsMenuUnlockCase.
  ///
  /// In en, this message translates to:
  /// **'Unlock Encrypted Case'**
  String get caseWsMenuUnlockCase;

  /// No description provided for @caseWsMenuManageEncryption.
  ///
  /// In en, this message translates to:
  /// **'Manage Case Encryption / Lock'**
  String get caseWsMenuManageEncryption;

  /// No description provided for @caseWsMenuEncryptCase.
  ///
  /// In en, this message translates to:
  /// **'Encrypt Case Alone'**
  String get caseWsMenuEncryptCase;

  /// No description provided for @caseWsEditDetailsTooltip.
  ///
  /// In en, this message translates to:
  /// **'Edit Case Details'**
  String get caseWsEditDetailsTooltip;

  /// No description provided for @caseWsAddChartButton.
  ///
  /// In en, this message translates to:
  /// **'ADD CHART'**
  String get caseWsAddChartButton;

  /// No description provided for @caseWsTabCompare.
  ///
  /// In en, this message translates to:
  /// **'Compare'**
  String get caseWsTabCompare;

  /// No description provided for @caseWsTabNotes.
  ///
  /// In en, this message translates to:
  /// **'Notes & Docs ({count})'**
  String caseWsTabNotes(int count);

  /// No description provided for @caseWsTabZr.
  ///
  /// In en, this message translates to:
  /// **'ZR Pages ({count})'**
  String caseWsTabZr(int count);

  /// No description provided for @caseWsTabMedia.
  ///
  /// In en, this message translates to:
  /// **'Media ({count})'**
  String caseWsTabMedia(int count);

  /// No description provided for @caseWsTabFamily.
  ///
  /// In en, this message translates to:
  /// **'Family Tree'**
  String get caseWsTabFamily;

  /// No description provided for @caseWsTabSheets.
  ///
  /// In en, this message translates to:
  /// **'Sheets ({count})'**
  String caseWsTabSheets(int count);

  /// No description provided for @caseWsTabCalculations.
  ///
  /// In en, this message translates to:
  /// **'Calculations ({count})'**
  String caseWsTabCalculations(int count);

  /// No description provided for @caseWsCategoryChartCount.
  ///
  /// In en, this message translates to:
  /// **'{category} • {count} chart(s)'**
  String caseWsCategoryChartCount(String category, int count);

  /// No description provided for @caseWsThisCase.
  ///
  /// In en, this message translates to:
  /// **'This Case'**
  String get caseWsThisCase;

  /// No description provided for @caseWsLockedTitle.
  ///
  /// In en, this message translates to:
  /// **'{title} is Encrypted & Locked'**
  String caseWsLockedTitle(String title);

  /// No description provided for @caseWsLockedSubtitle.
  ///
  /// In en, this message translates to:
  /// **'Authenticate with your device lock or item passphrase to decrypt charts, notes, ZR sessions, and media.'**
  String get caseWsLockedSubtitle;

  /// No description provided for @caseWsNoCharts.
  ///
  /// In en, this message translates to:
  /// **'This case does not have any charts yet.'**
  String get caseWsNoCharts;

  /// No description provided for @caseWsNoChartsHint.
  ///
  /// In en, this message translates to:
  /// **'Add a natal chart, partner chart, event, or year-only profile.'**
  String get caseWsNoChartsHint;

  /// No description provided for @caseWsAddFirstChart.
  ///
  /// In en, this message translates to:
  /// **'Add First Chart'**
  String get caseWsAddFirstChart;

  /// No description provided for @caseWsChartCount.
  ///
  /// In en, this message translates to:
  /// **'{count} chart(s)'**
  String caseWsChartCount(int count);

  /// No description provided for @caseWsMoveSelected.
  ///
  /// In en, this message translates to:
  /// **'Move ({count})'**
  String caseWsMoveSelected(int count);

  /// No description provided for @caseWsBulkSort.
  ///
  /// In en, this message translates to:
  /// **'Bulk Sort'**
  String get caseWsBulkSort;

  /// No description provided for @caseWsEncryptedChartSubtitle.
  ///
  /// In en, this message translates to:
  /// **'Encrypted chart — unlock to view chart wheel or details.'**
  String get caseWsEncryptedChartSubtitle;

  /// No description provided for @caseWsPrimaryChart.
  ///
  /// In en, this message translates to:
  /// **'Primary Chart'**
  String get caseWsPrimaryChart;

  /// No description provided for @caseWsSetPrimaryChart.
  ///
  /// In en, this message translates to:
  /// **'Set as Primary Chart'**
  String get caseWsSetPrimaryChart;

  /// No description provided for @caseWsHouseless.
  ///
  /// In en, this message translates to:
  /// **'HOUSELESS'**
  String get caseWsHouseless;

  /// No description provided for @caseWsDateLine.
  ///
  /// In en, this message translates to:
  /// **'Date: {date} ({precision})'**
  String caseWsDateLine(String date, String precision);

  /// No description provided for @caseWsTimeLine.
  ///
  /// In en, this message translates to:
  /// **'Time: {time}'**
  String caseWsTimeLine(String time);

  /// No description provided for @caseWsLocationLine.
  ///
  /// In en, this message translates to:
  /// **'Location: {place}'**
  String caseWsLocationLine(String place);

  /// No description provided for @caseWsCoordinates.
  ///
  /// In en, this message translates to:
  /// **'Coordinates'**
  String get caseWsCoordinates;

  /// No description provided for @caseWsLocationUnknown.
  ///
  /// In en, this message translates to:
  /// **'Location: Unknown'**
  String get caseWsLocationUnknown;

  /// No description provided for @caseWsActionChartWheel.
  ///
  /// In en, this message translates to:
  /// **'Chart Wheel'**
  String get caseWsActionChartWheel;

  /// No description provided for @caseWsActionInTab.
  ///
  /// In en, this message translates to:
  /// **'In Tab'**
  String get caseWsActionInTab;

  /// No description provided for @caseWsActionYearEphemeris.
  ///
  /// In en, this message translates to:
  /// **'Year Ephemeris'**
  String get caseWsActionYearEphemeris;

  /// No description provided for @caseWsActionSky.
  ///
  /// In en, this message translates to:
  /// **'Sky'**
  String get caseWsActionSky;

  /// No description provided for @caseWsActionPatternSearch.
  ///
  /// In en, this message translates to:
  /// **'Pattern Search & Returns'**
  String get caseWsActionPatternSearch;

  /// No description provided for @caseWsActionMove.
  ///
  /// In en, this message translates to:
  /// **'Move / New Case'**
  String get caseWsActionMove;

  /// No description provided for @caseWsClientAlertsOn.
  ///
  /// In en, this message translates to:
  /// **'Client • Alerts ON'**
  String get caseWsClientAlertsOn;

  /// No description provided for @caseWsClient.
  ///
  /// In en, this message translates to:
  /// **'Client'**
  String get caseWsClient;

  /// No description provided for @caseWsAlertsOn.
  ///
  /// In en, this message translates to:
  /// **'Alerts ON'**
  String get caseWsAlertsOn;

  /// No description provided for @caseWsDesignationAlerts.
  ///
  /// In en, this message translates to:
  /// **'Designation & Alerts'**
  String get caseWsDesignationAlerts;

  /// No description provided for @caseWsContact.
  ///
  /// In en, this message translates to:
  /// **'Contact'**
  String get caseWsContact;

  /// No description provided for @caseWsAddContact.
  ///
  /// In en, this message translates to:
  /// **'Add Contact'**
  String get caseWsAddContact;

  /// No description provided for @caseWsLockDecrypt.
  ///
  /// In en, this message translates to:
  /// **'Lock / Decrypt'**
  String get caseWsLockDecrypt;

  /// No description provided for @caseWsEncrypt.
  ///
  /// In en, this message translates to:
  /// **'Encrypt'**
  String get caseWsEncrypt;

  /// No description provided for @caseWsDeleteChartTooltip.
  ///
  /// In en, this message translates to:
  /// **'Delete Chart'**
  String get caseWsDeleteChartTooltip;

  /// No description provided for @caseWsDeleteChartTitle.
  ///
  /// In en, this message translates to:
  /// **'Move chart \"{label}\" to Recovery Bin?'**
  String caseWsDeleteChartTitle(String label);

  /// No description provided for @caseWsDeleteChartMessage.
  ///
  /// In en, this message translates to:
  /// **'You can restore this chart or any of its earlier revisions from the Recovery Bin.'**
  String get caseWsDeleteChartMessage;

  /// No description provided for @caseWsCompareNeedsChart.
  ///
  /// In en, this message translates to:
  /// **'Add at least one chart to run Bi-Wheel comparison.'**
  String get caseWsCompareNeedsChart;

  /// No description provided for @caseWsCurrentSkyLive.
  ///
  /// In en, this message translates to:
  /// **'Current Sky (Live Transits)'**
  String get caseWsCurrentSkyLive;

  /// No description provided for @caseWsMultiWheelHeading.
  ///
  /// In en, this message translates to:
  /// **'MULTI-WHEEL RINGS (CONCENTRIC + LIVE TRANSIT SCRUB)'**
  String get caseWsMultiWheelHeading;

  /// No description provided for @caseWsInnerWheel.
  ///
  /// In en, this message translates to:
  /// **'Inner Wheel (A)'**
  String get caseWsInnerWheel;

  /// No description provided for @caseWsOuterWheel.
  ///
  /// In en, this message translates to:
  /// **'Outer Wheel (B)'**
  String get caseWsOuterWheel;

  /// No description provided for @caseWsComparing.
  ///
  /// In en, this message translates to:
  /// **'Comparing...'**
  String get caseWsComparing;

  /// No description provided for @caseWsInnerLegend.
  ///
  /// In en, this message translates to:
  /// **'Inner: {label}'**
  String caseWsInnerLegend(String label);

  /// No description provided for @caseWsRingLegend.
  ///
  /// In en, this message translates to:
  /// **'Ring: {label}'**
  String caseWsRingLegend(String label);

  /// No description provided for @caseWsOuterTransitLegend.
  ///
  /// In en, this message translates to:
  /// **'Outer Transit: {moment}'**
  String caseWsOuterTransitLegend(String moment);

  /// No description provided for @caseWsSpanHorizon.
  ///
  /// In en, this message translates to:
  /// **'±5Y Horizon'**
  String get caseWsSpanHorizon;

  /// No description provided for @caseWsSpanCycleMap.
  ///
  /// In en, this message translates to:
  /// **'Cycle Map 120Y'**
  String get caseWsSpanCycleMap;

  /// No description provided for @caseWsSpanCycleMapYears.
  ///
  /// In en, this message translates to:
  /// **'Cycle Map {years}Y'**
  String caseWsSpanCycleMapYears(int years);

  /// No description provided for @caseWsSpanFull.
  ///
  /// In en, this message translates to:
  /// **'Full Ephem'**
  String get caseWsSpanFull;

  /// No description provided for @caseWsCrossAspects.
  ///
  /// In en, this message translates to:
  /// **'CROSS-ASPECTS ({count})'**
  String caseWsCrossAspects(int count);

  /// No description provided for @caseWsNoCrossAspects.
  ///
  /// In en, this message translates to:
  /// **'No exact cross-aspects within orb.'**
  String get caseWsNoCrossAspects;

  /// No description provided for @caseWsCertain.
  ///
  /// In en, this message translates to:
  /// **'CERTAIN'**
  String get caseWsCertain;

  /// No description provided for @caseWsTimeDependent.
  ///
  /// In en, this message translates to:
  /// **'TIME-DEP'**
  String get caseWsTimeDependent;

  /// No description provided for @caseWsOuterInInner.
  ///
  /// In en, this message translates to:
  /// **'OUTER (B) PLANETS IN INNER (A) HOUSES'**
  String get caseWsOuterInInner;

  /// No description provided for @caseWsInnerInOuter.
  ///
  /// In en, this message translates to:
  /// **'INNER (A) PLANETS IN OUTER (B) HOUSES'**
  String get caseWsInnerInOuter;

  /// No description provided for @caseWsCycleMapTitle.
  ///
  /// In en, this message translates to:
  /// **'Orbital Cycle Map'**
  String get caseWsCycleMapTitle;

  /// No description provided for @caseWsCycleMapBody.
  ///
  /// In en, this message translates to:
  /// **'Plots slow planetary orbital returns across a selectable window from the primary chart. This is strictly a geometric cycle map — not a lifespan estimate or countdown. You can return to the centered ±5Y Horizon anytime.'**
  String get caseWsCycleMapBody;

  /// No description provided for @caseWsOpenCycleMap.
  ///
  /// In en, this message translates to:
  /// **'Open Cycle Map'**
  String get caseWsOpenCycleMap;

  /// No description provided for @caseWsNotesLockedTitle.
  ///
  /// In en, this message translates to:
  /// **'Case Notes are Locked'**
  String get caseWsNotesLockedTitle;

  /// No description provided for @caseWsNotesLockedSubtitle.
  ///
  /// In en, this message translates to:
  /// **'Unlock this encrypted case to read or add notes.'**
  String get caseWsNotesLockedSubtitle;

  /// No description provided for @caseWsNotesHeading.
  ///
  /// In en, this message translates to:
  /// **'INVESTIGATION NOTES & SYNTHESIS'**
  String get caseWsNotesHeading;

  /// No description provided for @caseWsNewDocument.
  ///
  /// In en, this message translates to:
  /// **'New Document'**
  String get caseWsNewDocument;

  /// No description provided for @caseWsJournalEntry.
  ///
  /// In en, this message translates to:
  /// **'Journal Entry'**
  String get caseWsJournalEntry;

  /// No description provided for @caseWsNoNotes.
  ///
  /// In en, this message translates to:
  /// **'No notes saved in this case yet.'**
  String get caseWsNoNotes;

  /// No description provided for @caseWsEncryptedNote.
  ///
  /// In en, this message translates to:
  /// **'{title} (Encrypted Note)'**
  String caseWsEncryptedNote(String title);

  /// No description provided for @caseWsEncryptNote.
  ///
  /// In en, this message translates to:
  /// **'Encrypt Note Alone'**
  String get caseWsEncryptNote;

  /// No description provided for @caseWsManageNoteEncryption.
  ///
  /// In en, this message translates to:
  /// **'Manage Note Encryption / Lock'**
  String get caseWsManageNoteEncryption;

  /// No description provided for @caseWsEditNote.
  ///
  /// In en, this message translates to:
  /// **'Edit Note'**
  String get caseWsEditNote;

  /// No description provided for @caseWsDeleteNote.
  ///
  /// In en, this message translates to:
  /// **'Delete Note'**
  String get caseWsDeleteNote;

  /// No description provided for @caseWsDeleteNoteTitle.
  ///
  /// In en, this message translates to:
  /// **'Move note \"{title}\" to Recovery Bin?'**
  String caseWsDeleteNoteTitle(String title);

  /// No description provided for @caseWsDeleteNoteMessage.
  ///
  /// In en, this message translates to:
  /// **'The note will be kept safely in the Recovery Bin until you restore or purge it.'**
  String get caseWsDeleteNoteMessage;

  /// No description provided for @caseWsZrLockedTitle.
  ///
  /// In en, this message translates to:
  /// **'Saved ZR Sessions are Locked'**
  String get caseWsZrLockedTitle;

  /// No description provided for @caseWsZrLockedSubtitle.
  ///
  /// In en, this message translates to:
  /// **'Unlock this encrypted case to view Zodiacal Releasing studies.'**
  String get caseWsZrLockedSubtitle;

  /// No description provided for @caseWsNoZr.
  ///
  /// In en, this message translates to:
  /// **'No Zodiacal Releasing pages bookmarked yet.\nOpen any chart\'s ZR Timeline and tap \"SAVE TO CASE\".'**
  String get caseWsNoZr;

  /// No description provided for @caseWsEncryptedZr.
  ///
  /// In en, this message translates to:
  /// **'{title} (Encrypted ZR Study)'**
  String caseWsEncryptedZr(String title);

  /// No description provided for @caseWsEncryptZr.
  ///
  /// In en, this message translates to:
  /// **'Encrypt ZR Study Alone'**
  String get caseWsEncryptZr;

  /// No description provided for @caseWsManageZrEncryption.
  ///
  /// In en, this message translates to:
  /// **'Manage ZR Encryption / Lock'**
  String get caseWsManageZrEncryption;

  /// No description provided for @caseWsDeleteZr.
  ///
  /// In en, this message translates to:
  /// **'Delete ZR Page'**
  String get caseWsDeleteZr;

  /// No description provided for @caseWsDeleteZrTitle.
  ///
  /// In en, this message translates to:
  /// **'Move ZR page \"{title}\" to Recovery Bin?'**
  String caseWsDeleteZrTitle(String title);

  /// No description provided for @caseWsDeleteZrMessage.
  ///
  /// In en, this message translates to:
  /// **'You can restore this saved Zodiacal Releasing study anytime from the Recovery Bin.'**
  String get caseWsDeleteZrMessage;

  /// No description provided for @caseWsNoViewer.
  ///
  /// In en, this message translates to:
  /// **'No viewer found for \"{filename}\" — try Share to send to another app.'**
  String caseWsNoViewer(String filename);

  /// No description provided for @caseWsMediaLockedTitle.
  ///
  /// In en, this message translates to:
  /// **'Case Media is Locked'**
  String get caseWsMediaLockedTitle;

  /// No description provided for @caseWsMediaLockedSubtitle.
  ///
  /// In en, this message translates to:
  /// **'Unlock this encrypted case to view encrypted attachments.'**
  String get caseWsMediaLockedSubtitle;

  /// No description provided for @caseWsMediaHeading.
  ///
  /// In en, this message translates to:
  /// **'CASE EVIDENCE, DOCUMENTS & IMAGES'**
  String get caseWsMediaHeading;

  /// No description provided for @caseWsAttachFile.
  ///
  /// In en, this message translates to:
  /// **'Attach File'**
  String get caseWsAttachFile;

  /// No description provided for @caseWsNoMedia.
  ///
  /// In en, this message translates to:
  /// **'No media files attached to this case yet.'**
  String get caseWsNoMedia;

  /// No description provided for @caseWsEncryptedMedia.
  ///
  /// In en, this message translates to:
  /// **'{filename} (Encrypted Media)'**
  String caseWsEncryptedMedia(String filename);

  /// No description provided for @caseWsEncryptedSuffix.
  ///
  /// In en, this message translates to:
  /// **' • Encrypted'**
  String get caseWsEncryptedSuffix;

  /// No description provided for @caseWsShare.
  ///
  /// In en, this message translates to:
  /// **'Share'**
  String get caseWsShare;

  /// No description provided for @caseWsEncryptMedia.
  ///
  /// In en, this message translates to:
  /// **'Encrypt Media Alone'**
  String get caseWsEncryptMedia;

  /// No description provided for @caseWsManageMediaEncryption.
  ///
  /// In en, this message translates to:
  /// **'Manage Media Encryption / Lock'**
  String get caseWsManageMediaEncryption;

  /// No description provided for @caseWsShareFile.
  ///
  /// In en, this message translates to:
  /// **'Share File'**
  String get caseWsShareFile;

  /// No description provided for @caseWsRemoveMedia.
  ///
  /// In en, this message translates to:
  /// **'Remove Media'**
  String get caseWsRemoveMedia;

  /// No description provided for @caseWsDeleteMediaTitle.
  ///
  /// In en, this message translates to:
  /// **'Move media \"{filename}\" to Recovery Bin?'**
  String caseWsDeleteMediaTitle(String filename);

  /// No description provided for @caseWsDeleteMediaMessage.
  ///
  /// In en, this message translates to:
  /// **'Both the attachment file and its caption metadata will remain recoverable from the Recovery Bin.'**
  String get caseWsDeleteMediaMessage;

  /// No description provided for @caseWsUnlock.
  ///
  /// In en, this message translates to:
  /// **'Unlock'**
  String get caseWsUnlock;

  /// No description provided for @caseWsUnlockItem.
  ///
  /// In en, this message translates to:
  /// **'Unlock Item'**
  String get caseWsUnlockItem;

  /// No description provided for @caseWsNoKeyringKey.
  ///
  /// In en, this message translates to:
  /// **'No legacy Linux Keyring key found for this item.'**
  String get caseWsNoKeyringKey;

  /// No description provided for @caseWsUnlockFailed.
  ///
  /// In en, this message translates to:
  /// **'Unlock failed: {error}'**
  String caseWsUnlockFailed(String error);

  /// No description provided for @caseWsUnlockTitle.
  ///
  /// In en, this message translates to:
  /// **'Unlock {label}'**
  String caseWsUnlockTitle(String label);

  /// No description provided for @caseWsItemPassphrase.
  ///
  /// In en, this message translates to:
  /// **'Item Passphrase'**
  String get caseWsItemPassphrase;

  /// No description provided for @caseWsUnlockReason.
  ///
  /// In en, this message translates to:
  /// **'Unlock \"{label}\"'**
  String caseWsUnlockReason(String label);

  /// No description provided for @caseWsProtectReason.
  ///
  /// In en, this message translates to:
  /// **'Protect \"{label}\" with your device lock'**
  String caseWsProtectReason(String label);

  /// No description provided for @caseWsEncryptionFailed.
  ///
  /// In en, this message translates to:
  /// **'Encryption failed: {error}'**
  String caseWsEncryptionFailed(String error);

  /// No description provided for @caseWsSecurityTitle.
  ///
  /// In en, this message translates to:
  /// **'Security: {label}'**
  String caseWsSecurityTitle(String label);

  /// No description provided for @caseWsSecurityBody.
  ///
  /// In en, this message translates to:
  /// **'This {scope} is encrypted and currently unlocked in memory.'**
  String caseWsSecurityBody(String scope);

  /// No description provided for @caseWsLockNow.
  ///
  /// In en, this message translates to:
  /// **'Lock Now'**
  String get caseWsLockNow;

  /// No description provided for @caseWsRemoveEncryption.
  ///
  /// In en, this message translates to:
  /// **'Remove Encryption'**
  String get caseWsRemoveEncryption;

  /// No description provided for @caseWsRemoveEncryptionFailed.
  ///
  /// In en, this message translates to:
  /// **'Could not remove encryption: {error}'**
  String caseWsRemoveEncryptionFailed(String error);

  /// No description provided for @caseWsClientAlertsOptIn.
  ///
  /// In en, this message translates to:
  /// **'Opt-in to Client Check-In Alerts'**
  String get caseWsClientAlertsOptIn;

  /// No description provided for @caseWsChartAlertsOptIn.
  ///
  /// In en, this message translates to:
  /// **'Enable Proactive Alerts for this Chart'**
  String get caseWsChartAlertsOptIn;

  /// No description provided for @caseWsAlertsDescription.
  ///
  /// In en, this message translates to:
  /// **'Sends upcoming lunations, transits & lifecycle returns.'**
  String get caseWsAlertsDescription;

  /// No description provided for @caseWsImportOsContact.
  ///
  /// In en, this message translates to:
  /// **'Import OS Contact'**
  String get caseWsImportOsContact;

  /// No description provided for @caseWsContactExported.
  ///
  /// In en, this message translates to:
  /// **'Exported contact to device Contacts.'**
  String get caseWsContactExported;

  /// No description provided for @caseWsContactExportFailed.
  ///
  /// In en, this message translates to:
  /// **'Could not export contact to device.'**
  String get caseWsContactExportFailed;

  /// No description provided for @caseWsExportToContacts.
  ///
  /// In en, this message translates to:
  /// **'Export to Contacts'**
  String get caseWsExportToContacts;

  /// No description provided for @caseWsExportVcf.
  ///
  /// In en, this message translates to:
  /// **'Export .vcf'**
  String get caseWsExportVcf;

  /// No description provided for @caseWsSaveContact.
  ///
  /// In en, this message translates to:
  /// **'Save Contact'**
  String get caseWsSaveContact;

  /// No description provided for @caseWsCalcLockedTitle.
  ///
  /// In en, this message translates to:
  /// **'Case Calculations are Locked'**
  String get caseWsCalcLockedTitle;

  /// No description provided for @caseWsCalcLockedSubtitle.
  ///
  /// In en, this message translates to:
  /// **'Unlock this encrypted Case to inspect `.pcalc.json` calculation artifacts.'**
  String get caseWsCalcLockedSubtitle;

  /// No description provided for @caseWsCalcHeading.
  ///
  /// In en, this message translates to:
  /// **'SAVED `.pcalc.json` SCRIPT CALCULATIONS ({count})'**
  String caseWsCalcHeading(int count);

  /// No description provided for @caseWsNewCalculation.
  ///
  /// In en, this message translates to:
  /// **'New Calculation'**
  String get caseWsNewCalculation;

  /// No description provided for @caseWsNoCalcsPowerGlove.
  ///
  /// In en, this message translates to:
  /// **'No `.pcalc.json` calculations in this Case yet. Run a query in PowerGlove Studio to attach results here.'**
  String get caseWsNoCalcsPowerGlove;

  /// No description provided for @caseWsNoCalcs.
  ///
  /// In en, this message translates to:
  /// **'No saved calculations in this Case.'**
  String get caseWsNoCalcs;

  /// No description provided for @caseWsCalcLocked.
  ///
  /// In en, this message translates to:
  /// **'Encrypted `.pcalc.json` item is locked.'**
  String get caseWsCalcLocked;

  /// No description provided for @caseWsEncryptCalc.
  ///
  /// In en, this message translates to:
  /// **'Encrypt Calculation'**
  String get caseWsEncryptCalc;

  /// No description provided for @caseWsManageEncryption.
  ///
  /// In en, this message translates to:
  /// **'Manage Encryption'**
  String get caseWsManageEncryption;

  /// No description provided for @caseWsExportCalc.
  ///
  /// In en, this message translates to:
  /// **'Export / Send Calculation'**
  String get caseWsExportCalc;

  /// No description provided for @caseWsMoveCalcToBin.
  ///
  /// In en, this message translates to:
  /// **'Move Calculation to Recovery Bin'**
  String get caseWsMoveCalcToBin;

  /// No description provided for @caseWsRerunPowerGlove.
  ///
  /// In en, this message translates to:
  /// **'Re-run in PowerGlove Studio'**
  String get caseWsRerunPowerGlove;

  /// No description provided for @setBkPackaging.
  ///
  /// In en, this message translates to:
  /// **'Packaging & computing BLAKE3 digest...'**
  String get setBkPackaging;

  /// No description provided for @setBkExportFailed.
  ///
  /// In en, this message translates to:
  /// **'Manual backup export failed'**
  String get setBkExportFailed;

  /// No description provided for @setBkSaveArchive.
  ///
  /// In en, this message translates to:
  /// **'Save Backup Archive'**
  String get setBkSaveArchive;

  /// No description provided for @setBkDestPath.
  ///
  /// In en, this message translates to:
  /// **'Destination .parabola-backup File Path'**
  String get setBkDestPath;

  /// No description provided for @setBkSaveBackup.
  ///
  /// In en, this message translates to:
  /// **'Save Backup'**
  String get setBkSaveBackup;

  /// No description provided for @setBkPreparingShare.
  ///
  /// In en, this message translates to:
  /// **'Preparing shareable archive...'**
  String get setBkPreparingShare;

  /// No description provided for @setBkShareFailed.
  ///
  /// In en, this message translates to:
  /// **'Share failed'**
  String get setBkShareFailed;

  /// No description provided for @setBkSharedBackup.
  ///
  /// In en, this message translates to:
  /// **'Shared Backup'**
  String get setBkSharedBackup;

  /// No description provided for @setBkShareTitle.
  ///
  /// In en, this message translates to:
  /// **'Share PARABOLA Vault Backup'**
  String get setBkShareTitle;

  /// No description provided for @setBkShareOpened.
  ///
  /// In en, this message translates to:
  /// **'Opened OS share sheet for backup archive.'**
  String get setBkShareOpened;

  /// No description provided for @setBkOpenFile.
  ///
  /// In en, this message translates to:
  /// **'Open Backup File'**
  String get setBkOpenFile;

  /// No description provided for @setBkArchivePath.
  ///
  /// In en, this message translates to:
  /// **'Path to .parabola-backup archive'**
  String get setBkArchivePath;

  /// No description provided for @setBkInspect.
  ///
  /// In en, this message translates to:
  /// **'Inspect Backup'**
  String get setBkInspect;

  /// No description provided for @setBkVerifying.
  ///
  /// In en, this message translates to:
  /// **'Verifying BLAKE3 checksum & archive structure...'**
  String get setBkVerifying;

  /// No description provided for @setBkDecrypting.
  ///
  /// In en, this message translates to:
  /// **'Decrypting and verifying encrypted backup...'**
  String get setBkDecrypting;

  /// No description provided for @setBkVerified.
  ///
  /// In en, this message translates to:
  /// **'Verified Vault Backup'**
  String get setBkVerified;

  /// No description provided for @setBkStrategy.
  ///
  /// In en, this message translates to:
  /// **'Restore Strategy'**
  String get setBkStrategy;

  /// No description provided for @setBkMerge.
  ///
  /// In en, this message translates to:
  /// **'Merge (Safe)'**
  String get setBkMerge;

  /// No description provided for @setBkReplace.
  ///
  /// In en, this message translates to:
  /// **'Replace All (Snapshots First)'**
  String get setBkReplace;

  /// No description provided for @setBkMergeSub.
  ///
  /// In en, this message translates to:
  /// **'Keeps your existing Cases & custom themes and merges non-colliding entries from the backup.'**
  String get setBkMergeSub;

  /// No description provided for @setBkReplaceSub.
  ///
  /// In en, this message translates to:
  /// **'Saves a local pre-restore safety snapshot first, then replaces your Vault with the backup contents.'**
  String get setBkReplaceSub;

  /// No description provided for @setBkRestoreVault.
  ///
  /// In en, this message translates to:
  /// **'Restore Vault'**
  String get setBkRestoreVault;

  /// No description provided for @setBkCreatingSnapshot.
  ///
  /// In en, this message translates to:
  /// **'Creating local Vault snapshot...'**
  String get setBkCreatingSnapshot;

  /// No description provided for @setBkSnapshotFailed.
  ///
  /// In en, this message translates to:
  /// **'Snapshot failed'**
  String get setBkSnapshotFailed;

  /// No description provided for @setBkUploadingIcloud.
  ///
  /// In en, this message translates to:
  /// **'Uploading Vault backup to iCloud...'**
  String get setBkUploadingIcloud;

  /// No description provided for @setBkIcloudUnavailable.
  ///
  /// In en, this message translates to:
  /// **'iCloud backup unavailable'**
  String get setBkIcloudUnavailable;

  /// No description provided for @setBkBackedUpIcloud.
  ///
  /// In en, this message translates to:
  /// **'Backed up Vault to Apple iCloud.'**
  String get setBkBackedUpIcloud;

  /// No description provided for @setBkSetDriveFolder.
  ///
  /// In en, this message translates to:
  /// **'Set Google Drive Sync Folder'**
  String get setBkSetDriveFolder;

  /// No description provided for @setBkDriveFolderPath.
  ///
  /// In en, this message translates to:
  /// **'Local Google Drive / Sync Directory Path'**
  String get setBkDriveFolderPath;

  /// No description provided for @setBkLinkFolder.
  ///
  /// In en, this message translates to:
  /// **'Link Folder'**
  String get setBkLinkFolder;

  /// No description provided for @setBkWritingFolder.
  ///
  /// In en, this message translates to:
  /// **'Writing backup to Drive sync folder...'**
  String get setBkWritingFolder;

  /// No description provided for @setBkFolderSyncFailed.
  ///
  /// In en, this message translates to:
  /// **'Folder sync failed'**
  String get setBkFolderSyncFailed;

  /// No description provided for @setBkSavedSaf.
  ///
  /// In en, this message translates to:
  /// **'Saved backup to Android Storage Access Framework folder.'**
  String get setBkSavedSaf;

  /// No description provided for @setBkEnterClientId.
  ///
  /// In en, this message translates to:
  /// **'Enter your Google OAuth 2.0 Client ID or use \"Paste OAuth Token\" / Sync Folder.'**
  String get setBkEnterClientId;

  /// No description provided for @setBkWaitingGoogle.
  ///
  /// In en, this message translates to:
  /// **'Waiting for Google Drive browser authorization...'**
  String get setBkWaitingGoogle;

  /// No description provided for @setBkGoogleSignInFailed.
  ///
  /// In en, this message translates to:
  /// **'Google Drive sign-in failed'**
  String get setBkGoogleSignInFailed;

  /// No description provided for @setBkGoogleConnected.
  ///
  /// In en, this message translates to:
  /// **'Connected Google Drive via OAuth 2.0 PKCE.'**
  String get setBkGoogleConnected;

  /// No description provided for @setBkPasteTokenTitle.
  ///
  /// In en, this message translates to:
  /// **'Paste Google Drive OAuth Access Token'**
  String get setBkPasteTokenTitle;

  /// No description provided for @setBkBearerToken.
  ///
  /// In en, this message translates to:
  /// **'Bearer Access Token (ya29...)'**
  String get setBkBearerToken;

  /// No description provided for @setBkConnect.
  ///
  /// In en, this message translates to:
  /// **'Connect'**
  String get setBkConnect;

  /// No description provided for @setBkTokenConnected.
  ///
  /// In en, this message translates to:
  /// **'Connected Google Drive session token.'**
  String get setBkTokenConnected;

  /// No description provided for @setBkUploadingDrive.
  ///
  /// In en, this message translates to:
  /// **'Uploading Vault backup to Google Drive...'**
  String get setBkUploadingDrive;

  /// No description provided for @setBkDriveUploadFailed.
  ///
  /// In en, this message translates to:
  /// **'Google Drive upload failed'**
  String get setBkDriveUploadFailed;

  /// No description provided for @setBkInventory.
  ///
  /// In en, this message translates to:
  /// **'PARABOLA VAULT INVENTORY'**
  String get setBkInventory;

  /// No description provided for @setBkIncludes.
  ///
  /// In en, this message translates to:
  /// **'Includes cases, charts, themes, tradition lenses, wallpapers & custom Knowledgebase entries.'**
  String get setBkIncludes;

  /// No description provided for @setBkIncludeMedia.
  ///
  /// In en, this message translates to:
  /// **'Include Case Media Attachments'**
  String get setBkIncludeMedia;

  /// No description provided for @setBkIncludeMediaSub.
  ///
  /// In en, this message translates to:
  /// **'Turn off for fast chart/theme-only archives.'**
  String get setBkIncludeMediaSub;

  /// No description provided for @setBkOfflineHeader.
  ///
  /// In en, this message translates to:
  /// **'OFFLINE MANUAL FILE BACKUP'**
  String get setBkOfflineHeader;

  /// No description provided for @setBkOfflineIntro.
  ///
  /// In en, this message translates to:
  /// **'Export your entire Vault—Cases, charts, notes, ZR logs, custom themes, pattern watches, and optional media—to a single BLAKE3-verified .parabola-backup file with zero cloud account required.'**
  String get setBkOfflineIntro;

  /// No description provided for @setBkExportFile.
  ///
  /// In en, this message translates to:
  /// **'Export Backup to File'**
  String get setBkExportFile;

  /// No description provided for @setBkRestoreFile.
  ///
  /// In en, this message translates to:
  /// **'Restore from File'**
  String get setBkRestoreFile;

  /// No description provided for @setBkQuickSnapshot.
  ///
  /// In en, this message translates to:
  /// **'Quick Local Snapshot'**
  String get setBkQuickSnapshot;

  /// No description provided for @setBkLanTitle.
  ///
  /// In en, this message translates to:
  /// **'LAN Sync & Unlimited Device Pairing'**
  String get setBkLanTitle;

  /// No description provided for @setBkNoSnapshots.
  ///
  /// In en, this message translates to:
  /// **'No local snapshots yet. Tap \"Export Backup to File\" or \"Quick Local Snapshot\".'**
  String get setBkNoSnapshots;

  /// No description provided for @setBkRestore.
  ///
  /// In en, this message translates to:
  /// **'Restore'**
  String get setBkRestore;

  /// No description provided for @setBkShare.
  ///
  /// In en, this message translates to:
  /// **'Share'**
  String get setBkShare;

  /// No description provided for @setBkDeleteSnapshotTitle.
  ///
  /// In en, this message translates to:
  /// **'Delete Local Snapshot?'**
  String get setBkDeleteSnapshotTitle;

  /// No description provided for @setBkDeletePermanently.
  ///
  /// In en, this message translates to:
  /// **'Delete Permanently'**
  String get setBkDeletePermanently;

  /// No description provided for @setBkDelete.
  ///
  /// In en, this message translates to:
  /// **'Delete'**
  String get setBkDelete;

  /// No description provided for @setBkIcloudHeader.
  ///
  /// In en, this message translates to:
  /// **'APPLE ICLOUD DRIVE'**
  String get setBkIcloudHeader;

  /// No description provided for @setBkAvailable.
  ///
  /// In en, this message translates to:
  /// **'Available'**
  String get setBkAvailable;

  /// No description provided for @setBkPickerFallback.
  ///
  /// In en, this message translates to:
  /// **'Picker Fallback'**
  String get setBkPickerFallback;

  /// No description provided for @setBkAppleOrFolder.
  ///
  /// In en, this message translates to:
  /// **'Apple Devices / Sync Folder'**
  String get setBkAppleOrFolder;

  /// No description provided for @setBkIcloudNoEntitlement.
  ///
  /// In en, this message translates to:
  /// **'On iOS/macOS without a provisioned iCloud entitlement, backing up opens the native Files / iCloud Drive Save sheet directly.'**
  String get setBkIcloudNoEntitlement;

  /// No description provided for @setBkIcloudNonApple.
  ///
  /// In en, this message translates to:
  /// **'On non-Apple OSes you can mirror backups to an exported .parabola-backup file or configure PARABOLA_ICLOUD_DIR, then restore seamlessly on iOS/macOS.'**
  String get setBkIcloudNonApple;

  /// No description provided for @setBkPreferIcloud.
  ///
  /// In en, this message translates to:
  /// **'Prefer iCloud as Auto-Backup Destination'**
  String get setBkPreferIcloud;

  /// No description provided for @setBkBackupIcloudNow.
  ///
  /// In en, this message translates to:
  /// **'Back Up Vault to iCloud Now'**
  String get setBkBackupIcloudNow;

  /// No description provided for @setBkNoIcloud.
  ///
  /// In en, this message translates to:
  /// **'No iCloud backups listed yet.'**
  String get setBkNoIcloud;

  /// No description provided for @setBkDownloadRestore.
  ///
  /// In en, this message translates to:
  /// **'Download & Restore'**
  String get setBkDownloadRestore;

  /// No description provided for @setBkDeleteIcloud.
  ///
  /// In en, this message translates to:
  /// **'Delete iCloud Archive'**
  String get setBkDeleteIcloud;

  /// No description provided for @setBkDeleteIcloudTitle.
  ///
  /// In en, this message translates to:
  /// **'Delete iCloud Archive?'**
  String get setBkDeleteIcloudTitle;

  /// No description provided for @setBkSyncFolderHeader.
  ///
  /// In en, this message translates to:
  /// **'SYNC FOLDER (SAF / NEXTCLOUD / DRIVE — FOSS)'**
  String get setBkSyncFolderHeader;

  /// No description provided for @setBkSafSub.
  ///
  /// In en, this message translates to:
  /// **'Uses standard Android Storage Access Framework (F-Droid compliant). Select \"My Drive\" in Google Drive or any cloud provider folder.'**
  String get setBkSafSub;

  /// No description provided for @setBkDesktopFolderSub.
  ///
  /// In en, this message translates to:
  /// **'Works automatically with Google Drive for Desktop, Nextcloud, Syncthing, or any synced directory.'**
  String get setBkDesktopFolderSub;

  /// No description provided for @setBkChooseFolder.
  ///
  /// In en, this message translates to:
  /// **'Choose Drive / Sync Folder'**
  String get setBkChooseFolder;

  /// No description provided for @setBkSyncNow.
  ///
  /// In en, this message translates to:
  /// **'Sync to Folder Now'**
  String get setBkSyncNow;

  /// No description provided for @setBkGdriveHeader.
  ///
  /// In en, this message translates to:
  /// **'DIRECT GOOGLE DRIVE API (OAUTH 2.0 PKCE)'**
  String get setBkGdriveHeader;

  /// No description provided for @setBkConnected.
  ///
  /// In en, this message translates to:
  /// **'Connected'**
  String get setBkConnected;

  /// No description provided for @setBkDisconnected.
  ///
  /// In en, this message translates to:
  /// **'Disconnected'**
  String get setBkDisconnected;

  /// No description provided for @setBkClientId.
  ///
  /// In en, this message translates to:
  /// **'Google OAuth 2.0 Client ID (Desktop / Loopback)'**
  String get setBkClientId;

  /// No description provided for @setBkAppData.
  ///
  /// In en, this message translates to:
  /// **'Use Hidden App Data Folder (drive.appdata)'**
  String get setBkAppData;

  /// No description provided for @setBkAppDataSub.
  ///
  /// In en, this message translates to:
  /// **'Off = stores inside visible \"PARABOLA Backups\" Drive folder (drive.file).'**
  String get setBkAppDataSub;

  /// No description provided for @setBkConnectDrive.
  ///
  /// In en, this message translates to:
  /// **'Connect Google Drive'**
  String get setBkConnectDrive;

  /// No description provided for @setBkPasteToken.
  ///
  /// In en, this message translates to:
  /// **'Paste OAuth Token'**
  String get setBkPasteToken;

  /// No description provided for @setBkUploadDrive.
  ///
  /// In en, this message translates to:
  /// **'Upload Vault to Google Drive'**
  String get setBkUploadDrive;

  /// No description provided for @setBkRefreshList.
  ///
  /// In en, this message translates to:
  /// **'Refresh List'**
  String get setBkRefreshList;

  /// No description provided for @setBkDisconnect.
  ///
  /// In en, this message translates to:
  /// **'Disconnect'**
  String get setBkDisconnect;

  /// No description provided for @setBkNoRemote.
  ///
  /// In en, this message translates to:
  /// **'No remote backups found yet.'**
  String get setBkNoRemote;

  /// No description provided for @setBkDeleteRemote.
  ///
  /// In en, this message translates to:
  /// **'Delete Remote Backup'**
  String get setBkDeleteRemote;

  /// No description provided for @setBkDeleteRemoteTitle.
  ///
  /// In en, this message translates to:
  /// **'Delete Remote Backup?'**
  String get setBkDeleteRemoteTitle;

  /// No description provided for @setBkKindCase.
  ///
  /// In en, this message translates to:
  /// **'CASE'**
  String get setBkKindCase;

  /// No description provided for @setBkKindChart.
  ///
  /// In en, this message translates to:
  /// **'CHART'**
  String get setBkKindChart;

  /// No description provided for @setBkKindRevision.
  ///
  /// In en, this message translates to:
  /// **'REVISION'**
  String get setBkKindRevision;

  /// No description provided for @setBkKindNote.
  ///
  /// In en, this message translates to:
  /// **'NOTE'**
  String get setBkKindNote;

  /// No description provided for @setBkKindZr.
  ///
  /// In en, this message translates to:
  /// **'ZR'**
  String get setBkKindZr;

  /// No description provided for @setBkKindMedia.
  ///
  /// In en, this message translates to:
  /// **'MEDIA'**
  String get setBkKindMedia;

  /// No description provided for @setBkPurgeFailed.
  ///
  /// In en, this message translates to:
  /// **'Purge failed'**
  String get setBkPurgeFailed;

  /// No description provided for @setBkEmptyBinTitle.
  ///
  /// In en, this message translates to:
  /// **'Empty Recovery Bin permanently?'**
  String get setBkEmptyBinTitle;

  /// No description provided for @setBkEmptyPermanently.
  ///
  /// In en, this message translates to:
  /// **'Empty Permanently'**
  String get setBkEmptyPermanently;

  /// No description provided for @setBkEmptyBinFailed.
  ///
  /// In en, this message translates to:
  /// **'Empty Bin failed'**
  String get setBkEmptyBinFailed;

  /// No description provided for @setBkBinTitle.
  ///
  /// In en, this message translates to:
  /// **'Vault Recovery Bin'**
  String get setBkBinTitle;

  /// No description provided for @setBkEmptyBin.
  ///
  /// In en, this message translates to:
  /// **'Empty Bin'**
  String get setBkEmptyBin;

  /// No description provided for @setBkBinIntro.
  ///
  /// In en, this message translates to:
  /// **'Deleted cases, charts, notes, ZR pages, and media are moved here instead of being erased. Overwritten charts also keep up to 50 automatic prior revisions.'**
  String get setBkBinIntro;

  /// No description provided for @setBkBinEmpty.
  ///
  /// In en, this message translates to:
  /// **'Recovery Bin is Empty'**
  String get setBkBinEmpty;

  /// No description provided for @setBkBinEmptySub.
  ///
  /// In en, this message translates to:
  /// **'Deleted charts, notes, and pre-overwrite chart revisions will appear here automatically.'**
  String get setBkBinEmptySub;

  /// No description provided for @setBkPriorRevision.
  ///
  /// In en, this message translates to:
  /// **'Prior revision snapshot'**
  String get setBkPriorRevision;

  /// No description provided for @setBkSoftDeleted.
  ///
  /// In en, this message translates to:
  /// **'Soft-deleted'**
  String get setBkSoftDeleted;

  /// No description provided for @setBkPurge.
  ///
  /// In en, this message translates to:
  /// **'Purge'**
  String get setBkPurge;

  /// No description provided for @setBkTitle.
  ///
  /// In en, this message translates to:
  /// **'BACKUP & CLOUD SYNC'**
  String get setBkTitle;

  /// No description provided for @setBkTabManual.
  ///
  /// In en, this message translates to:
  /// **'Manual File'**
  String get setBkTabManual;

  /// No description provided for @setBkTabSyncFolder.
  ///
  /// In en, this message translates to:
  /// **'Sync Folder'**
  String get setBkTabSyncFolder;

  /// No description provided for @setBkRecoveryBin.
  ///
  /// In en, this message translates to:
  /// **'Recovery Bin'**
  String get setBkRecoveryBin;

  /// No description provided for @setBkPlatformLock.
  ///
  /// In en, this message translates to:
  /// **'Platform Lock'**
  String get setBkPlatformLock;

  /// No description provided for @setBkUnencrypted.
  ///
  /// In en, this message translates to:
  /// **'Unencrypted (Plaintext Vault)'**
  String get setBkUnencrypted;

  /// No description provided for @setBkCustomPassphrase.
  ///
  /// In en, this message translates to:
  /// **'Custom Passphrase (Argon2id + XChaCha20)'**
  String get setBkCustomPassphrase;

  /// No description provided for @setBkSecurityHeader.
  ///
  /// In en, this message translates to:
  /// **'VAULT ENCRYPTION & SECURITY'**
  String get setBkSecurityHeader;

  /// No description provided for @setBkUnlocked.
  ///
  /// In en, this message translates to:
  /// **'UNLOCKED'**
  String get setBkUnlocked;

  /// No description provided for @setBkLocked.
  ///
  /// In en, this message translates to:
  /// **'LOCKED'**
  String get setBkLocked;

  /// No description provided for @setBkOff.
  ///
  /// In en, this message translates to:
  /// **'OFF'**
  String get setBkOff;

  /// No description provided for @setBkEncryptPassphraseOnly.
  ///
  /// In en, this message translates to:
  /// **'Encrypt the full Vault using a custom passphrase (Argon2id + XChaCha20-Poly1305), or encrypt individual cases, charts, notes, calculations, ZR pages, and media inside any workspace.'**
  String get setBkEncryptPassphraseOnly;

  /// No description provided for @setBkEnableEncryption.
  ///
  /// In en, this message translates to:
  /// **'Enable Vault Encryption'**
  String get setBkEnableEncryption;

  /// No description provided for @setBkLockNow.
  ///
  /// In en, this message translates to:
  /// **'Lock Vault Now'**
  String get setBkLockNow;

  /// No description provided for @setBkChangePassphrase.
  ///
  /// In en, this message translates to:
  /// **'Change Passphrase / Mode'**
  String get setBkChangePassphrase;

  /// No description provided for @setBkDisableEncryption.
  ///
  /// In en, this message translates to:
  /// **'Disable Encryption'**
  String get setBkDisableEncryption;

  /// No description provided for @setBkLock.
  ///
  /// In en, this message translates to:
  /// **'Lock'**
  String get setBkLock;

  /// No description provided for @setBkUnlock.
  ///
  /// In en, this message translates to:
  /// **'Unlock'**
  String get setBkUnlock;

  /// No description provided for @setBkArchiveHeader.
  ///
  /// In en, this message translates to:
  /// **'ARCHIVE ENCRYPTION & SELECTIVE BACKUP SCOPE'**
  String get setBkArchiveHeader;

  /// No description provided for @setBkEncryptBackups.
  ///
  /// In en, this message translates to:
  /// **'Encrypt Created Backups (.parabola-backup)'**
  String get setBkEncryptBackups;

  /// No description provided for @setBkEncryptBackupsSub.
  ///
  /// In en, this message translates to:
  /// **'Seals archive contents with XChaCha20-Poly1305 and strips plaintext case titles.'**
  String get setBkEncryptBackupsSub;

  /// No description provided for @setBkUseVaultKey.
  ///
  /// In en, this message translates to:
  /// **'Use Vault Key'**
  String get setBkUseVaultKey;

  /// No description provided for @setBkBackupPassphrase.
  ///
  /// In en, this message translates to:
  /// **'Backup Passphrase'**
  String get setBkBackupPassphrase;

  /// No description provided for @setBkChange.
  ///
  /// In en, this message translates to:
  /// **'Change'**
  String get setBkChange;

  /// No description provided for @setBkSelective.
  ///
  /// In en, this message translates to:
  /// **'Selective Backup (Specific Cases, Charts, Notes or ZR)'**
  String get setBkSelective;

  /// No description provided for @setBkFullVault.
  ///
  /// In en, this message translates to:
  /// **'Currently backing up the complete Vault.'**
  String get setBkFullVault;

  /// No description provided for @setBkIncludeThemes.
  ///
  /// In en, this message translates to:
  /// **'Include UI themes, knowledge & pattern watches'**
  String get setBkIncludeThemes;

  /// No description provided for @setBkNoUnlockedCases.
  ///
  /// In en, this message translates to:
  /// **'No unlocked cases available for selection.'**
  String get setBkNoUnlockedCases;

  /// No description provided for @setBkUnlockToSelect.
  ///
  /// In en, this message translates to:
  /// **'Unlock case to select individual charts/notes/ZR pages.'**
  String get setBkUnlockToSelect;

  /// No description provided for @setBkSelectAtLeastOne.
  ///
  /// In en, this message translates to:
  /// **'Select at least one case, chart, note, or ZR page for selective backup (or turn off Selective Backup).'**
  String get setBkSelectAtLeastOne;

  /// No description provided for @setBkAuthEncrypt.
  ///
  /// In en, this message translates to:
  /// **'Authenticate to encrypt this PARABOLA backup archive'**
  String get setBkAuthEncrypt;

  /// No description provided for @setBkDeviceLockCancelled.
  ///
  /// In en, this message translates to:
  /// **'Device lock authentication was cancelled.'**
  String get setBkDeviceLockCancelled;

  /// No description provided for @setBkPassphrase.
  ///
  /// In en, this message translates to:
  /// **'Passphrase'**
  String get setBkPassphrase;

  /// No description provided for @setBkUsePassphrase.
  ///
  /// In en, this message translates to:
  /// **'Use Passphrase'**
  String get setBkUsePassphrase;

  /// No description provided for @setBkUnlockEncrypted.
  ///
  /// In en, this message translates to:
  /// **'Unlock Encrypted Backup'**
  String get setBkUnlockEncrypted;

  /// No description provided for @setBkDecryptArchive.
  ///
  /// In en, this message translates to:
  /// **'Decrypt Archive'**
  String get setBkDecryptArchive;

  /// No description provided for @setBkDecryptReason.
  ///
  /// In en, this message translates to:
  /// **'Decrypt PARABOLA backup archive'**
  String get setBkDecryptReason;

  /// No description provided for @setBkDeviceAuthWasCancelled.
  ///
  /// In en, this message translates to:
  /// **'Device authentication was cancelled.'**
  String get setBkDeviceAuthWasCancelled;

  /// No description provided for @setBkBindReason.
  ///
  /// In en, this message translates to:
  /// **'Bind PARABOLA Vault encryption key to your device lock'**
  String get setBkBindReason;

  /// No description provided for @setBkDeviceAuthCancelled.
  ///
  /// In en, this message translates to:
  /// **'Device authentication cancelled.'**
  String get setBkDeviceAuthCancelled;

  /// No description provided for @setBkEncrypting.
  ///
  /// In en, this message translates to:
  /// **'Encrypting PARABOLA Vault at rest...'**
  String get setBkEncrypting;

  /// No description provided for @setBkEncryptionEnabled.
  ///
  /// In en, this message translates to:
  /// **'Full-Vault encryption enabled.'**
  String get setBkEncryptionEnabled;

  /// No description provided for @setBkUpdatingPolicy.
  ///
  /// In en, this message translates to:
  /// **'Updating Vault passphrase & policy...'**
  String get setBkUpdatingPolicy;

  /// No description provided for @setBkUpdatedSecurity.
  ///
  /// In en, this message translates to:
  /// **'Updated Vault security settings.'**
  String get setBkUpdatedSecurity;

  /// No description provided for @setBkPassphraseRequired.
  ///
  /// In en, this message translates to:
  /// **'Vault passphrase is required to decrypt.'**
  String get setBkPassphraseRequired;

  /// No description provided for @setBkVerifyDisable.
  ///
  /// In en, this message translates to:
  /// **'Verify device lock to disable Vault encryption'**
  String get setBkVerifyDisable;

  /// No description provided for @setBkStillEncrypted.
  ///
  /// In en, this message translates to:
  /// **'Device authentication cancelled; Vault remains encrypted.'**
  String get setBkStillEncrypted;

  /// No description provided for @setBkNoKeyring.
  ///
  /// In en, this message translates to:
  /// **'No Linux Keyring key found and Vault session is locked.'**
  String get setBkNoKeyring;

  /// No description provided for @setBkDecryptingFiles.
  ///
  /// In en, this message translates to:
  /// **'Verifying & decrypting Vault files to plaintext...'**
  String get setBkDecryptingFiles;

  /// No description provided for @setBkEncryptionDisabled.
  ///
  /// In en, this message translates to:
  /// **'Disabled Vault encryption.'**
  String get setBkEncryptionDisabled;

  /// No description provided for @setBkItemPassphrase.
  ///
  /// In en, this message translates to:
  /// **'Item Passphrase'**
  String get setBkItemPassphrase;

  /// No description provided for @chartPhotoOf.
  ///
  /// In en, this message translates to:
  /// **'Photo: {title}'**
  String chartPhotoOf(String title);

  /// No description provided for @chartGoDeeper.
  ///
  /// In en, this message translates to:
  /// **'Go deeper'**
  String get chartGoDeeper;

  /// No description provided for @chartFullArticle.
  ///
  /// In en, this message translates to:
  /// **'Full article'**
  String get chartFullArticle;

  /// No description provided for @chartHouseOrdinal.
  ///
  /// In en, this message translates to:
  /// **'{ordinal} house'**
  String chartHouseOrdinal(String ordinal);

  /// No description provided for @chartRetrogradeWord.
  ///
  /// In en, this message translates to:
  /// **'retrograde'**
  String get chartRetrogradeWord;

  /// No description provided for @chartWhatItMeans.
  ///
  /// In en, this message translates to:
  /// **'What it means'**
  String get chartWhatItMeans;

  /// No description provided for @chartInThisChart.
  ///
  /// In en, this message translates to:
  /// **'In this chart'**
  String get chartInThisChart;

  /// No description provided for @chartInSign.
  ///
  /// In en, this message translates to:
  /// **'In {sign}'**
  String chartInSign(String sign);

  /// No description provided for @chartInHouseOrdinal.
  ///
  /// In en, this message translates to:
  /// **'In the {ordinal} house'**
  String chartInHouseOrdinal(String ordinal);

  /// No description provided for @chartJaiminiKaraka.
  ///
  /// In en, this message translates to:
  /// **'Jaimini karaka'**
  String get chartJaiminiKaraka;

  /// No description provided for @chartBodyAspectsIntro.
  ///
  /// In en, this message translates to:
  /// **'How {body} works with other bodies here, tightest first.'**
  String chartBodyAspectsIntro(String body);

  /// No description provided for @chartDignityDomicile.
  ///
  /// In en, this message translates to:
  /// **'{body} is at home here (domicile): its nature flows freely.'**
  String chartDignityDomicile(String body);

  /// No description provided for @chartDignityExaltation.
  ///
  /// In en, this message translates to:
  /// **'{body} is exalted here: honoured and at its best.'**
  String chartDignityExaltation(String body);

  /// No description provided for @chartDignityDetriment.
  ///
  /// In en, this message translates to:
  /// **'{body} is in detriment here: working against the sign\'s grain.'**
  String chartDignityDetriment(String body);

  /// No description provided for @chartDignityFall.
  ///
  /// In en, this message translates to:
  /// **'{body} is in fall here: its expression is muted.'**
  String chartDignityFall(String body);

  /// No description provided for @chartDignityPeregrine.
  ///
  /// In en, this message translates to:
  /// **'{body} acts through {sign}\'s style, guided by its ruler {ruler}.'**
  String chartDignityPeregrine(String body, String sign, String ruler);

  /// No description provided for @chartElementFire.
  ///
  /// In en, this message translates to:
  /// **'Fire'**
  String get chartElementFire;

  /// No description provided for @chartElementEarth.
  ///
  /// In en, this message translates to:
  /// **'Earth'**
  String get chartElementEarth;

  /// No description provided for @chartElementAir.
  ///
  /// In en, this message translates to:
  /// **'Air'**
  String get chartElementAir;

  /// No description provided for @chartElementWater.
  ///
  /// In en, this message translates to:
  /// **'Water'**
  String get chartElementWater;

  /// No description provided for @chartModalityCardinal.
  ///
  /// In en, this message translates to:
  /// **'Cardinal'**
  String get chartModalityCardinal;

  /// No description provided for @chartModalityFixed.
  ///
  /// In en, this message translates to:
  /// **'Fixed'**
  String get chartModalityFixed;

  /// No description provided for @chartModalityMutable.
  ///
  /// In en, this message translates to:
  /// **'Mutable'**
  String get chartModalityMutable;

  /// No description provided for @chartRuledBy.
  ///
  /// In en, this message translates to:
  /// **'ruled by {ruler}'**
  String chartRuledBy(String ruler);

  /// No description provided for @chartRuledByModern.
  ///
  /// In en, this message translates to:
  /// **'ruled by {ruler} (modern: {modern})'**
  String chartRuledByModern(String ruler, String modern);

  /// No description provided for @chartArticleUnavailable.
  ///
  /// In en, this message translates to:
  /// **'This article is not available.'**
  String get chartArticleUnavailable;

  /// No description provided for @chartKeyIdeas.
  ///
  /// In en, this message translates to:
  /// **'Key ideas'**
  String get chartKeyIdeas;

  /// No description provided for @chartTagEmpty.
  ///
  /// In en, this message translates to:
  /// **'Nothing else is filed under this tag yet.'**
  String get chartTagEmpty;

  /// No description provided for @chartTagArticles.
  ///
  /// In en, this message translates to:
  /// **'Articles that mention it:'**
  String get chartTagArticles;

  /// No description provided for @caseWsActionZr.
  ///
  /// In en, this message translates to:
  /// **'ZR'**
  String get caseWsActionZr;

  /// No description provided for @chartCustomizeLenses.
  ///
  /// In en, this message translates to:
  /// **'Customize Lenses'**
  String get chartCustomizeLenses;

  /// No description provided for @chartNoLensNotes.
  ///
  /// In en, this message translates to:
  /// **'No notes match active tradition lenses. Tap \"Customize Lenses\" to enable more.'**
  String get chartNoLensNotes;

  /// No description provided for @chartOpenArticle.
  ///
  /// In en, this message translates to:
  /// **'Open Article'**
  String get chartOpenArticle;

  /// No description provided for @chartOrbValue.
  ///
  /// In en, this message translates to:
  /// **'Orb {deg}°'**
  String chartOrbValue(String deg);

  /// No description provided for @chartKbLinks.
  ///
  /// In en, this message translates to:
  /// **'KNOWLEDGEBASE LINKS'**
  String get chartKbLinks;

  /// No description provided for @chartTransitContextFallback.
  ///
  /// In en, this message translates to:
  /// **'Astronomical transit geometry & ephemeris context'**
  String get chartTransitContextFallback;

  /// No description provided for @toolAcgKbLink.
  ///
  /// In en, this message translates to:
  /// **'Knowledgebase Link: {slug}'**
  String toolAcgKbLink(Object slug);

  /// No description provided for @toolAcgAstrocartography.
  ///
  /// In en, this message translates to:
  /// **'Astrocartography'**
  String get toolAcgAstrocartography;

  /// No description provided for @toolAcgOrb.
  ///
  /// In en, this message translates to:
  /// **'Orb {deg}°'**
  String toolAcgOrb(Object deg);

  /// No description provided for @toolAcgCitiesTab.
  ///
  /// In en, this message translates to:
  /// **'Cities ({count})'**
  String toolAcgCitiesTab(Object count);

  /// No description provided for @toolAcgParansTab.
  ///
  /// In en, this message translates to:
  /// **'Parans ({count})'**
  String toolAcgParansTab(Object count);

  /// No description provided for @toolAcgLinesTab.
  ///
  /// In en, this message translates to:
  /// **'Lines ({count})'**
  String toolAcgLinesTab(Object count);

  /// No description provided for @toolAcgNear.
  ///
  /// In en, this message translates to:
  /// **'near {place}'**
  String toolAcgNear(Object place);

  /// No description provided for @toolAcgBand.
  ///
  /// In en, this message translates to:
  /// **'Band: {band}'**
  String toolAcgBand(Object band);

  /// No description provided for @toolAcgZenith.
  ///
  /// In en, this message translates to:
  /// **'Zenith'**
  String get toolAcgZenith;

  /// No description provided for @toolAcgAngleExplainer.
  ///
  /// In en, this message translates to:
  /// **'{angle} Explainer'**
  String toolAcgAngleExplainer(Object angle);

  /// No description provided for @toolAcgFailedToComputeAstrocartographyLines.
  ///
  /// In en, this message translates to:
  /// **'Failed to compute astrocartography lines.'**
  String get toolAcgFailedToComputeAstrocartographyLines;

  /// No description provided for @toolAcgAstronomicalMechanics.
  ///
  /// In en, this message translates to:
  /// **'Astronomical Mechanics'**
  String get toolAcgAstronomicalMechanics;

  /// No description provided for @toolAcgAstrologicalInterpretation.
  ///
  /// In en, this message translates to:
  /// **'Astrological Interpretation'**
  String get toolAcgAstrologicalInterpretation;

  /// No description provided for @toolAcgFullLongFormEssaysAndRelocatedChartCaseStudi.
  ///
  /// In en, this message translates to:
  /// **'Full long-form essays and relocated chart case studies will link directly to this URI once the compiled PARABOLA Knowledgebase is bundled.'**
  String get toolAcgFullLongFormEssaysAndRelocatedChartCaseStudi;

  /// No description provided for @toolAcgChooseBodies.
  ///
  /// In en, this message translates to:
  /// **'Choose Bodies'**
  String get toolAcgChooseBodies;

  /// No description provided for @toolAcgBodiesOnTheMap.
  ///
  /// In en, this message translates to:
  /// **'Bodies on the map'**
  String get toolAcgBodiesOnTheMap;

  /// No description provided for @toolAcgCast3dGlobeToWideDisplay.
  ///
  /// In en, this message translates to:
  /// **'Cast 3D Globe to Wide Display'**
  String get toolAcgCast3dGlobeToWideDisplay;

  /// No description provided for @toolAcgExportAcgReport.
  ///
  /// In en, this message translates to:
  /// **'Export ACG Report'**
  String get toolAcgExportAcgReport;

  /// No description provided for @toolAcgRecomputeLinesParans.
  ///
  /// In en, this message translates to:
  /// **'Recompute Lines & Parans'**
  String get toolAcgRecomputeLinesParans;

  /// No description provided for @toolAcgInteractive3dSphericalGlobeHoverClickLinesOr.
  ///
  /// In en, this message translates to:
  /// **'Interactive 3D Spherical Globe • Hover & Click Lines or Parans'**
  String get toolAcgInteractive3dSphericalGlobeHoverClickLinesOr;

  /// No description provided for @toolAcg2dEquirectangularMapGlobalLatitudeBands.
  ///
  /// In en, this message translates to:
  /// **'2D Equirectangular Map • Global Latitude Bands'**
  String get toolAcg2dEquirectangularMapGlobalLatitudeBands;

  /// No description provided for @toolAcgMore.
  ///
  /// In en, this message translates to:
  /// **'More'**
  String get toolAcgMore;

  /// No description provided for @toolAcgOpenOrComputeANatalChartFirstToProjectPlanet.
  ///
  /// In en, this message translates to:
  /// **'Open or compute a natal chart first to project planetary lines, Parans, and zeniths onto the 3D globe.'**
  String get toolAcgOpenOrComputeANatalChartFirstToProjectPlanet;

  /// No description provided for @toolAcg3dGlobe.
  ///
  /// In en, this message translates to:
  /// **'3D GLOBE'**
  String get toolAcg3dGlobe;

  /// No description provided for @toolAcg2dMap.
  ///
  /// In en, this message translates to:
  /// **'2D MAP'**
  String get toolAcg2dMap;

  /// No description provided for @toolAcgAllPlanets.
  ///
  /// In en, this message translates to:
  /// **'All Planets'**
  String get toolAcgAllPlanets;

  /// No description provided for @toolAcgZoomInOrMouseWheelPinch.
  ///
  /// In en, this message translates to:
  /// **'Zoom In (or mouse wheel / pinch)'**
  String get toolAcgZoomInOrMouseWheelPinch;

  /// No description provided for @toolAcgZoomOut.
  ///
  /// In en, this message translates to:
  /// **'Zoom Out'**
  String get toolAcgZoomOut;

  /// No description provided for @toolAcgCenterGlobeOnBirthLocation.
  ///
  /// In en, this message translates to:
  /// **'Center Globe on Birth Location'**
  String get toolAcgCenterGlobeOnBirthLocation;

  /// No description provided for @toolAcgPauseAutoSpin.
  ///
  /// In en, this message translates to:
  /// **'Pause Auto-Spin'**
  String get toolAcgPauseAutoSpin;

  /// No description provided for @toolAcgAutoSpinEarthGlobe.
  ///
  /// In en, this message translates to:
  /// **'Auto-Spin Earth Globe'**
  String get toolAcgAutoSpinEarthGlobe;

  /// No description provided for @toolAcgClickToPin.
  ///
  /// In en, this message translates to:
  /// **'Click to pin'**
  String get toolAcgClickToPin;

  /// No description provided for @toolAcgCenterGlobe.
  ///
  /// In en, this message translates to:
  /// **'Center Globe'**
  String get toolAcgCenterGlobe;

  /// No description provided for @toolAcgFilterCitiesLinesOrLatitudeBands.
  ///
  /// In en, this message translates to:
  /// **'Filter cities, lines, or latitude bands...'**
  String get toolAcgFilterCitiesLinesOrLatitudeBands;

  /// No description provided for @toolAcgNoCityMarkersWithinOrbFilter.
  ///
  /// In en, this message translates to:
  /// **'No city markers within orb/filter.'**
  String get toolAcgNoCityMarkersWithinOrbFilter;

  /// No description provided for @toolAcgNoSphericalParansMatchFilter.
  ///
  /// In en, this message translates to:
  /// **'No spherical parans match filter.'**
  String get toolAcgNoSphericalParansMatchFilter;

  /// No description provided for @setBkExported.
  ///
  /// In en, this message translates to:
  /// **'Exported backup (BLAKE3 {hash}) to {dest}'**
  String setBkExported(String hash, String dest);

  /// No description provided for @setBkSnapshotSavedCancelled.
  ///
  /// In en, this message translates to:
  /// **'Local snapshot saved (BLAKE3 {hash}); external Save-As cancelled.'**
  String setBkSnapshotSavedCancelled(String hash);

  /// No description provided for @setBkSavedSnapshotAt.
  ///
  /// In en, this message translates to:
  /// **'Saved snapshot at {path}'**
  String setBkSavedSnapshotAt(String path);

  /// No description provided for @setBkCasesIncluded.
  ///
  /// In en, this message translates to:
  /// **'Cases included: {cases}'**
  String setBkCasesIncluded(String cases);

  /// No description provided for @setBkRestoring.
  ///
  /// In en, this message translates to:
  /// **'Restoring Vault data ({mode} mode)...'**
  String setBkRestoring(String mode);

  /// No description provided for @setBkRestored.
  ///
  /// In en, this message translates to:
  /// **'Restored {cases} cases, {charts} charts & {kb} custom KB entries ({mode} mode).'**
  String setBkRestored(String cases, String charts, String kb, String mode);

  /// No description provided for @setBkFetchingIcloud.
  ///
  /// In en, this message translates to:
  /// **'Fetching \"{name}\" from iCloud...'**
  String setBkFetchingIcloud(String name);

  /// No description provided for @setBkLinkedFolder.
  ///
  /// In en, this message translates to:
  /// **'Linked sync folder: {path}'**
  String setBkLinkedFolder(String path);

  /// No description provided for @setBkUploadedDrive.
  ///
  /// In en, this message translates to:
  /// **'Uploaded {name} to Google Drive ({hash}).'**
  String setBkUploadedDrive(String name, String hash);

  /// No description provided for @setBkVerifiedWord.
  ///
  /// In en, this message translates to:
  /// **'verified'**
  String get setBkVerifiedWord;

  /// No description provided for @setBkDownloadingDrive.
  ///
  /// In en, this message translates to:
  /// **'Downloading \"{name}\" from Google Drive...'**
  String setBkDownloadingDrive(String name);

  /// No description provided for @setBkPillCases.
  ///
  /// In en, this message translates to:
  /// **'{count} Cases'**
  String setBkPillCases(int count);

  /// No description provided for @setBkPillCharts.
  ///
  /// In en, this message translates to:
  /// **'{count} Charts'**
  String setBkPillCharts(int count);

  /// No description provided for @setBkPillNotes.
  ///
  /// In en, this message translates to:
  /// **'{count} Notes'**
  String setBkPillNotes(int count);

  /// No description provided for @setBkPillMedia.
  ///
  /// In en, this message translates to:
  /// **'{count} Media Files'**
  String setBkPillMedia(int count);

  /// No description provided for @setBkPillThemes.
  ///
  /// In en, this message translates to:
  /// **'{themes} Themes • {watches} Watches'**
  String setBkPillThemes(String themes, String watches);

  /// No description provided for @setBkPillKb.
  ///
  /// In en, this message translates to:
  /// **'{kb} Custom KB • {notes} KB Notes'**
  String setBkPillKb(String kb, String notes);

  /// No description provided for @setBkLastBackup.
  ///
  /// In en, this message translates to:
  /// **'Last backup: {time} ({provider})'**
  String setBkLastBackup(String time, String provider);

  /// No description provided for @setBkLocalSnapshots.
  ///
  /// In en, this message translates to:
  /// **'LOCAL SNAPSHOTS ({count})'**
  String setBkLocalSnapshots(int count);

  /// No description provided for @setBkDeleteSnapshotBody.
  ///
  /// In en, this message translates to:
  /// **'Permanently delete backup archive \"{name}\"?'**
  String setBkDeleteSnapshotBody(String name);

  /// No description provided for @setBkIcloudActive.
  ///
  /// In en, this message translates to:
  /// **'Private iCloud container active ({path}). Backups sync automatically across your signed-in iPhone, iPad, and Mac.'**
  String setBkIcloudActive(String path);

  /// No description provided for @setBkIcloudArchives.
  ///
  /// In en, this message translates to:
  /// **'ICLOUD ARCHIVES ({count})'**
  String setBkIcloudArchives(int count);

  /// No description provided for @setBkDeleteIcloudBody.
  ///
  /// In en, this message translates to:
  /// **'Permanently delete \"{name}\" from iCloud Drive?'**
  String setBkDeleteIcloudBody(String name);

  /// No description provided for @setBkLinkedFolderLabel.
  ///
  /// In en, this message translates to:
  /// **'Linked Folder: {path}'**
  String setBkLinkedFolderLabel(String path);

  /// No description provided for @setBkRemoteBackups.
  ///
  /// In en, this message translates to:
  /// **'REMOTE GOOGLE DRIVE BACKUPS ({count})'**
  String setBkRemoteBackups(int count);

  /// No description provided for @setBkDeleteRemoteBody.
  ///
  /// In en, this message translates to:
  /// **'Permanently delete \"{name}\" from Google Drive?'**
  String setBkDeleteRemoteBody(String name);

  /// No description provided for @setBkRestoredItem.
  ///
  /// In en, this message translates to:
  /// **'Restored \"{name}\" back into the Vault.'**
  String setBkRestoredItem(String name);

  /// No description provided for @setBkPurgeTitle.
  ///
  /// In en, this message translates to:
  /// **'Delete \"{name}\" Permanently?'**
  String setBkPurgeTitle(String name);

  /// No description provided for @setBkPurgeBody.
  ///
  /// In en, this message translates to:
  /// **'This removes \"{name}\" from the Recovery Bin permanently and cannot be undone.'**
  String setBkPurgeBody(String name);

  /// No description provided for @setBkEmptyBinBody.
  ///
  /// In en, this message translates to:
  /// **'Permanently erase all {count} item(s) currently stored in the Recovery Bin? This cannot be undone.'**
  String setBkEmptyBinBody(int count);

  /// No description provided for @setBkBinEmptied.
  ///
  /// In en, this message translates to:
  /// **'Emptied Recovery Bin ({count} item(s)).'**
  String setBkBinEmptied(int count);

  /// No description provided for @setBkCaseLabel.
  ///
  /// In en, this message translates to:
  /// **'Case: {title}'**
  String setBkCaseLabel(String title);

  /// No description provided for @setBkRecoveryBinCount.
  ///
  /// In en, this message translates to:
  /// **'Recovery Bin ({count})'**
  String setBkRecoveryBinCount(int count);

  /// No description provided for @setBkPlatformPlusPassphrase.
  ///
  /// In en, this message translates to:
  /// **'{platform} + Custom Passphrase'**
  String setBkPlatformPlusPassphrase(String platform);

  /// No description provided for @setBkModeAutoLockOff.
  ///
  /// In en, this message translates to:
  /// **'Mode: {mode} • Auto-lock: Off'**
  String setBkModeAutoLockOff(String mode);

  /// No description provided for @setBkModeAutoLock.
  ///
  /// In en, this message translates to:
  /// **'Mode: {mode} • Auto-lock: {minutes}m'**
  String setBkModeAutoLock(String mode, int minutes);

  /// No description provided for @setBkEncryptWithPlatform.
  ///
  /// In en, this message translates to:
  /// **'Encrypt the full Vault using {platform} and/or a custom passphrase, or encrypt individual cases, charts, notes, calculations, ZR pages, and media inside any workspace.'**
  String setBkEncryptWithPlatform(String platform);

  /// No description provided for @setBkEncryptedItems.
  ///
  /// In en, this message translates to:
  /// **'Selectively Encrypted Items ({count})'**
  String setBkEncryptedItems(int count);

  /// No description provided for @setBkUnlockedInSession.
  ///
  /// In en, this message translates to:
  /// **'Unlocked in session'**
  String get setBkUnlockedInSession;

  /// No description provided for @setBkLockedWord.
  ///
  /// In en, this message translates to:
  /// **'Locked'**
  String get setBkLockedWord;

  /// No description provided for @setBkPassphraseSetHint.
  ///
  /// In en, this message translates to:
  /// **'Passphrase set (hint: {hint})'**
  String setBkPassphraseSetHint(String hint);

  /// No description provided for @setBkPassphraseSetNoHint.
  ///
  /// In en, this message translates to:
  /// **'Passphrase set (no hint)'**
  String get setBkPassphraseSetNoHint;

  /// No description provided for @setBkSelectedSummary.
  ///
  /// In en, this message translates to:
  /// **'{cases} cases, {charts} charts, {notes} notes, {zr} ZR selected'**
  String setBkSelectedSummary(
    String cases,
    String charts,
    String notes,
    String zr,
  );

  /// No description provided for @setBkDisableFailed.
  ///
  /// In en, this message translates to:
  /// **'Could not disable encryption: {error}'**
  String setBkDisableFailed(String error);

  /// No description provided for @setBkUnlockItem.
  ///
  /// In en, this message translates to:
  /// **'Unlock {name}'**
  String setBkUnlockItem(String name);

  /// No description provided for @setBkAuthUnavailable.
  ///
  /// In en, this message translates to:
  /// **'Authentication unavailable or cancelled for {name}.'**
  String setBkAuthUnavailable(String name);

  /// No description provided for @setBkDecryptingItem.
  ///
  /// In en, this message translates to:
  /// **'Decrypting {name}...'**
  String setBkDecryptingItem(String name);

  /// No description provided for @setBkUnlockFailed.
  ///
  /// In en, this message translates to:
  /// **'Unlock failed: {error}'**
  String setBkUnlockFailed(String error);

  /// No description provided for @setBkVerifyFailed.
  ///
  /// In en, this message translates to:
  /// **'Backup verification failed: {error}'**
  String setBkVerifyFailed(String error);

  /// No description provided for @setBkRestoreFailed.
  ///
  /// In en, this message translates to:
  /// **'Restore failed: {error}'**
  String setBkRestoreFailed(String error);

  /// No description provided for @setBkIcloudDownloadFailed.
  ///
  /// In en, this message translates to:
  /// **'Could not download iCloud backup: {error}'**
  String setBkIcloudDownloadFailed(String error);

  /// No description provided for @setBkDriveDownloadFailed.
  ///
  /// In en, this message translates to:
  /// **'Google Drive download failed: {error}'**
  String setBkDriveDownloadFailed(String error);

  /// No description provided for @setBkEnableFailed.
  ///
  /// In en, this message translates to:
  /// **'Failed enabling Vault encryption: {error}'**
  String setBkEnableFailed(String error);

  /// No description provided for @setBkUpdateFailed.
  ///
  /// In en, this message translates to:
  /// **'Update failed: {error}'**
  String setBkUpdateFailed(String error);

  /// No description provided for @chartWheelAscAt9.
  ///
  /// In en, this message translates to:
  /// **'Ascendant at 9 o\'clock ({pos})'**
  String chartWheelAscAt9(String pos);

  /// No description provided for @chartWheelHouselessDial.
  ///
  /// In en, this message translates to:
  /// **'Houseless dial'**
  String get chartWheelHouselessDial;

  /// No description provided for @chartWheelMcNear12.
  ///
  /// In en, this message translates to:
  /// **', Midheaven near 12 o\'clock ({pos})'**
  String chartWheelMcNear12(String pos);

  /// No description provided for @chartWheelSemantic.
  ///
  /// In en, this message translates to:
  /// **'Astrological chart wheel with {count} celestial bodies. {angles}.'**
  String chartWheelSemantic(int count, String angles);

  /// No description provided for @chartWheelAxisAsc.
  ///
  /// In en, this message translates to:
  /// **'Ascendant (9 o\'clock left horizon)'**
  String get chartWheelAxisAsc;

  /// No description provided for @chartWheelAxisMc.
  ///
  /// In en, this message translates to:
  /// **'Midheaven (top meridian)'**
  String get chartWheelAxisMc;

  /// No description provided for @chartWheelAxisDsc.
  ///
  /// In en, this message translates to:
  /// **'Descendant (3 o\'clock right horizon)'**
  String get chartWheelAxisDsc;

  /// No description provided for @chartWheelAxisIc.
  ///
  /// In en, this message translates to:
  /// **'Imum Coeli (bottom meridian)'**
  String get chartWheelAxisIc;

  /// No description provided for @toolHdNoChart.
  ///
  /// In en, this message translates to:
  /// **'The core returned no Human Design chart.'**
  String get toolHdNoChart;

  /// No description provided for @toolHdTitle.
  ///
  /// In en, this message translates to:
  /// **'Human Design · {name}'**
  String toolHdTitle(Object name);

  /// No description provided for @toolHdType.
  ///
  /// In en, this message translates to:
  /// **'Type'**
  String get toolHdType;

  /// No description provided for @toolHdAuthority.
  ///
  /// In en, this message translates to:
  /// **'Authority'**
  String get toolHdAuthority;

  /// No description provided for @toolHdProfile.
  ///
  /// In en, this message translates to:
  /// **'Profile'**
  String get toolHdProfile;

  /// No description provided for @toolHdDefinition.
  ///
  /// In en, this message translates to:
  /// **'Definition'**
  String get toolHdDefinition;

  /// No description provided for @toolHdIncarnationCross.
  ///
  /// In en, this message translates to:
  /// **'Incarnation cross'**
  String get toolHdIncarnationCross;

  /// No description provided for @toolHdGates.
  ///
  /// In en, this message translates to:
  /// **'gates'**
  String get toolHdGates;

  /// No description provided for @toolHdGateLineSemantics.
  ///
  /// In en, this message translates to:
  /// **'gate {gate} line {line}'**
  String toolHdGateLineSemantics(Object gate, Object line);

  /// No description provided for @toolHdPersonalityBirth.
  ///
  /// In en, this message translates to:
  /// **'Personality (birth)'**
  String get toolHdPersonalityBirth;

  /// No description provided for @toolHdDesignSun88Earlier.
  ///
  /// In en, this message translates to:
  /// **'Design (Sun 88° earlier)'**
  String get toolHdDesignSun88Earlier;

  /// No description provided for @toolHdHumanDesignIsAModernSynthesisNotATraditional.
  ///
  /// In en, this message translates to:
  /// **'Human Design is a modern synthesis, not a traditional astrological technique.'**
  String get toolHdHumanDesignIsAModernSynthesisNotATraditional;

  /// No description provided for @toolHdAboutHumanDesign.
  ///
  /// In en, this message translates to:
  /// **'About Human Design'**
  String get toolHdAboutHumanDesign;

  /// No description provided for @toolStudioMake.
  ///
  /// In en, this message translates to:
  /// **'MAKE'**
  String get toolStudioMake;

  /// No description provided for @toolStudioShareDefaults.
  ///
  /// In en, this message translates to:
  /// **'SHARE DEFAULTS'**
  String get toolStudioShareDefaults;

  /// No description provided for @toolStudioCreateShare.
  ///
  /// In en, this message translates to:
  /// **'Create & Share'**
  String get toolStudioCreateShare;

  /// No description provided for @toolStudioStickerStudio.
  ///
  /// In en, this message translates to:
  /// **'Sticker Studio'**
  String get toolStudioStickerStudio;

  /// No description provided for @toolStudioRetrogradeAspectAndVibeStickersWithYourOwnWo.
  ///
  /// In en, this message translates to:
  /// **'Retrograde, aspect and vibe stickers with your own words, icon and colour'**
  String get toolStudioRetrogradeAspectAndVibeStickersWithYourOwnWo;

  /// No description provided for @toolStudioMotionStudio.
  ///
  /// In en, this message translates to:
  /// **'Motion Studio'**
  String get toolStudioMotionStudio;

  /// No description provided for @toolStudioScriptOrRecordChartVideosTooltipsPopUpOnTheP.
  ///
  /// In en, this message translates to:
  /// **'Script or record chart videos: tooltips pop up on the planets you pick'**
  String get toolStudioScriptOrRecordChartVideosTooltipsPopUpOnTheP;

  /// No description provided for @toolStudioCarouselStudio.
  ///
  /// In en, this message translates to:
  /// **'Carousel Studio'**
  String get toolStudioCarouselStudio;

  /// No description provided for @toolStudioTurnAChartIntoA916SlideCarouselToPost.
  ///
  /// In en, this message translates to:
  /// **'Turn a chart into a 9:16 slide carousel to post'**
  String get toolStudioTurnAChartIntoA916SlideCarouselToPost;

  /// No description provided for @toolStudioAudioStudio.
  ///
  /// In en, this message translates to:
  /// **'Audio Studio'**
  String get toolStudioAudioStudio;

  /// No description provided for @toolStudioCutFadeAndMixNarrationMusicBedsAndPlanetaryT.
  ///
  /// In en, this message translates to:
  /// **'Cut, fade and mix narration, music beds and planetary tones'**
  String get toolStudioCutFadeAndMixNarrationMusicBedsAndPlanetaryT;

  /// No description provided for @toolStudioWidgetsCards.
  ///
  /// In en, this message translates to:
  /// **'Widgets & Cards'**
  String get toolStudioWidgetsCards;

  /// No description provided for @toolStudioHomeScreenWidgetsAndPngCards.
  ///
  /// In en, this message translates to:
  /// **'Home-screen widgets and PNG cards'**
  String get toolStudioHomeScreenWidgetsAndPngCards;

  /// No description provided for @toolStudioEveryShareSheetStartsWithTheseYouCanStillCha.
  ///
  /// In en, this message translates to:
  /// **'Every share sheet starts with these. You can still change them each time.'**
  String get toolStudioEveryShareSheetStartsWithTheseYouCanStillCha;

  /// No description provided for @toolStudioShowTheChartCodeFirst.
  ///
  /// In en, this message translates to:
  /// **'Show the chart code first'**
  String get toolStudioShowTheChartCodeFirst;

  /// No description provided for @toolStudioAShortCodePeopleCanTypeBeforeTheQr.
  ///
  /// In en, this message translates to:
  /// **'A short code people can type, before the QR'**
  String get toolStudioAShortCodePeopleCanTypeBeforeTheQr;

  /// No description provided for @toolStudioIncludeNotes.
  ///
  /// In en, this message translates to:
  /// **'Include notes'**
  String get toolStudioIncludeNotes;

  /// No description provided for @toolStudioIncludeZodiacalReleasingPages.
  ///
  /// In en, this message translates to:
  /// **'Include Zodiacal Releasing pages'**
  String get toolStudioIncludeZodiacalReleasingPages;

  /// No description provided for @toolStudioDieCutStickers.
  ///
  /// In en, this message translates to:
  /// **'Die-cut stickers'**
  String get toolStudioDieCutStickers;

  /// No description provided for @toolStudioTransparentBackgroundWithAWhitePeelOffEdge.
  ///
  /// In en, this message translates to:
  /// **'Transparent background with a white peel-off edge'**
  String get toolStudioTransparentBackgroundWithAWhitePeelOffEdge;

  /// No description provided for @toolStudioQrStyle.
  ///
  /// In en, this message translates to:
  /// **'QR style'**
  String get toolStudioQrStyle;

  /// No description provided for @featLunSolarEclipse.
  ///
  /// In en, this message translates to:
  /// **'Solar Eclipse'**
  String get featLunSolarEclipse;

  /// No description provided for @featLunLunarEclipse.
  ///
  /// In en, this message translates to:
  /// **'Lunar Eclipse'**
  String get featLunLunarEclipse;

  /// No description provided for @featLunPrenatal.
  ///
  /// In en, this message translates to:
  /// **'Prenatal Syzygy'**
  String get featLunPrenatal;

  /// No description provided for @featLunCycleNew.
  ///
  /// In en, this message translates to:
  /// **'Cycle New Moon'**
  String get featLunCycleNew;

  /// No description provided for @featLunCycleFull.
  ///
  /// In en, this message translates to:
  /// **'Cycle Full Moon'**
  String get featLunCycleFull;

  /// No description provided for @featLunPrevEclipse.
  ///
  /// In en, this message translates to:
  /// **'Previous Eclipse'**
  String get featLunPrevEclipse;

  /// No description provided for @featLunPrevSameSign.
  ///
  /// In en, this message translates to:
  /// **'Previous Same-Sign'**
  String get featLunPrevSameSign;

  /// No description provided for @featLunNoChart.
  ///
  /// In en, this message translates to:
  /// **'No chart selected.'**
  String get featLunNoChart;

  /// No description provided for @featLunScanFailed.
  ///
  /// In en, this message translates to:
  /// **'Could not scan lunations.'**
  String get featLunScanFailed;

  /// No description provided for @featLunScanError.
  ///
  /// In en, this message translates to:
  /// **'Failed to scan lunations: {error}'**
  String featLunScanError(Object error);

  /// No description provided for @featLunTitle.
  ///
  /// In en, this message translates to:
  /// **'LUNATIONS & FORENSICS'**
  String get featLunTitle;

  /// No description provided for @featLunWindow.
  ///
  /// In en, this message translates to:
  /// **'WINDOW:'**
  String get featLunWindow;

  /// No description provided for @featLunDaysShort.
  ///
  /// In en, this message translates to:
  /// **'{n}d'**
  String featLunDaysShort(Object n);

  /// No description provided for @featLunTimeline.
  ///
  /// In en, this message translates to:
  /// **'TIMELINE (±{days} DAYS • {count} EVENTS · TAP TO OPEN CHART)'**
  String featLunTimeline(int days, int count);

  /// No description provided for @featLunNone.
  ///
  /// In en, this message translates to:
  /// **'No lunations found in range.'**
  String get featLunNone;

  /// No description provided for @featLunVoc.
  ///
  /// In en, this message translates to:
  /// **'MOON VOID OF COURSE'**
  String get featLunVoc;

  /// No description provided for @featLunInCourse.
  ///
  /// In en, this message translates to:
  /// **'MOON IN COURSE'**
  String get featLunInCourse;

  /// No description provided for @featLunLinks.
  ///
  /// In en, this message translates to:
  /// **'LUNATION CONTEXT LINKS'**
  String get featLunLinks;

  /// No description provided for @featLunOrbDays.
  ///
  /// In en, this message translates to:
  /// **'{n}d orb'**
  String featLunOrbDays(Object n);

  /// No description provided for @featLunNode.
  ///
  /// In en, this message translates to:
  /// **'Node {orb}°'**
  String featLunNode(Object orb);

  /// No description provided for @setPalCupertinoDarkName.
  ///
  /// In en, this message translates to:
  /// **'Cupertino Midnight'**
  String get setPalCupertinoDarkName;

  /// No description provided for @setPalCupertinoLightName.
  ///
  /// In en, this message translates to:
  /// **'Cupertino Daylight'**
  String get setPalCupertinoLightName;

  /// No description provided for @setPalColorblindOkabeItoName.
  ///
  /// In en, this message translates to:
  /// **'Okabe–Ito Colorblind Safe'**
  String get setPalColorblindOkabeItoName;

  /// No description provided for @setPalHighContrastAaaName.
  ///
  /// In en, this message translates to:
  /// **'WCAG AAA High Contrast'**
  String get setPalHighContrastAaaName;

  /// No description provided for @setPalObsidianClassicName.
  ///
  /// In en, this message translates to:
  /// **'Obsidian Classic'**
  String get setPalObsidianClassicName;

  /// No description provided for @setPalLiquidGlassName.
  ///
  /// In en, this message translates to:
  /// **'Liquid Glass'**
  String get setPalLiquidGlassName;

  /// No description provided for @setPalFrostedGlassName.
  ///
  /// In en, this message translates to:
  /// **'Frosted Glass'**
  String get setPalFrostedGlassName;

  /// No description provided for @setPalNeonHackerName.
  ///
  /// In en, this message translates to:
  /// **'Neon Terminal'**
  String get setPalNeonHackerName;

  /// No description provided for @setPalKawaiiBlossomName.
  ///
  /// In en, this message translates to:
  /// **'Kawaii Blossom'**
  String get setPalKawaiiBlossomName;

  /// No description provided for @setPalGentleVioletName.
  ///
  /// In en, this message translates to:
  /// **'Gentle Violet'**
  String get setPalGentleVioletName;

  /// No description provided for @setPalLilacHazeName.
  ///
  /// In en, this message translates to:
  /// **'Lilac Haze'**
  String get setPalLilacHazeName;

  /// No description provided for @setPalLilacNightName.
  ///
  /// In en, this message translates to:
  /// **'Lilac Night'**
  String get setPalLilacNightName;

  /// No description provided for @setPalSageGardenName.
  ///
  /// In en, this message translates to:
  /// **'Sage Garden'**
  String get setPalSageGardenName;

  /// No description provided for @setPalOceanDepthsName.
  ///
  /// In en, this message translates to:
  /// **'Ocean Depths'**
  String get setPalOceanDepthsName;

  /// No description provided for @setPalDesertDawnName.
  ///
  /// In en, this message translates to:
  /// **'Desert Dawn'**
  String get setPalDesertDawnName;

  /// No description provided for @setPalEmberNoirName.
  ///
  /// In en, this message translates to:
  /// **'Ember Noir'**
  String get setPalEmberNoirName;

  /// No description provided for @setPalCupertinoDarkSub.
  ///
  /// In en, this message translates to:
  /// **'Default Apple HIG dark surfaces, system blue & translucent chrome'**
  String get setPalCupertinoDarkSub;

  /// No description provided for @setPalCupertinoLightSub.
  ///
  /// In en, this message translates to:
  /// **'Apple HIG light grouped cards, crisp graphite typography & vibrancy'**
  String get setPalCupertinoLightSub;

  /// No description provided for @setPalColorblindOkabeItoSub.
  ///
  /// In en, this message translates to:
  /// **'Deuteranopia, protanopia & tritanopia safe palette + distinct aspect dash geometry'**
  String get setPalColorblindOkabeItoSub;

  /// No description provided for @setPalHighContrastAaaSub.
  ///
  /// In en, this message translates to:
  /// **'Maximum 21:1 text contrast, crisp borders & aspect geometry for low vision'**
  String get setPalHighContrastAaaSub;

  /// No description provided for @setPalObsidianClassicSub.
  ///
  /// In en, this message translates to:
  /// **'Original PARABOLA deep obsidian observatory aesthetic'**
  String get setPalObsidianClassicSub;

  /// No description provided for @setPalLiquidGlassSub.
  ///
  /// In en, this message translates to:
  /// **'Refractive specular glass panels, floating luminous chrome & deep prism backdrop'**
  String get setPalLiquidGlassSub;

  /// No description provided for @setPalFrostedGlassSub.
  ///
  /// In en, this message translates to:
  /// **'Heavy satin frosted acrylic panes, soft diffused blur & airy glacial surfaces'**
  String get setPalFrostedGlassSub;

  /// No description provided for @setPalNeonHackerSub.
  ///
  /// In en, this message translates to:
  /// **'Ultra-dark cyber console, glowing phosphor neon green & sharp terminal geometry'**
  String get setPalNeonHackerSub;

  /// No description provided for @setPalKawaiiBlossomSub.
  ///
  /// In en, this message translates to:
  /// **'Gentle Material 3 pink, rounded sakura cards, soft plum type & candy accents'**
  String get setPalKawaiiBlossomSub;

  /// No description provided for @setPalGentleVioletSub.
  ///
  /// In en, this message translates to:
  /// **'Soft lavender dusk, low-glare violet surfaces & warm moonlit accents'**
  String get setPalGentleVioletSub;

  /// No description provided for @setPalLilacHazeSub.
  ///
  /// In en, this message translates to:
  /// **'Soft lilac paper, deep plum ink & lavender light'**
  String get setPalLilacHazeSub;

  /// No description provided for @setPalLilacNightSub.
  ///
  /// In en, this message translates to:
  /// **'Aubergine dusk with pink-lilac starlight'**
  String get setPalLilacNightSub;

  /// No description provided for @setPalSageGardenSub.
  ///
  /// In en, this message translates to:
  /// **'Warm cream, muted sage & pressed-leaf greens'**
  String get setPalSageGardenSub;

  /// No description provided for @setPalOceanDepthsSub.
  ///
  /// In en, this message translates to:
  /// **'Midnight navy, bioluminescent teal & sea glass'**
  String get setPalOceanDepthsSub;

  /// No description provided for @setPalDesertDawnSub.
  ///
  /// In en, this message translates to:
  /// **'Sunlit sand, terracotta & apricot sky'**
  String get setPalDesertDawnSub;

  /// No description provided for @setPalEmberNoirSub.
  ///
  /// In en, this message translates to:
  /// **'Charcoal hearth, glowing embers & smoke'**
  String get setPalEmberNoirSub;

  /// No description provided for @setWpNone.
  ///
  /// In en, this message translates to:
  /// **'Clean Canvas'**
  String get setWpNone;

  /// No description provided for @setWpDeepSky.
  ///
  /// In en, this message translates to:
  /// **'Deep Sky'**
  String get setWpDeepSky;

  /// No description provided for @setWpGalacticCenter.
  ///
  /// In en, this message translates to:
  /// **'Galactic Core'**
  String get setWpGalacticCenter;

  /// No description provided for @setWpLunarEclipse.
  ///
  /// In en, this message translates to:
  /// **'Blood Moon'**
  String get setWpLunarEclipse;

  /// No description provided for @setWpSolarEclipse.
  ///
  /// In en, this message translates to:
  /// **'Solar Corona'**
  String get setWpSolarEclipse;

  /// No description provided for @setWpSaturn.
  ///
  /// In en, this message translates to:
  /// **'Saturn Rings'**
  String get setWpSaturn;

  /// No description provided for @setWpEarthOrbit.
  ///
  /// In en, this message translates to:
  /// **'Earth Orbit'**
  String get setWpEarthOrbit;

  /// No description provided for @setWpDesertJoshuaTree.
  ///
  /// In en, this message translates to:
  /// **'Desert Milky Way'**
  String get setWpDesertJoshuaTree;

  /// No description provided for @setWpCanyonGrandCanyon.
  ///
  /// In en, this message translates to:
  /// **'Canyon Rim'**
  String get setWpCanyonGrandCanyon;

  /// No description provided for @setWpStarTrailsArches.
  ///
  /// In en, this message translates to:
  /// **'Star Trails'**
  String get setWpStarTrailsArches;

  /// No description provided for @setWpLakeMcdonald.
  ///
  /// In en, this message translates to:
  /// **'Lake Night'**
  String get setWpLakeMcdonald;

  /// No description provided for @setWpPrairieGlacier.
  ///
  /// In en, this message translates to:
  /// **'Prairie Galaxy'**
  String get setWpPrairieGlacier;

  /// No description provided for @setWpMoonsetYellowstone.
  ///
  /// In en, this message translates to:
  /// **'Moonset'**
  String get setWpMoonsetYellowstone;

  /// No description provided for @setWpAuroraMoonGlacierBay.
  ///
  /// In en, this message translates to:
  /// **'Aurora & Moon'**
  String get setWpAuroraMoonGlacierBay;

  /// No description provided for @setWpAuroraBorealForest.
  ///
  /// In en, this message translates to:
  /// **'Boreal Aurora'**
  String get setWpAuroraBorealForest;

  /// No description provided for @setWpMidnightAurora.
  ///
  /// In en, this message translates to:
  /// **'Cupertino Twilight'**
  String get setWpMidnightAurora;

  /// No description provided for @setWpNoneSub.
  ///
  /// In en, this message translates to:
  /// **'Theme background'**
  String get setWpNoneSub;

  /// No description provided for @setWpSolarEclipseSub.
  ///
  /// In en, this message translates to:
  /// **'Totality corona'**
  String get setWpSolarEclipseSub;

  /// No description provided for @setWpMidnightAuroraSub.
  ///
  /// In en, this message translates to:
  /// **'Ambient gradient'**
  String get setWpMidnightAuroraSub;

  /// No description provided for @toolGuideTitle.
  ///
  /// In en, this message translates to:
  /// **'PARABOLA PowerGlove Guide'**
  String get toolGuideTitle;

  /// No description provided for @toolGuideNeedsDevOptions.
  ///
  /// In en, this message translates to:
  /// **'Enable Developer Options to access the PowerGlove Guide.'**
  String get toolGuideNeedsDevOptions;

  /// No description provided for @toolGuideSearchHint.
  ///
  /// In en, this message translates to:
  /// **'Search syntax, predicates, or recipes...'**
  String get toolGuideSearchHint;

  /// No description provided for @toolGuideOverview.
  ///
  /// In en, this message translates to:
  /// **'Language Overview ({count})'**
  String toolGuideOverview(Object count);

  /// No description provided for @toolGuideFunctions.
  ///
  /// In en, this message translates to:
  /// **'Built-In Predicates & Functions ({count})'**
  String toolGuideFunctions(Object count);

  /// No description provided for @toolGuideRecipes.
  ///
  /// In en, this message translates to:
  /// **'Ready-To-Run Recipes ({count})'**
  String toolGuideRecipes(Object count);

  /// No description provided for @toolGuideLoadInPowergloveStudio.
  ///
  /// In en, this message translates to:
  /// **'Load in PowerGlove Studio'**
  String get toolGuideLoadInPowergloveStudio;

  /// No description provided for @featYeActivityTitle.
  ///
  /// In en, this message translates to:
  /// **'{year} Activity Timeline'**
  String featYeActivityTitle(Object year);

  /// No description provided for @featYeObserverLocation.
  ///
  /// In en, this message translates to:
  /// **'Observer Location'**
  String get featYeObserverLocation;

  /// No description provided for @featYeLibUnavailable.
  ///
  /// In en, this message translates to:
  /// **'LaminarOne ephemeris library is unavailable in this environment.'**
  String get featYeLibUnavailable;

  /// No description provided for @featYeComputeFailed.
  ///
  /// In en, this message translates to:
  /// **'Failed to compute ephemeris breakdown for {year}.'**
  String featYeComputeFailed(Object year);

  /// No description provided for @featYeLoadError.
  ///
  /// In en, this message translates to:
  /// **'Error loading {year} ephemeris: {error}'**
  String featYeLoadError(Object year, Object error);

  /// No description provided for @featYeSelectYear.
  ///
  /// In en, this message translates to:
  /// **'Select Ephemeris Year'**
  String get featYeSelectYear;

  /// No description provided for @featYeYearLabel.
  ///
  /// In en, this message translates to:
  /// **'Year (YYYY)'**
  String get featYeYearLabel;

  /// No description provided for @featYeYearHint.
  ///
  /// In en, this message translates to:
  /// **'e.g. 1998 or 2026'**
  String get featYeYearHint;

  /// No description provided for @featYeLoadYear.
  ///
  /// In en, this message translates to:
  /// **'Load Year'**
  String get featYeLoadYear;

  /// No description provided for @featYeMonthProfile.
  ///
  /// In en, this message translates to:
  /// **'{month} {year} Profile'**
  String featYeMonthProfile(Object month, Object year);

  /// No description provided for @featYeAddedMonth.
  ///
  /// In en, this message translates to:
  /// **'Added {month} {year} profile to {caseTitle}.'**
  String featYeAddedMonth(Object month, Object year, Object caseTitle);

  /// No description provided for @featYeAddMonthFailed.
  ///
  /// In en, this message translates to:
  /// **'Could not add month profile to case.'**
  String get featYeAddMonthFailed;

  /// No description provided for @featYeObserverHorizon.
  ///
  /// In en, this message translates to:
  /// **'Observer Horizon'**
  String get featYeObserverHorizon;

  /// No description provided for @featYeTropical.
  ///
  /// In en, this message translates to:
  /// **'Tropical'**
  String get featYeTropical;

  /// No description provided for @featYeSidereal.
  ///
  /// In en, this message translates to:
  /// **'Sidereal'**
  String get featYeSidereal;

  /// No description provided for @featYeTitle.
  ///
  /// In en, this message translates to:
  /// **'{year} EPHEMERIS'**
  String featYeTitle(Object year);

  /// No description provided for @featYePrevYear.
  ///
  /// In en, this message translates to:
  /// **'Previous Year'**
  String get featYePrevYear;

  /// No description provided for @featYeNextYear.
  ///
  /// In en, this message translates to:
  /// **'Next Year'**
  String get featYeNextYear;

  /// No description provided for @featYeExport.
  ///
  /// In en, this message translates to:
  /// **'Export Year Ephemeris'**
  String get featYeExport;

  /// No description provided for @featYeExportTitle.
  ///
  /// In en, this message translates to:
  /// **'Year Ephemeris {year}'**
  String featYeExportTitle(Object year);

  /// No description provided for @featYeToSidereal.
  ///
  /// In en, this message translates to:
  /// **'Switch to Sidereal (Lahiri)'**
  String get featYeToSidereal;

  /// No description provided for @featYeToTropical.
  ///
  /// In en, this message translates to:
  /// **'Switch to Tropical'**
  String get featYeToTropical;

  /// No description provided for @featYeNoData.
  ///
  /// In en, this message translates to:
  /// **'No ephemeris data available.'**
  String get featYeNoData;

  /// No description provided for @featYeResidencies.
  ///
  /// In en, this message translates to:
  /// **'ANNUAL PLANETARY RESIDENCIES & RETROGRADES'**
  String get featYeResidencies;

  /// No description provided for @featYeMonthByMonth.
  ///
  /// In en, this message translates to:
  /// **'MONTH-BY-MONTH EPHEMERIS ({year})'**
  String featYeMonthByMonth(Object year);

  /// No description provided for @featYeNoMonthly.
  ///
  /// In en, this message translates to:
  /// **'No monthly breakdown records generated for this year.'**
  String get featYeNoMonthly;

  /// No description provided for @featYeActivityHeader.
  ///
  /// In en, this message translates to:
  /// **'YEAR ACTIVITY & SCRUBBABLE TIMELINE ({year})'**
  String featYeActivityHeader(Object year);

  /// No description provided for @featYeFallbackBadge.
  ///
  /// In en, this message translates to:
  /// **'MINIMAL-DATA FALLBACK • YEAR ONLY'**
  String get featYeFallbackBadge;

  /// No description provided for @featYeCounts.
  ///
  /// In en, this message translates to:
  /// **'{ingresses} ingresses • {stations} stations • {lunations} lunations • {aspects} aspects'**
  String featYeCounts(
    Object ingresses,
    Object stations,
    Object lunations,
    Object aspects,
  );

  /// No description provided for @featYeLastResort.
  ///
  /// In en, this message translates to:
  /// **'Last-resort annual ephemeris for charts with only a year (no month, day, or birth time). Scrub the activity curve below or inspect sign residencies and retrograde intervals across all 12 months.'**
  String get featYeLastResort;

  /// No description provided for @featYeGlobalProfile.
  ///
  /// In en, this message translates to:
  /// **'Global Geocentric Profile (No Specific Horizon)'**
  String get featYeGlobalProfile;

  /// No description provided for @featYeYearWheel.
  ///
  /// In en, this message translates to:
  /// **'YEAR CHART WHEEL'**
  String get featYeYearWheel;

  /// No description provided for @featYeSparseProfile.
  ///
  /// In en, this message translates to:
  /// **'{year} Sparse Profile'**
  String featYeSparseProfile(Object year);

  /// No description provided for @featYeOpenScrubbed.
  ///
  /// In en, this message translates to:
  /// **'OPEN SCRUBBED MOMENT'**
  String get featYeOpenScrubbed;

  /// No description provided for @featYeMomentChart.
  ///
  /// In en, this message translates to:
  /// **'{date} Chart'**
  String featYeMomentChart(Object date);

  /// No description provided for @featYePlanetarium.
  ///
  /// In en, this message translates to:
  /// **'PLANETARIUM'**
  String get featYePlanetarium;

  /// No description provided for @featYeSky.
  ///
  /// In en, this message translates to:
  /// **'{year} Sky'**
  String featYeSky(Object year);

  /// No description provided for @featYeSpan.
  ///
  /// In en, this message translates to:
  /// **'Span {min}°–{max}°'**
  String featYeSpan(Object min, Object max);

  /// No description provided for @featYeAllEvents.
  ///
  /// In en, this message translates to:
  /// **'All Events'**
  String get featYeAllEvents;

  /// No description provided for @featYeLunationsEclipses.
  ///
  /// In en, this message translates to:
  /// **'Lunations & Eclipses'**
  String get featYeLunationsEclipses;

  /// No description provided for @featYeOuterAspects.
  ///
  /// In en, this message translates to:
  /// **'Outer Aspects'**
  String get featYeOuterAspects;

  /// No description provided for @featYeAddMonthChart.
  ///
  /// In en, this message translates to:
  /// **'Add Month Chart'**
  String get featYeAddMonthChart;

  /// No description provided for @featYeHouseless.
  ///
  /// In en, this message translates to:
  /// **'Houseless'**
  String get featYeHouseless;

  /// No description provided for @featYeSparseWheel.
  ///
  /// In en, this message translates to:
  /// **'Sparse Wheel'**
  String get featYeSparseWheel;

  /// No description provided for @featYeNoMonthEvents.
  ///
  /// In en, this message translates to:
  /// **'No major filtered events in this month.'**
  String get featYeNoMonthEvents;

  /// No description provided for @featYeSky2.
  ///
  /// In en, this message translates to:
  /// **'Sky →'**
  String get featYeSky2;

  /// No description provided for @toolStickerColourCyan.
  ///
  /// In en, this message translates to:
  /// **'Cyan'**
  String get toolStickerColourCyan;

  /// No description provided for @toolStickerColourViolet.
  ///
  /// In en, this message translates to:
  /// **'Violet'**
  String get toolStickerColourViolet;

  /// No description provided for @toolStickerColourPink.
  ///
  /// In en, this message translates to:
  /// **'Pink'**
  String get toolStickerColourPink;

  /// No description provided for @toolStickerColourRose.
  ///
  /// In en, this message translates to:
  /// **'Rose'**
  String get toolStickerColourRose;

  /// No description provided for @toolStickerColourEmber.
  ///
  /// In en, this message translates to:
  /// **'Ember'**
  String get toolStickerColourEmber;

  /// No description provided for @toolStickerColourGold.
  ///
  /// In en, this message translates to:
  /// **'Gold'**
  String get toolStickerColourGold;

  /// No description provided for @toolStickerColourMint.
  ///
  /// In en, this message translates to:
  /// **'Mint'**
  String get toolStickerColourMint;

  /// No description provided for @toolStickerColourPeriwinkle.
  ///
  /// In en, this message translates to:
  /// **'Periwinkle'**
  String get toolStickerColourPeriwinkle;

  /// No description provided for @toolStickerShareOpened.
  ///
  /// In en, this message translates to:
  /// **'Opened the share sheet.'**
  String get toolStickerShareOpened;

  /// No description provided for @toolStickerShareFailed.
  ///
  /// In en, this message translates to:
  /// **'Couldn\'t open a share target.'**
  String get toolStickerShareFailed;

  /// No description provided for @toolStickerPackFull.
  ///
  /// In en, this message translates to:
  /// **'Your pack is full ({max}). Remove one first.'**
  String toolStickerPackFull(Object max);

  /// No description provided for @toolStickerAdded.
  ///
  /// In en, this message translates to:
  /// **'Added to your sticker pack.'**
  String get toolStickerAdded;

  /// No description provided for @toolStickerSavedPhoneSync.
  ///
  /// In en, this message translates to:
  /// **'Saved. The keyboard pack syncs on a phone.'**
  String get toolStickerSavedPhoneSync;

  /// No description provided for @toolStickerRemoved.
  ///
  /// In en, this message translates to:
  /// **'Removed from your sticker pack.'**
  String get toolStickerRemoved;

  /// No description provided for @toolStickerBigText.
  ///
  /// In en, this message translates to:
  /// **'Big text'**
  String get toolStickerBigText;

  /// No description provided for @toolStickerLeaveEmpty.
  ///
  /// In en, this message translates to:
  /// **'Leave empty for the original'**
  String get toolStickerLeaveEmpty;

  /// No description provided for @toolStickerAllowedChars.
  ///
  /// In en, this message translates to:
  /// **'Letters, numbers and basic punctuation'**
  String get toolStickerAllowedChars;

  /// No description provided for @toolStickerSmallText.
  ///
  /// In en, this message translates to:
  /// **'Small text'**
  String get toolStickerSmallText;

  /// No description provided for @toolStickerOriginal.
  ///
  /// In en, this message translates to:
  /// **'Original'**
  String get toolStickerOriginal;

  /// No description provided for @toolStickerMyPack.
  ///
  /// In en, this message translates to:
  /// **'MY PACK ({count})'**
  String toolStickerMyPack(Object count);

  /// No description provided for @toolStickerColourSemantics.
  ///
  /// In en, this message translates to:
  /// **'{name} colour'**
  String toolStickerColourSemantics(Object name);

  /// No description provided for @toolStickerStartFrom.
  ///
  /// In en, this message translates to:
  /// **'START FROM'**
  String get toolStickerStartFrom;

  /// No description provided for @toolStickerWords.
  ///
  /// In en, this message translates to:
  /// **'WORDS'**
  String get toolStickerWords;

  /// No description provided for @toolStickerIcon.
  ///
  /// In en, this message translates to:
  /// **'ICON'**
  String get toolStickerIcon;

  /// No description provided for @toolStickerColour.
  ///
  /// In en, this message translates to:
  /// **'COLOUR'**
  String get toolStickerColour;

  /// No description provided for @toolStickerStickerStudio.
  ///
  /// In en, this message translates to:
  /// **'Sticker Studio'**
  String get toolStickerStickerStudio;

  /// No description provided for @toolStickerStickersNeedTheParabolaCore.
  ///
  /// In en, this message translates to:
  /// **'Stickers need the PARABOLA core.'**
  String get toolStickerStickersNeedTheParabolaCore;

  /// No description provided for @toolStickerShare.
  ///
  /// In en, this message translates to:
  /// **'Share'**
  String get toolStickerShare;

  /// No description provided for @toolStickerAddToMyStickerPack.
  ///
  /// In en, this message translates to:
  /// **'Add to my sticker pack'**
  String get toolStickerAddToMyStickerPack;

  /// No description provided for @toolStickerStickersYouAddShowUpInYourKeyboardAndMessage.
  ///
  /// In en, this message translates to:
  /// **'Stickers you add show up in your keyboard and Messages sticker pack.'**
  String get toolStickerStickersYouAddShowUpInYourKeyboardAndMessage;

  /// No description provided for @toolStickerRemoveFromPack.
  ///
  /// In en, this message translates to:
  /// **'Remove from pack'**
  String get toolStickerRemoveFromPack;

  /// No description provided for @toolMediaComputeFailed.
  ///
  /// In en, this message translates to:
  /// **'Couldn\'t compute {name}\'s chart.'**
  String toolMediaComputeFailed(Object name);

  /// No description provided for @toolMediaSlidesReady.
  ///
  /// In en, this message translates to:
  /// **'{count} slides ready. Post caption copied.'**
  String toolMediaSlidesReady(Object count);

  /// No description provided for @toolMediaSlidesSaved.
  ///
  /// In en, this message translates to:
  /// **'Slides saved to {path}. Post caption copied.'**
  String toolMediaSlidesSaved(Object path);

  /// No description provided for @toolMediaExportFailed.
  ///
  /// In en, this message translates to:
  /// **'Export failed: {error}'**
  String toolMediaExportFailed(Object error);

  /// No description provided for @toolMediaWhoAbout.
  ///
  /// In en, this message translates to:
  /// **'Who is it about?'**
  String get toolMediaWhoAbout;

  /// No description provided for @toolMediaPickTwo.
  ///
  /// In en, this message translates to:
  /// **'Pick two people ({count}/2)'**
  String toolMediaPickTwo(Object count);

  /// No description provided for @toolMediaSaveChartFirst.
  ///
  /// In en, this message translates to:
  /// **'Save a birth chart first (yours, a friend\'s or a celebrity\'s), then come back.'**
  String get toolMediaSaveChartFirst;

  /// No description provided for @toolMediaMakeSlides.
  ///
  /// In en, this message translates to:
  /// **'Make slides'**
  String get toolMediaMakeSlides;

  /// No description provided for @toolMediaChooseTemplate.
  ///
  /// In en, this message translates to:
  /// **'Choose a template and who it\'s about'**
  String get toolMediaChooseTemplate;

  /// No description provided for @toolMediaYouBadge.
  ///
  /// In en, this message translates to:
  /// **'YOU'**
  String get toolMediaYouBadge;

  /// No description provided for @toolMediaCelebrityBadge.
  ///
  /// In en, this message translates to:
  /// **'CELEBRITY'**
  String get toolMediaCelebrityBadge;

  /// No description provided for @toolMediaSlideSemantics.
  ///
  /// In en, this message translates to:
  /// **'Slide {index} of {total}: {alt}'**
  String toolMediaSlideSemantics(Object index, Object total, Object alt);

  /// No description provided for @toolMediaShareSlides.
  ///
  /// In en, this message translates to:
  /// **'Share {count} slides'**
  String toolMediaShareSlides(Object count);

  /// No description provided for @toolMediaEditText.
  ///
  /// In en, this message translates to:
  /// **'Edit text'**
  String get toolMediaEditText;

  /// No description provided for @toolMediaShareYourSlides.
  ///
  /// In en, this message translates to:
  /// **'Share your slides'**
  String get toolMediaShareYourSlides;

  /// No description provided for @toolMediaMediaStudio.
  ///
  /// In en, this message translates to:
  /// **'Media Studio'**
  String get toolMediaMediaStudio;

  /// No description provided for @toolMediaWhatAreYouMaking.
  ///
  /// In en, this message translates to:
  /// **'What are you making?'**
  String get toolMediaWhatAreYouMaking;

  /// No description provided for @toolMediaShowBirthDateTimePlace.
  ///
  /// In en, this message translates to:
  /// **'Show birth date, time & place'**
  String get toolMediaShowBirthDateTimePlace;

  /// No description provided for @toolMediaOffByDefaultToProtectPrivacy.
  ///
  /// In en, this message translates to:
  /// **'Off by default to protect privacy'**
  String get toolMediaOffByDefaultToProtectPrivacy;

  /// No description provided for @toolMediaPublicForCelebrities.
  ///
  /// In en, this message translates to:
  /// **'Public for celebrities'**
  String get toolMediaPublicForCelebrities;

  /// No description provided for @toolMediaAddASmallParabolaTag.
  ///
  /// In en, this message translates to:
  /// **'Add a small PARABOLA tag'**
  String get toolMediaAddASmallParabolaTag;

  /// No description provided for @toolMediaMakingImages.
  ///
  /// In en, this message translates to:
  /// **'Making images…'**
  String get toolMediaMakingImages;

  /// No description provided for @toolMotionNoCore.
  ///
  /// In en, this message translates to:
  /// **'The PARABOLA core isn\'t available here, so scripts can\'t be compiled.'**
  String get toolMotionNoCore;

  /// No description provided for @toolMotionNoCompiler.
  ///
  /// In en, this message translates to:
  /// **'This build of the PARABOLA core has no motion script compiler yet.'**
  String get toolMotionNoCompiler;

  /// No description provided for @toolMotionScriptError.
  ///
  /// In en, this message translates to:
  /// **'Script error. {message}'**
  String toolMotionScriptError(Object message);

  /// No description provided for @toolMotionCompiled.
  ///
  /// In en, this message translates to:
  /// **'Compiled. {duration} long, {overlays} overlays{warnings, plural, =0{.} other{, {warnings} warnings.}}'**
  String toolMotionCompiled(Object duration, Object overlays, num warnings);

  /// No description provided for @toolMotionAddedTooltip.
  ///
  /// In en, this message translates to:
  /// **'Added {body} tooltip at {time}'**
  String toolMotionAddedTooltip(Object body, Object time);

  /// No description provided for @toolMotionAddedCaption.
  ///
  /// In en, this message translates to:
  /// **'Added caption at {time}'**
  String toolMotionAddedCaption(Object time);

  /// No description provided for @toolMotionRecordingAnnounce.
  ///
  /// In en, this message translates to:
  /// **'Recording. Tap planets on the preview to add tooltips.'**
  String get toolMotionRecordingAnnounce;

  /// No description provided for @toolMotionRecordingStopped.
  ///
  /// In en, this message translates to:
  /// **'Recording stopped.'**
  String get toolMotionRecordingStopped;

  /// No description provided for @toolMotionExportingAnnounce.
  ///
  /// In en, this message translates to:
  /// **'Exporting video. This can take a minute.'**
  String get toolMotionExportingAnnounce;

  /// No description provided for @toolMotionSavedTo.
  ///
  /// In en, this message translates to:
  /// **'Saved to {path}'**
  String toolMotionSavedTo(Object path);

  /// No description provided for @toolMotionExportFailed.
  ///
  /// In en, this message translates to:
  /// **'Export failed: {error}'**
  String toolMotionExportFailed(Object error);

  /// No description provided for @toolMotionReady.
  ///
  /// In en, this message translates to:
  /// **'Ready · {duration}'**
  String toolMotionReady(Object duration);

  /// No description provided for @toolMotionLine.
  ///
  /// In en, this message translates to:
  /// **'Line {line}'**
  String toolMotionLine(Object line);

  /// No description provided for @toolMotionGoToLine.
  ///
  /// In en, this message translates to:
  /// **'Go to line {line} in the script'**
  String toolMotionGoToLine(Object line);

  /// No description provided for @toolMotionPositionOf.
  ///
  /// In en, this message translates to:
  /// **'{position} of {duration}'**
  String toolMotionPositionOf(Object position, Object duration);

  /// No description provided for @toolMotionFieldSign.
  ///
  /// In en, this message translates to:
  /// **'Sign'**
  String get toolMotionFieldSign;

  /// No description provided for @toolMotionFieldDegree.
  ///
  /// In en, this message translates to:
  /// **'Degree'**
  String get toolMotionFieldDegree;

  /// No description provided for @toolMotionFieldHouse.
  ///
  /// In en, this message translates to:
  /// **'House'**
  String get toolMotionFieldHouse;

  /// No description provided for @toolMotionFieldRetrograde.
  ///
  /// In en, this message translates to:
  /// **'Retrograde'**
  String get toolMotionFieldRetrograde;

  /// No description provided for @toolMotionFieldSpeed.
  ///
  /// In en, this message translates to:
  /// **'Speed'**
  String get toolMotionFieldSpeed;

  /// No description provided for @toolMotionFieldAspect.
  ///
  /// In en, this message translates to:
  /// **'Aspect'**
  String get toolMotionFieldAspect;

  /// No description provided for @toolMotionFieldOrb.
  ///
  /// In en, this message translates to:
  /// **'Orb'**
  String get toolMotionFieldOrb;

  /// No description provided for @toolMotionScreenRecorderHint.
  ///
  /// In en, this message translates to:
  /// **'To save a video, start your phone\'s screen recorder, then tap Play clean.'**
  String get toolMotionScreenRecorderHint;

  /// No description provided for @toolMotionBackToStart.
  ///
  /// In en, this message translates to:
  /// **'Back to start'**
  String get toolMotionBackToStart;

  /// No description provided for @toolMotionTheCompilerReturnedNothing.
  ///
  /// In en, this message translates to:
  /// **'The compiler returned nothing.'**
  String get toolMotionTheCompilerReturnedNothing;

  /// No description provided for @toolMotionTheCompilerReturnedNoVideoSpec.
  ///
  /// In en, this message translates to:
  /// **'The compiler returned no video spec.'**
  String get toolMotionTheCompilerReturnedNoVideoSpec;

  /// No description provided for @toolMotionYourCaption.
  ///
  /// In en, this message translates to:
  /// **'Your caption'**
  String get toolMotionYourCaption;

  /// No description provided for @toolMotionMotionStudio.
  ///
  /// In en, this message translates to:
  /// **'Motion Studio'**
  String get toolMotionMotionStudio;

  /// No description provided for @toolMotionMotionScript.
  ///
  /// In en, this message translates to:
  /// **'Motion script'**
  String get toolMotionMotionScript;

  /// No description provided for @toolMotionCtrlEnterCompiles.
  ///
  /// In en, this message translates to:
  /// **'Ctrl+Enter compiles'**
  String get toolMotionCtrlEnterCompiles;

  /// No description provided for @toolMotionCompile.
  ///
  /// In en, this message translates to:
  /// **'Compile'**
  String get toolMotionCompile;

  /// No description provided for @toolMotionScriptCheatSheet.
  ///
  /// In en, this message translates to:
  /// **'Script cheat-sheet'**
  String get toolMotionScriptCheatSheet;

  /// No description provided for @toolMotionCompileTheScriptToPreviewIt.
  ///
  /// In en, this message translates to:
  /// **'Compile the script to preview it.'**
  String get toolMotionCompileTheScriptToPreviewIt;

  /// No description provided for @toolMotionPreviewRecordingPlanetsAreButtonsThatAddTool.
  ///
  /// In en, this message translates to:
  /// **'Preview, recording. Planets are buttons that add tooltips.'**
  String get toolMotionPreviewRecordingPlanetsAreButtonsThatAddTool;

  /// No description provided for @toolMotionVideoPreview.
  ///
  /// In en, this message translates to:
  /// **'Video preview'**
  String get toolMotionVideoPreview;

  /// No description provided for @toolMotionPause.
  ///
  /// In en, this message translates to:
  /// **'Pause'**
  String get toolMotionPause;

  /// No description provided for @toolMotionPlay.
  ///
  /// In en, this message translates to:
  /// **'Play'**
  String get toolMotionPlay;

  /// No description provided for @toolMotionLoopOn.
  ///
  /// In en, this message translates to:
  /// **'Loop on'**
  String get toolMotionLoopOn;

  /// No description provided for @toolMotionLoopOff.
  ///
  /// In en, this message translates to:
  /// **'Loop off'**
  String get toolMotionLoopOff;

  /// No description provided for @toolMotionStopRecording.
  ///
  /// In en, this message translates to:
  /// **'Stop recording'**
  String get toolMotionStopRecording;

  /// No description provided for @toolMotionRecord.
  ///
  /// In en, this message translates to:
  /// **'Record'**
  String get toolMotionRecord;

  /// No description provided for @toolMotionCaptionAtNow.
  ///
  /// In en, this message translates to:
  /// **'Caption at now'**
  String get toolMotionCaptionAtNow;

  /// No description provided for @toolMotionTapPlanetsOnThePreviewToAddTooltipsAtTheCurr.
  ///
  /// In en, this message translates to:
  /// **'Tap planets on the preview to add tooltips at the current time.'**
  String get toolMotionTapPlanetsOnThePreviewToAddTooltipsAtTheCurr;

  /// No description provided for @toolMotionRecordPlaysFromTheStartEachPlanetYouTapAddsA.
  ///
  /// In en, this message translates to:
  /// **'Record plays from the start; each planet you tap adds a 3-second tooltip.'**
  String get toolMotionRecordPlaysFromTheStartEachPlanetYouTapAddsA;

  /// No description provided for @toolMotionFactsRecordedTooltipsShow.
  ///
  /// In en, this message translates to:
  /// **'Facts recorded tooltips show'**
  String get toolMotionFactsRecordedTooltipsShow;

  /// No description provided for @toolMotionCustomTextOptional.
  ///
  /// In en, this message translates to:
  /// **'Custom text (optional)'**
  String get toolMotionCustomTextOptional;

  /// No description provided for @toolMotionUsedInsteadOfTheFactsAboveAndForCaptions.
  ///
  /// In en, this message translates to:
  /// **'Used instead of the facts above, and for captions'**
  String get toolMotionUsedInsteadOfTheFactsAboveAndForCaptions;

  /// No description provided for @toolMotionPlayClean.
  ///
  /// In en, this message translates to:
  /// **'Play clean'**
  String get toolMotionPlayClean;

  /// No description provided for @toolMotionExporting.
  ///
  /// In en, this message translates to:
  /// **'Exporting…'**
  String get toolMotionExporting;

  /// No description provided for @toolMotionExportVideo.
  ///
  /// In en, this message translates to:
  /// **'Export video'**
  String get toolMotionExportVideo;

  /// No description provided for @toolMotionCleanPlaybackStartsIn3TapAnywhereToExit.
  ///
  /// In en, this message translates to:
  /// **'Clean playback starts in 3. Tap anywhere to exit.'**
  String get toolMotionCleanPlaybackStartsIn3TapAnywhereToExit;

  /// No description provided for @toolMotionCleanPlaybackTapToExit.
  ///
  /// In en, this message translates to:
  /// **'Clean playback. Tap to exit.'**
  String get toolMotionCleanPlaybackTapToExit;

  /// No description provided for @toolConsoleSyntaxValid.
  ///
  /// In en, this message translates to:
  /// **'Syntax valid • Est. steps: {steps}'**
  String toolConsoleSyntaxValid(Object steps);

  /// No description provided for @toolConsoleDiagnostics.
  ///
  /// In en, this message translates to:
  /// **'{count, plural, other{{count} diagnostic(s)}} • Est. steps: {steps}'**
  String toolConsoleDiagnostics(num count, Object steps);

  /// No description provided for @toolConsoleFlightRecorder.
  ///
  /// In en, this message translates to:
  /// **'Flight Recorder ({count})'**
  String toolConsoleFlightRecorder(Object count);

  /// No description provided for @toolConsoleDeveloperConsole.
  ///
  /// In en, this message translates to:
  /// **'Developer Console'**
  String get toolConsoleDeveloperConsole;

  /// No description provided for @toolConsoleDeveloperOptionsRequired.
  ///
  /// In en, this message translates to:
  /// **'Developer Options Required'**
  String get toolConsoleDeveloperOptionsRequired;

  /// No description provided for @toolConsoleEnableDeveloperOptionsInThemesAccessibilityA.
  ///
  /// In en, this message translates to:
  /// **'Enable Developer Options in Themes & Accessibility -> Advanced to unlock Aphelion Intent Bus Debugging and PARABOLA PowerGlove Studio.'**
  String get toolConsoleEnableDeveloperOptionsInThemesAccessibilityA;

  /// No description provided for @toolConsoleAphelionDeveloperConsole.
  ///
  /// In en, this message translates to:
  /// **'Aphelion Developer Console'**
  String get toolConsoleAphelionDeveloperConsole;

  /// No description provided for @toolConsoleLanguageGuide.
  ///
  /// In en, this message translates to:
  /// **'Language Guide'**
  String get toolConsoleLanguageGuide;

  /// No description provided for @toolConsoleIntentBusDebug.
  ///
  /// In en, this message translates to:
  /// **'Intent Bus & Debug'**
  String get toolConsoleIntentBusDebug;

  /// No description provided for @toolConsoleConnectedApheliond.
  ///
  /// In en, this message translates to:
  /// **'Connected: apheliond'**
  String get toolConsoleConnectedApheliond;

  /// No description provided for @toolConsoleInProcessFfi.
  ///
  /// In en, this message translates to:
  /// **'In-Process FFI'**
  String get toolConsoleInProcessFfi;

  /// No description provided for @toolConsoleRefreshDiagnostics.
  ///
  /// In en, this message translates to:
  /// **'Refresh Diagnostics'**
  String get toolConsoleRefreshDiagnostics;

  /// No description provided for @toolConsoleAphelionIntentExpressionOrJsonCommand.
  ///
  /// In en, this message translates to:
  /// **'Aphelion Intent Expression or JSON Command'**
  String get toolConsoleAphelionIntentExpressionOrJsonCommand;

  /// No description provided for @toolConsoleExecuteIntent.
  ///
  /// In en, this message translates to:
  /// **'Execute Intent'**
  String get toolConsoleExecuteIntent;

  /// No description provided for @toolConsoleRuntimeMetrics.
  ///
  /// In en, this message translates to:
  /// **'Runtime Metrics'**
  String get toolConsoleRuntimeMetrics;

  /// No description provided for @toolConsoleClearRecorder.
  ///
  /// In en, this message translates to:
  /// **'Clear Recorder'**
  String get toolConsoleClearRecorder;

  /// No description provided for @toolConsoleLoadRecipeExample.
  ///
  /// In en, this message translates to:
  /// **'Load Recipe Example'**
  String get toolConsoleLoadRecipeExample;

  /// No description provided for @toolConsoleQuickSyntaxTokensMobileFriendly.
  ///
  /// In en, this message translates to:
  /// **'Quick Syntax Tokens (Mobile-Friendly)'**
  String get toolConsoleQuickSyntaxTokensMobileFriendly;

  /// No description provided for @toolConsoleTargetCasePcalcJson.
  ///
  /// In en, this message translates to:
  /// **'Target Case (.pcalc.json)'**
  String get toolConsoleTargetCasePcalcJson;

  /// No description provided for @toolConsoleCreateNewCaseAutomatically.
  ///
  /// In en, this message translates to:
  /// **'Create New Case Automatically'**
  String get toolConsoleCreateNewCaseAutomatically;

  /// No description provided for @toolConsoleTitleOpt.
  ///
  /// In en, this message translates to:
  /// **'Title (opt)'**
  String get toolConsoleTitleOpt;

  /// No description provided for @toolConsoleDryRunPreview.
  ///
  /// In en, this message translates to:
  /// **'Dry Run Preview'**
  String get toolConsoleDryRunPreview;

  /// No description provided for @toolConsoleCalculating.
  ///
  /// In en, this message translates to:
  /// **'Calculating...'**
  String get toolConsoleCalculating;

  /// No description provided for @toolConsoleRunOpenInCase.
  ///
  /// In en, this message translates to:
  /// **'Run & Open in Case'**
  String get toolConsoleRunOpenInCase;

  /// No description provided for @chartKarakaSentence.
  ///
  /// In en, this message translates to:
  /// **'{body} is the {karaka} ({code}): {meaning}'**
  String chartKarakaSentence(
    String body,
    String karaka,
    String code,
    String meaning,
  );

  /// No description provided for @setBkLanBlurb.
  ///
  /// In en, this message translates to:
  /// **'Pair any number of devices with PARABOLA installed — phones, tablets, desktops and servers — over local WebSocket for remote chart open and two-way Vault sync. Coming next: live collaboration and integrated content creation across paired devices.'**
  String get setBkLanBlurb;

  /// No description provided for @setApCustomDerived.
  ///
  /// In en, this message translates to:
  /// **'Custom theme derived from {name}'**
  String setApCustomDerived(String name);

  /// No description provided for @astroEventStation.
  ///
  /// In en, this message translates to:
  /// **'{body} stations {direction} at {degree}° {sign}'**
  String astroEventStation(
    String body,
    String direction,
    String degree,
    String sign,
  );

  /// No description provided for @astroEventIngress.
  ///
  /// In en, this message translates to:
  /// **'{body} enters {sign}'**
  String astroEventIngress(String body, String sign);

  /// No description provided for @astroEventIngressRx.
  ///
  /// In en, this message translates to:
  /// **'{body} enters {sign} (retrograde)'**
  String astroEventIngressRx(String body, String sign);

  /// No description provided for @astroEventNewMoon.
  ///
  /// In en, this message translates to:
  /// **'New Moon in {sign}'**
  String astroEventNewMoon(String sign);

  /// No description provided for @astroEventFullMoon.
  ///
  /// In en, this message translates to:
  /// **'Full Moon in {sign}'**
  String astroEventFullMoon(String sign);

  /// No description provided for @astroEventStationDirection.
  ///
  /// In en, this message translates to:
  /// **'{direction, select, retrograde{retrograde} other{direct}}'**
  String astroEventStationDirection(String direction);

  /// No description provided for @adsHidePlacement.
  ///
  /// In en, this message translates to:
  /// **'Hide this placement'**
  String get adsHidePlacement;

  /// No description provided for @adsHideForNow.
  ///
  /// In en, this message translates to:
  /// **'Hide for now'**
  String get adsHideForNow;

  /// No description provided for @adsTurnOffPlacements.
  ///
  /// In en, this message translates to:
  /// **'Turn off sponsor placements'**
  String get adsTurnOffPlacements;

  /// No description provided for @adsPlacementsTurnedOff.
  ///
  /// In en, this message translates to:
  /// **'Sponsor placements are off. You can turn them back on in Support PARABOLA.'**
  String get adsPlacementsTurnedOff;

  /// No description provided for @adsShowPlacementsTitle.
  ///
  /// In en, this message translates to:
  /// **'Show sponsor placements'**
  String get adsShowPlacementsTitle;

  /// No description provided for @adsShowPlacementsSubtitle.
  ///
  /// In en, this message translates to:
  /// **'Off unless you turn it on. When off, no ad network is contacted.'**
  String get adsShowPlacementsSubtitle;

  /// No description provided for @photoAdd.
  ///
  /// In en, this message translates to:
  /// **'Add photo'**
  String get photoAdd;

  /// No description provided for @photoChange.
  ///
  /// In en, this message translates to:
  /// **'Change photo'**
  String get photoChange;

  /// No description provided for @photoEditDescription.
  ///
  /// In en, this message translates to:
  /// **'Edit description'**
  String get photoEditDescription;

  /// No description provided for @photoRemove.
  ///
  /// In en, this message translates to:
  /// **'Remove photo'**
  String get photoRemove;

  /// No description provided for @photoOf.
  ///
  /// In en, this message translates to:
  /// **'Photo of {label}'**
  String photoOf(String label);

  /// No description provided for @photoLocked.
  ///
  /// In en, this message translates to:
  /// **'Photo locked'**
  String get photoLocked;

  /// No description provided for @photoOptionsFor.
  ///
  /// In en, this message translates to:
  /// **'Photo options for {label}'**
  String photoOptionsFor(String label);

  /// No description provided for @photoDescribeTitle.
  ///
  /// In en, this message translates to:
  /// **'Describe this photo'**
  String get photoDescribeTitle;

  /// No description provided for @photoDescribeLabel.
  ///
  /// In en, this message translates to:
  /// **'Description for screen readers'**
  String get photoDescribeLabel;

  /// No description provided for @photoDescribeHint.
  ///
  /// In en, this message translates to:
  /// **'What would someone see? For example: Ada smiling on a beach at sunset.'**
  String get photoDescribeHint;

  /// No description provided for @photoAddedFor.
  ///
  /// In en, this message translates to:
  /// **'Photo added for {label}'**
  String photoAddedFor(String label);

  /// No description provided for @photoDescriptionUpdated.
  ///
  /// In en, this message translates to:
  /// **'Photo description updated'**
  String get photoDescriptionUpdated;

  /// No description provided for @photoRemoved.
  ///
  /// In en, this message translates to:
  /// **'Photo removed'**
  String get photoRemoved;

  /// No description provided for @photoFailed.
  ///
  /// In en, this message translates to:
  /// **'Couldn\'t update the photo: {error}'**
  String photoFailed(String error);

  /// No description provided for @numerologyUnlockBlurb.
  ///
  /// In en, this message translates to:
  /// **'An optional lens adds Pythagorean and Indian number meanings: a Life Path, a birthday number and, if you type a name, a name number, on a small card in the chart view, plus articles on each number. Numerology is a symbolic practice, not a predictive one, and you will be asked to read a short note before it turns on.'**
  String get numerologyUnlockBlurb;

  /// No description provided for @numerologyUnlockTurnOn.
  ///
  /// In en, this message translates to:
  /// **'Turn on the Numerology lens'**
  String get numerologyUnlockTurnOn;

  /// No description provided for @numerologyUnlockTurnOff.
  ///
  /// In en, this message translates to:
  /// **'Turn off the Numerology lens'**
  String get numerologyUnlockTurnOff;

  /// No description provided for @numerologyUnlockOnMessage.
  ///
  /// In en, this message translates to:
  /// **'The Numerology lens is on.'**
  String get numerologyUnlockOnMessage;

  /// No description provided for @numerologyUnlockOffMessage.
  ///
  /// In en, this message translates to:
  /// **'The Numerology lens is off.'**
  String get numerologyUnlockOffMessage;

  /// No description provided for @numerologyDisclaimerTitle.
  ///
  /// In en, this message translates to:
  /// **'Before you turn on numerology'**
  String get numerologyDisclaimerTitle;

  /// No description provided for @numerologyDisclaimerBody.
  ///
  /// In en, this message translates to:
  /// **'Numbers are everywhere: dates, times, prices, number plates. If you look for patterns among them you will always find some. That is how attention works, not a sign that the numbers mean something.\n\nNumerology is a symbolic, cultural practice with a long history. It is not a science and it cannot predict anything.\n\nPlease don\'t make decisions about your health, money, relationships or safety from numbers alone.\n\nIf numbers start to feel like they are sending you messages, or you notice you keep checking them and find it hard to stop, step away from them for a while and talk to someone you trust or to a professional.'**
  String get numerologyDisclaimerBody;

  /// No description provided for @numerologyDisclaimerAccept.
  ///
  /// In en, this message translates to:
  /// **'I understand'**
  String get numerologyDisclaimerAccept;

  /// No description provided for @numerologyDisclaimerCancel.
  ///
  /// In en, this message translates to:
  /// **'Cancel'**
  String get numerologyDisclaimerCancel;

  /// No description provided for @numerologyDisclaimerClose.
  ///
  /// In en, this message translates to:
  /// **'Close'**
  String get numerologyDisclaimerClose;

  /// No description provided for @numerologyReminder.
  ///
  /// In en, this message translates to:
  /// **'Symbolic, not predictive. Don\'t decide anything from numbers alone.'**
  String get numerologyReminder;

  /// No description provided for @numerologyReminderOpen.
  ///
  /// In en, this message translates to:
  /// **'Read the full note'**
  String get numerologyReminderOpen;

  /// No description provided for @numerologyCardTitle.
  ///
  /// In en, this message translates to:
  /// **'Numerology'**
  String get numerologyCardTitle;

  /// No description provided for @numerologyCardBadge.
  ///
  /// In en, this message translates to:
  /// **'ADJACENT SYSTEM'**
  String get numerologyCardBadge;

  /// No description provided for @numerologyTraditionWestern.
  ///
  /// In en, this message translates to:
  /// **'Western'**
  String get numerologyTraditionWestern;

  /// No description provided for @numerologyTraditionHindu.
  ///
  /// In en, this message translates to:
  /// **'Hindu'**
  String get numerologyTraditionHindu;

  /// No description provided for @numerologyTraditionSemantic.
  ///
  /// In en, this message translates to:
  /// **'Numerology tradition'**
  String get numerologyTraditionSemantic;

  /// No description provided for @numerologyNameLabel.
  ///
  /// In en, this message translates to:
  /// **'Name (optional)'**
  String get numerologyNameLabel;

  /// No description provided for @numerologyNameHint.
  ///
  /// In en, this message translates to:
  /// **'Type a name to add a name number'**
  String get numerologyNameHint;

  /// No description provided for @numerologyCompute.
  ///
  /// In en, this message translates to:
  /// **'Compute'**
  String get numerologyCompute;

  /// No description provided for @numerologyRecompute.
  ///
  /// In en, this message translates to:
  /// **'Recompute'**
  String get numerologyRecompute;

  /// No description provided for @numerologySave.
  ///
  /// In en, this message translates to:
  /// **'Save to chart'**
  String get numerologySave;

  /// No description provided for @numerologyRemove.
  ///
  /// In en, this message translates to:
  /// **'Remove from chart'**
  String get numerologyRemove;

  /// No description provided for @numerologySavedMessage.
  ///
  /// In en, this message translates to:
  /// **'Numerology saved with this chart.'**
  String get numerologySavedMessage;

  /// No description provided for @numerologyRemovedMessage.
  ///
  /// In en, this message translates to:
  /// **'Numerology removed from this chart.'**
  String get numerologyRemovedMessage;

  /// No description provided for @numerologyStoredNote.
  ///
  /// In en, this message translates to:
  /// **'Saved with this chart.'**
  String get numerologyStoredNote;

  /// No description provided for @numerologyAdHocNote.
  ///
  /// In en, this message translates to:
  /// **'This chart is not in a case, so the numbers can\'t be saved with it.'**
  String get numerologyAdHocNote;

  /// No description provided for @numerologyLifePath.
  ///
  /// In en, this message translates to:
  /// **'Life Path'**
  String get numerologyLifePath;

  /// No description provided for @numerologyBirthday.
  ///
  /// In en, this message translates to:
  /// **'Birthday number'**
  String get numerologyBirthday;

  /// No description provided for @numerologyNameNumber.
  ///
  /// In en, this message translates to:
  /// **'Name number'**
  String get numerologyNameNumber;

  /// No description provided for @numerologyMulank.
  ///
  /// In en, this message translates to:
  /// **'Mulank (birth-day number)'**
  String get numerologyMulank;

  /// No description provided for @numerologyBhagyank.
  ///
  /// In en, this message translates to:
  /// **'Bhagyank (destiny number)'**
  String get numerologyBhagyank;

  /// No description provided for @numerologyRowSemantic.
  ///
  /// In en, this message translates to:
  /// **'{label} {number}: {meaning}'**
  String numerologyRowSemantic(String label, int number, String meaning);

  /// No description provided for @numerologyComputedAnnouncement.
  ///
  /// In en, this message translates to:
  /// **'{label} {number}.'**
  String numerologyComputedAnnouncement(String label, int number);

  /// No description provided for @numerologyNeedsExactDate.
  ///
  /// In en, this message translates to:
  /// **'Numerology needs a full birth date. This chart records only part of it, so no numbers are shown rather than a guess.'**
  String get numerologyNeedsExactDate;

  /// No description provided for @numerologyNameNoLetters.
  ///
  /// In en, this message translates to:
  /// **'That name has no letters from A to Z to count, so there is no name number for it.'**
  String get numerologyNameNoLetters;

  /// No description provided for @numerologyFailed.
  ///
  /// In en, this message translates to:
  /// **'Couldn\'t compute: {reason}'**
  String numerologyFailed(String reason);

  /// No description provided for @photoShareIncludeInFile.
  ///
  /// In en, this message translates to:
  /// **'Include photos in the file'**
  String get photoShareIncludeInFile;

  /// No description provided for @photoShareIncludeHint.
  ///
  /// In en, this message translates to:
  /// **'Photos travel in the shared file, AirDrop and Quick Share, not in the QR code.'**
  String get photoShareIncludeHint;

  /// No description provided for @adsOptInTitle.
  ///
  /// In en, this message translates to:
  /// **'Show sponsor placements?'**
  String get adsOptInTitle;

  /// No description provided for @adsOptInBody.
  ///
  /// In en, this message translates to:
  /// **'This copy of PARABOLA can show small sponsor placements. They stay off unless you turn them on, and you can change this at any time in Support PARABOLA. Every feature works the same either way.'**
  String get adsOptInBody;

  /// No description provided for @adsOptInMobileData.
  ///
  /// In en, this message translates to:
  /// **'If you say yes, ads come from Google AdMob. Google\'s consent form asks for your choice first where the law requires it, and AdMob may collect device identifiers and ad interactions. Nothing from your charts or vault is ever shared.'**
  String get adsOptInMobileData;

  /// No description provided for @adsOptInDesktopData.
  ///
  /// In en, this message translates to:
  /// **'If you say yes, ads come from Flutter Ads (Voyant Networks), which receives a random ID made only for this app, your platform, your device type and the app\'s name. No cross-app tracking, and nothing from your charts or vault is ever shared.'**
  String get adsOptInDesktopData;

  /// No description provided for @adsOptInHouseData.
  ///
  /// In en, this message translates to:
  /// **'On this platform the only placement is a card from the Department, which loads nothing from the internet.'**
  String get adsOptInHouseData;

  /// No description provided for @adsOptInNoData.
  ///
  /// In en, this message translates to:
  /// **'If you say no, no ad code runs and nothing is sent to any ad network.'**
  String get adsOptInNoData;

  /// No description provided for @adsOptInDecline.
  ///
  /// In en, this message translates to:
  /// **'Keep off'**
  String get adsOptInDecline;

  /// No description provided for @adsOptInAccept.
  ///
  /// In en, this message translates to:
  /// **'Turn on'**
  String get adsOptInAccept;

  /// No description provided for @adsOptInAccepted.
  ///
  /// In en, this message translates to:
  /// **'Sponsor placements are on. You can turn them off at any time in Support PARABOLA.'**
  String get adsOptInAccepted;

  /// No description provided for @adsWhyAdsTitle.
  ///
  /// In en, this message translates to:
  /// **'Why ads?'**
  String get adsWhyAdsTitle;

  /// No description provided for @adsWhyAdsSubtitle.
  ///
  /// In en, this message translates to:
  /// **'Opens deptoftheunseen.science'**
  String get adsWhyAdsSubtitle;

  /// No description provided for @calAddToCalendar.
  ///
  /// In en, this message translates to:
  /// **'Add to calendar'**
  String get calAddToCalendar;

  /// No description provided for @calTransitsMenu.
  ///
  /// In en, this message translates to:
  /// **'Transits to calendar'**
  String get calTransitsMenu;

  /// No description provided for @calTransitsTitle.
  ///
  /// In en, this message translates to:
  /// **'Transits to {name}'**
  String calTransitsTitle(String name);

  /// No description provided for @calTransitsSubtitle.
  ///
  /// In en, this message translates to:
  /// **'Every exact transit from the Sun to Pluto to this chart over twelve months. Choose one to add it to your calendar.'**
  String get calTransitsSubtitle;

  /// No description provided for @calFrom.
  ///
  /// In en, this message translates to:
  /// **'From {date}'**
  String calFrom(String date);

  /// No description provided for @calNoTransits.
  ///
  /// In en, this message translates to:
  /// **'No exact transits in these twelve months.'**
  String get calNoTransits;

  /// No description provided for @calLoadFailed.
  ///
  /// In en, this message translates to:
  /// **'Couldn\'t find transits: {reason}'**
  String calLoadFailed(String reason);

  /// No description provided for @calTransitLine.
  ///
  /// In en, this message translates to:
  /// **'{mover} {aspect} natal {natal}'**
  String calTransitLine(String mover, String aspect, String natal);

  /// No description provided for @calTransitDescription.
  ///
  /// In en, this message translates to:
  /// **'{transit} for {name}, exact at this time.'**
  String calTransitDescription(String transit, String name);

  /// No description provided for @calOpened.
  ///
  /// In en, this message translates to:
  /// **'Opened in your calendar. Save it there to keep it.'**
  String get calOpened;

  /// No description provided for @calNotOpened.
  ///
  /// In en, this message translates to:
  /// **'Couldn\'t open a calendar app.'**
  String get calNotOpened;

  /// No description provided for @calElectionPick.
  ///
  /// In en, this message translates to:
  /// **'Choose a window to add'**
  String get calElectionPick;

  /// No description provided for @calElectionScore.
  ///
  /// In en, this message translates to:
  /// **'Score {score} · grade {grade}'**
  String calElectionScore(String score, String grade);

  /// No description provided for @calElectionEventTitle.
  ///
  /// In en, this message translates to:
  /// **'Election: {category}'**
  String calElectionEventTitle(String category);

  /// No description provided for @calElectionDetails.
  ///
  /// In en, this message translates to:
  /// **'Day ruler {day} · hour ruler {hour} · Moon in {moon}, {phase}'**
  String calElectionDetails(String day, String hour, String moon, String phase);

  /// No description provided for @sourcesReadButton.
  ///
  /// In en, this message translates to:
  /// **'Read traditional sources'**
  String get sourcesReadButton;

  /// No description provided for @sourcesButtonSemantics.
  ///
  /// In en, this message translates to:
  /// **'Read traditional sources about {topic}: {passages} passages in {books} bundled books'**
  String sourcesButtonSemantics(String topic, int passages, int books);

  /// No description provided for @sourcesPickerTitle.
  ///
  /// In en, this message translates to:
  /// **'Read about {topic} in'**
  String sourcesPickerTitle(String topic);

  /// No description provided for @sourcesPassageCount.
  ///
  /// In en, this message translates to:
  /// **'{count, plural, =1{1 passage} other{{count} passages}}'**
  String sourcesPassageCount(int count);

  /// No description provided for @sourcesBookSemantics.
  ///
  /// In en, this message translates to:
  /// **'{title}, {author}: {count} passages about {topic}'**
  String sourcesBookSemantics(
    String title,
    String author,
    int count,
    String topic,
  );

  /// No description provided for @sourcesPassageOf.
  ///
  /// In en, this message translates to:
  /// **'Passage {index} of {total} about {topic}'**
  String sourcesPassageOf(int index, int total, String topic);

  /// No description provided for @sourcesPassageAnnounce.
  ///
  /// In en, this message translates to:
  /// **'Passage {index} of {total} about {topic}, {book}, {location}'**
  String sourcesPassageAnnounce(
    int index,
    int total,
    String topic,
    String book,
    String location,
  );

  /// No description provided for @sourcesPrevPassage.
  ///
  /// In en, this message translates to:
  /// **'Previous passage'**
  String get sourcesPrevPassage;

  /// No description provided for @sourcesNextPassage.
  ///
  /// In en, this message translates to:
  /// **'Next passage'**
  String get sourcesNextPassage;

  /// No description provided for @sourcesMoreInBook.
  ///
  /// In en, this message translates to:
  /// **'More about {topic} in this book'**
  String sourcesMoreInBook(String topic);

  /// No description provided for @sourcesRankedNote.
  ///
  /// In en, this message translates to:
  /// **'Ranked by how much each passage says about the topic; chapter headings that name it count most.'**
  String get sourcesRankedNote;

  /// No description provided for @sourcesOpenFailed.
  ///
  /// In en, this message translates to:
  /// **'Couldn\'t open {title}'**
  String sourcesOpenFailed(String title);

  /// No description provided for @shellSetConnectionsHeader.
  ///
  /// In en, this message translates to:
  /// **'CONNECTIONS & SHARING'**
  String get shellSetConnectionsHeader;

  /// No description provided for @connSheetTitle.
  ///
  /// In en, this message translates to:
  /// **'Connections & Sharing'**
  String get connSheetTitle;

  /// No description provided for @connToolsSub.
  ///
  /// In en, this message translates to:
  /// **'Share, cast and pair devices in one place'**
  String get connToolsSub;

  /// No description provided for @connShareTitle.
  ///
  /// In en, this message translates to:
  /// **'Share'**
  String get connShareTitle;

  /// No description provided for @connShareSub.
  ///
  /// In en, this message translates to:
  /// **'Share your profile from Home, or the chart or case you have open'**
  String get connShareSub;

  /// No description provided for @connCastSub.
  ///
  /// In en, this message translates to:
  /// **'Send the chart to a TV or wide display'**
  String get connCastSub;

  /// No description provided for @shellSetAutoReconnect.
  ///
  /// In en, this message translates to:
  /// **'Reconnect Paired Devices Automatically'**
  String get shellSetAutoReconnect;

  /// No description provided for @shellSetAutoReconnectSub.
  ///
  /// In en, this message translates to:
  /// **'Retry a silent authenticated connection when a paired device comes back online; no new pairing code'**
  String get shellSetAutoReconnectSub;

  /// No description provided for @connManagePeers.
  ///
  /// In en, this message translates to:
  /// **'Manage Paired Devices'**
  String get connManagePeers;

  /// No description provided for @connManagePeersSub.
  ///
  /// In en, this message translates to:
  /// **'See paired devices, permissions and sync addresses'**
  String get connManagePeersSub;

  /// No description provided for @connOpenSettings.
  ///
  /// In en, this message translates to:
  /// **'Connection Settings'**
  String get connOpenSettings;

  /// No description provided for @connOpenSettingsSub.
  ///
  /// In en, this message translates to:
  /// **'Choose which share, cast and pairing controls appear'**
  String get connOpenSettingsSub;

  /// No description provided for @connAllHidden.
  ///
  /// In en, this message translates to:
  /// **'Share, cast and LAN sync are all hidden. Turn one back on in Settings.'**
  String get connAllHidden;

  /// No description provided for @connPeersPaired.
  ///
  /// In en, this message translates to:
  /// **'{count, plural, =0{No paired devices} =1{1 paired device} other{{count} paired devices}}'**
  String connPeersPaired(int count);

  /// No description provided for @printAction.
  ///
  /// In en, this message translates to:
  /// **'Print'**
  String get printAction;

  /// No description provided for @printTitle.
  ///
  /// In en, this message translates to:
  /// **'Print preview'**
  String get printTitle;

  /// No description provided for @printNothingHere.
  ///
  /// In en, this message translates to:
  /// **'There is nothing to print on this screen yet.'**
  String get printNothingHere;

  /// No description provided for @printPreparing.
  ///
  /// In en, this message translates to:
  /// **'Preparing pages…'**
  String get printPreparing;

  /// No description provided for @printFailed.
  ///
  /// In en, this message translates to:
  /// **'Could not prepare the document: {error}'**
  String printFailed(String error);

  /// No description provided for @printFooter.
  ///
  /// In en, this message translates to:
  /// **'PARABOLA · {date} · Page {page} of {pages}'**
  String printFooter(String date, int page, int pages);

  /// No description provided for @printPageOf.
  ///
  /// In en, this message translates to:
  /// **'Page {page} of {pages}'**
  String printPageOf(int page, int pages);

  /// No description provided for @printPreparingPages.
  ///
  /// In en, this message translates to:
  /// **'Preparing page {done} of {total}'**
  String printPreparingPages(int done, int total);

  /// No description provided for @printOpenedInViewer.
  ///
  /// In en, this message translates to:
  /// **'Opened in your PDF viewer. Print from there.'**
  String get printOpenedInViewer;

  /// No description provided for @printUnavailable.
  ///
  /// In en, this message translates to:
  /// **'This device has no way to print. Save the PDF instead.'**
  String get printUnavailable;

  /// No description provided for @printSaved.
  ///
  /// In en, this message translates to:
  /// **'Saved to {path}'**
  String printSaved(String path);

  /// No description provided for @printSavePdf.
  ///
  /// In en, this message translates to:
  /// **'Save as PDF'**
  String get printSavePdf;

  /// No description provided for @printPaper.
  ///
  /// In en, this message translates to:
  /// **'Paper'**
  String get printPaper;

  /// No description provided for @printPortrait.
  ///
  /// In en, this message translates to:
  /// **'Portrait'**
  String get printPortrait;

  /// No description provided for @printLandscape.
  ///
  /// In en, this message translates to:
  /// **'Landscape'**
  String get printLandscape;

  /// No description provided for @printBlackAndWhite.
  ///
  /// In en, this message translates to:
  /// **'Black and white'**
  String get printBlackAndWhite;

  /// No description provided for @printInclude.
  ///
  /// In en, this message translates to:
  /// **'Include'**
  String get printInclude;

  /// No description provided for @printNothingIncluded.
  ///
  /// In en, this message translates to:
  /// **'Choose at least one part to print.'**
  String get printNothingIncluded;

  /// No description provided for @printScreenPicture.
  ///
  /// In en, this message translates to:
  /// **'Picture of the screen'**
  String get printScreenPicture;

  /// No description provided for @printSecChart.
  ///
  /// In en, this message translates to:
  /// **'Chart'**
  String get printSecChart;

  /// No description provided for @printSecBirth.
  ///
  /// In en, this message translates to:
  /// **'Birth data'**
  String get printSecBirth;

  /// No description provided for @printSecPositions.
  ///
  /// In en, this message translates to:
  /// **'Positions'**
  String get printSecPositions;

  /// No description provided for @printSecMap.
  ///
  /// In en, this message translates to:
  /// **'Map'**
  String get printSecMap;

  /// No description provided for @printSecFamily.
  ///
  /// In en, this message translates to:
  /// **'Family tree'**
  String get printSecFamily;

  /// No description provided for @printSecPeople.
  ///
  /// In en, this message translates to:
  /// **'People'**
  String get printSecPeople;

  /// No description provided for @printMajorPeriods.
  ///
  /// In en, this message translates to:
  /// **'Major periods'**
  String get printMajorPeriods;

  /// No description provided for @printSubPeriods.
  ///
  /// In en, this message translates to:
  /// **'Sub-periods'**
  String get printSubPeriods;

  /// No description provided for @printResults.
  ///
  /// In en, this message translates to:
  /// **'Results'**
  String get printResults;

  /// No description provided for @printScript.
  ///
  /// In en, this message translates to:
  /// **'Script'**
  String get printScript;

  /// No description provided for @printCalculation.
  ///
  /// In en, this message translates to:
  /// **'Calculation'**
  String get printCalculation;

  /// No description provided for @printRun.
  ///
  /// In en, this message translates to:
  /// **'Calculated'**
  String get printRun;

  /// No description provided for @printHits.
  ///
  /// In en, this message translates to:
  /// **'Hits'**
  String get printHits;

  /// No description provided for @printDate.
  ///
  /// In en, this message translates to:
  /// **'Date'**
  String get printDate;

  /// No description provided for @printTime.
  ///
  /// In en, this message translates to:
  /// **'Time'**
  String get printTime;

  /// No description provided for @printPlace.
  ///
  /// In en, this message translates to:
  /// **'Place'**
  String get printPlace;

  /// No description provided for @printCoordinates.
  ///
  /// In en, this message translates to:
  /// **'Coordinates'**
  String get printCoordinates;

  /// No description provided for @printUniversalTime.
  ///
  /// In en, this message translates to:
  /// **'Universal time'**
  String get printUniversalTime;

  /// No description provided for @printHouseSystem.
  ///
  /// In en, this message translates to:
  /// **'House system'**
  String get printHouseSystem;

  /// No description provided for @printSystem.
  ///
  /// In en, this message translates to:
  /// **'System'**
  String get printSystem;

  /// No description provided for @printZodiac.
  ///
  /// In en, this message translates to:
  /// **'Zodiac'**
  String get printZodiac;

  /// No description provided for @printAyanamsa.
  ///
  /// In en, this message translates to:
  /// **'Ayanamsa'**
  String get printAyanamsa;

  /// No description provided for @printNakshatra.
  ///
  /// In en, this message translates to:
  /// **'Nakshatra'**
  String get printNakshatra;

  /// No description provided for @printNakshatraLord.
  ///
  /// In en, this message translates to:
  /// **'Nakshatra lord'**
  String get printNakshatraLord;

  /// No description provided for @printBirthBalance.
  ///
  /// In en, this message translates to:
  /// **'Balance at birth'**
  String get printBirthBalance;

  /// No description provided for @printNow.
  ///
  /// In en, this message translates to:
  /// **'now'**
  String get printNow;

  /// No description provided for @printColPosition.
  ///
  /// In en, this message translates to:
  /// **'Position'**
  String get printColPosition;

  /// No description provided for @printColMotion.
  ///
  /// In en, this message translates to:
  /// **'Motion'**
  String get printColMotion;

  /// No description provided for @printColDeclination.
  ///
  /// In en, this message translates to:
  /// **'Declination'**
  String get printColDeclination;

  /// No description provided for @printColCusp.
  ///
  /// In en, this message translates to:
  /// **'Cusp'**
  String get printColCusp;

  /// No description provided for @printColFormula.
  ///
  /// In en, this message translates to:
  /// **'Formula'**
  String get printColFormula;

  /// No description provided for @printColLevel.
  ///
  /// In en, this message translates to:
  /// **'Level'**
  String get printColLevel;

  /// No description provided for @printColNotes.
  ///
  /// In en, this message translates to:
  /// **'Notes'**
  String get printColNotes;

  /// No description provided for @printColPeriod.
  ///
  /// In en, this message translates to:
  /// **'Period'**
  String get printColPeriod;

  /// No description provided for @printColYears.
  ///
  /// In en, this message translates to:
  /// **'Years'**
  String get printColYears;

  /// No description provided for @printColAngle.
  ///
  /// In en, this message translates to:
  /// **'Angle'**
  String get printColAngle;

  /// No description provided for @printColCountry.
  ///
  /// In en, this message translates to:
  /// **'Country'**
  String get printColCountry;

  /// No description provided for @printColDistance.
  ///
  /// In en, this message translates to:
  /// **'Distance'**
  String get printColDistance;

  /// No description provided for @printColLatitude.
  ///
  /// In en, this message translates to:
  /// **'Latitude'**
  String get printColLatitude;

  /// No description provided for @printColNear.
  ///
  /// In en, this message translates to:
  /// **'Near'**
  String get printColNear;

  /// No description provided for @printColDetails.
  ///
  /// In en, this message translates to:
  /// **'Details'**
  String get printColDetails;

  /// No description provided for @printDegPerDay.
  ///
  /// In en, this message translates to:
  /// **'{speed}°/day'**
  String printDegPerDay(String speed);

  /// No description provided for @printKm.
  ///
  /// In en, this message translates to:
  /// **'{km} km'**
  String printKm(String km);

  /// No description provided for @printOutOfBounds.
  ///
  /// In en, this message translates to:
  /// **'out of bounds'**
  String get printOutOfBounds;

  /// No description provided for @printZrPeak.
  ///
  /// In en, this message translates to:
  /// **'peak'**
  String get printZrPeak;

  /// No description provided for @printZrPrePeak.
  ///
  /// In en, this message translates to:
  /// **'before the peak'**
  String get printZrPrePeak;

  /// No description provided for @printZrPostPeak.
  ///
  /// In en, this message translates to:
  /// **'after the peak'**
  String get printZrPostPeak;

  /// No description provided for @printZrForeshadowing.
  ///
  /// In en, this message translates to:
  /// **'foreshadowing'**
  String get printZrForeshadowing;

  /// No description provided for @printZrLoosing.
  ///
  /// In en, this message translates to:
  /// **'loosing of the bond'**
  String get printZrLoosing;

  /// No description provided for @printWheelLabel.
  ///
  /// In en, this message translates to:
  /// **'Chart wheel'**
  String get printWheelLabel;

  /// No description provided for @printBiwheelCaption.
  ///
  /// In en, this message translates to:
  /// **'Inner wheel: natal. Outer wheel: {outer}.'**
  String printBiwheelCaption(String outer);

  /// No description provided for @printPhotoOf.
  ///
  /// In en, this message translates to:
  /// **'Photo of {name}'**
  String printPhotoOf(String name);

  /// No description provided for @printLocked.
  ///
  /// In en, this message translates to:
  /// **'Locked. Unlock the vault to print this.'**
  String get printLocked;

  /// No description provided for @printAcgMapLabel.
  ///
  /// In en, this message translates to:
  /// **'World map with planetary lines'**
  String get printAcgMapLabel;

  /// No description provided for @printAcgLegend.
  ///
  /// In en, this message translates to:
  /// **'Solid lines: Midheaven and Ascendant. Dashed lines: Imum Coeli and Descendant. Small circles mark where each planet was overhead. The double ring marks the birthplace.'**
  String get printAcgLegend;

  /// No description provided for @printAcgPerPlanet.
  ///
  /// In en, this message translates to:
  /// **'One map per planet'**
  String get printAcgPerPlanet;

  /// No description provided for @printAcgCities.
  ///
  /// In en, this message translates to:
  /// **'Cities near the lines'**
  String get printAcgCities;

  /// No description provided for @printAcgParans.
  ///
  /// In en, this message translates to:
  /// **'Parans'**
  String get printAcgParans;

  /// No description provided for @printFamilyTitle.
  ///
  /// In en, this message translates to:
  /// **'{name} — family tree'**
  String printFamilyTitle(String name);

  /// No description provided for @printFamilyLabel.
  ///
  /// In en, this message translates to:
  /// **'Family tree of {count} people'**
  String printFamilyLabel(int count);

  /// No description provided for @printFamilyLegend.
  ///
  /// In en, this message translates to:
  /// **'Lines down: parent to child. Double lines: partners. Dashed lines: siblings.'**
  String get printFamilyLegend;

  /// No description provided for @printParents.
  ///
  /// In en, this message translates to:
  /// **'Parents'**
  String get printParents;

  /// No description provided for @printPartners.
  ///
  /// In en, this message translates to:
  /// **'Partners'**
  String get printPartners;

  /// No description provided for @printChildren.
  ///
  /// In en, this message translates to:
  /// **'Children'**
  String get printChildren;

  /// No description provided for @progTitle.
  ///
  /// In en, this message translates to:
  /// **'Progressions & solar arc'**
  String get progTitle;

  /// No description provided for @progSubtitle.
  ///
  /// In en, this message translates to:
  /// **'Where the chart has moved to, next to where it began'**
  String get progSubtitle;

  /// No description provided for @progSecondary.
  ///
  /// In en, this message translates to:
  /// **'Secondary'**
  String get progSecondary;

  /// No description provided for @progSolarArc.
  ///
  /// In en, this message translates to:
  /// **'Solar arc'**
  String get progSolarArc;

  /// No description provided for @progTertiary.
  ///
  /// In en, this message translates to:
  /// **'Tertiary'**
  String get progTertiary;

  /// No description provided for @progMinor.
  ///
  /// In en, this message translates to:
  /// **'Minor'**
  String get progMinor;

  /// No description provided for @progSecondaryFull.
  ///
  /// In en, this message translates to:
  /// **'Secondary progressions'**
  String get progSecondaryFull;

  /// No description provided for @progSolarArcFull.
  ///
  /// In en, this message translates to:
  /// **'Solar arc directions'**
  String get progSolarArcFull;

  /// No description provided for @progTertiaryFull.
  ///
  /// In en, this message translates to:
  /// **'Tertiary progressions'**
  String get progTertiaryFull;

  /// No description provided for @progMinorFull.
  ///
  /// In en, this message translates to:
  /// **'Minor progressions'**
  String get progMinorFull;

  /// No description provided for @progSecondaryHelp.
  ///
  /// In en, this message translates to:
  /// **'One day after birth stands for one year of life.'**
  String get progSecondaryHelp;

  /// No description provided for @progSolarArcHelp.
  ///
  /// In en, this message translates to:
  /// **'Every point moves by the distance the progressed Sun has travelled, about one degree a year.'**
  String get progSolarArcHelp;

  /// No description provided for @progTertiaryHelp.
  ///
  /// In en, this message translates to:
  /// **'One day after birth stands for one lunar month of life.'**
  String get progTertiaryHelp;

  /// No description provided for @progMinorHelp.
  ///
  /// In en, this message translates to:
  /// **'One lunar month after birth stands for one year of life.'**
  String get progMinorHelp;

  /// No description provided for @progDate.
  ///
  /// In en, this message translates to:
  /// **'Date'**
  String get progDate;

  /// No description provided for @progAgeValue.
  ///
  /// In en, this message translates to:
  /// **'Age {age}'**
  String progAgeValue(String age);

  /// No description provided for @progArc.
  ///
  /// In en, this message translates to:
  /// **'Arc'**
  String get progArc;

  /// No description provided for @progProgressedDay.
  ///
  /// In en, this message translates to:
  /// **'Progressed moment'**
  String get progProgressedDay;

  /// No description provided for @progAYearBack.
  ///
  /// In en, this message translates to:
  /// **'One year back'**
  String get progAYearBack;

  /// No description provided for @progAYearOn.
  ///
  /// In en, this message translates to:
  /// **'One year on'**
  String get progAYearOn;

  /// No description provided for @progAMonthBack.
  ///
  /// In en, this message translates to:
  /// **'One month back'**
  String get progAMonthBack;

  /// No description provided for @progAMonthOn.
  ///
  /// In en, this message translates to:
  /// **'One month on'**
  String get progAMonthOn;

  /// No description provided for @progToday.
  ///
  /// In en, this message translates to:
  /// **'Today'**
  String get progToday;

  /// No description provided for @progPickDate.
  ///
  /// In en, this message translates to:
  /// **'Choose a date'**
  String get progPickDate;

  /// No description provided for @progContacts.
  ///
  /// In en, this message translates to:
  /// **'Contacts to the natal chart'**
  String get progContacts;

  /// No description provided for @progNoContacts.
  ///
  /// In en, this message translates to:
  /// **'No exact contacts within one degree on this date.'**
  String get progNoContacts;

  /// No description provided for @progNatalHouse.
  ///
  /// In en, this message translates to:
  /// **'Natal house'**
  String get progNatalHouse;

  /// No description provided for @progLunations.
  ///
  /// In en, this message translates to:
  /// **'Progressed new and full moons'**
  String get progLunations;

  /// No description provided for @progNewMoon.
  ///
  /// In en, this message translates to:
  /// **'Progressed new moon'**
  String get progNewMoon;

  /// No description provided for @progFullMoon.
  ///
  /// In en, this message translates to:
  /// **'Progressed full moon'**
  String get progFullMoon;

  /// No description provided for @progOpenInChart.
  ///
  /// In en, this message translates to:
  /// **'Open in the full chart view'**
  String get progOpenInChart;

  /// No description provided for @progRelated.
  ///
  /// In en, this message translates to:
  /// **'More timing techniques'**
  String get progRelated;

  /// No description provided for @progTransits.
  ///
  /// In en, this message translates to:
  /// **'Transits timeline'**
  String get progTransits;

  /// No description provided for @progProfections.
  ///
  /// In en, this message translates to:
  /// **'Profections'**
  String get progProfections;

  /// No description provided for @progPrimary.
  ///
  /// In en, this message translates to:
  /// **'Primary directions'**
  String get progPrimary;

  /// No description provided for @progReturns.
  ///
  /// In en, this message translates to:
  /// **'Solar and lunar returns'**
  String get progReturns;

  /// No description provided for @progZr.
  ///
  /// In en, this message translates to:
  /// **'Zodiacal releasing'**
  String get progZr;

  /// No description provided for @progNeedsChart.
  ///
  /// In en, this message translates to:
  /// **'Choose a chart to see its progressions and solar arc.'**
  String get progNeedsChart;

  /// No description provided for @progNoHouses.
  ///
  /// In en, this message translates to:
  /// **'This chart has no exact time or place, so houses and angles are left out.'**
  String get progNoHouses;

  /// No description provided for @progFailed.
  ///
  /// In en, this message translates to:
  /// **'Could not calculate this date: {error}'**
  String progFailed(String error);

  /// No description provided for @progCardHint.
  ///
  /// In en, this message translates to:
  /// **'Secondary, solar arc, tertiary and minor, for any date'**
  String get progCardHint;

  /// No description provided for @printArabicParts.
  ///
  /// In en, this message translates to:
  /// **'Arabic parts'**
  String get printArabicParts;

  /// No description provided for @printFixedStars.
  ///
  /// In en, this message translates to:
  /// **'Fixed stars'**
  String get printFixedStars;

  /// No description provided for @printAsteroids.
  ///
  /// In en, this message translates to:
  /// **'Asteroids'**
  String get printAsteroids;

  /// No description provided for @printOrPdf.
  ///
  /// In en, this message translates to:
  /// **'Print or save as PDF'**
  String get printOrPdf;

  /// No description provided for @progExactAround.
  ///
  /// In en, this message translates to:
  /// **'exact around {date}'**
  String progExactAround(String date);

  /// No description provided for @printYearSigns.
  ///
  /// In en, this message translates to:
  /// **'Signs through the year'**
  String get printYearSigns;

  /// No description provided for @printPeak.
  ///
  /// In en, this message translates to:
  /// **'Exact (UTC)'**
  String get printPeak;

  /// No description provided for @printDateUtc.
  ///
  /// In en, this message translates to:
  /// **'Date (UTC)'**
  String get printDateUtc;

  /// No description provided for @printStartUtc.
  ///
  /// In en, this message translates to:
  /// **'Start (UTC)'**
  String get printStartUtc;

  /// No description provided for @printEndUtc.
  ///
  /// In en, this message translates to:
  /// **'End (UTC)'**
  String get printEndUtc;

  /// No description provided for @chartShowBodyAspectLines.
  ///
  /// In en, this message translates to:
  /// **'Show {body}\'s aspect lines'**
  String chartShowBodyAspectLines(String body);

  /// No description provided for @caseCreateTypeFamily.
  ///
  /// In en, this message translates to:
  /// **'Family'**
  String get caseCreateTypeFamily;

  /// No description provided for @chartLinkAddExisting.
  ///
  /// In en, this message translates to:
  /// **'Add existing chart…'**
  String get chartLinkAddExisting;

  /// No description provided for @chartLinkAddExistingTitle.
  ///
  /// In en, this message translates to:
  /// **'Add a chart from your vault'**
  String get chartLinkAddExistingTitle;

  /// No description provided for @chartLinkAddExistingIntro.
  ///
  /// In en, this message translates to:
  /// **'The chart stays in its own case and shows here too. Edits made in either case change the same chart.'**
  String get chartLinkAddExistingIntro;

  /// No description provided for @chartLinkSearchLabel.
  ///
  /// In en, this message translates to:
  /// **'Search charts by name, case or date'**
  String get chartLinkSearchLabel;

  /// No description provided for @chartLinkNoCharts.
  ///
  /// In en, this message translates to:
  /// **'No other charts to add yet.'**
  String get chartLinkNoCharts;

  /// No description provided for @chartLinkNoMatch.
  ///
  /// In en, this message translates to:
  /// **'Nothing matches “{query}”.'**
  String chartLinkNoMatch(String query);

  /// No description provided for @chartLinkPickSubtitle.
  ///
  /// In en, this message translates to:
  /// **'In {caseTitle} · {date}'**
  String chartLinkPickSubtitle(String caseTitle, String date);

  /// No description provided for @chartLinkAdded.
  ///
  /// In en, this message translates to:
  /// **'{chart} added to {caseTitle}'**
  String chartLinkAdded(String chart, String caseTitle);

  /// No description provided for @chartLinkFailed.
  ///
  /// In en, this message translates to:
  /// **'Could not add the chart: {error}'**
  String chartLinkFailed(String error);

  /// No description provided for @chartLinkAlsoAdd.
  ///
  /// In en, this message translates to:
  /// **'Also add to…'**
  String get chartLinkAlsoAdd;

  /// No description provided for @chartLinkAlsoAddTitle.
  ///
  /// In en, this message translates to:
  /// **'Also show {chart} in another case'**
  String chartLinkAlsoAddTitle(String chart);

  /// No description provided for @chartLinkCaseSearchLabel.
  ///
  /// In en, this message translates to:
  /// **'Search cases'**
  String get chartLinkCaseSearchLabel;

  /// No description provided for @chartLinkNoCases.
  ///
  /// In en, this message translates to:
  /// **'There is no other case to add it to.'**
  String get chartLinkNoCases;

  /// No description provided for @chartLinkBadge.
  ///
  /// In en, this message translates to:
  /// **'Linked'**
  String get chartLinkBadge;

  /// No description provided for @chartLinkedFrom.
  ///
  /// In en, this message translates to:
  /// **'Linked from case {caseTitle}'**
  String chartLinkedFrom(String caseTitle);

  /// No description provided for @chartLinkRemove.
  ///
  /// In en, this message translates to:
  /// **'Remove {chart} from this case (it stays in {caseTitle})'**
  String chartLinkRemove(String chart, String caseTitle);

  /// No description provided for @chartLinkRemoved.
  ///
  /// In en, this message translates to:
  /// **'{chart} removed from this case'**
  String chartLinkRemoved(String chart);

  /// No description provided for @familyAddMember.
  ///
  /// In en, this message translates to:
  /// **'Add family member'**
  String get familyAddMember;

  /// No description provided for @familyNewPerson.
  ///
  /// In en, this message translates to:
  /// **'New person'**
  String get familyNewPerson;

  /// No description provided for @familyMemberHint.
  ///
  /// In en, this message translates to:
  /// **'Add people from any case in your vault, or create a new chart, then connect them with relationships.'**
  String get familyMemberHint;

  /// No description provided for @globePickerTitle.
  ///
  /// In en, this message translates to:
  /// **'Pick a place on the globe'**
  String get globePickerTitle;

  /// No description provided for @globePickerAction.
  ///
  /// In en, this message translates to:
  /// **'Pick on globe'**
  String get globePickerAction;

  /// No description provided for @globePickerButtonTooltip.
  ///
  /// In en, this message translates to:
  /// **'Find the place on a globe'**
  String get globePickerButtonTooltip;

  /// No description provided for @globePickerIntro.
  ///
  /// In en, this message translates to:
  /// **'Drag to turn the globe, pinch or scroll to zoom, tap to drop a pin. You can also search for a city or type coordinates.'**
  String get globePickerIntro;

  /// No description provided for @globePickerSearchLabel.
  ///
  /// In en, this message translates to:
  /// **'Search for a city'**
  String get globePickerSearchLabel;

  /// No description provided for @globePickerNoMatch.
  ///
  /// In en, this message translates to:
  /// **'No city matches “{query}”. Tap the globe or type coordinates instead.'**
  String globePickerNoMatch(String query);

  /// No description provided for @globePickerGlobeLabel.
  ///
  /// In en, this message translates to:
  /// **'Globe. Arrow keys move the pin, plus and minus zoom, Enter confirms.'**
  String get globePickerGlobeLabel;

  /// No description provided for @globePickerNoPin.
  ///
  /// In en, this message translates to:
  /// **'No pin yet'**
  String get globePickerNoPin;

  /// No description provided for @globePickerNoPinHint.
  ///
  /// In en, this message translates to:
  /// **'Tap the globe, search for a city, or type coordinates.'**
  String get globePickerNoPinHint;

  /// No description provided for @globePickerLatLabel.
  ///
  /// In en, this message translates to:
  /// **'Latitude (degrees)'**
  String get globePickerLatLabel;

  /// No description provided for @globePickerLonLabel.
  ///
  /// In en, this message translates to:
  /// **'Longitude (degrees)'**
  String get globePickerLonLabel;

  /// No description provided for @globePickerNorth.
  ///
  /// In en, this message translates to:
  /// **'north'**
  String get globePickerNorth;

  /// No description provided for @globePickerSouth.
  ///
  /// In en, this message translates to:
  /// **'south'**
  String get globePickerSouth;

  /// No description provided for @globePickerEast.
  ///
  /// In en, this message translates to:
  /// **'east'**
  String get globePickerEast;

  /// No description provided for @globePickerWest.
  ///
  /// In en, this message translates to:
  /// **'west'**
  String get globePickerWest;

  /// No description provided for @globePickerHemiN.
  ///
  /// In en, this message translates to:
  /// **'N'**
  String get globePickerHemiN;

  /// No description provided for @globePickerHemiS.
  ///
  /// In en, this message translates to:
  /// **'S'**
  String get globePickerHemiS;

  /// No description provided for @globePickerHemiE.
  ///
  /// In en, this message translates to:
  /// **'E'**
  String get globePickerHemiE;

  /// No description provided for @globePickerHemiW.
  ///
  /// In en, this message translates to:
  /// **'W'**
  String get globePickerHemiW;

  /// No description provided for @globePickerApplyCoords.
  ///
  /// In en, this message translates to:
  /// **'Go to coordinates'**
  String get globePickerApplyCoords;

  /// No description provided for @globePickerBadCoords.
  ///
  /// In en, this message translates to:
  /// **'Latitude must be 0–90 and longitude 0–180.'**
  String get globePickerBadCoords;

  /// No description provided for @globePickerNudgeNorth.
  ///
  /// In en, this message translates to:
  /// **'Move pin north'**
  String get globePickerNudgeNorth;

  /// No description provided for @globePickerNudgeSouth.
  ///
  /// In en, this message translates to:
  /// **'Move pin south'**
  String get globePickerNudgeSouth;

  /// No description provided for @globePickerNudgeEast.
  ///
  /// In en, this message translates to:
  /// **'Move pin east'**
  String get globePickerNudgeEast;

  /// No description provided for @globePickerNudgeWest.
  ///
  /// In en, this message translates to:
  /// **'Move pin west'**
  String get globePickerNudgeWest;

  /// No description provided for @globePickerZoomIn.
  ///
  /// In en, this message translates to:
  /// **'Zoom in'**
  String get globePickerZoomIn;

  /// No description provided for @globePickerZoomOut.
  ///
  /// In en, this message translates to:
  /// **'Zoom out'**
  String get globePickerZoomOut;

  /// No description provided for @globePickerNear.
  ///
  /// In en, this message translates to:
  /// **'Near {city}, {km} km'**
  String globePickerNear(String city, String km);

  /// No description provided for @globePickerTimezone.
  ///
  /// In en, this message translates to:
  /// **'Time zone: {tz}'**
  String globePickerTimezone(String tz);

  /// No description provided for @globePickerSpoken.
  ///
  /// In en, this message translates to:
  /// **'{lat}° {ns}, {lon}° {ew}'**
  String globePickerSpoken(String lat, String ns, String lon, String ew);

  /// No description provided for @globePickerUse.
  ///
  /// In en, this message translates to:
  /// **'Use this place'**
  String get globePickerUse;

  /// No description provided for @globePickerCancel.
  ///
  /// In en, this message translates to:
  /// **'Cancel'**
  String get globePickerCancel;

  /// No description provided for @lwTitle.
  ///
  /// In en, this message translates to:
  /// **'Desktop chart widgets'**
  String get lwTitle;

  /// No description provided for @lwStudioEntry.
  ///
  /// In en, this message translates to:
  /// **'Desktop chart widget'**
  String get lwStudioEntry;

  /// No description provided for @lwIntro.
  ///
  /// In en, this message translates to:
  /// **'A live chart wheel that sits on your desktop. Each widget runs in its own small window.'**
  String get lwIntro;

  /// No description provided for @lwAdd.
  ///
  /// In en, this message translates to:
  /// **'Add widget'**
  String get lwAdd;

  /// No description provided for @lwEdit.
  ///
  /// In en, this message translates to:
  /// **'Edit widget'**
  String get lwEdit;

  /// No description provided for @lwEmpty.
  ///
  /// In en, this message translates to:
  /// **'No desktop widgets yet.'**
  String get lwEmpty;

  /// No description provided for @lwSkyNow.
  ///
  /// In en, this message translates to:
  /// **'Sky now'**
  String get lwSkyNow;

  /// No description provided for @lwChart.
  ///
  /// In en, this message translates to:
  /// **'Chart'**
  String get lwChart;

  /// No description provided for @lwWidgetName.
  ///
  /// In en, this message translates to:
  /// **'Name'**
  String get lwWidgetName;

  /// No description provided for @lwTransits.
  ///
  /// In en, this message translates to:
  /// **'Show transits on an outer ring'**
  String get lwTransits;

  /// No description provided for @lwAspects.
  ///
  /// In en, this message translates to:
  /// **'Show aspect lines'**
  String get lwAspects;

  /// No description provided for @lwSize.
  ///
  /// In en, this message translates to:
  /// **'Size: {px} px'**
  String lwSize(int px);

  /// No description provided for @lwOpacity.
  ///
  /// In en, this message translates to:
  /// **'Opacity: {percent}%'**
  String lwOpacity(int percent);

  /// No description provided for @lwRefresh.
  ///
  /// In en, this message translates to:
  /// **'Refresh'**
  String get lwRefresh;

  /// No description provided for @lwRefreshLive.
  ///
  /// In en, this message translates to:
  /// **'Live (whenever something visibly moves)'**
  String get lwRefreshLive;

  /// No description provided for @lwEvery10s.
  ///
  /// In en, this message translates to:
  /// **'Every 10 seconds'**
  String get lwEvery10s;

  /// No description provided for @lwEvery30s.
  ///
  /// In en, this message translates to:
  /// **'Every 30 seconds'**
  String get lwEvery30s;

  /// No description provided for @lwEvery1m.
  ///
  /// In en, this message translates to:
  /// **'Every minute'**
  String get lwEvery1m;

  /// No description provided for @lwEvery5m.
  ///
  /// In en, this message translates to:
  /// **'Every 5 minutes'**
  String get lwEvery5m;

  /// No description provided for @lwEvery15m.
  ///
  /// In en, this message translates to:
  /// **'Every 15 minutes'**
  String get lwEvery15m;

  /// No description provided for @lwEvery1h.
  ///
  /// In en, this message translates to:
  /// **'Every hour'**
  String get lwEvery1h;

  /// No description provided for @lwPosition.
  ///
  /// In en, this message translates to:
  /// **'Position'**
  String get lwPosition;

  /// No description provided for @lwAnchorTopLeft.
  ///
  /// In en, this message translates to:
  /// **'Top left'**
  String get lwAnchorTopLeft;

  /// No description provided for @lwAnchorTopRight.
  ///
  /// In en, this message translates to:
  /// **'Top right'**
  String get lwAnchorTopRight;

  /// No description provided for @lwAnchorBottomLeft.
  ///
  /// In en, this message translates to:
  /// **'Bottom left'**
  String get lwAnchorBottomLeft;

  /// No description provided for @lwAnchorBottomRight.
  ///
  /// In en, this message translates to:
  /// **'Bottom right'**
  String get lwAnchorBottomRight;

  /// No description provided for @lwAnchorCenter.
  ///
  /// In en, this message translates to:
  /// **'Center'**
  String get lwAnchorCenter;

  /// No description provided for @lwMarginX.
  ///
  /// In en, this message translates to:
  /// **'Distance from the side: {px} px'**
  String lwMarginX(int px);

  /// No description provided for @lwMarginY.
  ///
  /// In en, this message translates to:
  /// **'Distance from the top or bottom: {px} px'**
  String lwMarginY(int px);

  /// No description provided for @lwMonitor.
  ///
  /// In en, this message translates to:
  /// **'Screen'**
  String get lwMonitor;

  /// No description provided for @lwMonitorPrimary.
  ///
  /// In en, this message translates to:
  /// **'Main screen'**
  String get lwMonitorPrimary;

  /// No description provided for @lwMonitorN.
  ///
  /// In en, this message translates to:
  /// **'Screen {n}'**
  String lwMonitorN(int n);

  /// No description provided for @lwSave.
  ///
  /// In en, this message translates to:
  /// **'Save'**
  String get lwSave;

  /// No description provided for @lwCancel.
  ///
  /// In en, this message translates to:
  /// **'Cancel'**
  String get lwCancel;

  /// No description provided for @lwStart.
  ///
  /// In en, this message translates to:
  /// **'Show on desktop'**
  String get lwStart;

  /// No description provided for @lwStop.
  ///
  /// In en, this message translates to:
  /// **'Close widget'**
  String get lwStop;

  /// No description provided for @lwDelete.
  ///
  /// In en, this message translates to:
  /// **'Delete'**
  String get lwDelete;

  /// No description provided for @lwNotRunning.
  ///
  /// In en, this message translates to:
  /// **'Not running'**
  String get lwNotRunning;

  /// No description provided for @lwRunningMode.
  ///
  /// In en, this message translates to:
  /// **'Running: {mode}'**
  String lwRunningMode(String mode);

  /// No description provided for @lwModeLayerShell.
  ///
  /// In en, this message translates to:
  /// **'on the desktop layer'**
  String get lwModeLayerShell;

  /// No description provided for @lwModeKeepBelow.
  ///
  /// In en, this message translates to:
  /// **'borderless window kept below others'**
  String get lwModeKeepBelow;

  /// No description provided for @lwModeUnpositioned.
  ///
  /// In en, this message translates to:
  /// **'borderless window kept below others (this desktop chooses where it goes)'**
  String get lwModeUnpositioned;

  /// No description provided for @lwModeDesktopLevel.
  ///
  /// In en, this message translates to:
  /// **'on the desktop level'**
  String get lwModeDesktopLevel;

  /// No description provided for @lwModeToolWindow.
  ///
  /// In en, this message translates to:
  /// **'borderless window at the bottom, no taskbar button'**
  String get lwModeToolWindow;

  /// No description provided for @lwModeUnknown.
  ///
  /// In en, this message translates to:
  /// **'window'**
  String get lwModeUnknown;

  /// No description provided for @lwAutostart.
  ///
  /// In en, this message translates to:
  /// **'Start with my session'**
  String get lwAutostart;

  /// No description provided for @lwAutostartWritten.
  ///
  /// In en, this message translates to:
  /// **'Added to session startup: {path}'**
  String lwAutostartWritten(String path);

  /// No description provided for @lwAutostartRemoved.
  ///
  /// In en, this message translates to:
  /// **'Removed from session startup.'**
  String get lwAutostartRemoved;

  /// No description provided for @lwSupportLayerShell.
  ///
  /// In en, this message translates to:
  /// **'Your desktop supports desktop-layer widgets (wlr-layer-shell, as on KDE Plasma, Sway, Hyprland, niri and COSMIC): the widget stays under your windows.'**
  String get lwSupportLayerShell;

  /// No description provided for @lwSupportGnome.
  ///
  /// In en, this message translates to:
  /// **'GNOME does not let apps place windows on the desktop layer, so the widget opens as a borderless window kept below others.'**
  String get lwSupportGnome;

  /// No description provided for @lwSupportX11.
  ///
  /// In en, this message translates to:
  /// **'On X11 the widget opens as a borderless window kept below others.'**
  String get lwSupportX11;

  /// No description provided for @lwSupportWindows.
  ///
  /// In en, this message translates to:
  /// **'On Windows the widget is a borderless window with no taskbar button, kept below other windows.'**
  String get lwSupportWindows;

  /// No description provided for @lwSupportMac.
  ///
  /// In en, this message translates to:
  /// **'On macOS the widget sits on the desktop level on every Space and stays out of the Dock and the app switcher.'**
  String get lwSupportMac;

  /// No description provided for @lwDesktopOnly.
  ///
  /// In en, this message translates to:
  /// **'Desktop widgets are available on Linux, Windows and macOS.'**
  String get lwDesktopOnly;

  /// No description provided for @lwMenuRefresh.
  ///
  /// In en, this message translates to:
  /// **'Refresh now'**
  String get lwMenuRefresh;

  /// No description provided for @lwMenuTransitsOn.
  ///
  /// In en, this message translates to:
  /// **'Show transits'**
  String get lwMenuTransitsOn;

  /// No description provided for @lwMenuTransitsOff.
  ///
  /// In en, this message translates to:
  /// **'Hide transits'**
  String get lwMenuTransitsOff;

  /// No description provided for @lwMenuOpen.
  ///
  /// In en, this message translates to:
  /// **'Open in PARABOLA'**
  String get lwMenuOpen;

  /// No description provided for @lwMenuSettings.
  ///
  /// In en, this message translates to:
  /// **'Widget settings'**
  String get lwMenuSettings;

  /// No description provided for @lwMenuClose.
  ///
  /// In en, this message translates to:
  /// **'Close widget'**
  String get lwMenuClose;

  /// No description provided for @lwWheelHint.
  ///
  /// In en, this message translates to:
  /// **'Press Enter for the widget menu, R to refresh, T to show or hide transits.'**
  String get lwWheelHint;

  /// No description provided for @lwLoading.
  ///
  /// In en, this message translates to:
  /// **'Loading chart…'**
  String get lwLoading;

  /// No description provided for @lwError.
  ///
  /// In en, this message translates to:
  /// **'Couldn\'t draw the chart: {reason}'**
  String lwError(String reason);

  /// No description provided for @lwStartFailed.
  ///
  /// In en, this message translates to:
  /// **'Couldn\'t start the widget: {reason}'**
  String lwStartFailed(String reason);

  /// No description provided for @wwTitle.
  ///
  /// In en, this message translates to:
  /// **'Home screen chart wheel'**
  String get wwTitle;

  /// No description provided for @wwIntro.
  ///
  /// In en, this message translates to:
  /// **'A big chart wheel for your home screen. Add it from your home screen\'s widget list, then choose here what it shows.'**
  String get wwIntro;

  /// No description provided for @wwLiveAndroid.
  ///
  /// In en, this message translates to:
  /// **'The wheel redraws itself whenever something on it visibly moves, while the screen is on. It works even when PARABOLA is closed.'**
  String get wwLiveAndroid;

  /// No description provided for @wwLiveIos.
  ///
  /// In en, this message translates to:
  /// **'PARABOLA prepares the next 12 hours of the wheel each time you open it. Open the app at least twice a day to keep it current.'**
  String get wwLiveIos;

  /// No description provided for @wwPrivacy.
  ///
  /// In en, this message translates to:
  /// **'When the vault is locked, the widget shows the sky now, without names.'**
  String get wwPrivacy;

  /// No description provided for @wwPreview.
  ///
  /// In en, this message translates to:
  /// **'Preview'**
  String get wwPreview;

  /// No description provided for @wwSave.
  ///
  /// In en, this message translates to:
  /// **'Save and update widget'**
  String get wwSave;

  /// No description provided for @wwSaved.
  ///
  /// In en, this message translates to:
  /// **'Chart wheel widget updated.'**
  String get wwSaved;

  /// No description provided for @wwSaveFailed.
  ///
  /// In en, this message translates to:
  /// **'The widget could not be updated. Try again.'**
  String get wwSaveFailed;

  /// No description provided for @toolPlanStandInside.
  ///
  /// In en, this message translates to:
  /// **'Stand inside this sky'**
  String get toolPlanStandInside;

  /// No description provided for @toolPlanSkyAppMissing.
  ///
  /// In en, this message translates to:
  /// **'PARABOLA Sky is not installed on this device.'**
  String get toolPlanSkyAppMissing;

  /// No description provided for @setLanRevokeConfirm.
  ///
  /// In en, this message translates to:
  /// **'{name} stops syncing until you pair it again.'**
  String setLanRevokeConfirm(Object name);

  /// No description provided for @setLinkRevoke.
  ///
  /// In en, this message translates to:
  /// **'Revoke'**
  String get setLinkRevoke;

  /// No description provided for @setLinkRevokeConfirm.
  ///
  /// In en, this message translates to:
  /// **'Apps that use this token lose access at once. It can\'t be restored; you would make a new one.'**
  String get setLinkRevokeConfirm;

  /// No description provided for @setLinkSeriesConfirm.
  ///
  /// In en, this message translates to:
  /// **'All its data points are deleted. This can\'t be undone.'**
  String get setLinkSeriesConfirm;

  /// No description provided for @shellRemoved.
  ///
  /// In en, this message translates to:
  /// **'Removed'**
  String get shellRemoved;

  /// No description provided for @shellRemovedNamed.
  ///
  /// In en, this message translates to:
  /// **'{name} removed'**
  String shellRemovedNamed(Object name);

  /// No description provided for @shellResetDone.
  ///
  /// In en, this message translates to:
  /// **'Back to the defaults'**
  String get shellResetDone;

  /// No description provided for @dashUnpinNamed.
  ///
  /// In en, this message translates to:
  /// **'Unpin {name}'**
  String dashUnpinNamed(Object name);

  /// No description provided for @shellUndoFailed.
  ///
  /// In en, this message translates to:
  /// **'Couldn\'t bring that back'**
  String get shellUndoFailed;

  /// No description provided for @toolZrAge.
  ///
  /// In en, this message translates to:
  /// **'Age {from}–{to}'**
  String toolZrAge(int from, int to);

  /// No description provided for @sessTitle.
  ///
  /// In en, this message translates to:
  /// **'Live session'**
  String get sessTitle;

  /// No description provided for @sessEntrySub.
  ///
  /// In en, this message translates to:
  /// **'Look at charts together, or record a video'**
  String get sessEntrySub;

  /// No description provided for @sessIntro.
  ///
  /// In en, this message translates to:
  /// **'Look at a chart together: you share the chart and the moment, everyone points and talks over it, and you can record it with your face in the corner. For now guests join on this device; joining from other devices comes next.'**
  String get sessIntro;

  /// No description provided for @sessHostingSub.
  ///
  /// In en, this message translates to:
  /// **'You\'re hosting. {count, plural, =0{Nobody has joined yet.} =1{1 person is here.} other{{count} people are here.}}'**
  String sessHostingSub(int count);

  /// No description provided for @sessGuestSub.
  ///
  /// In en, this message translates to:
  /// **'You\'re following the host\'s chart. Your pointer and notes are shared with everyone here.'**
  String get sessGuestSub;

  /// No description provided for @sessEnded.
  ///
  /// In en, this message translates to:
  /// **'This session has ended.'**
  String get sessEnded;

  /// No description provided for @sessHostHeader.
  ///
  /// In en, this message translates to:
  /// **'Host a session'**
  String get sessHostHeader;

  /// No description provided for @sessTitleLabel.
  ///
  /// In en, this message translates to:
  /// **'Session name'**
  String get sessTitleLabel;

  /// No description provided for @sessTitleHint.
  ///
  /// In en, this message translates to:
  /// **'Tuesday class, Saturn return chat…'**
  String get sessTitleHint;

  /// No description provided for @sessStart.
  ///
  /// In en, this message translates to:
  /// **'Start session'**
  String get sessStart;

  /// No description provided for @sessJoinHeader.
  ///
  /// In en, this message translates to:
  /// **'Join a session'**
  String get sessJoinHeader;

  /// No description provided for @sessInviteLabel.
  ///
  /// In en, this message translates to:
  /// **'Invite link'**
  String get sessInviteLabel;

  /// No description provided for @sessYourName.
  ///
  /// In en, this message translates to:
  /// **'Your name'**
  String get sessYourName;

  /// No description provided for @sessConsentTitle.
  ///
  /// In en, this message translates to:
  /// **'I agree to be recorded'**
  String get sessConsentTitle;

  /// No description provided for @sessConsentSub.
  ///
  /// In en, this message translates to:
  /// **'The host can record only when everyone here has agreed. You can change your mind at any time.'**
  String get sessConsentSub;

  /// No description provided for @sessConsentWithdrawSub.
  ///
  /// In en, this message translates to:
  /// **'Turning this off stops any recording at once.'**
  String get sessConsentWithdrawSub;

  /// No description provided for @sessJoin.
  ///
  /// In en, this message translates to:
  /// **'Join'**
  String get sessJoin;

  /// No description provided for @sessGuest.
  ///
  /// In en, this message translates to:
  /// **'Guest'**
  String get sessGuest;

  /// No description provided for @sessInviteHeader.
  ///
  /// In en, this message translates to:
  /// **'Invite someone'**
  String get sessInviteHeader;

  /// No description provided for @sessGuestNameLabel.
  ///
  /// In en, this message translates to:
  /// **'Their name'**
  String get sessGuestNameLabel;

  /// No description provided for @sessMakeInvite.
  ///
  /// In en, this message translates to:
  /// **'Make invite'**
  String get sessMakeInvite;

  /// No description provided for @sessInviteCopied.
  ///
  /// In en, this message translates to:
  /// **'Invite link copied. It works for this one person until the session ends.'**
  String get sessInviteCopied;

  /// No description provided for @sessCopyInvite.
  ///
  /// In en, this message translates to:
  /// **'Copy invite link'**
  String get sessCopyInvite;

  /// No description provided for @sessInviteNote.
  ///
  /// In en, this message translates to:
  /// **'Each invite is for one person and stops working when the session ends. For now, guests join on this device.'**
  String get sessInviteNote;

  /// No description provided for @sessPeopleHeader.
  ///
  /// In en, this message translates to:
  /// **'People'**
  String get sessPeopleHeader;

  /// No description provided for @sessNobodyYet.
  ///
  /// In en, this message translates to:
  /// **'Nobody invited yet.'**
  String get sessNobodyYet;

  /// No description provided for @sessHere.
  ///
  /// In en, this message translates to:
  /// **'Here'**
  String get sessHere;

  /// No description provided for @sessInvited.
  ///
  /// In en, this message translates to:
  /// **'Invited'**
  String get sessInvited;

  /// No description provided for @sessAgreedToRecording.
  ///
  /// In en, this message translates to:
  /// **'Agreed to recording'**
  String get sessAgreedToRecording;

  /// No description provided for @sessRemoveNamed.
  ///
  /// In en, this message translates to:
  /// **'Remove {name}'**
  String sessRemoveNamed(String name);

  /// No description provided for @sessWaitingConsent.
  ///
  /// In en, this message translates to:
  /// **'Recording waits for a yes from {names}.'**
  String sessWaitingConsent(String names);

  /// No description provided for @sessRecordHeader.
  ///
  /// In en, this message translates to:
  /// **'Record'**
  String get sessRecordHeader;

  /// No description provided for @sessRecordSub.
  ///
  /// In en, this message translates to:
  /// **'Records PARABOLA\'s window only, never other apps or notifications. Videos are saved in your vault\'s recordings folder.'**
  String get sessRecordSub;

  /// No description provided for @sessRecordUnsupported.
  ///
  /// In en, this message translates to:
  /// **'Recording from inside PARABOLA works on computers for now. On a phone, use its own screen recorder.'**
  String get sessRecordUnsupported;

  /// No description provided for @sessFacecam.
  ///
  /// In en, this message translates to:
  /// **'Facecam'**
  String get sessFacecam;

  /// No description provided for @sessFacecamSub.
  ///
  /// In en, this message translates to:
  /// **'Your camera in a bubble over the chart. Drag it where you like; it appears in the recording.'**
  String get sessFacecamSub;

  /// No description provided for @sessFacecamLabel.
  ///
  /// In en, this message translates to:
  /// **'Your camera'**
  String get sessFacecamLabel;

  /// No description provided for @sessFacecamHint.
  ///
  /// In en, this message translates to:
  /// **'Drag to move'**
  String get sessFacecamHint;

  /// No description provided for @sessFacecamSize.
  ///
  /// In en, this message translates to:
  /// **'Facecam size'**
  String get sessFacecamSize;

  /// No description provided for @sessFacecamSizeValue.
  ///
  /// In en, this message translates to:
  /// **'{px} pixels'**
  String sessFacecamSizeValue(int px);

  /// No description provided for @sessShapeRound.
  ///
  /// In en, this message translates to:
  /// **'Circle'**
  String get sessShapeRound;

  /// No description provided for @sessShapeFrame.
  ///
  /// In en, this message translates to:
  /// **'Frame'**
  String get sessShapeFrame;

  /// No description provided for @sessMicrophone.
  ///
  /// In en, this message translates to:
  /// **'Microphone'**
  String get sessMicrophone;

  /// No description provided for @sessRecordSession.
  ///
  /// In en, this message translates to:
  /// **'Record session'**
  String get sessRecordSession;

  /// No description provided for @sessRecord.
  ///
  /// In en, this message translates to:
  /// **'Record'**
  String get sessRecord;

  /// No description provided for @sessStopRecording.
  ///
  /// In en, this message translates to:
  /// **'Stop recording'**
  String get sessStopRecording;

  /// No description provided for @sessSaved.
  ///
  /// In en, this message translates to:
  /// **'Saved to {path}'**
  String sessSaved(String path);

  /// No description provided for @sessErrNothingRecorded.
  ///
  /// In en, this message translates to:
  /// **'Nothing was recorded. Check that ffmpeg is installed.'**
  String get sessErrNothingRecorded;

  /// No description provided for @sessErrInvalidInvite.
  ///
  /// In en, this message translates to:
  /// **'That isn\'t a PARABOLA invite for this device. Ask the host for a new link.'**
  String get sessErrInvalidInvite;

  /// No description provided for @sessErrNoFfmpeg.
  ///
  /// In en, this message translates to:
  /// **'Recording needs ffmpeg. Install it, for example from your package manager, then try again.'**
  String get sessErrNoFfmpeg;

  /// No description provided for @sessErrNoCamera.
  ///
  /// In en, this message translates to:
  /// **'No camera found. Plug one in, or check that PARABOLA may use it.'**
  String get sessErrNoCamera;

  /// No description provided for @sessErrCameraStopped.
  ///
  /// In en, this message translates to:
  /// **'The camera stopped. Turn the facecam off and on again.'**
  String get sessErrCameraStopped;

  /// No description provided for @sessErrNotReady.
  ///
  /// In en, this message translates to:
  /// **'PARABOLA isn\'t ready to record yet. Try again in a moment.'**
  String get sessErrNotReady;

  /// No description provided for @sessNotesHeader.
  ///
  /// In en, this message translates to:
  /// **'Notes'**
  String get sessNotesHeader;

  /// No description provided for @sessNoNotes.
  ///
  /// In en, this message translates to:
  /// **'Questions and notes from everyone appear here.'**
  String get sessNoNotes;

  /// No description provided for @sessNoteLabel.
  ///
  /// In en, this message translates to:
  /// **'Write a note'**
  String get sessNoteLabel;

  /// No description provided for @sessSend.
  ///
  /// In en, this message translates to:
  /// **'Send'**
  String get sessSend;

  /// No description provided for @sessRaiseHand.
  ///
  /// In en, this message translates to:
  /// **'✋ Raise hand'**
  String get sessRaiseHand;

  /// No description provided for @sessRaisedHand.
  ///
  /// In en, this message translates to:
  /// **'✋ raised a hand'**
  String get sessRaisedHand;

  /// No description provided for @sessEnd.
  ///
  /// In en, this message translates to:
  /// **'End session'**
  String get sessEnd;

  /// No description provided for @sessLeave.
  ///
  /// In en, this message translates to:
  /// **'Leave session'**
  String get sessLeave;

  /// No description provided for @sessClose.
  ///
  /// In en, this message translates to:
  /// **'Close'**
  String get sessClose;

  /// No description provided for @sessHost.
  ///
  /// In en, this message translates to:
  /// **'Host'**
  String get sessHost;

  /// No description provided for @sessRecordingBadge.
  ///
  /// In en, this message translates to:
  /// **'Recording'**
  String get sessRecordingBadge;

  /// No description provided for @sessRecordingStarted.
  ///
  /// In en, this message translates to:
  /// **'Recording started.'**
  String get sessRecordingStarted;

  /// No description provided for @sessRecordingStopped.
  ///
  /// In en, this message translates to:
  /// **'Recording stopped.'**
  String get sessRecordingStopped;

  /// No description provided for @sessInviteHint.
  ///
  /// In en, this message translates to:
  /// **'parabola-session://…'**
  String get sessInviteHint;

  /// No description provided for @sessRecordingFileName.
  ///
  /// In en, this message translates to:
  /// **'PARABOLA recording'**
  String get sessRecordingFileName;

  /// No description provided for @sessNoteFrom.
  ///
  /// In en, this message translates to:
  /// **'{name}: '**
  String sessNoteFrom(String name);

  /// No description provided for @shellAboutAstrologyNote.
  ///
  /// In en, this message translates to:
  /// **'PARABOLA computes the sky precisely. Astrology readings are for reflection and enjoyment, not for medical, legal or financial decisions.'**
  String get shellAboutAstrologyNote;

  /// No description provided for @kbSectionStarContacts.
  ///
  /// In en, this message translates to:
  /// **'With the planets and angles'**
  String get kbSectionStarContacts;

  /// No description provided for @kbSectionStarMagic.
  ///
  /// In en, this message translates to:
  /// **'Magic and talismans'**
  String get kbSectionStarMagic;

  /// No description provided for @kbSectionStarMansions.
  ///
  /// In en, this message translates to:
  /// **'Nakshatra and lunar mansion'**
  String get kbSectionStarMansions;

  /// No description provided for @kbStarMagicStone.
  ///
  /// In en, this message translates to:
  /// **'Stone'**
  String get kbStarMagicStone;

  /// No description provided for @kbStarMagicPlant.
  ///
  /// In en, this message translates to:
  /// **'Plant'**
  String get kbStarMagicPlant;

  /// No description provided for @kbStarMagicSigil.
  ///
  /// In en, this message translates to:
  /// **'Sigil'**
  String get kbStarMagicSigil;

  /// No description provided for @kbStarMagicUse.
  ///
  /// In en, this message translates to:
  /// **'Use'**
  String get kbStarMagicUse;

  /// No description provided for @kbStarNakshatra.
  ///
  /// In en, this message translates to:
  /// **'Nakshatra'**
  String get kbStarNakshatra;

  /// No description provided for @kbStarLunarMansion.
  ///
  /// In en, this message translates to:
  /// **'Lunar mansion'**
  String get kbStarLunarMansion;

  /// No description provided for @chartStarContactSemantics.
  ///
  /// In en, this message translates to:
  /// **'{target} conjunct {star}, orb {orb} degrees. {reading} Opens the article on {star}.'**
  String chartStarContactSemantics(
    String target,
    String star,
    String orb,
    String reading,
  );

  /// No description provided for @chartStarsRoyalBehenian.
  ///
  /// In en, this message translates to:
  /// **'Royal + Behenian'**
  String get chartStarsRoyalBehenian;

  /// No description provided for @setCdStarsRoyalBehenian.
  ///
  /// In en, this message translates to:
  /// **'Royal + Behenian'**
  String get setCdStarsRoyalBehenian;

  /// No description provided for @chartStarContactHeading.
  ///
  /// In en, this message translates to:
  /// **'☌ {target} · {orb}°'**
  String chartStarContactHeading(String target, String orb);

  /// No description provided for @caseHowCasesWork.
  ///
  /// In en, this message translates to:
  /// **'How cases work'**
  String get caseHowCasesWork;

  /// No description provided for @caseOpenWithoutSaving.
  ///
  /// In en, this message translates to:
  /// **'Open without saving'**
  String get caseOpenWithoutSaving;

  /// No description provided for @chartMenuSaveAsCase.
  ///
  /// In en, this message translates to:
  /// **'Save as case'**
  String get chartMenuSaveAsCase;

  /// No description provided for @suggestionDirect.
  ///
  /// In en, this message translates to:
  /// **'What about {title}?'**
  String suggestionDirect(String title);

  /// No description provided for @suggestionWildcard.
  ///
  /// In en, this message translates to:
  /// **'{topic}: {title}?'**
  String suggestionWildcard(String topic, String title);

  /// No description provided for @suggestionHint.
  ///
  /// In en, this message translates to:
  /// **'Opens the article'**
  String get suggestionHint;

  /// No description provided for @chartSkyVisibleMargin.
  ///
  /// In en, this message translates to:
  /// **'Visible from here, {mag} mag above the sky\'s limit'**
  String chartSkyVisibleMargin(String mag);

  /// No description provided for @chartSkyNotVisible.
  ///
  /// In en, this message translates to:
  /// **'Not visible from here at this moment'**
  String get chartSkyNotVisible;

  /// No description provided for @chartPhasisLine.
  ///
  /// In en, this message translates to:
  /// **'Phasis: {event}, {date}'**
  String chartPhasisLine(String event, String date);

  /// No description provided for @chartPhasisEvent.
  ///
  /// In en, this message translates to:
  /// **'{kind, select, heliacal_rising{heliacal rising} heliacal_setting{heliacal setting} evening_first{first evening appearance} morning_last{last morning appearance} station_retrograde{station, turning retrograde} station_direct{station, turning direct} other{appearance}}'**
  String chartPhasisEvent(String kind);

  /// No description provided for @chartHouseInMundo.
  ///
  /// In en, this message translates to:
  /// **'in mundo: house {n}'**
  String chartHouseInMundo(String n);

  /// No description provided for @chartOrbitElements.
  ///
  /// In en, this message translates to:
  /// **'a {a} AU • e {e} • i {i}° • period {p} yr'**
  String chartOrbitElements(String a, String e, String i, String p);

  /// No description provided for @chartOrbitDistance.
  ///
  /// In en, this message translates to:
  /// **'Sun distance {min}–{max} AU'**
  String chartOrbitDistance(String min, String max);

  /// No description provided for @featSkyKindEclipses.
  ///
  /// In en, this message translates to:
  /// **'Eclipses'**
  String get featSkyKindEclipses;

  /// No description provided for @featSkyKindHeliacal.
  ///
  /// In en, this message translates to:
  /// **'Heliacal risings & settings'**
  String get featSkyKindHeliacal;

  /// No description provided for @featSkyKindOccultations.
  ///
  /// In en, this message translates to:
  /// **'Occultations'**
  String get featSkyKindOccultations;

  /// No description provided for @featSkyEclipseTotal.
  ///
  /// In en, this message translates to:
  /// **'total'**
  String get featSkyEclipseTotal;

  /// No description provided for @featSkyEclipseAnnular.
  ///
  /// In en, this message translates to:
  /// **'annular'**
  String get featSkyEclipseAnnular;

  /// No description provided for @featSkyEclipseHybrid.
  ///
  /// In en, this message translates to:
  /// **'hybrid'**
  String get featSkyEclipseHybrid;

  /// No description provided for @featSkyEclipsePartial.
  ///
  /// In en, this message translates to:
  /// **'partial'**
  String get featSkyEclipsePartial;

  /// No description provided for @featSkyEclipsePenumbral.
  ///
  /// In en, this message translates to:
  /// **'penumbral'**
  String get featSkyEclipsePenumbral;

  /// No description provided for @featSkyEclipseSolar.
  ///
  /// In en, this message translates to:
  /// **'Solar eclipse ({type}), magnitude {magnitude}'**
  String featSkyEclipseSolar(Object type, Object magnitude);

  /// No description provided for @featSkyEclipseLunar.
  ///
  /// In en, this message translates to:
  /// **'Lunar eclipse ({type}), magnitude {magnitude}'**
  String featSkyEclipseLunar(Object type, Object magnitude);

  /// No description provided for @featSkyEclipseSaros.
  ///
  /// In en, this message translates to:
  /// **'Saros series {series}, member {member}'**
  String featSkyEclipseSaros(Object series, Object member);

  /// No description provided for @featSkyEclipseSeen.
  ///
  /// In en, this message translates to:
  /// **'Visible from your place: greatest at {time}, magnitude {magnitude}'**
  String featSkyEclipseSeen(Object time, Object magnitude);

  /// No description provided for @featSkyEclipseUnseen.
  ///
  /// In en, this message translates to:
  /// **'Not visible from your place'**
  String get featSkyEclipseUnseen;

  /// No description provided for @featSkyHeliacalRising.
  ///
  /// In en, this message translates to:
  /// **'{body} rises heliacally: first seen again before dawn'**
  String featSkyHeliacalRising(Object body);

  /// No description provided for @featSkyHeliacalSetting.
  ///
  /// In en, this message translates to:
  /// **'{body} sets heliacally: last seen after dusk'**
  String featSkyHeliacalSetting(Object body);

  /// No description provided for @featSkyHeliacalEveningFirst.
  ///
  /// In en, this message translates to:
  /// **'{body} first appears in the evening sky'**
  String featSkyHeliacalEveningFirst(Object body);

  /// No description provided for @featSkyHeliacalMorningLast.
  ///
  /// In en, this message translates to:
  /// **'{body} is last seen in the morning sky'**
  String featSkyHeliacalMorningLast(Object body);

  /// No description provided for @featSkyOccults.
  ///
  /// In en, this message translates to:
  /// **'Moon occults {target}, visible from your place'**
  String featSkyOccults(Object target);

  /// No description provided for @featSkyPlaceNote.
  ///
  /// In en, this message translates to:
  /// **'Visibility is computed for {place}'**
  String featSkyPlaceNote(Object place);

  /// No description provided for @lotCardAbout.
  ///
  /// In en, this message translates to:
  /// **'About this lot'**
  String get lotCardAbout;

  /// No description provided for @lotCardHowZr.
  ///
  /// In en, this message translates to:
  /// **'How Zodiacal Releasing works'**
  String get lotCardHowZr;

  /// No description provided for @lotCardRelease.
  ///
  /// In en, this message translates to:
  /// **'Release from this lot'**
  String get lotCardRelease;

  /// No description provided for @lotCardDay.
  ///
  /// In en, this message translates to:
  /// **'By day: {formula}'**
  String lotCardDay(String formula);

  /// No description provided for @lotCardNight.
  ///
  /// In en, this message translates to:
  /// **'By night: {formula}'**
  String lotCardNight(String formula);

  /// No description provided for @lotCardTapHint.
  ///
  /// In en, this message translates to:
  /// **'Opens an explanation of this lot'**
  String get lotCardTapHint;

  /// No description provided for @kbReleaseFromLot.
  ///
  /// In en, this message translates to:
  /// **'Release from the Lot of {name}'**
  String kbReleaseFromLot(String name);

  /// No description provided for @shellMyChart.
  ///
  /// In en, this message translates to:
  /// **'My chart'**
  String get shellMyChart;

  /// No description provided for @shellMyChartSetUp.
  ///
  /// In en, this message translates to:
  /// **'My chart: add your birth details'**
  String get shellMyChartSetUp;

  /// No description provided for @kbFactsGeneralHeading.
  ///
  /// In en, this message translates to:
  /// **'KEY FACTS'**
  String get kbFactsGeneralHeading;

  /// No description provided for @chartMansions.
  ///
  /// In en, this message translates to:
  /// **'Mansions'**
  String get chartMansions;

  /// No description provided for @chartMansionsSemantic.
  ///
  /// In en, this message translates to:
  /// **'Lunar mansions, the Moon\'s 28 stations'**
  String get chartMansionsSemantic;

  /// No description provided for @chartMansionsEqual.
  ///
  /// In en, this message translates to:
  /// **'Equal'**
  String get chartMansionsEqual;

  /// No description provided for @chartMansionsEqualSemantic.
  ///
  /// In en, this message translates to:
  /// **'28 equal mansions counted from 0° Aries'**
  String get chartMansionsEqualSemantic;

  /// No description provided for @chartMansionsStars.
  ///
  /// In en, this message translates to:
  /// **'By the stars'**
  String get chartMansionsStars;

  /// No description provided for @chartMansionsStarsSemantic.
  ///
  /// In en, this message translates to:
  /// **'Mansions measured from their marker stars'**
  String get chartMansionsStarsSemantic;

  /// No description provided for @chartMansionsAll.
  ///
  /// In en, this message translates to:
  /// **'All 28'**
  String get chartMansionsAll;

  /// No description provided for @chartMansionTitle.
  ///
  /// In en, this message translates to:
  /// **'{name} · mansion {number}'**
  String chartMansionTitle(String name, String number);

  /// No description provided for @chartMoonMansion.
  ///
  /// In en, this message translates to:
  /// **'Moon in {name}, lunar mansion {number}'**
  String chartMoonMansion(String name, String number);

  /// No description provided for @chartMansionSpan.
  ///
  /// In en, this message translates to:
  /// **'From {from} to {to}'**
  String chartMansionSpan(String from, String to);

  /// No description provided for @chartMansionStar.
  ///
  /// In en, this message translates to:
  /// **'Marker star: {star}'**
  String chartMansionStar(String star);

  /// No description provided for @setCdMansions.
  ///
  /// In en, this message translates to:
  /// **'Lunar Mansions on New Charts'**
  String get setCdMansions;

  /// No description provided for @setCdMansionsOff.
  ///
  /// In en, this message translates to:
  /// **'Off'**
  String get setCdMansionsOff;

  /// No description provided for @setCdMansionsEqual.
  ///
  /// In en, this message translates to:
  /// **'28 equal parts'**
  String get setCdMansionsEqual;

  /// No description provided for @setCdMansionsStars.
  ///
  /// In en, this message translates to:
  /// **'By their stars'**
  String get setCdMansionsStars;

  /// No description provided for @setCdWhatMansions.
  ///
  /// In en, this message translates to:
  /// **'What are lunar mansions?'**
  String get setCdWhatMansions;

  /// No description provided for @kbSectionMansionNatal.
  ///
  /// In en, this message translates to:
  /// **'Born with the Moon here'**
  String get kbSectionMansionNatal;

  /// No description provided for @kbSectionMansionTiming.
  ///
  /// In en, this message translates to:
  /// **'Choosing times'**
  String get kbSectionMansionTiming;

  /// No description provided for @kbMansionFavours.
  ///
  /// In en, this message translates to:
  /// **'Good for'**
  String get kbMansionFavours;

  /// No description provided for @kbMansionAvoid.
  ///
  /// In en, this message translates to:
  /// **'Best avoided'**
  String get kbMansionAvoid;

  /// No description provided for @kbMansionPurpose.
  ///
  /// In en, this message translates to:
  /// **'Purpose'**
  String get kbMansionPurpose;

  /// No description provided for @kbMansionImage.
  ///
  /// In en, this message translates to:
  /// **'Image'**
  String get kbMansionImage;

  /// No description provided for @kbMansionMaterial.
  ///
  /// In en, this message translates to:
  /// **'Material'**
  String get kbMansionMaterial;

  /// No description provided for @kbMansionIncense.
  ///
  /// In en, this message translates to:
  /// **'Incense'**
  String get kbMansionIncense;

  /// No description provided for @kbMansionSpirit.
  ///
  /// In en, this message translates to:
  /// **'Lord of the mansion'**
  String get kbMansionSpirit;

  /// No description provided for @skyZodiacHint.
  ///
  /// In en, this message translates to:
  /// **'Real constellations, true positions seen from the place, and the fixed stars.'**
  String get skyZodiacHint;

  /// No description provided for @skyBodyIn.
  ///
  /// In en, this message translates to:
  /// **'{body} in {constellation}'**
  String skyBodyIn(String body, String constellation);

  /// No description provided for @skyNearBoundary.
  ///
  /// In en, this message translates to:
  /// **'Near the boundary with {constellation} ({deg}°)'**
  String skyNearBoundary(String constellation, String deg);

  /// No description provided for @skyFromBoundary.
  ///
  /// In en, this message translates to:
  /// **'{deg}° from the {constellation} boundary'**
  String skyFromBoundary(String deg, String constellation);

  /// No description provided for @skySpokenBoundary.
  ///
  /// In en, this message translates to:
  /// **'{base}, {deg} degrees from the {constellation} boundary'**
  String skySpokenBoundary(String base, String deg, String constellation);

  /// No description provided for @skyRaDec.
  ///
  /// In en, this message translates to:
  /// **'RA {ra}, Dec {dec}'**
  String skyRaDec(String ra, String dec);

  /// No description provided for @skyEclipticLatitude.
  ///
  /// In en, this message translates to:
  /// **'{deg}° from the ecliptic'**
  String skyEclipticLatitude(String deg);

  /// No description provided for @skyStarMag.
  ///
  /// In en, this message translates to:
  /// **'Fixed star, magnitude {mag}'**
  String skyStarMag(String mag);

  /// No description provided for @skyStarSpoken.
  ///
  /// In en, this message translates to:
  /// **'{star}, fixed star in {constellation}, magnitude {mag}'**
  String skyStarSpoken(String star, String constellation, String mag);

  /// No description provided for @skyOpenStar.
  ///
  /// In en, this message translates to:
  /// **'Read about {star}'**
  String skyOpenStar(String star);

  /// No description provided for @skyBandSummary.
  ///
  /// In en, this message translates to:
  /// **'Actual sky, from {from} to {to} degrees along the ecliptic. {held}.'**
  String skyBandSummary(String from, String to, String held);

  /// No description provided for @skyBandHint.
  ///
  /// In en, this message translates to:
  /// **'Swipe up or down to move along the sky. Drag to pan, pinch to zoom. Press N for the next named star.'**
  String get skyBandHint;

  /// No description provided for @skyOffLeft.
  ///
  /// In en, this message translates to:
  /// **'{label}, off to the left'**
  String skyOffLeft(String label);

  /// No description provided for @skyOffRight.
  ///
  /// In en, this message translates to:
  /// **'{label}, off to the right'**
  String skyOffRight(String label);

  /// No description provided for @skyConstellation.
  ///
  /// In en, this message translates to:
  /// **'{constellation}, constellation'**
  String skyConstellation(String constellation);

  /// No description provided for @skyConstellationHolds.
  ///
  /// In en, this message translates to:
  /// **'{constellation}, constellation, holds {bodies}'**
  String skyConstellationHolds(String constellation, String bodies);

  /// No description provided for @skyAnd.
  ///
  /// In en, this message translates to:
  /// **' and '**
  String get skyAnd;

  /// No description provided for @skyLookNorth.
  ///
  /// In en, this message translates to:
  /// **'Look further north'**
  String get skyLookNorth;

  /// No description provided for @skyLookSouth.
  ///
  /// In en, this message translates to:
  /// **'Look further south'**
  String get skyLookSouth;

  /// No description provided for @almTitle.
  ///
  /// In en, this message translates to:
  /// **'Almanac'**
  String get almTitle;

  /// No description provided for @almSubtitle.
  ///
  /// In en, this message translates to:
  /// **'Planting by the signs'**
  String get almSubtitle;

  /// No description provided for @almFeatureSub.
  ///
  /// In en, this message translates to:
  /// **'Moon signs, the Man of Signs and best days for garden and farm work'**
  String get almFeatureSub;

  /// No description provided for @almHeritageNote.
  ///
  /// In en, this message translates to:
  /// **'This is the old almanac way of working by the Moon, kept here as heritage from Appalachian and American farm families. It is folklore, not growing advice: your soil, your weather and your seed packet still have the last word.'**
  String get almHeritageNote;

  /// No description provided for @almReadTradition.
  ///
  /// In en, this message translates to:
  /// **'Planting by the signs'**
  String get almReadTradition;

  /// No description provided for @almReadManOfSigns.
  ///
  /// In en, this message translates to:
  /// **'The Man of Signs'**
  String get almReadManOfSigns;

  /// No description provided for @almReadLore.
  ///
  /// In en, this message translates to:
  /// **'Almanac lore'**
  String get almReadLore;

  /// No description provided for @almPlaceNote.
  ///
  /// In en, this message translates to:
  /// **'Days run midnight to midnight in {zone}, for {place}.'**
  String almPlaceNote(String zone, String place);

  /// No description provided for @almZodiacMenu.
  ///
  /// In en, this message translates to:
  /// **'Which signs'**
  String get almZodiacMenu;

  /// No description provided for @almZodiacTropical.
  ///
  /// In en, this message translates to:
  /// **'Tropical signs, as most almanacs'**
  String get almZodiacTropical;

  /// No description provided for @almZodiacSidereal.
  ///
  /// In en, this message translates to:
  /// **'Sidereal signs, closer to the stars the Moon is among'**
  String get almZodiacSidereal;

  /// No description provided for @almFertility.
  ///
  /// In en, this message translates to:
  /// **'{rating, select, fruitful{Fruitful} semi_fruitful{Fair} other{Barren}}'**
  String almFertility(String rating);

  /// No description provided for @almElement.
  ///
  /// In en, this message translates to:
  /// **'{element, select, fire{Fire sign} earth{Earth sign} air{Air sign} other{Water sign}}'**
  String almElement(String element);

  /// No description provided for @almBodyPart.
  ///
  /// In en, this message translates to:
  /// **'{part, select, head{the head} neck{the neck} arms{the arms} breast{the breast} heart{the heart} bowels{the bowels} loins{the loins} secrets{the secrets} thighs{the thighs} knees{the knees} legs{the legs} other{the feet}}'**
  String almBodyPart(String part);

  /// No description provided for @almMoonIn.
  ///
  /// In en, this message translates to:
  /// **'Moon in {sign}'**
  String almMoonIn(String sign);

  /// No description provided for @almSignsIn.
  ///
  /// In en, this message translates to:
  /// **'The signs are in {part}'**
  String almSignsIn(String part);

  /// No description provided for @almLight.
  ///
  /// In en, this message translates to:
  /// **'Light of the Moon (waxing)'**
  String get almLight;

  /// No description provided for @almDark.
  ///
  /// In en, this message translates to:
  /// **'Dark of the Moon (waning)'**
  String get almDark;

  /// No description provided for @almQuarter.
  ///
  /// In en, this message translates to:
  /// **'{quarter, select, 1{First quarter} 2{Second quarter} 3{Third quarter} other{Fourth quarter}}'**
  String almQuarter(String quarter);

  /// No description provided for @almPhaseEvent.
  ///
  /// In en, this message translates to:
  /// **'{kind, select, new_moon{New Moon} first_quarter{First quarter} full_moon{Full Moon} other{Last quarter}} at {time}'**
  String almPhaseEvent(String kind, String time);

  /// No description provided for @almSignChange.
  ///
  /// In en, this message translates to:
  /// **'The Moon enters {sign} at {time}'**
  String almSignChange(String sign, String time);

  /// No description provided for @almGoodFor.
  ///
  /// In en, this message translates to:
  /// **'Good for'**
  String get almGoodFor;

  /// No description provided for @almAvoid.
  ///
  /// In en, this message translates to:
  /// **'Better to wait'**
  String get almAvoid;

  /// No description provided for @almNothingToday.
  ///
  /// In en, this message translates to:
  /// **'The almanac says nothing either way today.'**
  String get almNothingToday;

  /// No description provided for @almVerdict.
  ///
  /// In en, this message translates to:
  /// **'{verdict, select, best{Best} good{Good} neutral{Neither} other{Avoid}}'**
  String almVerdict(String verdict);

  /// No description provided for @almJob.
  ///
  /// In en, this message translates to:
  /// **'{job, select, plant_above{Plant above-ground crops} plant_root{Plant root crops} transplant{Transplant} graft{Graft} flowers{Plant flowers} weed{Weed, clear and kill pests} harvest{Harvest and store} can{Can and pickle} kraut{Make kraut} cut_timber{Cut timber, posts and shingles} set_posts{Set posts and lay roofs} hair{Cut hair to grow} wean{Wean} castrate{Castrate and dehorn} butcher{Butcher} set_eggs{Set eggs} other{Other work}}'**
  String almJob(String job);

  /// No description provided for @almStance.
  ///
  /// In en, this message translates to:
  /// **'{stance, select, favour{In favour} avoid{Against} other{Sources disagree}}'**
  String almStance(String stance);

  /// No description provided for @almRule.
  ///
  /// In en, this message translates to:
  /// **'{rule, select, fruitful{Moon in a fruitful water sign (Cancer, Scorpio, Pisces), the best planting signs. Seward called Cancer the most fruitful of all.} semi_fruitful{Moon in a middling sign (Taurus, Libra, Capricorn), fair for hardy crops and roots.} barren{Barren sign: seed sown now comes up poorly. Save the day for clearing and weeding.} quarter_change{The Moon changes quarter today. Foxfire informants never planted on such a day, nor on the first day of the new Moon.} virgo_flowers{Signs in the bowels, ’the flowers’ (Virgo): crops bloom themselves out, or beans and corn speck and rot.} light_above{Light of the Moon (waxing): plant crops that bear above ground, so they grow up with it.} dark_above{Dark of the Moon (waning): the old rule keeps these days for root crops.} corn_old_moon{For corn some said the reverse: on the full or old Moon it grows shorter with fuller ears, while new-Moon corn runs tall with small ears at the top.} leo_corn{Corn planted in Leo makes a hard round stalk and small ears.} gemini_vines{Some gardeners plant beans, cucumbers and other vines ’in the arms’ (Gemini) so they reach and climb, though the lists call Gemini barren.} dark_root{Dark of the Moon (waning): plant root crops so the growth goes down. Less vine, more potatoes.} light_root{Light of the Moon: root crops planted now make vine instead of roots.} potatoes_low{Potatoes do well with the signs in the feet (Pisces) or the knees (Capricorn, a dry, productive earth sign).} potatoes_nubs{Other Foxfire voices warn that potatoes planted in the feet grow toe-like nubs, and plant them on a dark night in March instead.} peas_increase{Pennsylvania Dutch lore plants peas and potatoes on the increase of the Moon instead.} death_signs{Head and heart (Aries, Leo) are the death signs for transplanting.} graft_quarter{Graft in the first or second quarter, just before the sap rises.} graft_sign{Graft in a fruitful water sign or in Capricorn.} graft_sunday{Some never grafted or planted on Sunday, a barren, hot sun-day.} flowers_libra{Libra, the airy sign of beauty, is the flower sign.} flowers_quarter{Flowers set in the first quarter bloom best; from the second quarter to the full Moon if you want seed.} weed_barren{Barren sign: what you cut, pull or kill now stays gone, and the work stays done.} weed_waning{Old Moon: a time to destroy rather than grow.} weed_fourth{Fourth quarter: the time to turn sod, pull weeds and destroy.} weed_fruitful{Fruitful sign: better kept for sowing; what you cut may come back.} harvest_waning{Gather on the old Moon: bruised apples and pears dry instead of rotting, and hay dries about a third faster.} harvest_water{Never gather fruit in a watery sign, Hand’s Appalachian collection says: it will spoil.} harvest_new_moon{Nor at the new Moon, for the same reason.} harvest_roots_low{Foxfire: gather roots in the last quarter with the signs in the knees or feet. The feet are a water sign, which other sources say spoils a harvest.} can_last_quarter{Can, preserve and pickle in the last quarter.} pickle_bowels{Pickles put up with the signs in the bowels spoil (the Brown collection says it of beets).} kraut_increase{Make kraut on the increase of the Moon so the brine rises over it.} kraut_decrease{On the decrease the water won’t rise and the kraut spoils.} kraut_vs_pickles{Foxfire puts pickling in the last quarter, while the Brown collection makes kraut only on the increase. Families followed their own almanac.} timber_waning{Cut timber, posts and shingle wood on the old Moon: drier wood that won’t spew water in the fire.} timber_waxing{Wood cut on the new or growing Moon holds its sap, warps and rots, and the stump sprouts again.} timber_barren{A barren, dry sign (Leo above all) keeps cut brush and stumps from growing back.} deaden_heart{Deaden trees on the dark nights with the signs in the heart; May was the month for it.} posts_waning{Set posts and lay shingles on the old Moon: the post settles tight and shingles lie flat.} posts_waxing{On the growing Moon a post hole has dirt left over, the post works loose and shingles curl.} posts_low{Signs low in the body (knees, legs, feet) keep posts down and roofs in place.} hair_waxing{Hair cut on the growing Moon grows back fast.} hair_full{Hair cut at the full Moon grows fastest of all.} hair_waning{Cut on the waning Moon, some said, and it thins or falls out.} wean_low{Wean when the signs are going down the legs to the feet, so the fretting passes off.} wean_head_heart{Never wean with the signs in the head or the heart.} castrate_low{Castrate and dehorn with the signs below the loins, for less bleeding and less stress.} castrate_feet{Best in the feet, so the influence has gone down and out.} castrate_loins{Never with the signs in the loins or the secrets: heavy bleeding was feared.} castrate_upper{Not with the signs in the head, chest, heart or bowels. The oldest rule: leave alone the part the Moon rules.} castrate_change{One Foxfire informant blamed a lost hog on the Moon changing during the work.} butcher_waxing{Butcher on the growing Moon so the meat won’t shrink or curl in the pan.} butcher_low{With the signs low, below the bowels, toward the knees and feet.} eggs_cancer{Set eggs under a hen with the Moon in fruitful Cancer for chicks that mature fast and lay well.} other{}}'**
  String almRule(String rule);

  /// No description provided for @almBestDaysTitle.
  ///
  /// In en, this message translates to:
  /// **'Best days for…'**
  String get almBestDaysTitle;

  /// No description provided for @almBestDaysHint.
  ///
  /// In en, this message translates to:
  /// **'The next {days} days, best first.'**
  String almBestDaysHint(String days);

  /// No description provided for @almBestDaysNone.
  ///
  /// In en, this message translates to:
  /// **'No good days for this in the next {days} days. The signs come round again; look at a later month.'**
  String almBestDaysNone(String days);

  /// No description provided for @almBestDayLabel.
  ///
  /// In en, this message translates to:
  /// **'{date}: {verdict}. Moon in {sign}, {quarter}.'**
  String almBestDayLabel(
    String date,
    String verdict,
    String sign,
    String quarter,
  );

  /// No description provided for @almCellJob.
  ///
  /// In en, this message translates to:
  /// **'{verdict} for {job}'**
  String almCellJob(String verdict, String job);

  /// No description provided for @almAlertMe.
  ///
  /// In en, this message translates to:
  /// **'Remind me the evening before the next good day'**
  String get almAlertMe;

  /// No description provided for @almAlertOn.
  ///
  /// In en, this message translates to:
  /// **'Reminder on: {job}. It comes the evening before.'**
  String almAlertOn(String job);

  /// No description provided for @almAlertOff.
  ///
  /// In en, this message translates to:
  /// **'Reminder off: {job}.'**
  String almAlertOff(String job);

  /// No description provided for @almLoading.
  ///
  /// In en, this message translates to:
  /// **'Turning the almanac page…'**
  String get almLoading;

  /// No description provided for @almLoadFailed.
  ///
  /// In en, this message translates to:
  /// **'The almanac page would not open: {reason}'**
  String almLoadFailed(String reason);

  /// No description provided for @almLightDarkNote.
  ///
  /// In en, this message translates to:
  /// **'Light and dark follow the almanacs: waxing is the light of the Moon, waning the dark. Some old-timers kept the dark nights for the last three nights before the new Moon.'**
  String get almLightDarkNote;

  /// No description provided for @almNotifCategory.
  ///
  /// In en, this message translates to:
  /// **'Almanac: planting by the signs'**
  String get almNotifCategory;

  /// No description provided for @almNotifJobsHint.
  ///
  /// In en, this message translates to:
  /// **'Remind me the evening before the next good day to:'**
  String get almNotifJobsHint;

  /// No description provided for @cyclesSectionTitle.
  ///
  /// In en, this message translates to:
  /// **'Cyclic Index'**
  String get cyclesSectionTitle;

  /// No description provided for @cyclesIntro.
  ///
  /// In en, this message translates to:
  /// **'Add up the ten angles between Jupiter, Saturn, Uranus, Neptune and Pluto. A low total means the slow planets are gathered in one part of the sky and several of their cycles begin again together; a high total means they are spread out. Barbault read the lows as times of collective strain and the highs as calmer stretches. 1080° is the ceiling, when the five are spread as widely as they can be.'**
  String get cyclesIntro;

  /// No description provided for @cyclesValueOn.
  ///
  /// In en, this message translates to:
  /// **'On {date}'**
  String cyclesValueOn(String date);

  /// No description provided for @cyclesRising.
  ///
  /// In en, this message translates to:
  /// **'Rising, from the {from} low toward the {to} high'**
  String cyclesRising(String from, String to);

  /// No description provided for @cyclesFalling.
  ///
  /// In en, this message translates to:
  /// **'Falling, from the {from} high toward the {to} low'**
  String cyclesFalling(String from, String to);

  /// No description provided for @cyclesNextLow.
  ///
  /// In en, this message translates to:
  /// **'Next low: {date}, {value}°'**
  String cyclesNextLow(String date, String value);

  /// No description provided for @cyclesNextHigh.
  ///
  /// In en, this message translates to:
  /// **'Next high: {date}, {value}°'**
  String cyclesNextHigh(String date, String value);

  /// No description provided for @cyclesChartLabel.
  ///
  /// In en, this message translates to:
  /// **'Cyclic index chart, {from} to {to}'**
  String cyclesChartLabel(String from, String to);

  /// No description provided for @cyclesValueSpoken.
  ///
  /// In en, this message translates to:
  /// **'On {date} the index is {value} degrees'**
  String cyclesValueSpoken(String date, String value);

  /// No description provided for @cyclesScrub.
  ///
  /// In en, this message translates to:
  /// **'Date on the chart'**
  String get cyclesScrub;

  /// No description provided for @cyclesZoomYears.
  ///
  /// In en, this message translates to:
  /// **'{years} years'**
  String cyclesZoomYears(int years);

  /// No description provided for @cyclesToday.
  ///
  /// In en, this message translates to:
  /// **'Today'**
  String get cyclesToday;

  /// No description provided for @cyclesPairsHeader.
  ///
  /// In en, this message translates to:
  /// **'The ten pairs on {date}'**
  String cyclesPairsHeader(String date);

  /// No description provided for @cyclesSpan.
  ///
  /// In en, this message translates to:
  /// **'All five lie within {deg}° of the zodiac'**
  String cyclesSpan(String deg);

  /// No description provided for @cyclesWaxing.
  ///
  /// In en, this message translates to:
  /// **'waxing'**
  String get cyclesWaxing;

  /// No description provided for @cyclesWaning.
  ///
  /// In en, this message translates to:
  /// **'waning'**
  String get cyclesWaning;

  /// No description provided for @cyclesPairSpoken.
  ///
  /// In en, this message translates to:
  /// **'{a} and {b}, {deg} degrees apart, {phase}'**
  String cyclesPairSpoken(String a, String b, String deg, String phase);

  /// No description provided for @cyclesLoading.
  ///
  /// In en, this message translates to:
  /// **'Adding up three centuries of slow-planet angles…'**
  String get cyclesLoading;

  /// No description provided for @cyclesUnavailable.
  ///
  /// In en, this message translates to:
  /// **'The cyclic index needs the planetary ephemeris, which isn\'t available right now.'**
  String get cyclesUnavailable;

  /// No description provided for @stargazeTitle.
  ///
  /// In en, this message translates to:
  /// **'Stargazing'**
  String get stargazeTitle;

  /// No description provided for @stargazeToolSub.
  ///
  /// In en, this message translates to:
  /// **'Dark nights, planets, the Milky Way and alerts'**
  String get stargazeToolSub;

  /// No description provided for @stargazeLensHint.
  ///
  /// In en, this message translates to:
  /// **'Tonight\'s dark hours, planets and the Milky Way'**
  String get stargazeLensHint;

  /// No description provided for @stargazeTonightButton.
  ///
  /// In en, this message translates to:
  /// **'Tonight'**
  String get stargazeTonightButton;

  /// No description provided for @stargazeTonightFrom.
  ///
  /// In en, this message translates to:
  /// **'Tonight from {place}'**
  String stargazeTonightFrom(String place);

  /// No description provided for @stargazeChangePlace.
  ///
  /// In en, this message translates to:
  /// **'Change place'**
  String get stargazeChangePlace;

  /// No description provided for @stargazeNeedPlaceTitle.
  ///
  /// In en, this message translates to:
  /// **'Where do you look up from?'**
  String get stargazeNeedPlaceTitle;

  /// No description provided for @stargazeNeedPlaceBody.
  ///
  /// In en, this message translates to:
  /// **'Pick your place and PARABOLA works out your own dark hours, planets and meteor showers, right on this device.'**
  String get stargazeNeedPlaceBody;

  /// No description provided for @stargazeChoosePlace.
  ///
  /// In en, this message translates to:
  /// **'Choose a place'**
  String get stargazeChoosePlace;

  /// No description provided for @stargazeLoading.
  ///
  /// In en, this message translates to:
  /// **'Reading tonight\'s sky…'**
  String get stargazeLoading;

  /// No description provided for @stargazeError.
  ///
  /// In en, this message translates to:
  /// **'The sky couldn\'t be worked out: {reason}'**
  String stargazeError(String reason);

  /// No description provided for @stargazeRetry.
  ///
  /// In en, this message translates to:
  /// **'Try again'**
  String get stargazeRetry;

  /// No description provided for @stargazeSunset.
  ///
  /// In en, this message translates to:
  /// **'Sunset'**
  String get stargazeSunset;

  /// No description provided for @stargazeSunrise.
  ///
  /// In en, this message translates to:
  /// **'Sunrise'**
  String get stargazeSunrise;

  /// No description provided for @stargazeDarkFrom.
  ///
  /// In en, this message translates to:
  /// **'Dark from'**
  String get stargazeDarkFrom;

  /// No description provided for @stargazeDarkUntil.
  ///
  /// In en, this message translates to:
  /// **'Dark until'**
  String get stargazeDarkUntil;

  /// No description provided for @stargazeDuration.
  ///
  /// In en, this message translates to:
  /// **'{hours} h {minutes} min'**
  String stargazeDuration(String hours, String minutes);

  /// No description provided for @stargazeDarkHours.
  ///
  /// In en, this message translates to:
  /// **'{duration} of true darkness'**
  String stargazeDarkHours(String duration);

  /// No description provided for @stargazeNoDarkness.
  ///
  /// In en, this message translates to:
  /// **'No truly dark sky tonight: twilight or moonlight lasts all night.'**
  String get stargazeNoDarkness;

  /// No description provided for @stargazeTimelineSemantics.
  ///
  /// In en, this message translates to:
  /// **'Tonight\'s sky from noon to noon. {sunset}. {dark}. {moon}. {sunrise}.'**
  String stargazeTimelineSemantics(
    String sunset,
    String dark,
    String moon,
    String sunrise,
  );

  /// No description provided for @stargazeSunsetAt.
  ///
  /// In en, this message translates to:
  /// **'Sunset at {time}'**
  String stargazeSunsetAt(String time);

  /// No description provided for @stargazeSunriseAt.
  ///
  /// In en, this message translates to:
  /// **'Sunrise at {time}'**
  String stargazeSunriseAt(String time);

  /// No description provided for @stargazeNoSunset.
  ///
  /// In en, this message translates to:
  /// **'The Sun does not set'**
  String get stargazeNoSunset;

  /// No description provided for @stargazeNoSunrise.
  ///
  /// In en, this message translates to:
  /// **'The Sun does not rise'**
  String get stargazeNoSunrise;

  /// No description provided for @stargazeDarkSpan.
  ///
  /// In en, this message translates to:
  /// **'Truly dark from {from} to {until}'**
  String stargazeDarkSpan(String from, String until);

  /// No description provided for @stargazeMoonLine.
  ///
  /// In en, this message translates to:
  /// **'{phase}, {percent}% lit'**
  String stargazeMoonLine(String phase, String percent);

  /// No description provided for @stargazeMoonrise.
  ///
  /// In en, this message translates to:
  /// **'Moonrise {time}'**
  String stargazeMoonrise(String time);

  /// No description provided for @stargazeMoonset.
  ///
  /// In en, this message translates to:
  /// **'Moonset {time}'**
  String stargazeMoonset(String time);

  /// No description provided for @stargazeMoonNoRiseSet.
  ///
  /// In en, this message translates to:
  /// **'No moonrise or moonset tonight'**
  String get stargazeMoonNoRiseSet;

  /// No description provided for @stargazeLegendDark.
  ///
  /// In en, this message translates to:
  /// **'True darkness'**
  String get stargazeLegendDark;

  /// No description provided for @stargazeLegendMoon.
  ///
  /// In en, this message translates to:
  /// **'Moon up'**
  String get stargazeLegendMoon;

  /// No description provided for @stargazeLegendCore.
  ///
  /// In en, this message translates to:
  /// **'Milky Way core'**
  String get stargazeLegendCore;

  /// No description provided for @stargazeMilkyWayTitle.
  ///
  /// In en, this message translates to:
  /// **'Milky Way core'**
  String get stargazeMilkyWayTitle;

  /// No description provided for @stargazeCoreWindow.
  ///
  /// In en, this message translates to:
  /// **'Up in a dark sky {from}–{until}. Best at {best}, {alt}° high in the {dir}.'**
  String stargazeCoreWindow(
    String from,
    String until,
    String best,
    String alt,
    String dir,
  );

  /// No description provided for @stargazeCoreNotTonight.
  ///
  /// In en, this message translates to:
  /// **'Not up in a dark sky tonight. The best nights are listed below.'**
  String get stargazeCoreNotTonight;

  /// No description provided for @stargazeCoreLow.
  ///
  /// In en, this message translates to:
  /// **'Too low from here: at this latitude the core never climbs above {alt}°.'**
  String stargazeCoreLow(String alt);

  /// No description provided for @stargazeCoreNever.
  ///
  /// In en, this message translates to:
  /// **'The core never rises at this latitude.'**
  String get stargazeCoreNever;

  /// No description provided for @stargazePlanetsTitle.
  ///
  /// In en, this message translates to:
  /// **'Planets tonight'**
  String get stargazePlanetsTitle;

  /// No description provided for @stargazeNoPlanets.
  ///
  /// In en, this message translates to:
  /// **'No planets in a dark enough sky tonight.'**
  String get stargazeNoPlanets;

  /// No description provided for @stargazePlanetLine.
  ///
  /// In en, this message translates to:
  /// **'{when}. Best at {time}, {alt}° high in the {dir}. Magnitude {mag}.'**
  String stargazePlanetLine(
    String when,
    String time,
    String alt,
    String dir,
    String mag,
  );

  /// No description provided for @stargazeEvening.
  ///
  /// In en, this message translates to:
  /// **'Evening'**
  String get stargazeEvening;

  /// No description provided for @stargazeMorning.
  ///
  /// In en, this message translates to:
  /// **'Before dawn'**
  String get stargazeMorning;

  /// No description provided for @stargazeAllNight.
  ///
  /// In en, this message translates to:
  /// **'All night'**
  String get stargazeAllNight;

  /// No description provided for @stargazeBinoculars.
  ///
  /// In en, this message translates to:
  /// **'Binoculars'**
  String get stargazeBinoculars;

  /// No description provided for @stargazeTelescope.
  ///
  /// In en, this message translates to:
  /// **'Telescope'**
  String get stargazeTelescope;

  /// No description provided for @stargazeDirN.
  ///
  /// In en, this message translates to:
  /// **'north'**
  String get stargazeDirN;

  /// No description provided for @stargazeDirNE.
  ///
  /// In en, this message translates to:
  /// **'northeast'**
  String get stargazeDirNE;

  /// No description provided for @stargazeDirE.
  ///
  /// In en, this message translates to:
  /// **'east'**
  String get stargazeDirE;

  /// No description provided for @stargazeDirSE.
  ///
  /// In en, this message translates to:
  /// **'southeast'**
  String get stargazeDirSE;

  /// No description provided for @stargazeDirS.
  ///
  /// In en, this message translates to:
  /// **'south'**
  String get stargazeDirS;

  /// No description provided for @stargazeDirSW.
  ///
  /// In en, this message translates to:
  /// **'southwest'**
  String get stargazeDirSW;

  /// No description provided for @stargazeDirW.
  ///
  /// In en, this message translates to:
  /// **'west'**
  String get stargazeDirW;

  /// No description provided for @stargazeDirNW.
  ///
  /// In en, this message translates to:
  /// **'northwest'**
  String get stargazeDirNW;

  /// No description provided for @stargazeUpcomingTitle.
  ///
  /// In en, this message translates to:
  /// **'Coming up'**
  String get stargazeUpcomingTitle;

  /// No description provided for @stargazeUpcomingLoading.
  ///
  /// In en, this message translates to:
  /// **'Scanning the coming year…'**
  String get stargazeUpcomingLoading;

  /// No description provided for @stargazeUpcomingEmpty.
  ///
  /// In en, this message translates to:
  /// **'Nothing major from here in the coming year. New moons still bring dark nights.'**
  String get stargazeUpcomingEmpty;

  /// No description provided for @stargazeAlertMe.
  ///
  /// In en, this message translates to:
  /// **'Alert me'**
  String get stargazeAlertMe;

  /// No description provided for @stargazeAlertSet.
  ///
  /// In en, this message translates to:
  /// **'Alert set'**
  String get stargazeAlertSet;

  /// No description provided for @stargazeAlertMeFor.
  ///
  /// In en, this message translates to:
  /// **'Alert me: {event}'**
  String stargazeAlertMeFor(String event);

  /// No description provided for @stargazeAlertSetFor.
  ///
  /// In en, this message translates to:
  /// **'Alert set: {event}'**
  String stargazeAlertSetFor(String event);

  /// No description provided for @stargazeAlertSaved.
  ///
  /// In en, this message translates to:
  /// **'You\'ll get a reminder a few hours before.'**
  String get stargazeAlertSaved;

  /// No description provided for @stargazeAlertRemoved.
  ///
  /// In en, this message translates to:
  /// **'Alert removed.'**
  String get stargazeAlertRemoved;

  /// No description provided for @stargazeAlertFailed.
  ///
  /// In en, this message translates to:
  /// **'The alert couldn\'t be saved: {reason}'**
  String stargazeAlertFailed(String reason);

  /// No description provided for @stargazeAlertSettings.
  ///
  /// In en, this message translates to:
  /// **'Automatic stargazing alerts'**
  String get stargazeAlertSettings;

  /// No description provided for @stargazeEvParadeEvening.
  ///
  /// In en, this message translates to:
  /// **'{count} planets in the evening sky'**
  String stargazeEvParadeEvening(int count);

  /// No description provided for @stargazeEvParadeMorning.
  ///
  /// In en, this message translates to:
  /// **'{count} planets before dawn'**
  String stargazeEvParadeMorning(int count);

  /// No description provided for @stargazeEvShower.
  ///
  /// In en, this message translates to:
  /// **'{name} peak'**
  String stargazeEvShower(String name);

  /// No description provided for @stargazeEvShowerSub.
  ///
  /// In en, this message translates to:
  /// **'Up to {rate} meteors an hour. {moon}'**
  String stargazeEvShowerSub(String rate, String moon);

  /// No description provided for @stargazeMoonNone.
  ///
  /// In en, this message translates to:
  /// **'No Moon in the way.'**
  String get stargazeMoonNone;

  /// No description provided for @stargazeMoonSome.
  ///
  /// In en, this message translates to:
  /// **'Some moonlight.'**
  String get stargazeMoonSome;

  /// No description provided for @stargazeMoonStrong.
  ///
  /// In en, this message translates to:
  /// **'A bright Moon hides the faint ones.'**
  String get stargazeMoonStrong;

  /// No description provided for @stargazeEvMilkyWay.
  ///
  /// In en, this message translates to:
  /// **'Milky Way core night'**
  String get stargazeEvMilkyWay;

  /// No description provided for @stargazeEvMilkyWaySub.
  ///
  /// In en, this message translates to:
  /// **'{duration} with the core up in a dark sky'**
  String stargazeEvMilkyWaySub(String duration);

  /// No description provided for @stargazeEvDarkWeekend.
  ///
  /// In en, this message translates to:
  /// **'New-moon weekend'**
  String get stargazeEvDarkWeekend;

  /// No description provided for @stargazeEvDarkWeekendSub.
  ///
  /// In en, this message translates to:
  /// **'{duration} of true darkness on Saturday night'**
  String stargazeEvDarkWeekendSub(String duration);

  /// No description provided for @stargazeEvSolarEclipse.
  ///
  /// In en, this message translates to:
  /// **'Solar eclipse visible here'**
  String get stargazeEvSolarEclipse;

  /// No description provided for @stargazeEvLunarEclipse.
  ///
  /// In en, this message translates to:
  /// **'Lunar eclipse visible here'**
  String get stargazeEvLunarEclipse;

  /// No description provided for @stargazeEvEclipseSub.
  ///
  /// In en, this message translates to:
  /// **'{type}, magnitude {mag} from here'**
  String stargazeEvEclipseSub(String type, String mag);

  /// No description provided for @stargazeEclTotal.
  ///
  /// In en, this message translates to:
  /// **'Total'**
  String get stargazeEclTotal;

  /// No description provided for @stargazeEclAnnular.
  ///
  /// In en, this message translates to:
  /// **'Annular'**
  String get stargazeEclAnnular;

  /// No description provided for @stargazeEclHybrid.
  ///
  /// In en, this message translates to:
  /// **'Hybrid'**
  String get stargazeEclHybrid;

  /// No description provided for @stargazeEclPartial.
  ///
  /// In en, this message translates to:
  /// **'Partial'**
  String get stargazeEclPartial;

  /// No description provided for @stargazeEclPenumbral.
  ///
  /// In en, this message translates to:
  /// **'Penumbral'**
  String get stargazeEclPenumbral;

  /// No description provided for @stargazeEvOccultation.
  ///
  /// In en, this message translates to:
  /// **'The Moon covers {body}'**
  String stargazeEvOccultation(String body);

  /// No description provided for @stargazeShowerQUA.
  ///
  /// In en, this message translates to:
  /// **'Quadrantids'**
  String get stargazeShowerQUA;

  /// No description provided for @stargazeShowerLYR.
  ///
  /// In en, this message translates to:
  /// **'Lyrids'**
  String get stargazeShowerLYR;

  /// No description provided for @stargazeShowerETA.
  ///
  /// In en, this message translates to:
  /// **'Eta Aquariids'**
  String get stargazeShowerETA;

  /// No description provided for @stargazeShowerSDA.
  ///
  /// In en, this message translates to:
  /// **'Southern Delta Aquariids'**
  String get stargazeShowerSDA;

  /// No description provided for @stargazeShowerPER.
  ///
  /// In en, this message translates to:
  /// **'Perseids'**
  String get stargazeShowerPER;

  /// No description provided for @stargazeShowerSTA.
  ///
  /// In en, this message translates to:
  /// **'Southern Taurids'**
  String get stargazeShowerSTA;

  /// No description provided for @stargazeShowerORI.
  ///
  /// In en, this message translates to:
  /// **'Orionids'**
  String get stargazeShowerORI;

  /// No description provided for @stargazeShowerNTA.
  ///
  /// In en, this message translates to:
  /// **'Northern Taurids'**
  String get stargazeShowerNTA;

  /// No description provided for @stargazeShowerLEO.
  ///
  /// In en, this message translates to:
  /// **'Leonids'**
  String get stargazeShowerLEO;

  /// No description provided for @stargazeShowerGEM.
  ///
  /// In en, this message translates to:
  /// **'Geminids'**
  String get stargazeShowerGEM;

  /// No description provided for @stargazeShowerURS.
  ///
  /// In en, this message translates to:
  /// **'Ursids'**
  String get stargazeShowerURS;

  /// No description provided for @stargazeCatHeader.
  ///
  /// In en, this message translates to:
  /// **'Stargazing at your saved place'**
  String get stargazeCatHeader;

  /// No description provided for @stargazeCatHint.
  ///
  /// In en, this message translates to:
  /// **'Off until you switch them on. Events you tap \"Alert me\" on always arrive.'**
  String get stargazeCatHint;

  /// No description provided for @stargazeCatParades.
  ///
  /// In en, this message translates to:
  /// **'Planet parades'**
  String get stargazeCatParades;

  /// No description provided for @stargazeCatMeteors.
  ///
  /// In en, this message translates to:
  /// **'Meteor shower peaks'**
  String get stargazeCatMeteors;

  /// No description provided for @stargazeCatMilkyWay.
  ///
  /// In en, this message translates to:
  /// **'Milky Way dark nights'**
  String get stargazeCatMilkyWay;

  /// No description provided for @stargazeCatDarkWeekends.
  ///
  /// In en, this message translates to:
  /// **'New-moon dark weekends'**
  String get stargazeCatDarkWeekends;

  /// No description provided for @stargazeCatEclipses.
  ///
  /// In en, this message translates to:
  /// **'Eclipses visible from your place'**
  String get stargazeCatEclipses;

  /// When an alert's event happens, used inside alert sentences.
  ///
  /// In en, this message translates to:
  /// **'{days, plural, =0{today} =1{tomorrow} other{in {days} days}}'**
  String alertTimingIn(int days);

  /// An alert's event that has already passed, used inside alert sentences.
  ///
  /// In en, this message translates to:
  /// **'{days}d ago'**
  String alertTimingAgo(int days);

  /// A house of the birth chart, used mid-sentence after 'your' or 'their'.
  ///
  /// In en, this message translates to:
  /// **'{house, select, 1{first house} 2{second house} 3{third house} 4{fourth house} 5{fifth house} 6{sixth house} 7{seventh house} 8{eighth house} 9{ninth house} 10{tenth house} 11{eleventh house} 12{twelfth house} other{chart}}'**
  String alertHouse(String house);

  /// Used mid-sentence after 'your' when the birth time is unknown.
  ///
  /// In en, this message translates to:
  /// **'natal chart'**
  String get alertNatalChart;

  /// What a New or Full Moon in this house of your chart asks of you. Calm, never alarming.
  ///
  /// In en, this message translates to:
  /// **'{house, select, 1{selfhood, vitality, and personal direction step into focus — pace yourself and set clear intentions.} 2{finances, possessions, and personal values come to the forefront — review commitments calmly.} 3{messages, siblings, neighbors, and short trips may pick up — double-check details and tone.} 4{home, family, roots, and quiet grounding take priority — carve out restorative rest.} 5{creativity, romance, children, and playfulness come forward — make room for joy.} 6{work, chores, health, or pets may come to the forefront. Make sure to drink enough water.} 7{partnerships, close allies, and agreements come into view — listen with patience.} 8{shared resources, obligations, or deeper transitions emerge — move thoughtfully.} 9{study, travel, publishing, and big-picture beliefs expand — leave extra margin in plans.} 10{career, public visibility, and key responsibilities take center stage — pace your energy.} 11{friends, communities, networks, and future hopes light up — reconnect intentionally.} 12{solitude, dreams, hidden patterns, and rest ask for space — protect your quiet hours.} other{notable themes come into focus — stay grounded and observant.}}'**
  String alertHouseGuidance(String house);

  /// Name of a lunation in alert text.
  ///
  /// In en, this message translates to:
  /// **'{kind, select, new_moon{New Moon} full_moon{Full Moon} solar_eclipse{Solar Eclipse} other{Lunar Eclipse}}'**
  String alertLunationName(String kind);

  /// Added after an eclipse alert's text.
  ///
  /// In en, this message translates to:
  /// **'Eclipses are traditionally read as unsettling turning points; observe what shifts before forcing decisions.'**
  String get alertEclipseNote;

  /// Alert title, e.g. 'Full Moon in Libra'.
  ///
  /// In en, this message translates to:
  /// **'{lunation} in {sign}'**
  String alertLunationTitle(String lunation, String sign);

  /// Alert text. {timing} is a localized phrase such as 'today', 'tomorrow' or 'in 5 days'. {house} is e.g. 'sixth house'; {guidance} is one sentence.
  ///
  /// In en, this message translates to:
  /// **'{lunation} {timing} in your {house} ({sign}) — {guidance}'**
  String alertLunationBodyHouse(
    String lunation,
    String timing,
    String house,
    String sign,
    String guidance,
  );

  /// Alert text. {timing} is a localized phrase such as 'today', 'tomorrow' or 'in 5 days'.
  ///
  /// In en, this message translates to:
  /// **'{lunation} {timing} in {sign} — take a quiet moment to note what is shifting.'**
  String alertLunationBody(String lunation, String timing, String sign);

  /// Alert title for a client's chart; {name} is the client.
  ///
  /// In en, this message translates to:
  /// **'{name} • {lunation} ({sign})'**
  String alertClientLunationTitle(String name, String lunation, String sign);

  /// Ends with a gentle prompt to the practitioner to contact their client. {timing} is a localized phrase such as 'today', 'tomorrow' or 'in 5 days'.
  ///
  /// In en, this message translates to:
  /// **'{name} has a {lunation} in their {house} ({sign}) {timing}; check in?'**
  String alertClientLunationBodyHouse(
    String name,
    String lunation,
    String house,
    String sign,
    String timing,
  );

  /// Ends with a gentle prompt to the practitioner to contact their client. {timing} is a localized phrase such as 'today', 'tomorrow' or 'in 5 days'.
  ///
  /// In en, this message translates to:
  /// **'{name} has a {lunation} in {sign} {timing}; check in?'**
  String alertClientLunationBody(
    String name,
    String lunation,
    String sign,
    String timing,
  );

  /// Alert title: a planet turns retrograde or direct.
  ///
  /// In en, this message translates to:
  /// **'{body} Stations {direction, select, retrograde{Retrograde} other{Direct}} in {sign}'**
  String alertStationTitle(String body, String direction, String sign);

  /// Alert text. {timing} is a localized phrase such as 'today', 'tomorrow' or 'in 5 days'.
  ///
  /// In en, this message translates to:
  /// **'{body} stations {direction, select, retrograde{retrograde} other{direct}} {timing} in your {house} ({sign}) — pause before rushing key decisions.'**
  String alertStationBodyHouse(
    String body,
    String direction,
    String timing,
    String house,
    String sign,
  );

  /// Alert text. {timing} is a localized phrase such as 'today', 'tomorrow' or 'in 5 days'.
  ///
  /// In en, this message translates to:
  /// **'{body} stations {direction, select, retrograde{retrograde} other{direct}} {timing} in {sign} — pause before rushing key decisions.'**
  String alertStationBody(
    String body,
    String direction,
    String timing,
    String sign,
  );

  /// Alert title for a client's chart.
  ///
  /// In en, this message translates to:
  /// **'{name} • {body} Stations {direction, select, retrograde{Retrograde} other{Direct}}'**
  String alertClientStationTitle(String name, String body, String direction);

  /// Ends with a gentle prompt to the practitioner to contact their client. {timing} is a localized phrase such as 'today', 'tomorrow' or 'in 5 days'.
  ///
  /// In en, this message translates to:
  /// **'{name}\'s chart sees {body} station {direction, select, retrograde{retrograde} other{direct}} in their {house} ({sign}) {timing}; check in?'**
  String alertClientStationBodyHouse(
    String name,
    String body,
    String direction,
    String house,
    String sign,
    String timing,
  );

  /// Ends with a gentle prompt to the practitioner to contact their client. {timing} is a localized phrase such as 'today', 'tomorrow' or 'in 5 days'.
  ///
  /// In en, this message translates to:
  /// **'{name}\'s chart sees {body} station {direction, select, retrograde{retrograde} other{direct}} in {sign} {timing}; check in?'**
  String alertClientStationBody(
    String name,
    String body,
    String direction,
    String sign,
    String timing,
  );

  /// Name of a life-cycle transit in alert text.
  ///
  /// In en, this message translates to:
  /// **'{kind, select, saturn_return{Saturn Return} saturn_opposition{Saturn Opposition} saturn_square{Saturn Square} jupiter_return{Jupiter Return} uranus_opposition{Uranus Opposition} nodal_return{Nodal Return} chiron_return{Chiron Return} other{Return}}'**
  String alertReturnName(String kind);

  /// What a life-cycle transit traditionally asks; ends an alert sentence. Name the difficulty plainly, then say it passes.
  ///
  /// In en, this message translates to:
  /// **'{kind, select, saturn_return{traditionally a demanding passage of maturity: review what you\'ve built, keep what holds, and commit to what you choose — it is time-limited.} saturn_square{traditionally a stress test of your structures; fix the bottlenecks you can, one at a time.} saturn_opposition{traditionally a weigh-in on past commitments; rebalance obligations while you still have room to choose.} uranus_opposition{traditionally a restless midlife turn; change what needs changing on purpose, not in a rush.} chiron_return{old wounds may resurface to be understood; be patient and kind with yourself.} nodal_return{a cycle of direction comes round again; revisit where you are headed.} other{an important milestone for long-term commitments.}}'**
  String alertReturnLine(String kind);

  /// Alert title, e.g. 'Your Saturn Return (Aries)'.
  ///
  /// In en, this message translates to:
  /// **'Your {ret} ({sign})'**
  String alertReturnTitle(String ret, String sign);

  /// Alert text. {timing} is a localized phrase such as 'today', 'tomorrow' or 'in 5 days'. {house} is e.g. 'tenth house' or 'natal chart'.
  ///
  /// In en, this message translates to:
  /// **'Your {ret} hits exact {timing} in your {house} ({sign}) — {line}'**
  String alertReturnBody(
    String ret,
    String timing,
    String house,
    String sign,
    String line,
  );

  /// Alert title for a client's chart.
  ///
  /// In en, this message translates to:
  /// **'{name} • {ret}'**
  String alertClientReturnTitle(String name, String ret);

  /// Ends with a gentle prompt to the practitioner to contact their client.
  ///
  /// In en, this message translates to:
  /// **'{name}\'s {ret} is coming up; check in?'**
  String alertClientReturnSoonBody(String name, String ret);

  /// Ends with a gentle prompt to the practitioner to contact their client. {timing} is a localized phrase such as 'today', 'tomorrow' or 'in 5 days'.
  ///
  /// In en, this message translates to:
  /// **'{name}\'s {ret} is {timing}; check in?'**
  String alertClientReturnBody(String name, String ret, String timing);

  /// How a transiting planet meets a natal point, mid-sentence: 'Saturn square natal Sun'.
  ///
  /// In en, this message translates to:
  /// **'{aspect, select, conjunct{conjunct} square{square} other{opposite}}'**
  String alertAspectWord(String aspect);

  /// What an outer-planet transit traditionally asks; ends an alert sentence.
  ///
  /// In en, this message translates to:
  /// **'{line, select, saturn{a traditionally demanding contact that tests structures; steady effort and realistic commitments carry you through, and it passes.} jupiter_hard{growth can overreach under this contact; right-size plans and promises.} jupiter{an opening for growth; say yes to what fits your real priorities.} uranus{traditionally unsettling; leave room for the unexpected and make changes on purpose rather than in reaction.} neptune_hard{a foggy contact; double-check facts and agreements, and give intuition time to settle before acting.} neptune{a softening, imaginative contact; keep one foot on practical ground.} pluto{an intense, slow pressure for change; name what has run its course and let help in.} chiron{old sore spots may surface; treat them gently and with care.} other{reflect on what needs patience or steady focus.}}'**
  String alertTransitLine(String line);

  /// Alert title, e.g. 'Transit Saturn square natal Sun'.
  ///
  /// In en, this message translates to:
  /// **'Transit {body} {aspect} natal {point}'**
  String alertTransitTitle(String body, String aspect, String point);

  /// Alert text. {timing} is a localized phrase such as 'today', 'tomorrow' or 'in 5 days'.
  ///
  /// In en, this message translates to:
  /// **'Transiting {body} peaks {aspect} your natal {point} in {sign} {timing} — {line}'**
  String alertTransitBody(
    String body,
    String aspect,
    String point,
    String sign,
    String timing,
    String line,
  );

  /// Alert title for a client's chart.
  ///
  /// In en, this message translates to:
  /// **'{name} • {body} {aspect} {point}'**
  String alertClientTransitTitle(
    String name,
    String body,
    String aspect,
    String point,
  );

  /// Ends with a gentle prompt to the practitioner to contact their client. {timing} is a localized phrase such as 'today', 'tomorrow' or 'in 5 days'.
  ///
  /// In en, this message translates to:
  /// **'{name} has transiting {body} {aspect} natal {point} {timing}; check in?'**
  String alertClientTransitBody(
    String name,
    String body,
    String aspect,
    String point,
    String timing,
  );

  /// Zodiacal Releasing term, added after a period's sign.
  ///
  /// In en, this message translates to:
  /// **'(Loosing of the Bond)'**
  String get alertLoosingBond;

  /// Added after a sign in a Zodiacal Releasing alert.
  ///
  /// In en, this message translates to:
  /// **'(activating your {house})'**
  String alertActivatingHouse(String house);

  /// Zodiacal Releasing alert title. {lb} is empty or starts with a space: ' (Loosing of the Bond)'.
  ///
  /// In en, this message translates to:
  /// **'ZR {lot} L{level} shift -> {sign}{lb}'**
  String alertZrTitle(String lot, String level, String sign, String lb);

  /// {house} and {lb} are empty or start with a space. {timing} is a localized phrase such as 'today', 'tomorrow' or 'in 5 days'.
  ///
  /// In en, this message translates to:
  /// **'Your Zodiacal Releasing from {lot} enters a Level {level} period in {sign}{house}{lb} {timing}.'**
  String alertZrBody(
    String lot,
    String level,
    String sign,
    String house,
    String lb,
    String timing,
  );

  /// Alert title for a client's chart.
  ///
  /// In en, this message translates to:
  /// **'{name} • ZR {lot} L{level} ({sign})'**
  String alertClientZrTitle(String name, String lot, String level, String sign);

  /// Ends with a gentle prompt to the practitioner to contact their client. {lb} is empty or starts with a space. {timing} is a localized phrase such as 'today', 'tomorrow' or 'in 5 days'.
  ///
  /// In en, this message translates to:
  /// **'{name} enters a new ZR {lot} L{level} period in {sign}{lb} {timing}; check in?'**
  String alertClientZrBody(
    String name,
    String lot,
    String level,
    String sign,
    String lb,
    String timing,
  );

  /// Sanskrit names of Vedic dasha levels; keep them as they are.
  ///
  /// In en, this message translates to:
  /// **'{level, select, 1{Mahadasha} 2{Antardasha} 3{Pratyantardasha} 4{Sookshmadasha} 5{Pranadasha} other{Period}}'**
  String alertDashaLevel(String level);

  /// One sentence added after a dasha alert for the traditionally harder lords; empty for the rest.
  ///
  /// In en, this message translates to:
  /// **'{lord, select, saturn{Saturn periods traditionally bring heavier duties and slower results; patience, routine and honest effort are what they reward.} mars{Mars periods traditionally raise heat and friction; channel the drive into one clear goal and pause before reacting.} rahu{Rahu periods traditionally stir ambition and restlessness; check that what you chase is really yours.} ketu{Ketu periods traditionally loosen attachments; simplify, and let go of what no longer fits.} sun{Sun periods can test pride and authority; lead by example and stay open to feedback.} other{}}'**
  String alertDashaLine(String lord);

  /// Alert title, e.g. 'Vimshottari Antardasha shifts to Saturn/Mercury'.
  ///
  /// In en, this message translates to:
  /// **'{system} {level} shifts to {path}'**
  String alertDashaTitle(String system, String level, String path);

  /// Alert text. {timing} is a localized phrase such as 'today', 'tomorrow' or 'in 5 days'.
  ///
  /// In en, this message translates to:
  /// **'Your {system} {level} shifts into {lord} ({path}) {timing}.'**
  String alertDashaBody(
    String system,
    String level,
    String lord,
    String path,
    String timing,
  );

  /// Alert title for a client's chart.
  ///
  /// In en, this message translates to:
  /// **'{name} • {system} {level}: {path}'**
  String alertClientDashaTitle(
    String name,
    String system,
    String level,
    String path,
  );

  /// Ends with a gentle prompt to the practitioner to contact their client. {timing} is a localized phrase such as 'today', 'tomorrow' or 'in 5 days'.
  ///
  /// In en, this message translates to:
  /// **'{name}\'s {system} {level} shifts into {lord} ({path}) {timing}; check in?'**
  String alertClientDashaBody(
    String name,
    String system,
    String level,
    String lord,
    String path,
    String timing,
  );

  /// Alert title; {title} is the name the user gave the watch.
  ///
  /// In en, this message translates to:
  /// **'Pattern Watch: {title}'**
  String alertWatchTitle(String title);

  /// Alert text for a pattern watch: dates, a Moon symbol and the Moon's phase name.
  ///
  /// In en, this message translates to:
  /// **'{title} window {start} – {end} (peak {peak}, {symbol} {phase})'**
  String alertWatchBody(
    String title,
    String start,
    String end,
    String peak,
    String symbol,
    String phase,
  );

  /// Ends with a gentle prompt to the practitioner to contact their client. {timing} is a localized phrase such as 'today', 'tomorrow' or 'in 5 days'.
  ///
  /// In en, this message translates to:
  /// **'{name}: pattern watch window peaks {timing}; check in?'**
  String alertClientWatchBody(String name, String timing);

  /// Shown where an alert names its chart, for watches on the sky alone.
  ///
  /// In en, this message translates to:
  /// **'Sky transit'**
  String get alertSkyTransit;

  /// Reminder text for an electional moment the user saved; {score} is a number.
  ///
  /// In en, this message translates to:
  /// **'Fitness score {score}.'**
  String alertElectionScore(String score);

  /// Reminder text when the user saved no note.
  ///
  /// In en, this message translates to:
  /// **'Custom election reminder.'**
  String get alertElectionDefault;

  /// A stargazer's good wish, used when a stargazing reminder has no note.
  ///
  /// In en, this message translates to:
  /// **'Clear skies.'**
  String get alertClearSkies;

  /// Stargazing alert text: where the sky is seen from.
  ///
  /// In en, this message translates to:
  /// **'From {place}.'**
  String alertFromPlace(String place);

  /// Farm or household job, lower case, after 'a good day to'.
  ///
  /// In en, this message translates to:
  /// **'{job, select, plant_above{plant above-ground crops} plant_root{plant root crops} transplant{transplant} graft{graft} flowers{plant flowers} weed{weed and clear} harvest{harvest and store} can{can and pickle} kraut{make kraut} cut_timber{cut timber} set_posts{set posts and lay shingles} hair{cut hair} wean{wean} castrate{castrate or dehorn} butcher{butcher} set_eggs{set eggs} other{work by the signs}}'**
  String alertAlmanacJob(String job);

  /// Almanac reminder title, sent the evening before.
  ///
  /// In en, this message translates to:
  /// **'{verdict, select, best{Tomorrow is one of the best days to {job}} other{Tomorrow is a good day to {job}}}'**
  String alertAlmanacTitle(String verdict, String job);

  /// Almanac reminder text; {part} is the body part the Moon's sign rules, e.g. 'the head'. Light is the waxing Moon, dark the waning.
  ///
  /// In en, this message translates to:
  /// **'Moon in {sign} ({part}), {light, select, light{light of the Moon} other{dark of the Moon}}.'**
  String alertAlmanacBody(String sign, String part, String light);

  /// Names an alert's chart when it has no label.
  ///
  /// In en, this message translates to:
  /// **'Chart'**
  String get alertChartFallback;

  /// Title of one notification that gathers several alerts for one person.
  ///
  /// In en, this message translates to:
  /// **'{count, plural, =1{1 alert for {name}} other{{count} alerts for {name}}}'**
  String alertDigestTitleOne(int count, String name);

  /// Title of one notification that gathers alerts for several people.
  ///
  /// In en, this message translates to:
  /// **'{count} alerts for {people} people'**
  String alertDigestTitleMany(int count, int people);

  /// Last line of a gathered notification: how many alerts are not listed.
  ///
  /// In en, this message translates to:
  /// **'+{count} more'**
  String alertDigestMore(int count);

  /// No description provided for @palTitle.
  ///
  /// In en, this message translates to:
  /// **'Chart colours'**
  String get palTitle;

  /// No description provided for @palOpen.
  ///
  /// In en, this message translates to:
  /// **'Chart colours & zodiac palette'**
  String get palOpen;

  /// No description provided for @palOpenSub.
  ///
  /// In en, this message translates to:
  /// **'Colours from your chart, your own wheel colours, and a theme made from them'**
  String get palOpenSub;

  /// No description provided for @palYourPalette.
  ///
  /// In en, this message translates to:
  /// **'Zodiac palette'**
  String get palYourPalette;

  /// No description provided for @palFromChart.
  ///
  /// In en, this message translates to:
  /// **'From {name}\'s chart'**
  String palFromChart(Object name);

  /// No description provided for @palRoleRising.
  ///
  /// In en, this message translates to:
  /// **'Rising in {sign}'**
  String palRoleRising(Object sign);

  /// No description provided for @palRoleSun.
  ///
  /// In en, this message translates to:
  /// **'Sun in {sign}'**
  String palRoleSun(Object sign);

  /// No description provided for @palRoleMoon.
  ///
  /// In en, this message translates to:
  /// **'Moon in {sign}'**
  String palRoleMoon(Object sign);

  /// No description provided for @palRoleVenus.
  ///
  /// In en, this message translates to:
  /// **'Venus in {sign}'**
  String palRoleVenus(Object sign);

  /// No description provided for @palRoleMars.
  ///
  /// In en, this message translates to:
  /// **'Mars in {sign}'**
  String palRoleMars(Object sign);

  /// No description provided for @palKingScale.
  ///
  /// In en, this message translates to:
  /// **'Each sign takes its colour from the Golden Dawn\'s King Scale, which runs the twelve signs once round the colour wheel, from Aries\' scarlet to Pisces\' crimson. The Rising sign leads; without a birth time, the Sun does.'**
  String get palKingScale;

  /// No description provided for @palMakeTheme.
  ///
  /// In en, this message translates to:
  /// **'Make it my app theme'**
  String get palMakeTheme;

  /// No description provided for @palThemeName.
  ///
  /// In en, this message translates to:
  /// **'{name}\'s palette'**
  String palThemeName(Object name);

  /// No description provided for @palThemeSubtitle.
  ///
  /// In en, this message translates to:
  /// **'Made from the colours of {name}\'s chart'**
  String palThemeSubtitle(Object name);

  /// No description provided for @palThemeMade.
  ///
  /// In en, this message translates to:
  /// **'{theme} is now your theme. You can switch back in Themes.'**
  String palThemeMade(Object theme);

  /// No description provided for @palUseOnCharts.
  ///
  /// In en, this message translates to:
  /// **'Use on charts'**
  String get palUseOnCharts;

  /// No description provided for @palUsedOnCharts.
  ///
  /// In en, this message translates to:
  /// **'The wheel\'s elements now use this palette'**
  String get palUsedOnCharts;

  /// No description provided for @palCopyHint.
  ///
  /// In en, this message translates to:
  /// **'Copies the colour code'**
  String get palCopyHint;

  /// No description provided for @palCopied.
  ///
  /// In en, this message translates to:
  /// **'{hex} copied'**
  String palCopied(Object hex);

  /// No description provided for @palNoChart.
  ///
  /// In en, this message translates to:
  /// **'Add a birth chart and its colours appear here.'**
  String get palNoChart;

  /// No description provided for @palChartColours.
  ///
  /// In en, this message translates to:
  /// **'Wheel colours'**
  String get palChartColours;

  /// No description provided for @palChartColoursNote.
  ///
  /// In en, this message translates to:
  /// **'These sit over your theme\'s colours on every wheel.'**
  String get palChartColoursNote;

  /// No description provided for @palFire.
  ///
  /// In en, this message translates to:
  /// **'Fire'**
  String get palFire;

  /// No description provided for @palEarth.
  ///
  /// In en, this message translates to:
  /// **'Earth'**
  String get palEarth;

  /// No description provided for @palAir.
  ///
  /// In en, this message translates to:
  /// **'Air'**
  String get palAir;

  /// No description provided for @palWater.
  ///
  /// In en, this message translates to:
  /// **'Water'**
  String get palWater;

  /// No description provided for @palLineWeight.
  ///
  /// In en, this message translates to:
  /// **'Aspect line weight: ×{scale}'**
  String palLineWeight(Object scale);

  /// No description provided for @palReset.
  ///
  /// In en, this message translates to:
  /// **'Use the theme\'s colours'**
  String get palReset;

  /// No description provided for @palResetDone.
  ///
  /// In en, this message translates to:
  /// **'Wheel colours are the theme\'s again'**
  String get palResetDone;

  /// Alert title when a transit enters the varga lagna, 7th (D9) or 10th (D10) sign.
  ///
  /// In en, this message translates to:
  /// **'{body} enters {varga} {houseName}'**
  String alertVargaIngressTitle(String body, String varga, String houseName);

  /// Alert body for a divisional transit ingress; {timing} is a localized phrase like 'today' or 'in 5 days'.
  ///
  /// In en, this message translates to:
  /// **'{body} enters the {houseName} from the {varga} lagna in {sign} {timing} — divisional transit, modern practice.'**
  String alertVargaIngressBody(
    String body,
    String houseName,
    String varga,
    String sign,
    String timing,
  );

  /// No description provided for @chartVargaTransits.
  ///
  /// In en, this message translates to:
  /// **'Varga transits'**
  String get chartVargaTransits;

  /// No description provided for @chartVargaShowTransitsTooltip.
  ///
  /// In en, this message translates to:
  /// **'Show transits on this varga chart'**
  String get chartVargaShowTransitsTooltip;

  /// No description provided for @chartVargaHideTransitsTooltip.
  ///
  /// In en, this message translates to:
  /// **'Hide varga transits'**
  String get chartVargaHideTransitsTooltip;

  /// Compact readout above a divisional chart when varga transits are shown.
  ///
  /// In en, this message translates to:
  /// **'{varga} lagna {sign} · {summary}'**
  String chartVargaTransitReadout(String varga, String sign, String summary);

  /// One transit body's whole-sign house from the varga lagna.
  ///
  /// In en, this message translates to:
  /// **'{body} in {house}'**
  String chartVargaTransitBody(String body, String house);

  /// A transit sharing the varga lagna's divisional sign.
  ///
  /// In en, this message translates to:
  /// **'{body} conjunct varga lagna ({house})'**
  String chartVargaTransitConjunctLagna(String body, String house);

  /// A transit sharing the divisional sign held by the varga lagna's lord.
  ///
  /// In en, this message translates to:
  /// **'{body} conjunct {lord} varga sign ({house})'**
  String chartVargaTransitConjunctLord(String body, String lord, String house);

  /// No description provided for @setNotifCatVarga.
  ///
  /// In en, this message translates to:
  /// **'Varga Chart Transit Ingresses (D9 / D10, modern practice)'**
  String get setNotifCatVarga;

  /// No description provided for @synTitle.
  ///
  /// In en, this message translates to:
  /// **'Synastry suite'**
  String get synTitle;

  /// No description provided for @synChartA.
  ///
  /// In en, this message translates to:
  /// **'First chart'**
  String get synChartA;

  /// No description provided for @synChartB.
  ///
  /// In en, this message translates to:
  /// **'Second chart'**
  String get synChartB;

  /// No description provided for @synPickChart.
  ///
  /// In en, this message translates to:
  /// **'Choose a chart'**
  String get synPickChart;

  /// No description provided for @synNeedBoth.
  ///
  /// In en, this message translates to:
  /// **'Pick both charts to read the pair.'**
  String get synNeedBoth;

  /// No description provided for @synTabSummary.
  ///
  /// In en, this message translates to:
  /// **'Summary'**
  String get synTabSummary;

  /// No description provided for @synTabOverlay.
  ///
  /// In en, this message translates to:
  /// **'Overlay'**
  String get synTabOverlay;

  /// No description provided for @synTabComposite.
  ///
  /// In en, this message translates to:
  /// **'Composite'**
  String get synTabComposite;

  /// No description provided for @synTabDavison.
  ///
  /// In en, this message translates to:
  /// **'Davison'**
  String get synTabDavison;

  /// No description provided for @synTabLearn.
  ///
  /// In en, this message translates to:
  /// **'Learn'**
  String get synTabLearn;

  /// No description provided for @synScore.
  ///
  /// In en, this message translates to:
  /// **'{score}/100'**
  String synScore(Object score);

  /// No description provided for @synStrengths.
  ///
  /// In en, this message translates to:
  /// **'Strengths'**
  String get synStrengths;

  /// No description provided for @synChallenges.
  ///
  /// In en, this message translates to:
  /// **'Challenges'**
  String get synChallenges;

  /// No description provided for @synNotes.
  ///
  /// In en, this message translates to:
  /// **'Notes'**
  String get synNotes;

  /// No description provided for @synAshtakoota.
  ///
  /// In en, this message translates to:
  /// **'Vedic guna milan'**
  String get synAshtakoota;

  /// No description provided for @synAshtakootaPoints.
  ///
  /// In en, this message translates to:
  /// **'{points} of {max} points'**
  String synAshtakootaPoints(Object points, Object max);

  /// No description provided for @synNadiDosha.
  ///
  /// In en, this message translates to:
  /// **'Nadi dosha present'**
  String get synNadiDosha;

  /// No description provided for @synBhakootDosha.
  ///
  /// In en, this message translates to:
  /// **'Bhakoot dosha present'**
  String get synBhakootDosha;

  /// No description provided for @synOverlayContacts.
  ///
  /// In en, this message translates to:
  /// **'Overlay contacts'**
  String get synOverlayContacts;

  /// No description provided for @synSignBonds.
  ///
  /// In en, this message translates to:
  /// **'Sign bonds (counting signs apart)'**
  String get synSignBonds;

  /// No description provided for @synLuminaryChecks.
  ///
  /// In en, this message translates to:
  /// **'Classic checks'**
  String get synLuminaryChecks;

  /// No description provided for @synHouseOverlays.
  ///
  /// In en, this message translates to:
  /// **'House overlays'**
  String get synHouseOverlays;

  /// No description provided for @synNoContacts.
  ///
  /// In en, this message translates to:
  /// **'No contacts within orb yet. Birth times unlock house overlays and the angle checks.'**
  String get synNoContacts;

  /// No description provided for @synTimeDependent.
  ///
  /// In en, this message translates to:
  /// **'time-dependent'**
  String get synTimeDependent;

  /// No description provided for @synCompositeIntro.
  ///
  /// In en, this message translates to:
  /// **'The relationship as a third entity: every body sits at the midpoint of the pair.'**
  String get synCompositeIntro;

  /// No description provided for @synCompositeAspects.
  ///
  /// In en, this message translates to:
  /// **'Composite aspects'**
  String get synCompositeAspects;

  /// No description provided for @synElementBalance.
  ///
  /// In en, this message translates to:
  /// **'Element balance'**
  String get synElementBalance;

  /// No description provided for @synDavisonIntro.
  ///
  /// In en, this message translates to:
  /// **'A real chart cast for the moment and place exactly midway between the two births.'**
  String get synDavisonIntro;

  /// No description provided for @synDavisonToggle.
  ///
  /// In en, this message translates to:
  /// **'Davison chart'**
  String get synDavisonToggle;

  /// No description provided for @synRefresh.
  ///
  /// In en, this message translates to:
  /// **'Refresh'**
  String get synRefresh;

  /// No description provided for @synBusy.
  ///
  /// In en, this message translates to:
  /// **'Reading the pair…'**
  String get synBusy;

  /// No description provided for @synFailed.
  ///
  /// In en, this message translates to:
  /// **'PARABOLA could not read that pair: {error}'**
  String synFailed(Object error);

  /// No description provided for @synWheelLabel.
  ///
  /// In en, this message translates to:
  /// **'Synastry wheel'**
  String get synWheelLabel;

  /// No description provided for @synArticleOverview.
  ///
  /// In en, this message translates to:
  /// **'Synastry: reading two charts as one relationship'**
  String get synArticleOverview;

  /// No description provided for @synArticleOverlay.
  ///
  /// In en, this message translates to:
  /// **'The overlay method: aspects, houses and signs'**
  String get synArticleOverlay;

  /// No description provided for @synArticleKeyContacts.
  ///
  /// In en, this message translates to:
  /// **'The classic cross-checks'**
  String get synArticleKeyContacts;

  /// No description provided for @synArticleComposite.
  ///
  /// In en, this message translates to:
  /// **'The composite chart'**
  String get synArticleComposite;

  /// No description provided for @synArticleDavison.
  ///
  /// In en, this message translates to:
  /// **'The Davison chart'**
  String get synArticleDavison;

  /// No description provided for @synArticleTiming.
  ///
  /// In en, this message translates to:
  /// **'Timing the relationship'**
  String get synArticleTiming;

  /// No description provided for @synArticleVedic.
  ///
  /// In en, this message translates to:
  /// **'Vedic matching: guna milan'**
  String get synArticleVedic;

  /// No description provided for @synArticleAncient.
  ///
  /// In en, this message translates to:
  /// **'Comparing nativities in the ancient tradition'**
  String get synArticleAncient;

  /// No description provided for @synArticleBeyondRomance.
  ///
  /// In en, this message translates to:
  /// **'Synastry beyond romance'**
  String get synArticleBeyondRomance;

  /// No description provided for @synArticleCautions.
  ///
  /// In en, this message translates to:
  /// **'How not to read synastry'**
  String get synArticleCautions;

  /// No description provided for @synHouseIn.
  ///
  /// In en, this message translates to:
  /// **'{body} in {name}\'s house {house}'**
  String synHouseIn(Object body, Object name, Object house);

  /// No description provided for @synOverlayIntro.
  ///
  /// In en, this message translates to:
  /// **'Two charts overlaid: the contacts say how they meet.'**
  String get synOverlayIntro;

  /// No description provided for @synUnavailable.
  ///
  /// In en, this message translates to:
  /// **'This technique needs both birth places.'**
  String get synUnavailable;

  /// No description provided for @synDavisonEnable.
  ///
  /// In en, this message translates to:
  /// **'Enable the Davison chart with the sparkle button above.'**
  String get synDavisonEnable;

  /// No description provided for @synElementFire.
  ///
  /// In en, this message translates to:
  /// **'Fire'**
  String get synElementFire;

  /// No description provided for @synElementEarth.
  ///
  /// In en, this message translates to:
  /// **'Earth'**
  String get synElementEarth;

  /// No description provided for @synElementAir.
  ///
  /// In en, this message translates to:
  /// **'Air'**
  String get synElementAir;

  /// No description provided for @synElementWater.
  ///
  /// In en, this message translates to:
  /// **'Water'**
  String get synElementWater;

  /// No description provided for @featCirclesOpenSynastrySuite.
  ///
  /// In en, this message translates to:
  /// **'Open Synastry suite'**
  String get featCirclesOpenSynastrySuite;

  /// No description provided for @shellToolSynastry.
  ///
  /// In en, this message translates to:
  /// **'Synastry suite'**
  String get shellToolSynastry;

  /// No description provided for @shellToolSynastrySub.
  ///
  /// In en, this message translates to:
  /// **'Read any pair: overlay, verdict, composite and Davison charts'**
  String get shellToolSynastrySub;

  /// No description provided for @kbReadingTab.
  ///
  /// In en, this message translates to:
  /// **'Reading list'**
  String get kbReadingTab;

  /// No description provided for @kbReadingTitle.
  ///
  /// In en, this message translates to:
  /// **'Reading list & channels'**
  String get kbReadingTitle;

  /// No description provided for @kbReadingIntro.
  ///
  /// In en, this message translates to:
  /// **'The modern books, podcasts and channels the knowledgebase cites most, grouped and linked to the creators\' own sites.'**
  String get kbReadingIntro;

  /// No description provided for @kbReadingOpen.
  ///
  /// In en, this message translates to:
  /// **'Open'**
  String get kbReadingOpen;

  /// No description provided for @kbReadingCopyLink.
  ///
  /// In en, this message translates to:
  /// **'Copy link'**
  String get kbReadingCopyLink;

  /// No description provided for @kbReadingCopied.
  ///
  /// In en, this message translates to:
  /// **'Link copied'**
  String get kbReadingCopied;

  /// No description provided for @kbReadingCitedIn.
  ///
  /// In en, this message translates to:
  /// **'Cited in {count, plural, one{1 article} other{{count} articles}}'**
  String kbReadingCitedIn(int count);

  /// No description provided for @kbReadingNotCounted.
  ///
  /// In en, this message translates to:
  /// **'Linked from individual articles'**
  String get kbReadingNotCounted;

  /// No description provided for @kbReadingLoadFailed.
  ///
  /// In en, this message translates to:
  /// **'The reading list could not be loaded.'**
  String get kbReadingLoadFailed;

  /// No description provided for @kbReadingGroupChannels.
  ///
  /// In en, this message translates to:
  /// **'Podcasts & channels'**
  String get kbReadingGroupChannels;

  /// No description provided for @kbReadingGroupBooks.
  ///
  /// In en, this message translates to:
  /// **'Modern books & authors'**
  String get kbReadingGroupBooks;

  /// No description provided for @kbReadingGroupClassical.
  ///
  /// In en, this message translates to:
  /// **'Classical texts & translations'**
  String get kbReadingGroupClassical;

  /// No description provided for @kbReadingGroupWeb.
  ///
  /// In en, this message translates to:
  /// **'Websites & research notes'**
  String get kbReadingGroupWeb;

  /// No description provided for @kbReadingGroupAcademic.
  ///
  /// In en, this message translates to:
  /// **'Astronomy references'**
  String get kbReadingGroupAcademic;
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
