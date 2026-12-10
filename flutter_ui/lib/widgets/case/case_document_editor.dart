import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import '../../services/export_file.dart';

import '../../ffi_bridge.dart';
import '../../l10n/astro_names.dart';
import '../../l10n/parabola_l10n.dart';
import '../../theme.dart';
import 'course_view.dart';
import 'document_presenter.dart';

/// Embeds a chart summary: `[[chart:<chart id>]]`.
final kChartEmbed = RegExp(r'^\[\[chart:([\w\-]+)\]\]$');

/// Embeds a case spreadsheet: `[[sheet:<sheet id>]]`.
final kSheetEmbed = RegExp(r'^\[\[sheet:([\w\-]+)\]\]$');

/// Links another case document, e.g. a course lesson: `[[doc:<note id>]]`.
final kDocEmbed = RegExp(r'^\[\[doc:([\w\-]+)\]\]$');

/// A case document: Markdown with live preview, and embeds that pull in the case's
/// own charts and spreadsheets so a write-up stays tied to the data it discusses.
/// Stored as a case note, so existing notes open here too.
class CaseDocumentEditor extends StatefulWidget {
  final String caseId;
  final Map<String, dynamic>? note;
  final List<Map<String, dynamic>> charts;
  final List<Map<String, dynamic>> sheets;

  /// The case's documents (notes), for lesson links and courses.
  final List<Map<String, dynamic>> notes;
  final ValueChanged<Map<String, dynamic>> onCaseChanged;

  const CaseDocumentEditor({
    super.key,
    required this.caseId,
    this.note,
    required this.charts,
    required this.sheets,
    this.notes = const [],
    required this.onCaseChanged,
  });

  @override
  State<CaseDocumentEditor> createState() => _CaseDocumentEditorState();
}

class _CaseDocumentEditorState extends State<CaseDocumentEditor> {
  late final TextEditingController _title =
      TextEditingController(text: '${widget.note?['title'] ?? ''}');
  late final TextEditingController _body =
      TextEditingController(text: '${widget.note?['content'] ?? ''}');
  late String? _id = widget.note?['id'] as String?;
  late bool _pinned = widget.note?['pinned'] == true;
  late final String? _linkedChartId = widget.note?['linkedChartId'] as String?;
  late List<Map<String, dynamic>> _notes = widget.notes;
  bool _dirty = false;
  bool _preview = false;

  List<Map<String, dynamic>> get _otherDocs => _notes.where((n) => n['id'] != null && n['id'] != _id).toList();

  String get _titleText => _title.text.trim().isEmpty ? l10nOf(context).caseDocUntitled : _title.text.trim();

  void _openDoc(String id) {
    final note = _notes.where((n) => '${n['id']}' == id).firstOrNull;
    if (note == null) return;
    Navigator.of(context).push(MaterialPageRoute<void>(
      builder: (_) => CaseDocumentEditor(
        caseId: widget.caseId,
        note: note,
        charts: widget.charts,
        sheets: widget.sheets,
        notes: _notes,
        onCaseChanged: (c) {
          if (mounted) setState(() => _notes = asMapList(c['notes']));
          widget.onCaseChanged(c);
        },
      ),
    ));
  }

