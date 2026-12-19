import '../services/suggestion_service.dart';
import 'package:flutter/material.dart';

import '../data/zodiac_kb_catalog.dart';
import '../ffi_bridge.dart';
import '../services/platform_service.dart';
import '../theme.dart';
import 'ios_chrome.dart';
import 'knowledgebase_sheet.dart';
import 'nakshatra_pictograms.dart';
import '../icons/parabola_icons.dart';
import '../l10n/astro_names.dart';
import '../l10n/locale_format.dart';
import '../l10n/parabola_l10n.dart';
import '../design_tokens.dart';
import 'button_ink_well.dart';

List<Map<String, dynamic>> _extractActiveLensFactoids(
    Map<String, dynamic>? article) {
  final cfg = AppThemeController.instance.knowledgeLenses;
  return asMapList(article?['factoids'])
      .where((m) => cfg.isLensActive((m['tradition'] as String?) ?? 'astronomy'))
      .toList();
}

Widget _buildTooltipFactoidSection(
  BuildContext ctx,
  BuildContext openerContext,
  List<Map<String, dynamic>> factoids,
) {
  return Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      const SizedBox(height: 10),
      Row(
        children: [
          Expanded(
            child: Text(
              l10nOf(ctx).kbTraditionLensesTitle.toUpperCase(),
              style: TextStyle(
                color: AppTheme.secondary,
                fontSize: 10.5,
                fontWeight: FontWeight.w800,
                letterSpacing: 1.0,
              ),
            ),
          ),
          ButtonInkWell(
            onTap: () {
              Navigator.pop(ctx);
              showTraditionLensesSheet(openerContext);
            },
            borderRadius: BorderRadius.circular(6),
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
              child: Text(
                l10nOf(ctx).chartCustomizeLenses,
                style: TextStyle(
                  color: AppTheme.primaryText,
                  fontSize: 10.5,
                  fontWeight: FontWeight.w700,
                ),
              ),
            ),
          ),
        ],
      ),
      if (factoids.isEmpty)
        Padding(
          padding: const EdgeInsets.only(top: 4),
          child: Text(
            l10nOf(ctx).chartNoLensNotes,
            style: TextStyle(color: AppTheme.textMuted, fontSize: 11),
          ),
        )
      else ...[
        const SizedBox(height: 5),
        for (final f in factoids.take(3))
          KnowledgeFactoidCard(factoid: f, compact: true),
      ],
    ],
  );
}

String _stripRingSuffix(String raw) {
  final trimmed = raw.trim();
  final idx = trimmed.indexOf(' (');
  if (idx > 0 && trimmed.endsWith(')')) {
    return trimmed.substring(0, idx).trim();
  }
  return trimmed;
}

String knowledgeSlugForBodyName(String bodyName) {
  final key = _stripRingSuffix(bodyName).toLowerCase();
  switch (key) {
    case 'sun':
      return 'kb://bodies/sun';
    case 'moon':
      return 'kb://bodies/moon';
    case 'mercury':
      return 'kb://bodies/mercury';
    case 'venus':
      return 'kb://bodies/venus';
    case 'earth':
      return 'kb://bodies/earth';
    case 'mars':
      return 'kb://bodies/mars';
    case 'jupiter':
      return 'kb://bodies/jupiter';
    case 'saturn':
      return 'kb://bodies/saturn';
    case 'uranus':
      return 'kb://bodies/uranus';
    case 'neptune':
      return 'kb://bodies/neptune';
    case 'pluto':
      return 'kb://bodies/pluto';
    case 'chiron':
      return 'kb://bodies/chiron';
    case 'mean node':
    case 'true node':
    case 'north node':
    case 'south node':
      return 'kb://bodies/lunar-nodes';
    case 'lilith':
    case 'mean apogee':
      return 'kb://astronomy/perigee-apogee-apsides';
    default:
      return 'kb://astronomy/planetary-phases-and-seasons';
  }
}

String knowledgeSlugForAspectName(String aspectName) {
  final key = aspectName.trim().toLowerCase();
  if (key.contains('conjunct')) return 'kb://aspects/conjunction';
  if (key.contains('oppos')) return 'kb://aspects/opposition';
  if (key.contains('square')) return 'kb://aspects/square';
  if (key.contains('trine')) return 'kb://aspects/trine';
  if (key.contains('sextile') && !key.contains('semi')) {
    return 'kb://aspects/sextile';
  }
  if (key.contains('semisextile')) return 'kb://aspects/semisextile';
  if (key.contains('semisquare')) return 'kb://aspects/semisquare';
  if (key.contains('sesqui')) return 'kb://aspects/sesquiquadrate';
  if (key.contains('biquint')) return 'kb://aspects/biquintile';
  if (key.contains('quintile')) return 'kb://aspects/quintile';
  if (key.contains('quincunx') || key.contains('inconj')) {
    return 'kb://aspects/quincunx';
  }
  return 'kb://aspects/custom-harmonic';
}

