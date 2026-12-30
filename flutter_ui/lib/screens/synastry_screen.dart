import 'package:flutter/material.dart';

import '../ffi_bridge.dart';
import '../icons/parabola_icons.dart';
import '../l10n/astro_names.dart';
import '../l10n/parabola_l10n.dart';
import '../print/print_jobs.dart';
import '../theme.dart';
import '../utils/civil_time.dart';
import '../widgets/chart_context_selector_bar.dart'
    show
        ResolvedChartContext,
        resolveSmartChartFallback,
        showVaultChartPickerSheet;
import '../widgets/knowledgebase_sheet.dart' show showKnowledgebaseArticleSheet;

enum _SynTab { summary, overlay, composite, davison, learn }

/// The Synastry suite: one screen that reads a pair of charts the way
/// relationship astrology does — overlay synastry, the scored verdict with
/// Vedic guna milan, the composite and Davison charts, and the articles that
/// teach the method. All computation happens in the Rust core through the
/// GetSynastrySuite intent.
class SynastryScreen extends StatefulWidget {
  const SynastryScreen({super.key});

  @override
  State<SynastryScreen> createState() => _SynastryScreenState();
}

class _SynastryScreenState extends State<SynastryScreen> {
  ResolvedChartContext? _ctxA;
  ResolvedChartContext? _ctxB;
  Map<String, dynamic>? _suite;
  _SynTab _tab = _SynTab.summary;
  bool _davison = false;
  bool _busy = false;
  bool _dirty = false;
  String? _error;

