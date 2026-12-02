import '../../models/case_categories.dart';

/// One zodiac sign, in plain words a person would post.
class StudioSign {
  final String name;
  final String glyph;
  final String element; // fire | earth | air | water
  final String line; // one-sentence vibe
  final String words; // three words

  const StudioSign(this.name, this.glyph, this.element, this.line, this.words);
}

const List<StudioSign> kStudioSigns = [
  StudioSign('Aries', '♈', 'fire', 'Goes first, asks questions later.', 'bold · direct · restless'),
  StudioSign('Taurus', '♉', 'earth', 'Slow to start, impossible to move.', 'steady · sensual · loyal'),
  StudioSign('Gemini', '♊', 'air', 'Always has three tabs open in their head.', 'curious · quick · chatty'),
  StudioSign('Cancer', '♋', 'water', 'Protects their people like it\'s a job.', 'caring · moody · devoted'),
  StudioSign('Leo', '♌', 'fire', 'Wants to be seen, and makes it worth watching.', 'warm · proud · generous'),
  StudioSign('Virgo', '♍', 'earth', 'Notices the thing everyone else missed.', 'precise · helpful · picky'),
  StudioSign('Libra', '♎', 'air', 'Can make peace in any room.', 'charming · fair · indecisive'),
  StudioSign('Scorpio', '♏', 'water', 'All in, or not at all.', 'intense · private · magnetic'),
  StudioSign('Sagittarius', '♐', 'fire', 'Already planning the next adventure.', 'free · honest · funny'),
  StudioSign('Capricorn', '♑', 'earth', 'Playing the long game, and winning it.', 'driven · dry-witted · patient'),
  StudioSign('Aquarius', '♒', 'air', 'Different on purpose.', 'original · cool · idealistic'),
  StudioSign('Pisces', '♓', 'water', 'Feels everything, imagines even more.', 'dreamy · kind · intuitive'),
];

StudioSign signForLongitude(double lon) =>
    kStudioSigns[((lon % 360 + 360) % 360 ~/ 30) % 12];

/// Who a post is about. Built from a saved case chart.
class StudioSubject {
  final String caseId;
  final String chartId;
  final String name;
  final String category; // person | celebrity | ...
  final bool isSelf;
  final Map<String, double> planetLon; // 'Sun' -> ecliptic longitude
  final double? ascendant; // null without a reliable birth time
  final List<double> cusps;
  final String birthDetails; // e.g. "14 Jul 1998 · 06:12 · Lisbon"
  final Map<String, dynamic> query; // sparse-chart query, for comparisons

  const StudioSubject({
    required this.caseId,
    required this.chartId,
    required this.name,
    required this.category,
    required this.isSelf,
    required this.planetLon,
    required this.ascendant,
    required this.cusps,
    required this.birthDetails,
    required this.query,
  });

  bool get isCelebrity => category == 'celebrity';
  bool get isPersonLike => isPersonLikeCategory(category);

  /// "My" for yourself, otherwise "Ana's".
  String get possessive => isSelf ? 'My' : (name.endsWith('s') ? "$name'" : "$name's");

  /// Birth data is public for celebrities; for anyone else (you included)
  /// it stays off the slides unless the maker turns it on.
  bool get birthDetailsShownByDefault => isCelebrity;
}

enum SlideKind { cover, placement, aspect, outro }

class StudioSlide {
  final String id;
  final SlideKind kind;
  final String eyebrow; // small line above the headline
  final String headline;
  final String caption; // editable
  final String glyph; // big symbol, may be empty
  final String element; // accent colour key
  final String footnote;

  const StudioSlide({
    required this.id,
    required this.kind,
    required this.headline,
    this.eyebrow = '',
    this.caption = '',
    this.glyph = '',
    this.element = 'air',
    this.footnote = '',
  });

  StudioSlide withCaption(String text) => StudioSlide(
        id: id,
        kind: kind,
        eyebrow: eyebrow,
        headline: headline,
        caption: text,
        glyph: glyph,
        element: element,
        footnote: footnote,
      );

  /// Alt text for the image when posted.
  String get altText => [eyebrow, headline, caption, footnote]
      .where((s) => s.trim().isNotEmpty)
      .join('. ');
}

enum StudioTemplate {
  bigThree('Big Three', 'Sun, Moon and Rising: the classic intro.', 1),
  loveAndDrive('Love & Drive', 'Venus and Mars: how they love and what they chase.', 1),
  us('Us', 'Two charts, the three strongest links between them.', 2);

  final String title;
  final String blurb;
  final int subjects;
  const StudioTemplate(this.title, this.blurb, this.subjects);
}

StudioSlide _cover(String id, String title, StudioSubject s, bool showBirth,
        {String eyebrow = 'ASTROLOGY'}) =>
    StudioSlide(
      id: id,
      kind: SlideKind.cover,
      eyebrow: s.isCelebrity ? 'CELEBRITY CHART' : eyebrow,
      headline: title,
      caption: showBirth ? s.birthDetails : '',
      element: s.planetLon['Sun'] == null
          ? 'air'
          : signForLongitude(s.planetLon['Sun']!).element,
    );

StudioSlide _outro(String id, String question) => StudioSlide(
      id: id,
      kind: SlideKind.outro,
      headline: question,
      caption: 'Tell me yours in the comments',
      footnote: 'Made with PARABOLA, free astrology for everyone',
    );

StudioSlide _placement(String id, String body, double lon, String role,
    {String suffix = ''}) {
  final sign = signForLongitude(lon);
  return StudioSlide(
    id: id,
    kind: SlideKind.placement,
    eyebrow: role,
    headline: '${sign.name} $body$suffix',
    caption: sign.line,
    glyph: sign.glyph,
    element: sign.element,
    footnote: sign.words,
  );
}

