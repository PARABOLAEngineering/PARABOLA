import 'dart:async';
import 'dart:io';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/semantics.dart';
import 'package:flutter/services.dart';

import '../../ffi_bridge.dart';
import '../../l10n/astro_names.dart';
import '../../l10n/parabola_l10n.dart';
import '../../services/feed_sources.dart';
import '../../services/user_location_service.dart';
import '../../theme.dart';
import '../app_feedback.dart';

/// Chart fields a sheet can be built from; the core fills them per chart
/// (`BuildCaseChartSheet`). "… degree" columns are absolute longitudes, ready to graph.
const kChartSheetFields = [
  'label', 'date', 'year', 'place', 'lat', 'lon',
  'Sun sign', 'Sun degree', 'Moon sign', 'Moon degree',
  'Mercury sign', 'Venus sign', 'Mars sign', 'Jupiter sign', 'Saturn sign',
  'Uranus sign', 'Neptune sign', 'Pluto sign',
  'Ascendant sign', 'Ascendant degree', 'MC sign',
];

/// A case's spreadsheets: edit cells, sort, see column statistics, graph a
/// numeric column, copy as CSV, and build a sheet straight from the charts.
class CaseSheetsView extends StatelessWidget {
  final String caseId;
  final List<Map<String, dynamic>> sheets;
  final ValueChanged<Map<String, dynamic>> onCaseChanged;

  const CaseSheetsView({
    super.key,
    required this.caseId,
    required this.sheets,
    required this.onCaseChanged,
  });

  Future<void> _new(BuildContext context, {bool fromCharts = false, String? template}) async {
    var columns = <String>['A', 'B', 'C'];
    var rows = <List<String>>[
      for (var i = 0; i < 3; i++) ['', '', ''],
    ];
    final l10n = l10nOf(context);
    var title = l10n.caseSheetUntitled;
    if (template != null) {
      final t = kSheetTemplates[template]!;
      title = sheetTemplateLabel(l10n, template);
      columns = [...t];
      rows = [List.filled(t.length, '', growable: true)];
    }
    if (fromCharts) {
      final picked = await _pickFields(context);
      if (picked == null || picked.isEmpty) return;
      try {
        final r = await ParabolaBridge().buildCaseChartSheet(caseId: caseId, fields: picked);
        columns = [for (final c in (r['columns'] as List? ?? const [])) '$c'];
        rows = [
          for (final row in (r['rows'] as List? ?? const []))
            [for (final c in row as List) '$c'],
        ];
        title = l10n.caseSheetChartsTitle(picked.take(3).join(', '));
      } on StateError catch (e) {
        if (context.mounted) {
          ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(e.message)));
        }
        return;
      }
    }
    if (!context.mounted) return;
    await Navigator.of(context).push(MaterialPageRoute<void>(
      builder: (_) => CaseSheetEditor(
        caseId: caseId,
        sheet: {'title': title, 'columns': columns, 'rows': rows},
        onCaseChanged: onCaseChanged,
      ),
    ));
  }

  Future<List<String>?> _pickFields(BuildContext context) {
    final chosen = <String>{'label', 'date', 'Sun sign', 'Moon sign', 'Ascendant sign'};
    return showDialog<List<String>>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, set) => AlertDialog(
          title: Text(l10nOf(ctx).caseSheetColumnsFromCharts),
          content: SizedBox(
            width: 360,
            child: ListView(
              shrinkWrap: true,
              children: [
                for (final f in kChartSheetFields)
                  CheckboxListTile(
                    key: Key('sheet_field_$f'),
                    dense: true,
                    value: chosen.contains(f),
                    title: Text(f),
                    onChanged: (v) => set(() => v! ? chosen.add(f) : chosen.remove(f)),
                  ),
              ],
            ),
          ),
          actions: [
            TextButton(onPressed: () => Navigator.pop(ctx), child: Text(l10nOf(ctx).actionCancel)),
            FilledButton(
              key: const Key('sheet_fields_build'),
              onPressed: () => Navigator.pop(ctx, [for (final f in kChartSheetFields) if (chosen.contains(f)) f]),
              child: Text(l10nOf(ctx).caseSheetBuild),
            ),
          ],
        ),
      ),
    );
  }

  /// Connects a new sheet to a CSV, RSS/Atom or JSON address and loads it.
  Future<void> _connect(BuildContext context) async {
    final result = await showDialog<(String, Map<String, dynamic>, FeedTable)>(
      context: context,
      builder: (_) => const ConnectSourceDialog(),
    );
    if (result == null || !context.mounted) return;
    final (title, source, table) = result;
    await Navigator.of(context).push(MaterialPageRoute<void>(
      builder: (_) => CaseSheetEditor(
        caseId: caseId,
        sheet: {'title': title, 'columns': table.columns, 'rows': table.rows, 'source': source},
        onCaseChanged: onCaseChanged,
        startDirty: true,
      ),
    ));
  }

  /// Paste CSV (comma, semicolon or tab separated; first row = column names).
  Future<void> _importCsv(BuildContext context) async {
    final c = TextEditingController();
    final text = await showDialog<String>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(l10nOf(ctx).caseSheetImportCsv),
        content: SizedBox(
          width: 520,
          child: TextField(
            key: const Key('sheet_csv_field'),
            controller: c,
            maxLines: 12,
            decoration: InputDecoration(hintText: l10nOf(ctx).caseSheetCsvHint),
          ),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx), child: Text(l10nOf(ctx).actionCancel)),
          FilledButton(
            key: const Key('sheet_csv_import'),
            onPressed: () => Navigator.pop(ctx, c.text),
            child: Text(l10nOf(ctx).caseSheetImport),
          ),
        ],
      ),
    );
    c.dispose();
    final table = parseCsv(text ?? '');
    if (table.isEmpty || !context.mounted) return;
    final width = table.map((r) => r.length).reduce(math.max);
    List<String> pad(List<String> r) => [...r, for (var i = r.length; i < width; i++) ''];
    await Navigator.of(context).push(MaterialPageRoute<void>(
      builder: (_) => CaseSheetEditor(
        caseId: caseId,
        sheet: {
          'title': l10nOf(context).caseSheetImported,
          'columns': pad(table.first),
          'rows': [for (final r in table.skip(1)) pad(r)],
        },
        onCaseChanged: onCaseChanged,
      ),
    ));
  }

  @override
  Widget build(BuildContext context) {
    final l10n = l10nOf(context);
    return ListView(
      key: const Key('case_sheets_view'),
      padding: const EdgeInsets.all(16),
      children: [
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: [
            FilledButton.icon(
              key: const Key('sheet_new_from_charts'),
              onPressed: () => _new(context, fromCharts: true),
              icon: const Icon(Icons.table_chart_outlined, size: 18),
              label: Text(l10n.caseSheetNewFromCharts),
            ),
            OutlinedButton.icon(
              key: const Key('sheet_new_blank'),
              onPressed: () => _new(context),
              icon: const Icon(Icons.add, size: 18),
              label: Text(l10n.caseSheetBlank),
            ),
            OutlinedButton.icon(
              key: const Key('sheet_connect_source'),
              onPressed: () => _connect(context),
              icon: const Icon(Icons.rss_feed, size: 18),
              label: Text(l10n.caseSheetConnectSource),
            ),
            OutlinedButton.icon(
              key: const Key('sheet_import_csv'),
              onPressed: () => _importCsv(context),
              icon: const Icon(Icons.file_upload_outlined, size: 18),
              label: Text(l10n.caseSheetImportCsv),
            ),
            PopupMenuButton<String>(
              key: const Key('sheet_templates'),
              tooltip: l10n.caseSheetTemplateTooltip,
              onSelected: (t) => _new(context, template: t),
              itemBuilder: (_) => [
                for (final t in kSheetTemplates.keys) PopupMenuItem(value: t, child: Text(sheetTemplateLabel(l10n, t))),
              ],
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
                child: Row(mainAxisSize: MainAxisSize.min, children: [
                  const Icon(Icons.dashboard_customize_outlined, size: 18),
                  const SizedBox(width: 6),
                  Text(l10n.caseSheetTemplates),
                ]),
              ),
            ),
          ],
        ),
        const SizedBox(height: 12),
        if (sheets.isEmpty)
          Text(
            l10n.caseSheetEmptyHint,
            style: TextStyle(color: AppTheme.textMuted, fontSize: 12.5),
          ),
        for (final s in sheets)
          ListTile(
            key: Key('sheet_item_${s['id']}'),
            leading: Icon(s['source'] is Map ? Icons.rss_feed : Icons.grid_on,
                semanticLabel: s['source'] is Map ? l10n.caseSheetConnectedSemantics : l10n.caseSheetSemantics),
            title: Text('${s['title']}'),
            subtitle: Text(l10n.caseSheetRowsColumns((s['rows'] as List?)?.length ?? 0, (s['columns'] as List?)?.length ?? 0)),
            onTap: () => Navigator.of(context).push(MaterialPageRoute<void>(
              builder: (_) => CaseSheetEditor(caseId: caseId, sheet: s, onCaseChanged: onCaseChanged),
            )),
          ),
      ],
    );
  }
}

