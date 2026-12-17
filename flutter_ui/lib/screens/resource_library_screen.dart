import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../accessibility/astro_semantics.dart';
import '../icons/parabola_icons.dart';
import '../l10n/parabola_l10n.dart';
import '../services/resource_library.dart';
import '../services/source_index.dart';
import '../theme.dart';
import '../widgets/ios_chrome.dart';

/// Section titles come from the book itself, except the two the splitter makes up.
String librarySectionTitle(AppLocalizations l, String title) {
  if (title == 'Front matter') return l.featLibFrontMatter;
  final part = RegExp(r'^Part (\d+)$').firstMatch(title);
  return part == null ? title : l.featLibPart(part[1]!);
}

String _licence(AppLocalizations l, String licence) => switch (licence) {
      kLicencePg => l.featLibLicencePg,
      kLicenceIa => l.featLibLicenceIa,
      _ => licence,
    };

LibraryStore defaultLibraryStore() =>
    LibraryStore(Directory('${resolveLocalVaultRoot().path}${Platform.pathSeparator}library'));

/// `/library`: public-domain astrological classics, fetched straight from the
/// public archives on request, then read, searched, bookmarked and cited offline.
class ResourceLibraryScreen extends StatefulWidget {
  final LibraryStore? store;
  const ResourceLibraryScreen({super.key, this.store});

  @override
  State<ResourceLibraryScreen> createState() => _ResourceLibraryScreenState();
}

class _ResourceLibraryScreenState extends State<ResourceLibraryScreen> {
  AppLocalizations get _l => l10nOf(context);
  late final LibraryStore _store = widget.store ?? defaultLibraryStore();
  final _query = TextEditingController();
  final _busy = <String>{};
  final _errors = <String, String>{};
  List<LibraryHit> _hits = const [];

  @override
  void dispose() {
    _query.dispose();
    super.dispose();
  }

  void _search(String q) {
    final hits = _store.search(q);
    setState(() => _hits = hits);
    if (q.trim().length >= 2) announceForAccessibility(context, _resultsLabel(hits.length, q));
  }

  String _resultsLabel(int n, String q) => n >= 200 ? _l.featLibFirst200(q.trim()) : _l.featLibResults(n, q.trim());

  Future<void> _download(LibraryEntry e) async {
    setState(() {
      _busy.add(e.id);
      _errors.remove(e.id);
    });
    try {
      await _store.download(e);
      if (mounted) announceForAccessibility(context, _l.featLibDownloaded(e.title));
    } catch (err) {
      _errors[e.id] = _l.featLibDownloadFailed('$err');
      if (mounted) announceForAccessibility(context, _l.featLibDownloadOfFailed(e.title));
    } finally {
      if (mounted) setState(() => _busy.remove(e.id));
    }
  }

  void _remove(LibraryEntry e) {
    _store.remove(e);
    setState(() {});
    announceForAccessibility(context, _l.featLibRemoved(e.title));
  }

