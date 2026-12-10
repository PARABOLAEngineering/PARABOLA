import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../accessibility/astro_semantics.dart' show announceForAccessibility;
import '../../icons/parabola_icons.dart';
import '../../l10n/parabola_l10n.dart';
import '../../screens/resource_library_screen.dart';
import '../../services/resource_library.dart';
import '../../services/source_index.dart';
import '../../theme.dart';

/// "Read traditional sources" on a knowledgebase article: hidden when no bundled
/// book discusses [slug]; otherwise opens a book picker, then the library reader
/// at the passage that says the most about [topic].
class SourceReadingButton extends StatelessWidget {
  final String slug;
  final String topic;
  final LibraryStore? store;
  final AssetBundle? bundle;

  const SourceReadingButton({super.key, required this.slug, required this.topic, this.store, this.bundle});

  @override
  Widget build(BuildContext context) {
    return FutureBuilder<SourceIndex>(
      future: SourceIndex.load(bundle),
      builder: (context, snap) {
        final books = snap.data?.hitsFor(slug) ?? const [];
        if (books.isEmpty) return const SizedBox.shrink();
        final l = l10nOf(context);
        final passages = books.fold<int>(0, (n, b) => n + b.$2.length);
        return Padding(
          padding: const EdgeInsets.only(top: 10),
          child: Semantics(
            button: true,
            excludeSemantics: true,
            label: l.sourcesButtonSemantics(topic, passages, books.length),
            onTap: () => _pick(context, books),
            child: OutlinedButton.icon(
              key: const Key('kb_read_sources_btn'),
              onPressed: () => _pick(context, books),
              icon: const Icon(PIcons.auto_stories_rounded, size: 18),
              label: Text(l.sourcesReadButton),
            ),
          ),
        );
      },
    );
  }

  Future<void> _pick(BuildContext context, List<(SourceBook, List<SourceHit>)> books) async {
    final l = l10nOf(context);
    final picked = await showModalBottomSheet<(SourceBook, List<SourceHit>)>(
      context: context,
      backgroundColor: AppTheme.surface,
      isScrollControlled: true,
      builder: (ctx) => DraggableScrollableSheet(
        expand: false,
        initialChildSize: 0.6,
        builder: (ctx, sc) => ListView(
          key: const Key('source_book_picker'),
          controller: sc,
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 14, 16, 4),
              child: Semantics(
                header: true,
                child: Text(l.sourcesPickerTitle(topic),
                    style: TextStyle(color: AppTheme.text, fontSize: 15, fontWeight: FontWeight.w700)),
              ),
            ),
            for (final b in books)
              Semantics(
                button: true,
                excludeSemantics: true,
                label: l.sourcesBookSemantics(b.$1.title, b.$1.author, b.$2.length, topic),
                onTap: () => Navigator.pop(ctx, b),
                child: ListTile(
                  key: Key('source_book_${b.$1.id}'),
                  leading: Icon(PIcons.menu_book_rounded, color: AppTheme.gold),
                  title: Text(b.$1.title, style: TextStyle(color: AppTheme.text, fontWeight: FontWeight.w600)),
                  subtitle: Text([b.$1.author, b.$1.year].join(' · '), style: TextStyle(color: AppTheme.textMuted)),
                  trailing: Text(l.sourcesPassageCount(b.$2.length),
                      style: TextStyle(color: AppTheme.text, fontWeight: FontWeight.w700)),
                  onTap: () => Navigator.pop(ctx, b),
                ),
              ),
          ],
        ),
      ),
    );
    if (picked == null || !context.mounted) return;
    final (book, hits) = picked;
    List<LibrarySection> sections;
    try {
      final data = await (bundle ?? rootBundle).load('assets/ebooks/${book.file}');
      sections = epubSections(data.buffer.asUint8List(data.offsetInBytes, data.lengthInBytes));
    } catch (_) {
      if (context.mounted) announceForAccessibility(context, l.sourcesOpenFailed(book.title));
      return;
    }
    if (!context.mounted) return;
    await Navigator.push(
      context,
      MaterialPageRoute<void>(
        builder: (_) => LibraryReaderScreen(
          store: store ?? defaultLibraryStore(),
          entry: book.entry,
          sections: sections,
          initialSection: hits.first.section,
          startParagraph: hits.first.paragraph,
          highlight: hits.first.term,
          hits: hits,
          topic: topic,
        ),
      ),
    );
  }
}