/// Parses a cell as a number ("12.5", "12.5°", "1,200"); null when it is not one.
double? sheetNumber(String cell) =>
    double.tryParse(cell.replaceAll(',', '').replaceAll('°', '').trim());

const kDateColumnNames = ['date', 'time', 'datetime', 'day', 'timestamp'];

const kSheetTemplates = {
  'Price history': ['Date', 'Open', 'High', 'Low', 'Close', 'Volume'],
  'Trade ledger': ['Date', 'Symbol', 'Side', 'Quantity', 'Price', 'Fees', 'P/L', 'Note'],
  'Event log': ['Date', 'Event', 'Category', 'Note'],
};

/// Display name of a [kSheetTemplates] entry; its columns stay English (they are data).
String sheetTemplateLabel(AppLocalizations l10n, String template) => switch (template) {
      'Price history' => l10n.caseSheetTemplatePriceHistory,
      'Trade ledger' => l10n.caseSheetTemplateTradeLedger,
      'Event log' => l10n.caseSheetTemplateEventLog,
      _ => template,
    };

/// Display name of a [kCastPlaces] entry: exchange names are proper names.
String castPlaceLabel(AppLocalizations l10n, int i) => i == 0 ? l10n.caseSheetYourLocation : kCastPlaces[i].$1;

/// Parses CSV (RFC 4180 quoting); the delimiter is whichever of comma, semicolon or
/// tab is most common in the first line.
List<List<String>> parseCsv(String text) {
  final t = text.replaceAll('\r\n', '\n').trim();
  if (t.isEmpty) return const [];
  final first = t.split('\n').first;
  final delim = [',', ';', '\t']
      .reduce((a, b) => a.allMatches(first).length >= b.allMatches(first).length ? a : b);
  final rows = <List<String>>[];
  var row = <String>[];
  final cell = StringBuffer();
  var quoted = false;
  for (var i = 0; i < t.length; i++) {
    final ch = t[i];
    if (quoted) {
      if (ch == '"' && i + 1 < t.length && t[i + 1] == '"') {
        cell.write('"');
        i++;
      } else if (ch == '"') {
        quoted = false;
      } else {
        cell.write(ch);
      }
    } else if (ch == '"') {
      quoted = true;
    } else if (ch == delim) {
      row.add(cell.toString().trim());
      cell.clear();
    } else if (ch == '\n') {
      row.add(cell.toString().trim());
      cell.clear();
      rows.add(row);
      row = <String>[];
    } else {
      cell.write(ch);
    }
  }
  row.add(cell.toString().trim());
  rows.add(row);
  return rows;
}

