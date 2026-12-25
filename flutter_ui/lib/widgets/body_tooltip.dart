import 'package:flutter/material.dart';

import '../data/zodiac_kb_catalog.dart';
import '../icons/parabola_icons.dart';
import '../l10n/astro_names.dart';
import '../l10n/locale_format.dart';
import '../l10n/parabola_l10n.dart';
import '../screens/chart_wheel_painter.dart'
    show kAspectGlyphs, formatChartDegreeLabel;
import '../theme.dart';
import '../utils/astro_symbols.dart';
import 'astro_info_tooltip.dart'
    show knowledgeSlugForBodyName, knowledgeSlugForAspectName;
import 'knowledgebase_sheet.dart';
import '../design_tokens.dart';

/// A body on the wheel, as the tooltip reads it.
class BodyTooltipData {
  final String name;
  final double lon;
  final double? speedLon;

  /// 1..12, or null when the chart has no houses.
  final int? house;

  /// The chart's aspects: maps with bodyA, bodyB, aspectName (or type), orbDeg (or orb).
  final List<Map<String, dynamic>> aspects;

  /// The core's essential dignity ("Domicile", "Exaltation & ...", ...), or null.
  final String? dignity;

  /// Jaimini chara-karaka role ("AK" … "DK"), or null.
  final String? karaka;

  /// The constellation a body of the actual sky stands in; it has no sign then.
  final String? constellation;

  const BodyTooltipData({
    required this.name,
    required this.lon,
    this.speedLon,
    this.house,
    this.aspects = const [],
    this.dignity,
    this.karaka,
    this.constellation,
  });

  factory BodyTooltipData.fromPlanet(
    Map<String, dynamic> p, {
    List<Map<String, dynamic>> aspects = const [],
    bool hasHouses = true,
    String? karaka,
  }) => BodyTooltipData(
    karaka: karaka,
    name: (p['name'] as String?) ?? '',
    lon: (p['lon'] as num?)?.toDouble() ?? 0,
    speedLon: (p['speedLon'] as num?)?.toDouble(),
    house: hasHouses ? (p['house'] as num?)?.toInt() : null,
    aspects: aspects,
    dignity: p['dignity'] as String?,
    constellation: (p['constellation'] as Map?)?['name'] as String?,
  );

  ZodiacSignKbMeta get sign =>
      kZodiacSignKbCatalog[(((lon % 360) + 360) % 360 ~/ 30) % 12];
  bool get retrograde => (speedLon ?? 0) < 0;
}

OverlayEntry? _openTooltip;

/// Shows [data]'s tooltip next to [anchor] (global coordinates). It does not
/// block the page: a tap elsewhere closes it and still reaches what was tapped.
void showBodyTooltip(
  BuildContext context,
  BodyTooltipData data, {
  required Rect anchor,
  bool aspectLinesShown = true,
  ValueChanged<bool>? onAspectLinesChanged,
}) {
  hideBodyTooltip();
  final overlay = Overlay.of(context, rootOverlay: true);
  late final OverlayEntry entry;
  entry = OverlayEntry(
    builder: (ctx) {
      final screen = MediaQuery.sizeOf(ctx);
      final pad = MediaQuery.paddingOf(ctx);
      const w = 340.0;
      // On phones, leave room to see the inspector below the wheel.
      final maxH = (screen.height * (screen.width < 600 ? 0.55 : 1.0) -
              pad.vertical -
              24)
          .clamp(200.0, 560.0);
      final width = w.clamp(0.0, screen.width - 16);
      // Beside the glyph where there is room, else centred under it.
      var left = anchor.right + 10;
      if (left + width > screen.width - 8) left = anchor.left - 10 - width;
      if (left < 8) {
        left = (anchor.center.dx - width / 2).clamp(8.0, screen.width - width - 8);
      }
      final top = (anchor.center.dy - 120).clamp(
        pad.top + 8,
        screen.height - pad.bottom - maxH - 8,
      );
      return Positioned(
        left: left,
        top: top,
        width: width,
        child: TapRegion(
          onTapOutside: (_) => hideBodyTooltip(),
          child: ConstrainedBox(
            constraints: BoxConstraints(maxHeight: maxH),
            child: BodyTooltipCard(
              data: data,
              onClose: hideBodyTooltip,
              aspectLinesShown: aspectLinesShown,
              onAspectLinesChanged: onAspectLinesChanged,
            ),
          ),
        ),
      );
    },
  );
  _openTooltip = entry;
  overlay.insert(entry);
}