typedef _TransitKbRule = ({
  String? pairA,
  String? pairB,
  String? aspectSub,
  List<String> headAny,
  String? catEq,
  String label,
  String slug,
  IconData icon,
});

const List<_TransitKbRule> _kPreNodeTransitRules = [
  (
    pairA: 'saturn',
    pairB: 'saturn',
    aspectSub: 'conjunct',
    headAny: ['saturn return'],
    catEq: null,
    label: 'Saturn Return',
    slug: 'kb://transits/saturn-return',
    icon: PIcons.track_changes_rounded,
  ),
  (
    pairA: 'saturn',
    pairB: 'saturn',
    aspectSub: 'oppos',
    headAny: ['saturn opposition'],
    catEq: null,
    label: 'Saturn Opposition',
    slug: 'kb://transits/saturn-opposition',
    icon: PIcons.track_changes_rounded,
  ),
  (
    pairA: 'saturn',
    pairB: 'saturn',
    aspectSub: 'square',
    headAny: ['saturn square'],
    catEq: null,
    label: 'Saturn Square',
    slug: 'kb://transits/saturn-square',
    icon: PIcons.track_changes_rounded,
  ),
  (
    pairA: 'jupiter',
    pairB: 'jupiter',
    aspectSub: 'conjunct',
    headAny: ['jupiter return'],
    catEq: null,
    label: 'Jupiter Return',
    slug: 'kb://transits/jupiter-return',
    icon: PIcons.track_changes_rounded,
  ),
  (
    pairA: 'uranus',
    pairB: 'uranus',
    aspectSub: 'oppos',
    headAny: ['uranus opposition'],
    catEq: null,
    label: 'Uranus Opposition',
    slug: 'kb://transits/uranus-opposition',
    icon: PIcons.track_changes_rounded,
  ),
  (
    pairA: 'chiron',
    pairB: 'chiron',
    aspectSub: 'conjunct',
    headAny: ['chiron return'],
    catEq: null,
    label: 'Chiron Return',
    slug: 'kb://transits/chiron-return',
    icon: PIcons.track_changes_rounded,
  ),
  (
    pairA: 'mars',
    pairB: 'mars',
    aspectSub: 'conjunct',
    headAny: ['mars return'],
    catEq: null,
    label: 'Mars Return',
    slug: 'kb://transits/mars-return',
    icon: PIcons.track_changes_rounded,
  ),
  (
    pairA: 'sun',
    pairB: 'sun',
    aspectSub: 'conjunct',
    headAny: ['solar return'],
    catEq: null,
    label: 'Solar Return',
    slug: 'kb://transits/solar-return',
    icon: PIcons.track_changes_rounded,
  ),
];

const List<_TransitKbRule> _kCycleTransitRules = [
  (
    pairA: 'jupiter',
    pairB: 'saturn',
    aspectSub: null,
    headAny: ['great conjunction'],
    catEq: null,
    label: 'Great Conjunction',
    slug: 'kb://cycles/great-conjunction',
    icon: PIcons.auto_awesome_motion_rounded,
  ),
  (
    pairA: 'saturn',
    pairB: 'pluto',
    aspectSub: null,
    headAny: ['saturn-pluto'],
    catEq: null,
    label: 'Saturn-Pluto Cycle',
    slug: 'kb://cycles/saturn-pluto',
    icon: PIcons.auto_awesome_motion_rounded,
  ),
  (
    pairA: 'uranus',
    pairB: 'pluto',
    aspectSub: null,
    headAny: ['uranus-pluto'],
    catEq: null,
    label: 'Uranus-Pluto Cycle',
    slug: 'kb://cycles/uranus-pluto',
    icon: PIcons.auto_awesome_motion_rounded,
  ),
  (
    pairA: null,
    pairB: null,
    aspectSub: null,
    headAny: ['outer triple', 'triple conjunction'],
    catEq: null,
    label: 'Outer Triple Cycle',
    slug: 'kb://cycles/outer-triple',
    icon: PIcons.auto_awesome_motion_rounded,
  ),
  (
    pairA: null,
    pairB: null,
    aspectSub: null,
    headAny: ['retrograde', 'station'],
    catEq: 'station',
    label: 'Retrograde Cycles',
    slug: 'kb://astronomy/retrograde-and-synodic-cycles',
    icon: PIcons.replay_rounded,
  ),
];

const List<_TransitKbRule> _kPostLunationTransitRules = [
  (
    pairA: null,
    pairB: null,
    aspectSub: null,
    headAny: ['solstice', 'equinox', 'ingress'],
    catEq: 'ingress',
    label: 'Equinoxes & Precession',
    slug: 'kb://astronomy/equinoxes-solstices-precession',
    icon: PIcons.public_rounded,
  ),
  (
    pairA: null,
    pairB: null,
    aspectSub: null,
    headAny: ['perigee', 'apogee', 'supermoon'],
    catEq: null,
    label: 'Perigee & Apsides',
    slug: 'kb://astronomy/perigee-apogee-apsides',
    icon: PIcons.track_changes_rounded,
  ),
];

