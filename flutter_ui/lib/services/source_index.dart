import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter/services.dart';

import 'resource_library.dart';

/// "Read traditional sources": ranked passages about each knowledgebase topic in
/// the public-domain EPUBs bundled under assets/ebooks/. The index is built
/// offline by scripts/build_source_index.py; its addresses are
/// (section, paragraph) as produced by [epubSections], which mirrors the script.

const kSourceIndexAsset = 'assets/ebooks/source_index.json';

class SourceHit {
  final int section;
  final int paragraph;
  final int paragraphCount;
  final String term;
  final String heading;
  final String snippet;
  const SourceHit(this.section, this.paragraph, this.paragraphCount, this.term, this.heading, this.snippet);
}

class SourceBook {
  final String id;
  final String file;
  final String title;
  final String author;
  final String year;
  final String url;
  const SourceBook(this.id, this.file, this.title, this.author, this.year, this.url);

  /// The reader's [LibraryEntry]; the "epub:" id keeps bookmarks apart from the
  /// downloadable Gutenberg texts of the same work.
  LibraryEntry get entry => LibraryEntry(
        id: 'epub:$id',
        title: title,
        author: author,
        year: year,
        source: 'Internet Archive',
        url: url,
        licence: kLicenceIa,
        size: '',
      );
}

class SourceIndex {
  final List<SourceBook> books;
  final Map<String, Map<String, List<SourceHit>>> _topics;
  SourceIndex._(this.books, this._topics);

  factory SourceIndex.fromJson(Map<String, dynamic> j) {
    final books = <SourceBook>[];
    final headings = <String, List<String>>{};
    for (final b in (j['books'] as List).cast<Map<String, dynamic>>()) {
      books.add(SourceBook(b['id'] as String, b['file'] as String, b['title'] as String, b['author'] as String,
          b['year'] as String, b['url'] as String));
      headings[b['id'] as String] = (b['headings'] as List).cast<String>();
    }
    final topics = <String, Map<String, List<SourceHit>>>{};
    (j['topics'] as Map<String, dynamic>).forEach((slug, perBook) {
      topics[slug] = {
        for (final e in (perBook as Map<String, dynamic>).entries)
          e.key: [
            for (final h in (e.value as List).cast<List>())
              SourceHit(h[0] as int, h[1] as int, h[2] as int, h[3] as String, headings[e.key]![h[4] as int],
                  h[5] as String),
          ],
      };
    });
    return SourceIndex._(books, topics);
  }

  static Future<SourceIndex>? _cached;

  /// Loaded once per run from the asset bundle.
  static Future<SourceIndex> load([AssetBundle? bundle]) => _cached ??= (bundle ?? rootBundle)
      .loadString(kSourceIndexAsset)
      .then((s) => SourceIndex.fromJson(jsonDecode(s) as Map<String, dynamic>));

  /// Ranked hits per book for [slug], books in catalogue order; empty when none.
  List<(SourceBook, List<SourceHit>)> hitsFor(String slug) {
    final t = _topics[slug.trim().toLowerCase()];
    if (t == null) return const [];
    return [for (final b in books) if (t[b.id]?.isNotEmpty ?? false) (b, t[b.id]!)];
  }
}

final _block = RegExp(r'<(h1|h2|h3|p|dt|dd|li)\b[^>]*>([\s\S]*?)</\1>');
final _tag = RegExp(r'<[^>]+>');
final _ent = RegExp(r'&(#x[0-9a-fA-F]+|#[0-9]+|amp|lt|gt|quot|apos|nbsp);');
final _ws = RegExp(r'\s+');
final _chap = RegExp(r'^OEBPS/chap_\d+\.xhtml$');
const _named = {'amp': '&', 'lt': '<', 'gt': '>', 'quot': '"', 'apos': "'", 'nbsp': ' '};

String _decode(String s) => s.replaceAllMapped(_ent, (m) {
      final e = m[1]!;
      if (e.startsWith('#x')) return String.fromCharCode(int.parse(e.substring(2), radix: 16));
      if (e.startsWith('#')) return String.fromCharCode(int.parse(e.substring(1)));
      return _named[e]!;
    });

/// Sections (OEBPS/chap_NNN.xhtml in name order) of non-empty block paragraphs,
/// exactly as scripts/build_source_index.py numbers them. Section titles are the
/// chapter's first paragraph (its <h1>).
List<LibrarySection> epubSections(Uint8List zip) {
  final files = _readZip(zip, (n) => _chap.hasMatch(n));
  final names = files.keys.toList()..sort();
  return [
    for (final n in names)
      () {
        final paras = [
          for (final m in _block.allMatches(utf8.decode(files[n]!, allowMalformed: true)))
            _decode(m[2]!.replaceAll(_tag, '')).replaceAll(_ws, ' ').trim(),
        ].where((t) => t.isNotEmpty).toList();
        return LibrarySection(paras.isEmpty ? n : paras.first, paras);
      }(),
  ];
}

/// Minimal ZIP reader (stored + deflate) over the central directory.
Map<String, Uint8List> _readZip(Uint8List b, bool Function(String) want) {
  final d = ByteData.sublistView(b);
  var eocd = b.length - 22;
  while (eocd >= 0 && d.getUint32(eocd, Endian.little) != 0x06054b50) {
    eocd--;
  }
  if (eocd < 0) throw const FormatException('not a zip archive');
  final count = d.getUint16(eocd + 10, Endian.little);
  var p = d.getUint32(eocd + 16, Endian.little);
  final out = <String, Uint8List>{};
  for (var i = 0; i < count; i++) {
    if (d.getUint32(p, Endian.little) != 0x02014b50) throw const FormatException('bad zip directory');
    final method = d.getUint16(p + 10, Endian.little);
    final size = d.getUint32(p + 20, Endian.little);
    final nameLen = d.getUint16(p + 28, Endian.little);
    final extraLen = d.getUint16(p + 30, Endian.little);
    final commentLen = d.getUint16(p + 32, Endian.little);
    final local = d.getUint32(p + 42, Endian.little);
    final name = utf8.decode(b.sublist(p + 46, p + 46 + nameLen));
    p += 46 + nameLen + extraLen + commentLen;
    if (!want(name)) continue;
    final start = local + 30 + d.getUint16(local + 26, Endian.little) + d.getUint16(local + 28, Endian.little);
    final raw = Uint8List.sublistView(b, start, start + size);
    out[name] = switch (method) {
      0 => raw,
      8 => Uint8List.fromList(ZLibDecoder(raw: true).convert(raw)),
      _ => throw FormatException('zip method $method'),
    };
  }
  return out;
}
