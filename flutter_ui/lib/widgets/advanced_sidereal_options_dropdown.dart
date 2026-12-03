import 'package:flutter/material.dart';
import '../ffi_bridge.dart';
import '../theme.dart';
import '../icons/parabola_icons.dart';
import '../design_tokens.dart';

/// Validated option descriptors shared across the dropdown & Observatory UI.
class SiderealOptionSpec {
  final String id;
  final String label;
  final String subtitle;
  const SiderealOptionSpec(this.id, this.label, this.subtitle);
}

const List<SiderealOptionSpec> kPrecessionModelSpecs = [
  SiderealOptionSpec(
    'vondrak2011',
    'Vondrák 2011',
    'Long-term ecliptic & equator precession (-200,000 .. +200,000 yr)',
  ),
  SiderealOptionSpec(
    'iau2006',
    'IAU 2006 (P03)',
    'Modern astronomical standard (-2000 .. +4000 CE)',
  ),
  SiderealOptionSpec(
    'iau2000',
    'IAU 2000',
    'Mathews/Lieske IAU 2000 precession (1000 .. 3000 CE)',
  ),
  SiderealOptionSpec(
    'legacyIau1976',
    'Legacy IAU 1976',
    'Lieske FK5 historical compatibility (1800 .. 2200 CE)',
  ),
  SiderealOptionSpec(
    'laskar1986',
    'Laskar 1986',
    '10th-order secular polynomial (-10,000 .. +10,000 yr)',
  ),
];

const List<SiderealOptionSpec> kNutationModelSpecs = [
  SiderealOptionSpec(
    'iau2000A',
    'IAU 2000A (Full + P03)',
    '1,365-term MHB2000 series (~0.2 mas)',
  ),
  SiderealOptionSpec(
    'iau2000B',
    'IAU 2000B (77-Term)',
    'Fast 77-term lunisolar model (~1 mas, reference default)',
  ),
  SiderealOptionSpec(
    'iau1980',
    'IAU 1980 (FK5 Legacy)',
    'Wahr/Seidelmann 106-term series for Legacy IAU 1976 only',
  ),
  SiderealOptionSpec(
    'none',
    'None (Mean Frame)',
    'Zero nutation (Δψ = 0, Δε = 0) for mean/fixed frames',
  ),
];

const List<SiderealOptionSpec> kReferenceFrameSpecs = [
  SiderealOptionSpec(
    'eclipticOfDate',
    'True Ecliptic of Date',
    'True equator and equinox of date (includes precession + nutation)',
  ),
  SiderealOptionSpec(
    'meanEclipticOfDate',
    'Mean Ecliptic of Date',
    'Precessed mean ecliptic of date without nutation',
  ),
  SiderealOptionSpec(
    'j2000',
    'Fixed J2000.0 Ecliptic',
    'Standard epoch J2000.0 (JD 2451545.0 TT) mean ecliptic',
  ),
  SiderealOptionSpec(
    'b1950',
    'Fixed B1950.0 Ecliptic',
    'Historical Besselian 1950.0 (JD 2433282.4235 TT) ecliptic',
  ),
  SiderealOptionSpec(
    'fixedEpoch',
    'Fixed Reference Epoch (t0)',
    'Custom reference epoch ecliptic for precession-corrected charts',
  ),
  SiderealOptionSpec(
    'solarSystemInvariable',
    'Solar-System Invariable Plane',
    'Fixed Souami & Souchay 2012 angular-momentum plane (SE_SIDBIT_SSY_PLANE)',
  ),
  SiderealOptionSpec(
    'galactic',
    'IAU Galactic Plane',
    'IAU 1958 / Hipparcos Galactic coordinate frame (l, b)',
  ),
  SiderealOptionSpec(
    'experimentalInstantaneousInvariable',
    'Instantaneous Invariable (Experimental)',
    'Dynamic DE441 instantaneous barycentric L = Σ GM r×v plane',
  ),
];

const List<SiderealOptionSpec> kProjectionMethodSpecs = [
  SiderealOptionSpec(
    'traditionalAyanamshaSubtraction',
    'Traditional Subtraction',
    'Compute tropical longitude of date and subtract ayanamsha',
  ),
  SiderealOptionSpec(
    'eclipticOfDateConsistent',
    'Consistent 3D Ecliptic',
    'Full 3D reference-frame transformation along ecliptic of date',
  ),
  SiderealOptionSpec(
    'referenceEpochProjection',
    'Fixed Epoch (t0) Projection',
    'Project positions onto fixed reference-epoch ecliptic plane',
  ),
  SiderealOptionSpec(
    'fixedStarBound',
    'Fixed-Star-Bound Ecliptic',
    'Continuously lock zero point to 3D space-motion stellar anchor',
  ),
  SiderealOptionSpec(
    'solarSystemPlaneProjection',
    'Solar-System Plane Projection',
    'Project positions onto Solar-System Invariable Plane',
  ),
];