/// Resolves curated Knowledgebase deep-link targets for a transit, aspect, or chapter.
List<({String label, String slug, IconData icon})>
    resolveTransitKnowledgeLinks({
  String? bodyA,
  String? bodyB,
  String? aspectName,
  String? headline,
  String? category,
}) {
  final out = <({String label, String slug, IconData icon})>[];
  final seen = <String>{};

  void addLink(String label, String slug, IconData icon) {
    final cleanLabel = label.trim();
    if (cleanLabel.isEmpty || !seen.add(slug)) return;
    out.add((label: cleanLabel, slug: slug, icon: icon));
  }

  final cleanA = bodyA != null ? _stripRingSuffix(bodyA) : '';
  final cleanB = bodyB != null ? _stripRingSuffix(bodyB) : '';
  final aLow = cleanA.toLowerCase();
  final bLow = cleanB.toLowerCase();
  final aspLow = (aspectName ?? '').trim().toLowerCase();
  final headLow = (headline ?? '').trim().toLowerCase();
  final catLow = (category ?? '').trim().toLowerCase();

  bool hasPair(String x, String y) =>
      (aLow == x && bLow == y) || (aLow == y && bLow == x);

  void applyRules(List<_TransitKbRule> rules) {
    for (final r in rules) {
      final pairMatch = r.pairA != null &&
          hasPair(r.pairA!, r.pairB!) &&
          (r.aspectSub == null || aspLow.contains(r.aspectSub!));
      if (pairMatch ||
          r.headAny.any(headLow.contains) ||
          (r.catEq != null && catLow == r.catEq)) {
        addLink(r.label, r.slug, r.icon);
      }
    }
  }

  applyRules(_kPreNodeTransitRules);
  if ((aLow.contains('node') && bLow.contains('node') && aspLow.contains('oppos')) ||
      headLow.contains('nodal reversal')) {
    addLink('Nodal Reversal', 'kb://transits/nodal-reversal',
        PIcons.track_changes_rounded);
  } else if ((aLow.contains('node') && bLow.contains('node')) ||
      headLow.contains('nodal return')) {
    addLink('Nodal Return', 'kb://transits/nodal-return',
        PIcons.track_changes_rounded);
  }
  applyRules(_kCycleTransitRules);
  if (catLow == 'lunation' ||
      ['eclipse', 'full moon', 'new moon', 'syzygy'].any(headLow.contains)) {
    if (headLow.contains('eclipse')) {
      addLink('Eclipses', 'kb://lunations/eclipses', PIcons.brightness_2_rounded);
    } else if (headLow.contains('full moon')) {
      addLink('Full Moon', 'kb://lunations/full-moon',
          PIcons.brightness_3_rounded);
    } else if (headLow.contains('new moon')) {
      addLink(
          'New Moon', 'kb://lunations/new-moon', PIcons.brightness_1_outlined);
    } else {
      addLink('Syzygy Mechanics', 'kb://astronomy/syzygy', PIcons.toll_rounded);
    }
  }
  applyRules(_kPostLunationTransitRules);

  if (aspectName != null && aspectName.trim().isNotEmpty) {
    addLink(
      aspectName.trim(),
      knowledgeSlugForAspectName(aspectName),
      PIcons.hub_rounded,
    );
  }
  if (cleanA.isNotEmpty) {
    addLink(
      cleanA,
      knowledgeSlugForBodyName(cleanA),
      PIcons.auto_awesome_rounded,
    );
  }
  if (cleanB.isNotEmpty && cleanB.toLowerCase() != aLow) {
    addLink(
      cleanB,
      knowledgeSlugForBodyName(cleanB),
      PIcons.brightness_5_rounded,
    );
  }
  if (out.isEmpty) {
    addLink(
      'Planetary Cycles',
      'kb://astronomy/planetary-phases-and-seasons',
      PIcons.menu_book_rounded,
    );
  }
  return out;
}