  Future<void> _exportHtml() async {
    final html = exportDocumentHtml(
      title: _titleText,
      text: _body.text,
      docs: _notes,
      charts: widget.charts,
      chartFacts: _chartFacts,
      sheets: widget.sheets,
    );
    await Clipboard.setData(ClipboardData(text: html));
    final name = _title.text.trim().isEmpty ? 'document' : _title.text.trim();
    final path = await saveExportFile('$name.html', html).catchError((_) => null);
    if (mounted) {
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(
          content: Text(path == null
              ? l10nOf(context).caseDocHtmlCopied
              : l10nOf(context).caseDocHtmlCopiedSaved(path))));
    }
  }

  /// Sun / Moon / Ascendant per chart id, for chart embeds.
  Map<String, Map<String, String>> _chartFacts = const {};

  @override
  void initState() {
    super.initState();
    _body.addListener(() => setState(() => _dirty = true));
    _loadChartFacts();
  }

  Future<void> _loadChartFacts() async {
    if (!ParabolaBridge.isAvailable || widget.charts.isEmpty) return;
    const fields = ['date', 'place', 'Sun sign', 'Moon sign', 'Ascendant sign'];
    try {
      final r = await ParabolaBridge().buildCaseChartSheet(caseId: widget.caseId, fields: fields);
      final rows = (r['rows'] as List).cast<List>();
      if (!mounted) return;
      setState(() => _chartFacts = {
            for (var i = 0; i < rows.length && i < widget.charts.length; i++)
              '${widget.charts[i]['id']}': {
                for (var f = 0; f < fields.length; f++) fields[f]: '${rows[i][f]}',
              },
          });
    } on StateError {
      // Embeds fall back to the chart's label.
    }
  }

  @override
  void dispose() {
    _title.dispose();
    _body.dispose();
    super.dispose();
  }

  /// Wraps the selection in [before]/[after], or prefixes each selected line.
  void _wrap(String before, [String after = '']) {
    final v = _body.value;
    final sel = v.selection.isValid ? v.selection : TextSelection.collapsed(offset: v.text.length);
    final picked = sel.textInside(v.text);
    final text = v.text.replaceRange(sel.start, sel.end, '$before$picked$after');
    _body.value = TextEditingValue(
      text: text,
      selection: TextSelection.collapsed(offset: sel.start + before.length + picked.length + after.length),
    );
  }

  void _linePrefix(String prefix) {
    final v = _body.value;
    final sel = v.selection.isValid ? v.selection : TextSelection.collapsed(offset: v.text.length);
    final lineStart = v.text.lastIndexOf('\n', sel.start == 0 ? 0 : sel.start - 1) + 1;
    final text = v.text.replaceRange(lineStart, lineStart, prefix);
    _body.value = TextEditingValue(
      text: text,
      selection: TextSelection.collapsed(offset: sel.end + prefix.length),
    );
  }

  void _insertBlock(String block) {
    final v = _body.value;
    final at = v.selection.isValid ? v.selection.end : v.text.length;
    final pre = at == 0 || v.text[at - 1] == '\n' ? '' : '\n';
    final text = v.text.replaceRange(at, at, '$pre$block\n');
    _body.value = TextEditingValue(
      text: text,
      selection: TextSelection.collapsed(offset: at + pre.length + block.length + 1),
    );
  }

  Future<void> _pickEmbed(String kind, List<Map<String, dynamic>> items, String Function(Map) label) async {
    final id = await showDialog<String>(
      context: context,
      builder: (ctx) => SimpleDialog(
        title: Text(switch (kind) {
          'chart' => l10nOf(ctx).caseDocInsertChart,
          'sheet' => l10nOf(ctx).caseDocInsertSheet,
          _ => l10nOf(ctx).caseDocInsertDoc,
        }),
        children: [
          for (final it in items)
            SimpleDialogOption(
              key: Key('doc_embed_${kind}_${it['id']}'),
              onPressed: () => Navigator.pop(ctx, '${it['id']}'),
              child: Text(label(it)),
            ),
        ],
      ),
    );
    if (id != null) _insertBlock('[[$kind:$id]]');
  }

  Future<void> _save() async {
    final updated = ParabolaBridge().upsertCaseNote(
      caseId: widget.caseId,
      noteId: _id,
      title: _titleText,
      content: _body.text,
      linkedChartId: _linkedChartId,
      pinned: _pinned,
    );
    if (updated == null) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(l10nOf(context).caseDocSaveFailed)));
      }
      return;
    }
    widget.onCaseChanged(updated);
    final notes = asMapList(updated['notes']);
    _notes = notes;
    _id ??= notes
        .where((n) => n['title'] == _titleText)
        .map((n) => n['id'] as String?)
        .firstOrNull;
    setState(() => _dirty = false);
    if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(l10nOf(context).caseDocSaved)));
  }

  @override
  Widget build(BuildContext context) {
    final words = RegExp(r'\S+').allMatches(_body.text).length;
    final wide = MediaQuery.sizeOf(context).width >= 900;
    final l10n = l10nOf(context);
    final editor = TextField(
      key: const Key('doc_body'),
      controller: _body,
      maxLines: null,
      expands: true,
      textAlignVertical: TextAlignVertical.top,
      style: TextStyle(color: AppTheme.text, fontSize: 14, height: 1.5, fontFamily: 'monospace'),
      decoration: InputDecoration(
        hintText: l10n.caseDocBodyHint,
        border: InputBorder.none,
        contentPadding: const EdgeInsets.all(16),
      ),
    );
    final preview = SingleChildScrollView(
      key: const Key('doc_preview'),
      padding: const EdgeInsets.all(16),
      child: MarkdownDocumentView(
        text: _body.text,
        charts: widget.charts,
        chartFacts: _chartFacts,
        sheets: widget.sheets,
        docs: _notes,
        onOpenDoc: _openDoc,
      ),
    );
    final isCourse = courseLessonIds(_body.text).isNotEmpty;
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
            key: const Key('doc_title'),
            controller: _title,
            onChanged: (_) => setState(() => _dirty = true),
            decoration: InputDecoration(hintText: l10n.caseDocTitleHint, border: InputBorder.none),
          ),
          actions: [
            IconButton(
              tooltip: _pinned ? l10n.caseDocUnpinTooltip : l10n.caseDocPinTooltip,
              icon: Icon(_pinned ? Icons.push_pin : Icons.push_pin_outlined),
              onPressed: () => setState(() {
                _pinned = !_pinned;
                _dirty = true;
              }),
            ),
            if (!wide)
              IconButton(
                key: const Key('doc_toggle_preview'),
                tooltip: _preview ? l10n.actionEdit : l10n.caseDocPreviewTooltip,
                icon: Icon(_preview ? Icons.edit_note : Icons.visibility_outlined),
                onPressed: () => setState(() => _preview = !_preview),
              ),
            IconButton(
              key: const Key('doc_copy'),
              tooltip: l10n.caseDocCopyMarkdownTooltip,
              icon: const Icon(Icons.copy_all),
              onPressed: () async {
                await Clipboard.setData(ClipboardData(text: '# ${_title.text}\n\n${_body.text}'));
                if (context.mounted) {
                  ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(l10n.caseDocCopiedMarkdown)));
                }
              },
            ),
            IconButton(
              key: const Key('doc_present'),
              tooltip: l10n.caseDocPresentTooltip,
              icon: const Icon(Icons.slideshow),
              onPressed: () => DocumentPresenter.open(
                context,
                title: _titleText,
                text: _body.text,
                charts: widget.charts,
                chartFacts: _chartFacts,
                sheets: widget.sheets,
              ),
            ),
            if (isCourse)
              IconButton(
                key: const Key('doc_course'),
                tooltip: l10n.caseDocCourseTooltip,
                icon: const Icon(Icons.school_outlined),
                onPressed: () => Navigator.of(context).push(MaterialPageRoute<void>(
                  builder: (_) => CourseView(
                    courseKey: '${widget.caseId}:${_id ?? _titleText}',
                    title: _titleText,
                    text: _body.text,
                    docs: _notes,
                    charts: widget.charts,
                    chartFacts: _chartFacts,
                    sheets: widget.sheets,
                  ),
                )),
              ),
            IconButton(
              key: const Key('doc_export_html'),
              tooltip: l10n.caseDocExportHtmlTooltip,
              icon: const Icon(Icons.html),
              onPressed: _exportHtml,
            ),
            IconButton(key: const Key('doc_save'), tooltip: l10n.actionSave, icon: const Icon(Icons.save), onPressed: _save),
          ],
        ),
        body: Column(
          children: [
            Material(
              color: AppTheme.surface,
              child: SingleChildScrollView(
                scrollDirection: Axis.horizontal,
                padding: const EdgeInsets.symmetric(horizontal: 8),
                child: Row(
                  children: [
                    _tool(l10n.caseDocToolHeading, Icons.title, () => _linePrefix('## ')),
                    _tool(l10n.caseDocToolBold, Icons.format_bold, () => _wrap('**', '**')),
                    _tool(l10n.caseDocToolItalic, Icons.format_italic, () => _wrap('*', '*')),
                    _tool(l10n.caseDocToolBulleted, Icons.format_list_bulleted, () => _linePrefix('- ')),
                    _tool(l10n.caseDocToolNumbered, Icons.format_list_numbered, () => _linePrefix('1. ')),
                    _tool(l10n.caseDocToolQuote, Icons.format_quote, () => _linePrefix('> ')),
                    _tool(l10n.caseDocToolDivider, Icons.horizontal_rule, () => _insertBlock('---')),
                    const SizedBox(width: 8),
                    if (widget.charts.isNotEmpty)
                      TextButton.icon(
                        key: const Key('doc_insert_chart'),
                        onPressed: () => _pickEmbed('chart', widget.charts, (c) => '${c['label'] ?? l10n.caseDocChartButton}'),
                        icon: const Icon(Icons.blur_circular, size: 18),
                        label: Text(l10n.caseDocChartButton),
                      ),
                    if (widget.sheets.isNotEmpty)
                      TextButton.icon(
                        key: const Key('doc_insert_sheet'),
                        onPressed: () => _pickEmbed('sheet', widget.sheets, (s) => '${s['title'] ?? l10n.caseDocSheetButton}'),
                        icon: const Icon(Icons.grid_on, size: 18),
                        label: Text(l10n.caseDocSheetButton),
                      ),
                    if (_otherDocs.isNotEmpty)
                      TextButton.icon(
                        key: const Key('doc_insert_lesson'),
                        onPressed: () => _pickEmbed('doc', _otherDocs, (d) => '${d['title'] ?? l10n.caseDocUntitledShort}'),
                        icon: const Icon(Icons.school_outlined, size: 18),
                        label: Text(l10n.caseDocInsertLesson),
                      ),
                  ],
                ),
              ),
            ),
            Expanded(
              child: wide
                  ? Row(children: [
                      Expanded(child: editor),
                      VerticalDivider(width: 1, color: AppTheme.border),
                      Expanded(child: preview),
                    ])
                  : (_preview ? preview : editor),
            ),
            Container(
              width: double.infinity,
              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 6),
              color: AppTheme.surface,
              child: Text(
                _dirty ? l10n.caseDocWordCountUnsaved(l10n.caseDocWordCount(words)) : l10n.caseDocWordCount(words),
                key: const Key('doc_status'),
                style: TextStyle(color: AppTheme.textMuted, fontSize: 11.5),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _tool(String label, IconData icon, VoidCallback onTap) =>
      IconButton(tooltip: label, icon: Icon(icon, size: 20), onPressed: onTap);
}

/// Renders the Markdown subset documents use: headings, paragraphs with **bold**,
/// *italic* and `code`, bulleted / numbered lists, quotes, dividers, and chart /
/// sheet embeds.
class MarkdownDocumentView extends StatelessWidget {
  final String text;
  final List<Map<String, dynamic>> charts;
  final Map<String, Map<String, String>> chartFacts;
  final List<Map<String, dynamic>> sheets;

  /// Case documents, for `[[doc:id]]` lesson links; [onOpenDoc] opens one.
  final List<Map<String, dynamic>> docs;
  final ValueChanged<String>? onOpenDoc;

  const MarkdownDocumentView({
    super.key,
    required this.text,
    this.charts = const [],
    this.chartFacts = const {},
    this.sheets = const [],
    this.docs = const [],
    this.onOpenDoc,
  });

  @override
  Widget build(BuildContext context) {
    final base = TextStyle(color: AppTheme.text, fontSize: 14.5, height: 1.55);
    final l10n = l10nOf(context);
    final out = <Widget>[];
    for (final raw in text.split('\n')) {
      final line = raw.trimRight();
      Widget? w;
      final h = RegExp(r'^(#{1,3}) (.*)$').firstMatch(line);
      if (line.trim().isEmpty) {
        w = const SizedBox(height: 8);
      } else if (h != null) {
        final level = h[1]!.length;
        w = Semantics(
          header: true,
          child: Padding(
            padding: const EdgeInsets.only(top: 10, bottom: 4),
            child: Text.rich(_inline(h[2]!, base.copyWith(
              fontSize: [24.0, 19.0, 16.0][level - 1],
              fontWeight: FontWeight.w800,
            ))),
          ),
        );
      } else if (line == '---') {
        w = Divider(color: AppTheme.border, height: 24);
      } else if (kChartEmbed.hasMatch(line.trim())) {
        w = _chartCard(l10n, kChartEmbed.firstMatch(line.trim())![1]!);
      } else if (kSheetEmbed.hasMatch(line.trim())) {
        w = _sheetTable(l10n, kSheetEmbed.firstMatch(line.trim())![1]!);
      } else if (kDocEmbed.firstMatch(line.trim()) case final m?) {
        w = _docCard(l10n, m[1]!);
      } else if (line.startsWith('> ')) {
        w = Container(
          margin: const EdgeInsets.symmetric(vertical: 4),
          padding: const EdgeInsets.only(left: 12),
          decoration: BoxDecoration(border: Border(left: BorderSide(color: AppTheme.primary, width: 3))),
          child: Text.rich(_inline(line.substring(2), base.copyWith(fontStyle: FontStyle.italic))),
        );
      } else if (RegExp(r'^\s*([-*]|\d+\.) ').hasMatch(line)) {
        final m = RegExp(r'^(\s*)([-*]|\d+\.) (.*)$').firstMatch(line)!;
        final bullet = m[2] == '-' || m[2] == '*' ? '•' : m[2]!;
        w = Padding(
          padding: EdgeInsets.only(left: 8.0 + m[1]!.length * 8, top: 2, bottom: 2),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              SizedBox(width: 22, child: Text(bullet, style: base)),
              Expanded(child: Text.rich(_inline(m[3]!, base))),
            ],
          ),
        );
      } else {
        w = Padding(padding: const EdgeInsets.symmetric(vertical: 2), child: Text.rich(_inline(line, base)));
      }
      out.add(w);
    }
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: out);
  }

  static TextSpan _inline(String s, TextStyle base) {
    final spans = <TextSpan>[];
    final re = RegExp(r'\*\*(.+?)\*\*|\*(.+?)\*|`(.+?)`');
    var at = 0;
    for (final m in re.allMatches(s)) {
      if (m.start > at) spans.add(TextSpan(text: s.substring(at, m.start)));
      if (m[1] != null) {
        spans.add(TextSpan(text: m[1], style: const TextStyle(fontWeight: FontWeight.w800)));
      } else if (m[2] != null) {
        spans.add(TextSpan(text: m[2], style: const TextStyle(fontStyle: FontStyle.italic)));
      } else {
        spans.add(TextSpan(
          text: m[3],
          style: TextStyle(fontFamily: 'monospace', backgroundColor: AppTheme.surface),
        ));
      }
      at = m.end;
    }
    if (at < s.length) spans.add(TextSpan(text: s.substring(at)));
    return TextSpan(style: base, children: spans);
  }

  Widget _chartCard(AppLocalizations l10n, String id) {
    final c = charts.where((c) => '${c['id']}' == id).firstOrNull;
    final f = chartFacts[id] ?? const {};
    final label = '${c?['label'] ?? l10n.caseDocMissingChart(id)}';
    final facts = [
      if ((f['Sun sign'] ?? '').isNotEmpty) '☉ ${localizeAstroName(l10n, f['Sun sign']!)}',
      if ((f['Moon sign'] ?? '').isNotEmpty) '☽ ${localizeAstroName(l10n, f['Moon sign']!)}',
      if ((f['Ascendant sign'] ?? '').isNotEmpty) 'ASC ${localizeAstroName(l10n, f['Ascendant sign']!)}',
    ];
    final when = [f['date'], f['place']].where((v) => v != null && v.isNotEmpty).join(' · ');
    return Semantics(
      container: true,
      label: l10n.caseDocChartSemantics(label, when, facts.join(', ')),
      child: Card(
        key: Key('doc_chart_embed_$id'),
        margin: const EdgeInsets.symmetric(vertical: 6),
        child: ListTile(
          leading: Icon(Icons.blur_circular, color: AppTheme.primary),
          title: Text(label, style: TextStyle(color: AppTheme.text, fontWeight: FontWeight.w700)),
          subtitle: Text(
            [if (when.isNotEmpty) when, if (facts.isNotEmpty) facts.join('  ')].join('\n'),
            style: TextStyle(color: AppTheme.textMuted, fontSize: 12.5),
          ),
        ),
      ),
    );
  }

  Widget _docCard(AppLocalizations l10n, String id) {
    final d = docs.where((d) => '${d['id']}' == id).firstOrNull;
    final title = '${d?['title'] ?? l10n.caseCourseMissingDoc(id)}';
    return Card(
      key: Key('doc_lesson_embed_$id'),
      margin: const EdgeInsets.symmetric(vertical: 6),
      child: ListTile(
        leading: Icon(Icons.article_outlined, color: AppTheme.primary),
        title: Text(title, style: TextStyle(color: AppTheme.text, fontWeight: FontWeight.w700)),
        subtitle: Text(l10n.caseDocLesson, style: TextStyle(color: AppTheme.textMuted, fontSize: 12.5)),
        trailing: d == null || onOpenDoc == null ? null : Icon(Icons.open_in_new, color: AppTheme.textMuted),
        onTap: d == null || onOpenDoc == null ? null : () => onOpenDoc!(id),
      ),
    );
  }

  Widget _sheetTable(AppLocalizations l10n, String id) {
    final s = sheets.where((s) => '${s['id']}' == id).firstOrNull;
    if (s == null) {
      return Text(l10n.caseDocMissingSheet(id), style: TextStyle(color: AppTheme.textMuted));
    }
    final cols = [for (final c in (s['columns'] as List? ?? const [])) '$c'];
    final rows = (s['rows'] as List? ?? const []).take(25).toList();
    return Card(
      key: Key('doc_sheet_embed_$id'),
      margin: const EdgeInsets.symmetric(vertical: 6),
      child: Padding(
        padding: const EdgeInsets.all(8),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text('${s['title']}', style: TextStyle(color: AppTheme.text, fontWeight: FontWeight.w700)),
            SingleChildScrollView(
              scrollDirection: Axis.horizontal,
              child: DataTable(
                headingRowHeight: 32,
                dataRowMinHeight: 28,
                dataRowMaxHeight: 32,
                columns: [for (final c in cols) DataColumn(label: Text(c))],
                rows: [
                  for (final r in rows)
                    DataRow(cells: [
                      for (var i = 0; i < cols.length; i++)
                        DataCell(Text(i < (r as List).length ? '${r[i]}' : '')),
                    ]),
                ],
              ),
            ),
            if ((s['rows'] as List).length > 25)
              Text(l10n.caseDocMoreRows((s['rows'] as List).length - 25),
                  style: TextStyle(color: AppTheme.textMuted, fontSize: 11.5)),
          ],
        ),
      ),
    );
  }
}
