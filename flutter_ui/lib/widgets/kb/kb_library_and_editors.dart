part of '../knowledgebase_sheet.dart';

Future<Map<String, dynamic>?> showAddFactoidDialog(
  BuildContext context, {
  required String slug,
}) {
  return showDialog<Map<String, dynamic>>(
    context: context,
    builder: (_) => _AddFactoidDialog(slug: slug),
  );
}

class _AddFactoidDialog extends StatefulWidget {
  final String slug;
  const _AddFactoidDialog({required this.slug});

  @override
  State<_AddFactoidDialog> createState() => _AddFactoidDialogState();
}

class _AddFactoidDialogState extends State<_AddFactoidDialog> {
  String _selectedTradition = 'personal';
  final TextEditingController _customTradCtrl = TextEditingController();
  final TextEditingController _termCtrl = TextEditingController();
  final TextEditingController _textCtrl = TextEditingController();
  final TextEditingController _tagsCtrl = TextEditingController();

  @override
  void dispose() {
    _customTradCtrl.dispose();
    _termCtrl.dispose();
    _textCtrl.dispose();
    _tagsCtrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final lenses = resolveTraditionLensCatalog().map((l) => KbLocalizer.localizeLens(l, AppThemeController.instance.activeLanguageCode)).toList();
    return AlertDialog(
      key: const Key('kb_factoid_editor_dialog'),
      backgroundColor: AppTheme.surface,
      title: Text(
        l10nOf(context).toolKbAddFactoidTitle,
        style: TextStyle(color: AppTheme.text, fontSize: 16),
      ),
      content: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 440),
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(
                l10nOf(context).toolKbAddFactoidIntro,
                style: TextStyle(color: AppTheme.textMuted, fontSize: 11.5),
              ),
              const SizedBox(height: 8),
              Wrap(
                spacing: 6,
                runSpacing: 6,
                children: lenses.map((l) {
                  final id = (l['id'] as String?) ?? 'personal';
                  final label = (l['label'] as String?) ?? id;
                  return ChoiceChip(
                    key: Key('kb_factoid_trad_$id'),
                    label: Text(label, style: const TextStyle(fontSize: 11)),
                    visualDensity: AppDensity.compact,
                    selected: _selectedTradition == id &&
                        _customTradCtrl.text.trim().isEmpty,
                    onSelected: (_) => setState(() {
                      _selectedTradition = id;
                      _customTradCtrl.clear();
                    }),
                  );
                }).toList(),
              ),
              const SizedBox(height: 8),
              TextField(
                key: const Key('kb_factoid_custom_trad_field'),
                controller: _customTradCtrl,
                decoration: InputDecoration(
                  labelText: l10nOf(context).toolKbCustomTradLabel,
                  hintText: l10nOf(context).toolKbCustomTradHint,
                ),
                onChanged: (_) => setState(() {}),
              ),
              const SizedBox(height: 8),
              TextField(
                key: const Key('kb_factoid_term_field'),
                controller: _termCtrl,
                decoration: InputDecoration(
                  labelText: l10nOf(context).toolKbTermLabel,
                  hintText: l10nOf(context).toolKbTermHint,
                ),
              ),
              const SizedBox(height: 8),
              TextField(
                key: const Key('kb_factoid_text_field'),
                controller: _textCtrl,
                maxLines: 4,
                decoration: InputDecoration(
                  labelText: l10nOf(context).toolKbFactoidTextLabel,
                  hintText:
                            l10nOf(context).toolKbFactoidTextHint,
                ),
              ),
              const SizedBox(height: 8),
              TextField(
                key: const Key('kb_factoid_tags_field'),
                controller: _tagsCtrl,
                decoration: InputDecoration(
                  labelText: l10nOf(context).toolKbTagsLabel,
                  hintText: l10nOf(context).toolKbTagsHint,
                ),
              ),
            ],
          ),
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: Text(l10nOf(context).actionCancel),
        ),
        ElevatedButton(
          key: const Key('kb_factoid_save_btn'),
          onPressed: () {
            final body = _textCtrl.text.trim();
            if (body.isEmpty) return;
            final trad = _customTradCtrl.text.trim().isNotEmpty
                ? _customTradCtrl.text.trim().toLowerCase()
                : _selectedTradition;
            final tags = _tagsCtrl.text
                .split(',')
                .map((s) => s.trim())
                .where((s) => s.isNotEmpty)
                .toList();
            final res = saveAttachedKnowledgeFactoid(
              slug: widget.slug,
              factoid: {
                'tradition': trad,
                'term': _termCtrl.text.trim(),
                'text': body,
                'tags': tags,
              },
            );
            Navigator.pop(context, res);
          },
          child: Text(l10nOf(context).toolKbSaveFactoid),
        ),
      ],
    );
  }
}