/// Reads ISO ("2024-01-05", "2024-01-05T09:30") or "2024/01/05" dates as UTC.
DateTime? sheetDate(String cell) {
  final d = DateTime.tryParse(cell.trim().replaceAll('/', '-'));
  return d == null ? null : DateTime.utc(d.year, d.month, d.day, d.hour, d.minute);
}

double julianDay(DateTime utc) => utc.millisecondsSinceEpoch / 86400000.0 + 2440587.5;

String formatJdDate(double jd) {
  final d = DateTime.fromMillisecondsSinceEpoch(((jd - 2440587.5) * 86400000).round(), isUtc: true);
  return '${d.year.toString().padLeft(4, '0')}-${d.month.toString().padLeft(2, '0')}-${d.day.toString().padLeft(2, '0')}';
}

/// Columns for a candlestick graph: (date, open, high, low, close), matched by name.
({int date, int open, int high, int low, int close})? ohlcColumns(List<String> cols) {
  int find(List<String> names) =>
      cols.indexWhere((c) => names.contains(c.trim().toLowerCase()));
  final r = (
    date: find(kDateColumnNames),
    open: find(['open', 'o']),
    high: find(['high', 'h']),
    low: find(['low', 'l']),
    close: find(['close', 'c', 'adj close', 'price']),
  );
  return [r.date, r.open, r.high, r.low, r.close].contains(-1) ? null : r;
}

/// Where a row's moment is cast: name, lat, lon, and for exchanges the usual
/// opening bell in UTC hours (used for date-only rows).
// shortcut: opening bells use standard time (no DST shift); rows with a time are exact.
const kCastPlaces = <(String, double, double, double?)>[
  ('Your location', double.nan, double.nan, null),
  ('New York (NYSE / Nasdaq)', 40.7069, -74.0113, 14.5),
  ('London (LSE)', 51.5145, -0.0985, 8.0),
  ('Frankfurt (Xetra)', 50.1155, 8.6720, 8.0),
  ('Tokyo (TSE)', 35.6828, 139.7780, 0.0),
  ('Hong Kong (HKEX)', 22.2837, 114.1580, 1.5),
  ('Chicago (CME)', 41.8826, -87.6326, 14.5),
];

(String, double, double, double?) castPlace(int i) {
  final p = kCastPlaces[i.clamp(0, kCastPlaces.length - 1)];
  if (!p.$2.isNaN) return p;
  final here = UserLocationService.instance.currentLocation;
  return (here.locationName, here.lat, here.lon, null);
}

/// RFC 4180 CSV: quotes fields containing commas, quotes or newlines.
String sheetToCsv(List<String> columns, List<List<String>> rows) {
  String q(String v) => RegExp(r'[",\n\r]').hasMatch(v) ? '"${v.replaceAll('"', '""')}"' : v;
  return [columns, ...rows].map((r) => r.map(q).join(',')).join('\n');
}

class CaseSheetEditor extends StatefulWidget {
  final String caseId;
  final Map<String, dynamic> sheet;
  final ValueChanged<Map<String, dynamic>> onCaseChanged;
  /// True for a sheet that was built (imported, connected) but not saved yet.
  final bool startDirty;

  const CaseSheetEditor({
    super.key,
    required this.caseId,
    required this.sheet,
    required this.onCaseChanged,
    this.startDirty = false,
  });

  @override
  State<CaseSheetEditor> createState() => _CaseSheetEditorState();
}

class _CaseSheetEditorState extends State<CaseSheetEditor> {
  late final TextEditingController _title =
      TextEditingController(text: '${widget.sheet['title'] ?? l10nOf(context).caseSheetUntitled}');
  late List<String> _cols = [for (final c in (widget.sheet['columns'] as List? ?? const [])) '$c'];
  late List<List<String>> _rows = [
    for (final r in (widget.sheet['rows'] as List? ?? const []))
      [for (var i = 0; i < _cols.length; i++) i < (r as List).length ? '${r[i]}' : ''],
  ];
  late String? _id = widget.sheet['id'] as String?;
  late Map<String, dynamic>? _source =
      widget.sheet['source'] is Map ? Map<String, dynamic>.from(widget.sheet['source'] as Map) : null;
  bool _refreshing = false;
  int? _graphCol;
  /// "bars" | "line" | "candles"
  String _mode = 'bars';
  late bool _dirty = widget.startDirty;
  bool _showSky = false;
  Set<String> _skyKinds = {'station', 'lunation'};
  List<Map<String, dynamic>> _skyEvents = const [];
  String? _skyError;

  @override
  void dispose() {
    _title.dispose();
    super.dispose();
  }

  void _edit(void Function() f) => setState(() {
        f();
        _dirty = true;
      });