Future<void> _showKbTooltipDialog({
  required BuildContext context,
  required Key dialogKey,
  required Widget leadingIcon,
  required String title,
  required TextStyle titleStyle,
  required Color accentColor,
  required double borderAlpha,
  required double maxWidth,
  required Map<String, dynamic>? article,
  required String openSlug,
  required List<Widget> Function(BuildContext ctx) buildBody,
  Widget Function(BuildContext ctx)? extraActionBuilder,
}) {
  final imgAsset = article?['imageAsset'] as String?;
  final nasaCredit = article?['nasaCredit'] as String?;
  final nasaUrl = article?['nasaUrl'] as String?;
  return showDialog<void>(
    context: context,
    builder: (ctx) => AlertDialog(
      key: dialogKey,
      backgroundColor: AppTheme.surface,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(18),
        side: BorderSide(color: accentColor.withValues(alpha: borderAlpha)),
      ),
      titlePadding: const EdgeInsets.fromLTRB(18, 16, 14, 6),
      contentPadding: const EdgeInsets.fromLTRB(18, 6, 18, 10),
      title: Row(
        children: [
          leadingIcon,
          const SizedBox(width: 8),
          Expanded(child: Text(title, style: titleStyle)),
        ],
      ),
      content: ConstrainedBox(
        constraints: BoxConstraints(maxWidth: maxWidth),
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              if (imgAsset != null && imgAsset.isNotEmpty) ...[
                ClipRRect(
                  borderRadius: BorderRadius.circular(10),
                  child: AspectRatio(
                    aspectRatio: 16 / 9,
                    child: Image.asset(
                      imgAsset,
                      fit: BoxFit.cover,
                      cacheWidth: 1280,
                      errorBuilder: (_, _, _) => const SizedBox.shrink(),
                    ),
                  ),
                ),
                if (nasaCredit != null && nasaCredit.isNotEmpty)
                  Padding(
                    padding: const EdgeInsets.only(top: 4),
                    child: Text(
                      nasaCredit,
                      style: TextStyle(color: AppTheme.textMuted, fontSize: 10),
                    ),
                  ),
                const SizedBox(height: 10),
              ],
              ...buildBody(ctx),
            ],
          ),
        ),
      ),
      actions: [
        if (extraActionBuilder != null)
          extraActionBuilder(ctx)
        else if (nasaUrl != null && nasaUrl.isNotEmpty)
          TextButton.icon(
            onPressed: () =>
                ParabolaPlatformService.instance.openExternalUrl(nasaUrl),
            icon: const Icon(PIcons.open_in_new_rounded, size: 15),
            label: const Text('NASA'),
          ),
        TextButton(
          onPressed: () => Navigator.pop(ctx),
          child: Text(l10nOf(ctx).actionClose),
        ),
        ElevatedButton.icon(
          key: const Key('tooltip_open_kb_btn'),
          onPressed: () {
            Navigator.pop(ctx);
            showKnowledgebaseArticleSheet(context, slug: openSlug);
          },
          icon: const Icon(PIcons.menu_book_rounded, size: 15),
          label: Text(l10nOf(ctx).chartOpenArticle),
        ),
      ],
    ),
  );
}

/// Displays a rich transit / aspect tooltip dialog with NASA imagery, orb/motion telemetry,
/// and clickable Knowledgebase links.
Future<void> showTransitTooltipDialog(
  BuildContext context, {
  required String title,
  String? subtitle,
  String? bodyA,
  String? bodyB,
  String? aspectName,
  String? headline,
  String? category,
  double? orbDeg,
  bool? isApplying,
  String? dateDisplay,
  String? chartLabel,
  Color? accentColor,
}) {
  final links = resolveTransitKnowledgeLinks(
    bodyA: bodyA,
    bodyB: bodyB,
    aspectName: aspectName,
    headline: headline ?? title,
    category: category,
  );
  final primarySlug = links.first.slug;
  final article = resolveKnowledgeArticle(primarySlug);
  final color = accentColor ?? AppTheme.secondary;
  final astronomyText = (article?['astronomy'] as String?) ?? '';

  return _showKbTooltipDialog(
    context: context,
    dialogKey: const Key('transit_tooltip_dialog'),
    leadingIcon: Icon(links.first.icon, size: 20, color: color),
    title: title,
    titleStyle: TextStyle(
      color: AppTheme.text,
      fontSize: 16,
      fontWeight: FontWeight.w800,
      fontFamily: 'AstroSymbols',
    ),
    accentColor: color,
    borderAlpha: 0.45,
    maxWidth: 460,
    article: article,
    openSlug: primarySlug,
    buildBody: (ctx) => [
      Wrap(
        spacing: 6,
        runSpacing: 6,
        children: [
          if (dateDisplay != null && dateDisplay.isNotEmpty)
            _tooltipMetaPill(dateDisplay, AppTheme.textMuted),
          if (orbDeg != null)
            _tooltipMetaPill(l10nOf(ctx).chartOrbValue(formatDecimal(orbDeg, 2)), color),
          if (isApplying != null)
            _tooltipMetaPill(
              isApplying ? l10nOf(ctx).chartApplying : l10nOf(ctx).chartSeparating,
              isApplying ? AppTheme.success : AppTheme.textMuted,
            ),
          if (chartLabel != null && chartLabel.isNotEmpty)
            _tooltipMetaPill(chartLabel, AppTheme.primary),
        ],
      ),
      const SizedBox(height: 10),
      if (subtitle != null && subtitle.isNotEmpty) ...[
        Text(
          subtitle,
          style: TextStyle(
            color: AppTheme.text,
            fontSize: 13,
            fontWeight: FontWeight.w600,
            height: 1.4,
          ),
        ),
        const SizedBox(height: 6),
      ],
      if (astronomyText.isNotEmpty)
        Text(
          astronomyText,
          style: TextStyle(
            color: AppTheme.textMuted,
            fontSize: 12.5,
            height: 1.45,
          ),
        ),
      _buildTooltipFactoidSection(
        ctx,
        context,
        _extractActiveLensFactoids(article),
      ),
      const SizedBox(height: 12),
      Text(
        l10nOf(ctx).chartKbLinks,
        style: TextStyle(
          color: color,
          fontSize: 10.5,
          fontWeight: FontWeight.w800,
          letterSpacing: 1.0,
        ),
      ),
      const SizedBox(height: 6),
      Wrap(
        spacing: 6,
        runSpacing: 6,
        children: [
          for (var i = 0; i < links.length; i++)
            ActionChip(
              key: Key('transit_kb_link_$i'),
              visualDensity: AppDensity.compact,
              backgroundColor: color.withValues(alpha: 0.12),
              side: BorderSide(color: color.withValues(alpha: 0.45)),
              avatar: Icon(links[i].icon, size: 14, color: color),
              label: Text(
                '${links[i].label} →',
                style: TextStyle(
                  color: color,
                  fontSize: 11.5,
                  fontWeight: FontWeight.w700,
                  decoration: TextDecoration.underline,
                  decorationColor: color.withValues(alpha: 0.65),
                ),
              ),
              onPressed: () {
                Navigator.pop(ctx);
                showKnowledgebaseArticleSheet(context, slug: links[i].slug);
              },
            ),
        ],
      ),
    ],
  );
}

