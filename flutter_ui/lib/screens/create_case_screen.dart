import 'dart:async';
import 'dart:io';

import 'package:flutter/material.dart';
import '../widgets/knowledgebase_sheet.dart';

import '../utils/civil_time.dart';
import '../ffi_bridge.dart';
import '../l10n/parabola_l10n.dart';
import '../services/notification_bus_service.dart';
import '../services/platform_service.dart';
import '../services/user_location_service.dart';
import '../theme.dart';
import '../widgets/advanced_sidereal_options_dropdown.dart';
import '../widgets/contact_info_form.dart';
import '../widgets/globe_location_picker.dart';
import '../widgets/ios_chrome.dart';
import '../icons/parabola_icons.dart';

/// Formats an existing [CaseChartRecord] map into `/create_case` route arguments
/// so charts can be edited non-destructively from Case Workspace, Dashboard, or Chart View.
Map<String, dynamic> buildEditChartRouteArgs({
  required String caseId,
  String? caseTitle,
  required Map<String, dynamic> chartRecord,
}) {
  final precision = (chartRecord['datePrecision'] as String?) ?? 'exact_date';
  final timeType = ((chartRecord['timeType'] as String?) ?? 'EXACT').toUpperCase();
  final y = (chartRecord['year'] as num?)?.toInt();
  final m = (chartRecord['month'] as num?)?.toInt();
  final d = (chartRecord['day'] as num?)?.toInt();
  final rawTime = (chartRecord['timeStr'] as String?)?.trim() ?? '';
  String editDateStr = (chartRecord['editDateStr'] as String?) ?? '';
  if (editDateStr.isEmpty && y != null) {
    if (precision == 'year_only' || m == null) {
      editDateStr = '$y';
    } else if (precision == 'year_month' || d == null) {
      editDateStr = '$y-${m.toString().padLeft(2, '0')}';
    } else {
      final datePart =
          '$y-${m.toString().padLeft(2, '0')}-${d.toString().padLeft(2, '0')}';
      if (timeType == 'EXACT' && rawTime.isNotEmpty) {
        final hhmm = rawTime.length >= 5 ? rawTime.substring(0, 5) : rawTime;
        editDateStr = '$datePart $hhmm';
      } else {
        editDateStr = datePart;
      }
    }
  }
  final role = ((chartRecord['role'] as String?) ?? 'natal').toLowerCase();
  return <String, dynamic>{
    'caseId': caseId,
    'caseTitle': ?caseTitle,
    if (chartRecord['id'] != null) 'chartId': chartRecord['id'],
    if (chartRecord['label'] != null) 'label': chartRecord['label'],
    'role': role,
    'type': role == 'event' ? 'event' : 'natal',
    if (chartRecord['subjectDesignation'] != null)
      'subjectDesignation': chartRecord['subjectDesignation'],
    if (chartRecord['alertsOptIn'] != null)
      'alertsOptIn': chartRecord['alertsOptIn'],
    if (chartRecord['contactInfo'] is Map)
      'contactInfo': chartRecord['contactInfo'],
    if (chartRecord['pronouns'] != null) 'pronouns': chartRecord['pronouns'],
    'datePrecision': precision,
    'timeType': timeType,
    if (editDateStr.isNotEmpty) 'editDateStr': editDateStr,
    if ((chartRecord['locationName'] as String?)?.isNotEmpty == true)
      'location': chartRecord['locationName'],
    if (chartRecord['location'] != null &&
        (chartRecord['locationName'] as String?)?.isNotEmpty != true)
      'location': chartRecord['location'],
    if (chartRecord['lat'] is num) 'lat': (chartRecord['lat'] as num).toDouble(),
    if (chartRecord['lon'] is num) 'lon': (chartRecord['lon'] as num).toDouble(),
    if (chartRecord['timezone'] != null) 'timezone': chartRecord['timezone'],
    if (chartRecord['hsys'] != null) 'hsys': chartRecord['hsys'],
    if (chartRecord['siderealAyanamsa'] != null)
      'siderealAyanamsa': chartRecord['siderealAyanamsa'],
    if (chartRecord['zodiacMode'] != null) 'zodiacMode': chartRecord['zodiacMode'],
    if (chartRecord['siderealConfig'] is Map)
      'siderealConfig': chartRecord['siderealConfig'],
    if (chartRecord['receivedSettings'] is Map)
      'receivedSettings': chartRecord['receivedSettings'],
    if (chartRecord['preferUserDefaults'] != null)
      'preferUserDefaults': chartRecord['preferUserDefaults'],
    if (chartRecord['settingsSourceLabel'] != null)
      'settingsSourceLabel': chartRecord['settingsSourceLabel'],
    if (chartRecord['sourceFormat'] != null)
      'sourceFormat': chartRecord['sourceFormat'],
  };
}

class CreateCaseScreen extends StatefulWidget {
  const CreateCaseScreen({super.key});

  @override
  State<CreateCaseScreen> createState() => _CreateCaseScreenState();
}

class _CreateCaseScreenState extends State<CreateCaseScreen> {
  final TextEditingController _nameController = TextEditingController();
  final TextEditingController _pronounsController = TextEditingController();
  final TextEditingController _dateController = TextEditingController();
  final TextEditingController _locationController = TextEditingController();

  final FocusNode _nameFocus = FocusNode();
  final FocusNode _pronounsFocus = FocusNode();
  final FocusNode _dateFocus = FocusNode();
  final FocusNode _locationFocus = FocusNode();

  bool _saving = false;
  String? _editFolderName;
  String? _targetCaseId;
  String? _targetCaseTitle;
  String? _editChartId;
  bool _editAdHoc = false;
  Map<String, dynamic>? _preservedReceivedSettings;
  bool? _preservedPreferUserDefaults;
  String? _preservedSettingsSourceLabel;
  String? _preservedSourceFormat;
  String _caseType = 'natal'; // natal | event | relationship | investigation
  String _chartRole = 'natal'; // natal | partner | event | transit | horary | year_profile
  String _subjectDesignation = 'personal'; // self | personal | client | event
  bool _alertsOptIn = false;
  bool _contactExpanded = false;
  ContactsCapabilities _contactsCaps = const ContactsCapabilities();

  final ContactInfoFormController _contactCtrl = ContactInfoFormController();

  String _datePrecision = 'exact_date'; // exact_date | year_month | year_only
  String _timeType = 'EXACT'; // EXACT, SUNRISE, NOON, UNKNOWN
  String _hsys = 'W';
  bool _createEmptyCase = false;
  String _zodiac = 'tropical'; // tropical | sidereal | actual_sky
  bool _tropicalChosen = false;
  bool get _sidereal => _zodiac == 'sidereal';

  /// Saved with the chart when its zodiac is not simply the default one.
  String? get _ownZodiac =>
      _zodiac == 'actual_sky' || (_zodiac == 'tropical' && _tropicalChosen) ? _zodiac : null;
  int _ayanamsaId = 1;
  Map<String, dynamic>? _siderealConfig;
  Map<String, dynamic>? _siderealCatalog;
  bool _argsLoaded = false;
  bool _hasUnsavedEdits = false;
  bool _applyingInitialArgs = false;
  bool _userEditedLocation = false;
  bool _hasCaseRecentLocation = false;
  bool _busy = false;

  // Live city autocomplete state
  Timer? _cityDebounce;
  List<Map<String, dynamic>> _citySuggestions = const [];
  bool _cityNoMatch = false;
  Map<String, dynamic>? _selectedCity;
  bool _suppressCitySearch = false;

  // Inline validation: errors render under the field (not in a snackbar), so
  // the user sees exactly what to fix while the form stays on screen.
  String? _dateError;
  String? _locationError;

  bool get _isEditing =>
      _editFolderName != null || _editChartId != null || _editAdHoc;
  bool get _isEditingChart => _editChartId != null || _editAdHoc;
  bool get _isInCaseChartFlow => _targetCaseId != null;
  bool get _isAddingToCase => _targetCaseId != null && _editChartId == null;

  @override
  void initState() {
    super.initState();
    for (final ctrl in [
      _nameController,
      _pronounsController,
      _dateController,
      _locationController,
    ]) {
      ctrl.addListener(_markUnsavedEdit);
    }
    UserLocationService.instance.addListener(_onUserLocationUpdated);
    UserLocationService.instance.ensureDetected();
    ParabolaPlatformService.instance.getContactsCapabilities().then((caps) {
      if (mounted) setState(() => _contactsCaps = caps);
    });
  }

  void _onUserLocationUpdated() {
    if (!mounted ||
        _isEditing ||
        _hasCaseRecentLocation ||
        _userEditedLocation ||
        _locationController.text.trim().isNotEmpty) {
      return;
    }
    final locSvc = UserLocationService.instance;
    if (!locSvc.hasDetectedLocation) return;
    _applyCityPrefillWithoutDirty(locSvc.currentLocation.toCityMap());
    if (mounted) setState(() {});
  }

  void _applyCityPrefillWithoutDirty(Map<String, dynamic> cityMap) {
    final prevApplying = _applyingInitialArgs;
    _applyingInitialArgs = true;
    _suppressCitySearch = true;
    _selectedCity = Map<String, dynamic>.from(cityMap);
    _locationController.text = (cityMap['name'] as String?) ?? '';
    _applyingInitialArgs = prevApplying;
  }