/// The slides for a template. [subjects] has one entry, or two for [StudioTemplate.us].
/// [comparison] is the CompareCharts result for [StudioTemplate.us].
List<StudioSlide> buildSlides(
  StudioTemplate t,
  List<StudioSubject> subjects, {
  required bool showBirthDetails,
  Map<String, dynamic>? comparison,
}) {
  final a = subjects.first;
  switch (t) {
    case StudioTemplate.bigThree:
      return [
        _cover('cover', '${a.possessive} Big Three', a, showBirthDetails),
        if (a.planetLon['Sun'] != null)
          _placement('sun', 'Sun', a.planetLon['Sun']!, 'THE CORE SELF'),
        if (a.planetLon['Moon'] != null)
          _placement('moon', 'Moon', a.planetLon['Moon']!, 'THE INNER WORLD'),
        if (a.ascendant != null)
          _placement('rising', 'Rising', a.ascendant!, 'THE FIRST IMPRESSION'),
        _outro('outro', "What's your Big Three?"),
      ];
    case StudioTemplate.loveAndDrive:
      return [
        _cover('cover', '${a.possessive} Love & Drive', a, showBirthDetails),
        if (a.planetLon['Venus'] != null)
          _placement('venus', 'Venus', a.planetLon['Venus']!, 'IN LOVE'),
        if (a.planetLon['Mars'] != null)
          _placement('mars', 'Mars', a.planetLon['Mars']!, 'IN PURSUIT'),
        _outro('outro', "Where's your Venus?"),
      ];
    case StudioTemplate.us:
      final b = subjects[1];
      final aspects = topCrossAspects(comparison, max: 3);
      return [
        StudioSlide(
          id: 'cover',
          kind: SlideKind.cover,
          eyebrow: 'COMPATIBILITY',
          headline: '${a.isSelf ? 'Me' : a.name} + ${b.isSelf ? 'me' : b.name}',
          caption: aspects.isEmpty
              ? 'Two charts, side by side'
              : 'The ${aspects.length} strongest links between our charts',
          element: 'water',
        ),
        for (final (i, x) in aspects.indexed)
          StudioSlide(
            id: 'aspect$i',
            kind: SlideKind.aspect,
            eyebrow: kAspectWords[x.aspect]?.$1.toUpperCase() ?? x.aspect.toUpperCase(),
            headline: '${a.isSelf ? 'My' : _poss(a.name)} ${x.bodyA}\n${kAspectWords[x.aspect]?.$2 ?? '·'}\n${b.isSelf ? 'my' : _poss(b.name)} ${x.bodyB}',
            caption: kAspectWords[x.aspect]?.$3 ?? '',
            element: kAspectWords[x.aspect]?.$4 ?? 'air',
            footnote: 'within ${x.orb.toStringAsFixed(1)}°',
          ),
        _outro('outro', 'Who should we compare next?'),
      ];
  }
}

String _poss(String n) => n.endsWith('s') ? "$n'" : "$n's";

/// Aspect name -> (plain name, symbol, what it feels like, accent).
const Map<String, (String, String, String, String)> kAspectWords = {
  'Conjunction': ('Fused', '☌', 'Merged energy: you amplify each other.', 'fire'),
  'Trine': ('Easy flow', '△', 'Natural harmony, no effort needed.', 'water'),
  'Sextile': ('Friendly spark', '⚹', 'An easy opening you both have to take.', 'air'),
  'Square': ('Sparks & friction', '□', 'Tension that pushes you both to grow.', 'fire'),
  'Opposition': ('Magnetic pull', '☍', 'Opposites that attract, and balance.', 'earth'),
};

class CrossAspectPick {
  final String bodyA, bodyB, aspect;
  final double orb;
  const CrossAspectPick(this.bodyA, this.bodyB, this.aspect, this.orb);
}

/// The tightest major aspects between the two charts, personal planets first.
List<CrossAspectPick> topCrossAspects(Map<String, dynamic>? comparison,
    {int max = 3}) {
  const personal = {'Sun', 'Moon', 'Mercury', 'Venus', 'Mars'};
  final raw = (comparison?['crossAspects'] as List?) ?? const [];
  final picks = <CrossAspectPick>[
    for (final e in raw.whereType<Map>())
      if (kAspectWords.containsKey(e['aspectName']) && e['certain'] != false)
        CrossAspectPick(
          '${e['bodyA']}',
          '${e['bodyB']}',
          '${e['aspectName']}',
          ((e['orbDeg'] as num?) ?? 99).toDouble().abs(),
        ),
  ];
  double score(CrossAspectPick p) =>
      p.orb -
      (personal.contains(p.bodyA) ? 2 : 0) -
      (personal.contains(p.bodyB) ? 2 : 0);
  picks.sort((x, y) => score(x).compareTo(score(y)));
  return picks.take(max).toList();
}

/// A ready-to-paste post caption.
String suggestedPostCaption(
    StudioTemplate t, List<StudioSubject> subjects, List<StudioSlide> slides) {
  final placements = slides
      .where((s) => s.kind == SlideKind.placement)
      .map((s) => s.headline)
      .join(', ');
  final who = subjects.first.isSelf ? 'My' : subjects.first.possessive;
  final tags = switch (t) {
    StudioTemplate.bigThree => '#astrology #bigthree #birthchart',
    StudioTemplate.loveAndDrive => '#astrology #venus #mars',
    StudioTemplate.us => '#astrology #synastry #compatibility',
  };
  final body = t == StudioTemplate.us
      ? '${slides.first.headline}: our chart compatibility'
      : '$who ${t.title}: $placements';
  return '$body ✨\n\nMade with PARABOLA $tags';
}