  Future<String?> _prompt(String label, String initial) {
    final c = TextEditingController(text: initial);
    return showDialog<String>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(label),
        content: TextField(
          key: const Key('sheet_prompt_field'),
          controller: c,
          autofocus: true,
          onSubmitted: (v) => Navigator.pop(ctx, v),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx), child: Text(l10nOf(ctx).actionCancel)),
          FilledButton(
            key: const Key('sheet_prompt_ok'),
            onPressed: () => Navigator.pop(ctx, c.text),
            child: Text(l10nOf(ctx).caseSheetOk),
          ),
        ],
      ),
    ).whenComplete(c.dispose);
  }

  Future<void> _save() async {
    try {
      final c = ParabolaBridge().upsertCaseSheet(
        caseId: widget.caseId,
        sheetId: _id,
        title: _title.text,
        columns: _cols,
        rows: _rows,
        source: _source,
      );
      widget.onCaseChanged(c);
      final saved = asMapList(c['sheets']).where((s) => s['title'] == _title.text.trim()).lastOrNull;
      setState(() {
        _id ??= saved?['id'] as String?;
        _dirty = false;
      });
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(l10nOf(context).caseSheetSaved)));
    } on StateError catch (e) {
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(e.message)));
    }
  }

  /// Re-downloads the connected source and replaces the rows.
  Future<void> _refresh() async {
    final src = _source;
    if (src == null) return;
    setState(() => _refreshing = true);
    try {
      final table = parseFeed(await fetchFeedText('${src['url']}'), '${src['format']}');
      if (!mounted) return;
      _edit(() {
        _cols = table.columns;
        _rows = table.rows;
        _sorted = null;
        _source = {...src, 'lastFetchedUtc': DateTime.now().toUtc().toIso8601String()};
      });
      if (_showSky) _loadSky();
      SemanticsService.sendAnnouncement(
          View.of(context), l10nOf(context).caseSheetRefreshed(_rows.length), Directionality.of(context));
    } on Object catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(
            content: Text(l10nOf(context).caseSheetRefreshFailed(describeFeedError(e, l10nOf(context))))));
      }
    } finally {
      if (mounted) setState(() => _refreshing = false);
    }
  }

  Future<void> _delete() async {
    if (_id == null) return Navigator.pop(context);
    final caseId = widget.caseId, onCaseChanged = widget.onCaseChanged;
    final c = ParabolaBridge().deleteCaseSheet(caseId: caseId, sheetId: _id!);
    if (c != null) {
      onCaseChanged(c);
      final trashId = ParabolaBridge()
          .listTrash()
          .where((t) => t['caseId'] == caseId && t['kind'] == 'sheet' && t['itemId'] == _id)
          .firstOrNull?['trashId'] as String?;
      if (trashId != null) {
        showUndoToast(context, l10nOf(context).shellRemovedNamed(_title.text), () {
          ParabolaBridge().restoreTrashItem(trashId);
          final restored = ParabolaBridge().getCase(caseId);
          if (restored != null) onCaseChanged(restored);
        });
      }
    }
    if (mounted) Navigator.pop(context);
  }

  void _sortBy(int col) => _edit(() {
        final asc = !(_sorted == col);
        _sorted = asc ? col : null;
        _rows.sort((a, b) {
          final x = sheetNumber(a[col]), y = sheetNumber(b[col]);
          final r = (x != null && y != null) ? x.compareTo(y) : a[col].compareTo(b[col]);
          return asc ? r : -r;
        });
      });
  int? _sorted;

  int? get _dateCol {
    final i = _cols.indexWhere((c) => kDateColumnNames.contains(c.trim().toLowerCase()));
    if (i < 0 || _rows.isEmpty) return null;
    return _rows.every((r) => r[i].trim().isEmpty || sheetDate(r[i]) != null) ? i : null;
  }

  Future<void> _loadSky() async {
    final dc = _dateCol;
    if (dc == null || !ParabolaBridge.isAvailable) return;
    final jds = [for (final r in _rows) if (sheetDate(r[dc]) != null) julianDay(sheetDate(r[dc])!)];
    if (jds.length < 2) return;
    try {
      final ev = await ParabolaBridge().getSkyEvents(
        jdStart: jds.reduce(math.min),
        jdEnd: jds.reduce(math.max),
        kinds: _skyKinds.toList(),
      );
      if (mounted) {
        setState(() {
          _skyEvents = ev;
          _skyError = null;
        });
      }
    } on StateError catch (e) {
      if (mounted) setState(() => _skyError = e.message);
    }
  }

  int _castPlace = 0;

  /// Opens the moment in a row (a candle, a trade, a feed item) as a chart.
  void _castRow(int r) {
    final date = _rows[r][_dateCol!].trim();
    final when = sheetDate(date)!;
    final (placeName, lat, lon, openUtc) = castPlace(_castPlace);
    // Date-only rows: the market's opening bell, or local mean noon for "your location".
    final hasTime = date.contains(RegExp(r'[T ]\d{1,2}:\d{2}'));
    final jd = julianDay(when) + (hasTime ? 0 : (openUtc ?? (12 - lon / 15)) / 24);
    final label = [
      for (var c = 0; c < _cols.length; c++)
        if (c != _dateCol && _rows[r][c].trim().isNotEmpty && c < 3) _rows[r][c].trim(),
    ].join(' · ');
    Navigator.pushNamed(context, '/chart_view', arguments: {
      'label': '${_title.text.trim()} · $date${label.isEmpty ? '' : ' · $label'}',
      'location': placeName,
      'chartData': {'jdUt': jd, 'lat': lat, 'lon': lon},
    });
  }

  String _stats(AppLocalizations l10n, int col) {
    final nums = _rows.map((r) => sheetNumber(r[col])).whereType<double>().toList();
    if (nums.isEmpty) return l10n.caseSheetFilled(_rows.where((r) => r[col].trim().isNotEmpty).length);
    final sum = nums.reduce((a, b) => a + b);
    String f(double v) => v == v.roundToDouble() ? v.toStringAsFixed(0) : v.toStringAsFixed(2);
    return l10n.caseSheetStats(f(sum), f(sum / nums.length), f(nums.reduce(math.min)), f(nums.reduce(math.max)));
  }

  @override
  Widget build(BuildContext context) {
    final numericCols = [
      for (var i = 0; i < _cols.length; i++)
        if (_rows.any((r) => sheetNumber(r[i]) != null)) i,
    ];
    final l10n = l10nOf(context);
    return PopScope(
      canPop: !_dirty,
      onPopInvokedWithResult: (didPop, _) async {
        if (didPop) return;
        final leave = await showDialog<bool>(
          context: context,
          builder: (ctx) => AlertDialog(
            title: Text(l10n.caseDocDiscardTitle),
            actions: [
              TextButton(onPressed: () => Navigator.pop(ctx, false), child: Text(l10n.caseDocKeepEditing)),
              TextButton(onPressed: () => Navigator.pop(ctx, true), child: Text(l10n.caseDocDiscard)),
            ],
          ),
        );
        if (leave == true && context.mounted) {
          setState(() => _dirty = false);
          Navigator.pop(context);
        }
      },
      child: Scaffold(
        appBar: AppBar(
          title: TextField(
            key: const Key('sheet_title'),
            controller: _title,
            onChanged: (_) => _dirty = true,
            decoration: const InputDecoration(border: InputBorder.none),
          ),
          actions: [
            if (_source != null)
              IconButton(
                key: const Key('sheet_refresh_source'),
                tooltip: l10n.caseSheetRefreshTooltip,
                icon: _refreshing
                    ? const SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2))
                    : const Icon(Icons.sync),
                onPressed: _refreshing ? null : _refresh,
              ),
            IconButton(
              key: const Key('sheet_copy_csv'),
              tooltip: l10n.caseSheetCopyCsvTooltip,
              icon: const Icon(Icons.copy_all),
              onPressed: () async {
                await Clipboard.setData(ClipboardData(text: sheetToCsv(_cols, _rows)));
                if (context.mounted) {
                  ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(l10n.caseSheetCopiedCsv)));
                }
              },
            ),
            IconButton(key: const Key('sheet_delete'), tooltip: l10n.caseSheetDeleteTooltip, icon: const Icon(Icons.delete_outline), onPressed: _delete),
            IconButton(key: const Key('sheet_save'), tooltip: l10n.actionSave, icon: const Icon(Icons.save), onPressed: _save),
          ],
        ),
        body: ListView(
          key: const Key('sheet_editor_list'),
          padding: const EdgeInsets.all(12),
          children: [
            if (_source != null)
              Padding(
                padding: const EdgeInsets.only(bottom: 8),
                child: SelectableText(
                  l10n.caseSheetConnectedTo('${Uri.tryParse('${_source!['url']}')?.host ?? _source!['url']}',
                          feedFormatLabel(l10n, '${_source!['format']}')) +
                      (_source!['lastFetchedUtc'] == null
                          ? ''
                          : l10n.caseSheetFetchedAt(
                              '${_source!['lastFetchedUtc']}'.split('.').first.replaceAll('T', ' '))),
                  key: const Key('sheet_source_label'),
                  style: TextStyle(color: AppTheme.textMuted, fontSize: 12),
                ),
              ),
            SingleChildScrollView(
              scrollDirection: Axis.horizontal,
              child: DataTable(
                key: const Key('sheet_table'),
                columnSpacing: 18,
                sortColumnIndex: _sorted,
                columns: [
                  for (var i = 0; i < _cols.length; i++)
                    DataColumn(
                      label: Text(_cols[i], key: Key('sheet_col_$i'), style: const TextStyle(fontWeight: FontWeight.w700)),
                      onSort: (c, _) => _sortBy(c),
                    ),
                  if (_dateCol != null)
                    DataColumn(
                      label: PopupMenuButton<int>(
                        key: const Key('sheet_cast_place'),
                        tooltip: l10n.caseSheetCastPlaceTooltip(castPlaceLabel(l10n, _castPlace)),
                        initialValue: _castPlace,
                        onSelected: (v) => setState(() => _castPlace = v),
                        itemBuilder: (_) => [
                          for (var i = 0; i < kCastPlaces.length; i++)
                            PopupMenuItem(value: i, child: Text(castPlaceLabel(l10n, i))),
                        ],
                        child: Row(mainAxisSize: MainAxisSize.min, children: [
                          Text(l10n.caseSheetChartColumn, style: const TextStyle(fontWeight: FontWeight.w700)),
                          const Icon(Icons.arrow_drop_down, size: 18),
                        ]),
                      ),
                    ),
                ],
                rows: [
                  for (var r = 0; r < _rows.length; r++)
                    DataRow(cells: [
                      for (var c = 0; c < _cols.length; c++)
                        DataCell(
                          KeyedSubtree(key: Key('sheet_cell_${r}_$c'), child: Text(_rows[r][c])),
                          showEditIcon: false,
                          onTap: () async {
                            final v = await _prompt(l10n.caseSheetCellPrompt(_cols[c], r + 1), _rows[r][c]);
                            if (v != null) _edit(() => _rows[r][c] = v);
                          },
                        ),
                      if (_dateCol != null)
                        DataCell(IconButton(
                          key: Key('sheet_cast_$r'),
                          tooltip: l10n.caseSheetCastTooltip(_rows[r][_dateCol!]),
                          icon: const Icon(Icons.radio_button_checked, size: 18),
                          onPressed: sheetDate(_rows[r][_dateCol!]) == null ? null : () => _castRow(r),
                        )),
                    ]),
                ],
              ),
            ),
            const SizedBox(height: 8),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                OutlinedButton.icon(
                  key: const Key('sheet_add_row'),
                  onPressed: () => _edit(() => _rows.add(List.filled(_cols.length, '', growable: true))),
                  icon: const Icon(Icons.add, size: 16),
                  label: Text(l10n.caseSheetAddRow),
                ),
                OutlinedButton.icon(
                  key: const Key('sheet_add_col'),
                  onPressed: () => _edit(() {
                    _cols.add(String.fromCharCode(65 + _cols.length % 26));
                    for (final r in _rows) {
                      r.add('');
                    }
                  }),
                  icon: const Icon(Icons.add, size: 16),
                  label: Text(l10n.caseSheetAddColumn),
                ),
                if (_rows.isNotEmpty)
                  OutlinedButton.icon(
                    key: const Key('sheet_remove_row'),
                    onPressed: () => _edit(() => _rows.removeLast()),
                    icon: const Icon(Icons.remove, size: 16),
                    label: Text(l10n.caseSheetRemoveLastRow),
                  ),
              ],
            ),
            const SizedBox(height: 16),
            Text(l10n.caseSheetColumnsHeading, style: TextStyle(color: AppTheme.text, fontWeight: FontWeight.w700)),
            for (var i = 0; i < _cols.length; i++)
              ListTile(
                dense: true,
                title: Text(_cols[i]),
                subtitle: Text(_stats(l10n, i), key: Key('sheet_stats_$i')),
                trailing: IconButton(
                  key: Key('sheet_rename_col_$i'),
                  tooltip: l10n.caseSheetRenameColumn,
                  icon: const Icon(Icons.edit, size: 18),
                  onPressed: () async {
                    final v = await _prompt(l10n.caseSheetRenameColumn, _cols[i]);
                    if (v != null) _edit(() => _cols[i] = v);
                  },
                ),
              ),
            if (numericCols.isNotEmpty) ...[
              const SizedBox(height: 12),
              Row(
                children: [
                  Text(l10n.caseSheetGraph, style: TextStyle(color: AppTheme.text, fontWeight: FontWeight.w700)),
                  const SizedBox(width: 12),
                  DropdownButton<int>(
                    key: const Key('sheet_graph_col'),
                    value: _graphCol != null && numericCols.contains(_graphCol) ? _graphCol : numericCols.first,
                    items: [for (final i in numericCols) DropdownMenuItem(value: i, child: Text(_cols[i]))],
                    onChanged: (v) => setState(() => _graphCol = v),
                  ),
                  const SizedBox(width: 12),
                  SegmentedButton<String>(
                    key: const Key('sheet_graph_mode'),
                    segments: [
                      ButtonSegment(value: 'bars', label: Text(l10n.caseSheetModeBars)),
                      ButtonSegment(value: 'line', label: Text(l10n.caseSheetModeLine)),
                      if (ohlcColumns(_cols) != null && _dateCol != null)
                        ButtonSegment(value: 'candles', label: Text(l10n.caseSheetModeCandles)),
                    ],
                    selected: {_mode == 'candles' && ohlcColumns(_cols) == null ? 'bars' : _mode},
                    onSelectionChanged: (s) => setState(() => _mode = s.first),
                  ),
                ],
              ),
              if (_dateCol != null)
                Wrap(
                  spacing: 6,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: [
                    FilterChip(
                      key: const Key('sheet_sky_toggle'),
                      label: Text(l10n.caseSheetSkyEvents),
                      selected: _showSky,
                      onSelected: (v) {
                        setState(() => _showSky = v);
                        if (v) _loadSky();
                      },
                    ),
                    if (_showSky)
                      for (final (k, label) in [
                        ('station', l10n.caseSheetSkyStations),
                        ('ingress', l10n.caseSheetSkyIngresses),
                        ('lunation', l10n.caseSheetSkyLunations),
                      ])
                        FilterChip(
                          key: Key('sheet_sky_$k'),
                          label: Text(label),
                          selected: _skyKinds.contains(k),
                          onSelected: (v) {
                            final next = {..._skyKinds};
                            v ? next.add(k) : next.remove(k);
                            setState(() => _skyKinds = next);
                            _loadSky();
                          },
                        ),
                  ],
                ),
              _graph(l10n, _graphCol != null && numericCols.contains(_graphCol) ? _graphCol! : numericCols.first),
              if (_showSky && _skyError != null)
                Text(_skyError!, style: TextStyle(color: AppTheme.error, fontSize: 12)),
              if (_showSky && _skyEvents.isNotEmpty) ...[
                const SizedBox(height: 8),
                Text(l10n.caseSheetSkyEventsInRange(_skyEvents.length),
                    style: TextStyle(color: AppTheme.text, fontWeight: FontWeight.w700)),
                for (final e in _skyEvents.take(200))
                  Text(
                    '${formatJdDate((e['jdUt'] as num).toDouble())}  ${localizeAstroPhrase(l10n, '${e['label']}')}',
                    style: TextStyle(color: AppTheme.textMuted, fontSize: 12),
                  ),
              ],
            ],
          ],
        ),
      ),
    );
  }

  Widget _graph(AppLocalizations l10n, int col) {
    final dc = _dateCol;
    final ohlc = _mode == 'candles' && dc != null ? ohlcColumns(_cols) : null;
    final points = <SheetGraphPoint>[];
    for (var i = 0; i < _rows.length; i++) {
      final r = _rows[i];
      final x = dc != null ? sheetDate(r[dc]) : null;
      if (ohlc != null) {
        final o = sheetNumber(r[ohlc.open]), h = sheetNumber(r[ohlc.high]);
        final l = sheetNumber(r[ohlc.low]), c = sheetNumber(r[ohlc.close]);
        if (x == null || o == null || h == null || l == null || c == null) continue;
        points.add(SheetGraphPoint(label: r[dc!], x: julianDay(x), value: c, open: o, high: h, low: l));
      } else {
        final v = sheetNumber(r[col]);
        if (v == null) continue;
        points.add(SheetGraphPoint(label: r.first, x: x == null ? null : julianDay(x), value: v));
      }
    }
    if (dc != null) points.sort((a, b) => (a.x ?? 0).compareTo(b.x ?? 0));
    final events = _showSky ? _skyEvents : const <Map<String, dynamic>>[];
    final what = ohlc != null
        ? l10n.caseSheetGraphCandles(_cols[ohlc.close])
        : (_mode == 'line' ? l10n.caseSheetGraphLine(_cols[col]) : l10n.caseSheetGraphBars(_cols[col]));
    final rising = ohlc == null ? 0 : points.where((p) => p.value >= p.open!).length;
    final described = ohlc != null
        ? l10n.caseSheetGraphCandleSummary(points.length, rising, points.first.label, '${points.first.value}',
            points.last.label, '${points.last.value}')
        : [for (final p in points.take(60)) '${p.label}: ${p.value}'].join('; ');
    return Semantics(
      label: '$what. $described${events.isEmpty ? '' : ' ${l10n.caseSheetGraphSkyMarked(events.length)}'}',
      excludeSemantics: true,
      child: SizedBox(
        key: const Key('sheet_graph'),
        height: 240,
        child: CustomPaint(
          painter: SheetGraphPainter(
            points: points,
            mode: ohlc != null ? 'candles' : _mode,
            events: [for (final e in events) ((e['jdUt'] as num).toDouble(), '${e['kind']}', '${e['label']}')],
            color: AppTheme.primary,
            axis: AppTheme.textMuted,
            up: AppTheme.success,
            down: AppTheme.error,
          ),
          size: Size.infinite,
        ),
      ),
    );
  }
}