  void _open(LibraryEntry e, {int section = 0, int paragraph = 0, String highlight = ''}) {
    Navigator.push(
      context,
      MaterialPageRoute<void>(
        builder: (_) => LibraryReaderScreen(
          store: _store,
          entry: e,
          initialSection: section,
          startParagraph: paragraph,
          highlight: highlight,
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final q = _query.text.trim();
    return Scaffold(
      key: const Key('resource_library_screen'),
      backgroundColor: AppTheme.background,
      appBar: AppBar(title: Text(_l.featLibTitle)),
      body: Column(
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(12, 10, 12, 6),
            child: TextField(
              key: const Key('library_search_field'),
              controller: _query,
              onSubmitted: _search,
              onChanged: (v) {
                if (v.trim().isEmpty) _search('');
              },
              textInputAction: TextInputAction.search,
              style: TextStyle(color: AppTheme.text),
              decoration: InputDecoration(
                labelText: _l.featLibSearchLabel,
                prefixIcon: Icon(PIcons.search_rounded, color: AppTheme.textMuted),
                suffixIcon: IconButton(
                  tooltip: _l.featSearch,
                  icon: Icon(PIcons.chevron_right_rounded, color: AppTheme.primary),
                  onPressed: () => _search(_query.text),
                ),
              ),
            ),
          ),
          Expanded(child: q.length >= 2 ? _results(q) : _shelf()),
        ],
      ),
    );
  }

  Widget _results(String q) {
    return ListView.builder(
      key: const Key('library_results'),
      itemCount: _hits.length + 1,
      itemBuilder: (context, i) {
        if (i == 0) {
          return Padding(
            padding: const EdgeInsets.fromLTRB(16, 6, 16, 6),
            child: Semantics(
              header: true,
              liveRegion: true,
              child: Text(_resultsLabel(_hits.length, q),
                  style: TextStyle(color: AppTheme.text, fontWeight: FontWeight.w700)),
            ),
          );
        }
        final h = _hits[i - 1];
        final section = librarySectionTitle(_l, _store.sections(h.entry)[h.section].title);
        return ListTile(
          key: Key('library_hit_${i - 1}'),
          title: Text('${h.entry.title} · $section',
              style: TextStyle(color: AppTheme.text, fontSize: 13.5, fontWeight: FontWeight.w600)),
          subtitle: Text.rich(highlightSpans(h.snippet, q, TextStyle(color: AppTheme.textMuted))),
          onTap: () => _open(h.entry, section: h.section, paragraph: h.paragraph, highlight: q),
        );
      },
    );
  }

  Widget _shelf() {
    return ListView(
      key: const Key('library_shelf'),
      padding: const EdgeInsets.fromLTRB(12, 4, 12, 24),
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(4, 4, 4, 10),
          child: Text(
            _l.featLibIntro,
            style: TextStyle(color: AppTheme.textMuted, fontSize: 12.5),
          ),
        ),
        for (final e in libraryCatalog) _entryCard(e),
      ],
    );
  }

  Widget _entryCard(LibraryEntry e) {
    final have = _store.isDownloaded(e);
    final busy = _busy.contains(e.id);
    final err = _errors[e.id];
    final muted = TextStyle(color: AppTheme.textMuted, fontSize: 12);
    return Container(
      key: Key('library_entry_${e.id}'),
      margin: const EdgeInsets.only(bottom: 10),
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: AppTheme.surface,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: AppTheme.border),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Semantics(
            header: true,
            child: Text(e.title,
                style: TextStyle(color: AppTheme.text, fontSize: 15, fontWeight: FontWeight.w700)),
          ),
          const SizedBox(height: 2),
          SelectableText(
            '${e.translator.isEmpty ? e.author : _l.featLibByline(e.author, e.translator)} · ${e.year}',
            style: TextStyle(color: AppTheme.text, fontSize: 12.5),
          ),
          SelectableText('${e.source} · ${e.size} · ${_licence(_l, e.licence)}', style: muted),
          if (err != null) Text(err, style: TextStyle(color: AppTheme.error, fontSize: 12)),
          const SizedBox(height: 6),
          Wrap(
            spacing: 8,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              if (have) ...[
                Row(mainAxisSize: MainAxisSize.min, children: [
                  Icon(PIcons.download_done_rounded, size: 16, color: AppTheme.success),
                  const SizedBox(width: 4),
                  Text(_l.featLibDownloadedState, style: muted),
                ]),
                FilledButton(
                  key: Key('library_open_${e.id}'),
                  onPressed: () => _open(e),
                  child: Text(_l.featLibRead),
                ),
                TextButton.icon(
                  key: Key('library_remove_${e.id}'),
                  onPressed: () => _remove(e),
                  icon: const Icon(PIcons.delete_outline, size: 16),
                  label: Text(_l.featLibRemove),
                ),
              ] else if (busy)
                Row(mainAxisSize: MainAxisSize.min, children: [
                  const SizedBox(width: 16, height: 16, child: CircularProgressIndicator(strokeWidth: 2)),
                  const SizedBox(width: 8),
                  Text(_l.featLibDownloading, style: muted),
                ])
              else
                OutlinedButton.icon(
                  key: Key('library_download_${e.id}'),
                  onPressed: () => _download(e),
                  icon: const Icon(PIcons.file_download_outlined, size: 16),
                  label: Text(_l.featLibDownload(e.size)),
                ),
            ],
          ),
        ],
      ),
    );
  }
}

/// Splits [text] around case-insensitive matches of [query]; matches are bold
/// and underlined as well as tinted, so they don't rely on colour alone.
/// [wholeWord] (topic hits) skips matches inside longer words, e.g. "Sun" in "Sunday".
TextSpan highlightSpans(String text, String query, TextStyle base, {bool wholeWord = false}) {
  final q = query.trim();
  if (q.isEmpty) return TextSpan(text: text, style: base);
  final pattern = RegExp(
      wholeWord ? '(?<![\\w])${RegExp.escape(q)}(?![\\w])' : RegExp.escape(q),
      caseSensitive: false);
  final spans = <TextSpan>[];
  var at = 0;
  for (final m in pattern.allMatches(text)) {
    final i = m.start;
    if (i > at) spans.add(TextSpan(text: text.substring(at, i)));
    spans.add(TextSpan(
      text: text.substring(i, m.end),
      style: TextStyle(
        fontWeight: FontWeight.w800,
        decoration: TextDecoration.underline,
        backgroundColor: AppTheme.gold.withValues(alpha: 0.30),
      ),
    ));
    at = m.end;
  }
  if (at < text.length) spans.add(TextSpan(text: text.substring(at)));
  return TextSpan(style: base, children: spans);
}

