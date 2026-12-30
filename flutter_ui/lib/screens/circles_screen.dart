import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/semantics.dart';

import '../widgets/chart_avatar.dart';
import '../accessibility/astro_semantics.dart';
import '../ffi_bridge.dart';
import '../l10n/astro_names.dart';
import '../l10n/locale_format.dart';
import '../l10n/parabola_l10n.dart';
import '../icons/parabola_icons.dart';
import '../models/chart_query.dart';
import '../services/voice_actions.dart';
import '../theme.dart';
import '../widgets/app_feedback.dart';

/// The three rings around "me", innermost first.
enum CircleRing {
  inner,
  close,
  wider;

  String labelOf(AppLocalizations l) => switch (this) {
        CircleRing.inner => l.featCirclesRingInner,
        CircleRing.close => l.featCirclesRingClose,
        CircleRing.wider => l.featCirclesRingWider,
      };
  String get tag => 'circle:$name';
}

/// Tag on the case whose primary chart is "me".
const kCircleMeTag = 'circle:me';

/// Where Circles reads people from and stores rings. Rings live as case tags
/// (`circle:inner`, `circle:me`…), so they travel with the vault and backups.
class CirclesSource {
  const CirclesSource();

  /// Case summaries that have a primary chart.
  List<Map<String, dynamic>> listPeople() => ParabolaBridge.isAvailable
      ? ParabolaBridge()
          .listCases()
          .where((c) => c['primaryChart'] is Map)
          .toList()
      : const [];

  bool setTags(String caseId, List<String> tags) =>
      ParabolaBridge.isAvailable &&
      ParabolaBridge().updateCaseMeta(caseId: caseId, tags: tags) != null;

  /// CompareCharts of two chart records (A = me, B = them).
  Map<String, dynamic>? compare(
          Map<String, dynamic> a, Map<String, dynamic> b) =>
      ParabolaBridge.isAvailable
          ? ParabolaBridge().compareCharts(
              queryA: chartRecordToSparseQuery(a),
              queryB: chartRecordToSparseQuery(b))
          : null;

  /// The sky right now (A) against [chart] (B).
  Map<String, dynamic>? compareNow(Map<String, dynamic> chart) {
    if (!ParabolaBridge.isAvailable) return null;
    final n = DateTime.now().toUtc();
    String two(int v) => v.toString().padLeft(2, '0');
    return ParabolaBridge().compareCharts(queryA: {
      'year': n.year,
      'month': n.month,
      'day': n.day,
      'timeType': 'EXACT',
      'timeStr': '${two(n.hour)}:${two(n.minute)}:${two(n.second)}',
      'timezone': 'UTC',
      'hsys': 'W',
      'bodyIds': List<int>.from(kPlanetIds),
    }, queryB: chartRecordToSparseQuery(chart));
  }

  Map<String, dynamic>? compatibility(String meCaseId, String personCaseId) =>
      ParabolaBridge.isAvailable
          ? readCompatibility(personCaseId, personA: meCaseId).reading
          : null;
}

CircleRing? ringOf(Map<String, dynamic> person) {
  final tags = (person['tags'] as List?) ?? const [];
  for (final r in CircleRing.values) {
    if (tags.contains(r.tag)) return r;
  }
  return null;
}

String _name(Map<String, dynamic> p, [AppLocalizations? l]) =>
    ((p['title'] as String?)?.trim().isNotEmpty ?? false)
        ? (p['title'] as String).trim()
        : (l?.featCirclesUnnamed ?? 'Unnamed');

/// "Inner circle: Ana, Ben. Close: nobody yet. Wider: Cleo."
String circlesSummary(Map<CircleRing, List<String>> byRing, [AppLocalizations? l]) {
  final t = l ?? lookupAppLocalizations(const Locale('en'));
  return CircleRing.values.map((r) {
    final names = byRing[r] ?? const [];
    return t.featCirclesRingSummary(r.labelOf(t), names.isEmpty ? t.featCirclesNobodyYetShort : names.join(', '));
  }).join(' ');
}