class SheetGraphPoint {
  final String label;
  /// Julian day when the sheet has a date column; null plots rows evenly.
  final double? x;
  final double value;
  final double? open, high, low;
  const SheetGraphPoint({required this.label, this.x, required this.value, this.open, this.high, this.low});
}

class SheetGraphPainter extends CustomPainter {
  final List<SheetGraphPoint> points;
  final String mode;
  final List<(double, String, String)> events;
  final Color color, axis, up, down;
  SheetGraphPainter({
    required this.points,
    required this.mode,
    this.events = const [],
    required this.color,
    required this.axis,
    required this.up,
    required this.down,
  });

  @override
  void paint(Canvas canvas, Size size) {
    if (points.isEmpty) return;
    final candles = mode == 'candles';
    final lows = points.map((p) => candles ? p.low! : p.value);
    final highs = points.map((p) => candles ? p.high! : p.value);
    var lo = lows.reduce(math.min), hi = highs.reduce(math.max);
    if (!candles) {
      lo = math.min(0.0, lo);
      hi = math.max(0.0, hi);
    } else {
      final pad = (hi - lo) * 0.05;
      lo -= pad;
      hi += pad;
    }
    final span = (hi - lo).abs() < 1e-9 ? 1.0 : hi - lo;
    const bottomPad = 28.0, topPad = 16.0;
    final plotH = size.height - bottomPad - topPad;
    double y(double v) => topPad + plotH - (v - lo) / span * plotH;
    final timed = points.every((p) => p.x != null) && points.length > 1;
    final x0 = timed ? points.first.x! : 0.0, x1 = timed ? points.last.x! : 1.0;
    final slot = size.width / points.length;
    double xAt(int i) => timed ? 8 + (points[i].x! - x0) / (x1 - x0) * (size.width - 16) : slot * (i + 0.5);
    double xJd(double jd) => 8 + (jd - x0) / (x1 - x0) * (size.width - 16);
    final width = timed ? math.max(1.5, (size.width - 16) / points.length * 0.7) : slot * 0.7;

    final axisPaint = Paint()
      ..color = axis.withValues(alpha: 0.5)
      ..strokeWidth = 1;
    if (!candles) canvas.drawLine(Offset(0, y(0)), Offset(size.width, y(0)), axisPaint);

    // Sky events first, behind the data.
    if (timed) {
      for (final (jd, kind, _) in events) {
        if (jd < x0 || jd > x1) continue;
        final ex = xJd(jd);
        final c = switch (kind) { 'station' => down, 'lunation' => axis, _ => color };
        canvas.drawLine(Offset(ex, topPad), Offset(ex, topPad + plotH),
            Paint()..color = c.withValues(alpha: 0.45)..strokeWidth = 1);
        final tp = TextPainter(
          text: TextSpan(text: switch (kind) { 'station' => '℞', 'lunation' => '☽', _ => '→' },
              style: TextStyle(color: c, fontSize: 10)),
          textDirection: TextDirection.ltr,
        )..layout();
        tp.paint(canvas, Offset(ex - tp.width / 2, 0));
      }
    }

    final fill = Paint()..color = color.withValues(alpha: 0.85);
    final pen = Paint()
      ..color = color
      ..strokeWidth = 2
      ..style = PaintingStyle.stroke;
    final path = Path();
    for (var i = 0; i < points.length; i++) {
      final p = points[i];
      final cx = xAt(i);
      if (candles) {
        final rising = p.value >= p.open!;
        final paint = Paint()..color = rising ? up : down;
        canvas.drawLine(Offset(cx, y(p.high!)), Offset(cx, y(p.low!)), paint..strokeWidth = 1);
        final top = y(math.max(p.open!, p.value)), bot = y(math.min(p.open!, p.value));
        canvas.drawRect(Rect.fromLTRB(cx - width / 2, top, cx + width / 2, math.max(bot, top + 1)), paint);
      } else if (mode == 'line') {
        i == 0 ? path.moveTo(cx, y(p.value)) : path.lineTo(cx, y(p.value));
        if (points.length <= 120) canvas.drawCircle(Offset(cx, y(p.value)), 2.5, fill);
      } else {
        canvas.drawRect(Rect.fromLTRB(cx - width / 2, math.min(y(p.value), y(0)), cx + width / 2, math.max(y(p.value), y(0))), fill);
      }
    }
    if (mode == 'line') canvas.drawPath(path, pen);

    // Up to eight x-axis labels.
    final step = math.max(1, (points.length / 8).ceil());
    for (var i = 0; i < points.length; i += step) {
      final tp = TextPainter(
        text: TextSpan(text: points[i].label, style: TextStyle(color: axis, fontSize: 10)),
        textDirection: TextDirection.ltr,
        maxLines: 1,
        ellipsis: '…',
      )..layout(maxWidth: size.width / 8);
      tp.paint(canvas, Offset((xAt(i) - tp.width / 2).clamp(0, size.width - tp.width), size.height - bottomPad + 6));
    }
  }