Widget _tooltipMetaPill(String text, Color color) => Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.14),
        borderRadius: BorderRadius.circular(8),
        border: Border.all(color: color.withValues(alpha: 0.4)),
      ),
      child: Text(
        text,
        style: TextStyle(
          color: color,
          fontSize: 10.5,
          fontWeight: FontWeight.w700,
        ),
      ),
    );

/// Prominent interactive transit/aspect card with direct Knowledgebase article links.
class TransitTooltipCard extends StatelessWidget {
  final String title;
  final String? subtitle;
  final String? bodyA;
  final String? bodyB;
  final String? aspectName;
  final String? headline;
  final String? category;
  final double? orbDeg;
  final bool? isApplying;
  final String? dateDisplay;
  final String? chartLabel;
  final Color? accentColor;
  final bool compact;

  const TransitTooltipCard({
    super.key,
    required this.title,
    this.subtitle,
    this.bodyA,
    this.bodyB,
    this.aspectName,
    this.headline,
    this.category,
    this.orbDeg,
    this.isApplying,
    this.dateDisplay,
    this.chartLabel,
    this.accentColor,
    this.compact = false,
  });

  @override
  Widget build(BuildContext context) {
    final color = accentColor ?? AppTheme.secondary;
    final links = resolveTransitKnowledgeLinks(
      bodyA: bodyA,
      bodyB: bodyB,
      aspectName: aspectName,
      headline: headline ?? title,
      category: category,
    );
    final article = resolveKnowledgeArticle(links.first.slug);
    final contextLine = (subtitle != null && subtitle!.trim().isNotEmpty)
        ? subtitle!.trim()
        : (article?['subtitle'] as String?) ??
            l10nOf(context).chartTransitContextFallback;

    void openFullTooltip() => showTransitTooltipDialog(
          context,
          title: title,
          subtitle: subtitle,
          bodyA: bodyA,
          bodyB: bodyB,
          aspectName: aspectName,
          headline: headline ?? title,
          category: category,
          orbDeg: orbDeg,
          isApplying: isApplying,
          dateDisplay: dateDisplay,
          chartLabel: chartLabel,
          accentColor: color,
        );

    return Material(
      color: color.withValues(alpha: 0.08),
      borderRadius: BorderRadius.circular(12),
      child: ButtonInkWell(
        onTap: openFullTooltip,
        borderRadius: BorderRadius.circular(12),
        child: Container(
          padding: EdgeInsets.symmetric(
            horizontal: compact ? 11 : 13,
            vertical: compact ? 9 : 11,
          ),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(12),
            border: Border.all(color: color.withValues(alpha: 0.42)),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Expanded(
                    child: Text(
                      title,
                      style: TextStyle(
                        color: AppTheme.text,
                        fontSize: compact ? 12.5 : 13.5,
                        fontWeight: FontWeight.w800,
                        fontFamily: 'AstroSymbols',
                      ),
                    ),
                  ),
                  if (orbDeg != null) ...[
                    const SizedBox(width: 8),
                    Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 7,
                        vertical: 2,
                      ),
                      decoration: BoxDecoration(
                        color: color.withValues(alpha: 0.16),
                        borderRadius: BorderRadius.circular(8),
                        border: Border.all(color: color.withValues(alpha: 0.4)),
                      ),
                      child: Text(
                        '${orbDeg!.toStringAsFixed(2)}°${isApplying == null ? "" : (isApplying! ? " A" : " S")}',
                        style: TextStyle(
                          color: color,
                          fontSize: 10.5,
                          fontWeight: FontWeight.w800,
                        ),
                      ),
                    ),
                  ],
                ],
              ),
              const SizedBox(height: 4),
              Text(
                contextLine,
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  color: AppTheme.textMuted,
                  fontSize: compact ? 11 : 11.5,
                  height: 1.35,
                ),
              ),
              const SizedBox(height: 7),
              Wrap(
                spacing: 6,
                runSpacing: 5,
                children: [
                  for (final link in links.take(3))
                    ButtonInkWell(
                      onTap: () => showKnowledgebaseArticleSheet(
                        context,
                        slug: link.slug,
                      ),
                      borderRadius: BorderRadius.circular(8),
                      child: Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 8,
                          vertical: 4,
                        ),
                        decoration: BoxDecoration(
                          color: AppTheme.surface.withValues(alpha: 0.9),
                          borderRadius: BorderRadius.circular(8),
                          border:
                              Border.all(color: color.withValues(alpha: 0.45)),
                        ),
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Icon(
                              PIcons.menu_book_rounded,
                              size: 12,
                              color: color,
                            ),
                            const SizedBox(width: 4),
                            Flexible(
                              child: Text(
                                '${link.label} →',
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: TextStyle(
                                  color: color,
                                  fontSize: 11,
                                  fontWeight: FontWeight.w700,
                                  decoration: TextDecoration.underline,
                                  decorationColor:
                                      color.withValues(alpha: 0.6),
                                ),
                              ),
                            ),
                          ],
                        ),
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