List<Map<String, dynamic>> _crossAspects(Map<String, dynamic>? cmp) =>
    ((cmp?['crossAspects'] as List?) ?? const [])
        .whereType<Map>()
        .map((m) => m.cast<String, dynamic>())
        .toList();

String _aspectText(AppLocalizations l, Map<String, dynamic> a, String name) => l.featCirclesAspect(
    localizeAstroName(l, '${a['bodyA']}'),
    localizeAstroName(l, a['aspectName'] as String? ?? '').toLowerCase(),
    name,
    localizeAstroName(l, '${a['bodyB']}'));

class CirclesScreen extends StatefulWidget {
  const CirclesScreen({super.key, this.source = const CirclesSource()});

  final CirclesSource source;

  @override
  State<CirclesScreen> createState() => _CirclesScreenState();
}

class _CirclesScreenState extends State<CirclesScreen> {
  AppLocalizations get _l => l10nOf(context);
  List<Map<String, dynamic>> _people = [];
  final Map<String, Map<String, dynamic>?> _cmp = {};
  bool _diagram = false;
  final _diagramKey = GlobalKey();

  @override
  void initState() {
    super.initState();
    _load();
  }

  void _load() {
    _people = widget.source.listPeople().map(Map<String, dynamic>.from).toList();
    _cmp.clear();
    final me = _me;
    if (me != null) {
      for (final p in _members) {
        _cmp[p['id'] as String] = widget.source.compare(
            (me['primaryChart'] as Map).cast<String, dynamic>(),
            (p['primaryChart'] as Map).cast<String, dynamic>());
      }
    }
  }

  List<String> _tags(Map<String, dynamic> p) =>
      [for (final t in (p['tags'] as List?) ?? const []) '$t'];

  Map<String, dynamic>? get _me {
    for (final p in _people) {
      if (_tags(p).contains(kCircleMeTag)) return p;
    }
    for (final p in _people) {
      if ((p['primaryChart'] as Map?)?['subjectDesignation'] == 'self') {
        return p;
      }
    }
    return null;
  }

  List<Map<String, dynamic>> get _members =>
      _people.where((p) => p != _me && ringOf(p) != null).toList();

  Map<CircleRing, List<Map<String, dynamic>>> get _byRing => {
        for (final r in CircleRing.values)
          r: _members.where((p) => ringOf(p) == r).toList(),
      };

  String? _topAspect(Map<String, dynamic> p) {
    final aspects = _crossAspects(_cmp[p['id']]);
    return aspects.isEmpty ? null : _aspectText(_l, aspects.first, _name(p, _l));
  }

  String _personLabel(Map<String, dynamic> p) {
    final top = _topAspect(p);
    return '${_name(p, _l)}, ${ringOf(p)?.labelOf(_l) ?? ''}'
        '${top == null ? '' : ', $top'}';
  }

  /// Sets [p]'s ring tag (null removes them) and persists it.
  void _setRing(Map<String, dynamic> p, CircleRing? ring) {
    final before = ringOf(p);
    final tags = _tags(p)
      ..removeWhere((t) => t.startsWith('circle:') && t != kCircleMeTag);
    if (ring != null) tags.add(ring.tag);
    final saved = widget.source.setTags(p['id'] as String, tags);
    if (!mounted) return; // An undo after this screen closed.
    if (!saved) {
      _say(_l.featCirclesSaveFailed(_name(p, _l)));
      return;
    }
    setState(() {
      p['tags'] = tags;
      final me = _me;
      if (ring != null && me != null && !_cmp.containsKey(p['id'])) {
        _cmp[p['id'] as String] = widget.source.compare(
            (me['primaryChart'] as Map).cast<String, dynamic>(),
            (p['primaryChart'] as Map).cast<String, dynamic>());
      }
    });
    if (ring == null) {
      showUndoToast(context, _l.featCirclesRemoved(_name(p, _l)),
          () => _setRing(p, before));
    } else {
      _say(_l.featCirclesMoved(_name(p, _l), ring.labelOf(_l)));
    }
  }

  void _setMe(String? caseId) {
    for (final p in _people) {
      final tags = _tags(p);
      final isNew = p['id'] == caseId;
      if (tags.contains(kCircleMeTag) == isNew) continue;
      tags.removeWhere((t) => t.startsWith('circle:'));
      if (isNew) tags.add(kCircleMeTag);
      if (widget.source.setTags(p['id'] as String, tags)) p['tags'] = tags;
    }
    setState(_load);
  }