  @override
  bool shouldRepaint(SheetGraphPainter old) =>
      old.points != points || old.mode != mode || old.events != events;
}

String describeFeedError(Object e, AppLocalizations l10n) => switch (e) {
      FormatException(:final message) => localizeFeedMessage(l10n, message),
      HttpException(:final message) => localizeFeedMessage(l10n, message),
      SocketException() => l10n.caseFeedErrorUnreachable,
      TimeoutException() => l10n.caseFeedErrorTimeout,
      _ => '$e',
    };

/// Where a sheet's rows can come from, with examples. Returns (title, source, table).
List<(String, String, String, String)> feedExamples(AppLocalizations l10n) => [
      (l10n.caseFeedExampleAlphaName,
          'https://www.alphavantage.co/query?function=TIME_SERIES_DAILY&symbol=IBM&apikey=demo&datatype=csv', 'csv',
          l10n.caseFeedExampleAlphaHelp),
      (l10n.caseFeedExampleRssName, 'https://www.nasa.gov/rss/dyn/breaking_news.rss', 'rss', l10n.caseFeedExampleRssHelp),
      (l10n.caseFeedExampleJsonName,
          'https://api.coingecko.com/api/v3/coins/bitcoin/market_chart?vs_currency=usd&days=90&interval=daily', 'json',
          l10n.caseFeedExampleJsonHelp),
    ];