void hideBodyTooltip() {
  final e = _openTooltip;
  _openTooltip = null;
  if (e != null && e.mounted) e.remove();
}

sealed class _Page {
  const _Page();
  String get crumb;
}

class _BodyPage extends _Page {
  final BodyTooltipData data;
  const _BodyPage(this.data);
  @override
  String get crumb => data.name;
}

class _ArticlePage extends _Page {
  final String slug;
  final String title;
  const _ArticlePage(this.slug, this.title);
  @override
  String get crumb => title;
}

class _TagPage extends _Page {
  final String tag;
  const _TagPage(this.tag);
  @override
  String get crumb => '#$tag';
}

/// The tooltip: symbol, photo, knowledge excerpts and what the body's sign,
/// house and aspects mean here. Every tag opens the next page in place, with
/// a trail back, so one question leads to the next.
class BodyTooltipCard extends StatefulWidget {
  final BodyTooltipData data;
  final VoidCallback onClose;
  final bool aspectLinesShown;

  /// Turns this body's aspect lines on the wheel on or off; null hides the switch.
  final ValueChanged<bool>? onAspectLinesChanged;
  const BodyTooltipCard({
    super.key,
    required this.data,
    required this.onClose,
    this.aspectLinesShown = true,
    this.onAspectLinesChanged,
  });

  @override
  State<BodyTooltipCard> createState() => _BodyTooltipCardState();
}

class _BodyTooltipCardState extends State<BodyTooltipCard> {
  late final List<_Page> _trail = [_BodyPage(widget.data)];
  late bool _aspectLinesShown = widget.aspectLinesShown;

  AppLocalizations get _l => l10nOf(context);

  void _push(_Page p) => setState(() => _trail.add(p));
  void _openSlug(String slug) {
    final a = resolveKnowledgeArticle(slug);
    if (a == null) return;
    _push(_ArticlePage(slug, _shortTitle(a)));
  }

  static String _shortTitle(Map<String, dynamic> a) {
    final t = ((a['title'] as String?) ?? '').trim();
    final cut = t.indexOf(RegExp(r' [(—•]'));
    return cut > 0 ? t.substring(0, cut) : t;
  }