const List<SiderealOptionSpec> kStellarAnchorSpecs = [
  SiderealOptionSpec('spica', 'Spica (α Vir)', '180.0'),
  SiderealOptionSpec('revatiZetaPsc', 'Revati (ζ Psc)', '359.8333333'),
  SiderealOptionSpec('pushyaDeltaCnc', 'Pushya (δ Cnc)', '106.0'),
  SiderealOptionSpec('mulaLambdaSco', 'Mula (λ Sco / Shaula)', '240.0'),
  SiderealOptionSpec('aldebaran', 'Aldebaran (α Tau)', '45.0'),
  SiderealOptionSpec('regulus', 'Regulus (α Leo)', '120.0'),
  SiderealOptionSpec('antares', 'Antares (α Sco)', '240.0'),
  SiderealOptionSpec('galacticCenterSgrA', 'Galactic Center (Sgr A*)', '240.0'),
];

const List<Map<String, dynamic>> kBuiltinSiderealPresets = [
  {
    'id': 'swiss_eph_default',
    'label': 'Standard',
    'summary': 'Vondrák 2011 • IAU 2000B • Traditional Ecliptic',
    'precession': 'vondrak2011',
    'nutation': 'iau2000B',
    'frame': 'eclipticOfDate',
    'projection': 'traditionalAyanamshaSubtraction',
  },
  {
    'id': 'modern_iau2006a',
    'label': 'Modern IAU 2006 / 2000A (P03)',
    'summary': 'IAU 2006 • IAU 2000A • Consistent 3D Matrix',
    'precession': 'iau2006',
    'nutation': 'iau2000A',
    'frame': 'eclipticOfDate',
    'projection': 'eclipticOfDateConsistent',
  },
  {
    'id': 'deep_time_vondrak',
    'label': 'Deep-Time Vondrák 2011 (±200k yr)',
    'summary': 'Vondrák 2011 • IAU 2000A • Extended DE441 Span',
    'precession': 'vondrak2011',
    'nutation': 'iau2000A',
    'frame': 'eclipticOfDate',
    'projection': 'eclipticOfDateConsistent',
  },
  {
    'id': 'fixed_j2000',
    'label': 'Fixed J2000.0 Ecliptic',
    'summary': 'IAU 2006 • Mean J2000.0 Reference Ecliptic',
    'precession': 'iau2006',
    'nutation': 'none',
    'frame': 'j2000',
    'projection': 'referenceEpochProjection',
  },
  {
    'id': 'fixed_b1950',
    'label': 'Fixed B1950.0 Ecliptic',
    'summary': 'Legacy IAU 1976 • Zero Nutation • B1950.0 Plane',
    'precession': 'legacyIau1976',
    'nutation': 'none',
    'frame': 'b1950',
    'projection': 'referenceEpochProjection',
  },
  {
    'id': 'solar_system_invariable',
    'label': 'Solar-System Invariable Plane',
    'summary': 'Souami & Souchay 2012 Invariable Plane',
    'precession': 'iau2006',
    'nutation': 'iau2000A',
    'frame': 'solarSystemInvariable',
    'projection': 'solarSystemPlaneProjection',
  },
  {
    'id': 'star_locked_spica',
    'label': 'Star-Locked Spica (True Chitrapaksha)',
    'summary': 'α Vir ICRS Space Motion pinned at 0° Libra',
    'precession': 'iau2006',
    'nutation': 'iau2000A',
    'frame': 'eclipticOfDate',
    'projection': 'fixedStarBound',
    'ayanamshaKind': 'trueChitrapaksha',
    'ayanamshaId': 27,
  },
  {
    'id': 'star_locked_galcent',
    'label': 'Star-Locked Galactic Center (Sgr A*)',
    'summary': 'Sgr A* VLBI Position pinned at 0° Sagittarius',
    'precession': 'iau2006',
    'nutation': 'iau2000A',
    'frame': 'eclipticOfDate',
    'projection': 'fixedStarBound',
    'ayanamshaKind': 'galacticCenter0Sag',
    'ayanamshaId': 17,
  },
];

const Map<int, String> _kAyanamshaKindByPresetId = {
  0: 'faganBradley',
  1: 'lahiri',
  3: 'raman',
  5: 'krishnamurti',
  7: 'yukteshwar',
  8: 'suryasiddhanta',
  11: 'aryabhata',
  14: 'babylonianKugler1',
  15: 'babylonianHuber',
  17: 'galacticCenter0Sag',
  18: 'j2000',
  20: 'b1950',
  21: 'suryasiddhanta',
  27: 'trueChitrapaksha',
  28: 'trueRevati',
  29: 'truePushya',
  30: 'galacticCenterBrand',
  31: 'cochrane',
  34: 'aldebaran15Tau',
  35: 'hipparchos',
  36: 'trueMula',
  40: 'valensMoon',
  41: 'lahiri1940',
  42: 'lahiriVp285',
  43: 'krishnamurtiVp291',
  45: 'babylonianBritton',
  46: 'lahiriIcrc',
};

String ayanamshaKindFromPresetId(int id) =>
    _kAyanamshaKindByPresetId[id] ?? 'presetId';

Map<String, dynamic> buildAyanamshaJsonFromPresetId(int id) {
  final kind = ayanamshaKindFromPresetId(id);
  if (kind == 'presetId') {
    return {'kind': 'presetId', 'params': id};
  }
  return {'kind': kind};
}

