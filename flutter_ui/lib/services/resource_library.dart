import 'dart:convert';
import 'dart:io';

/// One public-domain text on the Resource Library shelf. Every URL below was
/// checked to resolve (HTTP 200, plain text) on 2026-12-09.
class LibraryEntry {
  final String id;
  final String title;
  final String author;
  final String translator;
  final String year;
  final String source;
  final String url;
  final String licence;
  final String size;

  const LibraryEntry({
    required this.id,
    required this.title,
    required this.author,
    this.translator = '',
    required this.year,
    required this.source,
    required this.url,
    required this.licence,
    required this.size,
  });

  /// Plain citation; [section] is appended when given.
  String citation([String section = '']) {
    final b = StringBuffer('$author, $title');
    if (translator.isNotEmpty) b.write(', trans. $translator');
    b.write(' ($year)');
    if (section.isNotEmpty) b.write(', $section');
    b.write('. $source: $url');
    return b.toString();
  }
}

const kLicencePg = 'Public domain in the USA (Project Gutenberg).';
const kLicenceIa = 'Published before 1929: public domain in the USA. OCR text from the scan; expect typos.';

const List<LibraryEntry> libraryCatalog = [
  LibraryEntry(
    id: 'ptolemy_tetrabiblos',
    title: 'Tetrabiblos, or Quadripartite',
    author: 'Claudius Ptolemy',
    translator: 'J. M. Ashmand',
    year: '1822',
    source: 'Project Gutenberg #70850',
    url: 'https://www.gutenberg.org/cache/epub/70850/pg70850.txt',
    licence: kLicencePg,
    size: '550 KB',
  ),
  LibraryEntry(
    id: 'lilly_christian_astrology',
    title: 'Christian Astrology',
    author: 'William Lilly',
    year: '1647',
    source: 'Internet Archive (ca-william-lilly)',
    url: 'https://archive.org/download/ca-william-lilly/CA_William_Lilly__djvu.txt',
    licence: '$kLicenceIa Original 1647 spelling (long s often read as f).',
    size: '1.8 MB',
  ),
  LibraryEntry(
    id: 'lilly_introduction_zadkiel',
    title: 'An Introduction to Astrology (Zadkiel\'s edition)',
    author: 'William Lilly',
    translator: 'Zadkiel (ed.)',
    year: '1852; 1898 reprint',
    source: 'Internet Archive (introductiontoas00lill)',
    url: 'https://archive.org/download/introductiontoas00lill/introductiontoas00lill_djvu.txt',
    licence: kLicenceIa,
    size: '940 KB',
  ),
  LibraryEntry(
    id: 'manilius_creech',
    title: 'The Five Books of M. Manilius',
    author: 'Marcus Manilius',
    translator: 'Thomas Creech',
    year: '1697; 1700 edition',
    source: 'Internet Archive (TheFiveBooksOfM.ManiliusAncientAstronomy)',
    url: 'https://archive.org/download/TheFiveBooksOfM.ManiliusAncientAstronomy/'
        'TheFiveBooksOfM.Manilius-AncientAstronomy_djvu.txt',
    licence: '$kLicenceIa Marked Public Domain Mark 1.0.',
    size: '390 KB',
  ),
  LibraryEntry(
    id: 'taylor_ocellus_firmicus',
    title: 'Ocellus Lucanus on the Nature of the Universe; Firmicus Maternus of the Thema Mundi',
    author: 'Ocellus Lucanus, Julius Firmicus Maternus, et al.',
    translator: 'Thomas Taylor',
    year: '1831',
    source: 'Project Gutenberg #75391',
    url: 'https://www.gutenberg.org/cache/epub/75391/pg75391.txt',
    licence: kLicencePg,
    size: '180 KB',
  ),
  LibraryEntry(
    id: 'lilly_life_and_times',
    title: 'William Lilly\'s History of His Life and Times',
    author: 'William Lilly',
    year: '1715; 1822 reprint',
    source: 'Project Gutenberg #15835',
    url: 'https://www.gutenberg.org/cache/epub/15835/pg15835.txt',
    licence: kLicencePg,
    size: '240 KB',
  ),
  LibraryEntry(
    id: 'raphael_guide',
    title: 'The Guide to Astrology',
    author: 'Raphael (R. C. Smith and successors)',
    year: '1905',
    source: 'Internet Archive (guidetoastrology00raphiala)',
    url: 'https://archive.org/download/guidetoastrology00raphiala/guidetoastrology00raphiala_djvu.txt',
    licence: kLicenceIa,
    size: '280 KB',
  ),
  LibraryEntry(
    id: 'leo_astrology_for_all',
    title: 'Astrology for All',
    author: 'Alan Leo',
    year: '1910',
    source: 'Internet Archive (dli.ernet.19807)',
    url: 'https://archive.org/download/dli.ernet.19807/19807-Astrology%20For%20All_djvu.txt',
    licence: kLicenceIa,
    size: '1.0 MB',
  ),
  LibraryEntry(
    id: 'sepharial_horoscope',
    title: 'Astrology: How to Make and Read Your Own Horoscope',
    author: 'Sepharial',
    year: '1920',
    source: 'Project Gutenberg #46963',
    url: 'https://www.gutenberg.org/cache/epub/46963/pg46963.txt',
    licence: kLicencePg,
    size: '240 KB',
  ),
  LibraryEntry(
    id: 'sepharial_cosmic_symbolism',
    title: 'Cosmic Symbolism',
    author: 'Sepharial',
    year: '1912',
    source: 'Project Gutenberg #70749',
    url: 'https://www.gutenberg.org/cache/epub/70749/pg70749.txt',
    licence: kLicencePg,
    size: '450 KB',
  ),
  LibraryEntry(
    id: 'burgoyne_light_of_egypt_2',
    title: 'The Light of Egypt, Volume 2',
    author: 'Thomas H. Burgoyne',
    year: '1900',
    source: 'Project Gutenberg #1650',
    url: 'https://www.gutenberg.org/cache/epub/1650/pg1650.txt',
    licence: kLicencePg,
    size: '320 KB',
  ),
  LibraryEntry(
    id: 'baughan_influence_of_stars',
    title: 'The Influence of the Stars',
    author: 'Rosa Baughan',
    year: '1904 (4th ed.)',
    source: 'Project Gutenberg #42889',
    url: 'https://www.gutenberg.org/cache/epub/42889/pg42889.txt',
    licence: kLicencePg,
    size: '310 KB',
  ),
];