  void _markUnsavedEdit() {
    if (_applyingInitialArgs || _saving || _hasUnsavedEdits) return;
    if (mounted) {
      setState(() => _hasUnsavedEdits = true);
    } else {
      _hasUnsavedEdits = true;
    }
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_argsLoaded) return;
    _argsLoaded = true;
    _applyingInitialArgs = true;
    final defs = AppThemeController.instance.defaultChartSettings;
    _hsys = defs.houseSystem;
    _timeType = defs.defaultTimePrecision;
    _zodiac = const {'sidereal', 'actual_sky'}.contains(defs.zodiacMode)
        ? defs.zodiacMode
        : 'tropical';
    _ayanamsaId = defs.siderealAyanamsa ?? 1;

    final args = ModalRoute.of(context)?.settings.arguments;
    if (args is Map) {
      _editFolderName = args['folderName'] as String?;
      _targetCaseId = args['caseId'] as String?;
      _targetCaseTitle = args['caseTitle'] as String?;
      _editChartId = args['chartId'] as String?;
      _editAdHoc = args['editAdHoc'] == true;
      if (args['receivedSettings'] is Map) {
        _preservedReceivedSettings =
            (args['receivedSettings'] as Map).cast<String, dynamic>();
      }
      if (args['preferUserDefaults'] is bool) {
        _preservedPreferUserDefaults = args['preferUserDefaults'] as bool;
      }
      _preservedSettingsSourceLabel = args['settingsSourceLabel'] as String?;
      _preservedSourceFormat = args['sourceFormat'] as String?;
      _caseType = (args['type'] as String?) ?? 'natal';
      _chartRole = (args['role'] as String?) ?? (_isEventLike ? 'event' : 'natal');
      final rawDesig = (args['subjectDesignation'] as String?)?.trim().toLowerCase();
      if (rawDesig != null && rawDesig.isNotEmpty) {
        _subjectDesignation = rawDesig;
      } else {
        _subjectDesignation =
            (_isEventLike || _chartRole == 'event' || _chartRole == 'transit')
                ? 'event'
                : 'personal';
      }
      _alertsOptIn = args['alertsOptIn'] == true || _subjectDesignation == 'self';
      if (args['contactInfo'] is Map) {
        final ci = ChartContactInfo.fromJson(
          (args['contactInfo'] as Map).cast<String, dynamic>(),
        );
        _contactCtrl.populateFrom(ci);
        if (!ci.isEmpty) _contactExpanded = true;
      }
      _datePrecision = (args['datePrecision'] as String?) ?? 'exact_date';
      if (args['timeType'] is String) {
        _timeType = (args['timeType'] as String).toUpperCase();
      }
      if (args['hsys'] is String && (args['hsys'] as String).trim().isNotEmpty) {
        _hsys = (args['hsys'] as String).trim().toUpperCase();
      }
      _nameController.text = (args['label'] as String?) ?? '';
      _pronounsController.text = (args['pronouns'] as String?) ?? '';
      _dateController.text = (args['editDateStr'] as String?) ?? '';
      _locationController.text = (args['location'] as String?) ?? '';
      if (args['lat'] is num && args['lon'] is num) {
        _suppressCitySearch = true;
        _selectedCity = <String, dynamic>{
          'name': _locationController.text.trim(),
          'lat': (args['lat'] as num).toDouble(),
          'lon': (args['lon'] as num).toDouble(),
          'timezone': (args['timezone'] as String?) ?? 'UTC',
        };
      }
      if (args['zodiacMode'] is String) {
        _zodiac = args['zodiacMode'] as String;
        _tropicalChosen = _zodiac == 'tropical';
      } else if (args['siderealAyanamsa'] is num) {
        _zodiac = 'sidereal';
        _ayanamsaId = (args['siderealAyanamsa'] as num).toInt();
      } else if (_sidereal &&
          (_editFolderName != null || _editChartId != null || _editAdHoc)) {
        _zodiac = 'tropical';
      }
      if (args['siderealConfig'] is Map) {
        _zodiac = 'sidereal';
        _siderealConfig =
            (args['siderealConfig'] as Map).cast<String, dynamic>();
      }
    }