  void _say(String text) {
    announceForAccessibility(context, text);
    ScaffoldMessenger.maybeOf(context)
        ?.showSnackBar(SnackBar(content: Text(text)));
  }

  Future<void> _addPerson() async {
    final me = _me;
    final options =
        _people.where((p) => p != me && ringOf(p) == null).toList();
    if (options.isEmpty) {
      _say(_l.featCirclesEveryoneAdded);
      return;
    }
    final picked = await showDialog<Map<String, dynamic>>(
      context: context,
      builder: (ctx) => SimpleDialog(
        title: Text(_l.featCirclesAddTitle),
        children: [
          for (final p in options)
            SimpleDialogOption(
              key: Key('circles_add_${p['id']}'),
              onPressed: () => Navigator.pop(ctx, p),
              child: Text(_name(p, _l)),
            ),
        ],
      ),
    );
    if (picked == null || !mounted) return;
    final ring = await _pickRing(picked);
    if (ring != null) _setRing(picked, ring);
  }

  Future<CircleRing?> _pickRing(Map<String, dynamic> p) =>
      showDialog<CircleRing>(
        context: context,
        builder: (ctx) => SimpleDialog(
          title: Text(_l.featCirclesWhichCircle(_name(p, _l))),
          children: [
            for (final r in CircleRing.values)
              SimpleDialogOption(
                key: Key('circles_ring_${r.name}'),
                onPressed: () => Navigator.pop(ctx, r),
                child: Text(r.labelOf(_l)),
              ),
          ],
        ),
      );

  Widget _menu(Map<String, dynamic> p) => PopupMenuButton<CircleRing?>(
        key: Key('circles_menu_${p['id']}'),
        tooltip: _l.featCirclesMoveOrRemove(_name(p, _l)),
        icon: Icon(PIcons.more_vert, color: AppTheme.textMuted),
        onSelected: (r) => _setRing(p, r),
        itemBuilder: (_) => [
          for (final r in CircleRing.values)
            if (r != ringOf(p))
              PopupMenuItem(
                key: Key('circles_move_${r.name}'),
                value: r,
                child: Text(_l.featCirclesMoveTo(r.labelOf(_l))),
              ),
          PopupMenuItem(
            key: const Key('circles_remove'),
            // A null value would count as closing the menu.
            onTap: () => _setRing(p, null),
            child: Text(_l.featCirclesRemove),
          ),
        ],
      );