/// Drops Project Gutenberg's licence header and footer; other text passes through.
String stripGutenberg(String raw) {
  var s = raw.replaceAll('\r\n', '\n');
  final start = RegExp(r'^\*{3}\s*START OF (THE|THIS) PROJECT GUTENBERG.*$', multiLine: true, caseSensitive: false)
      .firstMatch(s);
  if (start != null) s = s.substring(start.end);
  final end = RegExp(r'^(\*{3}\s*END OF (THE|THIS) PROJECT GUTENBERG|End of (the )?Project Gutenberg)',
          multiLine: true, caseSensitive: false)
      .firstMatch(s);
  if (end != null) s = s.substring(0, end.start);
  return s.trim();
}

class LibrarySection {
  final String title;
  final List<String> paragraphs;
  const LibrarySection(this.title, this.paragraphs);
}

final _headingRe = RegExp(
  r'^(CHAP(?:TER)?|BOOK|PART|SECTION|LECTURE|LESSON|Chap(?:ter)?|Book|Part|Section|Lecture|Lesson)\.?\s+'
  r'([IVXLCDMivxlcdm]{1,7}|\d{1,3}|THE\s+[A-Z]+|[A-Z]{2,})\b[.:,]?(\s.*)?$',
);

/// Splits a text into sections at CHAPTER/BOOK/PART/... headings. A heading
/// whose label repeats the previous one ("Book I. MANILIVS." after "Book I.",
/// a scanned book's running head) doesn't split. Texts with no usable headings
/// are cut into numbered parts so the contents and bookmarks still work.
List<LibrarySection> splitSections(String text) {
  final lines = text.split('\n').map((l) => l.trim().replaceAll(RegExp(r'\s+'), ' ')).toList();
  final sections = <LibrarySection>[];
  var title = 'Front matter';
  var paras = <String>[];
  var buf = <String>[];
  String? lastLabel;

  void flushPara() {
    if (buf.isNotEmpty) paras.add(buf.join(' '));
    buf = [];
  }

  void flushSection() {
    flushPara();
    if (paras.isNotEmpty) sections.add(LibrarySection(title, paras));
    paras = [];
  }

  for (var i = 0; i < lines.length; i++) {
    final l = lines[i];
    if (l.isEmpty) {
      flushPara();
      continue;
    }
    final m = l.length <= 60 ? _headingRe.firstMatch(l) : null;
    if (m != null) {
      final label = '${m[1]} ${m[2]}'.toLowerCase();
      if (label == lastLabel) continue;
      lastLabel = label;
      flushSection();
      title = l;
      // "CHAPTER IX" followed by a short capitalised name line: "CHAPTER IX — A TYPICAL CASE".
      var j = i + 1;
      while (j < lines.length && lines[j].isEmpty) {
        j++;
      }
      if (j < lines.length && lines[j].length <= 60 && lines[j] == lines[j].toUpperCase() &&
          RegExp('[A-Z]').hasMatch(lines[j]) && !_headingRe.hasMatch(lines[j])) {
        title = '$l — ${lines[j]}';
        i = j;
      }
      continue;
    }
    buf.add(l);
  }
  flushSection();
  if (sections.length >= 3) return sections;
  const chunk = 200;
  final all = [for (final s in sections) ...s.paragraphs];
  if (all.length <= chunk) return sections;
  return [
    for (var i = 0; i < all.length; i += chunk)
      LibrarySection('Part ${i ~/ chunk + 1}', all.sublist(i, (i + chunk).clamp(0, all.length))),
  ];
}