void _showRichKbTooltipPopover({
  required BuildContext context,
  required String title,
  required String summary,
  required String kbSlug,
  required Widget leadingIcon,
  List<String> bulletFacts = const [],
  Color? accentColor,
  ({String label, String slug})? secondaryLink,
}) {
  final article = resolveKnowledgeArticle(kbSlug);
  final color = accentColor ?? AppTheme.secondary;
  _showKbTooltipDialog(
    context: context,
    dialogKey: const Key('astro_tooltip_popover'),
    leadingIcon: leadingIcon,
    title: title,
    titleStyle: TextStyle(
      color: AppTheme.text,
      fontSize: 15,
      fontWeight: FontWeight.w800,
    ),
    accentColor: color,
    borderAlpha: 0.4,
    maxWidth: 420,
    article: article,
    openSlug: kbSlug,
    buildBody: (ctx) => [
      Text(
        summary,
        style: TextStyle(color: AppTheme.text, fontSize: 12.5, height: 1.4),
      ),
      if (bulletFacts.isNotEmpty) ...[
        const SizedBox(height: 8),
        for (final b in bulletFacts)
          Padding(
            padding: const EdgeInsets.only(bottom: 3),
            child: Text(
              '• $b',
              style: TextStyle(color: AppTheme.textMuted, fontSize: 11.5),
            ),
          ),
      ],
      const SizedBox(height: 8),
      _buildTooltipFactoidSection(
        ctx,
        context,
        _extractActiveLensFactoids(article),
      ),
      const SizedBox(height: 8),
      Text(
        'Slug: $kbSlug',
        style: TextStyle(
          color: AppTheme.secondary,
          fontSize: 10.5,
          fontFamily: 'monospace',
        ),
      ),
    ],
    extraActionBuilder: secondaryLink == null
        ? null
        : (ctx) => TextButton.icon(
              key: const Key('tooltip_secondary_kb_btn'),
              onPressed: () {
                Navigator.pop(ctx);
                showKnowledgebaseArticleSheet(context, slug: secondaryLink.slug);
              },
              icon: const Icon(PIcons.explore_outlined, size: 15),
              label: Text(secondaryLink.label),
            ),
  );
}

String signHoverSummary(int signIndex) {
  final m = kZodiacSignKbCatalog[((signIndex % 12) + 12) % 12];
  return '${m.glyph} ${m.name} (${m.sanskritName}) • ${m.element} • ${m.modality} • Ruler: ${m.traditionalRuler} — Tap for Knowledgebase';
}

String decanHoverSummary(int signIndex, int decan1to3) {
  final d = decanInfoFor(signIndex, decan1to3);
  return '${d.sign.glyph} ${d.sign.name} Decan ${d.roman} (${d.startDeg}°–${d.endDeg}°) • Face: ${d.chaldeanRuler} • D-3: ${d.d3Sign.name} — Tap for KB';
}

String nakshatraHoverSummary(int nakIndex, {int? pada}) {
  final m = kNakshatraKbCatalog[((nakIndex % 27) + 27) % 27];
  final padaNote = pada != null ? ' P$pada' : '';
  return '${m.name}$padaNote (${m.shortCode}) • Lord: ${m.lord} (${m.vimshottariYears}y) • ${m.symbolName} — Tap for KB';
}

