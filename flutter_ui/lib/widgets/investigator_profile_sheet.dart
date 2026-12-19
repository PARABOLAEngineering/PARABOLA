import 'dart:async';

import 'package:flutter/material.dart';

import '../ffi_bridge.dart';
import '../l10n/parabola_l10n.dart';
import '../services/user_location_service.dart';
import '../theme.dart';
import '../icons/parabola_icons.dart';
import '../design_tokens.dart';

Future<Map<String, dynamic>?> showInvestigatorProfileSheet(
  BuildContext context, {
  bool isFirstRun = false,
  List<Map<String, dynamic>> existingCases = const [],
}) {
  return showModalBottomSheet<Map<String, dynamic>?>(
    context: context,
    isScrollControlled: true,
    backgroundColor: AppTheme.surface,
    shape: const RoundedRectangleBorder(
      borderRadius: BorderRadius.vertical(top: Radius.circular(22)),
    ),
    builder: (ctx) => _InvestigatorProfileSheet(
      isFirstRun: isFirstRun,
      existingCases: existingCases,
    ),
  );
}

class _InvestigatorProfileSheet extends StatefulWidget {
  final bool isFirstRun;
  final List<Map<String, dynamic>> existingCases;

  const _InvestigatorProfileSheet({
    required this.isFirstRun,
    required this.existingCases,
  });

  @override
  State<_InvestigatorProfileSheet> createState() =>
      _InvestigatorProfileSheetState();
}

class _InvestigatorProfileSheetState extends State<_InvestigatorProfileSheet> {
  late TextEditingController _nameCtrl;
  late TextEditingController _handleCtrl;
  late TextEditingController _pronounsCtrl;
  late TextEditingController _bioCtrl;
  final TextEditingController _dateCtrl =
      TextEditingController(text: '1995-06-15');
  final TextEditingController _timeCtrl = TextEditingController(text: '12:00');
  final TextEditingController _locationCtrl = TextEditingController();

  String _focusTradition = 'eclectic';
  String _primaryLanguage = 'en';
  String? _secondaryLanguage;
  String _caseMode = 'create_new'; // create_new | link_existing | profile_only
  late final List<Map<String, dynamic>> _validExistingCases;
  String? _linkedCaseId;
  String _timeType = 'EXACT';
  String _hsys = 'W';
  String _zodiacMode = 'tropical';
  int _ayanamsaId = 1;

  static const Set<String> _validTimeTypes = {
    'EXACT',
    'NOON',
    'SUNRISE',
    'UNKNOWN',
  };

  Timer? _cityDebounce;
  List<Map<String, dynamic>> _cityHits = const [];
  Map<String, dynamic>? _selectedCity;
  bool _userEditedLocation = false;
  String? _validationError;

  static const List<(String, String)> _traditions = [
    ('eclectic', 'Eclectic'),
    ('hellenistic', 'Hellenistic'),
    ('vedic', 'Jyotish / Vedic'),
    ('modern', 'Modern'),
    ('medieval', 'Medieval'),
    ('uranian', 'Uranian'),
    ('astronomy', 'Astronomy'),
    ('draconic', 'Draconic'),
  ];

  String? _sanitizeLinkedCaseId(String? candidate) {
    if (candidate != null &&
        _validExistingCases.any((c) => c['id'] == candidate)) {
      return candidate;
    }
    return _validExistingCases.isNotEmpty
        ? _validExistingCases.first['id'] as String
        : null;
  }