    if (!_isEditing && _locationController.text.trim().isEmpty) {
      Map<String, dynamic>? caseLoc;
      if (_isAddingToCase) {
        if (args is Map && args['caseRecentLocation'] is Map) {
          caseLoc = (args['caseRecentLocation'] as Map).cast<String, dynamic>();
        } else if (ParabolaBridge.isAvailable &&
            (!Platform.environment.containsKey('FLUTTER_TEST') ||
                Platform.environment.containsKey('PARABOLA_VAULT_DIR'))) {
          try {
            final cDetail = ParabolaBridge().getCase(_targetCaseId!);
            caseLoc = UserLocationService.mostRecentChartLocationInCase(
              (cDetail?['charts'] as List?) ?? const [],
            );
          } catch (_) {}
        }
      }
      if (caseLoc != null) {
        _hasCaseRecentLocation = true;
        _applyCityPrefillWithoutDirty(caseLoc);
      } else {
        // Ensure location detection has run so new charts default to the
        // user's current location (or their manual override if set).
        // Don't await — didChangeDependencies is synchronous. Detection
        // results are cached and applied on the next build.
        UserLocationService.instance.ensureDetected(
          forceRefresh: false,
          promptPermission: true,
        );
        // Release the initial-args flag before any early return. Leaving it set
        // would silence every controller listener, so the unsaved-changes
        // guard (PopScope canPop) would never arm for a new chart.
        _applyingInitialArgs = false;
        if (!mounted) return;
        final loc = UserLocationService.instance.currentLocation;
        if (!loc.isFallback && _locationController.text.trim().isEmpty) {
          _applyCityPrefillWithoutDirty(loc.toCityMap());
        }
      }
    }
    _applyingInitialArgs = false;
    if (ParabolaBridge.isAvailable) {
      try {
        _siderealCatalog = ParabolaBridge().getSiderealCatalog();
      } catch (_) {}
    }
  }

  @override
  void dispose() {
    UserLocationService.instance.removeListener(_onUserLocationUpdated);
    _cityDebounce?.cancel();
    _nameFocus.dispose();
    _pronounsFocus.dispose();
    _dateFocus.dispose();
    _locationFocus.dispose();
    _nameController.dispose();
    _pronounsController.dispose();
    _dateController.dispose();
    _locationController.dispose();
    _contactCtrl.dispose();
    super.dispose();
  }

  void _onLocationChanged(String value) {
    if (_suppressCitySearch) {
      _suppressCitySearch = false;
      return;
    }
    _userEditedLocation = true;
    _selectedCity = null;
    if (_locationError != null) {
      setState(() => _locationError = null);
    }
    _cityDebounce?.cancel();
    final trimmed = value.trim();
    if (trimmed.length < 2) {
      setState(() {
        _citySuggestions = const [];
        _cityNoMatch = false;
      });
      return;
    }
    _cityDebounce = Timer(const Duration(milliseconds: 160), () {
      if (!mounted || !ParabolaBridge.isAvailable) return;
      final hits = ParabolaBridge().searchCities(trimmed, limit: 10);
      if (mounted) {
        setState(() {
          _citySuggestions = hits;
          _cityNoMatch = hits.isEmpty;
        });
      }
    });
  }

  Future<void> _pickOnGlobe() async {
    final sel = _selectedCity;
    final picked = await showGlobeLocationPicker(
      context,
      initialLat: (sel?['lat'] as num?)?.toDouble(),
      initialLon: (sel?['lon'] as num?)?.toDouble(),
      query: sel == null ? _locationController.text.trim() : null,
    );
    if (picked == null || !mounted) return;
    _userEditedLocation = true;
    _cityNoMatch = false;
    _selectCity(picked.toCityMap());
  }

  void _selectCity(Map<String, dynamic> city) {
    final name = city['name'] as String? ?? '';
    final admin1 = city['admin1'] as String? ?? '';
    final country = city['country'] as String? ?? '';
    final display = [
      name,
      if (admin1.isNotEmpty) admin1,
      if (country.isNotEmpty) country,
    ].join(', ');
    _suppressCitySearch = true;
    _locationController.text = display;
    _locationController.selection =
        TextSelection.collapsed(offset: display.length);
    setState(() {
      _selectedCity = city;
      _citySuggestions = const [];
      _locationError = null;
    });
  }

  /// Detects (or re-detects) the user's current location and applies it to the
  /// location field. Respects any manual override the user has set in settings.
  Future<void> _useCurrentLocation() async {
    setState(() => _locationError = null);
    final loc = await UserLocationService.instance.ensureDetected(
      forceRefresh: true,
      promptPermission: true,
    );
    if (!mounted) return;
    if (loc.isFallback) {
      setState(() {
        _locationError = l10nOf(context).caseCreateLocationDetectFailed;
      });
      return;
    }
    _suppressCitySearch = true;
    _selectedCity = loc.toCityMap();
    _locationController.text = loc.locationName;
    _locationController.selection =
        TextSelection.collapsed(offset: loc.locationName.length);
    setState(() {
      _citySuggestions = const [];
      _locationError = null;
      _userEditedLocation = false;
      _hasCaseRecentLocation = false;
    });
  }

  Future<void> _pickDate() async {
    final initial = _parseLocalDateTime(_dateController.text) ?? DateTime.now();
    final picked = await showDatePicker(
      context: context,
      initialDate: DateTime(initial.year, initial.month, initial.day),
      firstDate: DateTime(1800),
      lastDate: DateTime(2200),
    );
    if (picked == null || !mounted) return;
    final prev = _parseLocalDateTime(_dateController.text);
    final hh = prev?.hour ?? 12;
    final mm = prev?.minute ?? 0;
    final ss = prev?.second ?? 0;
    // Civilian text ("Jul 14, 1998 6:12 PM") that reads back the same way.
    if (_timeType == 'EXACT' && ss != 0) {
      final base = '${picked.year.toString().padLeft(4, '0')}-${picked.month.toString().padLeft(2, '0')}-${picked.day.toString().padLeft(2, '0')} '
          '${hh.toString().padLeft(2, '0')}:${mm.toString().padLeft(2, '0')}';
      _dateController.text = '$base:${ss.toString().padLeft(2, '0')}';
    } else {
      _dateController.text = formatDateTimeForField(
          DateTime.utc(picked.year, picked.month, picked.day, hh, mm),
          withTime: _timeType == 'EXACT');
    }
    setState(() => _dateError = _validateDateText(_dateController.text));
  }

  Future<void> _pickTime() async {
    final prev = _parseLocalDateTime(_dateController.text) ?? DateTime.now();
    final picked = await showTimePicker(
      context: context,
      initialTime: TimeOfDay(hour: prev.hour, minute: prev.minute),
    );
    if (picked == null || !mounted) return;
    setState(() {
      _timeType = 'EXACT';
      _dateError = null;
    });
    _dateController.text = formatDateTimeForField(DateTime.utc(
        prev.year, prev.month, prev.day, picked.hour, picked.minute));
    setState(() => _dateError = _validateDateText(_dateController.text));
  }

  String get _caseCategory {
    switch (_caseType) {
      case 'natal':
        return 'person';
      case 'celebrity':
        return 'celebrity';
      case 'event':
        return 'event';
      case 'relationship':
        return 'relationship';
      case 'investigation':
        return 'investigation';
      case 'family':
        return 'family';
      case 'election':
        return 'election';
      default:
        return 'person';
    }
  }

  /// Election charts are event charts whose moment was chosen, not observed.
  bool get _isEventLike => _caseType == 'event' || _caseType == 'election';

  String get _effectiveRole {
    if (_isInCaseChartFlow) return _chartRole;
    if (_editAdHoc) return _chartRole;
    if (_datePrecision == 'year_only') return 'year_profile';
    return _isEventLike ? 'event' : 'natal';
  }

  Future<void> _handleBackWithUnsavedCheck() async {
    final discard = await confirmDestructiveAction(
      context,
      title: l10nOf(context).caseDocDiscardTitle,
      message: l10nOf(context).caseCreateDiscardMessage,
      confirmLabel: l10nOf(context).caseCreateDiscardConfirm,
      isPermanent: true,
    );
    if (!discard || !mounted) return;
    setState(() => _hasUnsavedEdits = false);
    Navigator.of(context).pop();
  }

  @override
  Widget build(BuildContext context) {
    // At large text sizes two type chips no longer fit on one line; switch the
    // 2-up grid to an intrinsic-width Wrap so labels stay whole instead of
    // overflowing or truncating.
    final largeText = MediaQuery.textScalerOf(context).scale(11) > 14.0;
    final l10n = l10nOf(context);
    final screenTitle = _isEditingChart
        ? l10n.chartEditScreenTitle
        : (_isAddingToCase
            ? l10n.chartAddToCaseTitle(_targetCaseTitle ?? 'CASE')
            : (_isEditing ? l10n.caseEditTitle : l10n.caseNewTitle));

    return PopScope(
      canPop: !_hasUnsavedEdits || _saving,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop && !_saving && _hasUnsavedEdits) {
          _handleBackWithUnsavedCheck();
        }
      },
      child: Scaffold(
      appBar: AppBar(
        title: Text(screenTitle),
        actions: const [LanguageQuickToggleButton()],
      ),
      body: KeyboardAvoidingWrapper(
        child: Padding(
          padding: const EdgeInsets.all(24.0),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(
                _isEditingChart
                    ? l10n.chartEditDataHeading
                    : (_isAddingToCase
                        ? l10n.caseCreateAddChartHeading
                        : (_isEventLike
                            ? l10n.chartEnterEventDataHeading
                            : l10n.chartEnterBirthDataHeading)),
                textAlign: TextAlign.center,
                style: TextStyle(
                  color: AppTheme.text,
                  fontSize: 22,
                  fontWeight: FontWeight.w800,
                  letterSpacing: 2,
                ),
              ),
              const SizedBox(height: 24),

              if (!_isInCaseChartFlow && !_editAdHoc) ...[
                // Case type selector (Natal / Event / Relationship / Investigation)
                _sectionLabel(l10n.caseCreateCaseTypeSection),
                const SizedBox(height: 8),
                if (largeText)
                  Wrap(
                    spacing: 12,
                    runSpacing: 8,
                    children: [
                      _typeChip('natal', l10n.caseCreateTypeNatal, PIcons.person_outline,
                          expand: false),
                      _typeChip('celebrity', l10n.caseCreateTypeCelebrity, PIcons.star_rounded,
                          expand: false),
                      _typeChip('event', l10n.caseCreateTypeEvent, PIcons.event_note_outlined,
                          expand: false),
                      _typeChip('election', l10n.caseCreateTypeElection,
                          PIcons.event_available_rounded,
                          expand: false),
                      _typeChip('relationship', l10n.caseCreateTypeRelationship,
                          PIcons.people_outline_rounded,
                          expand: false),
                      _typeChip('investigation', l10n.caseCreateTypeInvestigation,
                          PIcons.folder_special_outlined,
                          expand: false),
                      _typeChip('family', l10n.caseCreateTypeFamily, PIcons.account_tree_rounded,
                          expand: false),
                    ],
                  )
                else ...[
                  Row(
                    children: [
                      _typeChip('natal', l10n.caseCreateTypeNatal, PIcons.person_outline),
                      const SizedBox(width: 12),
                      _typeChip('celebrity', l10n.caseCreateTypeCelebrity, PIcons.star_rounded),
                    ],
                  ),
                  const SizedBox(height: 8),
                  Row(
                    children: [
                      _typeChip('event', l10n.caseCreateTypeEvent, PIcons.event_note_outlined),
                      const SizedBox(width: 12),
                      _typeChip('relationship', l10n.caseCreateTypeRelationship,
                          PIcons.people_outline_rounded),
                    ],
                  ),
                  const SizedBox(height: 8),
                  Row(
                    children: [
                      _typeChip('investigation', l10n.caseCreateTypeInvestigation,
                          PIcons.folder_special_outlined),
                      const SizedBox(width: 12),
                      _typeChip('election', l10n.caseCreateTypeElection,
                          PIcons.event_available_rounded),
                    ],
                  ),
                  const SizedBox(height: 8),
                  Row(
                    children: [
                      _typeChip('family', l10n.caseCreateTypeFamily, PIcons.account_tree_rounded),
                      const SizedBox(width: 12),
                      const Spacer(),
                    ],
                  ),
                ],
                const SizedBox(height: 20),
              ] else ...[
                _sectionLabel(l10n.caseCreateChartRoleSection),
                const SizedBox(height: 8),
                Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: [
                    for (final role in [
                      ('natal', l10n.caseCreateRoleNatal),
                      ('partner', l10n.caseCreateRolePartner),
                      ('event', l10n.caseCreateRoleEvent),
                      ('transit', l10n.caseCreateRoleTransit),
                      ('year_profile', l10n.caseCreateRoleYearProfile),
                    ])
                      ChoiceChip(
                        label: Text(
                          role.$2,
                          style: TextStyle(
                            color: _chartRole == role.$1
                                ? Colors.white
                                : AppTheme.textMuted,
                            fontSize: 12,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                        selected: _chartRole == role.$1,
                        selectedColor: AppTheme.primary,
                        backgroundColor: AppTheme.surface,
                        side: BorderSide(
                          color: _chartRole == role.$1
                              ? AppTheme.primary
                              : AppTheme.border,
                        ),
                        onSelected: (_) => setState(() {
                          _chartRole = role.$1;
                          if (role.$1 == 'year_profile') {
                            _datePrecision = 'year_only';
                          }
                        }),
                      ),
                  ],
                ),
                const SizedBox(height: 16),
              ],

              _buildInputGroup(
                _isInCaseChartFlow || _editAdHoc
                    ? l10n.chartLabelField.replaceAll(' *', '')
                    : (_caseType == 'election'
                        ? l10n.caseCreateElectionTitle
                        : _isEventLike
                            ? l10n.caseCreateEventTitle
                            : l10n.caseCreateNativeName),
                _isInCaseChartFlow || _editAdHoc
                    ? l10n.caseCreateChartLabelHint
                    : (_caseType == 'election'
                        ? l10n.caseCreateElectionHint
                        : _isEventLike
                        ? l10n.caseCreateEventHint
                        : l10n.caseCreateNameHint),
                _nameController,
                groupKey: const ValueKey('group_name'),
                focusNode: _nameFocus,
              ),
              const SizedBox(height: 16),

              if ((_caseType == 'natal' || _caseType == 'celebrity') && !_isAddingToCase) ...[
                _buildInputGroup(
                  l10n.caseCreatePronounsLabel,
                  l10n.caseCreatePronounsHint,
                  _pronounsController,
                  groupKey: const ValueKey('group_pronouns'),
                  focusNode: _pronounsFocus,
                ),
                const SizedBox(height: 16),
              ],

              if (!_createEmptyCase) ...[
                _sectionLabel(l10n.caseCreateDesignationSection),
                const SizedBox(height: 8),
                SubjectDesignationPicker(
                  chipKeyPrefix: 'designation_chip_',
                  spacing: 8,
                  selectedDesignation: _subjectDesignation,
                  onSelected: (desig) => setState(() {
                    _subjectDesignation = desig;
                    _alertsOptIn = desig == 'self';
                    _hasUnsavedEdits = true;
                  }),
                ),
                const SizedBox(height: 8),
                Material(
                  color: AppTheme.surface,
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(10),
                    side: BorderSide(color: AppTheme.border),
                  ),
                  child: SwitchListTile.adaptive(
                    key: const Key('create_chart_alerts_switch'),
                    dense: true,
                    title: Text(
                      _subjectDesignation == 'self'
                          ? l10n.caseCreateAlertsSelf
                          : _subjectDesignation == 'client'
                              ? l10n.caseCreateAlertsClient
                              : l10n.caseCreateAlertsOther,
                      style: TextStyle(
                        color: AppTheme.text,
                        fontSize: 12,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                    value: _alertsOptIn,
                    activeColor: AppTheme.secondary,
                    onChanged: (v) => setState(() {
                      _alertsOptIn = v;
                      _hasUnsavedEdits = true;
                    }),
                  ),
                ),
                const SizedBox(height: 12),
                if (_subjectDesignation != 'event') ...[
                  Material(
                    color: AppTheme.surface,
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(12),
                      side: BorderSide(color: AppTheme.border),
                    ),
                    child: ExpansionTile(
                      key: const Key('create_contact_expansion'),
                      initiallyExpanded: _contactExpanded,
                      onExpansionChanged: (v) =>
                          setState(() => _contactExpanded = v),
                      title: Text(
                        l10n.caseCreateContactSection,
                        style: TextStyle(
                          color: AppTheme.secondary,
                          fontSize: 11.5,
                          fontWeight: FontWeight.w800,
                          letterSpacing: 1.0,
                        ),
                      ),
                      subtitle: Text(
                        l10n.caseCreateContactSubtitle,
                        style: TextStyle(
                          color: AppTheme.textMuted,
                          fontSize: 11,
                        ),
                      ),
                      childrenPadding:
                          const EdgeInsets.fromLTRB(14, 0, 14, 14),
                      children: [
                        Wrap(
                          spacing: 8,
                          runSpacing: 8,
                          children: [
                            if (_contactsCaps.canImport)
                              OutlinedButton.icon(
                                key: const Key('create_import_os_contact_btn'),
                                onPressed: _importFromSystemContacts,
                                icon: const Icon(PIcons.contacts_outlined,
                                    size: 16),
                                label: Text(l10n.caseCreateImportOsContacts),
                              ),
                            OutlinedButton.icon(
                              key: const Key('create_import_vcf_btn'),
                              onPressed: _importFromVCardFile,
                              icon: const Icon(PIcons.contact_page_outlined,
                                  size: 16),
                              label: Text(l10n.caseCreateImportVcf),
                            ),
                          ],
                        ),
                        const SizedBox(height: 10),
                        ContactInfoFormFields(
                          controller: _contactCtrl,
                          compactStyle: true,
                          fullNameLabel: l10n.caseCreateFullContactName,
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(height: 16),
                ],
              ],

              if (!_isAddingToCase && !_isEditing) ...[
                Material(
                  color: AppTheme.surface,
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(10),
                    side: BorderSide(color: AppTheme.border),
                  ),
                  child: SwitchListTile.adaptive(
                    dense: true,
                    title: Text(
                      l10n.caseCreateEmptyFolder,
                      style: TextStyle(
                        color: AppTheme.text,
                        fontSize: 12,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                    value: _createEmptyCase,
                    activeColor: AppTheme.secondary,
                    onChanged: (v) => setState(() {
                      _createEmptyCase = v;
                      _hasUnsavedEdits = true;
                    }),
                  ),
                ),
                const SizedBox(height: 16),
              ],

              if (!_createEmptyCase) ...[
                // Date precision selector
                _sectionLabel(l10n.caseCreateDatePrecisionSection),
                const SizedBox(height: 8),
                Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: [
                    _datePrecisionChip('exact_date', l10n.caseCreateDateFull),
                    _datePrecisionChip('year_month', l10n.caseCreateDateYearMonth),
                    _datePrecisionChip('year_only', l10n.caseCreateDateYearOnly),
                  ],
                ),
                const SizedBox(height: 16),

                if (_datePrecision == 'exact_date') ...[
                  // Time precision selector
                  _sectionLabel(l10n.caseCreateTimePrecisionSection),
                  const SizedBox(height: 8),
                  Wrap(
                    spacing: 8,
                    runSpacing: 8,
                    children: [
                      _precisionChip('EXACT', l10n.caseCreateTimeExact),
                      _precisionChip('SUNRISE', l10n.caseCreateTimeSunrise),
                      _precisionChip('NOON', l10n.caseCreateTimeNoon),
                      _precisionChip('UNKNOWN', l10n.caseCreateTimeUnknown),
                    ],
                  ),
                  const SizedBox(height: 16),
                ],

                // Date & Time input with picker buttons
                _sectionLabel(_datePrecision == 'year_only'
                    ? l10n.caseCreateYearSection
                    : (_datePrecision == 'year_month'
                        ? l10n.caseCreateYearMonthSection
                        : l10n.caseCreateLocalDateTimeSection)),
                const SizedBox(height: 8),
                Row(
                  children: [
                    Expanded(
                      child: TextField(
                        key: const ValueKey('field_date'),
                        focusNode: _dateFocus,
                        controller: _dateController,
                        style: TextStyle(color: AppTheme.text, fontSize: 16),
                        onChanged: (value) => setState(() {
                          _dateError = _validateDateText(value);
                        }),
                        decoration: _inputDecoration(
                          _datePrecision == 'year_only'
                              ? l10n.caseCreateYearHint
                              : (_datePrecision == 'year_month'
                                  ? l10n.caseCreateMonthHint
                                  : (_timeType == 'EXACT'
                                      ? l10n.caseCreateDateTimeHint
                                      : l10n.caseCreateDateHint)),
                          errorText: _dateError,
                          helperText: _dateError == null ? _dateReadAs() : null,
                        ),
                      ),
                    ),
                    if (_datePrecision == 'exact_date') ...[
                      const SizedBox(width: 8),
                      _pickerButton(
                        icon: PIcons.calendar_today_rounded,
                        tooltip: l10n.caseCreatePickDate,
                        onTap: _pickDate,
                      ),
                      const SizedBox(width: 6),
                      _pickerButton(
                        icon: PIcons.access_time_rounded,
                        tooltip: l10n.caseCreatePickTime,
                        onTap: _pickTime,
                      ),
                    ],
                  ],
                ),
                const SizedBox(height: 16),

                // Location field (optional) + Live Autocomplete Dropdown
                _sectionLabel(l10n.caseCreateLocationSection),
                const SizedBox(height: 8),
                ValueListenableBuilder<TextEditingValue>(
                  valueListenable: _locationController,
                  builder: (context, value, _) {
                    return TextField(
                      key: const ValueKey('field_location'),
                      focusNode: _locationFocus,
                      controller: _locationController,
                      onChanged: _onLocationChanged,
                      style: TextStyle(color: AppTheme.text, fontSize: 16),
                      decoration: _inputDecoration(
                              l10n.caseCreateLocationHint,
                              errorText: _locationError)
                          .copyWith(
                        suffixIcon: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            IconButton(
                              key: const Key('create_case_detect_location_btn'),
                              tooltip: l10n.caseCreateDetectLocationTooltip,
                              icon: Icon(PIcons.my_location_rounded,
                                  color: AppTheme.secondary, size: 17),
                              onPressed: () async {
                                final loc = await UserLocationService.instance
                                    .ensureDetected(
                                  forceRefresh: true,
                                  promptPermission: true,
                                );
                                if (!mounted || loc.isFallback) return;
                                setState(() {
                                  _userEditedLocation = false;
                                  _hasCaseRecentLocation = false;
                                  _suppressCitySearch = true;
                                  _selectedCity = loc.toCityMap();
                                  _locationController.text = loc.locationName;
                                  _citySuggestions = const [];
                                  _locationError = null;
                                });
                              },
                            ),
                            IconButton(
                              key: const Key('create_case_globe_btn'),
                              tooltip: l10n.globePickerButtonTooltip,
                              icon: Icon(PIcons.public,
                                  color: AppTheme.secondary, size: 17),
                              onPressed: _pickOnGlobe,
                            ),
                            if (_selectedCity != null)
                              Padding(
                                padding: const EdgeInsets.only(right: 6),
                                child: Icon(PIcons.check_circle,
                                    color: AppTheme.success, size: 18),
                              )
                            else if (value.text.isNotEmpty)
                              IconButton(
                                tooltip: l10n.caseCreateClearLocationTooltip,
                                icon: Icon(PIcons.clear,
                                    color: AppTheme.textMuted, size: 18),
                                onPressed: () {
                                  _userEditedLocation = true;
                                  _locationController.clear();
                                  setState(() {
                                    _selectedCity = null;
                                    _citySuggestions = const [];
                                    _locationError = null;
                                  });
                                },
                              ),
                          ],
                        ),
                      ),
                    );
                  },
                ),
                if (_citySuggestions.isNotEmpty) ...[
                  const SizedBox(height: 6),
                  ConstrainedBox(
                    constraints: const BoxConstraints(maxHeight: 220),
                    child: Material(
                      color: AppTheme.surfaceHighlight,
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(10),
                        side: BorderSide(color: AppTheme.primary.withValues(alpha: 0.5)),
                      ),
                      clipBehavior: Clip.antiAlias,
                      child: SingleChildScrollView(
                        child: Column(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            for (int index = 0;
                                index < _citySuggestions.length;
                                index++) ...[
                              if (index > 0)
                                Divider(height: 1, color: AppTheme.border),
                              Builder(
                                builder: (context) {
                                  final c = _citySuggestions[index];
                                  final title = [
                                    c['name'] ?? '',
                                    if ((c['admin1'] as String? ?? '').isNotEmpty)
                                      c['admin1'],
                                    if ((c['country'] as String? ?? '').isNotEmpty)
                                      c['country'],
                                  ].join(', ');
                                  final tz = c['timezone'] as String? ?? 'UTC';
                                  final lat = (c['lat'] as num).toDouble();
                                  final lon = (c['lon'] as num).toDouble();
                                  return ListTile(
                                    dense: true,
                                    title: Text(
                                      title,
                                      style: TextStyle(
                                        color: AppTheme.text,
                                        fontSize: 13,
                                        fontWeight: FontWeight.w600,
                                      ),
                                    ),
                                    subtitle: Text(
                                      '$tz • ${lat.toStringAsFixed(2)}°, ${lon.toStringAsFixed(2)}°',
                                      style: TextStyle(
                                        color: AppTheme.textMuted,
                                        fontSize: 11,
                                      ),
                                    ),
                                    onTap: () => _selectCity(c),
                                  );
                                },
                              ),
                            ],
                          ],
                        ),
                      ),
                    ),
                  ),
                ],
                if (_selectedCity == null &&
                    (_locationError != null || _cityNoMatch))
                  Align(
                    alignment: AlignmentDirectional.centerStart,
                    child: TextButton.icon(
                      key: const Key('create_case_pick_on_globe'),
                      onPressed: _pickOnGlobe,
                      icon: Icon(PIcons.public, size: 16),
                      label: Text(l10n.globePickerAction),
                    ),
                  ),
                const SizedBox(height: 8),
                if (!_isEditing && !_isAddingToCase) ...[
                  // Prominent "Use My Current Location" button when creating
                  // a brand-new chart (not adding to a case or editing).
                  OutlinedButton.icon(
                    key: const Key('create_case_use_current_location_btn'),
                    onPressed: _busy ? null : _useCurrentLocation,
                    icon: Icon(
                      UserLocationService.instance.hasManualOverride
                          ? PIcons.my_location_rounded
                          : PIcons.my_location_rounded,
                      size: 17,
                      color: UserLocationService.instance.hasManualOverride
                          ? AppTheme.success
                          : AppTheme.secondary,
                    ),
                    label: Text(
                      UserLocationService.instance.hasManualOverride
                          ? l10n.caseCreateUseManualLocation(
                              '${_selectedCity != null ? _selectedCity!['name'] : l10n.caseCreateManualLocationSet}')
                          : l10n.caseCreateUseCurrentLocation,
                      overflow: TextOverflow.ellipsis,
                    ),
                    style: OutlinedButton.styleFrom(
                      side: BorderSide(
                        color: UserLocationService.instance.hasManualOverride
                            ? AppTheme.success.withValues(alpha: 0.6)
                            : AppTheme.border,
                      ),
                    ),
                  ),
                  const SizedBox(height: 8),
                ],
                Text(
                  _datePrecision == 'year_only'
                      ? l10n.caseCreateYearOnlyNote
                      : (_datePrecision == 'year_month'
                          ? l10n.caseCreateMonthOnlyNote
                          : (_locationController.text.trim().isEmpty
                              ? l10n.caseCreateBlankLocationNote
                              : l10n.caseCreateResolvedLocationNote)),
                  style: TextStyle(color: AppTheme.textMuted, fontSize: 11),
                ),
                const SizedBox(height: 18),
                _sectionLabel(l10n.caseCreateHouseSystemSection),
                const SizedBox(height: 8),
                DropdownButtonFormField<String>(
                  key: const Key('create_case_hsys_dropdown'),
                  isExpanded: true,
                  initialValue: kBuiltinHouseSystems.any((h) => h.code == _hsys)
                      ? _hsys
                      : 'W',
                  dropdownColor: AppTheme.surfaceHighlight,
                  decoration: _inputDecoration(l10n.caseCreateSelectHouseSystem),
                  items: kBuiltinHouseSystems
                      .map(
                        (h) => DropdownMenuItem<String>(
                          value: h.code,
                          child: Text(
                            '${h.code} — ${h.label}',
                            style: TextStyle(color: AppTheme.text, fontSize: 13),
                          ),
                        ),
                      )
                      .toList(),
                  onChanged: (v) {
                    if (v != null) {
                      setState(() => _hsys = v);
                    }
                  },
                ),
                const SizedBox(height: 18),
                _sectionLabel(l10n.caseCreateZodiacSection),
                const SizedBox(height: 8),
                Wrap(
                  spacing: 10,
                  runSpacing: 8,
                  children: [
                    for (final z in [
                      ('tropical', l10n.chartTropicalLabel),
                      ('sidereal', l10n.chartSiderealLabel),
                      ('actual_sky', l10n.setCdActualSky),
                    ])
                      ChoiceChip(
                        key: Key('create_case_zodiac_${z.$1}'),
                        label: Text(z.$2),
                        selected: _zodiac == z.$1,
                        selectedColor: AppTheme.primary,
                        backgroundColor: AppTheme.surface,
                        onSelected: (_) => setState(() {
                          _zodiac = z.$1;
                          _tropicalChosen = z.$1 == 'tropical';
                        }),
                      ),
                  ],
                ),
                if (_zodiac == 'actual_sky') ...[
                  const SizedBox(height: 6),
                  Text(l10n.skyZodiacHint,
                      style: TextStyle(color: AppTheme.textMuted, fontSize: 12)),
                ],
                if (_sidereal) ...[
                  const SizedBox(height: 10),
                  Wrap(
                    spacing: 8,
                    runSpacing: 6,
                    children: [
                      for (final id in const [1, 0, 3, 5, 27])
                        for (final a in kBuiltinAyanamsas)
                          if (a.id == id) (a.id, a.label),
                    ].map((pair) {
                      final selected = _ayanamsaId == pair.$1;
                      return ChoiceChip(
                        label: Text(
                          pair.$2,
                          style: TextStyle(
                            color: selected ? Colors.white : AppTheme.textMuted,
                            fontSize: 11,
                          ),
                        ),
                        selected: selected,
                        selectedColor: AppTheme.secondary.withValues(alpha: 0.75),
                        backgroundColor: AppTheme.surface,
                        onSelected: (_) => setState(() => _ayanamsaId = pair.$1),
                      );
                    }).toList(),
                  ),
                  const SizedBox(height: 10),
                  AdvancedSiderealOptionsDropdown(
                    initialConfig: _siderealConfig,
                    ayanamshaId: _ayanamsaId,
                    siderealCatalog: _siderealCatalog,
                    onAyanamshaIdChanged: (id) =>
                        setState(() => _ayanamsaId = id),
                    onChanged: (cfg) => setState(() => _siderealConfig = cfg),
                  ),
                ],
              ],
              const SizedBox(height: 28),

              ElevatedButton(
                style: ElevatedButton.styleFrom(
                  backgroundColor: AppTheme.primary,
                  padding: const EdgeInsets.symmetric(vertical: 18),
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(16.0),
                  ),
                  elevation: 10,
                  shadowColor: AppTheme.primary.withValues(alpha: 0.3),
                ),
                onPressed: _saving ? null : _onCalculatePressed,
                child: _saving
                    ? SizedBox(
                        width: 18,
                        height: 18,
                        child: CircularProgressIndicator.adaptive(
                          strokeWidth: 2,
                          valueColor: AlwaysStoppedAnimation<Color>(AppTheme.onPrimary),
                        ),
                      )
                    : Text(
                        _createEmptyCase
                            ? l10n.caseCreateWorkspaceButton
                            : (_isEditingChart
                                ? l10n.chartSaveChangesButton
                                : (_isAddingToCase
                                    ? l10n.caseCreateAddChartHeading
                                    : (_isEditing
                                        ? l10n.caseCreateSaveChangesButton
                                        : l10n.caseCreateCalculateButton))),
                        style: TextStyle(
                          color: AppTheme.onPrimary,
                          fontWeight: FontWeight.bold,
                          letterSpacing: 2,
                          fontSize: 14,
                        ),
                      ),
              ),
              if (!_createEmptyCase && !_isEditingChart && !_isAddingToCase && !_isEditing && !_editAdHoc)
                TextButton(
                  key: const Key('create_case_open_without_saving_btn'),
                  style: TextButton.styleFrom(minimumSize: const Size.fromHeight(48)),
                  onPressed: _saving ? null : () => _onCalculatePressed(saveCase: false),
                  child: Text(l10n.caseOpenWithoutSaving),
                ),
              Align(
                alignment: Alignment.center,
                child: TextButton.icon(
                  key: const Key('create_case_how_cases_work_btn'),
                  onPressed: () => showKnowledgebaseArticleSheet(context,
                      slug: 'kb://guides/cases'),
                  icon: const Icon(PIcons.info_outline_rounded, size: 16),
                  label: Text(l10n.caseHowCasesWork),
                ),
              ),
            ],
          ),
        ),
      ),
    ),
    );
  }

  Widget _datePrecisionChip(String code, String label) {
    final selected = _datePrecision == code;
    return ChoiceChip(
      label: Text(
        label,
        style: TextStyle(
          color: selected ? Colors.white : AppTheme.textMuted,
          fontSize: 12,
          fontWeight: FontWeight.w600,
        ),
      ),
      selected: selected,
      selectedColor: AppTheme.secondary.withValues(alpha: 0.85),
      backgroundColor: AppTheme.surface,
      side: BorderSide(color: selected ? AppTheme.secondary : AppTheme.border),
      onSelected: (_) => setState(() {
        _datePrecision = code;
        if (code != 'exact_date') {
          _timeType = 'UNKNOWN';
        }
        _dateError = _validateDateText(_dateController.text);
      }),
    );
  }

  Widget _sectionLabel(String label) => Text(
        label,
        style: TextStyle(
          color: AppTheme.primaryText,
          fontSize: 11,
          fontWeight: FontWeight.w700,
          letterSpacing: 1,
        ),
      );

  Widget _typeChip(
    String type,
    String label,
    IconData icon, {
    bool expand = true,
  }) {
    final selected = _caseType == type;
    final chip = Material(
        color: selected
            ? AppTheme.primary.withValues(alpha: 0.2)
            : AppTheme.surface,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(10),
          side: BorderSide(
            color: selected ? AppTheme.primary : AppTheme.border,
            width: selected ? 1.5 : 1,
          ),
        ),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: () {
            if ((type == 'event' || type == 'election') && _pronounsFocus.hasFocus) {
              _pronounsFocus.unfocus();
            }
            setState(() => _caseType = type);
          },
          child: Padding(
            padding: const EdgeInsets.symmetric(vertical: 12, horizontal: 10),
            child: Row(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                Icon(icon,
                    size: 16,
                    color: selected ? AppTheme.primary : AppTheme.textMuted),
                const SizedBox(width: 8),
                Flexible(
                  child: Text(
                    label,
                    textAlign: TextAlign.center,
                    style: TextStyle(
                      color: selected ? AppTheme.text : AppTheme.textMuted,
                      fontSize: 11,
                      fontWeight: FontWeight.w700,
                      letterSpacing: 1,
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
    );
    return expand ? Expanded(child: chip) : chip;
  }

  Widget _precisionChip(String code, String label) {
    final selected = _timeType == code;
    return ChoiceChip(
      label: Text(label,
          style: TextStyle(
              color: selected ? Colors.white : AppTheme.textMuted,
              fontSize: 12,
              fontWeight: FontWeight.w600)),
      selected: selected,
      selectedColor: AppTheme.primary,
      backgroundColor: AppTheme.surface,
      side: BorderSide(color: selected ? AppTheme.primary : AppTheme.border),
      onSelected: (_) => setState(() {
        _timeType = code;
        _dateError = _validateDateText(_dateController.text);
      }),
    );
  }

  Widget _pickerButton({
    required IconData icon,
    required String tooltip,
    required VoidCallback onTap,
  }) {
    return Tooltip(
      message: tooltip,
      child: SizedBox(
        width: 48,
        height: 52,
        child: Material(
          color: AppTheme.surface,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(8),
            side: BorderSide(color: AppTheme.border),
          ),
          clipBehavior: Clip.antiAlias,
          child: InkWell(
            onTap: onTap,
            child: Center(
              child: Icon(icon, color: AppTheme.secondary, size: 20),
            ),
          ),
        ),
      ),
    );
  }

  /// Human format for the current date precision, shared by the hint text,
  /// the inline validator and the save path so they can never disagree.
  /// "Read as Fri, Jul 14, 1995 · 6:12 PM", so people can check how their
  /// text was understood (and which of day/month came first).
  String? _dateReadAs() {
    final t = _dateController.text.trim();
    if (t.isEmpty || _datePrecision != 'exact_date') return null;
    final dt = _parseLocalDateTime(t);
    if (dt == null) return null;
    final note = readDateTimeText(t)?.notes.firstOrNull;
    final when = _timeType == 'EXACT'
        ? formatCivilDateTime(dt, context: context)
        : formatCivilDate(dt, context: context);
    return l10nOf(context).caseCreateReadAs('$when${note != null ? ' ($note)' : ''}');
  }

  String _dateFormatHint() {
    switch (_datePrecision) {
      case 'year_only':
        return l10nOf(context).caseCreateFormatYear;
      case 'year_month':
        return l10nOf(context).caseCreateFormatMonth;
      default:
        return _timeType == 'EXACT'
            ? l10nOf(context).caseCreateFormatDateTime
            : l10nOf(context).caseCreateFormatDate;
    }
  }

  /// Returns the inline error for [input], or null when it parses cleanly.
  /// Empty input stays neutral until the user tries to save.
  String? _validateDateText(String input) {
    final trimmed = input.trim();
    if (trimmed.isEmpty) return null;
    if (_parseFlexibleDate(trimmed) != null) return null;
    String? reason;
    readDateTimeText(trimmed, onError: (r) => reason = r);
    return reason != null
        ? l10nOf(context).caseCreateReasonTryFormat(reason!, _dateFormatHint())
        : l10nOf(context).caseCreateTryFormat(_dateFormatHint());
  }

  /// Parses "YYYY-MM-DD HH:MM[:SS]" (falling back to "YYYY-MM-DD" at 12:00)
  /// into local calendar/clock fields only.
  DateTime? _parseLocalDateTime(String input) {
    final trimmed = input.trim();
    final m = RegExp(
      r'^(-?\d{1,4})-(\d{1,2})-(\d{1,2})(?:\s+(\d{1,2}):(\d{2})(?::(\d{2}))?)?$',
    ).firstMatch(trimmed);
    if (m == null) {
      // Anything else people type: "Jul 14 1995 6:12 pm", "14/7/95 18:12"...
      final r = readDateTimeText(trimmed);
      if (r == null || r.month == null || r.day == null) return null;
      return DateTime.utc(r.year, r.month!, r.day!, r.hour, r.minute, r.second);
    }
    final y = int.parse(m.group(1)!);
    final mo = int.parse(m.group(2)!);
    final d = int.parse(m.group(3)!);
    final h = m.group(4) != null ? int.parse(m.group(4)!) : 12;
    final mi = m.group(5) != null ? int.parse(m.group(5)!) : 0;
    final s = m.group(6) != null ? int.parse(m.group(6)!) : 0;
    if (mo < 1 || mo > 12 || d < 1 || d > 31 || h > 23 || mi > 59 || s > 59) {
      return null;
    }
    return DateTime.utc(y, mo, d, h, mi, s);
  }

  ({int year, int? month, int? day, DateTime? localDate, String? timeStr})?
      _parseFlexibleDate(String input) {
    final trimmed = input.trim();
    if (trimmed.isEmpty) return null;

    if (_datePrecision == 'year_only') {
      final yMatch = RegExp(r'^(-?\d{1,4})').firstMatch(trimmed);
      final y = yMatch != null
          ? int.tryParse(yMatch.group(1)!)
          : readDateTimeText(trimmed)?.year;
      if (y == null) return null;
      return (
        year: y,
        month: null,
        day: null,
        localDate: DateTime.utc(y, 7, 2, 12, 0, 0),
        timeStr: null,
      );
    }

    if (_datePrecision == 'year_month') {
      final ymMatch = RegExp(r'^(-?\d{1,4})[-/](\d{1,2})').firstMatch(trimmed);
      if (ymMatch != null) {
        final y = int.tryParse(ymMatch.group(1)!);
        final m = int.tryParse(ymMatch.group(2)!);
        if (y != null && m != null && m >= 1 && m <= 12) {
          return (
            year: y,
            month: m,
            day: null,
            localDate: DateTime.utc(y, m, 15, 12, 0, 0),
            timeStr: null,
          );
        }
      }
      final r = readDateTimeText(trimmed);
      if (r != null && r.month != null) {
        return (
          year: r.year,
          month: r.month,
          day: null,
          localDate: DateTime.utc(r.year, r.month!, 15, 12, 0, 0),
          timeStr: null,
        );
      }
      return null;
    }

    final exactDt = _parseLocalDateTime(trimmed);
    if (exactDt == null) return null;
    final dt = _timeType == 'EXACT'
        ? exactDt
        : DateTime.utc(exactDt.year, exactDt.month, exactDt.day, 12, 0, 0);
    final tStr = _timeType == 'EXACT'
        ? '${dt.hour.toString().padLeft(2, '0')}:${dt.minute.toString().padLeft(2, '0')}:${dt.second.toString().padLeft(2, '0')}'
        : null;
    return (
      year: dt.year,
      month: dt.month,
      day: dt.day,
      localDate: dt,
      timeStr: tStr,
    );
  }

  Future<void> _onCalculatePressed({bool saveCase = true}) async {
    final label = _nameController.text.trim().isNotEmpty
        ? _nameController.text.trim()
        : 'Unknown';
    final pronouns = _pronounsController.text.trim();

    if (_createEmptyCase) {
      setState(() => _saving = true);
      try {
        if (ParabolaBridge.isAvailable) {
          final created = ParabolaBridge().createCase(
            title: label,
            category: _caseCategory,
            subjectPronouns: pronouns.isNotEmpty ? pronouns : null,
          );
          if (!mounted) return;
          setState(() {
            _saving = false;
            _hasUnsavedEdits = false;
          });
          if (created != null) {
            Navigator.pushReplacementNamed(
              context,
              '/case_workspace',
              arguments: {
                'caseId': created['id'],
                'initialCaseData': created,
              },
            );
            return;
          }
        }
        // Filesystem fallback when native library is absent
        final casesDir = resolveLocalVaultCasesDir();
        await casesDir.create(recursive: true);
        final folderName = _uniqueFolderName(casesDir, _sanitizeFolderName(label));
        await Directory('${casesDir.path}/$folderName').create(recursive: true);
        if (!mounted) return;
        setState(() {
          _saving = false;
          _hasUnsavedEdits = false;
        });
        Navigator.pop(context, true);
      } catch (e) {
        if (!mounted) return;
        setState(() => _saving = false);
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(l10nOf(context).caseCreateCreateFailed('$e'))),
        );
      }
      return;
    }

    final parsed = _parseFlexibleDate(_dateController.text);
    if (parsed == null) {
      setState(() => _dateError = l10nOf(context).caseCreateEnterDateAs(_dateFormatHint()));
      _dateFocus.requestFocus();
      return;
    }

    final localDate = parsed.localDate!;
    final rawLocation = _locationController.text.trim();
    final hasLocation = rawLocation.isNotEmpty;

    double? lat;
    double? lon;
    String timezone = 'UTC';
    double jdUt =
        2451545.0 + localDate.difference(DateTime.utc(2000, 1, 1, 12)).inSeconds / 86400.0;

    if (hasLocation && _selectedCity?['source'] == 'globe') {
      // Picked on the globe: keep the pin, read the wall clock in its zone.
      lat = (_selectedCity!['lat'] as num).toDouble();
      lon = (_selectedCity!['lon'] as num).toDouble();
      timezone = (_selectedCity!['timezone'] as String?) ?? 'UTC';
      if (_datePrecision == 'exact_date') {
        String two(int v) => v.toString().padLeft(2, '0');
        final reading = readDateTimeText(
            '${localDate.year}-${two(localDate.month)}-${two(localDate.day)} '
            '${two(localDate.hour)}:${two(localDate.minute)}:${two(localDate.second)}',
            timezone: timezone);
        if (reading != null) jdUt = reading.jdUt;
      }
    } else if (hasLocation) {
      if (_datePrecision == 'exact_date' && ParabolaBridge.isAvailable) {
        final resolved = ParabolaBridge().resolveLocalDateTime(
          year: localDate.year,
          month: localDate.month,
          day: localDate.day,
          hour: localDate.hour,
          minute: localDate.minute,
          second: localDate.second,
          locationName: rawLocation,
        );
        if (resolved == null) {
          if (_selectedCity != null &&
              _selectedCity!['lat'] is num &&
              _selectedCity!['lon'] is num) {
            lat = (_selectedCity!['lat'] as num).toDouble();
            lon = (_selectedCity!['lon'] as num).toDouble();
            timezone = (_selectedCity!['timezone'] as String?) ?? 'UTC';
          } else {
            setState(() => _locationError =
                l10nOf(context).caseCreateLocationNotFound(rawLocation));
            _locationFocus.requestFocus();
            return;
          }
        } else {
          lat = resolved.lat;
          lon = resolved.lon;
          timezone = resolved.timezone;
          jdUt = resolved.jdUt;
        }
      } else if (_selectedCity != null) {
        lat = (_selectedCity!['lat'] as num).toDouble();
        lon = (_selectedCity!['lon'] as num).toDouble();
        timezone = (_selectedCity!['timezone'] as String?) ?? 'UTC';
      } else if (ParabolaBridge.isAvailable) {
        final hits = ParabolaBridge().searchCities(rawLocation, limit: 1);
        if (hits.isEmpty) {
          setState(() => _locationError =
              l10nOf(context).caseCreateLocationNotFoundOrBlank(rawLocation));
          _locationFocus.requestFocus();
          return;
        }
        lat = (hits.first['lat'] as num).toDouble();
        lon = (hits.first['lon'] as num).toDouble();
        timezone = (hits.first['timezone'] as String?) ?? 'UTC';
      } else {
        setState(() => _locationError =
            l10nOf(context).caseCreateLocationNotFound(rawLocation));
        _locationFocus.requestFocus();
        return;
      }
    }

    final contactInfo = _contactCtrl.toOptionalInfo();
    final chartInput = <String, dynamic>{
      if (_editChartId != null) 'id': _editChartId,
      'label': label,
      'role': _effectiveRole,
      'subjectDesignation': _subjectDesignation,
      'alertsOptIn': _alertsOptIn,
      if (contactInfo != null) 'contactInfo': contactInfo.toJson(),
      if (pronouns.isNotEmpty) 'pronouns': pronouns,
      'year': parsed.year,
      if (parsed.month != null) 'month': parsed.month,
      if (parsed.day != null) 'day': parsed.day,
      'timeType': _datePrecision == 'exact_date' ? _timeType : 'UNKNOWN',
      if (parsed.timeStr != null && _datePrecision == 'exact_date')
        'timeStr': parsed.timeStr,
      if (hasLocation) 'locationName': rawLocation,
      if (hasLocation) 'timezone': timezone,
      'lat': ?lat,
      'lon': ?lon,
      'hsys': _hsys,
      if (_sidereal) 'siderealAyanamsa': _ayanamsaId,
      'zodiacMode': ?_ownZodiac,
      if (_sidereal && _siderealConfig != null)
        'siderealConfig': _siderealConfig,
      if (_preservedReceivedSettings != null)
        'receivedSettings': _preservedReceivedSettings,
      if (_preservedPreferUserDefaults != null)
        'preferUserDefaults': _preservedPreferUserDefaults,
      if (_preservedSettingsSourceLabel != null)
        'settingsSourceLabel': _preservedSettingsSourceLabel,
      if (_preservedSourceFormat != null)
        'sourceFormat': _preservedSourceFormat,
    };

    if (_editAdHoc) {
      setState(() => _hasUnsavedEdits = false);
      Navigator.pop(context, <String, dynamic>{
        'editAdHocResult': true,
        'label': label,
        'date': formatLongDate(localDate),
        'location': hasLocation ? rawLocation : 'Unknown Location (Houseless)',
        'hasLocation': hasLocation,
        'datePrecision': _datePrecision,
        'year': parsed.year,
        if (parsed.month != null) 'month': parsed.month,
        if (parsed.day != null) 'day': parsed.day,
        'type': _caseType,
        'role': _effectiveRole,
        'subjectDesignation': _subjectDesignation,
        'alertsOptIn': _alertsOptIn,
        if (contactInfo != null) 'contactInfo': contactInfo.toJson(),
        'pronouns': pronouns,
        'timeType': _datePrecision == 'exact_date' ? _timeType : 'UNKNOWN',
        'hsys': _hsys,
        'sparseQuery': chartInput,
        if (_sidereal) 'siderealAyanamsa': _ayanamsaId,
        'zodiacMode': ?_ownZodiac,
        if (_sidereal && _siderealConfig != null)
          'siderealConfig': _siderealConfig,
        'jdUt': jdUt,
        'lat': lat ?? 0.0,
        'lon': lon ?? 0.0,
        'timezone': timezone,
        'hasHouses': hasLocation &&
            _datePrecision == 'exact_date' &&
            _timeType != 'UNKNOWN',
      });
      return;
    }

    setState(() => _saving = true);
    String? saveError;
    Map<String, dynamic>? savedCase;
    try {
      final editCaseId = _targetCaseId ?? _editFolderName;
      if ((_isAddingToCase || _isEditing) &&
          editCaseId != null &&
          ParabolaBridge.isAvailable) {
        final editInput = Map<String, dynamic>.from(chartInput);
        if (_editChartId != null) {
          editInput['id'] = _editChartId;
        }
        savedCase = ParabolaBridge().upsertCaseChart(
          caseId: editCaseId,
          chart: editInput,
        );
      } else if (!saveCase) {
        // Open without saving: no case is created; chart view gets the input.
      } else if (!_isEditing && ParabolaBridge.isAvailable) {
        savedCase = ParabolaBridge().createCase(
          title: label,
          category: _caseCategory,
          subjectPronouns: pronouns.isNotEmpty ? pronouns : null,
          initialChart: chartInput,
        );
      } else {
        await _saveCaseToVault(
          label: label,
          pronouns: pronouns,
          localDate: localDate,
          jdUt: jdUt,
          timezone: timezone,
          location: hasLocation ? rawLocation : 'Unknown Location',
          lat: lat ?? 0.0,
          lon: lon ?? 0.0,
        );
      }
    } catch (e) {
      saveError = e.toString();
    }
    if (!mounted) return;
    setState(() {
      _saving = false;
      if (saveError == null) {
        _hasUnsavedEdits = false;
      }
    });

    if (saveError != null) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(l10nOf(context).caseCreateSaveFailed(saveError))),
      );
      return;
    }

    NotificationBusService.instance.evaluateNow(dispatchOsAlerts: false);

    if (_isAddingToCase || _isEditing) {
      Navigator.pop(context, savedCase ?? true);
      return;
    }

    if (savedCase != null) {
      Navigator.pushReplacementNamed(
        context,
        '/case_workspace',
        arguments: {
          'caseId': savedCase['id'],
          'initialCaseData': savedCase,
        },
      );
      return;
    }

    Navigator.pushReplacementNamed(
      context,
      '/chart_view',
      arguments: {
        'label': label,
        'date': formatLongDate(localDate),
        'location': hasLocation ? rawLocation : 'Unknown Location (Houseless)',
        'hasLocation': hasLocation,
        'datePrecision': _datePrecision,
        'year': parsed.year,
        if (parsed.month != null) 'month': parsed.month,
        if (parsed.day != null) 'day': parsed.day,
        'type': _caseType,
        'pronouns': pronouns,
        'timeType': _timeType,
        'sparseQuery': chartInput,
        if (!saveCase) 'saveAsCaseInput': chartInput,
        if (!saveCase) 'saveAsCaseCategory': _caseCategory,
        if (_sidereal) 'siderealAyanamsa': _ayanamsaId,
        'zodiacMode': ?_ownZodiac,
        if (_sidereal && _siderealConfig != null)
          'siderealConfig': _siderealConfig,
        'chartData': {
          'jdUt': jdUt,
          'lat': lat ?? 0.0,
          'lon': lon ?? 0.0,
          'timezone': timezone,
          'hasHouses': hasLocation &&
              _datePrecision == 'exact_date' &&
              _timeType != 'UNKNOWN',
        },
      },
    );
  }

  Future<void> _saveFileAtomically(File target, String content) async {
    await target.parent.create(recursive: true);
    final tmp = File(
      '${target.path}.tmp.${DateTime.now().microsecondsSinceEpoch}',
    );
    await tmp.writeAsString(content, flush: true);
    await tmp.rename(target.path);
  }

  /// Persists the case's **local** wall-clock date/time (`localDate`),
  /// alongside the resolved IANA `timezone` and `jd_ut`.
  Future<void> _saveCaseToVault({
    required String label,
    required String pronouns,
    required DateTime localDate,
    required double jdUt,
    required String timezone,
    required String location,
    required double lat,
    required double lon,
  }) async {
    final casesDir = resolveLocalVaultCasesDir();
    await casesDir.create(recursive: true);

    final dateStr = formatLongDate(localDate);
    final String timeStr = _timeType == 'EXACT'
        ? formatClock12h(localDate, includeSeconds: localDate.second != 0)
        : _timeType.toLowerCase();

    String esc(String s) => s.replaceAll('\\', '\\\\').replaceAll('"', '\\"');
    final pronounsLine =
        pronouns.isNotEmpty ? 'pronouns = "${esc(pronouns)}"\n' : '';
    final toml =
        '''
name = "${esc(label)}"
type = "$_caseType"
$pronounsLine
[birth]
date = "${esc(dateStr)}"
time = "${esc(timeStr)}"
time_type = "$_timeType"
location = "${esc(location)}"
timezone = "${esc(timezone)}"
jd_ut = $jdUt
lat = $lat
lon = $lon
''';

    if (_isEditing) {
      final targetFolder = _editFolderName ??
          _targetCaseId ??
          _uniqueFolderName(casesDir, _sanitizeFolderName(label));
      final caseDir = Directory('${casesDir.path}/$targetFolder');
      final targetFile = await _findCaseTomlFile(caseDir);
      await _saveFileAtomically(
        targetFile ?? File('${caseDir.path}/natal.toml'),
        toml,
      );
      return;
    }

    final folderName = _uniqueFolderName(casesDir, _sanitizeFolderName(label));
    final caseDir = Directory('${casesDir.path}/$folderName');
    await caseDir.create(recursive: true);
    final fileName = _isEventLike ? 'event.toml' : 'natal.toml';
    await _saveFileAtomically(File('${caseDir.path}/$fileName'), toml);
  }

  Future<File?> _findCaseTomlFile(Directory caseDir) async {
    for (final name in [
      'natal_v2.toml',
      'natal.toml',
      'event_v2.toml',
      'event.toml',
    ]) {
      final f = File('${caseDir.path}/$name');
      if (await f.exists()) return f;
    }
    if (await caseDir.exists()) {
      for (final entry in await caseDir.list().toList()) {
        if (entry is File && entry.path.endsWith('.toml')) return entry;
      }
    }
    return null;
  }

  String _sanitizeFolderName(String raw) {
    final cleaned = raw.trim().replaceAll(RegExp(r'[/\\:*?"<>|]'), '_');
    return cleaned.isEmpty ? 'Untitled Case' : cleaned;
  }

  String _uniqueFolderName(Directory parent, String base) {
    var candidate = base;
    var n = 2;
    while (Directory('${parent.path}/$candidate').existsSync()) {
      candidate = '$base ($n)';
      n++;
    }
    return candidate;
  }

  InputDecoration _inputDecoration(String placeholder,
          {String? errorText, String? helperText}) =>
      InputDecoration(
        hintText: placeholder,
        hintStyle: TextStyle(color: AppTheme.textMuted),
        errorText: errorText,
        helperText: helperText,
        helperMaxLines: 2,
        helperStyle: TextStyle(color: AppTheme.secondary, fontSize: 12),
        errorStyle: TextStyle(color: AppTheme.error, fontSize: 12),
        filled: true,
        fillColor: AppTheme.surface,
        contentPadding: const EdgeInsets.all(16),
        enabledBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(8.0),
          borderSide: BorderSide(color: AppTheme.border),
        ),
        focusedBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(8.0),
          borderSide: BorderSide(color: AppTheme.primary),
        ),
      );

  Widget _buildInputGroup(
    String label,
    String placeholder,
    TextEditingController controller, {
    Key? groupKey,
    FocusNode? focusNode,
  }) {
    return Column(
      key: groupKey,
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        _sectionLabel(label),
        const SizedBox(height: 8),
        TextField(
          focusNode: focusNode,
          controller: controller,
          style: TextStyle(color: AppTheme.text, fontSize: 16),
          decoration: _inputDecoration(placeholder),
        ),
      ],
    );
  }

  Future<void> _importFromSystemContacts() async {
    final picked = await ParabolaPlatformService.instance.pickSystemContact();
    if (!mounted || picked == null) return;
    setState(() {
      _contactExpanded = true;
      _hasUnsavedEdits = true;
      _contactCtrl.populateFromSystemContact(picked);
      final fullName = (picked['fullName'] as String?)?.trim() ?? '';
      if (fullName.isNotEmpty && _nameController.text.trim().isEmpty) {
        _nameController.text = fullName;
      }
      final bday = (picked['birthday'] as String?)?.trim() ?? '';
      if (bday.isNotEmpty && _dateController.text.trim().isEmpty) {
        _dateController.text = bday;
      }
    });
  }

  Future<void> _importFromVCardFile() async {
    String? vcfText;
    final picked = await ParabolaPlatformService.instance.pickMediaFiles(
      allowMultiple: false,
      mimeTypes: const ['text/vcard', 'text/x-vcard', 'text/plain'],
    );
    if (picked.isNotEmpty) {
      try {
        vcfText = await File(picked.first.path).readAsString();
      } catch (_) {
      } finally {
        await ParabolaPlatformService.instance.safeDeleteTempFile(picked.first);
      }
    }
    if ((vcfText == null || vcfText.trim().isEmpty) && mounted) {
      final ctrl = TextEditingController();
      try {
        vcfText = await showDialog<String>(
          context: context,
          builder: (ctx) => AlertDialog(
            backgroundColor: AppTheme.surface,
            title:
                Text('Paste vCard (.vcf)', style: TextStyle(color: AppTheme.text)),
            content: TextField(
              controller: ctrl,
              maxLines: 6,
              decoration: const InputDecoration(
                hintText: 'BEGIN:VCARD\nFN:Morgan Lee\n...\nEND:VCARD',
              ),
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.pop(ctx),
                child: const Text('Cancel'),
              ),
              ElevatedButton(
                onPressed: () => Navigator.pop(ctx, ctrl.text),
                child: const Text('Import'),
              ),
            ],
          ),
        );
      } finally {
        ctrl.dispose();
      }
    }
    if (vcfText == null || vcfText.trim().isEmpty || !mounted) return;
    if (!ParabolaBridge.isAvailable) return;
    try {
      final imported = ParabolaBridge().importContactsVcf(
        vcfRaw: vcfText,
        defaultDesignation: _subjectDesignation,
        attachCaseId: _targetCaseId,
      );
      if (!mounted) return;
      if (imported.isNotEmpty) {
        Navigator.pushReplacementNamed(
          context,
          '/case_workspace',
          arguments: {
            'caseId': imported.first['id'],
            'initialCaseData': imported.first,
          },
        );
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('vCard import failed: $e')),
        );
      }
    }
  }
}

class KeyboardAvoidingWrapper extends StatelessWidget {
  final Widget child;
  const KeyboardAvoidingWrapper({super.key, required this.child});

  @override
  Widget build(BuildContext context) {
    return SingleChildScrollView(
      child: Align(
        alignment: Alignment.topCenter,
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 680),
          child: child,
        ),
      ),
    );
  }
}