class LibraryReaderScreen extends StatefulWidget {
  final LibraryStore store;
  final LibraryEntry entry;
  final int initialSection;
  final int startParagraph;
  final String highlight;
  /// Pre-parsed text (bundled EPUBs); otherwise the store's download is used.
  final List<LibrarySection>? sections;
  /// Ranked passages about [topic]; the reader opens at the first and steps between them.
  final List<SourceHit> hits;
  final String topic;

  const LibraryReaderScreen({
    super.key,
    required this.store,
    required this.entry,
    this.initialSection = 0,
    this.startParagraph = 0,
    this.highlight = '',
    this.sections,
    this.hits = const [],
    this.topic = '',
  });

  @override
  State<LibraryReaderScreen> createState() => _LibraryReaderScreenState();
}

class _LibraryReaderScreenState extends State<LibraryReaderScreen> {
  AppLocalizations get _l => l10nOf(context);
  String _title(int s) => librarySectionTitle(_l, _sections[s].title);
  late final List<LibrarySection> _sections = widget.sections ?? widget.store.sections(widget.entry);
  late int _section = widget.initialSection.clamp(0, _sections.isEmpty ? 0 : _sections.length - 1);
  late int _start = widget.startParagraph;
  late double _font = (widget.store.prefs['fontSize'] as num?)?.toDouble() ?? 16;
  late String _highlight = widget.highlight;
  final _scroll = ScrollController();
  final _passageFocus = FocusNode();
  int _hit = 0;

  @override
  void initState() {
    super.initState();
    if (widget.hits.isNotEmpty) WidgetsBinding.instance.addPostFrameCallback((_) => _jumpToHit(0));
  }

  @override
  void dispose() {
    _scroll.dispose();
    _passageFocus.dispose();
    super.dispose();
  }

  bool get _atHit {
    if (widget.hits.isEmpty) return false;
    final h = widget.hits[_hit];
    return _section == h.section && _start == h.paragraph;
  }

  String _passageLabel(int i) => _l.sourcesPassageOf(i + 1, widget.hits.length, widget.topic);