  @override
  Widget build(BuildContext context) {
    final page = _trail.last;
    return Material(
      key: const Key('body_tooltip'),
      color: AppTheme.surface,
      elevation: 12,
      shadowColor: Colors.black54,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(16),
        side: BorderSide(color: AppTheme.primary.withValues(alpha: 0.35)),
      ),
      clipBehavior: Clip.antiAlias,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          _trailBar(),
          Flexible(
            child: SingleChildScrollView(
              key: ValueKey(_trail.length),
              padding: const EdgeInsets.fromLTRB(14, 4, 14, 14),
              child: switch (page) {
                _BodyPage(:final data) => _bodyPage(data),
                _ArticlePage(:final slug) => _articlePage(slug),
                _TagPage(:final tag) => _tagPage(tag),
              },
            ),
          ),
        ],
      ),
    );
  }

  Widget _trailBar() {
    final muted = TextStyle(color: AppTheme.textMuted, fontSize: 12);
    return Padding(
      padding: const EdgeInsets.fromLTRB(4, 2, 2, 0),
      child: Row(
        children: [
          if (_trail.length > 1)
            IconButton(
              key: const Key('body_tooltip_back'),
              tooltip: _l.actionBack,
              icon: const Icon(PIcons.arrow_back_rounded, size: 18),
              onPressed: () => setState(_trail.removeLast),
            )
          else
            const SizedBox(width: 10),
          Expanded(
            child: SingleChildScrollView(
              scrollDirection: Axis.horizontal,
              reverse: true,
              child: Row(
                children: [
                  for (var i = 0; i < _trail.length; i++) ...[
                    if (i > 0) Text('  ›  ', style: muted),
                    InkWell(
                      key: Key('body_tooltip_crumb_$i'),
                      onTap: i == _trail.length - 1
                          ? null
                          : () => setState(
                              () => _trail.removeRange(i + 1, _trail.length),
                            ),
                      child: Text(
                        _trail[i] is _BodyPage ? localizeAstroName(_l, _trail[i].crumb) : _trail[i].crumb,
                        style: i == _trail.length - 1
                            ? muted.copyWith(
                                color: AppTheme.text,
                                fontWeight: FontWeight.w600,
                              )
                            : muted,
                      ),
                    ),
                  ],
                ],
              ),
            ),
          ),
          IconButton(
            key: const Key('body_tooltip_close'),
            tooltip: _l.actionClose,
            icon: const Icon(PIcons.close_rounded, size: 18),
            onPressed: widget.onClose,
          ),
        ],
      ),
    );
  }

  Widget _heading(String text) => Padding(
    padding: const EdgeInsets.only(top: 14, bottom: 6),
    child: Text(
      text.toUpperCase(),
      style: TextStyle(
        color: AppTheme.secondary,
        fontSize: 10.5,
        fontWeight: FontWeight.w800,
        letterSpacing: 1.0,
      ),
    ),
  );

  Widget _photo(Map<String, dynamic>? a) {
    final img = a?['imageAsset'] as String?;
    if (img == null || img.isEmpty) return const SizedBox.shrink();
    final credit = (a?['nasaCredit'] as String?) ?? '';
    return Padding(
      padding: const EdgeInsets.only(top: 10),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          ClipRRect(
            borderRadius: BorderRadius.circular(10),
            child: AspectRatio(
              aspectRatio: 16 / 9,
              child: Image.asset(
                img,
                fit: BoxFit.cover,
                cacheWidth: 1280,
                semanticLabel: _l.chartPhotoOf(_shortTitle(a!)),
                errorBuilder: (_, _, _) => const SizedBox.shrink(),
              ),
            ),
          ),
          if (credit.isNotEmpty)
            Padding(
              padding: const EdgeInsets.only(top: 3),
              child: Text(
                credit,
                style: TextStyle(color: AppTheme.textMuted, fontSize: 10),
              ),
            ),
        ],
      ),
    );
  }

  /// Factoids from the reader's active tradition lenses, as short excerpts.
  Widget _excerpts(Map<String, dynamic>? a, {int max = 3}) {
    final lenses = AppThemeController.instance.knowledgeLenses;
    final facts = asMapList(a?['factoids'])
        .where(
          (f) =>
              lenses.isLensActive((f['tradition'] as String?) ?? 'astronomy'),
        )
        .take(max)
        .toList();
    if (facts.isEmpty) {
      final text = _firstSentences((a?['astrology'] as String?) ?? '', 2);
      return text.isEmpty ? const SizedBox.shrink() : _para(text);
    }
    return Column(
      children: [
        for (final f in facts) KnowledgeFactoidCard(factoid: f, compact: true),
      ],
    );
  }

  Widget _para(String text) => Padding(
    padding: const EdgeInsets.only(bottom: 4),
    child: Text(
      text,
      style: TextStyle(color: AppTheme.text, fontSize: 13, height: 1.35),
    ),
  );

  static String _firstSentences(String text, int n) {
    final parts = text.trim().split(RegExp(r'(?<=[.!?])\s+'));
    return parts.take(n).join(' ');
  }

  /// A tappable knowledge tag: opens [slug], or lists articles for [tag].
  Widget _tag(String label, {String? slug, String? tag, String? keySuffix}) =>
      ActionChip(
        key: Key('body_tooltip_tag_${keySuffix ?? slug ?? tag}'),
        label: Text(
          label,
          style: const TextStyle(fontFamily: 'AstroSymbols', fontSize: 12),
        ),
        visualDensity: AppDensity.compact,
        materialTapTargetSize: MaterialTapTargetSize.padded,
        onPressed: () => slug != null ? _openSlug(slug) : _push(_TagPage(tag!)),
      );

  Widget _tags(Map<String, dynamic>? a) {
    final keywords = ((a?['keywords'] as List?) ?? const [])
        .map((e) => '$e')
        .toList();
    final related = ((a?['relatedSlugs'] as List?) ?? const [])
        .map((e) => '$e')
        .toList();
    if (keywords.isEmpty && related.isEmpty) return const SizedBox.shrink();
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        _heading(_l.chartGoDeeper),
        Wrap(
          spacing: 6,
          runSpacing: 2,
          children: [
            for (final s in related)
              if (resolveKnowledgeArticle(s) case final r?)
                _tag(_shortTitle(r), slug: s),
            for (final k in keywords) _tag('#$k', tag: k),
          ],
        ),
      ],
    );
  }

  Widget _openFull(String slug) => Align(
    alignment: Alignment.centerRight,
    child: TextButton.icon(
      key: const Key('body_tooltip_open_article'),
      onPressed: () {
        widget.onClose();
        showKnowledgebaseArticleSheet(context, slug: slug);
      },
      icon: const Icon(PIcons.menu_book_rounded, size: 15),
      label: Text(_l.chartFullArticle),
    ),
  );

  Widget _bodyPage(BodyTooltipData d) {
    final slug = knowledgeSlugForBodyName(d.name);
    final a = resolveKnowledgeArticle(slug);
    final sign = d.sign;
    final house = d.house != null && d.house! >= 1 && d.house! <= 12
        ? kHouseKbCatalog[d.house! - 1]
        : null;
    final mine =
        [
          for (final asp in d.aspects)
            if (asp['bodyA'] == d.name || asp['bodyB'] == d.name) asp,
        ]..sort(
          (x, y) => (_orbOf(x) ?? 99).abs().compareTo((_orbOf(y) ?? 99).abs()),
        );
    final l = _l;
    final en = l.localeName.startsWith('en');
    final name = localizeAstroName(l, d.name);
    final signName = localizeAstroName(l, sign.name);
    final houseOrdinal = house == null ? '' : (en ? house.ordinal : '${d.house}');
    final position = [
      formatChartDegreeLabel(d.lon, includeSignGlyph: true, absolute: d.constellation != null),
      d.constellation ?? signName,
      if (house != null) l.chartHouseOrdinal(houseOrdinal),
      if (d.retrograde) '℞ ${l.chartRetrogradeWord}',
    ].join(' · ');

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          children: [
            Text(
              bodyGlyph(d.name),
              semanticsLabel: '',
              style: TextStyle(
                fontFamily: 'AstroSymbols',
                fontSize: 34,
                color: AppTheme.primary,
                height: 1,
              ),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    name,
                    style: TextStyle(
                      color: AppTheme.text,
                      fontSize: 18,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                  Text(
                    position,
                    style: TextStyle(
                      color: AppTheme.textMuted,
                      fontSize: 12.5,
                      fontFamily: 'AstroSymbols',
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
        _photo(a),
        if (a != null) ...[_heading(l.chartWhatItMeans), _excerpts(a)],
        _heading(l.chartInThisChart),
        if (d.constellation case final c?)
          _placement(l.skyBodyIn(name, c), l.chartActualSkyNotDefined, const SizedBox.shrink())
        else
        _placement(
          '${sign.glyph} ${l.chartInSign(signName)}',
          _signLine(l, name, sign, d.dignity),
          _tag('${sign.glyph} $signName', slug: sign.slugUri),
        ),
        if (house != null)
          _placement(
            l.chartInHouseOrdinal(houseOrdinal),
            '${house.angularity}. ${_firstSentences(house.overview, 1)}',
            _tag(l.chartHouseN(house.roman), slug: house.slugUri),
          ),
        if (kKarakaRoles[d.karaka] case final k?)
          _placement(
            l.chartJaiminiKaraka,
            l.chartKarakaSentence(name, k.name, '${d.karaka}', k.meaning),
            _tag(k.name, slug: k.slug),
          ),
        if (mine.isNotEmpty)
          _placement(
            l.inspectorAspectsHeading,
            l.chartBodyAspectsIntro(name),
            Wrap(
              spacing: 6,
              runSpacing: 2,
              children: [
                for (final asp in mine.take(8))
                  () {
                    final other = asp['bodyA'] == d.name
                        ? asp['bodyB'] as String
                        : asp['bodyA'] as String;
                    final type = ((asp['aspectName'] ?? asp['type']) as String?) ?? '';
                    final orbVal = _orbOf(asp);
                    // No orb in the data: show none rather than a fake exact 0.0°.
                    final orb = orbVal == null ? '' : ' ${formatDecimal(orbVal.abs(), 1)}°';
                    return _tag(
                      '${kAspectGlyphs[type] ?? localizeAstroName(l, type)} ${bodyGlyph(other)} ${localizeAstroName(l, other)}$orb',
                      slug: knowledgeSlugForAspectName(type),
                      keySuffix: 'aspect_$other',
                    );
                  }(),
              ],
            ),
          ),
        if (widget.onAspectLinesChanged case final onChanged?)
          SwitchListTile.adaptive(
            key: const Key('body_tooltip_aspect_lines'),
            dense: true,
            contentPadding: EdgeInsets.zero,
            title: Text(l.chartShowBodyAspectLines(name)),
            value: _aspectLinesShown,
            onChanged: (v) {
              setState(() => _aspectLinesShown = v);
              onChanged(v);
            },
          ),
        if (a != null) ...[_tags(a), _openFull(slug)],
      ],
    );
  }

  /// Element, modality, rulership and the body's dignity in [sign].
  static String _signLine(AppLocalizations l, String body, ZodiacSignKbMeta sign, String? coreDignity) {
    String n(String s) => localizeAstroName(l, s);
    // "Domicile & Exaltation" reads as domicile, "Detriment & Fall" as detriment.
    final dignity = switch (coreDignity?.split(' & ').first) {
      'Domicile' => l.chartDignityDomicile(body),
      'Exaltation' => l.chartDignityExaltation(body),
      'Detriment' => l.chartDignityDetriment(body),
      'Fall' => l.chartDignityFall(body),
      _ => l.chartDignityPeregrine(body, n(sign.name), n(sign.traditionalRuler)),
    };
    final modality = sign.modality.split(' ').first;
    final element = switch (sign.element) {
      'Fire' => l.chartElementFire,
      'Earth' => l.chartElementEarth,
      'Air' => l.chartElementAir,
      'Water' => l.chartElementWater,
      final e => e,
    };
    final mode = switch (modality) {
      'Cardinal' => l.chartModalityCardinal,
      'Fixed' => l.chartModalityFixed,
      'Mutable' => l.chartModalityMutable,
      final m => m,
    };
    final ruler = sign.modernRuler != null
        ? l.chartRuledByModern(n(sign.traditionalRuler), n(sign.modernRuler!))
        : l.chartRuledBy(n(sign.traditionalRuler));
    return '$element · $mode · $ruler. $dignity';
  }

  Widget _placement(String title, String text, Widget tags) => Padding(
    padding: const EdgeInsets.only(bottom: 10),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          title,
          style: TextStyle(
            color: AppTheme.text,
            fontWeight: FontWeight.w700,
            fontSize: 13.5,
            fontFamily: 'AstroSymbols',
          ),
        ),
        const SizedBox(height: 2),
        Text(
          text,
          style: TextStyle(
            color: AppTheme.textMuted,
            fontSize: 12.5,
            height: 1.35,
          ),
        ),
        const SizedBox(height: 4),
        tags,
      ],
    ),
  );

  Widget _articlePage(String slug) {
    final a = resolveKnowledgeArticle(slug);
    if (a == null) return _para(_l.chartArticleUnavailable);
    final symbol = (a['symbol'] as String?) ?? '';
    final subtitle = (a['subtitle'] as String?) ?? '';
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          children: [
            if (symbol.isNotEmpty) ...[
              Text(
                symbol,
                style: TextStyle(
                  fontFamily: 'AstroSymbols',
                  fontSize: 28,
                  color: AppTheme.primary,
                  height: 1,
                ),
              ),
              const SizedBox(width: 10),
            ],
            Expanded(
              child: Text(
                (a['title'] as String?) ?? '',
                style: TextStyle(
                  color: AppTheme.text,
                  fontSize: 16,
                  fontWeight: FontWeight.w700,
                ),
              ),
            ),
          ],
        ),
        if (subtitle.isNotEmpty)
          Padding(
            padding: const EdgeInsets.only(top: 4),
            child: Text(
              subtitle,
              style: TextStyle(color: AppTheme.textMuted, fontSize: 12),
            ),
          ),
        _photo(a),
        _heading(_l.chartKeyIdeas),
        _excerpts(a),
        _tags(a),
        _openFull(slug),
      ],
    );
  }

  Widget _tagPage(String tag) {
    final items = resolveKnowledgeCatalog(search: tag);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text(
          '#$tag',
          style: TextStyle(
            color: AppTheme.text,
            fontSize: 16,
            fontWeight: FontWeight.w700,
          ),
        ),
        const SizedBox(height: 4),
        Text(
          items.isEmpty
              ? _l.chartTagEmpty
              : _l.chartTagArticles,
          style: TextStyle(color: AppTheme.textMuted, fontSize: 12),
        ),
        const SizedBox(height: 6),
        for (final it in items.take(20))
          ListTile(
            key: Key('body_tooltip_result_${it['slug']}'),
            dense: true,
            contentPadding: EdgeInsets.zero,
            leading: Text(
              (it['symbol'] as String?) ?? '•',
              style: TextStyle(
                fontFamily: 'AstroSymbols',
                fontSize: 18,
                color: AppTheme.primary,
              ),
            ),
            title: Text(
              _shortTitle(it),
              style: TextStyle(color: AppTheme.text, fontSize: 13),
            ),
            subtitle: (it['subtitle'] as String?)?.isNotEmpty == true
                ? Text(
                    it['subtitle'] as String,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(color: AppTheme.textMuted, fontSize: 11),
                  )
                : null,
            onTap: () =>
                _push(_ArticlePage(it['slug'] as String, _shortTitle(it))),
          ),
      ],
    );
  }
}