void showSignTooltipPopover(BuildContext context, int signIndex) {
  final i = ((signIndex % 12) + 12) % 12;
  final m = kZodiacSignKbCatalog[i];
  SuggestionService.instance.focus(SuggestionService.signNode(m.name));
  final modNote = m.modernRuler != null ? ' / ${m.modernRuler}' : '';
  final color = AppTheme.zodiacColors[i];
  _showRichKbTooltipPopover(
    context: context,
    title: '${m.glyph} ${m.name} (${m.sanskritName})',
    summary: m.overview,
    kbSlug: m.slugUri,
    accentColor: color,
    leadingIcon: Text(
      m.glyph,
      style: TextStyle(color: color, fontSize: 20, fontWeight: FontWeight.w700),
    ),
    bulletFacts: [
      'Sector: ${i * 30}°–${(i + 1) * 30}° (${m.element} • ${m.modality})',
      'Domicile Ruler: ${m.traditionalRuler}$modNote • Polarity: ${m.polarity}',
      'Exaltation: ${m.exaltation} • Fall: ${m.fall}',
      'Triplicity (D/N/P): ${m.dayTriplicity} / ${m.nightTriplicity} / ${m.partTriplicity}',
    ],
    secondaryLink: (label: 'Decan I', slug: decanSlugFor(i, 1)),
  );
}

void showDecanTooltipPopover(
  BuildContext context,
  int signIndex,
  int decan1to3,
) {
  final d = decanInfoFor(signIndex, decan1to3);
  final s = d.sign;
  final color = AppTheme.zodiacColors[s.index];
  _showRichKbTooltipPopover(
    context: context,
    title: '${s.glyph} ${s.name} Decan ${d.roman} (${d.startDeg}°–${d.endDeg}°)',
    summary:
        'Chaldean Face #${d.globalIndex + 1}/36 ruled by ${d.chaldeanRuler}, paired harmonically with ${d.d3Sign.name} (${d.d3Sign.traditionalRuler}) in Vedic Drekkana (D-3) & Triplicity decanates.',
    kbSlug: d.slugUri,
    accentColor: color,
    leadingIcon: Icon(PIcons.pie_chart_outline_rounded, size: 19, color: color),
    bulletFacts: [
      'Span in ${s.name}: ${d.startDeg}°–${d.endDeg}° (Abs: ${d.absStartDeg}°–${d.absEndDeg}°)',
      'Chaldean Face Ruler: ${d.chaldeanRuler}',
      'Drekkana D-3 / Triplicity: ${d.d3Sign.glyph} ${d.d3Sign.name} (Lord: ${d.d3Sign.traditionalRuler})',
    ],
    secondaryLink: (label: 'Open ${s.name}', slug: s.slugUri),
  );
}

String mansionHoverSummary(AppLocalizations l, int mansionIndex) {
  final m = kMansionKbCatalog[mansionIndex];
  return '${l.chartMansionTitle(m.name, '${m.number}')}: ${m.summary}';
}

/// [natal] shows the reading for a Moon that is in this mansion at birth;
/// otherwise the mansion's own short description.
void showMansionTooltipPopover(
  BuildContext context,
  int mansionIndex, {
  required List<double> starts,
  bool natal = false,
}) {
  final l = l10nOf(context);
  final m = kMansionKbCatalog[mansionIndex];
  String at(double lon) {
    final min = (lon * 60.0 + 1e-6).floor() % 21600;
    final sign = localizeAstroName(l, kZodiacSignKbCatalog[min ~/ 1800].name);
    return '${min % 1800 ~/ 60}°${(min % 60).toString().padLeft(2, '0')}′ $sign';
  }

  _showRichKbTooltipPopover(
    context: context,
    title: l.chartMansionTitle(m.name, '${m.number}'),
    summary: natal ? m.natal : m.summary,
    kbSlug: m.slugUri,
    accentColor: AppTheme.primary,
    leadingIcon: Text('☽',
        style: TextStyle(
            color: AppTheme.primary, fontSize: 20, fontFamily: 'AstroSymbols')),
    bulletFacts: [
      '${m.arabic} · ${m.meaning}',
      l.chartMansionSpan(
          at(starts[mansionIndex]), at(starts[(mansionIndex + 1) % 28])),
      l.chartMansionStar(m.star),
    ],
    secondaryLink: (label: l.chartMansionsAll, slug: 'kb://mansions/overview'),
  );
}

void showNakshatraTooltipPopover(
  BuildContext context,
  int nakIndex, {
  int? pada,
}) {
  final idx = ((nakIndex % 27) + 27) % 27;
  final m = kNakshatraKbCatalog[idx];
  final accent = Color.lerp(
    kNakshatraCatalog[idx].colorTint,
    AppTheme.gold,
    0.35,
  )!;
  final validPada = (pada != null && pada >= 1 && pada <= 4) ? pada : null;
  _showRichKbTooltipPopover(
    context: context,
    title:
        '${m.name}${validPada != null ? ' • Pada $validPada' : ''} (${m.shortCode})',
    summary: m.interpretation,
    kbSlug: m.slugUri,
    accentColor: accent,
    leadingIcon: NakshatraPictogramIcon(index: idx, size: 22, color: accent),
    bulletFacts: [
      'Sidereal Span: ${m.spanLabel}',
      if (validPada != null)
        'Pada $validPada Navamsha (D-9): ${nakshatraPadaSignName(idx, validPada)}',
      'Vimshottari Lord: ${m.lord} (${m.vimshottariYears} yrs)',
      'Yogatārā Star: ${m.yogatra}',
      'Deity & Symbol: ${m.deity} • ${m.symbolName} (${m.gana})',
    ],
    secondaryLink: (
      label: 'All 27',
      slug: 'kb://traditions/nakshatras-lunar-mansions',
    ),
  );
}