List<String> compatibleNutationIds(String precessionId, String frameId) {
  if (frameId == 'meanEclipticOfDate' ||
      frameId == 'j2000' ||
      frameId == 'b1950' ||
      frameId == 'fixedEpoch') {
    return const ['none'];
  }
  if (precessionId == 'legacyIau1976') {
    return frameId == 'eclipticOfDate'
        ? const ['iau1980', 'iau2000B']
        : const ['iau1980', 'iau2000B', 'none'];
  }
  if (frameId == 'eclipticOfDate') {
    return const ['iau2000A', 'iau2000B'];
  }
  return const ['iau2000A', 'iau2000B', 'none'];
}

List<String> compatibleProjectionIds(String frameId) {
  if (frameId == 'solarSystemInvariable' ||
      frameId == 'experimentalInstantaneousInvariable') {
    return const ['solarSystemPlaneProjection'];
  }
  if (frameId == 'j2000' || frameId == 'b1950' || frameId == 'fixedEpoch') {
    return const [
      'referenceEpochProjection',
      'eclipticOfDateConsistent',
      'fixedStarBound',
    ];
  }
  return const [
    'traditionalAyanamshaSubtraction',
    'eclipticOfDateConsistent',
    'referenceEpochProjection',
    'fixedStarBound',
  ];
}

/// Collapsible "Advanced Sidereal Options" configuration card embedded cleanly inside
/// Chart Settings and Create Case screens while keeping casual charts uncluttered.
class AdvancedSiderealOptionsDropdown extends StatefulWidget {
  final Map<String, dynamic>? initialConfig;
  final int ayanamshaId;
  final Map<String, dynamic>? siderealCatalog;
  final ValueChanged<Map<String, dynamic>?> onChanged;
  final ValueChanged<int>? onAyanamshaIdChanged;
  final VoidCallback? onOpenObservatory;
  final double? currentJdUt;
  final List<int>? bodyIds;
  final bool initiallyExpanded;

  const AdvancedSiderealOptionsDropdown({
    super.key,
    this.initialConfig,
    required this.ayanamshaId,
    this.siderealCatalog,
    required this.onChanged,
    this.onAyanamshaIdChanged,
    this.onOpenObservatory,
    this.currentJdUt,
    this.bodyIds,
    this.initiallyExpanded = false,
  });

  @override
  State<AdvancedSiderealOptionsDropdown> createState() =>
      _AdvancedSiderealOptionsDropdownState();
}

