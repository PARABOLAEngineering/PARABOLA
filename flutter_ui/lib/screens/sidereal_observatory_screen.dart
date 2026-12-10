import 'dart:math' as math;
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import '../ffi_bridge.dart';
import '../l10n/astro_names.dart';
import '../l10n/parabola_l10n.dart';
import '../theme.dart';
import '../widgets/advanced_sidereal_options_dropdown.dart';
import '../icons/parabola_icons.dart';

class _CompareCandidate {
  final String spec;
  final String label;
  final Color color;
  const _CompareCandidate(this.spec, this.label, this.color);
}

const List<_CompareCandidate> _kDefaultCandidates = [
  _CompareCandidate('lahiri', 'Lahiri (reference default)', Color(0xFF7CE0F4)),
  _CompareCandidate('modern', 'Modern IAU 2006 / 2000A', Color(0xFF5E8BFF)),
  _CompareCandidate('fagan', 'Fagan/Bradley SVP', Color(0xFFF3C969)),
  _CompareCandidate('true_citra', 'True Chitrapaksha (Spica)', Color(0xFF3DDC97)),
  _CompareCandidate('invariable', 'Solar-System Invariable Plane', Color(0xFFFF6B81)),
  _CompareCandidate('j2000_fixed', 'Fixed J2000.0 Ecliptic', Color(0xFFC084FC)),
];

class SiderealObservatoryScreen extends StatefulWidget {
  final double initialJdUt;
  final List<int>? bodyIds;
  final Map<String, dynamic>? initialConfig;
  final int ayanamshaId;
  final bool offlinePreviewOnly;

  const SiderealObservatoryScreen({
    super.key,
    this.initialJdUt = 2451545.0,
    this.bodyIds,
    this.initialConfig,
    this.ayanamshaId = 1,
    this.offlinePreviewOnly = false,
  });

  @override
  State<SiderealObservatoryScreen> createState() =>
      _SiderealObservatoryScreenState();
}

class _SiderealObservatoryScreenState extends State<SiderealObservatoryScreen> {
  double _jdUt = 2451545.0;
  List<int> _bodyIds = const [];
  Map<String, dynamic>? _activeConfig;
  bool _argsParsed = false;

  final Set<String> _selectedSpecs = {
    'lahiri',
    'modern',
    'true_citra',
    'invariable',
  };

  double _sweepStartYear = -1000.0;
  double _sweepEndYear = 2500.0;
  final int _sweepSteps = 49;
  int? _scrubIndex;

  bool _loadingCompare = false;
  String? _compareError;
  Map<String, dynamic>? _comparisonData;

  bool _loadingDiag = false;
  String? _diagError;
  Map<String, dynamic>? _diagnosticsData;