  void _jumpToHit(int i) {
    if (!mounted || _sections.isEmpty) return;
    final h = widget.hits[i];
    setState(() {
      _hit = i;
      _section = h.section.clamp(0, _sections.length - 1);
      _start = h.paragraph;
      _highlight = h.term;
    });
    if (_scroll.hasClients) _scroll.jumpTo(0);
    final where = h.heading.isEmpty ? _title(_section) : h.heading;
    announceForAccessibility(
        context, _l.sourcesPassageAnnounce(i + 1, widget.hits.length, widget.topic, widget.entry.title, where));
    // Move keyboard / switch-access focus to the passage so reading resumes there.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _passageFocus.requestFocus();
    });
  }

  void _showHits() {
    showModalBottomSheet<void>(
      context: context,
      backgroundColor: AppTheme.surface,
      isScrollControlled: true,
      builder: (ctx) => DraggableScrollableSheet(
        expand: false,
        initialChildSize: 0.7,
        builder: (ctx, sc) => ListView(
          key: const Key('source_hits_list'),
          controller: sc,
          children: [
            _sheetHeader(_l.sourcesMoreInBook(widget.topic)),
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 0, 16, 6),
              child: Text(_l.sourcesRankedNote, style: TextStyle(color: AppTheme.textMuted, fontSize: 12)),
            ),
            for (var i = 0; i < widget.hits.length; i++)
              Semantics(
                selected: i == _hit,
                child: ListTile(
                  key: Key('source_hit_$i'),
                  selected: i == _hit,
                  leading: Text('${i + 1}',
                      style: TextStyle(color: AppTheme.text, fontWeight: FontWeight.w800)),
                  title: Text(widget.hits[i].heading.isEmpty ? _title(widget.hits[i].section) : widget.hits[i].heading,
                      style: TextStyle(color: AppTheme.text, fontSize: 13.5, fontWeight: FontWeight.w600)),
                  subtitle: Text.rich(
                      highlightSpans(widget.hits[i].snippet, widget.hits[i].term, TextStyle(color: AppTheme.textMuted), wholeWord: true)),
                  trailing: i == _hit ? Text(_l.featLibCurrent, style: TextStyle(color: AppTheme.textMuted)) : null,
                  onTap: () {
                    Navigator.pop(ctx);
                    _jumpToHit(i);
                  },
                ),
              ),
          ],
        ),
      ),
    );
  }

  Widget _hitBar() => SafeArea(
        child: Container(
          decoration: BoxDecoration(color: AppTheme.surface, border: Border(top: BorderSide(color: AppTheme.border))),
          padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 2),
          child: Row(
            children: [
              IconButton(
                key: const Key('source_prev_hit'),
                tooltip: _l.sourcesPrevPassage,
                icon: const Icon(PIcons.chevron_left_rounded),
                onPressed: _hit > 0 ? () => _jumpToHit(_hit - 1) : null,
              ),
              Expanded(
                child: TextButton.icon(
                  key: const Key('source_hits_btn'),
                  onPressed: _showHits,
                  icon: const Icon(PIcons.checklist_rounded, size: 18),
                  label: Text(_passageLabel(_hit), overflow: TextOverflow.ellipsis),
                ),
              ),
              IconButton(
                key: const Key('source_next_hit'),
                tooltip: _l.sourcesNextPassage,
                icon: const Icon(PIcons.chevron_right_rounded),
                onPressed: _hit < widget.hits.length - 1 ? () => _jumpToHit(_hit + 1) : null,
              ),
            ],
          ),
        ),
      );

  void _goTo(int s) {
    setState(() {
      _section = s;
      _start = 0;
    });
    if (_scroll.hasClients) _scroll.jumpTo(0);
    announceForAccessibility(context, _title(s));
  }

  void _setFont(double f) {
    setState(() => _font = f.clamp(12, 32));
    final p = widget.store.prefs..['fontSize'] = _font;
    widget.store.savePrefs(p);
  }

  void _toggleBookmark() {
    widget.store.toggleBookmark(widget.entry, _section);
    final on = widget.store.bookmarks(widget.entry).contains(_section);
    setState(() {});
    announceForAccessibility(context, on ? _l.featLibBookmarkAdded : _l.featLibBookmarkRemoved);
  }

  void _copyCitation() {
    Clipboard.setData(ClipboardData(text: widget.entry.citation(_sections[_section].title)));
    announceForAccessibility(context, _l.featLibCitationCopied);
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(_l.featLibCitationCopied)));
  }

  void _showContents() {
    final marks = widget.store.bookmarks(widget.entry);
    showModalBottomSheet<void>(
      context: context,
      backgroundColor: AppTheme.surface,
      isScrollControlled: true,
      builder: (ctx) => DraggableScrollableSheet(
        expand: false,
        initialChildSize: 0.7,
        builder: (ctx, sc) => ListView(
          key: const Key('library_contents'),
          controller: sc,
          children: [
            if (marks.isNotEmpty) ...[
              _sheetHeader(_l.featLibBookmarks),
              for (final s in marks.where((s) => s < _sections.length))
                _tocTile(ctx, s, bookmarked: true),
            ],
            _sheetHeader(_l.featLibContents),
            for (var s = 0; s < _sections.length; s++) _tocTile(ctx, s, bookmarked: marks.contains(s)),
          ],
        ),
      ),
    );
  }

  Widget _sheetHeader(String t) => Padding(
        padding: const EdgeInsets.fromLTRB(16, 14, 16, 4),
        child: Semantics(
          header: true,
          child: Text(t, style: TextStyle(color: AppTheme.text, fontSize: 15, fontWeight: FontWeight.w700)),
        ),
      );

  Widget _tocTile(BuildContext ctx, int s, {required bool bookmarked}) => ListTile(
        dense: true,
        selected: s == _section,
        leading: bookmarked
            ? Icon(PIcons.bookmark_rounded, color: AppTheme.gold, semanticLabel: _l.featLibBookmarked)
            : null,
        title: Text(_title(s), style: TextStyle(color: AppTheme.text)),
        trailing: s == _section ? Text(_l.featLibCurrent, style: TextStyle(color: AppTheme.textMuted)) : null,
        onTap: () {
          Navigator.pop(ctx);
          _goTo(s);
        },
      );

  @override
  Widget build(BuildContext context) {
    final e = widget.entry;
    if (_sections.isEmpty) {
      return Scaffold(
        backgroundColor: AppTheme.background,
        appBar: AppBar(title: Text(e.title)),
        body: Center(child: Text(_l.featLibNotDownloaded, style: TextStyle(color: AppTheme.text))),
      );
    }
    final sec = _sections[_section];
    final marked = widget.store.bookmarks(e).contains(_section);
    final style = TextStyle(color: AppTheme.text, fontSize: _font, height: 1.5);
    final paras = sec.paragraphs.sublist(_start.clamp(0, sec.paragraphs.length));
    return Scaffold(
      key: const Key('library_reader'),
      backgroundColor: AppTheme.background,
      bottomNavigationBar: widget.hits.isEmpty ? null : _hitBar(),
      appBar: AppBar(
        title: Text(e.title, overflow: TextOverflow.ellipsis),
        actions: [
          IconButton(
            key: const Key('library_contents_btn'),
            tooltip: _l.featLibContentsTooltip,
            icon: const Icon(PIcons.menu_book_rounded),
            onPressed: _showContents,
          ),
          IconButton(
            key: const Key('library_bookmark_btn'),
            tooltip: marked ? _l.featLibRemoveBookmark : _l.featLibBookmarkSection,
            icon: Icon(marked ? PIcons.bookmark_rounded : PIcons.bookmark_border_rounded),
            onPressed: _toggleBookmark,
          ),
          IconButton(
            tooltip: _l.featLibSmallerText,
            icon: const Icon(PIcons.zoom_out_rounded),
            onPressed: () => _setFont(_font - 2),
          ),
          IconButton(
            tooltip: _l.featLibLargerText,
            icon: const Icon(PIcons.zoom_in_rounded),
            onPressed: () => _setFont(_font + 2),
          ),
          IconButton(
            key: const Key('library_cite_btn'),
            tooltip: _l.featLibCopyCitation,
            icon: const Icon(PIcons.copy_rounded),
            onPressed: _copyCitation,
          ),
        ],
      ),
      body: SelectionArea(
        child: ListView.builder(
          controller: _scroll,
          padding: const EdgeInsets.fromLTRB(18, 12, 18, 32),
          itemCount: paras.length + 2,
          itemBuilder: (context, i) {
            if (i == 0) {
              return Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(_l.featLibSectionOf(_section + 1, _sections.length),
                      style: TextStyle(color: AppTheme.textMuted, fontSize: 12)),
                  Semantics(
                    header: true,
                    child: Text(_title(_section),
                        key: const Key('library_section_title'),
                        style: TextStyle(color: AppTheme.text, fontSize: _font + 4, fontWeight: FontWeight.w700)),
                  ),
                  if (_start > 0)
                    TextButton(
                      onPressed: () => setState(() => _start = 0),
                      child: Text(_l.featLibShowFromStart),
                    ),
                  if (_atHit)
                    Focus(
                      focusNode: _passageFocus,
                      child: Semantics(
                        key: const Key('source_passage_banner'),
                        container: true,
                        header: true,
                        child: Row(
                          children: [
                            Icon(PIcons.auto_stories_rounded, size: 18, color: AppTheme.gold),
                            const SizedBox(width: 6),
                            Expanded(
                              child: Text(_passageLabel(_hit),
                                  style: TextStyle(color: AppTheme.text, fontSize: 13, fontWeight: FontWeight.w800)),
                            ),
                          ],
                        ),
                      ),
                    ),
                  const SizedBox(height: 10),
                ],
              );
            }
            if (i == paras.length + 1) {
              return Padding(
                padding: const EdgeInsets.only(top: 16),
                child: Row(
                  children: [
                    if (_section > 0)
                      TextButton.icon(
                        onPressed: () => _goTo(_section - 1),
                        icon: const Icon(PIcons.chevron_left_rounded),
                        label: Text(_l.featLibPrevSection),
                      ),
                    const Spacer(),
                    if (_section < _sections.length - 1)
                      TextButton.icon(
                        key: const Key('library_next_btn'),
                        onPressed: () => _goTo(_section + 1),
                        icon: const Icon(PIcons.chevron_right_rounded),
                        label: Text(_l.featLibNextSection),
                      ),
                  ],
                ),
              );
            }
            final text = Text.rich(highlightSpans(paras[i - 1], _highlight, style, wholeWord: widget.hits.isNotEmpty));
            // The passage itself is marked by a bar and the bold, underlined term, not by colour alone.
            final inPassage = _atHit && i - 1 < widget.hits[_hit].paragraphCount;
            return Padding(
              padding: const EdgeInsets.only(bottom: 12),
              child: inPassage
                  ? Container(
                      padding: const EdgeInsets.only(left: 10),
                      decoration: BoxDecoration(border: Border(left: BorderSide(color: AppTheme.gold, width: 4))),
                      child: text,
                    )
                  : text,
            );
          },
        ),
      ),
    );
  }
}