class _AdvancedSiderealOptionsDropdownState
    extends State<AdvancedSiderealOptionsDropdown> {
  late bool _expanded;
  String? _presetId;
  String _presetName = 'Standard';
  String _precession = 'vondrak2011';
  String _nutation = 'iau2000B';
  String _frameBias = 'iau2006';
  String _frame = 'eclipticOfDate';
  String _projection = 'traditionalAyanamshaSubtraction';
  String _timeScale = 'ut';
  String _backend = 'auto';
  bool _allowExtrapolated = false;

  // Custom / fixed epoch & star anchor controls
  String _ayanamshaMode = 'standard'; // standard | custom | star
  String _starKey = 'spica';
  late TextEditingController _starTargetCtrl;
  late TextEditingController _fixedEpochYearCtrl;
  late TextEditingController _customEpochYearCtrl;
  late TextEditingController _customOffsetDegCtrl;

  String? _compatibilityNotice;
  List<Map<String, dynamic>> _savedPresets = const [];

  @override
  void initState() {
    super.initState();
    _expanded = widget.initiallyExpanded;
    _starTargetCtrl = TextEditingController(text: '180.0');
    _fixedEpochYearCtrl = TextEditingController(text: '2000.0');
    _customEpochYearCtrl = TextEditingController(text: '2000.0');
    _customOffsetDegCtrl = TextEditingController(text: '23.85305');
    _hydrateFromInitial(widget.initialConfig);
    _loadSavedPresets();
  }

  @override
  void didUpdateWidget(covariant AdvancedSiderealOptionsDropdown oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.ayanamshaId != widget.ayanamshaId &&
        _ayanamshaMode == 'standard' &&
        widget.initialConfig != null) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) _emitConfig();
      });
    }
  }

  void _loadSavedPresets() {
    final raw = widget.siderealCatalog?['savedPresets'];
    if (raw is List) {
      _savedPresets = asMapList(raw);
    } else if (ParabolaBridge.isAvailable) {
      try {
        _savedPresets = ParabolaBridge().listSiderealPresets();
      } catch (_) {}
    }
  }

  void _hydrateFromInitial(Map<String, dynamic>? cfg) {
    if (cfg == null) return;
    final prec = cfg['precession'];
    if (prec is Map && prec['kind'] is String) {
      _precession = prec['kind'] as String;
    }
    if (cfg['nutation'] is String) _nutation = cfg['nutation'] as String;
    if (cfg['frameBias'] is String) _frameBias = cfg['frameBias'] as String;
    final fr = cfg['frame'];
    if (fr is Map && fr['kind'] is String) {
      _frame = fr['kind'] as String;
      if (_frame == 'fixedEpoch' && fr['params'] is Map) {
        final day = (fr['params']['day'] as num?)?.toDouble() ?? 2451545.0;
        final frac = (fr['params']['fraction'] as num?)?.toDouble() ?? 0.0;
        final yr = 2000.0 + ((day + frac) - 2451545.0) / 365.25;
        _fixedEpochYearCtrl.text = yr.toStringAsFixed(2);
      }
    }
    if (cfg['projection'] is String) {
      _projection = cfg['projection'] as String;
    }
    if (cfg['timeScale'] is String) _timeScale = cfg['timeScale'] as String;
    if (cfg['backend'] is String) _backend = cfg['backend'] as String;
    _allowExtrapolated = cfg['allowExtrapolatedEpochs'] == true;
    _presetName = (cfg['presetName'] as String?) ?? _presetName;

    final aya = cfg['ayanamsha'];
    if (aya is Map && aya['kind'] == 'custom' && aya['params'] is Map) {
      final p = aya['params'] as Map;
      if (p['stellarAnchor'] is Map) {
        _ayanamshaMode = 'star';
        _starKey = (p['stellarAnchor']['kind'] as String?) ?? 'spica';
        final targetRad =
            (p['starTargetLongitudeRad'] as num?)?.toDouble() ?? 3.1415926535;
        _starTargetCtrl.text =
            (targetRad * 180.0 / 3.141592653589793).toStringAsFixed(4);
      } else {
        _ayanamshaMode = 'custom';
        final ep = p['referenceEpoch'] as Map?;
        final d = (ep?['day'] as num?)?.toDouble() ?? 2451545.0;
        final f = (ep?['fraction'] as num?)?.toDouble() ?? 0.0;
        final yr = 2000.0 + ((d + f) - 2451545.0) / 365.25;
        _customEpochYearCtrl.text = yr.toStringAsFixed(2);
        final offRad = (p['referenceOffset'] as num?)?.toDouble() ?? 0.0;
        _customOffsetDegCtrl.text =
            (offRad * 180.0 / 3.141592653589793).toStringAsFixed(6);
      }
    } else {
      _ayanamshaMode = 'standard';
    }
  }

  @override
  void dispose() {
    _starTargetCtrl.dispose();
    _fixedEpochYearCtrl.dispose();
    _customEpochYearCtrl.dispose();
    _customOffsetDegCtrl.dispose();
    super.dispose();
  }

  Map<String, dynamic> _julianDateFromYear(double year) {
    final jd = 2451545.0 + (year - 2000.0) * 365.25;
    final day = jd.floorToDouble();
    return {'day': day, 'fraction': jd - day};
  }

  void _enforceCompatibility({String? notice}) {
    String? autoMsg = notice;
    final allowedNut = compatibleNutationIds(_precession, _frame);
    if (!allowedNut.contains(_nutation)) {
      final prev = _nutation;
      _nutation = allowedNut.first;
      autoMsg =
          'Adjusted Nutation ($prev → $_nutation) for mathematical consistency.';
    }
    final allowedProj = compatibleProjectionIds(_frame);
    if (!allowedProj.contains(_projection)) {
      _projection = allowedProj.first;
      autoMsg ??= 'Adjusted Projection Method for selected reference plane.';
    }
    if (_frame == 'j2000' || _frame == 'b1950' || _frame == 'fixedEpoch') {
      _frameBias = 'none';
    } else if (_precession == 'legacyIau1976') {
      _frameBias = 'none';
    } else if (_precession == 'iau2000') {
      _frameBias = 'iau2000';
    } else {
      _frameBias = 'iau2006';
    }
    _compatibilityNotice = autoMsg;
  }

  Map<String, dynamic> _buildConfigMap() {
    final Map<String, dynamic> ayanamshaJson;
    if (_ayanamshaMode == 'star') {
      final targetDeg = double.tryParse(_starTargetCtrl.text.trim()) ?? 180.0;
      const degToRad = 3.141592653589793 / 180.0;
      ayanamshaJson = {
        'kind': 'custom',
        'params': {
          'referenceEpoch': {'day': 2451545.0, 'fraction': 0.0},
          'epochIsUt': false,
          'referenceOffset': 0.0,
          'referenceFrame': {'kind': 'j2000'},
          'model': {'kind': _precession},
          'stellarAnchor': {'kind': _starKey},
          'starTargetLongitudeRad': targetDeg * degToRad,
          'metadata': {
            'key': 'star_$_starKey',
            'name': 'Star-Locked ($_starKey @ ${targetDeg.toStringAsFixed(2)}°)',
            'description': 'Dynamic ICRS 3D space-motion stellar zero-point',
            'source': 'Custom UI Definition',
            'stellarAnchor': _starKey,
          },
        },
      };
    } else if (_ayanamshaMode == 'custom') {
      final epYr = double.tryParse(_customEpochYearCtrl.text.trim()) ?? 2000.0;
      final offDeg = double.tryParse(_customOffsetDegCtrl.text.trim()) ?? 23.85;
      const degToRad = 3.141592653589793 / 180.0;
      ayanamshaJson = {
        'kind': 'custom',
        'params': {
          'referenceEpoch': _julianDateFromYear(epYr),
          'epochIsUt': false,
          'referenceOffset': offDeg * degToRad,
          'referenceFrame': {'kind': 'eclipticOfDate'},
          'model': {'kind': _precession},
          'metadata': {
            'key': 'custom_epoch',
            'name': 'Custom (${offDeg.toStringAsFixed(4)}° @ ${epYr.toStringAsFixed(1)})',
            'description': 'User-defined reference epoch and zero-point offset',
            'source': 'Custom UI Definition',
            'referenceOffsetDeg': offDeg,
          },
        },
      };
    } else {
      ayanamshaJson = buildAyanamshaJsonFromPresetId(widget.ayanamshaId);
    }

    final Map<String, dynamic> frameJson;
    if (_frame == 'fixedEpoch') {
      final yr = double.tryParse(_fixedEpochYearCtrl.text.trim()) ?? 2000.0;
      frameJson = {'kind': 'fixedEpoch', 'params': _julianDateFromYear(yr)};
    } else {
      frameJson = {'kind': _frame};
    }

    return {
      'precession': {'kind': _precession},
      'nutation': _nutation,
      'frameBias': _frameBias,
      'ayanamsha': ayanamshaJson,
      'frame': frameJson,
      'projection': _projection,
      'timeScale': _timeScale,
      'backend': _backend,
      'allowExtrapolatedEpochs': _allowExtrapolated,
      'presetName': _presetName,
    };
  }

  void _emitConfig() {
    widget.onChanged(_buildConfigMap());
  }

  void _applyBuiltinPreset(Map<String, dynamic> preset) {
    setState(() {
      _presetId = preset['id'] as String?;
      _presetName = preset['label'] as String? ?? 'Custom Preset';
      _precession = preset['precession'] as String? ?? 'iau2006';
      _nutation = preset['nutation'] as String? ?? 'iau2000A';
      _frame = preset['frame'] as String? ?? 'eclipticOfDate';
      _projection =
          preset['projection'] as String? ?? 'eclipticOfDateConsistent';
      _ayanamshaMode = 'standard';
      _enforceCompatibility();
    });
    final ayaId = preset['ayanamshaId'] as int?;
    if (ayaId != null && widget.onAyanamshaIdChanged != null) {
      widget.onAyanamshaIdChanged!(ayaId);
    }
    _emitConfig();
  }

  Future<void> _promptSavePreset() async {
    final ctrl = TextEditingController(text: _presetName);
    final String? rawName;
    try {
      rawName = await showDialog<String>(
        context: context,
        builder: (ctx) => AlertDialog(
          title: const Text('Save Sidereal Research Preset'),
          content: TextField(
            controller: ctrl,
            autofocus: true,
            decoration: const InputDecoration(hintText: 'Preset display name'),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx),
              child: const Text('CANCEL'),
            ),
            ElevatedButton(
              onPressed: () => Navigator.pop(ctx, ctrl.text.trim()),
              child: const Text('SAVE'),
            ),
          ],
        ),
      );
    } finally {
      ctrl.dispose();
    }
    if (rawName == null || rawName.isEmpty || !mounted) return;
    final name = rawName;
    final cfg = _buildConfigMap()..['presetName'] = name;
    final id = name
        .toLowerCase()
        .replaceAll(RegExp(r'[^a-z0-9]+'), '_')
        .replaceAll(RegExp(r'^_|_$'), '');
    final entry = {
      'id': id.isEmpty ? 'custom_preset' : id,
      'label': name,
      'summary': '$_precession • $_nutation • $_frame',
      'config': cfg,
    };
    if (ParabolaBridge.isAvailable) {
      try {
        final next = ParabolaBridge().saveSiderealPreset(entry);
        if (mounted) {
          setState(() {
            _savedPresets = next;
            _presetName = name;
          });
        }
      } catch (_) {}
    } else if (mounted) {
      setState(() {
        _savedPresets = [..._savedPresets, entry];
        _presetName = name;
      });
    }
    widget.onChanged(cfg);
  }

  void _openObservatory() {
    if (widget.onOpenObservatory != null) {
      widget.onOpenObservatory!();
      return;
    }
    Navigator.pushNamed(
      context,
      '/sidereal_observatory',
      arguments: {
        'jdUt': widget.currentJdUt ?? 2451545.0,
        if (widget.bodyIds != null) 'bodyIds': widget.bodyIds,
        'initialConfig': _buildConfigMap(),
        'ayanamshaId': widget.ayanamshaId,
      },
    );
  }

  void _selectModelOption(VoidCallback assign) {
    setState(() {
      assign();
      _presetId = null;
      _presetName = 'Custom Configuration';
      _enforceCompatibility();
    });
    _emitConfig();
  }

  String _labelFor(List<SiderealOptionSpec> list, String id) {
    for (final s in list) {
      if (s.id == id) return s.label;
    }
    return id;
  }

  @override
  Widget build(BuildContext context) {
    final allowedNutIds = compatibleNutationIds(_precession, _frame);
    final allowedProjIds = compatibleProjectionIds(_frame);
    final activeSummary =
        '${_labelFor(kPrecessionModelSpecs, _precession)} · ${_labelFor(kNutationModelSpecs, _nutation)} · ${_labelFor(kReferenceFrameSpecs, _frame)}';

    return Material(
      key: const Key('advanced_sidereal_options_dropdown'),
      color: AppTheme.background,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(12),
        side: BorderSide(
          color: _expanded
              ? AppTheme.secondary.withValues(alpha: 0.6)
              : AppTheme.border,
        ),
      ),
      clipBehavior: Clip.antiAlias,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          InkWell(
            key: const Key('advanced_sidereal_options_toggle'),
            onTap: () => setState(() => _expanded = !_expanded),
            borderRadius: BorderRadius.circular(12),
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
              child: Row(
                children: [
                  Icon(
                    PIcons.auto_awesome_rounded,
                    size: 17,
                    color: AppTheme.secondary,
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          'Advanced Sidereal Options',
                          style: TextStyle(
                            color: AppTheme.text,
                            fontSize: 12,
                            fontWeight: FontWeight.w800,
                            letterSpacing: 0.4,
                          ),
                        ),
                        const SizedBox(height: 2),
                        Text(
                          activeSummary,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            color: AppTheme.textMuted,
                            fontSize: 10,
                          ),
                        ),
                      ],
                    ),
                  ),
                  Icon(
                    _expanded
                        ? PIcons.keyboard_arrow_up_rounded
                        : PIcons.keyboard_arrow_down_rounded,
                    color: AppTheme.secondary,
                    size: 20,
                  ),
                ],
              ),
            ),
          ),
          if (_expanded) ...[
            Divider(height: 1, color: AppTheme.border),
            Padding(
              padding: const EdgeInsets.all(12),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Row(
                    children: [
                      Text(
                        'RESEARCH PRESETS',
                        style: TextStyle(
                          color: AppTheme.secondary,
                          fontSize: 10,
                          fontWeight: FontWeight.w800,
                          letterSpacing: 0.9,
                        ),
                      ),
                      const Spacer(),
                      TextButton.icon(
                        onPressed: _promptSavePreset,
                        icon: const Icon(PIcons.bookmark_add_outlined, size: 14),
                        label: const Text('Save', style: TextStyle(fontSize: 11)),
                        style: TextButton.styleFrom(
                          foregroundColor: AppTheme.secondary,
                          padding: const EdgeInsets.symmetric(horizontal: 6),
                          visualDensity: AppDensity.compact,
                        ),
                      ),
                      TextButton(
                        onPressed: () {
                          _applyBuiltinPreset(kBuiltinSiderealPresets.first);
                        },
                        style: TextButton.styleFrom(
                          foregroundColor: AppTheme.textMuted,
                          padding: const EdgeInsets.symmetric(horizontal: 6),
                          visualDensity: AppDensity.compact,
                        ),
                        child: const Text('Reset', style: TextStyle(fontSize: 11)),
                      ),
                    ],
                  ),
                  const SizedBox(height: 6),
                  Wrap(
                    spacing: 6,
                    runSpacing: 6,
                    children: [
                      ...kBuiltinSiderealPresets.map((p) {
                        final id = p['id'] as String;
                        final selected = _presetId == id;
                        return ChoiceChip(
                          key: Key('sidereal_preset_$id'),
                          label: Text(
                            p['label'] as String,
                            style: TextStyle(
                              color: selected ? Colors.white : AppTheme.textMuted,
                              fontSize: 10,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                          selected: selected,
                          selectedColor: AppTheme.primary,
                          backgroundColor: AppTheme.surface,
                          visualDensity: AppDensity.compact,
                          onSelected: (_) => _applyBuiltinPreset(p),
                        );
                      }),
                      ..._savedPresets.map((sp) {
                        final id = sp['id'] as String? ?? 'saved';
                        return InputChip(
                          label: Text(
                            sp['label'] as String? ?? id,
                            style: const TextStyle(fontSize: 10),
                          ),
                          backgroundColor: AppTheme.surfaceHighlight,
                          visualDensity: AppDensity.compact,
                          onPressed: () {
                            final rawCfg = (sp['config'] as Map?)
                                ?.cast<String, dynamic>();
                            if (rawCfg != null) {
                              setState(() => _hydrateFromInitial(rawCfg));
                              widget.onChanged(rawCfg);
                            }
                          },
                          onDeleted: ParabolaBridge.isAvailable
                              ? () {
                                  final next =
                                      ParabolaBridge().deleteSiderealPreset(id);
                                  setState(() => _savedPresets = next);
                                }
                              : null,
                        );
                      }),
                    ],
                  ),
                  if (_compatibilityNotice != null) ...[
                    const SizedBox(height: 10),
                    Container(
                      padding: const EdgeInsets.all(8),
                      decoration: BoxDecoration(
                        color: AppTheme.warning.withValues(alpha: 0.12),
                        borderRadius: BorderRadius.circular(8),
                        border: Border.all(
                          color: AppTheme.warning.withValues(alpha: 0.4),
                        ),
                      ),
                      child: Text(
                        _compatibilityNotice!,
                        style: TextStyle(
                          color: AppTheme.warning,
                          fontSize: 11,
                        ),
                      ),
                    ),
                  ],
                  const SizedBox(height: 12),

                  _buildDropdownField(
                    fieldKey: const Key('sidereal_precession_dropdown'),
                    label: 'PRECESSION MODEL',
                    value: _precession,
                    items: kPrecessionModelSpecs,
                    onChanged: (val) =>
                        _selectModelOption(() => _precession = val),
                  ),
                  const SizedBox(height: 10),

                  _buildDropdownField(
                    fieldKey: const Key('sidereal_nutation_dropdown'),
                    label: 'NUTATION MODEL (COMPATIBILITY-FILTERED)',
                    value: _nutation,
                    items: kNutationModelSpecs
                        .where((s) => allowedNutIds.contains(s.id))
                        .toList(),
                    onChanged: (val) =>
                        _selectModelOption(() => _nutation = val),
                  ),
                  const SizedBox(height: 10),

                  _buildDropdownField(
                    fieldKey: const Key('sidereal_frame_dropdown'),
                    label: 'REFERENCE FRAME / PLANE',
                    value: _frame,
                    items: kReferenceFrameSpecs,
                    onChanged: (val) => _selectModelOption(() => _frame = val),
                  ),
                  if (_frame == 'experimentalInstantaneousInvariable') ...[
                    const SizedBox(height: 6),
                    Container(
                      padding: const EdgeInsets.symmetric(
                          horizontal: 10, vertical: 6),
                      decoration: BoxDecoration(
                        color: AppTheme.warning.withValues(alpha: 0.12),
                        borderRadius: BorderRadius.circular(6),
                      ),
                      child: Text(
                        'EXPERIMENTAL: Dynamic barycentric DE441 L = Σ GM r×v plane varies smoothly at the sub-arcsecond level across planetary cycles.',
                        style: TextStyle(color: AppTheme.warning, fontSize: 10),
                      ),
                    ),
                  ],
                  if (_frame == 'fixedEpoch') ...[
                    const SizedBox(height: 8),
                    TextField(
                      controller: _fixedEpochYearCtrl,
                      keyboardType: const TextInputType.numberWithOptions(
                          decimal: true, signed: true),
                      style: TextStyle(color: AppTheme.text, fontSize: 12),
                      decoration: const InputDecoration(
                        labelText: 'Fixed Reference Epoch Year (Julian CE)',
                        isDense: true,
                      ),
                      onChanged: (_) => _emitConfig(),
                    ),
                  ],
                  const SizedBox(height: 10),

                  _buildDropdownField(
                    fieldKey: const Key('sidereal_projection_dropdown'),
                    label: 'PROJECTION / REALIZATION METHOD',
                    value: _projection,
                    items: kProjectionMethodSpecs
                        .where((s) => allowedProjIds.contains(s.id))
                        .toList(),
                    onChanged: (val) =>
                        _selectModelOption(() => _projection = val),
                  ),
                  const SizedBox(height: 12),

                  Text(
                    'ZERO-POINT / AYANAMSHA REALIZATION',
                    style: TextStyle(
                      color: AppTheme.secondary,
                      fontSize: 10,
                      fontWeight: FontWeight.w800,
                      letterSpacing: 0.9,
                    ),
                  ),
                  const SizedBox(height: 6),
                  Wrap(
                    spacing: 6,
                    runSpacing: 6,
                    children: [
                      for (final mode in const [
                        ('standard', 'Built-in'),
                        ('custom', 'Custom Epoch'),
                        ('star', 'Star Anchor'),
                      ])
                        ChoiceChip(
                          label: Text(mode.$2,
                              style: const TextStyle(fontSize: 11)),
                          selected: _ayanamshaMode == mode.$1,
                          selectedColor: AppTheme.primary,
                          backgroundColor: AppTheme.surface,
                          onSelected: (_) {
                            setState(() {
                              _ayanamshaMode = mode.$1;
                              if (mode.$1 == 'star') {
                                _projection = 'fixedStarBound';
                                _enforceCompatibility();
                              }
                            });
                            _emitConfig();
                          },
                        ),
                    ],
                  ),
                  if (_ayanamshaMode == 'custom') ...[
                    const SizedBox(height: 8),
                    Row(
                      children: [
                        Expanded(
                          child: TextField(
                            controller: _customEpochYearCtrl,
                            keyboardType: const TextInputType.numberWithOptions(
                                decimal: true, signed: true),
                            style: TextStyle(color: AppTheme.text, fontSize: 12),
                            decoration: const InputDecoration(
                              labelText: 'Epoch Year t0',
                              isDense: true,
                            ),
                            onChanged: (_) => _emitConfig(),
                          ),
                        ),
                        const SizedBox(width: 8),
                        Expanded(
                          child: TextField(
                            controller: _customOffsetDegCtrl,
                            keyboardType: const TextInputType.numberWithOptions(
                                decimal: true, signed: true),
                            style: TextStyle(color: AppTheme.text, fontSize: 12),
                            decoration: const InputDecoration(
                              labelText: 'Ayanamsha @ t0 (°)',
                              isDense: true,
                            ),
                            onChanged: (_) => _emitConfig(),
                          ),
                        ),
                      ],
                    ),
                  ],
                  if (_ayanamshaMode == 'star') ...[
                    const SizedBox(height: 8),
                    Row(
                      children: [
                        Expanded(
                          flex: 3,
                          child: InputDecorator(
                            decoration: const InputDecoration(
                              labelText: 'Fixed Star Anchor',
                              isDense: true,
                              contentPadding: EdgeInsets.symmetric(
                                  horizontal: 10, vertical: 4),
                            ),
                            child: DropdownButtonHideUnderline(
                              child: DropdownButton<String>(
                                value: _starKey,
                                isExpanded: true,
                                isDense: true,
                                dropdownColor: AppTheme.surfaceHighlight,
                                style: TextStyle(
                                    color: AppTheme.text, fontSize: 12),
                                items: kStellarAnchorSpecs
                                    .map((s) => DropdownMenuItem(
                                          value: s.id,
                                          child: Text(s.label,
                                              overflow: TextOverflow.ellipsis),
                                        ))
                                    .toList(),
                                onChanged: (v) {
                                  if (v == null) return;
                                  final defTarget = kStellarAnchorSpecs
                                      .firstWhere((e) => e.id == v)
                                      .subtitle;
                                  setState(() {
                                    _starKey = v;
                                    _starTargetCtrl.text = defTarget;
                                  });
                                  _emitConfig();
                                },
                              ),
                            ),
                          ),
                        ),
                        const SizedBox(width: 8),
                        Expanded(
                          flex: 2,
                          child: TextField(
                            controller: _starTargetCtrl,
                            keyboardType:
                                const TextInputType.numberWithOptions(decimal: true),
                            style: TextStyle(color: AppTheme.text, fontSize: 12),
                            decoration: const InputDecoration(
                              labelText: 'Target Lon (°)',
                              isDense: true,
                            ),
                            onChanged: (_) => _emitConfig(),
                          ),
                        ),
                      ],
                    ),
                  ],
                  const SizedBox(height: 10),

                  Row(
                    children: [
                      Expanded(
                        child: SwitchListTile.adaptive(
                          value: _timeScale == 'tt',
                          dense: true,
                          contentPadding: EdgeInsets.zero,
                          title: Text(
                            'Input TT Scale',
                            style: TextStyle(color: AppTheme.text, fontSize: 11),
                          ),
                          subtitle: Text(
                            _timeScale == 'tt' ? 'Terrestrial Time' : 'Universal Time (UT)',
                            style: TextStyle(
                                color: AppTheme.textMuted, fontSize: 10),
                          ),
                          onChanged: (v) {
                            setState(() => _timeScale = v ? 'tt' : 'ut');
                            _emitConfig();
                          },
                        ),
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: SwitchListTile.adaptive(
                          value: _allowExtrapolated,
                          dense: true,
                          contentPadding: EdgeInsets.zero,
                          title: Text(
                            'Extrapolate',
                            style: TextStyle(color: AppTheme.text, fontSize: 11),
                          ),
                          subtitle: Text(
                            'Warn past model bounds',
                            style: TextStyle(
                                color: AppTheme.textMuted, fontSize: 10),
                          ),
                          onChanged: (v) {
                            setState(() => _allowExtrapolated = v);
                            _emitConfig();
                          },
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 8),

                  OutlinedButton.icon(
                    key: const Key('open_sidereal_observatory_btn'),
                    onPressed: _openObservatory,
                    icon: const Icon(PIcons.explore_outlined, size: 16),
                    label: const Text(
                      'OPEN SIDEREAL OBSERVATORY',
                      style: TextStyle(
                          fontSize: 11, fontWeight: FontWeight.w800),
                    ),
                    style: OutlinedButton.styleFrom(
                      foregroundColor: AppTheme.secondary,
                      side: BorderSide(
                          color: AppTheme.secondary.withValues(alpha: 0.6)),
                      padding: const EdgeInsets.symmetric(vertical: 10),
                    ),
                  ),
                ],
              ),
            ),
          ],
        ],
      ),
    );
  }

  Widget _buildDropdownField({
    required Key fieldKey,
    required String label,
    required String value,
    required List<SiderealOptionSpec> items,
    required ValueChanged<String> onChanged,
  }) {
    final safeValue =
        items.any((e) => e.id == value) ? value : items.first.id;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          label,
          style: TextStyle(
            color: AppTheme.textMuted,
            fontSize: 10,
            fontWeight: FontWeight.w700,
            letterSpacing: 0.6,
          ),
        ),
        const SizedBox(height: 4),
        InputDecorator(
          decoration: const InputDecoration(
            isDense: true,
            contentPadding: EdgeInsets.symmetric(horizontal: 10, vertical: 4),
          ),
          child: DropdownButtonHideUnderline(
            child: DropdownButton<String>(
              key: fieldKey,
              value: safeValue,
              isExpanded: true,
              isDense: true,
              dropdownColor: AppTheme.surfaceHighlight,
              style: TextStyle(color: AppTheme.text, fontSize: 12),
              items: items
                  .map((spec) => DropdownMenuItem<String>(
                        value: spec.id,
                        child: Text(spec.label, overflow: TextOverflow.ellipsis),
                      ))
                  .toList(),
              onChanged: (v) {
                if (v != null) onChanged(v);
              },
            ),
          ),
        ),
        Padding(
          padding: const EdgeInsets.only(top: 3),
          child: Text(
            items.firstWhere((e) => e.id == safeValue).subtitle,
            style: TextStyle(color: AppTheme.textMuted, fontSize: 10),
          ),
        ),
      ],
    );
  }
}