  void _openRelationship(Map<String, dynamic> p) {
    final me = _me!;
    final name = _name(p, _l);
    final aspects = _crossAspects(_cmp[p['id']]).take(6).toList();
    final reading =
        widget.source.compatibility(me['id'] as String, p['id'] as String);
    final shared = _sharedTransits(me, p);
    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      backgroundColor: AppTheme.surface,
      builder: (ctx) => DraggableScrollableSheet(
        expand: false,
        initialChildSize: 0.7,
        builder: (ctx, scroll) => ListView(
          controller: scroll,
          padding: const EdgeInsets.all(20),
          children: [
            Semantics(
              header: true,
              child: Text(_l.featCirclesYouAnd(name),
                  style: TextStyle(
                      color: AppTheme.text,
                      fontSize: 20,
                      fontWeight: FontWeight.w700)),
            ),
            Text(ringOf(p)?.labelOf(_l) ?? '',
                style: TextStyle(color: AppTheme.textMuted)),
            if (reading != null) ...[
              const SizedBox(height: 16),
              Text(_l.featCirclesCompatibility('${reading['score']}', '${reading['verdict']}'),
                  style: TextStyle(
                      color: AppTheme.primary, fontWeight: FontWeight.w600)),
              const SizedBox(height: 4),
              Text('${reading['spoken'] ?? ''}',
                  style: TextStyle(color: AppTheme.text)),
            ],
            const SizedBox(height: 16),
            _sectionHeader(_l.featCirclesWhereCross),
            if (aspects.isEmpty)
              Text(_l.featCirclesNoCross,
                  style: TextStyle(color: AppTheme.textMuted)),
            for (final a in aspects)
              Text(
                  _l.featCirclesAspectOrb(_aspectText(_l, a, name), formatDecimal(a['orbDeg'] as num, 1)) +
                      (a['certain'] == false ? _l.featCirclesDependsOnBirthTime : ''),
                  style: TextStyle(color: AppTheme.text)),
            const SizedBox(height: 16),
            _sectionHeader(_l.featCirclesActiveNow),
            Text(
                shared.isEmpty
                    ? _l.featCirclesNoSharedTransit
                    : shared.join('\n'),
                style: TextStyle(
                    color: shared.isEmpty ? AppTheme.textMuted : AppTheme.text)),
            const SizedBox(height: 20),
            FilledButton.icon(
              key: const Key('circles_open_synastry'),
              icon: Icon(PIcons.people_outline_rounded),
              label: Text(_l.featCirclesOpenSynastry),
              onPressed: () {
                Navigator.pop(ctx);
                _openSynastry(me, p);
              },
            ),
            const SizedBox(height: 8),
            OutlinedButton.icon(
              key: const Key('circles_open_synastry_suite'),
              icon: Icon(PIcons.auto_awesome_rounded),
              label: Text(_l.featCirclesOpenSynastrySuite),
              onPressed: () {
                Navigator.pop(ctx);
                _openSynastrySuite(me, p);
              },
            ),
          ],
        ),
      ),
    );
  }

  Widget _sectionHeader(String text) => Semantics(
        header: true,
        child: Padding(
          padding: const EdgeInsets.only(bottom: 6),
          child: Text(text,
              style: TextStyle(
                  color: AppTheme.text, fontWeight: FontWeight.w700)),
        ),
      );

  /// Transiting bodies within 2° of an aspect to both charts right now.
  List<String> _sharedTransits(Map<String, dynamic> me, Map<String, dynamic> p) {
    Map<String, String> hits(Map<String, dynamic> chart) {
      final out = <String, String>{};
      for (final a in _crossAspects(
          widget.source.compareNow(chart.cast<String, dynamic>()))) {
        if (((a['orbDeg'] as num?) ?? 99) > 2) continue;
        out.putIfAbsent('${a['bodyA']}',
            () => '${localizeAstroName(_l, a['aspectName'] as String? ?? '').toLowerCase()} ${localizeAstroName(_l, '${a['bodyB']}')}');
      }
      return out;
    }

    final mine = hits((me['primaryChart'] as Map).cast<String, dynamic>());
    if (mine.isEmpty) return const [];
    final theirs = hits((p['primaryChart'] as Map).cast<String, dynamic>());
    return [
      for (final body in mine.keys)
        if (theirs.containsKey(body))
          _l.featCirclesSharedTransit(localizeAstroName(_l, body), mine[body]!, theirs[body]!, _name(p, _l)),
    ];
  }

  Map<String, dynamic> _viewArgs(Map<String, dynamic> person) {
    final ch = (person['primaryChart'] as Map).cast<String, dynamic>();
    return {
      'label': _name(person, _l),
      'location': ch['locationName'] ?? '',
      'caseId': person['id'],
      'chartId': ch['id'],
      'chartData': {
        'jdUt': ch['jdUt'],
        'lat': ch['lat'],
        'lon': ch['lon'],
        'hsys': ch['hsys'] ?? 'W',
      },
    };
  }

  void _openSynastry(Map<String, dynamic> me, Map<String, dynamic> p) {
    final title = '${_name(me, _l)} × ${_name(p, _l)}';
    Navigator.pushNamed(context, '/chart_view', arguments: {
      ..._viewArgs(me),
      'label': title,
      'chartTitle': title,
      'biwheelOuterChart': _viewArgs(p),
    });
  }

  /// The full Synastry suite for the pair, on its own screen.
  void _openSynastrySuite(Map<String, dynamic> me, Map<String, dynamic> p) {
    Navigator.pushNamed(context, '/synastry', arguments: {
      'chartA': _viewArgs(me),
      'chartB': _viewArgs(p),
    });
  }

  @override
  Widget build(BuildContext context) {
    final me = _me;
    return Scaffold(
      backgroundColor: AppTheme.background,
      appBar: AppBar(
        backgroundColor: AppTheme.appBarSurface,
        title: Text(_l.featCirclesTitle),
        actions: [
          if (me != null)
            IconButton(
              key: const Key('circles_add'),
              tooltip: _l.featCirclesAddPerson,
              icon: Icon(PIcons.add),
              onPressed: _addPerson,
            ),
        ],
      ),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          _mePicker(me),
          const SizedBox(height: 12),
          if (me != null) ...[
            SegmentedButton<bool>(
              key: const Key('circles_view_toggle'),
              segments: [
                ButtonSegment(value: false, label: Text(_l.featCirclesList)),
                ButtonSegment(value: true, label: Text(_l.featCirclesDiagram)),
              ],
              selected: {_diagram},
              onSelectionChanged: (s) => setState(() => _diagram = s.first),
            ),
            const SizedBox(height: 12),
            if (_diagram) _buildDiagram(me) else ..._buildList(),
          ],
        ],
      ),
    );
  }

  Widget _mePicker(Map<String, dynamic>? me) {
    if (_people.isEmpty) {
      return Text(_l.featCirclesEmpty,
          style: TextStyle(color: AppTheme.textMuted));
    }
    return DropdownButtonFormField<String>(
      key: const Key('circles_me_picker'),
      initialValue: me?['id'] as String?,
      decoration: InputDecoration(labelText: _l.featCirclesMeLabel),
      dropdownColor: AppTheme.surface,
      items: [
        for (final p in _people)
          DropdownMenuItem(value: p['id'] as String, child: Text(_name(p, _l))),
      ],
      onChanged: _setMe,
    );
  }

  List<Widget> _buildList() {
    final byRing = _byRing;
    return [
      for (final r in CircleRing.values) ...[
        _sectionHeader(r.labelOf(_l)),
        if (byRing[r]!.isEmpty)
          Padding(
            padding: const EdgeInsets.only(bottom: 12),
            child: Text(_l.featCirclesNobodyYet,
                style: TextStyle(color: AppTheme.textMuted)),
          ),
        for (final p in byRing[r]!)
          MergeSemantics(
            child: ListTile(
              key: Key('circles_person_${p['id']}'),
              leading: ExcludeSemantics(child: _avatar(p, r)),
              title: Text(_name(p, _l), style: TextStyle(color: AppTheme.text)),
              subtitle: Text('${r.labelOf(_l)}${_topAspect(p) == null ? '' : ' · ${_topAspect(p)}'}',
                  style: TextStyle(color: AppTheme.textMuted)),
              trailing: _menu(p),
              onTap: () => _openRelationship(p),
            ),
          ),
        const SizedBox(height: 8),
      ],
    ];
  }

  Color _ringColor(CircleRing r) => switch (r) {
        CircleRing.inner => AppTheme.primary,
        CircleRing.close => AppTheme.secondary,
        CircleRing.wider => AppTheme.gold,
      };

  Widget _avatar(Map<String, dynamic> p, CircleRing r, {double size = 40}) =>
      Container(
        width: size,
        height: size,
        alignment: Alignment.center,
        decoration: BoxDecoration(
          shape: BoxShape.circle,
          color: AppTheme.surfaceHighlight,
          border: Border.all(color: _ringColor(r), width: 2),
        ),
        child: ChartAvatar(
          caseId: p['id'] as String?,
          chart: (p['primaryChart'] as Map?)?.cast<String, dynamic>(),
          size: size - 4,
          excludeSemantics: true,
          fallback: Text(nameInitials(_name(p, _l)),
              style: TextStyle(
                  color: AppTheme.text, fontWeight: FontWeight.w700)),
        ),
      );

  static const _ringFrac = {
    CircleRing.inner: 0.33,
    CircleRing.close: 0.63,
    CircleRing.wider: 0.92,
  };

  Widget _buildDiagram(Map<String, dynamic> me) {
    final byRing = _byRing;
    final summary = circlesSummary(
        {for (final e in byRing.entries) e.key: e.value.map((p) => _name(p, _l)).toList()}, _l);
    return LayoutBuilder(builder: (context, box) {
      final size = math.min(box.maxWidth, 420.0);
      final c = size / 2;
      const av = 48.0;
      final children = <Widget>[
        ExcludeSemantics(
          child: CustomPaint(
            size: Size(size, size),
            painter: _RingsPainter(
                [for (final r in CircleRing.values) _ringColor(r)],
                [for (final r in CircleRing.values) _ringFrac[r]!],
                AppTheme.border),
          ),
        ),
        Positioned(
          left: c - av / 2,
          top: c - av / 2,
          child: ExcludeSemantics(
            child: Container(
              width: av,
              height: av,
              alignment: Alignment.center,
              decoration: BoxDecoration(
                  shape: BoxShape.circle, color: AppTheme.primary),
              child: Text(_l.featCirclesMe,
                  style: TextStyle(
                      color: AppTheme.onPrimary, fontWeight: FontWeight.w700)),
            ),
          ),
        ),
      ];
      for (final r in CircleRing.values) {
        final ps = byRing[r]!;
        final radius = c * _ringFrac[r]!;
        for (var i = 0; i < ps.length; i++) {
          final p = ps[i];
          // Offset each ring's start angle so neighbours on adjacent rings
          // don't line up.
          final a = -math.pi / 2 + 2 * math.pi * i / ps.length + r.index * 0.5;
          final pos = Offset(c + radius * math.cos(a), c + radius * math.sin(a));
          final avatar = _avatar(p, r, size: av);
          children.add(Positioned(
            left: pos.dx - av / 2,
            top: pos.dy - av / 2,
            child: Semantics(
              container: true,
              button: true,
              label: _personLabel(p),
              hint: _l.featCirclesOpensHint,
              customSemanticsActions: {
                for (final other in CircleRing.values)
                  if (other != r)
                    CustomSemanticsAction(label: _l.featCirclesMoveTo(other.labelOf(_l))):
                        () => _setRing(p, other),
              },
              child: LongPressDraggable<String>(
                data: p['id'] as String,
                feedback: Material(
                    type: MaterialType.transparency, child: avatar),
                childWhenDragging: Opacity(opacity: 0.3, child: avatar),
                onDragEnd: (d) => _dropAt(p, d.offset + const Offset(av / 2, av / 2), c),
                child: InkWell(
                  key: Key('circles_avatar_${p['id']}'),
                  customBorder: const CircleBorder(),
                  onTap: () => _openRelationship(p),
                  child: avatar,
                ),
              ),
            ),
          ));
        }
      }
      return Center(
        child: Semantics(
          key: const Key('circles_diagram'),
          container: true,
          label: summary,
          child: SizedBox(
            key: _diagramKey,
            width: size,
            height: size,
            child: Stack(children: children),
          ),
        ),
      );
    });
  }

  /// Moves [p] to the ring nearest the drop point.
  void _dropAt(Map<String, dynamic> p, Offset global, double c) {
    final box = _diagramKey.currentContext?.findRenderObject() as RenderBox?;
    if (box == null) return;
    final d = (box.globalToLocal(global) - Offset(c, c)).distance / c;
    if (d > 1.1) return;
    final ring = CircleRing.values.reduce((best, r) =>
        (d - _ringFrac[r]!).abs() < (d - _ringFrac[best]!).abs() ? r : best);
    if (ring != ringOf(p)) _setRing(p, ring);
  }
}

class _RingsPainter extends CustomPainter {
  _RingsPainter(this.colors, this.fracs, this.border);
  final List<Color> colors;
  final List<double> fracs;
  final Color border;

  @override
  void paint(Canvas canvas, Size size) {
    final c = size.center(Offset.zero);
    for (var i = 0; i < colors.length; i++) {
      canvas.drawCircle(
          c,
          size.width / 2 * fracs[i],
          Paint()
            ..style = PaintingStyle.stroke
            ..strokeWidth = 1.5
            ..color = colors[i].withValues(alpha: 0.6));
    }
  }

  @override
  bool shouldRepaint(_RingsPainter old) =>
      old.colors != colors || old.fracs != fracs;
}