class ConnectSourceDialog extends StatefulWidget {
  const ConnectSourceDialog({super.key});
  @override
  State<ConnectSourceDialog> createState() => _ConnectSourceDialogState();
}

class _ConnectSourceDialogState extends State<ConnectSourceDialog> {
  final _url = TextEditingController();
  final _title = TextEditingController();
  String _format = 'auto';
  bool _busy = false;
  String? _error;

  @override
  void dispose() {
    _url.dispose();
    _title.dispose();
    super.dispose();
  }

  Future<void> _go() async {
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final text = await fetchFeedText(_url.text);
      final format = _format == 'auto' ? detectFeedFormat(text) : _format;
      final table = parseFeed(text, format);
      if (!mounted) return;
      final host = Uri.parse(_url.text.trim()).host;
      Navigator.pop(context, (
        _title.text.trim().isEmpty ? host : _title.text.trim(),
        {'url': _url.text.trim(), 'format': format, 'lastFetchedUtc': DateTime.now().toUtc().toIso8601String()},
        table,
      ));
    } on Object catch (e) {
      if (mounted) setState(() => _error = describeFeedError(e, l10nOf(context)));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final l10n = l10nOf(context);
    return AlertDialog(
      title: Text(l10n.caseSheetConnectSource),
      content: SizedBox(
        width: 560,
        child: ListView(
          shrinkWrap: true,
          children: [
            SelectableText(
              l10n.caseSourceIntro,
              style: TextStyle(color: AppTheme.textMuted, fontSize: 12.5),
            ),
            const SizedBox(height: 12),
            TextField(
              key: const Key('source_url'),
              controller: _url,
              keyboardType: TextInputType.url,
              decoration: InputDecoration(labelText: l10n.caseSourceAddress),
              onSubmitted: (_) => _go(),
            ),
            const SizedBox(height: 8),
            Row(children: [
              Expanded(
                child: TextField(
                  key: const Key('source_title'),
                  controller: _title,
                  decoration: InputDecoration(labelText: l10n.caseSourceSheetName),
                ),
              ),
              const SizedBox(width: 12),
              DropdownButton<String>(
                key: const Key('source_format'),
                value: _format,
                items: [
                  DropdownMenuItem(value: 'auto', child: Text(l10n.caseSourceDetectFormat)),
                  for (final e in kFeedFormats.entries) DropdownMenuItem(value: e.key, child: Text(feedFormatLabel(l10n, e.key))),
                ],
                onChanged: (v) => setState(() => _format = v!),
              ),
            ]),
            if (_error != null)
              Padding(
                padding: const EdgeInsets.only(top: 8),
                child: Semantics(
                  liveRegion: true,
                  child: Text(l10n.caseSourceConnectFailed(_error!), style: TextStyle(color: AppTheme.error, fontSize: 12.5)),
                ),
              ),
            const SizedBox(height: 16),
            Semantics(header: true, child: Text(l10n.caseSourceExamples, style: TextStyle(color: AppTheme.text, fontWeight: FontWeight.w700))),
            for (final (name, url, format, help) in feedExamples(l10n))
              ListTile(
                contentPadding: EdgeInsets.zero,
                dense: true,
                title: Text(name),
                subtitle: SelectableText('$url\n$help', style: TextStyle(color: AppTheme.textMuted, fontSize: 11.5)),
                trailing: TextButton(
                  onPressed: () => setState(() {
                    _url.text = url;
                    _format = format;
                    if (_title.text.isEmpty) _title.text = name.split(' (').first;
                  }),
                  child: Text(l10n.caseSourceUse),
                ),
              ),
            const SizedBox(height: 8),
            SelectableText(
              l10n.caseSourceOwnData,
              style: TextStyle(color: AppTheme.textMuted, fontSize: 11.5),
            ),
          ],
        ),
      ),
      actions: [
        TextButton(onPressed: () => Navigator.pop(context), child: Text(l10n.actionCancel)),
        FilledButton(
          key: const Key('source_connect'),
          onPressed: _busy ? null : _go,
          child: _busy
              ? const SizedBox(width: 16, height: 16, child: CircularProgressIndicator(strokeWidth: 2))
              : Text(l10n.caseSourceConnect),
        ),
      ],
    );
  }
}