  @override
  void initState() {
    super.initState();
    final seenIds = <String>{};
    _validExistingCases = [
      for (final c in widget.existingCases)
        if (c['id'] is String &&
            (c['id'] as String).trim().isNotEmpty &&
            seenIds.add(c['id'] as String))
          c,
    ];

    final ctrl = AppThemeController.instance;
    final prof = ctrl.investigatorProfile;
    final defs = ctrl.defaultChartSettings;
    _nameCtrl = TextEditingController(text: prof.displayName);
    _handleCtrl = TextEditingController(text: prof.handle);
    _pronounsCtrl = TextEditingController(text: prof.pronouns);
    _bioCtrl = TextEditingController(text: prof.bio);
    _focusTradition = prof.focusTradition;
    _primaryLanguage = prof.primaryLanguage;
    _secondaryLanguage = (prof.secondaryLanguage != null &&
            prof.secondaryLanguage != _primaryLanguage)
        ? prof.secondaryLanguage
        : null;

    final hasValidLinked = prof.caseId != null &&
        _validExistingCases.any((c) => c['id'] == prof.caseId);
    _linkedCaseId = _sanitizeLinkedCaseId(prof.caseId);
    if (prof.caseId != null && !widget.isFirstRun) {
      _caseMode = hasValidLinked ? 'link_existing' : 'profile_only';
    } else if (_validExistingCases.isNotEmpty && prof.displayName.isNotEmpty) {
      _caseMode = 'link_existing';
    }
    _hsys = defs.houseSystem;
    _zodiacMode = defs.zodiacMode;
    final rawAyan = defs.siderealAyanamsa ?? kBuiltinAyanamsas.first.id;
    _ayanamsaId = kBuiltinAyanamsas.any((a) => a.id == rawAyan)
        ? rawAyan
        : kBuiltinAyanamsas.first.id;
    final rawTimeType = defs.defaultTimePrecision.toUpperCase();
    _timeType = _validTimeTypes.contains(rawTimeType) ? rawTimeType : 'EXACT';
    UserLocationService.instance.addListener(_onUserLocationUpdated);
    _applyPresumptiveUserLocation();
    UserLocationService.instance.ensureDetected();
  }

  void _onUserLocationUpdated() {
    if (!mounted) return;
    _applyPresumptiveUserLocation();
  }

  void _applyPresumptiveUserLocation() {
    if (_userEditedLocation || _locationCtrl.text.trim().isNotEmpty) return;
    final locSvc = UserLocationService.instance;
    if (!locSvc.hasDetectedLocation) return;
    final loc = locSvc.currentLocation;
    _selectedCity = loc.toCityMap();
    _locationCtrl.text = loc.locationName;
    if (mounted) setState(() {});
  }

  @override
  void dispose() {
    UserLocationService.instance.removeListener(_onUserLocationUpdated);
    _cityDebounce?.cancel();
    _nameCtrl.dispose();
    _handleCtrl.dispose();
    _pronounsCtrl.dispose();
    _bioCtrl.dispose();
    _dateCtrl.dispose();
    _timeCtrl.dispose();
    _locationCtrl.dispose();
    super.dispose();
  }

  void _onLocationChanged(String value) {
    _userEditedLocation = true;
    _selectedCity = null;
    _cityDebounce?.cancel();
    final q = value.trim();
    if (q.length < 2) {
      setState(() => _cityHits = const []);
      return;
    }
    _cityDebounce = Timer(const Duration(milliseconds: 140), () {
      if (!mounted || !ParabolaBridge.isAvailable) return;
      final hits = ParabolaBridge().searchCities(q, limit: 6);
      if (mounted) setState(() => _cityHits = hits);
    });
  }