/// The core sends `orbDeg`; older callers and fixtures use `orb`.
num? _orbOf(Map<String, dynamic> asp) => (asp['orbDeg'] ?? asp['orb']) as num?;

/// Jaimini chara karakas, highest degree first; slugs match the core's knowledge base.
const Map<String, ({String name, String meaning, String slug})> kKarakaRoles = {
  'AK': (name: 'Atmakaraka', meaning: 'the soul and the self, king of the chart.', slug: 'kb://traditions/karaka-atmakaraka'),
  'AmK': (name: 'Amatyakaraka', meaning: 'career, counsel and livelihood.', slug: 'kb://traditions/karaka-amatyakaraka'),
  'BK': (name: 'Bhratrikaraka', meaning: 'siblings and courage.', slug: 'kb://traditions/karaka-bhratrikaraka'),
  'MK': (name: 'Matrikaraka', meaning: 'mother, home and education.', slug: 'kb://traditions/karaka-matrikaraka'),
  'PiK': (name: 'Pitrikaraka', meaning: 'the father.', slug: 'kb://traditions/karaka-pitrikaraka'),
  'PK': (name: 'Putrakaraka', meaning: 'children, creativity and students.', slug: 'kb://traditions/karaka-putrakaraka'),
  'GK': (name: 'Gnatikaraka', meaning: 'relatives, rivals and obstacles.', slug: 'kb://traditions/karaka-gnatikaraka'),
  'DK': (name: 'Darakaraka', meaning: 'the spouse and partners.', slug: 'kb://traditions/karaka-darakaraka'),
};