  bool _runningBench = false;
  Map<String, dynamic>? _benchmarkData;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (!_argsParsed) {
      _argsParsed = true;
      _jdUt = widget.initialJdUt;
      _bodyIds = widget.bodyIds ?? const [];
      _activeConfig = widget.initialConfig;

      final args = ModalRoute.of(context)?.settings.arguments;
      if (args is Map) {
        _jdUt = (args['jdUt'] as num?)?.toDouble() ?? _jdUt;
        final rawBodies = args['bodyIds'];
        if (rawBodies is List) {
          _bodyIds = rawBodies.whereType<num>().map((e) => e.toInt()).toList();
        }
        if (args['initialConfig'] is Map) {
          _activeConfig =
              (args['initialConfig'] as Map).cast<String, dynamic>();
        }
      }
      // Both loaders call setState at once; didChangeDependencies runs during
      // build, so start them after this frame.
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted) return;
        _loadComparison();
        _loadDiagnostics();
      });
    }
  }

  Map<String, dynamic> _effectiveActiveConfig() {
    if (_activeConfig != null) return _activeConfig!;
    return {
      'precession': {'kind': 'iau2006'},
      'nutation': 'iau2000A',
      'frameBias': 'iau2006',
      'ayanamsha': buildAyanamshaJsonFromPresetId(widget.ayanamshaId),
      'frame': {'kind': 'eclipticOfDate'},
      'projection': 'eclipticOfDateConsistent',
      'timeScale': 'ut',
      'backend': 'auto',
      'allowExtrapolatedEpochs': false,
      'presetName': 'Modern IAU 2006 / 2000A (P03)',
    };
  }

  Future<void> _loadComparison() async {
    if (_selectedSpecs.isEmpty && _activeConfig == null) return;
    setState(() {
      _loadingCompare = true;
      _compareError = null;
      _scrubIndex = null;
    });

    if (widget.offlinePreviewOnly || !ParabolaBridge.isAvailable) {
      setState(() {
        _comparisonData = _buildOfflineComparisonPreview();
        _loadingCompare = false;
      });
      return;
    }

    try {
      final res = await compute(
        _compareSiderealIsolate,
        _CompareArgs(
          jdUt: _jdUt,
          configs: _activeConfig != null ? [_activeConfig!] : const [],
          specs: _selectedSpecs.toList(),
          bodyIds: _bodyIds,
          sweepStartYear: _sweepStartYear,
          sweepEndYear: _sweepEndYear,
          sweepSteps: _sweepSteps,
        ),
      );
      if (!mounted) return;
      setState(() {
        _comparisonData = res;
        _loadingCompare = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _compareError = e.toString();
        _loadingCompare = false;
      });
    }
  }

  Future<void> _loadDiagnostics() async {
    setState(() {
      _loadingDiag = true;
      _diagError = null;
    });
    final cfg = _effectiveActiveConfig();
    if (widget.offlinePreviewOnly || !ParabolaBridge.isAvailable) {
      setState(() {
        _diagnosticsData = _buildOfflineDiagnosticsPreview(cfg);
        _loadingDiag = false;
      });
      return;
    }
    try {
      final res = await compute(
        _diagnosticsIsolate,
        _DiagArgs(jdUt: _jdUt, config: cfg),
      );
      if (!mounted) return;
      setState(() {
        _diagnosticsData = res;
        _loadingDiag = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _diagError = e.toString();
        _loadingDiag = false;
      });
    }
  }

  Future<void> _runBenchmark() async {
    setState(() => _runningBench = true);
    if (widget.offlinePreviewOnly || !ParabolaBridge.isAvailable) {
      setState(() {
        _benchmarkData = {
          'benchmarks': [
            {
              'name': '1. Offline Widget Test Preview',
              'iterations': 1000,
              'totalMs': 0.0,
              'perOpNs': 0.0,
              'throughputOpsSec': 0.0,
            }
          ]
        };
        _runningBench = false;
      });
      return;
    }
    try {
      final res = await compute(_benchmarkIsolate, null);
      if (!mounted) return;
      setState(() {
        _benchmarkData = res;
        _runningBench = false;
      });
    } catch (_) {
      if (mounted) setState(() => _runningBench = false);
    }
  }

  Map<String, dynamic> _buildOfflineComparisonPreview() {
    final specs = _selectedSpecs.isNotEmpty
        ? _selectedSpecs.toList()
        : const ['lahiri', 'modern'];
    final years = List<double>.generate(
      _sweepSteps,
      (i) => _sweepStartYear +
          (_sweepEndYear - _sweepStartYear) * i / (_sweepSteps - 1),
    );
    return {
      'offlinePreview': true,
      'jdUt': _jdUt,
      'utcDatetime': formatJdUtc(_jdUt),
      'configs': [
        for (int i = 0; i < specs.length; i++)
          {
            'index': i,
            'label': specs[i],
            'ayanamshaDeg': 23.85 + i * 0.12,
            'ayanamshaDms': '23°51\'00.000"',
            'frame': specs[i] == 'invariable'
                ? 'Solar-System Invariable Plane'
                : 'True Ecliptic of Date',
            'projection': specs[i] == 'invariable'
                ? 'Solar-System Plane Projection'
                : 'Consistent Ecliptic of Date (3D)',
            'precession': specs[i] == 'lahiri' ? 'Vondrák 2011' : 'IAU 2006 (P03)',
            'nutation': specs[i] == 'j2000_fixed' ? 'None' : 'IAU 2000A',
            'fingerprint': 'L1SID-v1-preview000000000000000$i',
          }
      ],
      'bodyRows': [
        {
          'bodyId': 0,
          'name': 'Sun',
          'tropicalLonDeg': 280.37,
          'entries': [
            for (int i = 0; i < specs.length; i++)
              {
                'configIndex': i,
                'lonDeg': 256.52 - i * 0.12,
                'latDeg': i == specs.indexOf('invariable') ? -1.58 : 0.0,
                'speedDegDay': 1.019,
                'signName': 'Sagittarius',
                'deg': 16,
                'min': 31 - i * 7,
                'sec': 12,
                'nakshatra': 'Purva Ashadha',
                'nakshatraPada': 1,
                'nakshatraLord': 'Venus',
                'deltaLonFromBaseDeg': -i * 0.12,
                'deltaLatFromBaseArcsec': 0.0,
                'angularSepFromBaseArcsec': i * 432.0,
              }
          ],
        },
        {
          'bodyId': 1,
          'name': 'Moon',
          'tropicalLonDeg': 223.32,
          'entries': [
            for (int i = 0; i < specs.length; i++)
              {
                'configIndex': i,
                'lonDeg': 199.47 - i * 0.12,
                'latDeg': 4.82,
                'speedDegDay': 13.18,
                'signName': 'Libra',
                'deg': 19,
                'min': 28,
                'sec': 10,
                'nakshatra': 'Swati',
                'nakshatraPada': 4,
                'nakshatraLord': 'Rahu',
                'deltaLonFromBaseDeg': -i * 0.12,
                'deltaLatFromBaseArcsec': 0.0,
                'angularSepFromBaseArcsec': i * 432.0,
              }
          ],
        },
      ],
      'ayanamshaDriftSeries': [
        for (int i = 0; i < specs.length; i++)
          {
            'configIndex': i,
            'label': specs[i],
            'years': years,
            'ayanamshaDeg': years
                .map((y) => 23.85 + i * 0.15 + (y - 2000.0) * 0.013968)
                .toList(),
          }
      ],
    };
  }

  Map<String, dynamic> _buildOfflineDiagnosticsPreview(
      Map<String, dynamic> cfg) {
    return {
      'ephemeris': 'Laminar One',
      'ephemerisVersion': '2.10.03',
      'deFileIdentifier': 'DE441 embedded blob (Offline Test Preview)',
      'deEpochRange': '-13200 .. 17191 CE',
      'precessionModel': {
        'name': 'IAU 2006 P03 (Capitaine et al.)',
        'citation': 'Capitaine, Wallace & Chapront (2003), A&A 412',
      },
      'nutationModel': cfg['nutation'] ?? 'iau2000A',
      'frameBiasModel': cfg['frameBias'] ?? 'iau2006',
      'ayanamsha': {'name': 'Lahiri', 'key': 'lahiri'},
      'ayanamshaDeg': 23.85305,
      'ayanamshaRad': 0.416314,
      'referenceFrame': 'True Ecliptic of Date',
      'projectionMethod': cfg['projection'] ?? 'eclipticOfDateConsistent',
      'supportedEpochRange': '-2000 .. +4000 CE',
      'matrixOrthogonalityError': 3.14e-16,
      'matrixDeterminant': 1.0,
      'calculationFlags': const ['SEFLG_SWIEPH', 'BACKEND_NATIVERUSTMATRIX'],
      'warnings': const <String>[],
      'reproducibilityFingerprint': 'L1SID-v1-offlinepreview0000000000',
    };
  }

  Color _colorForConfig(int idx, String label) {
    for (final c in _kDefaultCandidates) {
      if (label.toLowerCase().contains(c.spec) ||
          label.toLowerCase().contains(c.label.split(' ').first.toLowerCase())) {
        return c.color;
      }
    }
    final palette = [
      AppTheme.secondary,
      AppTheme.primary,
      AppTheme.gold,
      AppTheme.success,
      AppTheme.error,
      const Color(0xFFC084FC),
    ];
    return palette[idx % palette.length];
  }

  @override
  Widget build(BuildContext context) {
    return DefaultTabController(
      length: 4,
      child: Scaffold(
        appBar: AppBar(
          title: Text(l10nOf(context).toolSidSiderealObservatory),
          actions: [
            const LanguageQuickToggleButton(),
            IconButton(
              tooltip: l10nOf(context).toolSidReload,
              icon: const Icon(PIcons.refresh_rounded),
              onPressed: () {
                _loadComparison();
                _loadDiagnostics();
              },
            ),
          ],
          bottom: TabBar(
            labelPadding: const EdgeInsets.symmetric(horizontal: 4),
            labelStyle: const TextStyle(fontSize: 11, fontWeight: FontWeight.w700),
            unselectedLabelStyle: const TextStyle(fontSize: 11),
            tabs: [
              Tab(text: l10nOf(context).toolSidCompare),
              Tab(text: l10nOf(context).toolSidDrift),
              Tab(text: l10nOf(context).toolSidDiagnostics),
              Tab(text: l10nOf(context).toolSidBenchmarks),
            ],
          ),
        ),
        body: TabBarView(
          children: [
            _buildComparisonTab(),
            _buildDriftCurvesTab(),
            _buildDiagnosticsTab(),
            _buildBenchmarksTab(),
          ],
        ),
      ),
    );
  }

  Widget _buildConfigSelectorBar() {
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Expanded(
                  child: Text(
                    l10nOf(context).toolSidComparedConfigurations,
                    style: TextStyle(
                      color: AppTheme.primaryText,
                      fontSize: 11,
                      fontWeight: FontWeight.w800,
                      letterSpacing: 1,
                    ),
                  ),
                ),
                Text(
                  'JD ${_jdUt.toStringAsFixed(2)}',
                  style: TextStyle(
                    color: AppTheme.textMuted,
                    fontSize: 11,
                    fontFamily: 'monospace',
                  ),
                ),
              ],
            ),
            const SizedBox(height: 8),
            Wrap(
              spacing: 6,
              runSpacing: 6,
              children: _kDefaultCandidates.map((c) {
                final selected = _selectedSpecs.contains(c.spec);
                return FilterChip(
                  label: Text(
                    c.label,
                    style: TextStyle(
                      color: selected ? Colors.white : AppTheme.textMuted,
                      fontSize: 11,
                    ),
                  ),
                  selected: selected,
                  selectedColor: c.color.withValues(alpha: 0.7),
                  backgroundColor: AppTheme.surfaceHighlight,
                  onSelected: (on) {
                    setState(() {
                      if (on) {
                        _selectedSpecs.add(c.spec);
                      } else if (_selectedSpecs.length > 1 ||
                          _activeConfig != null) {
                        _selectedSpecs.remove(c.spec);
                      }
                    });
                    _loadComparison();
                  },
                );
              }).toList(),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildComparisonTab() {
    final configs = asMapList(_comparisonData?['configs']);
    final rows = asMapList(_comparisonData?['bodyRows']);

    return ListView(
      padding: const EdgeInsets.all(14),
      children: [
        _buildConfigSelectorBar(),
        const SizedBox(height: 10),
        if (_loadingCompare)
          const Padding(
            padding: EdgeInsets.all(24),
            child: Center(child: CircularProgressIndicator.adaptive()),
          )
        else if (_compareError != null)
          Card(
            child: Padding(
              padding: const EdgeInsets.all(14),
              child: Text(
                l10nOf(context).toolSidComparisonError('$_compareError'),
                style: TextStyle(color: AppTheme.error, fontSize: 12),
              ),
            ),
          )
        else ...[
          if (_comparisonData?['offlinePreview'] == true)
            Container(
              margin: const EdgeInsets.only(bottom: 10),
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
              decoration: BoxDecoration(
                color: AppTheme.warning.withValues(alpha: 0.14),
                borderRadius: BorderRadius.circular(8),
              ),
              child: Text(
                l10nOf(context).toolSidNativeLibparabolaSoNotLoadedShowingPreviewSa,
                style: TextStyle(color: AppTheme.warning, fontSize: 11),
              ),
            ),
          if (configs.isNotEmpty)
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: configs.map((c) {
                final idx = (c['index'] as num?)?.toInt() ?? 0;
                final lbl = c['label'] as String? ?? 'C$idx';
                final ayaDms = c['ayanamshaDms'] as String? ?? '';
                final col = _colorForConfig(idx, lbl);
                return Container(
                  padding:
                      const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
                  decoration: BoxDecoration(
                    color: AppTheme.surface,
                    borderRadius: BorderRadius.circular(10),
                    border: Border.all(color: col.withValues(alpha: 0.6)),
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Container(
                            width: 8,
                            height: 8,
                            decoration: BoxDecoration(
                                color: col, shape: BoxShape.circle),
                          ),
                          const SizedBox(width: 6),
                          Text(
                            'C$idx: $lbl',
                            style: TextStyle(
                              color: AppTheme.text,
                              fontSize: 11,
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 2),
                      Text(
                        'Aya $ayaDms • ${c['frame']}',
                        style: TextStyle(
                            color: AppTheme.textMuted, fontSize: 10),
                      ),
                    ],
                  ),
                );
              }).toList(),
            ),
          const SizedBox(height: 12),
          Card(
            child: SingleChildScrollView(
              scrollDirection: Axis.horizontal,
              child: DataTable(
                columnSpacing: 16,
                headingRowHeight: 40,
                dataRowMinHeight: 46,
                dataRowMaxHeight: 56,
                columns: [
                  DataColumn(label: Text(l10nOf(context).toolSidBody)),
                  DataColumn(label: Text(l10nOf(context).obsFilterTropical)),
                  for (final c in configs)
                    DataColumn(
                      label: Text(
                        'C${c['index']}: ${(c['label'] as String? ?? '').split(' ').first}',
                        overflow: TextOverflow.ellipsis,
                      ),
                    ),
                ],
                rows: rows.map((r) {
                  final entries = asMapList(r['entries']);
                  final trop = (r['tropicalLonDeg'] as num?)?.toDouble() ?? 0.0;
                  return DataRow(
                    cells: [
                      DataCell(
                        Text(
                          localizeAstroName(l10nOf(context), r['name'] as String? ?? ''),
                          style: TextStyle(
                            color: AppTheme.text,
                            fontWeight: FontWeight.w700,
                            fontSize: 12,
                          ),
                        ),
                      ),
                      DataCell(
                        Text(
                          formatSignDms(trop, includeSeconds: false),
                          style: TextStyle(
                            color: AppTheme.textMuted,
                            fontFamily: 'monospace',
                            fontSize: 11,
                          ),
                        ),
                      ),
                      for (final cell in entries)
                        DataCell(
                          Column(
                            mainAxisAlignment: MainAxisAlignment.center,
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                '${(cell['deg'] as num).toInt().toString().padLeft(2, '0')}°${(cell['min'] as num).toInt().toString().padLeft(2, '0')}\'${(cell['sec'] as num).toInt().toString().padLeft(2, '0')}" ${cell['signName']}',
                                style: TextStyle(
                                  color: AppTheme.text,
                                  fontFamily: 'monospace',
                                  fontSize: 11,
                                ),
                              ),
                              Text(
                                '${cell['nakshatra']} P${cell['nakshatraPada']} • Sep ${((cell['angularSepFromBaseArcsec'] as num?)?.toDouble() ?? 0.0).toStringAsFixed(1)}"',
                                style: TextStyle(
                                  color: AppTheme.secondary,
                                  fontSize: 9,
                                ),
                              ),
                            ],
                          ),
                        ),
                    ],
                  );
                }).toList(),
              ),
            ),
          ),
        ],
      ],
    );
  }

  Widget _buildDriftCurvesTab() {
    final series = asMapList(_comparisonData?['ayanamshaDriftSeries']);

    return ListView(
      padding: const EdgeInsets.all(14),
      children: [
        Card(
          child: Padding(
            padding: const EdgeInsets.all(12),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  l10nOf(context).toolSidEpochSweepHorizon,
                  style: TextStyle(
                    color: AppTheme.primaryText,
                    fontSize: 11,
                    fontWeight: FontWeight.w800,
                    letterSpacing: 1,
                  ),
                ),
                const SizedBox(height: 8),
                Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: [
                    _sweepChip(l10nOf(context).toolSidModern18002200, 1800, 2200),
                    _sweepChip(l10nOf(context).toolSidHistorical10002500, -1000, 2500),
                    _sweepChip(l10nOf(context).toolSidDeepTime50005000, -5000, 5000),
                  ],
                ),
              ],
            ),
          ),
        ),
        const SizedBox(height: 12),
        if (_loadingCompare)
          const Padding(
            padding: EdgeInsets.all(24),
            child: Center(child: CircularProgressIndicator.adaptive()),
          )
        else if (series.isEmpty)
          Card(
            child: Padding(
              padding: EdgeInsets.all(18),
              child: Text(l10nOf(context).toolSidNoDriftSeriesLoaded,
                  style: TextStyle(color: AppTheme.textMuted)),
            ),
          )
        else ...[
          Card(
            child: Padding(
              padding: const EdgeInsets.all(14),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    l10nOf(context).toolSidAyanamshaProgressionPrecessionalDivergence,
                    style: TextStyle(
                      color: AppTheme.secondary,
                      fontSize: 11,
                      fontWeight: FontWeight.w800,
                      letterSpacing: 0.8,
                    ),
                  ),
                  const SizedBox(height: 10),
                  SizedBox(
                    height: 260,
                    width: double.infinity,
                    child: LayoutBuilder(
                      builder: (context, constraints) => GestureDetector(
                        onTapDown: (d) => _updateScrub(
                            d.localPosition.dx, constraints.maxWidth, series),
                        onHorizontalDragUpdate: (d) => _updateScrub(
                            d.localPosition.dx, constraints.maxWidth, series),
                        child: CustomPaint(
                          key: const Key('ayanamsha_drift_painter'),
                          size: Size(constraints.maxWidth, 260),
                          painter: _AyanamshaDriftPainter(
                            series: series,
                            scrubIndex: _scrubIndex,
                            colorResolver: _colorForConfig,
                          ),
                        ),
                      ),
                    ),
                  ),
                  const SizedBox(height: 10),
                  Wrap(
                    spacing: 12,
                    runSpacing: 6,
                    children: series.map((s) {
                      final idx = (s['configIndex'] as num?)?.toInt() ?? 0;
                      final lbl = s['label'] as String? ?? 'C$idx';
                      final col = _colorForConfig(idx, lbl);
                      final vals = (s['ayanamshaDeg'] as List?) ?? const [];
                      final yrs = (s['years'] as List?) ?? const [];
                      final activeIdx = (_scrubIndex != null &&
                              _scrubIndex! >= 0 &&
                              _scrubIndex! < vals.length)
                          ? _scrubIndex!
                          : (vals.length - 1);
                      final val = (activeIdx >= 0 && activeIdx < vals.length)
                          ? (vals[activeIdx] as num?)?.toDouble()
                          : null;
                      final yr = (activeIdx >= 0 && activeIdx < yrs.length)
                          ? (yrs[activeIdx] as num?)?.toDouble()
                          : null;
                      return Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Container(
                              width: 10,
                              height: 3,
                              color: col),
                          const SizedBox(width: 6),
                          Flexible(
                            child: Text(
                              '$lbl${yr != null && val != null ? " (${yr.toStringAsFixed(0)}: ${val.toStringAsFixed(3)}°)" : ""}',
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                  color: AppTheme.text, fontSize: 11),
                            ),
                          ),
                        ],
                      );
                    }).toList(),
                  ),
                ],
              ),
            ),
          ),
        ],
      ],
    );
  }

  void _updateScrub(
      double dx, double width, List<Map<String, dynamic>> series) {
    if (series.isEmpty) return;
    final years = (series.first['years'] as List?) ?? const [];
    if (years.isEmpty) return;
    const leftPad = 48.0;
    const rightPad = 14.0;
    final frac =
        ((dx - leftPad) / math.max(1.0, width - leftPad - rightPad)).clamp(0.0, 1.0);
    final idx = (frac * (years.length - 1)).round().clamp(0, years.length - 1);
    setState(() => _scrubIndex = idx);
  }

  Widget _sweepChip(String label, double start, double end) {
    final selected =
        (_sweepStartYear - start).abs() < 1 && (_sweepEndYear - end).abs() < 1;
    return ChoiceChip(
      label: Text(
        label,
        style: TextStyle(
          color: selected ? Colors.white : AppTheme.textMuted,
          fontSize: 11,
        ),
      ),
      selected: selected,
      selectedColor: AppTheme.primary,
      backgroundColor: AppTheme.surfaceHighlight,
      onSelected: (_) {
        setState(() {
          _sweepStartYear = start;
          _sweepEndYear = end;
        });
        _loadComparison();
      },
    );
  }

  Widget _buildDiagnosticsTab() {
    if (_loadingDiag) {
      return const Center(child: CircularProgressIndicator.adaptive());
    }
    if (_diagError != null) {
      return Center(
        child: Padding(
          padding: const EdgeInsets.all(20),
          child: Text(_diagError!, style: TextStyle(color: AppTheme.error)),
        ),
      );
    }
    final d = _diagnosticsData ?? const <String, dynamic>{};
    final prec = (d['precessionModel'] as Map?) ?? const {};
    final aya = (d['ayanamsha'] as Map?) ?? const {};
    final fp = d['reproducibilityFingerprint'] as String? ?? '';
    final warnings = ((d['warnings'] as List?) ?? const []).cast<String>();
    final flags = ((d['calculationFlags'] as List?) ?? const []).cast<String>();

    return ListView(
      padding: const EdgeInsets.all(14),
      children: [
        Card(
          child: Padding(
            padding: const EdgeInsets.all(14),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Expanded(
                      child: Text(
                        l10nOf(context).toolSidReproducibilityFingerprint,
                        style: TextStyle(
                          color: AppTheme.secondary,
                          fontSize: 11,
                          fontWeight: FontWeight.w800,
                          letterSpacing: 0.9,
                        ),
                      ),
                    ),
                    IconButton(
                      icon: const Icon(PIcons.copy_rounded, size: 17),
                      tooltip: l10nOf(context).toolSidCopyFingerprint,
                      onPressed: fp.isEmpty
                          ? null
                          : () {
                              Clipboard.setData(ClipboardData(text: fp));
                              ScaffoldMessenger.of(context).showSnackBar(
                                SnackBar(
                                    content: Text(l10nOf(context).toolSidFingerprintCopied)),
                              );
                            },
                    ),
                  ],
                ),
                SelectableText(
                  fp,
                  style: TextStyle(
                    color: AppTheme.gold,
                    fontFamily: 'monospace',
                    fontSize: 13,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ],
            ),
          ),
        ),
        const SizedBox(height: 10),
        Card(
          child: Padding(
            padding: const EdgeInsets.all(14),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                _diagRow(l10nOf(context).toolSidEphemeris, '${d['ephemeris']} v${d['ephemerisVersion']}'),
                _diagRow('DE441 Blob', '${d['deFileIdentifier']}'),
                _diagRow(l10nOf(context).toolSidDeSpan, '${d['deEpochRange']}'),
                _diagRow(l10nOf(context).toolSidPrecession, '${prec['name']}'),
                if (prec['citation'] != null)
                  _diagRow(l10nOf(context).toolSidCitation, '${prec['citation']}'),
                _diagRow(l10nOf(context).toolSidNutation, '${d['nutationModel']}'),
                _diagRow(l10nOf(context).toolSidFrameBias, '${d['frameBiasModel']}'),
                _diagRow('Ayanamsha', '${aya['name']} (${(d['ayanamshaDeg'] as num?)?.toStringAsFixed(6)}°)'),
                _diagRow(l10nOf(context).toolSidRefFrame, '${d['referenceFrame']}'),
                _diagRow(l10nOf(context).toolSidProjection, '${d['projectionMethod']}'),
                _diagRow(l10nOf(context).toolSidValidSpan, '${d['supportedEpochRange']}'),
                _diagRow(
                  l10nOf(context).toolSidOrthogonality,
                  '||R^T R - I|| = ${(d['matrixOrthogonalityError'] as num?)?.toStringAsExponential(3) ?? "0"} (det=${(d['matrixDeterminant'] as num?)?.toStringAsFixed(12) ?? "1"})',
                ),
                if (flags.isNotEmpty) _diagRow(l10nOf(context).toolSidFlags, flags.join(', ')),
                if (warnings.isNotEmpty) ...[
                  const SizedBox(height: 8),
                  for (final w in warnings)
                    Container(
                      margin: const EdgeInsets.only(top: 4),
                      padding: const EdgeInsets.all(8),
                      decoration: BoxDecoration(
                        color: AppTheme.warning.withValues(alpha: 0.14),
                        borderRadius: BorderRadius.circular(6),
                      ),
                      child: Text(
                        w,
                        style: TextStyle(
                            color: AppTheme.warning, fontSize: 11),
                      ),
                    ),
                ],
              ],
            ),
          ),
        ),
      ],
    );
  }

  Widget _diagRow(String k, String v) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 4),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SizedBox(
            width: 112,
            child: Text(
              k,
              style: TextStyle(
                color: AppTheme.textMuted,
                fontSize: 11,
                fontWeight: FontWeight.w700,
              ),
            ),
          ),
          Expanded(
            child: Text(
              v,
              style: TextStyle(color: AppTheme.text, fontSize: 12),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildBenchmarksTab() {
    final entries = asMapList(_benchmarkData?['benchmarks']);

    return ListView(
      padding: const EdgeInsets.all(14),
      children: [
        ElevatedButton.icon(
          onPressed: _runningBench ? null : _runBenchmark,
          icon: _runningBench
              ? SizedBox(
                  width: 15,
                  height: 15,
                  child: CircularProgressIndicator.adaptive(
                      strokeWidth: 2, valueColor: AlwaysStoppedAnimation<Color>(AppTheme.onPrimary)),
                )
              : const Icon(PIcons.speed_rounded),
          label: Text(
            _runningBench
                ? l10nOf(context).toolSidRunning7WorkloadSuite
                : l10nOf(context).toolSidRun7WorkloadSiderealBenchmark,
          ),
          style: ElevatedButton.styleFrom(
            backgroundColor: AppTheme.primary,
            foregroundColor: AppTheme.onPrimary,
            padding: const EdgeInsets.symmetric(vertical: 14),
          ),
        ),
        const SizedBox(height: 12),
        if (entries.isEmpty)
          Card(
            child: Padding(
              padding: EdgeInsets.all(16),
              child: Text(
                l10nOf(context).toolSidMeasuresTlsCachedSingleTransforms10BodyChart,
                style: TextStyle(color: AppTheme.textMuted, fontSize: 12),
              ),
            ),
          )
        else
          ...entries.map((b) {
            final totalMs = (b['totalMs'] as num?)?.toDouble() ?? 0.0;
            final perOpNs = (b['perOpNs'] as num?)?.toDouble() ?? 0.0;
            final opsSec = (b['throughputOpsSec'] as num?)?.toDouble() ?? 0.0;
            return Card(
              margin: const EdgeInsets.only(bottom: 8),
              child: ListTile(
                title: Text(
                  b['name'] as String? ?? '',
                  style: TextStyle(
                      color: AppTheme.text,
                      fontSize: 12,
                      fontWeight: FontWeight.w700),
                ),
                subtitle: Text(
                  '${l10nOf(context).toolSidOps('${b['iterations']}')} • ${totalMs.toStringAsFixed(3)} ms • ${perOpNs.toStringAsFixed(1)} ns/op',
                  style: TextStyle(
                      color: AppTheme.textMuted,
                      fontFamily: 'monospace',
                      fontSize: 11),
                ),
                trailing: Text(
                  '${(opsSec / 1000.0).toStringAsFixed(1)}k/s',
                  style: TextStyle(
                    color: AppTheme.secondary,
                    fontWeight: FontWeight.w800,
                    fontFamily: 'monospace',
                    fontSize: 12,
                  ),
                ),
              ),
            );
          }),
      ],
    );
  }
}

class _AyanamshaDriftPainter extends CustomPainter {
  final List<Map<String, dynamic>> series;
  final int? scrubIndex;
  final Color Function(int index, String label) colorResolver;

  const _AyanamshaDriftPainter({
    required this.series,
    required this.scrubIndex,
    required this.colorResolver,
  });

  @override
  void paint(Canvas canvas, Size size) {
    const leftPad = 48.0;
    const rightPad = 14.0;
    const topPad = 12.0;
    const bottomPad = 24.0;
    final plotW = math.max(10.0, size.width - leftPad - rightPad);
    final plotH = math.max(10.0, size.height - topPad - bottomPad);

    double minY = double.infinity;
    double maxY = double.negativeInfinity;
    double minX = double.infinity;
    double maxX = double.negativeInfinity;

    for (final s in series) {
      final yrs = (s['years'] as List?) ?? const [];
      final vals = (s['ayanamshaDeg'] as List?) ?? const [];
      for (int i = 0; i < yrs.length && i < vals.length; i++) {
        final y = (yrs[i] as num).toDouble();
        minX = math.min(minX, y);
        maxX = math.max(maxX, y);
        final v = (vals[i] as num?)?.toDouble();
        if (v != null && v.isFinite) {
          minY = math.min(minY, v);
          maxY = math.max(maxY, v);
        }
      }
    }
    if (!minY.isFinite || !maxY.isFinite || (maxY - minY).abs() < 1e-6) {
      minY = 0;
      maxY = 30;
    }
    if ((maxX - minX).abs() < 1e-6) {
      minX = 1800;
      maxX = 2200;
    }
    final padY = (maxY - minY) * 0.08;
    minY -= padY;
    maxY += padY;

    final gridPaint = Paint()
      ..color = AppTheme.border
      ..strokeWidth = 1;

    void paintAxisLabel(String label, Offset Function(TextPainter tp) offset) {
      final tp = TextPainter(
        text: TextSpan(
          text: label,
          style: TextStyle(color: AppTheme.textMuted, fontSize: 9),
        ),
        textDirection: TextDirection.ltr,
      )..layout();
      tp.paint(canvas, offset(tp));
    }

    for (int g = 0; g <= 4; g++) {
      final frac = g / 4.0;
      final py = topPad + plotH * (1.0 - frac);
      canvas.drawLine(
          Offset(leftPad, py), Offset(leftPad + plotW, py), gridPaint);
      paintAxisLabel(
        '${(minY + frac * (maxY - minY)).toStringAsFixed(1)}°',
        (tp) => Offset(4, py - tp.height / 2),
      );

      final px = leftPad + plotW * frac;
      canvas.drawLine(
          Offset(px, topPad), Offset(px, topPad + plotH), gridPaint);
      paintAxisLabel(
        (minX + frac * (maxX - minX)).toStringAsFixed(0),
        (tp) => Offset(
            (px - tp.width / 2).clamp(0.0, size.width - tp.width), size.height - 16),
      );
    }

    for (final s in series) {
      final idx = (s['configIndex'] as num?)?.toInt() ?? 0;
      final lbl = s['label'] as String? ?? 'C$idx';
      final yrs = (s['years'] as List?) ?? const [];
      final vals = (s['ayanamshaDeg'] as List?) ?? const [];
      final paint = Paint()
        ..color = colorResolver(idx, lbl)
        ..strokeWidth = 2.0
        ..style = PaintingStyle.stroke;

      final path = Path();
      bool penDown = false;
      for (int i = 0; i < yrs.length && i < vals.length; i++) {
        final v = (vals[i] as num?)?.toDouble();
        if (v == null || !v.isFinite) {
          penDown = false;
          continue;
        }
        final x = leftPad +
            ((yrs[i] as num).toDouble() - minX) / (maxX - minX) * plotW;
        final y = topPad + (1.0 - (v - minY) / (maxY - minY)) * plotH;
        if (!penDown) {
          path.moveTo(x, y);
          penDown = true;
        } else {
          path.lineTo(x, y);
        }
      }
      canvas.drawPath(path, paint);
    }

    if (scrubIndex != null && series.isNotEmpty) {
      final yrs = (series.first['years'] as List?) ?? const [];
      if (scrubIndex! >= 0 && scrubIndex! < yrs.length) {
        final sx = leftPad +
            ((yrs[scrubIndex!] as num).toDouble() - minX) /
                (maxX - minX) *
                plotW;
        final scrubPaint = Paint()
          ..color = AppTheme.gold.withValues(alpha: 0.8)
          ..strokeWidth = 1.2;
        canvas.drawLine(
            Offset(sx, topPad), Offset(sx, topPad + plotH), scrubPaint);
      }
    }
  }

  @override
  bool shouldRepaint(covariant _AyanamshaDriftPainter oldDelegate) =>
      oldDelegate.series != series || oldDelegate.scrubIndex != scrubIndex;
}

class _CompareArgs {
  final double jdUt;
  final List<Map<String, dynamic>> configs;
  final List<String> specs;
  final List<int> bodyIds;
  final double sweepStartYear;
  final double sweepEndYear;
  final int sweepSteps;
  const _CompareArgs({
    required this.jdUt,
    required this.configs,
    required this.specs,
    required this.bodyIds,
    required this.sweepStartYear,
    required this.sweepEndYear,
    required this.sweepSteps,
  });
}

class _DiagArgs {
  final double jdUt;
  final Map<String, dynamic> config;
  const _DiagArgs({required this.jdUt, required this.config});
}

Map<String, dynamic>? _compareSiderealIsolate(_CompareArgs args) {
  return ParabolaBridge().compareSiderealConfigs(
    jdUt: args.jdUt,
    configs: args.configs,
    specs: args.specs,
    bodyIds: args.bodyIds,
    sweepStartYear: args.sweepStartYear,
    sweepEndYear: args.sweepEndYear,
    sweepSteps: args.sweepSteps,
  );
}

Map<String, dynamic>? _diagnosticsIsolate(_DiagArgs args) {
  return ParabolaBridge().getSiderealDiagnostics(
    jdUt: args.jdUt,
    config: args.config,
  );
}

Map<String, dynamic>? _benchmarkIsolate(void _) {
  return ParabolaBridge().runSiderealBenchmark();
}