  void _save() {
    final name = _nameCtrl.text.trim();
    if (name.isEmpty) {
      setState(() => _validationError = 'Please enter your name or investigator label.');
      return;
    }

    final ctrl = AppThemeController.instance;
    final nextDefs = ctrl.defaultChartSettings.copyWith(
      houseSystem: _hsys,
      zodiacMode: _zodiacMode,
      siderealAyanamsa: _ayanamsaId,
    );

    if (_caseMode == 'create_new') {
      final dateMatch = RegExp(r'^(-?\d{1,4})-(\d{1,2})-(\d{1,2})$')
          .firstMatch(_dateCtrl.text.trim());
      if (dateMatch == null) {
        setState(() => _validationError = 'Enter birth date as YYYY-MM-DD.');
        return;
      }
      final year = int.parse(dateMatch.group(1)!);
      final month = int.parse(dateMatch.group(2)!);
      final day = int.parse(dateMatch.group(3)!);
      if (month < 1 || month > 12 || day < 1 || day > 31) {
        setState(() => _validationError = 'Invalid month or day in birth date.');
        return;
      }

      String? timeStr;
      if (_timeType == 'EXACT') {
        final tRaw = _timeCtrl.text.trim();
        timeStr = tRaw.isNotEmpty ? tRaw : '12:00';
      }

      final rawLoc = _locationCtrl.text.trim();
      double? lat;
      double? lon;
      String? tz;
      if (_selectedCity != null) {
        lat = (_selectedCity!['lat'] as num?)?.toDouble();
        lon = (_selectedCity!['lon'] as num?)?.toDouble();
        tz = _selectedCity!['timezone'] as String?;
      } else if (rawLoc.isNotEmpty && ParabolaBridge.isAvailable) {
        final hits = ParabolaBridge().searchCities(rawLoc, limit: 1);
        if (hits.isNotEmpty) {
          lat = (hits.first['lat'] as num?)?.toDouble();
          lon = (hits.first['lon'] as num?)?.toDouble();
          tz = hits.first['timezone'] as String?;
        }
      }

      final chart = <String, dynamic>{
        'label': '$name — Natal',
        'role': 'natal',
        if (_pronounsCtrl.text.trim().isNotEmpty)
          'pronouns': _pronounsCtrl.text.trim(),
        'year': year,
        'month': month,
        'day': day,
        'timeType': _timeType,
        'timeStr': ?timeStr,
        if (rawLoc.isNotEmpty) 'locationName': rawLoc,
        'timezone': ?tz,
        'lat': ?lat,
        'lon': ?lon,
        'hsys': _hsys,
        if (_zodiacMode == 'sidereal') 'siderealAyanamsa': _ayanamsaId,
        if (_zodiacMode == 'actual_sky') 'zodiacMode': _zodiacMode,
      };

      final nextActive = (_secondaryLanguage != null &&
              ctrl.investigatorProfile.activeLanguage == _secondaryLanguage)
          ? _secondaryLanguage!
          : _primaryLanguage;
      final createdCase = ctrl.createInvestigatorCase(
        displayName: name,
        handle: _handleCtrl.text.trim(),
        pronouns: _pronounsCtrl.text.trim(),
        focusTradition: _focusTradition,
        bio: _bioCtrl.text.trim(),
        primaryLanguage: _primaryLanguage,
        secondaryLanguage: _secondaryLanguage,
        chart: chart,
        chartSettings: nextDefs,
      );
      if (nextActive != _primaryLanguage) {
        ctrl.setActiveLanguage(nextActive);
      }
      Navigator.pop(context, {
        'saved': true,
        'case': createdCase,
      });
      return;
    }

    final nextActive = (_secondaryLanguage != null &&
            ctrl.investigatorProfile.activeLanguage == _secondaryLanguage)
        ? _secondaryLanguage!
        : _primaryLanguage;
    ctrl.updateDefaultChartSettings(nextDefs);
    if (_caseMode == 'link_existing') {
      final chosenCaseId = _sanitizeLinkedCaseId(_linkedCaseId);
      if (chosenCaseId == null) {
        setState(() => _validationError = 'Select an existing case to link.');
        return;
      }
      final matchedCase =
          _validExistingCases.firstWhere((c) => c['id'] == chosenCaseId);
      final linkedChartId =
          (matchedCase['primaryChart'] as Map?)?['id'] as String?;
      final changedCase = chosenCaseId != ctrl.investigatorProfile.caseId;
      ctrl.updateInvestigatorProfile(
        ctrl.investigatorProfile.copyWith(
          displayName: name,
          handle: _handleCtrl.text.trim(),
          pronouns: _pronounsCtrl.text.trim(),
          focusTradition: _focusTradition,
          bio: _bioCtrl.text.trim(),
          primaryLanguage: _primaryLanguage,
          secondaryLanguage: _secondaryLanguage,
          clearSecondaryLanguage: _secondaryLanguage == null,
          activeLanguage: nextActive,
          caseId: chosenCaseId,
          chartId: changedCase ? linkedChartId : ctrl.investigatorProfile.chartId,
          clearChartId: changedCase && (linkedChartId == null || linkedChartId.isEmpty),
          promptCompleted: true,
        ),
      );
    } else {
      ctrl.updateInvestigatorProfile(
        ctrl.investigatorProfile.copyWith(
          displayName: name,
          handle: _handleCtrl.text.trim(),
          pronouns: _pronounsCtrl.text.trim(),
          focusTradition: _focusTradition,
          bio: _bioCtrl.text.trim(),
          primaryLanguage: _primaryLanguage,
          secondaryLanguage: _secondaryLanguage,
          clearSecondaryLanguage: _secondaryLanguage == null,
          activeLanguage: nextActive,
          clearCaseId: true,
          clearChartId: true,
          promptCompleted: true,
        ),
      );
    }
    KbLocalizer.ensureLoaded(nextActive);
    Navigator.pop(context, {'saved': true});
  }