  AppLocalizations get _l => l10nOf(context);

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_ctxA != null || _busy) return;
    final raw = ModalRoute.of(context)?.settings.arguments;
    ResolvedChartContext? a;
    ResolvedChartContext? b;
    if (raw is Map) {
      if (raw['chartA'] is Map) {
        a = ResolvedChartContext.tryFromMap((raw['chartA'] as Map).cast<String, dynamic>());
      }
      if (raw['chartB'] is Map) {
        b = ResolvedChartContext.tryFromMap((raw['chartB'] as Map).cast<String, dynamic>());
      }
    }
    setState(() {
      _ctxA = a ?? resolveSmartChartFallback(routeArgs: raw is Map ? raw : null);
      _ctxB = b;
    });
    _load();
  }

  /// The intent payload for one side: a saved chart ref when the context is
  /// attached to a vault case, otherwise raw birth data.
  Map<String, dynamic> _ref(ResolvedChartContext c) {
    final caseId = c.caseId;
    final chartId = c.chartId;
    if (caseId != null && caseId.isNotEmpty && chartId != null && chartId.isNotEmpty) {
      return {'case_id': caseId, 'chart_id': chartId};
    }
    return {
      'label': c.displayTitle,
      'jd_ut': c.jdUt,
      'lat': c.hasLocation ? c.lat : null,
      'lon': c.hasLocation ? c.lon : null,
      'hsys': c.hsys,
    }..removeWhere((_, v) => v == null);
  }

  Future<void> _load() async {
    final a = _ctxA;
    final b = _ctxB;
    if (!ParabolaBridge.isAvailable || a == null || b == null) return;
    if (_busy) {
      _dirty = true;
      return;
    }
    _busy = true;
    try {
      do {
        _dirty = false;
        try {
          final suite = await ParabolaBridge().getSynastrySuite(
            chartA: _ref(a),
            chartB: _ref(b),
            composite: true,
            davison: _davison,
          );
          if (!mounted) return;
          if (!identical(a, _ctxA) || !identical(b, _ctxB)) {
            _dirty = true;
            continue;
          }
          setState(() {
            _suite = suite;
            _error = suite == null ? _l.synNeedBoth : null;
          });
        } catch (e) {
          if (!mounted) return;
          setState(() => _error = _l.synFailed(e is StateError ? e.message : '$e'));
        }
      } while (_dirty && mounted);
    } finally {
      _busy = false;
    }
  }

  @override
  Widget build(BuildContext context) {
    final l = _l;
    final suite = _suite;
    final title = suite == null
        ? l.synTitle
        : '${suite['nameA']} × ${suite['nameB']}';
    return Scaffold(
      key: const Key('synastry_screen'),
      backgroundColor: AppTheme.background,
      appBar: AppBar(
        backgroundColor: AppTheme.appBarSurface,
        title: Text(title, maxLines: 1, overflow: TextOverflow.ellipsis),
        actions: [
          IconButton(
            key: const Key('synastry_davison_toggle'),
            tooltip: l.synDavisonToggle,
            icon: Icon(
              PIcons.auto_awesome_rounded,
              size: 20,
              color: _davison ? AppTheme.primary : AppTheme.textMuted,
            ),
            onPressed: () {
              setState(() => _davison = !_davison);
              _load();
            },
          ),
          IconButton(
            key: const Key('synastry_refresh'),
            tooltip: l.synRefresh,
            icon: Icon(PIcons.refresh_rounded, size: 20, color: AppTheme.text),
            onPressed: _load,
          ),
          const SizedBox(width: 4),
        ],
      ),
      body: SafeArea(
        child: Column(
          children: [
            _pickers(l),
            if (suite != null) _tabs(l),
            Expanded(child: _body(l)),
          ],
        ),
      ),
    );
  }

  Widget _pickers(AppLocalizations l) {
    Widget slot(String key, String label, ResolvedChartContext? ctx, ValueChanged<ResolvedChartContext> set) {
      return Expanded(
        child: Semantics(
          button: true,
          label: '${ctx?.displayTitle ?? label}. $label',
          child: InkWell(
          key: Key(key),
          onTap: () async {
            final picked = await showVaultChartPickerSheet(context);
            if (picked != null) set(picked);
          },
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 6),
            child: Row(
              children: [
                Icon(PIcons.people_outline_rounded, size: 18, color: AppTheme.primary),
                const SizedBox(width: 8),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(label,
                          style: TextStyle(color: AppTheme.textMuted, fontSize: 11)),
                      Text(
                        ctx?.displayTitle ?? l.synPickChart,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          color: ctx == null ? AppTheme.textMuted : AppTheme.text,
                          fontWeight: FontWeight.w600,
                          fontSize: 14,
                        ),
                      ),
                    ],
                  ),
                ),
                Icon(PIcons.expand_more_rounded, size: 18, color: AppTheme.textMuted),
              ],
            ),
          ),
          ),
        ),
      );
    }

    return Container(
      decoration: BoxDecoration(
        color: AppTheme.surface,
        border: Border(bottom: BorderSide(color: AppTheme.border)),
      ),
      child: Row(
        children: [
          slot('synastry_picker_a', l.synChartA, _ctxA, (c) {
            setState(() => _ctxA = c);
            _load();
          }),
          Container(width: 1, height: 40, color: AppTheme.border),
          slot('synastry_picker_b', l.synChartB, _ctxB, (c) {
            setState(() => _ctxB = c);
            _load();
          }),
        ],
      ),
    );
  }

  Widget _tabs(AppLocalizations l) {
    const tabs = _SynTab.values;
    String label(_SynTab t) => switch (t) {
          _SynTab.summary => l.synTabSummary,
          _SynTab.overlay => l.synTabOverlay,
          _SynTab.composite => l.synTabComposite,
          _SynTab.davison => l.synTabDavison,
          _SynTab.learn => l.synTabLearn,
        };
    return SingleChildScrollView(
      scrollDirection: Axis.horizontal,
      padding: const EdgeInsets.fromLTRB(12, 8, 12, 0),
      child: SegmentedButton<_SynTab>(
        key: const Key('synastry_tabs'),
        showSelectedIcon: false,
        segments: [
          for (final t in tabs)
            ButtonSegment(
              value: t,
              label: Text(label(t), key: Key('synastry_tab_${t.name}')),
            ),
        ],
        selected: {_tab},
        onSelectionChanged: (v) => setState(() => _tab = v.first),
      ),
    );
  }

  Widget _body(AppLocalizations l) {
    final suite = _suite;
    if (_busy && suite == null) {
      return Center(child: Text(l.synBusy, style: TextStyle(color: AppTheme.textMuted)));
    }
    if (_error != null && suite == null) {
      return Center(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Text(_error!, textAlign: TextAlign.center,
              style: TextStyle(color: AppTheme.textMuted)),
        ),
      );
    }
    if (suite == null) {
      return Center(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Text(l.synNeedBoth, textAlign: TextAlign.center,
              style: TextStyle(color: AppTheme.textMuted)),
        ),
      );
    }
    return switch (_tab) {
      _SynTab.summary => _summary(l, suite),
      _SynTab.overlay => _overlay(l, suite),
      _SynTab.composite => _composite(l, suite),
      _SynTab.davison => _davisonTab(l, suite),
      _SynTab.learn => _learn(l),
    };
  }

  // ── Summary ────────────────────────────────────────────────────────────────

  Widget _summary(AppLocalizations l, Map<String, dynamic> suite) {
    final compat = (suite['compatibility'] as Map?)?.cast<String, dynamic>() ?? const {};
    final score = (compat['score'] as num?)?.toInt() ?? 0;
    final verdict = '${compat['verdict'] ?? ''}';
    final strengths = (compat['strengths'] as List? ?? const [])
        .map((e) => '$e')
        .toList();
    final challenges = (compat['challenges'] as List? ?? const [])
        .map((e) => '$e')
        .toList();
    final notes = (suite['notes'] as List? ?? const []).map((e) => '$e').toList();
    final ashta = (compat['ashtakoota'] as Map?)?.cast<String, dynamic>();
    final spoken = '${compat['spoken'] ?? ''}';

    return ListView(
      padding: const EdgeInsets.fromLTRB(16, 12, 16, 32),
      children: [
        _scoreCard(l, score, verdict),
        if (spoken.isNotEmpty) ...[
          const SizedBox(height: 12),
          Text(spoken, style: TextStyle(color: AppTheme.text, height: 1.4)),
        ],
        if (strengths.isNotEmpty) ...[
          _heading(l.synStrengths),
          for (final s in strengths) _bullet(l, s, positive: true),
        ],
        if (challenges.isNotEmpty) ...[
          _heading(l.synChallenges),
          for (final c in challenges) _bullet(l, c, positive: false),
        ],
        if (ashta != null) _ashtakoota(l, ashta),
        if (notes.isNotEmpty) ...[
          _heading(l.synNotes),
          for (final n in notes)
            Padding(
              padding: const EdgeInsets.only(bottom: 6),
              child: Text('• $n',
                  style: TextStyle(color: AppTheme.textMuted, fontSize: 13)),
            ),
        ],
      ],
    );
  }

  Widget _scoreCard(AppLocalizations l, int score, String verdict) {
    final hue = score >= 65
        ? AppTheme.success
        : score >= 45
            ? AppTheme.gold
            : AppTheme.warning;
    return Container(
      key: const Key('synastry_score_card'),
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: AppTheme.surface,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: AppTheme.border),
      ),
      child: Row(
        children: [
          SizedBox.square(
            dimension: 64,
            child: Stack(
              alignment: Alignment.center,
              children: [
                CircularProgressIndicator(
                  value: score / 100,
                  strokeWidth: 6,
                  backgroundColor: AppTheme.border,
                  valueColor: AlwaysStoppedAnimation(hue),
                ),
                Text(l.synScore('$score'),
                    style: TextStyle(
                        color: AppTheme.text,
                        fontWeight: FontWeight.w800,
                        fontSize: 14)),
              ],
            ),
          ),
          const SizedBox(width: 16),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(verdict,
                    style: TextStyle(
                        color: AppTheme.text,
                        fontSize: 16,
                        fontWeight: FontWeight.w700)),
                const SizedBox(height: 4),
                Text(l.synOverlayIntro,
                    style: TextStyle(color: AppTheme.textMuted, fontSize: 12.5)),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _ashtakoota(AppLocalizations l, Map<String, dynamic> ashta) {
    final kootas = (ashta['kootas'] as List? ?? const [])
        .map((e) => (e as Map).cast<String, dynamic>())
        .toList();
    final points = (ashta['totalPoints'] as num?)?.toString() ?? '?';
    final max = (ashta['maxPoints'] as num?)?.toInt() ?? 36;
    final nadi = ashta['nadiDosha'] == true && ashta['nadiCancelled'] != true;
    final bhakoot = ashta['bhakootDosha'] == true && ashta['bhakootCancelled'] != true;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _heading(l.synAshtakoota),
        Text(l.synAshtakootaPoints(points, '$max'),
            style: TextStyle(color: AppTheme.text, fontWeight: FontWeight.w600)),
        if (nadi)
          Text(l.synNadiDosha,
              style: TextStyle(color: AppTheme.warning, fontSize: 13)),
        if (bhakoot)
          Text(l.synBhakootDosha,
              style: TextStyle(color: AppTheme.warning, fontSize: 13)),
        const SizedBox(height: 6),
        Wrap(
          spacing: 8,
          runSpacing: 6,
          children: [
            for (final k in kootas)
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
                decoration: BoxDecoration(
                  color: AppTheme.surfaceHighlight,
                  borderRadius: BorderRadius.circular(999),
                ),
                child: Text(
                  '${localizeAstroName(l, '${k['name']}')} ${k['points']}/${k['maxPoints']}',
                  style: TextStyle(color: AppTheme.text, fontSize: 12),
                ),
              ),
          ],
        ),
      ],
    );
  }

  // ── Overlay ────────────────────────────────────────────────────────────────

  Widget _overlay(AppLocalizations l, Map<String, dynamic> suite) {
    final comparison =
        (suite['comparison'] as Map?)?.cast<String, dynamic>() ?? const {};
    final chartA = (comparison['chartA'] as Map?)?.cast<String, dynamic>();
    final chartB = (comparison['chartB'] as Map?)?.cast<String, dynamic>();
    final cross = (comparison['crossAspects'] as List? ?? const [])
        .map((e) => (e as Map).cast<String, dynamic>())
        .toList();
    final bonds = (suite['signBonds'] as List? ?? const [])
        .map((e) => (e as Map).cast<String, dynamic>())
        .toList();
    final checks = (suite['luminaryChecks'] as List? ?? const [])
        .map((e) => (e as Map).cast<String, dynamic>())
        .toList();
    final overlays = [
      ...((comparison['bInAHouses'] as List? ?? const [])
          .map((e) => (e as Map).cast<String, dynamic>())),
      ...((comparison['aInBHouses'] as List? ?? const [])
          .map((e) => (e as Map).cast<String, dynamic>())),
    ];

    return ListView(
      padding: const EdgeInsets.fromLTRB(12, 8, 12, 32),
      children: [
        if (chartA != null && chartB != null)
          Center(
            child: Semantics(
              image: true,
              label: l.synWheelLabel,
              child: CustomPaint(
                key: const Key('synastry_overlay_wheel'),
                size: Size.square(420),
                painter: analysisWheelPainter(
                  chartA,
                  outer: chartB,
                  crossAspects: cross,
                  hasHouses: chartA['hasHouses'] == true,
                ),
              ),
            ),
          ),
        _heading(l.synOverlayContacts),
        if (cross.isEmpty)
          Text(l.synNoContacts,
              style: TextStyle(color: AppTheme.textMuted, fontSize: 13))
        else
          for (final a in cross.take(20))
            Padding(
              padding: const EdgeInsets.only(bottom: 6),
              child: Text(
                '${localizeAstroName(l, '${a['bodyA']}')} '
                '${localizeAstroName(l, '${a['aspectName']}').toLowerCase()} '
                '${localizeAstroName(l, '${a['bodyB']}')} '
                '(${(a['orbDeg'] as num?)?.toStringAsFixed(1)}°)'
                '${a['certain'] == false ? ' · ${l.synTimeDependent}' : ''}',
                style: TextStyle(color: AppTheme.text, fontSize: 13.5),
              ),
            ),
        if (bonds.isNotEmpty) ...[
          _heading(l.synSignBonds),
          for (final b in bonds)
            Padding(
              padding: const EdgeInsets.only(bottom: 6),
              child: Text(
                '${localizeAstroName(l, '${b['body']}')} — '
                '${localizeAstroName(l, '${b['kind']}').toLowerCase()}',
                style: TextStyle(color: AppTheme.text, fontSize: 13.5),
              ),
            ),
        ],
        if (checks.isNotEmpty) ...[
          _heading(l.synLuminaryChecks),
          for (final c in checks)
            Padding(
              padding: const EdgeInsets.only(bottom: 8),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text('${c['description']}',
                      style: TextStyle(
                          color: AppTheme.text,
                          fontSize: 13.5,
                          fontWeight: FontWeight.w600)),
                  Text('${c['meaning']}',
                      style: TextStyle(color: AppTheme.textMuted, fontSize: 12.5)),
                ],
              ),
            ),
        ],
        if (overlays.isNotEmpty) ...[
          _heading(l.synHouseOverlays),
          for (final ov in overlays.take(24))
            Padding(
              padding: const EdgeInsets.only(bottom: 6),
              child: Text(
                l.synHouseIn(
                  localizeAstroName(l, '${ov['bodyName']}'),
                  ov['owner'] == 'A' ? '${suite['nameA']}' : '${suite['nameB']}',
                  '${ov['house']}',
                ),
                style: TextStyle(color: AppTheme.text, fontSize: 13.5),
              ),
            ),
        ],
      ],
    );
  }

  // ── Composite ──────────────────────────────────────────────────────────────

  Widget _composite(AppLocalizations l, Map<String, dynamic> suite) {
    final comp = (suite['composite'] as Map?)?.cast<String, dynamic>();
    final reading =
        (suite['compositeReading'] as Map?)?.cast<String, dynamic>();
    if (comp == null) {
      return Center(
        child: Text(l.synUnavailable,
            style: TextStyle(color: AppTheme.textMuted)),
      );
    }
    final positions = (reading?['positions'] as List? ?? const [])
        .map((e) => (e as Map).cast<String, dynamic>())
        .toList();
    final aspects = (reading?['aspects'] as List? ?? const [])
        .map((e) => (e as Map).cast<String, dynamic>())
        .toList();
    final balance = ((reading?['elementBalance'] as List?) ?? const [])
        .map((e) => (e as num).toInt())
        .toList();
    final elementNote = '${reading?['elementNote'] ?? ''}';
    final planets = [
      for (final p in positions) {'name': p['name'], 'lon': p['lon']},
    ];
    final chart = {
      'planets': planets,
      'cusps': comp['cusps'] ?? const [],
      'asc': comp['asc'],
      'mc': comp['mc'],
    };
    return ListView(
      padding: const EdgeInsets.fromLTRB(12, 8, 12, 32),
      children: [
        Text(l.synCompositeIntro,
            style: TextStyle(color: AppTheme.textMuted, fontSize: 13)),
        const SizedBox(height: 8),
        Center(
          child: Semantics(
            image: true,
            label: l.synWheelLabel,
            child: CustomPaint(
              key: const Key('synastry_composite_wheel'),
              size: Size.square(420),
              painter: analysisWheelPainter(chart.cast<String, dynamic>(),
                  hasHouses: (comp['cusps'] as List? ?? const []).isNotEmpty),
            ),
          ),
        ),
        if (elementNote.isNotEmpty) ...[
          const SizedBox(height: 8),
          Text(elementNote,
              style: TextStyle(color: AppTheme.text, fontSize: 13.5)),
        ],
        if (balance.length == 4) ...[
          const SizedBox(height: 8),
          _heading(l.synElementBalance),
          Wrap(
            spacing: 8,
            children: [
              for (var i = 0; i < 4; i++)
                Container(
                  padding:
                      const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
                  decoration: BoxDecoration(
                    color: AppTheme.surfaceHighlight,
                    borderRadius: BorderRadius.circular(999),
                  ),
                  child: Text(
                    '${_elementName(l, i)} ${balance[i]}',
                    style: TextStyle(color: AppTheme.text, fontSize: 12),
                  ),
                ),
            ],
          ),
        ],
        _heading(l.synCompositeAspects),
        for (final a in aspects.take(16))
          Padding(
            padding: const EdgeInsets.only(bottom: 6),
            child: Text(
              '${localizeAstroName(l, '${a['bodyA']}')} '
              '${localizeAstroName(l, '${a['aspectName']}').toLowerCase()} '
              '${localizeAstroName(l, '${a['bodyB']}')} '
              '(${(a['orbDeg'] as num?)?.toStringAsFixed(1)}°)',
              style: TextStyle(color: AppTheme.text, fontSize: 13.5),
            ),
          ),
      ],
    );
  }

  String _elementName(AppLocalizations l, int i) => switch (i) {
        0 => l.synElementFire,
        1 => l.synElementEarth,
        2 => l.synElementAir,
        _ => l.synElementWater,
      };

  // ── Davison ────────────────────────────────────────────────────────────────

  Widget _davisonTab(AppLocalizations l, Map<String, dynamic> suite) {
    final dav = (suite['davison'] as Map?)?.cast<String, dynamic>();
    if (dav == null) {
      return Center(
        child: Text(_davison ? l.synUnavailable : l.synDavisonEnable,
            textAlign: TextAlign.center,
            style: TextStyle(color: AppTheme.textMuted)),
      );
    }
    final bodies = (dav['bodies'] as List? ?? const [])
        .map((e) => (e as Map).cast<String, dynamic>())
        .toList();
    final planets = [
      for (final b in bodies) {'name': b['name'], 'lon': b['lon_deg'] ?? b['lonDeg']},
    ];
    final chart = {
      'planets': planets,
      'cusps': dav['cusps'] ?? const [],
      'asc': dav['asc'],
      'mc': dav['mc'],
    };
    final jd = (dav['jdUt'] as num?)?.toDouble();
    return ListView(
      padding: const EdgeInsets.fromLTRB(12, 8, 12, 32),
      children: [
        Text(l.synDavisonIntro,
            style: TextStyle(color: AppTheme.textMuted, fontSize: 13)),
        if (jd != null)
          Text(formatJdDay(jd, context: context),
              style: TextStyle(color: AppTheme.textMuted, fontSize: 12.5)),
        const SizedBox(height: 8),
        Center(
          child: Semantics(
            image: true,
            label: l.synWheelLabel,
            child: CustomPaint(
              key: const Key('synastry_davison_wheel'),
              size: Size.square(420),
              painter: analysisWheelPainter(chart.cast<String, dynamic>(),
                  hasHouses: (dav['cusps'] as List? ?? const []).isNotEmpty),
            ),
          ),
        ),
      ],
    );
  }

  // ── Learn ──────────────────────────────────────────────────────────────────

  Widget _learn(AppLocalizations l) {
    final articles = <(String, String)>[
      ('kb://synastry/overview', l.synArticleOverview),
      ('kb://synastry/overlay-method', l.synArticleOverlay),
      ('kb://synastry/key-contacts', l.synArticleKeyContacts),
      ('kb://synastry/composite', l.synArticleComposite),
      ('kb://synastry/davison', l.synArticleDavison),
      ('kb://synastry/timing', l.synArticleTiming),
      ('kb://synastry/vedic-matching', l.synArticleVedic),
      ('kb://synastry/ancient-nativities', l.synArticleAncient),
      ('kb://synastry/beyond-romance', l.synArticleBeyondRomance),
      ('kb://synastry/cautions', l.synArticleCautions),
    ];
    return ListView(
      padding: const EdgeInsets.fromLTRB(12, 8, 12, 32),
      children: [
        for (final (slug, title) in articles)
          Card(
            key: Key('synastry_learn_$slug'),
            color: AppTheme.surface,
            margin: const EdgeInsets.only(bottom: 8),
            child: ListTile(
              leading: Icon(PIcons.auto_awesome_rounded,
                  color: AppTheme.primary, size: 20),
              title: Text(title,
                  style: TextStyle(color: AppTheme.text, fontSize: 14)),
              trailing: Icon(PIcons.chevron_right_rounded,
                  color: AppTheme.textMuted, size: 18),
              onTap: () =>
                  showKnowledgebaseArticleSheet(context, slug: slug),
            ),
          ),
      ],
    );
  }

  // ── Shared bits ────────────────────────────────────────────────────────────

  Widget _heading(String text) => Semantics(
        header: true,
        child: Padding(
          padding: const EdgeInsets.only(top: 14, bottom: 6),
          child: Text(text,
              style: TextStyle(
                  color: AppTheme.text,
                  fontWeight: FontWeight.w700,
                  fontSize: 15)),
        ),
      );

  Widget _bullet(AppLocalizations l, String text, {required bool positive}) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 6),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(positive ? '+ ' : '– ',
              style: TextStyle(
                  color: positive ? AppTheme.success : AppTheme.warning,
                  fontWeight: FontWeight.w700)),
          Expanded(
            child: Text(text,
                style: TextStyle(color: AppTheme.text, fontSize: 13.5)),
          ),
        ],
      ),
    );
  }
}