Future<Map<String, dynamic>?> showKnowledgeEntryEditorSheet(
  BuildContext context, {
  Map<String, dynamic>? existingArticle,
}) {
  return showModalBottomSheet<Map<String, dynamic>>(
    context: context,
    isScrollControlled: true,
    backgroundColor: AppTheme.surface,
    shape: const RoundedRectangleBorder(
      borderRadius: BorderRadius.vertical(top: Radius.circular(22)),
    ),
    builder: (_) =>
        _KnowledgeEntryEditorSheet(existingArticle: existingArticle),
  );
}

class _KnowledgeEntryEditorSheet extends StatefulWidget {
  final Map<String, dynamic>? existingArticle;
  const _KnowledgeEntryEditorSheet({this.existingArticle});

  @override
  State<_KnowledgeEntryEditorSheet> createState() =>
      _KnowledgeEntryEditorSheetState();
}

class _KnowledgeEntryEditorSheetState
    extends State<_KnowledgeEntryEditorSheet> {
  late final TextEditingController _titleCtrl;
  late final TextEditingController _subtitleCtrl;
  late final TextEditingController _symbolCtrl;
  late final TextEditingController _bodyCtrl;
  late final TextEditingController _notesCtrl;
  late final TextEditingController _customTradCtrl;
  late final TextEditingController _tagsCtrl;

  late String _category;
  late final Set<String> _selectedTraditions;
  String? _errorMsg;

  static const _catChoices = [
    ('user_notes', 'My Notes'),
    ('traditions', 'Traditions & Terms'),
    ('signs', 'Zodiac Signs'),
    ('decans', 'Decans / Faces'),
    ('nakshatras', 'Nakshatras'),
    ('houses', 'Houses / Bhavas'),
    ('years_of_life', 'Years of Life'),
    ('astronomy', 'Astronomy'),
    ('bodies', 'Bodies'),
    ('transits', 'Transits'),
    ('aspects', 'Aspects'),
  ];

  @override
  void initState() {
    super.initState();
    final existing = widget.existingArticle;
    _titleCtrl = TextEditingController(text: (existing?['title'] as String?) ?? '');
    _subtitleCtrl =
        TextEditingController(text: (existing?['subtitle'] as String?) ?? '');
    _symbolCtrl =
        TextEditingController(text: (existing?['symbol'] as String?) ?? '✎');
    _bodyCtrl =
        TextEditingController(text: (existing?['astronomy'] as String?) ?? '');
    _notesCtrl = TextEditingController(
        text: (existing?['preparationNotes'] as String?) ?? '');
    _customTradCtrl = TextEditingController();
    final existingTags = ((existing?['userTags'] as List?) ??
            (existing?['keywords'] as List?) ??
            const [])
        .map((e) => e.toString())
        .join(', ');
    _tagsCtrl = TextEditingController(text: existingTags);
    _category = (existing?['category'] as String?) ?? 'user_notes';
    _selectedTraditions = <String>{
      ...((existing?['traditions'] as List?) ?? const ['personal'])
          .map((e) => e.toString().trim().toLowerCase())
          .where((e) => e.isNotEmpty),
    };
    if (_selectedTraditions.isEmpty) _selectedTraditions.add('personal');
  }

  @override
  void dispose() {
    _titleCtrl.dispose();
    _subtitleCtrl.dispose();
    _symbolCtrl.dispose();
    _bodyCtrl.dispose();
    _notesCtrl.dispose();
    _customTradCtrl.dispose();
    _tagsCtrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final isEditing = widget.existingArticle != null;
    final lensCatalog = resolveTraditionLensCatalog(
      extraCustomIds: _selectedTraditions.toList(),
    );

    return Padding(
      padding: EdgeInsets.only(
        bottom: MediaQuery.viewInsetsOf(context).bottom,
      ),
      child: DraggableScrollableSheet(
        key: const Key('kb_editor_sheet'),
        expand: false,
        initialChildSize: 0.86,
        minChildSize: 0.5,
        maxChildSize: 0.96,
        builder: (_, scrollCtrl) => SingleChildScrollView(
          controller: scrollCtrl,
          padding: const EdgeInsets.fromLTRB(18, 12, 18, 28),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
            Center(
              child: Container(
                width: 38,
                height: 4,
                decoration: BoxDecoration(
                  color: AppTheme.border,
                  borderRadius: BorderRadius.circular(2),
                ),
              ),
            ),
            const SizedBox(height: 12),
            Text(
              isEditing
                  ? l10nOf(context).toolKbEditEntryTitle
                  : l10nOf(context).toolKbContributeTitle,
              style: TextStyle(
                color: AppTheme.text,
                fontSize: 17,
                fontWeight: FontWeight.w800,
              ),
            ),
            const SizedBox(height: 3),
            Text(
              l10nOf(context).toolKbStoredInVault,
              style: TextStyle(color: AppTheme.textMuted, fontSize: 11.5),
            ),
            const SizedBox(height: 12),
            Row(
              children: [
                SizedBox(
                  width: 68,
                  child: TextField(
                    key: const Key('kb_editor_symbol_field'),
                    controller: _symbolCtrl,
                    textAlign: TextAlign.center,
                    style: const TextStyle(
                        fontFamily: 'AstroSymbols', fontSize: 18),
                    decoration: InputDecoration(labelText: l10nOf(context).toolKbSymbolLabel),
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: TextField(
                    key: const Key('kb_editor_title_field'),
                    controller: _titleCtrl,
                    decoration: InputDecoration(
                      labelText: l10nOf(context).toolKbCustomTitleLabel,
                      hintText: l10nOf(context).toolKbCustomTitleHint,
                    ),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 10),
            TextField(
              key: const Key('kb_editor_subtitle_field'),
              controller: _subtitleCtrl,
              decoration: InputDecoration(
                labelText: l10nOf(context).toolKbSubtitleLabel,
                hintText: l10nOf(context).toolKbSubtitleHint,
              ),
            ),
            const SizedBox(height: 10),
            Text(
              l10nOf(context).toolKbCategoryHeading,
              style: TextStyle(
                color: AppTheme.textMuted,
                fontSize: 10.5,
                fontWeight: FontWeight.w800,
                letterSpacing: 0.9,
              ),
            ),
            const SizedBox(height: 6),
            Wrap(
              spacing: 6,
              runSpacing: 6,
              children: _catChoices
                  .map(
                    (c) => ChoiceChip(
                      key: Key('kb_editor_cat_${c.$1}'),
                      label: Text(KbLocalizer.localizeCategory(c.$1, c.$2, AppThemeController.instance.activeLanguageCode), style: const TextStyle(fontSize: 11)),
                      visualDensity: AppDensity.compact,
                      selected: _category == c.$1,
                      onSelected: (_) => setState(() => _category = c.$1),
                    ),
                  )
                  .toList(),
            ),
            const SizedBox(height: 12),
            Text(
              l10nOf(context).toolKbLensesHeading,
              style: TextStyle(
                color: AppTheme.secondary,
                fontSize: 10.5,
                fontWeight: FontWeight.w800,
                letterSpacing: 0.9,
              ),
            ),
            const SizedBox(height: 6),
            Wrap(
              spacing: 6,
              runSpacing: 6,
              children: lensCatalog.map((l) {
                final id = (l['id'] as String?) ?? 'personal';
                final label = (l['label'] as String?) ?? id;
                final sym = (l['symbol'] as String?) ?? '◈';
                return FilterChip(
                  key: Key('kb_editor_trad_$id'),
                  avatar: Text(sym, style: const TextStyle(fontSize: 11)),
                  label: Text(label, style: const TextStyle(fontSize: 11)),
                  visualDensity: AppDensity.compact,
                  selected: _selectedTraditions.contains(id),
                  onSelected: (sel) => setState(() {
                    if (sel) {
                      _selectedTraditions.add(id);
                    } else if (_selectedTraditions.length > 1) {
                      _selectedTraditions.remove(id);
                    }
                  }),
                );
              }).toList(),
            ),
            const SizedBox(height: 8),
            TextField(
              key: const Key('kb_editor_custom_tradition_field'),
              controller: _customTradCtrl,
              decoration: InputDecoration(
                labelText: l10nOf(context).toolKbCustomTradsLabel,
                hintText: l10nOf(context).toolKbCustomTradsHint,
              ),
            ),
            const SizedBox(height: 10),
            TextField(
              key: const Key('kb_editor_tags_field'),
              controller: _tagsCtrl,
              decoration: InputDecoration(
                labelText: l10nOf(context).toolKbKeywordsLabel,
                hintText: l10nOf(context).toolKbKeywordsHint,
              ),
            ),
            const SizedBox(height: 10),
            TextField(
              key: const Key('kb_editor_body_field'),
              controller: _bodyCtrl,
              maxLines: 5,
              decoration: InputDecoration(
                labelText: l10nOf(context).toolKbArticleBodyLabel,
                hintText:
                    l10nOf(context).toolKbArticleBodyHint,
              ),
            ),
            const SizedBox(height: 10),
            TextField(
              key: const Key('kb_editor_notes_field'),
              controller: _notesCtrl,
              maxLines: 2,
              decoration: InputDecoration(
                labelText: l10nOf(context).toolKbStudyNotesLabel,
              ),
            ),
            if (_errorMsg != null) ...[
              const SizedBox(height: 8),
              Text(_errorMsg!,
                  style: TextStyle(color: AppTheme.error, fontSize: 12)),
            ],
            const SizedBox(height: 16),
            Row(
              children: [
                Expanded(
                  child: OutlinedButton(
                    onPressed: () => Navigator.pop(context),
                    child: Text(l10nOf(context).actionCancel),
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  flex: 2,
                  child: ElevatedButton.icon(
                    key: const Key('kb_editor_save_btn'),
                    onPressed: () {
                      final title = _titleCtrl.text.trim();
                      final body = _bodyCtrl.text.trim();
                      if (title.isEmpty || body.isEmpty) {
                        setState(() =>
                            _errorMsg = l10nOf(context).toolKbTitleBodyRequired);
                        return;
                      }
                      final customTrads = _customTradCtrl.text
                          .split(',')
                          .map((s) => s.trim().toLowerCase())
                          .where((s) => s.isNotEmpty);
                      final allTrads = <String>{
                        ..._selectedTraditions,
                        ...customTrads,
                      }.toList();
                      final tags = _tagsCtrl.text
                          .split(',')
                          .map((s) => s.trim())
                          .where((s) => s.isNotEmpty)
                          .toList();
                      final result = saveUserKnowledgeArticle({
                        if (widget.existingArticle != null)
                          'slug': widget.existingArticle!['slug'],
                        'title': title,
                        'subtitle': _subtitleCtrl.text.trim(),
                        'symbol': _symbolCtrl.text.trim().isEmpty
                            ? '✎'
                            : _symbolCtrl.text.trim(),
                        'category': _category,
                        'body': body,
                        'notes': _notesCtrl.text.trim(),
                        'traditions': allTrads,
                        'tags': tags,
                      });
                      Navigator.pop(context, result);
                    },
                    icon: const Icon(PIcons.check_rounded, size: 18),
                    label: Text(
                        isEditing ? l10nOf(context).toolKbUpdateEntry : l10nOf(context).toolKbSaveContribution),
                  ),
                ),
              ],
            ),
          ],
          ),
        ),
      ),
    );
  }
}


/// Stages a bundled EPUB/PDF/HTML edition and opens it via the system's
/// configured ebook reader, Google Drive / PDF viewer, or web browser.
Future<({bool opened, String usedFormat, String? path, String message})>
    openLibraryBookInSystemViewer(
  Map<String, dynamic> book, {
  String preferredFormat = 'auto',
  AppLocalizations? l10n,
}) async {
  final l = l10n ?? lookupAppLocalizations(const Locale('en'));
  final id = ((book['id'] as String?) ?? 'book').trim();
  final title = ((book['title'] as String?) ?? 'Classical Source').trim();
  final author = ((book['author'] as String?) ?? '').trim();
  final srcUrl = ((book['sourceUrl'] as String?) ?? '').trim();
  final assetFile = ((book['assetFile'] as String?) ?? '').trim();
  final bundled = book['bundledLocally'] == true && assetFile.isNotEmpty;

  if (!bundled) {
    if (srcUrl.isEmpty) {
      return (
        opened: false,
        usedFormat: 'url',
        path: null,
        message: l.toolLibNoArchiveUrl(title),
      );
    }
    final ok = await ParabolaPlatformService.instance.openExternalUrl(srcUrl);
    return (
      opened: ok,
      usedFormat: 'url',
      path: srcUrl,
      message: ok
          ? l.toolLibOpenedArchiveRef(title)
          : l.toolLibBrowserFailed(srcUrl),
    );
  }

  final normPref = preferredFormat.trim().toLowerCase();
  final List<String> formatOrder;
  if (normPref == 'epub' || normPref == 'pdf' || normPref == 'html') {
    formatOrder = [normPref];
  } else if (Platform.isAndroid || Platform.isIOS) {
    formatOrder = const ['epub', 'pdf', 'html'];
  } else {
    final hasEpub =
        await ParabolaPlatformService.instance.hasConfiguredEpubReader();
    formatOrder = hasEpub
        ? const ['epub', 'html', 'pdf']
        : const ['html', 'pdf'];
  }

  final libDir = Directory(
    '${Directory.systemTemp.path}${Platform.pathSeparator}parabola_library',
  );
  libDir.createSync(recursive: true);

  final cacheDir = Directory(
    '${libDir.path}${Platform.pathSeparator}cache',
  );
  cacheDir.createSync(recursive: true);
  final cachedEpubFile =
      File('${cacheDir.path}${Platform.pathSeparator}$assetFile');

  Future<bool> ensureCachedEpub() async {
    if (cachedEpubFile.existsSync()) return true;
    try {
      final bd = await rootBundle.load('assets/ebooks/$assetFile');
      cachedEpubFile.writeAsBytesSync(
        bd.buffer.asUint8List(bd.offsetInBytes, bd.lengthInBytes),
        flush: true,
      );
      return true;
    } catch (_) {
      return false;
    }
  }

  String? lastStagedPath;
  for (final fmt in formatOrder) {
    final ext = fmt == 'html' ? 'html' : fmt;
    final mime = switch (fmt) {
      'epub' => 'application/epub+zip',
      'pdf' => 'application/pdf',
      'html' => 'text/html',
      _ => 'application/octet-stream',
    };
    final targetPath = '${libDir.path}${Platform.pathSeparator}$id.$ext';
    String? stagedPath;

    if (ParabolaBridge.isAvailable) {
      try {
        final exp = ParabolaBridge().exportLibraryBook(
          bookId: id,
          format: fmt,
          outPath: targetPath,
        );
        stagedPath = (exp?['path'] as String?) ?? targetPath;
      } catch (_) {}

      if (stagedPath == null || !File(stagedPath).existsSync()) {
        if (await ensureCachedEpub()) {
          try {
            final exp = ParabolaBridge().exportLibraryBook(
              bookId: id,
              format: fmt,
              outPath: targetPath,
            );
            stagedPath = (exp?['path'] as String?) ?? targetPath;
          } catch (_) {}
        }
      }
    }

    if (stagedPath == null || !File(stagedPath).existsSync()) {
      await ensureCachedEpub();
      stagedPath = _fallbackStageLibraryBookSync(
        book: book,
        format: fmt,
        cachedEpub: cachedEpubFile,
        targetPath: targetPath,
      );
    }

    if (stagedPath == null || !File(stagedPath).existsSync()) {
      continue;
    }
    lastStagedPath = stagedPath;
    final opened = await ParabolaPlatformService.instance
        .openFile(stagedPath, mimeType: mime);
    if (opened) {
      final viewerLabel = switch (fmt) {
        'epub' => l.toolLibViewerEpub,
        'pdf' => l.toolLibViewerPdf,
        'html' => l.toolLibViewerBrowser,
        _ => fmt.toUpperCase(),
      };
      return (
        opened: true,
        usedFormat: fmt,
        path: stagedPath,
        message: l.toolLibOpenedIn(title, author, viewerLabel),
      );
    }
  }

  if (srcUrl.isNotEmpty) {
    final ok = await ParabolaPlatformService.instance.openExternalUrl(srcUrl);
    if (ok) {
      return (
        opened: true,
        usedFormat: 'url',
        path: srcUrl,
        message: l.toolLibOpenedIaRecord(title),
      );
    }
  }

  return (
    opened: false,
    usedFormat: formatOrder.first,
    path: lastStagedPath,
    message:
        l.toolLibNoViewer(title, lastStagedPath ?? targetBookLabel(title)),
  );
}

String targetBookLabel(String t) => t;

String? _fallbackStageLibraryBookSync({
  required Map<String, dynamic> book,
  required String format,
  required File cachedEpub,
  required String targetPath,
}) {
  final outFile = File(targetPath);
  if (format == 'epub' && cachedEpub.existsSync()) {
    cachedEpub.copySync(outFile.path);
    return outFile.path;
  }
  final esc = const HtmlEscape();
  final title = (book['title'] as String?) ?? 'Public-Domain Text';
  final author = (book['author'] as String?) ?? '';
  final year = (book['originalYear'] as String?) ?? '';
  final license = (book['license'] as String?) ?? '';
  final edition = (book['editionNote'] as String?) ?? '';
  final summary = (book['summary'] as String?) ?? '';
  final srcUrl = (book['sourceUrl'] as String?) ?? '';

  if (format == 'html') {
    final doc = '''<!DOCTYPE html>
<html lang="en">
<head>
<meta charset="UTF-8"/>
<meta name="viewport" content="width=device-width, initial-scale=1.0"/>
<title>${esc.convert(title)}</title>
<style>
  body { font-family: Georgia, serif; max-width: 68ch; margin: 2rem auto; padding: 0 1.2rem; background: #f4ecd8; color: #3b2f21; line-height: 1.65; }
  h1 { margin-bottom: .35rem; }
  .meta { background: #eadec3; padding: 1rem 1.2rem; border-radius: 10px; margin: 1rem 0 1.6rem; font-family: system-ui, sans-serif; font-size: .92rem; }
</style>
</head>
<body>
  <h1>${esc.convert(title)}</h1>
  <div class="meta">
    <div><strong>Author:</strong> ${esc.convert(author)} (${esc.convert(year)})</div>
    <div><strong>License:</strong> ${esc.convert(license)}</div>
    <div><strong>Edition:</strong> ${esc.convert(edition)}</div>
    <div><strong>Archive:</strong> <a href="${esc.convert(srcUrl)}">${esc.convert(srcUrl)}</a></div>
  </div>
  <p>${esc.convert(summary)}</p>
</body>
</html>
''';
    outFile.writeAsStringSync(doc, flush: true);
    return outFile.path;
  }

  if (format == 'pdf') {
    String cleanAscii(String s) => s
        .replaceAll(RegExp(r'[^\x20-\x7e]'), ' ')
        .replaceAll('\\', '\\\\')
        .replaceAll('(', '\\(')
        .replaceAll(')', '\\)');
    final stream = StringBuffer()
      ..writeln('BT /F1 16 Tf 54 720 Td (${cleanAscii(title)}) Tj ET')
      ..writeln('BT /F1 11 Tf 54 694 Td (${cleanAscii("$author ($year)")}) Tj ET')
      ..writeln('BT /F1 10 Tf 54 672 Td (${cleanAscii(license)}) Tj ET')
      ..writeln('BT /F1 10 Tf 54 652 Td (${cleanAscii(summary)}) Tj ET');
    final streamStr = stream.toString();
    final objs = <String>[
      '1 0 obj\n<< /Type /Catalog /Pages 2 0 R >>\nendobj\n',
      '2 0 obj\n<< /Type /Pages /Count 1 /Kids [4 0 R] >>\nendobj\n',
      '3 0 obj\n<< /Type /Font /Subtype /Type1 /BaseFont /Times-Roman >>\nendobj\n',
      '4 0 obj\n<< /Type /Page /Parent 2 0 R /MediaBox [0 0 612 792] /Resources << /Font << /F1 3 0 R >> >> /Contents 5 0 R >>\nendobj\n',
      '5 0 obj\n<< /Length ${streamStr.length} >>\nstream\n$streamStr\nendstream\nendobj\n',
    ];
    final buf = StringBuffer('%PDF-1.4\n');
    final offsets = <int>[0];
    for (final o in objs) {
      offsets.add(buf.length);
      buf.write(o);
    }
    final xrefStart = buf.length;
    buf.writeln('xref\n0 ${objs.length + 1}');
    buf.writeln('0000000000 65535 f ');
    for (final off in offsets.skip(1)) {
      buf.writeln('${off.toString().padLeft(10, '0')} 00000 n ');
    }
    buf.write(
        'trailer\n<< /Size ${objs.length + 1} /Root 1 0 R >>\nstartxref\n$xrefStart\n%%EOF\n');
    outFile.writeAsStringSync(buf.toString(), flush: true);
    return outFile.path;
  }

  return null;
}

/// Offline Public-Domain Classical, Jyotish & Sidereal Library launching in
/// the host system's configured ebook, PDF/Drive, or web browser viewer.
class PublicDomainLibraryView extends StatefulWidget {
  const PublicDomainLibraryView({super.key});

  @override
  State<PublicDomainLibraryView> createState() =>
      _PublicDomainLibraryViewState();
}

class _PublicDomainLibraryViewState extends State<PublicDomainLibraryView> {
  String _traditionFilter = 'all';
  String _preferredFormat = 'auto';
  String? _openingBookId;

  static const _filterTabs = [
    ('all', 'All'),
    ('jyotish_sidereal', 'Jyotish & Sidereal'),
    ('hellenistic', 'Hellenistic'),
    ('medieval_renaissance', 'Medieval & Ren.'),
    ('astronomy', 'Astronomy'),
  ];

  static const _formatChoices = [
    ('auto', 'Auto'),
    ('epub', 'EPUB'),
    ('pdf', 'PDF / Drive'),
    ('html', 'Browser HTML'),
  ];

  Future<void> _openBook(
    Map<String, dynamic> book, {
    String? forceFormat,
  }) async {
    final id = (book['id'] as String?) ?? '';
    setState(() => _openingBookId = id);
    final res = await openLibraryBookInSystemViewer(
      book,
      preferredFormat: forceFormat ?? _preferredFormat,
      l10n: l10nOf(context),
    );
    if (!mounted) return;
    setState(() => _openingBookId = null);
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(res.message),
        duration: const Duration(seconds: 3),
      ),
    );
  }

  Future<void> _shareEpub(Map<String, dynamic> book) async {
    final id = ((book['id'] as String?) ?? 'book').trim();
    final title = ((book['title'] as String?) ?? 'Book').trim();
    final assetFile = ((book['assetFile'] as String?) ?? '').trim();
    if (assetFile.isEmpty) return;

    final libDir = Directory(
      '${Directory.systemTemp.path}${Platform.pathSeparator}parabola_library',
    );
    libDir.createSync(recursive: true);
    final cacheDir = Directory('${libDir.path}${Platform.pathSeparator}cache');
    cacheDir.createSync(recursive: true);
    final cached = File('${cacheDir.path}${Platform.pathSeparator}$assetFile');
    final target = '${libDir.path}${Platform.pathSeparator}$id.epub';
    if (ParabolaBridge.isAvailable) {
      try {
        ParabolaBridge()
            .exportLibraryBook(bookId: id, format: 'epub', outPath: target);
      } catch (_) {}
    }
    if (!File(target).existsSync()) {
      if (!cached.existsSync()) {
        try {
          final bd = await rootBundle.load('assets/ebooks/$assetFile');
          cached.writeAsBytesSync(
            bd.buffer.asUint8List(bd.offsetInBytes, bd.lengthInBytes),
            flush: true,
          );
        } catch (_) {}
      }
      if (cached.existsSync()) {
        cached.copySync(target);
      }
    }
    if (!mounted) return;
    await ParabolaPlatformService.instance.shareFile(
      target,
      mimeType: 'application/epub+zip',
      title: title,
      text: '$title (${book['author'] ?? ''})',
    );
  }

  String _traditionLabel(String key) {
    final l10n = l10nOf(context);
    return switch (key) {
      'jyotish_sidereal' => l10n.toolLibJyotishSidereal,
      'hellenistic' => l10n.toolLibHellenistic,
      'medieval_renaissance' => l10n.toolLibMedievalRen,
      'astronomy' => l10n.toolLibAstronomy,
      'modern' => l10n.toolLibEarlyModern,
      'all' => l10n.obsFilterAll,
      _ => l10n.toolLibClassical,
    };
  }

  @override
  Widget build(BuildContext context) {
    final allBooks = resolveLibraryBooks();
    final filteredBooks = _traditionFilter == 'all'
        ? allBooks
        : allBooks.where((b) {
            final t = (b['tradition'] as String?) ?? '';
            final list = ((b['traditions'] as List?) ?? const [])
                .map((e) => e.toString().toLowerCase())
                .toList();
            if (_traditionFilter == 'jyotish_sidereal') {
              return t == 'jyotish_sidereal' || list.contains('vedic');
            }
            if (_traditionFilter == 'medieval_renaissance') {
              return t == 'medieval_renaissance' || list.contains('medieval');
            }
            return t == _traditionFilter || list.contains(_traditionFilter);
          }).toList();

    return ListView.builder(
      key: const Key('public_domain_library_list'),
      padding: const EdgeInsets.fromLTRB(16, 12, 16, 28),
      itemCount: filteredBooks.length + 1,
      itemBuilder: (ctx, idx) {
        if (idx == 0) {
          return Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Container(
                margin: const EdgeInsets.only(bottom: 10),
                padding: const EdgeInsets.all(12),
                decoration: BoxDecoration(
                  color: AppTheme.surfaceHighlight,
                  borderRadius: BorderRadius.circular(14),
                  border: Border.all(color: AppTheme.border),
                ),
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Icon(PIcons.menu_book_rounded,
                        color: AppTheme.gold, size: 20),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            l10nOf(context).toolLibTitle,
                            style: TextStyle(
                              color: AppTheme.text,
                              fontSize: 13,
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                          const SizedBox(height: 3),
                          Text(
                            l10nOf(context).toolLibIntro(allBooks.where((b) => b['bundledLocally'] == true).length),
                            style: TextStyle(
                              color: AppTheme.textMuted,
                              fontSize: 11.5,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
              SingleChildScrollView(
                scrollDirection: Axis.horizontal,
                child: Row(
                  children: [
                    for (final tab in _filterTabs)
                      Padding(
                        padding: const EdgeInsets.only(right: 6),
                        child: ChoiceChip(
                          key: Key('lib_filter_${tab.$1}'),
                          label: Text(_traditionLabel(tab.$1),
                              style: const TextStyle(fontSize: 11.5)),
                          visualDensity: AppDensity.compact,
                          selected: _traditionFilter == tab.$1,
                          onSelected: (_) =>
                              setState(() => _traditionFilter = tab.$1),
                        ),
                      ),
                  ],
                ),
              ),
              const SizedBox(height: 6),
              SingleChildScrollView(
                scrollDirection: Axis.horizontal,
                child: Row(
                  children: [
                    Text(
                      l10nOf(context).toolLibViewerHeading,
                      style: TextStyle(
                        color: AppTheme.textMuted,
                        fontSize: 10.5,
                        fontWeight: FontWeight.w800,
                        letterSpacing: 0.7,
                      ),
                    ),
                    const SizedBox(width: 8),
                    for (final fmt in _formatChoices)
                      Padding(
                        padding: const EdgeInsets.only(right: 6),
                        child: ChoiceChip(
                          key: Key('lib_fmt_${fmt.$1}'),
                          label: Text(fmt.$1 == 'auto' ? l10nOf(context).toolLibFormatAuto : fmt.$1 == 'html' ? l10nOf(context).toolLibFormatBrowserHtml : fmt.$2,
                              style: const TextStyle(fontSize: 11)),
                          visualDensity: AppDensity.compact,
                          selected: _preferredFormat == fmt.$1,
                          onSelected: (_) =>
                              setState(() => _preferredFormat = fmt.$1),
                        ),
                      ),
                  ],
                ),
              ),
              const SizedBox(height: 10),
            ],
          );
        }

        final b = filteredBooks[idx - 1];
        final bid = (b['id'] as String?) ?? '';
        final bundled = b['bundledLocally'] == true;
        final srcUrl = (b['sourceUrl'] as String?) ?? '';
        final tradKey = (b['tradition'] as String?) ?? '';
        final isOpening = _openingBookId == bid;

        return Card(
          margin: const EdgeInsets.only(bottom: 10),
          child: Padding(
            padding: const EdgeInsets.all(14),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Expanded(
                      child: Text(
                        (b['title'] as String?) ?? '',
                        style: TextStyle(
                          color: AppTheme.text,
                          fontSize: 14,
                          fontWeight: FontWeight.w800,
                        ),
                      ),
                    ),
                    const SizedBox(width: 8),
                    Column(
                      crossAxisAlignment: CrossAxisAlignment.end,
                      children: [
                        Container(
                          padding: const EdgeInsets.symmetric(
                              horizontal: 8, vertical: 3),
                          decoration: BoxDecoration(
                            color: (bundled ? AppTheme.success : AppTheme.gold)
                                .withValues(alpha: 0.16),
                            borderRadius: BorderRadius.circular(8),
                            border: Border.all(
                              color:
                                  (bundled ? AppTheme.success : AppTheme.gold)
                                      .withValues(alpha: 0.45),
                            ),
                          ),
                          child: Text(
                            bundled ? l10nOf(context).toolLibOfflineEpub : l10nOf(context).toolLibCatalogRef,
                            style: TextStyle(
                              color:
                                  bundled ? AppTheme.success : AppTheme.gold,
                              fontSize: 9.5,
                              fontWeight: FontWeight.w800,
                            ),
                          ),
                        ),
                        if (tradKey.isNotEmpty) ...[
                          const SizedBox(height: 4),
                          Text(
                            _traditionLabel(tradKey),
                            style: TextStyle(
                              color: AppTheme.secondary,
                              fontSize: 10,
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                        ],
                      ],
                    ),
                  ],
                ),
                const SizedBox(height: 4),
                Text(
                  '${b['author']} • ${b['originalYear']}',
                  style: TextStyle(
                    color: AppTheme.secondary,
                    fontSize: 12,
                    fontWeight: FontWeight.w600,
                  ),
                ),
                const SizedBox(height: 6),
                Text(
                  (b['summary'] as String?) ?? '',
                  style: TextStyle(color: AppTheme.text, fontSize: 12),
                ),
                const SizedBox(height: 4),
                Text(
                  l10nOf(context).toolLibEditionLicense('${b['editionNote']}', '${b['license']}'),
                  style: TextStyle(color: AppTheme.textMuted, fontSize: 11),
                ),
                const SizedBox(height: 10),
                Wrap(
                  spacing: 8,
                  runSpacing: 6,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: [
                    ElevatedButton.icon(
                      key: Key('open_book_$bid'),
                      onPressed: isOpening ? null : () => _openBook(b),
                      icon: isOpening
                          ? const SizedBox(
                              width: 14,
                              height: 14,
                              child: CircularProgressIndicator.adaptive(strokeWidth: 2),
                            )
                          : Icon(
                              bundled
                                  ? PIcons.open_in_new_rounded
                                  : PIcons.public_rounded,
                              size: 16,
                            ),
                      label: Text(bundled ? l10nOf(context).toolLibOpenInViewer : l10nOf(context).toolLibOpenArchive),
                    ),
                    if (srcUrl.isNotEmpty && bundled)
                      OutlinedButton.icon(
                        onPressed: () =>
                            ParabolaPlatformService.instance.openExternalUrl(srcUrl),
                        icon: const Icon(PIcons.archive_outlined, size: 15),
                        label: Text(l10nOf(context).toolKbArchive),
                      ),
                    PopupMenuButton<String>(
                      key: Key('book_menu_$bid'),
                      tooltip: l10nOf(context).toolLibMenuTooltip,
                      icon: Icon(PIcons.more_horiz_rounded,
                          color: AppTheme.secondary),
                      color: AppTheme.surface,
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(14),
                        side: BorderSide(color: AppTheme.border),
                      ),
                      onSelected: (v) {
                        switch (v) {
                          case 'epub':
                          case 'pdf':
                          case 'html':
                            _openBook(b, forceFormat: v);
                            break;
                          case 'share_epub':
                            _shareEpub(b);
                            break;
                          case 'archive':
                            if (srcUrl.isNotEmpty) {
                              ParabolaPlatformService.instance
                                  .openExternalUrl(srcUrl);
                            }
                            break;
                        }
                      },
                      itemBuilder: (_) => [
                        if (bundled) ...[
                          PopupMenuItem(
                            value: 'epub',
                            child: Text(l10nOf(context).toolLibOpenAsEpub),
                          ),
                          PopupMenuItem(
                            value: 'pdf',
                            child: Text(l10nOf(context).toolLibOpenAsPdf),
                          ),
                          PopupMenuItem(
                            value: 'html',
                            child: Text(l10nOf(context).toolLibOpenInBrowser),
                          ),
                          PopupMenuItem(
                            value: 'share_epub',
                            child: Text(l10nOf(context).toolLibShareEpub),
                          ),
                        ],
                        if (srcUrl.isNotEmpty)
                          PopupMenuItem(
                            value: 'archive',
                            child: Text(l10nOf(context).toolLibOpenArchiveOrg),
                          ),
                      ],
                    ),
                  ],
                ),
              ],
            ),
          ),
        );
      },
    );
  }
}