/// Concise hover/accessibility tooltip summary for an astrological House / Bhāva (1–12).
String houseHoverSummary(int house1to12) {
  final idx = ((house1to12 - 1) % 12 + 12) % 12;
  final m = kHouseKbCatalog[idx];
  final joyNote = m.joy != null ? ' • Joy of ${m.joy!.split(' ').first}' : '';
  return 'House ${m.roman} (${m.ordinal}) — ${m.sanskritIast} (${m.greekShort}) • ${m.angularity}$joyNote • Puruṣārtha: ${m.purushartha}';
}

/// Opens a rich interactive cross-tradition Knowledgebase popover for House `house1to12` (1–12).
void showHouseTooltipPopover(BuildContext context, int house1to12) {
  final idx = ((house1to12 - 1) % 12 + 12) % 12;
  final m = kHouseKbCatalog[idx];
  final opp = kHouseKbCatalog[(idx + 6) % 12];
  SuggestionService.instance.focus(SuggestionService.houseNode(idx + 1));
  final joyLabel = m.joy ?? 'None';
  _showRichKbTooltipPopover(
    context: context,
    title: '${m.ordinal} House — ${m.sanskritIast} • ${m.greekShort}',
    summary: m.overview,
    kbSlug: m.slugUri,
    accentColor: AppTheme.primary,
    leadingIcon: Container(
      width: 24,
      height: 24,
      alignment: Alignment.center,
      decoration: BoxDecoration(
        color: AppTheme.primary.withValues(alpha: 0.14),
        borderRadius: BorderRadius.circular(6),
        border: Border.all(color: AppTheme.primary.withValues(alpha: 0.45)),
      ),
      child: Text(
        m.roman,
        style: TextStyle(
          color: AppTheme.primaryText,
          fontSize: 11,
          fontWeight: FontWeight.w800,
        ),
      ),
    ),
    bulletFacts: [
      'Hellenistic: ${m.greekShort} • ${m.angularity} • Aspect: ${m.wshAspect} • Joy: $joyLabel',
      'Medieval: ${m.latinName} • Ibn Ezra Score: ${m.ibnEzraScore}',
      'Vedic (${m.devanagari}): ${m.vedicClasses} • Puruṣārtha: ${m.purushartha}',
      'Naisargika Kāraka: ${m.karaka} • Bhāvāt Bhāvam: ${m.bhavatBhavam}',
    ],
    secondaryLink: (label: 'Opposite ${opp.roman}', slug: opp.slugUri),
  );
}

/// Interactive scientific tooltip pill that shows quick NASA / Laminar One context
/// on hover or tap and provides a direct hyperlink into PARABOLA's Knowledgebase sheet.
class AstroInfoTooltipBadge extends StatelessWidget {
  final String label;
  final String summary;
  final String kbSlug;
  final List<String> bulletFacts;
  final IconData icon;
  final Widget? customIcon;
  final Color? accentColor;
  final bool compact;

  const AstroInfoTooltipBadge({
    super.key,
    required this.label,
    required this.summary,
    required this.kbSlug,
    this.bulletFacts = const [],
    this.icon = PIcons.info_outline_rounded,
    this.customIcon,
    this.accentColor,
    this.compact = false,
  });

  void _showPopover(BuildContext context) {
    final color = accentColor ?? AppTheme.secondary;
    _showRichKbTooltipPopover(
      context: context,
      title: label,
      summary: summary,
      kbSlug: kbSlug,
      leadingIcon: customIcon ?? Icon(icon, size: 19, color: color),
      bulletFacts: bulletFacts,
      accentColor: color,
    );
  }

  @override
  Widget build(BuildContext context) {
    final color = accentColor ?? AppTheme.secondary;
    return Semantics(
      button: true,
      label: '$label astronomical info and knowledgebase link',
      child: Tooltip(
        message: '$label — $summary (Tap for Knowledgebase)',
        child: ButtonInkWell(
          borderRadius: BorderRadius.circular(8),
          onTap: () => _showPopover(context),
          child: Container(
            padding: EdgeInsets.symmetric(
              horizontal: compact ? 6 : 9,
              vertical: compact ? 3 : 5,
            ),
            decoration: BoxDecoration(
              color: color.withValues(alpha: 0.12),
              borderRadius: BorderRadius.circular(8),
              border: Border.all(color: color.withValues(alpha: 0.42)),
            ),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                customIcon ?? Icon(icon, size: compact ? 11 : 13, color: color),
                const SizedBox(width: 4),
                Flexible(
                  child: Text(
                    label,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      color: color,
                      fontSize: compact ? 10 : 11,
                      fontWeight: FontWeight.w700,
                      decoration: TextDecoration.underline,
                      decorationColor: color.withValues(alpha: 0.6),
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