  @override
  Widget build(BuildContext context) {
    final l10n = l10nOf(context);
    final bottomInset = MediaQuery.of(context).viewInsets.bottom;

    return Padding(
      key: const Key('investigator_profile_sheet'),
      padding: EdgeInsets.only(bottom: bottomInset),
      child: DraggableScrollableSheet(
        expand: false,
        initialChildSize: 0.86,
        minChildSize: 0.52,
        maxChildSize: 0.95,
        builder: (_, scrollCtrl) => SingleChildScrollView(
          controller: scrollCtrl,
          padding: const EdgeInsets.fromLTRB(20, 14, 20, 28),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
            Center(
              child: Container(
                width: 40,
                height: 4,
                decoration: BoxDecoration(
                  color: AppTheme.border,
                  borderRadius: BorderRadius.circular(2),
                ),
              ),
            ),
            const SizedBox(height: 14),
            Row(
              children: [
                Container(
                  width: 38,
                  height: 38,
                  decoration: BoxDecoration(
                    color: AppTheme.primary.withValues(alpha: 0.16),
                    borderRadius: BorderRadius.circular(11),
                  ),
                  child: Icon(PIcons.badge_rounded,
                      color: AppTheme.primary, size: 22),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        widget.isFirstRun
                            ? l10n.profileWelcomeTitle
                            : l10n.profileSheetTitle,
                        style: TextStyle(
                          color: AppTheme.text,
                          fontSize: 18,
                          fontWeight: FontWeight.w800,
                        ),
                      ),
                      Text(
                        widget.isFirstRun
                            ? l10n.profileWelcomeSubtitle
                            : l10n.profileManageSubtitle,
                        style: TextStyle(
                          color: AppTheme.textMuted,
                          fontSize: 12,
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
            const SizedBox(height: 16),

            TextField(
              key: const Key('investigator_name_field'),
              controller: _nameCtrl,
              style: TextStyle(color: AppTheme.text, fontSize: 14),
              decoration: InputDecoration(
                labelText: l10n.profileNameLabel,
                hintText: 'e.g. Hypatia or Your Name',
                filled: true,
                fillColor: AppTheme.surfaceHighlight,
                border: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(12),
                ),
              ),
            ),
            const SizedBox(height: 10),
            Row(
              children: [
                Expanded(
                  child: TextField(
                    key: const Key('investigator_handle_field'),
                    controller: _handleCtrl,
                    style: TextStyle(color: AppTheme.text, fontSize: 13.5),
                    decoration: InputDecoration(
                      labelText: l10n.profileHandleLabel,
                      hintText: '@astro_obs',
                      filled: true,
                      fillColor: AppTheme.surfaceHighlight,
                      border: OutlineInputBorder(
                        borderRadius: BorderRadius.circular(12),
                      ),
                    ),
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: TextField(
                    key: const Key('investigator_pronouns_field'),
                    controller: _pronounsCtrl,
                    style: TextStyle(color: AppTheme.text, fontSize: 13.5),
                    decoration: InputDecoration(
                      labelText: l10n.profilePronounsLabel,
                      hintText: 'they/them',
                      filled: true,
                      fillColor: AppTheme.surfaceHighlight,
                      border: OutlineInputBorder(
                        borderRadius: BorderRadius.circular(12),
                      ),
                    ),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 12),

            Text(
              'Primary Practice / Focus Tradition',
              style: TextStyle(
                color: AppTheme.secondary,
                fontSize: 11.5,
                fontWeight: FontWeight.w700,
              ),
            ),
            const SizedBox(height: 6),
            Wrap(
              spacing: 6,
              runSpacing: 6,
              children: [
                for (final t in _traditions)
                  ChoiceChip(
                    key: Key('investigator_tradition_${t.$1}'),
                    label: Text(t.$2, style: const TextStyle(fontSize: 11.5)),
                    selected: _focusTradition == t.$1,
                    onSelected: (_) => setState(() => _focusTradition = t.$1),
                  ),
              ],
            ),
            const SizedBox(height: 12),

            TextField(
              key: const Key('investigator_bio_field'),
              controller: _bioCtrl,
              maxLines: 2,
              style: TextStyle(color: AppTheme.text, fontSize: 13),
              decoration: InputDecoration(
                labelText: l10n.profileBioLabel,
                filled: true,
                fillColor: AppTheme.surfaceHighlight,
                border: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(12),
                ),
              ),
            ),
            const SizedBox(height: 14),

            Text(
              l10n.profileLanguageSection,
              style: TextStyle(
                color: AppTheme.secondary,
                fontSize: 11.5,
                fontWeight: FontWeight.w700,
              ),
            ),
            const SizedBox(height: 6),
            DropdownButtonFormField<String>(
              key: const Key('investigator_primary_lang_dropdown'),
              initialValue: _primaryLanguage,
              isExpanded: true,
              dropdownColor: AppTheme.surfaceHighlight,
              style: TextStyle(color: AppTheme.text, fontSize: 13),
              decoration: InputDecoration(
                labelText: l10n.profilePrimaryLanguageLabel,
                filled: true,
                fillColor: AppTheme.surfaceHighlight,
                border: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(12),
                ),
              ),
              items: kParabolaLanguages
                  .map(
                    (o) => DropdownMenuItem<String>(
                      value: o.code,
                      child: Text(
                        '${o.nativeName} (${o.englishName})',
                        overflow: TextOverflow.ellipsis,
                      ),
                    ),
                  )
                  .toList(),
              onChanged: (v) {
                if (v == null) return;
                setState(() {
                  _primaryLanguage = v;
                  if (_secondaryLanguage == v) {
                    _secondaryLanguage = null;
                  }
                });
              },
            ),
            const SizedBox(height: 8),
            DropdownButtonFormField<String?>(
              key: const Key('investigator_secondary_lang_dropdown'),
              initialValue: _secondaryLanguage,
              isExpanded: true,
              dropdownColor: AppTheme.surfaceHighlight,
              style: TextStyle(color: AppTheme.text, fontSize: 13),
              decoration: InputDecoration(
                labelText: l10n.profileSecondaryLanguageLabel,
                filled: true,
                fillColor: AppTheme.surfaceHighlight,
                border: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(12),
                ),
              ),
              items: [
                DropdownMenuItem<String?>(
                  value: null,
                  child: Text(
                    l10n.profileSecondaryNone,
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
                ...kParabolaLanguages
                    .where((o) => o.code != _primaryLanguage)
                    .map(
                      (o) => DropdownMenuItem<String?>(
                        value: o.code,
                        child: Text(
                          '${o.nativeName} (${o.englishName})',
                          overflow: TextOverflow.ellipsis,
                        ),
                      ),
                    ),
              ],
              onChanged: (v) => setState(() => _secondaryLanguage = v),
            ),
            const SizedBox(height: 4),
            Text(
              l10n.profileQuickToggleHint,
              style: TextStyle(color: AppTheme.textMuted, fontSize: 10.5),
            ),
            const SizedBox(height: 14),

            Text(
              l10n.profileNatalCaseSection,
              style: TextStyle(
                color: AppTheme.secondary,
                fontSize: 11.5,
                fontWeight: FontWeight.w700,
              ),
            ),
            const SizedBox(height: 6),
            Wrap(
              spacing: 6,
              runSpacing: 6,
              children: [
                ChoiceChip(
                  label: Text(l10n.profileCaseCreateNew,
                      style: const TextStyle(fontSize: 11.5)),
                  selected: _caseMode == 'create_new',
                  onSelected: (_) => setState(() => _caseMode = 'create_new'),
                ),
                if (_validExistingCases.isNotEmpty)
                  ChoiceChip(
                    key: const Key('investigator_link_existing_chip'),
                    label: Text(l10n.profileCaseLinkExisting,
                        style: const TextStyle(fontSize: 11.5)),
                    selected: _caseMode == 'link_existing',
                    onSelected: (_) => setState(() {
                      _caseMode = 'link_existing';
                      _linkedCaseId = _sanitizeLinkedCaseId(_linkedCaseId);
                    }),
                  ),
                ChoiceChip(
                  label: Text(l10n.profileCaseProfileOnly,
                      style: const TextStyle(fontSize: 11.5)),
                  selected: _caseMode == 'profile_only',
                  onSelected: (_) =>
                      setState(() => _caseMode = 'profile_only'),
                ),
              ],
            ),
            const SizedBox(height: 10),

            if (_caseMode == 'create_new') ...[
              Row(
                children: [
                  Expanded(
                    flex: 3,
                    child: TextField(
                      key: const Key('investigator_birth_date_field'),
                      controller: _dateCtrl,
                      style: TextStyle(color: AppTheme.text, fontSize: 13.5),
                      decoration: InputDecoration(
                        labelText: 'Birth Date (YYYY-MM-DD)',
                        filled: true,
                        fillColor: AppTheme.surfaceHighlight,
                        border: OutlineInputBorder(
                          borderRadius: BorderRadius.circular(12),
                        ),
                      ),
                    ),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    flex: 2,
                    child: DropdownButtonFormField<String>(
                      initialValue:
                          _validTimeTypes.contains(_timeType) ? _timeType : 'EXACT',
                      isExpanded: true,
                      dropdownColor: AppTheme.surfaceHighlight,
                      decoration: InputDecoration(
                        labelText: 'Time Type',
                        filled: true,
                        fillColor: AppTheme.surfaceHighlight,
                        border: OutlineInputBorder(
                          borderRadius: BorderRadius.circular(12),
                        ),
                      ),
                      items: const [
                        DropdownMenuItem(value: 'EXACT', child: Text('Exact')),
                        DropdownMenuItem(value: 'NOON', child: Text('Noon')),
                        DropdownMenuItem(
                            value: 'SUNRISE', child: Text('Sunrise')),
                        DropdownMenuItem(
                            value: 'UNKNOWN', child: Text('Unknown')),
                      ],
                      onChanged: (v) {
                        if (v != null) setState(() => _timeType = v);
                      },
                    ),
                  ),
                ],
              ),
              if (_timeType == 'EXACT') ...[
                const SizedBox(height: 8),
                TextField(
                  key: const Key('investigator_birth_time_field'),
                  controller: _timeCtrl,
                  style: TextStyle(color: AppTheme.text, fontSize: 13.5),
                  decoration: InputDecoration(
                    labelText: 'Local Birth Time (HH:MM 24h)',
                    filled: true,
                    fillColor: AppTheme.surfaceHighlight,
                    border: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(12),
                    ),
                  ),
                ),
              ],
              const SizedBox(height: 8),
              TextField(
                key: const Key('investigator_birth_location_field'),
                controller: _locationCtrl,
                style: TextStyle(color: AppTheme.text, fontSize: 13.5),
                decoration: InputDecoration(
                  labelText: 'Birth City (optional)',
                  hintText: 'e.g. London, UK or leave blank for houseless',
                  filled: true,
                  fillColor: AppTheme.surfaceHighlight,
                  border: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(12),
                  ),
                  suffixIcon: IconButton(
                    key: const Key('investigator_detect_location_btn'),
                    tooltip: 'Use Current Location',
                    icon: Icon(
                      PIcons.my_location_rounded,
                      color: AppTheme.secondary,
                      size: 18,
                    ),
                    onPressed: () async {
                      final loc =
                          await UserLocationService.instance.ensureDetected(
                        forceRefresh: true,
                        promptPermission: true,
                      );
                      if (!mounted || loc.isFallback) return;
                      setState(() {
                        _userEditedLocation = false;
                        _selectedCity = loc.toCityMap();
                        _locationCtrl.text = loc.locationName;
                        _cityHits = const [];
                      });
                    },
                  ),
                ),
                onChanged: _onLocationChanged,
              ),
              if (_cityHits.isNotEmpty)
                Padding(
                  padding: const EdgeInsets.only(top: 4),
                  child: Material(
                    color: AppTheme.surfaceHighlight,
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(10),
                      side: BorderSide(color: AppTheme.border),
                    ),
                    clipBehavior: Clip.antiAlias,
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        for (final c in _cityHits.take(4))
                          Builder(
                            builder: (_) {
                              final label = [
                                c['name'],
                                if ((c['admin1'] as String?)?.isNotEmpty == true)
                                  c['admin1'],
                                c['country'],
                              ].join(', ');
                              return ListTile(
                                dense: true,
                                visualDensity: AppDensity.compact,
                                title: Text(
                                  label,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: TextStyle(
                                    color: AppTheme.text,
                                    fontSize: 12.5,
                                  ),
                                ),
                                onTap: () => setState(() {
                                  _selectedCity = c;
                                  _locationCtrl.text = label;
                                  _cityHits = const [];
                                }),
                              );
                            },
                          ),
                      ],
                    ),
                  ),
                ),
            ] else if (_caseMode == 'link_existing' &&
                _validExistingCases.isNotEmpty) ...[
              DropdownButtonFormField<String>(
                key: const Key('investigator_link_case_dropdown'),
                initialValue: _sanitizeLinkedCaseId(_linkedCaseId),
                isExpanded: true,
                menuMaxHeight: 360,
                dropdownColor: AppTheme.surfaceHighlight,
                decoration: InputDecoration(
                  labelText: 'Select Existing Vault Case',
                  filled: true,
                  fillColor: AppTheme.surfaceHighlight,
                  border: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(12),
                  ),
                ),
                items: _validExistingCases
                    .map(
                      (c) {
                        final rawLabel = (c['label'] as String?)?.trim();
                        final title = (c['title'] as String?)?.trim();
                        final baseLabel = (rawLabel != null && rawLabel.isNotEmpty)
                            ? rawLabel
                            : ((title != null && title.isNotEmpty)
                                ? title
                                : (c['id'] as String));
                        final display =
                            c['isLocked'] == true ? '🔒 $baseLabel' : baseLabel;
                        return DropdownMenuItem<String>(
                          value: c['id'] as String,
                          child: Text(
                            display,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(color: AppTheme.text, fontSize: 13),
                          ),
                        );
                      },
                    )
                    .toList(),
                onChanged: (v) => setState(() => _linkedCaseId = v),
              ),
            ],

            const SizedBox(height: 14),
            Row(
              children: [
                Expanded(
                  child: Text(
                    'Quick-Start Chart Defaults',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      color: AppTheme.secondary,
                      fontSize: 11.5,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ),
                const SizedBox(width: 6),
                TextButton(
                  style: TextButton.styleFrom(
                    visualDensity: AppDensity.compact,
                  ),
                  onPressed: () =>
                      Navigator.pushNamed(context, '/chart_defaults'),
                  child: const Text(
                    'All 35+ Options...',
                    style: TextStyle(fontSize: 11.5),
                  ),
                ),
              ],
            ),
            DropdownButtonFormField<String>(
              initialValue: kBuiltinHouseSystems.any((h) => h.code == _hsys)
                  ? _hsys
                  : 'W',
              isExpanded: true,
              dropdownColor: AppTheme.surfaceHighlight,
              decoration: InputDecoration(
                labelText: 'Default House System',
                filled: true,
                fillColor: AppTheme.surfaceHighlight,
                border: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(12),
                ),
              ),
              items: kBuiltinHouseSystems
                  .map(
                    (h) => DropdownMenuItem<String>(
                      value: h.code,
                      child: Text(
                        '${h.code} — ${h.label}',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(color: AppTheme.text, fontSize: 12.5),
                      ),
                    ),
                  )
                  .toList(),
              onChanged: (v) {
                if (v != null) setState(() => _hsys = v);
              },
            ),
            const SizedBox(height: 8),
            Wrap(
              spacing: 6,
              runSpacing: 6,
              children: [
                for (final zm in [
                  ('tropical', 'Tropical'),
                  ('sidereal', 'Sidereal'),
                  ('actual_sky', l10nOf(context).setCdActualSky),
                  ('draconic', 'Draconic'),
                ])
                  ChoiceChip(
                    label: Text(zm.$2, style: const TextStyle(fontSize: 11.5)),
                    selected: _zodiacMode == zm.$1,
                    onSelected: (_) => setState(() => _zodiacMode = zm.$1),
                  ),
              ],
            ),
            if (_zodiacMode == 'sidereal') ...[
              const SizedBox(height: 8),
              DropdownButtonFormField<int>(
                initialValue: kBuiltinAyanamsas.any((a) => a.id == _ayanamsaId)
                    ? _ayanamsaId
                    : kBuiltinAyanamsas.first.id,
                isExpanded: true,
                dropdownColor: AppTheme.surfaceHighlight,
                decoration: InputDecoration(
                  labelText: 'Default Ayanamsa',
                  filled: true,
                  fillColor: AppTheme.surfaceHighlight,
                  border: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(12),
                  ),
                ),
                items: kBuiltinAyanamsas
                    .map(
                      (a) => DropdownMenuItem<int>(
                        value: a.id,
                        child: Text(
                          a.label,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(color: AppTheme.text, fontSize: 12.5),
                        ),
                      ),
                    )
                    .toList(),
                onChanged: (v) {
                  if (v != null) setState(() => _ayanamsaId = v);
                },
              ),
            ],

            if (_validationError != null) ...[
              const SizedBox(height: 10),
              Text(
                _validationError!,
                style: TextStyle(color: AppTheme.error, fontSize: 12),
              ),
            ],

            const SizedBox(height: 16),
            FilledButton.icon(
              key: const Key('investigator_create_save_btn'),
              onPressed: _save,
              icon: const Icon(PIcons.check_rounded, size: 18),
              label: Text(
                _caseMode == 'create_new'
                    ? 'Save & Create My Case'
                    : 'Save Investigator Profile',
              ),
            ),
            const SizedBox(height: 8),
            TextButton(
              key: const Key('investigator_skip_btn'),
              onPressed: () {
                AppThemeController.instance.dismissInvestigatorPrompt();
                Navigator.pop(context, null);
              },
              child: Text(
                widget.isFirstRun ? 'Skip for Now' : 'Cancel',
                style: TextStyle(color: AppTheme.textMuted),
              ),
            ),
            ],
          ),
        ),
      ),
    );
  }
}