class LibraryHit {
  final LibraryEntry entry;
  final int section;
  final int paragraph;
  final String snippet;
  const LibraryHit(this.entry, this.section, this.paragraph, this.snippet);
}

/// Downloaded texts plus reader preferences, all under one directory.
class LibraryStore {
  final Directory dir;
  LibraryStore(this.dir);

  final _cache = <String, List<LibrarySection>>{};

  File _file(LibraryEntry e) => File('${dir.path}${Platform.pathSeparator}${e.id}.txt');
  File get _prefsFile => File('${dir.path}${Platform.pathSeparator}reader.json');

  bool isDownloaded(LibraryEntry e) => _file(e).existsSync();

  List<LibraryEntry> get downloaded => libraryCatalog.where(isDownloaded).toList();

  /// Fetches straight from the public archive and stores the stripped text.
  Future<void> download(LibraryEntry e, {HttpClient? client}) async {
    final http = client ?? (HttpClient()..connectionTimeout = const Duration(seconds: 20));
    try {
      final res = await (await http.getUrl(Uri.parse(e.url))).close();
      if (res.statusCode != 200) throw HttpException('HTTP ${res.statusCode}', uri: Uri.parse(e.url));
      final raw = await res.transform(const Utf8Decoder(allowMalformed: true)).join();
      dir.createSync(recursive: true);
      final tmp = File('${_file(e).path}.download');
      await tmp.writeAsString(stripGutenberg(raw));
      await tmp.rename(_file(e).path);
      _cache.remove(e.id);
    } finally {
      if (client == null) http.close(force: true);
    }
  }

  void remove(LibraryEntry e) {
    final f = _file(e);
    if (f.existsSync()) f.deleteSync();
    _cache.remove(e.id);
    final p = prefs;
    (p['bookmarks'] as Map).remove(e.id);
    savePrefs(p);
  }

  List<LibrarySection> sections(LibraryEntry e) =>
      _cache[e.id] ??= isDownloaded(e) ? splitSections(_file(e).readAsStringSync()) : const [];

  /// Case-insensitive search over every downloaded text, capped at [limit] hits.
  List<LibraryHit> search(String query, {int limit = 200}) {
    final q = query.trim().toLowerCase();
    final hits = <LibraryHit>[];
    if (q.length < 2) return hits;
    for (final e in downloaded) {
      final secs = sections(e);
      for (var s = 0; s < secs.length; s++) {
        for (var p = 0; p < secs[s].paragraphs.length; p++) {
          final text = secs[s].paragraphs[p];
          final at = text.toLowerCase().indexOf(q);
          if (at < 0) continue;
          final from = (at - 60).clamp(0, text.length);
          final to = (at + q.length + 60).clamp(0, text.length);
          hits.add(LibraryHit(e, s, p,
              '${from > 0 ? '…' : ''}${text.substring(from, to)}${to < text.length ? '…' : ''}'));
          if (hits.length >= limit) return hits;
        }
      }
    }
    return hits;
  }

  /// {fontSize: num, bookmarks: {entryId: [sectionIndex, ...]}}
  Map<String, dynamic> get prefs {
    try {
      final m = jsonDecode(_prefsFile.readAsStringSync()) as Map<String, dynamic>;
      m['bookmarks'] ??= <String, dynamic>{};
      return m;
    } catch (_) {
      return {'fontSize': 16.0, 'bookmarks': <String, dynamic>{}};
    }
  }

  void savePrefs(Map<String, dynamic> p) {
    dir.createSync(recursive: true);
    _prefsFile.writeAsStringSync(jsonEncode(p));
  }

  List<int> bookmarks(LibraryEntry e) =>
      ((prefs['bookmarks'] as Map)[e.id] as List?)?.cast<int>() ?? const [];

  void toggleBookmark(LibraryEntry e, int section) {
    final p = prefs;
    final list = List<int>.from(((p['bookmarks'] as Map)[e.id] as List?) ?? const []);
    list.contains(section) ? list.remove(section) : (list..add(section)).sort();
    (p['bookmarks'] as Map)[e.id] = list;
    savePrefs(p);
  }
}
