import '../services/suggestion_service.dart';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../data/zodiac_kb_catalog.dart';
import '../ffi_bridge.dart';
import '../l10n/astro_names.dart';
import '../l10n/parabola_l10n.dart';
import '../services/feature_route_dispatcher.dart';
import '../services/learning_trail.dart';
import '../services/platform_service.dart';
import '../accessibility/astro_semantics.dart' show announceForAccessibility;
import '../theme.dart';
import 'ios_chrome.dart';
import 'nakshatra_pictograms.dart';
import 'thema_mundi_diagram.dart';
import 'numerology_card.dart' show kNumerologyExperiment, showNumerologyDisclaimer;
import '../icons/parabola_icons.dart';
import '../design_tokens.dart';
import 'kb/source_reading.dart';
import 'app_feedback.dart';


part 'kb/kb_library_and_editors.dart';

const int kMaxYearOfLifeAge = 120;

int? parseSabianSlugIndex(String raw) {
  var s = raw
      .trim()
      .split('?')
      .first
      .trim()
      .toLowerCase()
      .replaceFirst('parabola://v1/knowledge/', '')
      .replaceFirst('parabola://knowledge/', '')
      .replaceFirst('kb://', '');
  while (s.startsWith('/')) {
    s = s.substring(1);
  }
  while (s.endsWith('/')) {
    s = s.substring(0, s.length - 1);
  }
  String? rest;
  if (s.startsWith('sabian/')) {
    rest = s.substring('sabian/'.length);
  } else if (s.startsWith('sabian-')) {
    rest = s.substring('sabian-'.length);
  }
  if (rest == null || rest.isEmpty) return null;
  if (RegExp(r'^\d+$').hasMatch(rest)) {
    final idx = int.tryParse(rest);
    return (idx != null && idx >= 1 && idx <= 360) ? idx : null;
  }
  final m = RegExp(r'^([a-z]+)[-_ ](\d+)$').firstMatch(rest);
  if (m == null) return null;
  final signTok = m.group(1)!;
  final deg = int.tryParse(m.group(2)!);
  if (deg == null || deg < 1 || deg > 30) return null;
  final si = kZodiacSignKbCatalog.indexWhere((k) => k.slug == signTok);
  if (si < 0) return null;
  return si * 30 + deg;
}

String sabianSlugForIndex(int index) {
  final idx0 = ((index - 1) % 360 + 360) % 360;
  final si = (idx0 ~/ 30) % 12;
  final deg = (idx0 % 30) + 1;
  return 'kb://sabian/${kZodiacSignKbCatalog[si].slug}-$deg';
}

String sabianShortButtonLabel(int index) {
  final idx0 = ((index - 1) % 360 + 360) % 360;
  final si = (idx0 ~/ 30) % 12;
  final deg = (idx0 % 30) + 1;
  return '$deg°${kZodiacSignKbCatalog[si].glyph}';
}

String sabianSlugForLongitude(double lonDeg) {
  final norm = ((lonDeg % 360.0) + 360.0) % 360.0;
  final idx = (norm.floor() % 360) + 1;
  return sabianSlugForIndex(idx);
}

final Map<int, Map<String, dynamic>> _sabianSummaryCache = {};

Map<String, dynamic> resolveSabianSummaryForLon(double lonDeg) {
  final norm = lonDeg.isFinite ? ((lonDeg % 360.0) + 360.0) % 360.0 : 0.0;
  final absIdx0 = norm.floor() % 360;
  final index = absIdx0 + 1;
  final cached = _sabianSummaryCache[index];
  if (cached != null) return cached;
  if (ParabolaBridge.isAvailable) {
    try {
      final sym = ParabolaBridge().getSabianSymbol(index: index);
      if (sym != null && sym['slug'] is String) {
        _sabianSummaryCache[index] = sym;
        return sym;
      }
    } catch (_) {}
  }
  // No core answer: identity only (not cached), never invented symbol text.
  final sign = kZodiacSignKbCatalog[absIdx0 ~/ 30];
  final deg = (absIdx0 % 30) + 1;
  return {
    'index': index,
    'degree': deg,
    'sign': sign.name,
    'signGlyph': sign.glyph,
    'label': '$deg° ${sign.name}',
    'slug': sabianSlugForIndex(index),
  };
}

int? parseYearOfLifeAge(String raw) {
  var s = raw
      .trim()
      .split('?')
      .first
      .trim()
      .toLowerCase()
      .replaceFirst('parabola://v1/knowledge/', '')
      .replaceFirst('parabola://knowledge/', '')
      .replaceFirst('kb://', '');
  while (s.startsWith('/')) {
    s = s.substring(1);
  }
  while (s.endsWith('/')) {
    s = s.substring(0, s.length - 1);
  }
  String? numStr;
  for (final prefix in const [
    'years/age-',
    'years/',
    'age/',
    'profection/',
    'age-',
  ]) {
    if (s.startsWith(prefix)) {
      numStr = s.substring(prefix.length);
      break;
    }
  }
  if (numStr == null || !RegExp(r'^\d+$').hasMatch(numStr)) return null;
  final age = int.tryParse(numStr);
  if (age == null || age < 0 || age > kMaxYearOfLifeAge) return null;
  return age;
}

Map<String, dynamic>? resolveKnowledgeArticle(String slugOrUri) {
  final lang = AppThemeController.instance.activeLanguageCode;
  final age = parseYearOfLifeAge(slugOrUri);
  // The core normalizes the slug (normalize_knowledge_slug).
  final art = age != null
      ? ParabolaBridge().getYearOfLife(age)
      : ParabolaBridge().getKnowledgeArticle(slugOrUri, lang: lang);
  return art == null ? null : KbLocalizer.localizeArticle(art, lang);
}

List<Map<String, dynamic>> resolveKnowledgeCatalog({
  String? category,
  String? search,
  String? tag,
  List<String>? explicitLenses,
}) {
  final ctrl = AppThemeController.instance;
  final lang = ctrl.activeLanguageCode;
  final lensCfg = ctrl.knowledgeLenses;
  final items = ParabolaBridge().listKnowledgeArticles(
    category: category,
    search: search,
    lenses: explicitLenses ??
        (lensCfg.showAllLenses ? null : lensCfg.enabledLenses),
    tag: tag,
    lang: lang,
  );
  return items.map((e) => KbLocalizer.localizeArticle(e, lang)).toList();
}

Map<String, dynamic>? saveUserKnowledgeArticle(Map<String, dynamic> input) {
  final saved = ParabolaBridge().upsertUserKnowledgeArticle(input);
  if (saved != null) AppThemeController.instance.bumpKnowledgeRevision();
  return saved;
}

bool removeUserKnowledgeArticle(String slug) {
  final ok = ParabolaBridge().deleteUserKnowledgeArticle(slug);
  AppThemeController.instance.bumpKnowledgeRevision();
  return ok;
}

Map<String, dynamic>? saveAttachedKnowledgeFactoid({
  required String slug,
  required Map<String, dynamic> factoid,
}) {
  final updated =
      ParabolaBridge().addKnowledgeFactoid(slug: slug, factoid: factoid);
  if (updated != null) AppThemeController.instance.bumpKnowledgeRevision();
  return updated;
}

Map<String, dynamic>? removeAttachedKnowledgeFactoid({
  required String slug,
  required String factoidId,
}) {
  final updated = ParabolaBridge()
      .deleteKnowledgeFactoid(slug: slug, factoidId: factoidId);
  if (updated != null) AppThemeController.instance.bumpKnowledgeRevision();
  return updated;
}

List<Map<String, dynamic>> resolveLibraryBooks() {
  try {
    return ParabolaBridge().listLibraryBooks();
  } catch (_) {
    return const [];
  }
}

Future<void> showKnowledgebaseArticleSheet(
  BuildContext context, {
  required String slug,
  void Function(String presetKey)? onLoadPreset,
}) async {
  final article = resolveKnowledgeArticle(slug);
  if (article == null) return;
  SuggestionService.instance.focus(slug);

  await showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    backgroundColor: AppTheme.surface,
    shape: const RoundedRectangleBorder(
      borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
    ),
    builder: (ctx) => _KnowledgeArticleModal(
      initialArticle: article,
      onLoadPreset: onLoadPreset,
    ),
  );
}

class TraditionLensBadge extends StatelessWidget {
  final String tradition;
  final EdgeInsetsGeometry padding;
  final double borderRadius;
  final double fontSize;
  final bool outlined;

  const TraditionLensBadge({
    super.key,
    required this.tradition,
    this.padding = const EdgeInsets.symmetric(horizontal: 7, vertical: 2),
    this.borderRadius = 7,
    this.fontSize = 10,
    this.outlined = false,
  });

  @override
  Widget build(BuildContext context) {
    final accent = colorForTraditionLens(tradition);
    return Container(
      padding: padding,
      decoration: BoxDecoration(
        color: accent.withValues(alpha: outlined ? 0.14 : 0.18),
        borderRadius: BorderRadius.circular(borderRadius),
        border: outlined
            ? Border.all(color: accent.withValues(alpha: 0.42))
            : null,
      ),
      child: Text(
        labelForTraditionLens(tradition),
        style: TextStyle(
          color: accent,
          fontSize: fontSize,
          fontWeight: outlined ? FontWeight.w700 : FontWeight.w800,
        ),
      ),
    );
  }
}

class KnowledgeFactoidCard extends StatelessWidget {
  final Map<String, dynamic> factoid;
  final bool compact;
  final VoidCallback? onDelete;

  const KnowledgeFactoidCard({
    super.key,
    required this.factoid,
    this.compact = false,
    this.onDelete,
  });

  @override
  Widget build(BuildContext context) {
    final trad = (factoid['tradition'] as String?) ?? 'astronomy';
    final fid = (factoid['id'] as String?) ?? '';
    final term = ((factoid['term'] as String?) ?? '').trim();
    final text = (factoid['text'] as String?) ?? '';
    final fTags = ((factoid['tags'] as List?) ?? const [])
        .map((e) => e.toString())
        .toList();
    final accent = colorForTraditionLens(trad);

    return Container(
      width: double.infinity,
      margin: EdgeInsets.only(bottom: compact ? 6 : 7),
      padding: compact
          ? const EdgeInsets.symmetric(horizontal: 9, vertical: 7)
          : const EdgeInsets.all(11),
      decoration: BoxDecoration(
        color: accent.withValues(alpha: compact ? 0.09 : 0.08),
        borderRadius: BorderRadius.circular(compact ? 10 : 12),
        border: Border.all(
          color: accent.withValues(alpha: compact ? 0.32 : 0.36),
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                child: Wrap(
                  spacing: compact ? 6 : 8,
                  runSpacing: 4,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: [
                    TraditionLensBadge(
                      tradition: trad,
                      padding: compact
                          ? const EdgeInsets.symmetric(
                              horizontal: 6, vertical: 1.5)
                          : const EdgeInsets.symmetric(
                              horizontal: 7, vertical: 2),
                      borderRadius: compact ? 6 : 7,
                      fontSize: compact ? 9.5 : 10,
                    ),
                    if (term.isNotEmpty)
                      Text(
                        term,
                        style: TextStyle(
                          color: AppTheme.text,
                          fontSize: compact ? 11.5 : 12.5,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                  ],
                ),
              ),
              if (onDelete != null && fid.isNotEmpty)
                IconButton(
                  key: Key('kb_delete_factoid_$fid'),
                  style: IconButton.styleFrom(
                    tapTargetSize: MaterialTapTargetSize.padded,
                    minimumSize: const Size.square(36),
                    padding: EdgeInsets.zero,
                  ),
                  icon: Icon(PIcons.delete_outline_rounded,
                      size: 16, color: AppTheme.error),
                  tooltip: l10nOf(context).toolKbRemoveFactoidTooltip,
                  onPressed: onDelete,
                ),
            ],
          ),
          SizedBox(height: compact ? 3 : 4),
          Text(
            text,
            style: TextStyle(
              color: compact ? AppTheme.textMuted : AppTheme.text,
              fontSize: compact ? 11.5 : 12.5,
              height: compact ? 1.35 : 1.4,
            ),
          ),
          if (!compact && fTags.isNotEmpty) ...[
            const SizedBox(height: 5),
            Wrap(
              spacing: 5,
              runSpacing: 4,
              children: fTags
                  .map(
                    (tg) => Text(
                      '#$tg',
                      style: TextStyle(
                        color: AppTheme.textMuted,
                        fontSize: 10.5,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  )
                  .toList(),
            ),
          ],
        ],
      ),
    );
  }
}

class _KnowledgeArticleModal extends StatefulWidget {
  final Map<String, dynamic> initialArticle;
  final void Function(String presetKey)? onLoadPreset;

  const _KnowledgeArticleModal({
    required this.initialArticle,
    this.onLoadPreset,
  });

  @override
  State<_KnowledgeArticleModal> createState() => _KnowledgeArticleModalState();
}

class _KnowledgeArticleModalState extends State<_KnowledgeArticleModal> {
  late Map<String, dynamic> _article;
  ScrollController? _sheetScrollCtrl;

  @override
  void initState() {
    super.initState();
    _article = widget.initialArticle;
  }

  /// The lot this article can release from, when the learning trail holds a
  /// chart: the trail's lot on the ZR article, the article's own on a lot page.
  ({String name, int index, Map<String, dynamic> args})? _releaseTarget(
      String slug) {
    final t = LearningTrail.instance;
    final args = t.chartArgs;
    if (args == null) return null;
    if (slug == 'kb://traditions/zodiacal-releasing') {
      if (t.kind != 'lot' || t.zrLotIndex == null || t.name == null) return null;
      return (name: t.name!, index: t.zrLotIndex!, args: args);
    }
    const p = 'kb://lots/';
    if (!slug.startsWith(p) || !ParabolaBridge.isAvailable) return null;
    final info = ParabolaBridge().getLotInfo(slug.substring(p.length));
    final i = (info?['zrLotIndex'] as num?)?.toInt();
    if (info == null || i == null) return null;
    return (
      name: '${info['name']}'.replaceFirst('Lot of ', ''),
      index: i,
      args: args
    );
  }

  void _openRelated(String slug) {
    final next = resolveKnowledgeArticle(slug);
    if (next != null) {
      setState(() => _article = next);
      final ctrl = _sheetScrollCtrl;
      if (ctrl != null && ctrl.hasClients && ctrl.offset > 0) {
        ctrl.jumpTo(0);
      }
    }
  }

  Widget _buildArticleStepBar(
    List<({Key key, String label, String? slug})> items,
  ) {
    final style = OutlinedButton.styleFrom(
      minimumSize: const Size(0, 36),
      tapTargetSize: MaterialTapTargetSize.shrinkWrap,
      padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 6),
    );
    return Padding(
      padding: const EdgeInsets.only(top: 10),
      child: Row(
        children: [
          for (var i = 0; i < items.length; i++) ...[
            if (i > 0) const SizedBox(width: 6),
            Expanded(
              child: OutlinedButton(
                key: items[i].key,
                style: style,
                onPressed: items[i].slug == null
                    ? null
                    : () => _openRelated(items[i].slug!),
                child: Text(
                  items[i].label,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(fontSize: 11),
                ),
              ),
            ),
          ],
        ],
      ),
    );
  }

  void _openFullscreenImage(
    String assetPath,
    String title,
    String? credit, {
    bool isNasaImage = true,
  }) {
    showDialog<void>(
      context: context,
      builder: (ctx) => Dialog.fullscreen(
        backgroundColor: Colors.black,
        child: Stack(
          children: [
            Center(
              child: InteractiveViewer(
                minScale: 1.0,
                maxScale: 5.0,
                child: Image.asset(
                  assetPath,
                  fit: BoxFit.contain,
                  errorBuilder: (_, _, _) => Center(
                    child: Icon(PIcons.public_rounded,
                        size: 72, color: AppTheme.secondary),
                  ),
                ),
              ),
            ),
            SafeArea(
              child: Padding(
                padding: const EdgeInsets.all(14),
                child: Row(
                  children: [
                    Expanded(
                      child: Container(
                        padding: const EdgeInsets.symmetric(
                            horizontal: 12, vertical: 8),
                        decoration: BoxDecoration(
                          color: Colors.black.withValues(alpha: 0.72),
                          borderRadius: BorderRadius.circular(12),
                        ),
                        child: Column(
                          mainAxisSize: MainAxisSize.min,
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              title,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: const TextStyle(
                                color: Colors.white,
                                fontWeight: FontWeight.w700,
                                fontSize: 13,
                              ),
                            ),
                            if (credit != null && credit.isNotEmpty)
                              Text(
                                isNasaImage
                                    ? 'Full-HD 1920×1080 • $credit'
                                    : l10nOf(context).toolKbPublicDomainPlateCredit(credit),
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: const TextStyle(
                                  color: Colors.white70,
                                  fontSize: 11,
                                ),
                              ),
                          ],
                        ),
                      ),
                    ),
                    const SizedBox(width: 8),
                    CircleAvatar(
                      backgroundColor: Colors.black.withValues(alpha: 0.72),
                      child: IconButton(
                        tooltip: l10nOf(context).toolKbCloseFullscreenTooltip,
                        icon: const Icon(PIcons.close, color: Colors.white),
                        onPressed: () => Navigator.pop(ctx),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: AppThemeController.instance,
      builder: (context, _) {
        final slug = (_article['slug'] as String?) ?? '';
        final art =
            (slug.isNotEmpty ? resolveKnowledgeArticle(slug) : null) ?? _article;
        final keywords = ((art['keywords'] as List?) ?? const [])
            .map((e) => e.toString())
            .toList();
        final traditions = ((art['traditions'] as List?) ?? const [])
            .map((e) => e.toString())
            .toList();
        final userTags = ((art['userTags'] as List?) ?? const [])
            .map((e) => e.toString())
            .toList();
        final allFactoids = asMapList(art['factoids']);
        final lensCfg = AppThemeController.instance.knowledgeLenses;
        final visibleFactoids = allFactoids.where((f) {
          final tr = (f['tradition'] as String?) ?? 'astronomy';
          return lensCfg.isLensActive(tr);
        }).toList();
        final related = ((art['relatedSlugs'] as List?) ?? const [])
            .map((e) => e.toString())
            .toList();
        final sources = <String>{
          ...((art['sources'] as List?) ?? const []).map((e) => e.toString()),
          ...(((art['expansion'] as Map?)?['sources'] as List?) ?? const [])
              .map((e) => e.toString()),
        }.toList();
        final scienceFacts = asMapList(art['scienceFacts']);
        final presetKey = art['presetQueryKey'] as String?;
        final imageAsset = art['imageAsset'] as String?;
        final nasaId = art['nasaId'] as String?;
        final nasaCredit = art['nasaCredit'] as String?;
        final nasaUrl = art['nasaUrl'] as String?;
        final astrologyText = ((art['astrology'] as String?) ?? '').trim();
        final prepNotes = ((art['preparationNotes'] as String?) ?? '').trim();
        final l10n = l10nOf(context);
        final expansion = (art['expansion'] as Map?)?.cast<String, dynamic>();
        final disambiguation =
            ((expansion?['disambiguation'] as String?) ?? '').trim();
        final inDepth = ((expansion?['inDepth'] as String?) ?? '').trim();
        final ambiguities = asMapList(expansion?['ambiguities']);
        final disagreements = [
          for (final d in asMapList(expansion?['disagreements']))
            [
              '“${d['question']}”',
              '${'${d['books']}'.replaceFirst(RegExp(r'\.$'), '')}'
                  '${(d['sources'] as List?)?.isNotEmpty ?? false ? ' (${(d['sources'] as List).join('; ')})' : ''}.',
              '${d['practitioners']}',
            ].join('\n'),
        ].join('\n\n');
        final isUser = art['isUserContributed'] == true;
        const contactOrder = [
          'Sun', 'Moon', 'Mercury', 'Venus', 'Mars', 'Jupiter', 'Saturn',
          'Ascendant', 'Midheaven',
        ];
        final contactMap = (expansion?['contacts'] as Map?) ?? const {};
        final starContacts = [
          for (final k in contactOrder)
            if ((contactMap[k] as String?)?.trim().isNotEmpty ?? false)
              '${localizeAstroName(l10n, k)}: ${contactMap[k]}',
        ].join('\n\n');
        final magic = (expansion?['magic'] as Map?)?.cast<String, dynamic>();
        String field(Map? m, String k) => ((m?[k] as String?) ?? '').trim();
        final starMagic = [
          for (final e in [
            (l10n.kbStarMagicStone, field(magic, 'stone')),
            (l10n.kbStarMagicPlant, field(magic, 'plant')),
            (l10n.kbStarMagicSigil, field(magic, 'sigil')),
            (l10n.kbStarMagicUse, field(magic, 'use')),
          ])
            if (e.$2.isNotEmpty) '${e.$1}: ${e.$2}',
          if (field(magic, 'source').isNotEmpty) field(magic, 'source'),
        ].join('\n\n');
        final nakMap = (expansion?['nakshatra'] as Map?);
        final lunarMap = (expansion?['lunarMansion'] as Map?);
        final starMansions = [
          for (final e in [(l10n.kbStarNakshatra, nakMap), (l10n.kbStarLunarMansion, lunarMap)])
            if (field(e.$2, 'name').isNotEmpty)
              '${e.$1}: ${field(e.$2, 'name')}. ${field(e.$2, 'role')}'
                  '${field(e.$2, 'source').isEmpty ? '' : ' (${field(e.$2, 'source')})'}',
        ].join('\n\n');
        final mansionNatal = field(expansion, 'natal');
        final mansionTiming = [
          for (final e in [
            (l10n.kbMansionFavours, expansion?['favours']),
            (l10n.kbMansionAvoid, expansion?['avoid']),
          ])
            if (e.$2 case final List items when items.isNotEmpty)
              [e.$1, for (final i in items) '• $i'].join('\n'),
        ].join('\n\n');
        final tal = (expansion?['talisman'] as Map?);
        final mansionTalisman = [
          for (final e in [
            (l10n.kbMansionPurpose, field(tal, 'purpose')),
            (l10n.kbMansionImage, field(tal, 'image')),
            (l10n.kbMansionMaterial, field(tal, 'material')),
            (l10n.kbMansionIncense, field(tal, 'incense')),
            (l10n.kbMansionSpirit, field(tal, 'spirit')),
          ])
            if (e.$2.isNotEmpty) '${e.$1}: ${e.$2}',
          if (field(tal, 'source').isNotEmpty) field(tal, 'source'),
        ].join('\n\n');
        final yearAge = parseYearOfLifeAge(slug);
        final isYearArticle = art['category'] == 'years_of_life';
        final sabianIdx = parseSabianSlugIndex(slug);
        final isSabianArticle = art['category'] == 'sabian_symbols';
        final signIdx = parseSignSlugIndex(slug);
        final isSignArticle = art['category'] == 'signs';
        final decIdx = parseDecanSlugIndex(slug);
        final isDecanArticle = art['category'] == 'decans';
        final mansionIdx = parseMansionSlugIndex(slug);
        final nakIdx = parseNakshatraSlugIndex(slug);
        final isNakArticle = art['category'] == 'nakshatras';
        final houseIdx = parseHouseSlugIndex(slug);
        final isHouseArticle = art['category'] == 'houses';
        final isNasaImage = (imageAsset?.contains('/nasa/') ?? false) ||
            (nasaCredit?.contains('NASA') ?? false);

        return DraggableScrollableSheet(
          key: const Key('knowledge_article_modal'),
          expand: false,
          initialChildSize: 0.78,
          minChildSize: 0.48,
          maxChildSize: 0.95,
          builder: (_, controller) {
            _sheetScrollCtrl = controller;
            return ListView(
              controller: controller,
              padding: const EdgeInsets.fromLTRB(20, 14, 20, 28),
              children: [
          Center(
            child: Container(
              width: 40,
              height: 4,
              decoration: BoxDecoration(
                color: AppTheme.border,
                borderRadius: BorderRadius.circular(2),
              ),
            ),
          ),
          const SizedBox(height: 14),
          if (art['slug'] == 'kb://traditions/thema-mundi') ...[
            const ThemaMundiDiagram(),
            const SizedBox(height: 16),
          ],
          if (_releaseTarget(slug) case final t?) ...[
            FilledButton.tonal(
              key: const Key('kb_release_from_lot'),
              style: const ButtonStyle(
                  minimumSize: WidgetStatePropertyAll(Size(0, 48))),
              onPressed: () => Navigator.of(context).pushNamed('/zr_view',
                  arguments: {...t.args, 'initialLotIndex': t.index}),
              child: Text(l10n.kbReleaseFromLot(t.name)),
            ),
            const SizedBox(height: 16),
          ],
          if (imageAsset != null && imageAsset.isNotEmpty) ...[
            GestureDetector(
              key: const Key('kb_hero_image_tap'),
              onTap: () => _openFullscreenImage(
                imageAsset,
                (art['title'] as String?) ??
                    (isNasaImage ? l10n.toolKbNasaImagery : l10n.toolKbPublicDomainPlate),
                nasaCredit,
                isNasaImage: isNasaImage,
              ),
              child: ClipRRect(
                borderRadius: BorderRadius.circular(14),
                child: AspectRatio(
                  aspectRatio: 16 / 9,
                  child: Stack(
                    fit: StackFit.expand,
                    children: [
                      Container(color: const Color(0xFF06080F)),
                      Image.asset(
                        imageAsset,
                        // Old plates such as the Zodiac Man are tall; show them whole, not cropped.
                        fit: isNasaImage ? BoxFit.cover : BoxFit.contain,
                        cacheWidth: 1920,
                        semanticLabel: isNasaImage
                            ? l10n.toolKbNasaPhotoSemantics('${art['title']}', nasaId ?? 'NASA')
                            : l10n.toolKbIllustrationSemantics('${art['title']}', nasaId ?? l10n.toolKbArchive),
                        errorBuilder: (_, _, _) => Center(
                          child: Icon(
                            PIcons.public_rounded,
                            size: 56,
                            color: AppTheme.secondary.withValues(alpha: 0.7),
                          ),
                        ),
                      ),
                      Positioned(
                        left: 0,
                        right: 0,
                        bottom: 0,
                        child: Container(
                          padding: const EdgeInsets.fromLTRB(10, 18, 10, 8),
                          decoration: BoxDecoration(
                            gradient: LinearGradient(
                              begin: Alignment.topCenter,
                              end: Alignment.bottomCenter,
                              colors: [
                                Colors.transparent,
                                Colors.black.withValues(alpha: 0.82),
                              ],
                            ),
                          ),
                          child: Row(
                            children: [
                              Expanded(
                                child: Text(
                                  '${nasaId != null ? '$nasaId • ' : ''}${nasaCredit ?? l10n.toolKbNasaPublicDomain}',
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: const TextStyle(
                                    color: Colors.white,
                                    fontSize: 10.5,
                                    fontWeight: FontWeight.w600,
                                  ),
                                ),
                              ),
                              const Icon(
                                PIcons.zoom_in_rounded,
                                color: Colors.white70,
                                size: 16,
                              ),
                            ],
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
            const SizedBox(height: 12),
          ],
          Row(
            children: [
              Container(
                padding:
                    const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                decoration: BoxDecoration(
                  color: AppTheme.primary.withValues(alpha: 0.16),
                  borderRadius: BorderRadius.circular(10),
                  border: Border.all(
                      color: AppTheme.primary.withValues(alpha: 0.4)),
                ),
                child: nakIdx != null
                    ? NakshatraPictogramIcon(
                        index: nakIdx,
                        size: 24,
                        color: AppTheme.secondary,
                      )
                    : Text(
                        (art['symbol'] as String?) ?? '◈',
                        style: TextStyle(
                          fontFamily: (isYearArticle ||
                                  isSabianArticle ||
                                  isHouseArticle)
                              ? null
                              : 'AstroSymbols',
                          fontWeight: (isYearArticle ||
                                  isSabianArticle ||
                                  isHouseArticle)
                              ? FontWeight.w800
                              : null,
                          fontSize: isYearArticle
                              ? 17
                              : ((isSabianArticle || isHouseArticle) ? 15 : 18),
                          color: AppTheme.secondary,
                        ),
                      ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      (art['title'] as String?) ?? 'Knowledgebase',
                      style: TextStyle(
                        color: AppTheme.text,
                        fontSize: 16,
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                    if (((art['subtitle'] as String?) ?? '').isNotEmpty)
                      Text(
                        (art['subtitle'] as String?) ?? '',
                        style: TextStyle(
                          color: AppTheme.textMuted,
                          fontSize: 12,
                        ),
                      ),
                  ],
                ),
              ),
              const LanguageQuickToggleButton(),
              if (isUser) ...[
                IconButton(
                  key: const Key('kb_edit_user_article_btn'),
                  tooltip: l10n.toolKbEditEntryTooltip,
                  icon: Icon(PIcons.edit_outlined,
                      size: 19, color: AppTheme.primary),
                  onPressed: () async {
                    final edited = await showKnowledgeEntryEditorSheet(
                      context,
                      existingArticle: art,
                    );
                    if (edited != null && mounted) {
                      setState(() => _article = edited);
                    }
                  },
                ),
                IconButton(
                  key: const Key('kb_delete_user_article_btn'),
                  tooltip: l10n.toolKbDeleteEntryTooltip,
                  icon: Icon(PIcons.delete_outline_rounded,
                      size: 19, color: AppTheme.error),
                  onPressed: () async {
                    final confirmed = await confirmDestructiveAction(
                      context,
                      title: l10n.toolKbDeleteEntryTitle,
                      message: l10n.toolKbDeleteEntryMessage('${art['title']}'),
                      confirmLabel: l10n.toolKbDeleteEntryTooltip,
                      isPermanent: true,
                    );
                    if (!confirmed || !context.mounted) return;
                    removeUserKnowledgeArticle(slug);
                    Navigator.pop(context);
                    ScaffoldMessenger.of(context).showSnackBar(
                      SnackBar(content: Text(l10n.toolKbDeletedEntry('${art['title']}'))),
                    );
                  },
                ),
              ],
            ],
          ),
          const SizedBox(height: 8),
          Wrap(
            spacing: 8,
            runSpacing: 6,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              SelectableText(
                '${art['slug']}  •  ${art['deepLinkUri']}',
                style: TextStyle(
                  color: AppTheme.secondary,
                  fontSize: 10.5,
                  fontFamily: 'monospace',
                ),
              ),
              if (nasaUrl != null && nasaUrl.isNotEmpty)
                ActionChip(
                  key: const Key('kb_nasa_external_link_btn'),
                  avatar: Icon(PIcons.open_in_new_rounded,
                      size: 13, color: AppTheme.primary),
                  label: Text(
                    isNasaImage ? l10n.toolKbNasaPortal : l10n.toolKbSourcePlate,
                    style: const TextStyle(fontSize: 11),
                  ),
                  visualDensity: AppDensity.compact,
                  onPressed: () =>
                      ParabolaPlatformService.instance.openExternalUrl(nasaUrl),
                ),
            ],
          ),
          if (traditions.isNotEmpty || isUser || userTags.isNotEmpty) ...[
            const SizedBox(height: 8),
            Wrap(
              spacing: 6,
              runSpacing: 6,
              children: [
                if (isUser)
                  Container(
                    padding:
                        const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                    decoration: BoxDecoration(
                      color: AppTheme.gold.withValues(alpha: 0.16),
                      borderRadius: BorderRadius.circular(8),
                      border: Border.all(
                          color: AppTheme.gold.withValues(alpha: 0.45)),
                    ),
                    child: Text(
                      l10n.toolKbMyContribution,
                      style: TextStyle(
                        color: AppTheme.gold,
                        fontSize: 10,
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                  ),
                for (final t in traditions)
                  TraditionLensBadge(
                    tradition: t,
                    padding:
                        const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                    borderRadius: 8,
                    fontSize: 10.5,
                    outlined: true,
                  ),
                for (final tag in userTags)
                  Container(
                    padding:
                        const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                    decoration: BoxDecoration(
                      color: AppTheme.surfaceHighlight,
                      borderRadius: BorderRadius.circular(8),
                      border: Border.all(color: AppTheme.border),
                    ),
                    child: Text(
                      '#$tag',
                      style: TextStyle(
                        color: AppTheme.textMuted,
                        fontSize: 10.5,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ),
              ],
            ),
          ],
          if (yearAge != null)
            _buildArticleStepBar([
              (
                key: const Key('kb_year_prev_btn'),
                label: yearAge > 0 ? '‹ ${l10n.toolKbAgeLabel(yearAge - 1)}' : '‹ ${l10n.toolKbBirthZero}',
                slug: yearAge > 0 ? 'kb://years/age-${yearAge - 1}' : null,
              ),
              (
                key: const Key('kb_year_next_btn'),
                label: yearAge < kMaxYearOfLifeAge
                    ? '${l10n.toolKbAgeLabel(yearAge + 1)} ›'
                    : '${l10n.toolKbAgeLabel(kMaxYearOfLifeAge)} ›',
                slug: yearAge < kMaxYearOfLifeAge
                    ? 'kb://years/age-${yearAge + 1}'
                    : null,
              ),
            ]),
          if (sabianIdx != null)
            _buildArticleStepBar([
              (
                key: const Key('kb_sabian_prev_btn'),
                label:
                    '‹ ${sabianShortButtonLabel(sabianIdx == 1 ? 360 : sabianIdx - 1)}',
                slug:
                    sabianSlugForIndex(sabianIdx == 1 ? 360 : sabianIdx - 1),
              ),
              (
                key: const Key('kb_sabian_polarity_btn'),
                label:
                    '☍ ${sabianShortButtonLabel(((sabianIdx - 1 + 180) % 360) + 1)}',
                slug:
                    sabianSlugForIndex(((sabianIdx - 1 + 180) % 360) + 1),
              ),
              (
                key: const Key('kb_sabian_next_btn'),
                label:
                    '${sabianShortButtonLabel(sabianIdx == 360 ? 1 : sabianIdx + 1)} ›',
                slug:
                    sabianSlugForIndex(sabianIdx == 360 ? 1 : sabianIdx + 1),
              ),
            ]),
          if (signIdx != null) ...[
            () {
              final p = kZodiacSignKbCatalog[(signIdx + 11) % 12];
              final o = kZodiacSignKbCatalog[(signIdx + 6) % 12];
              final n = kZodiacSignKbCatalog[(signIdx + 1) % 12];
              return _buildArticleStepBar([
                (
                  key: const Key('kb_sign_prev_btn'),
                  label: '‹ ${p.glyph} ${localizeAstroName(l10n, p.name)}',
                  slug: signSlugForIndex((signIdx + 11) % 12),
                ),
                (
                  key: const Key('kb_sign_opposite_btn'),
                  label: '☍ ${o.glyph} ${localizeAstroName(l10n, o.name)}',
                  slug: signSlugForIndex((signIdx + 6) % 12),
                ),
                (
                  key: const Key('kb_sign_next_btn'),
                  label: '${n.glyph} ${localizeAstroName(l10n, n.name)} ›',
                  slug: signSlugForIndex((signIdx + 1) % 12),
                ),
              ]);
            }(),
          ],
          if (decIdx != null) ...[
            () {
              final prevIdx = decIdx == 0 ? 35 : decIdx - 1;
              final nextIdx = decIdx == 35 ? 0 : decIdx + 1;
              final pSignIdx = decIdx ~/ 3;
              final pSign = kZodiacSignKbCatalog[pSignIdx];
              final prevSign = kZodiacSignKbCatalog[prevIdx ~/ 3];
              final nextSign = kZodiacSignKbCatalog[nextIdx ~/ 3];
              return _buildArticleStepBar([
                (
                  key: const Key('kb_decan_prev_btn'),
                  label: '‹ ${prevSign.glyph} D${(prevIdx % 3) + 1}',
                  slug: decanSlugFor(prevIdx ~/ 3, (prevIdx % 3) + 1),
                ),
                (
                  key: const Key('kb_decan_sign_btn'),
                  label: '${pSign.glyph} ${localizeAstroName(l10n, pSign.name)}',
                  slug: signSlugForIndex(pSignIdx),
                ),
                (
                  key: const Key('kb_decan_next_btn'),
                  label: '${nextSign.glyph} D${(nextIdx % 3) + 1} ›',
                  slug: decanSlugFor(nextIdx ~/ 3, (nextIdx % 3) + 1),
                ),
              ]);
            }(),
          ],
          if (mansionIdx != null)
            _buildArticleStepBar([
              for (final (key, i) in [('prev', (mansionIdx + 27) % 28), ('next', (mansionIdx + 1) % 28)])
                (
                  key: Key('kb_mansion_${key}_btn'),
                  label: key == 'prev'
                      ? '‹ ${kMansionKbCatalog[i].name}'
                      : '${kMansionKbCatalog[i].name} ›',
                  slug: kMansionKbCatalog[i].slugUri,
                ),
            ]),
          if (nakIdx != null) ...[
            () {
              final prevIdx = (nakIdx + 26) % 27;
              final nextIdx = (nakIdx + 1) % 27;
              return _buildArticleStepBar([
                (
                  key: const Key('kb_nak_prev_btn'),
                  label: '‹ ${kNakshatraKbCatalog[prevIdx].name}',
                  slug: nakshatraSlugForIndex(prevIdx),
                ),
                (
                  key: const Key('kb_nak_next_btn'),
                  label: '${kNakshatraKbCatalog[nextIdx].name} ›',
                  slug: nakshatraSlugForIndex(nextIdx),
                ),
              ]);
            }(),
          ],
          if (houseIdx != null) ...[
            () {
              final p = kHouseKbCatalog[(houseIdx + 11) % 12];
              final o = kHouseKbCatalog[(houseIdx + 6) % 12];
              final n = kHouseKbCatalog[(houseIdx + 1) % 12];
              return _buildArticleStepBar([
                (
                  key: const Key('kb_house_prev_btn'),
                  label: '‹ ${p.roman}',
                  slug: houseSlugForIndex((houseIdx + 11) % 12),
                ),
                (
                  key: const Key('kb_house_opposite_btn'),
                  label: '☍ ${o.roman}',
                  slug: houseSlugForIndex((houseIdx + 6) % 12),
                ),
                (
                  key: const Key('kb_house_next_btn'),
                  label: '${n.roman} ›',
                  slug: houseSlugForIndex((houseIdx + 1) % 12),
                ),
              ]);
            }(),
          ],
          if (scienceFacts.isNotEmpty) ...[
            const SizedBox(height: 12),
            Builder(
              builder: (context) {
                final l10n = l10nOf(context);
                return Text(
                  isYearArticle
                      ? l10n.kbFactsYearHeading
                      : (isSabianArticle
                          ? l10n.kbFactsSabianHeading
                          : (isSignArticle
                              ? l10n.kbFactsSignHeading
                              : (isDecanArticle
                                  ? l10n.kbFactsDecanHeading
                                  : (isNakArticle
                                      ? l10n.kbFactsNakshatraHeading
                                      : (isHouseArticle
                                          ? l10n.kbFactsHouseHeading
                                          : (const {'bodies', 'astronomy'}.contains(art['category'])
                                              ? l10n.kbFactsTelemetryHeading
                                              : l10n.kbFactsGeneralHeading)))))),
                  style: TextStyle(
                    color: AppTheme.secondary,
                    fontSize: 10,
                    fontWeight: FontWeight.w800,
                    letterSpacing: 0.9,
                  ),
                );
              },
            ),
            const SizedBox(height: 6),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: scienceFacts
                  .map(
                    (f) => Container(
                      padding: const EdgeInsets.symmetric(
                          horizontal: 10, vertical: 7),
                      decoration: BoxDecoration(
                        color: AppTheme.background.withValues(alpha: 0.72),
                        borderRadius: BorderRadius.circular(10),
                        border: Border.all(
                            color: AppTheme.secondary.withValues(alpha: 0.3)),
                      ),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Text(
                            ((f['label'] as String?) ?? '').toUpperCase(),
                            style: TextStyle(
                              color: AppTheme.textMuted,
                              fontSize: 9.5,
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                          const SizedBox(height: 2),
                          Text(
                            (f['value'] as String?) ?? '',
                            style: TextStyle(
                              color: AppTheme.text,
                              fontSize: 12,
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                        ],
                      ),
                    ),
                  )
                  .toList(),
            ),
          ],
          const SizedBox(height: 14),
          Builder(
            builder: (context) {
              final l10n = l10nOf(context);
              return _SectionCard(
                title: isUser
                    ? l10n.toolKbEntryNotesHeading
                    : (isSabianArticle
                        ? l10n.kbSectionSymbolicImage
                        : l10n.kbSectionAstronomy),
                icon: isUser
                    ? PIcons.edit_note_rounded
                    : (isSabianArticle
                        ? PIcons.auto_stories_rounded
                        : PIcons.public_rounded),
                body: (art['astronomy'] as String?) ?? '',
              );
            },
          ),
          if (astrologyText.isNotEmpty) ...[
            const SizedBox(height: 10),
            Builder(
              builder: (context) {
                final l10n = l10nOf(context);
                return _SectionCard(
                  title: isSabianArticle
                      ? l10n.kbSectionSabianSynthesis
                      : l10n.kbSectionAstrologyContext,
                  icon: PIcons.auto_awesome_rounded,
                  body: astrologyText,
                );
              },
            ),
          ],
          for (final (key, title, icon, body) in [
            ('natal', l10n.kbSectionMansionNatal, PIcons.auto_awesome_rounded, mansionNatal),
            ('timing', l10n.kbSectionMansionTiming, PIcons.visibility_outlined, mansionTiming),
          ])
            if (body.isNotEmpty) ...[
              const SizedBox(height: 10),
              _SectionCard(
                key: Key('kb_section_mansion_$key'),
                title: title,
                icon: icon,
                body: body,
              ),
            ],
          if (disambiguation.isNotEmpty || ambiguities.isNotEmpty) ...[
            const SizedBox(height: 10),
            _SectionCard(
              key: const Key('kb_section_disambiguation'),
              title: l10n.kbSectionClarifyingTerms,
              icon: PIcons.menu_book_rounded,
              body: [
                if (disambiguation.isNotEmpty) disambiguation,
                for (final a in ambiguities)
                  [
                    '“${a['term']}”',
                    for (final m in asMapList(a['meanings']))
                      '• ${m['traditionOrAuthor']}: ${m['meaning']}',
                  ].join('\n'),
              ].join('\n\n'),
            ),
          ],
          if (disagreements.isNotEmpty) ...[
            const SizedBox(height: 10),
            _SectionCard(
              key: const Key('kb_section_disagreements'),
              title: l10n.kbSectionDisagreements,
              icon: PIcons.menu_book_rounded,
              body: disagreements,
            ),
          ],
          if (starContacts.isNotEmpty) ...[
            const SizedBox(height: 10),
            _SectionCard(
              key: const Key('kb_section_star_contacts'),
              title: l10n.kbSectionStarContacts,
              icon: PIcons.auto_awesome_rounded,
              body: starContacts,
            ),
          ],
          if (mansionTalisman.isNotEmpty) ...[
            const SizedBox(height: 10),
            _SectionCard(
              key: const Key('kb_section_mansion_talisman'),
              title: l10n.kbSectionStarMagic,
              icon: PIcons.auto_stories_rounded,
              body: mansionTalisman,
            ),
          ],
          if (starMagic.isNotEmpty) ...[
            const SizedBox(height: 10),
            _SectionCard(
              key: const Key('kb_section_star_magic'),
              title: l10n.kbSectionStarMagic,
              icon: PIcons.auto_stories_rounded,
              body: starMagic,
            ),
          ],
          if (starMansions.isNotEmpty) ...[
            const SizedBox(height: 10),
            _SectionCard(
              key: const Key('kb_section_star_mansions'),
              title: l10n.kbSectionStarMansions,
              icon: PIcons.public_rounded,
              body: starMansions,
            ),
          ],
          if (prepNotes.isNotEmpty) ...[
            const SizedBox(height: 10),
            Builder(
              builder: (context) {
                final l10n = l10nOf(context);
                return _SectionCard(
                  title: isUser
                      ? l10n.toolKbPracticalNotesHeading
                      : (isSabianArticle
                          ? l10n.toolKbChartApplicationHeading
                          : l10n.kbSectionObsNotes),
                  icon: PIcons.visibility_outlined,
                  body: prepNotes,
                );
              },
            ),
          ],
          if (kExperimentUnlockArticles.containsKey(slug)) ...[
            const SizedBox(height: 10),
            ExperimentUnlockCard(slug: slug),
          ],
          SourceReadingButton(
            slug: slug,
            topic: ((art['title'] as String?) ?? '').split(RegExp(r'\s+[(—•–-]')).first.trim(),
          ),
          const SizedBox(height: 14),
          Builder(
            builder: (context) {
              final l10n = l10nOf(context);
              return Row(
                children: [
                  Expanded(
                    child: Text(
                      l10n.kbSectionFactoids(
                        visibleFactoids.length,
                        allFactoids.length,
                      ),
                      style: TextStyle(
                        color: AppTheme.secondary,
                        fontSize: 10.5,
                        fontWeight: FontWeight.w800,
                        letterSpacing: 0.9,
                      ),
                    ),
                  ),
                  TextButton.icon(
                    style: TextButton.styleFrom(
                      visualDensity: AppDensity.compact,
                      padding: const EdgeInsets.symmetric(
                          horizontal: 8, vertical: 2),
                    ),
                    onPressed: () => showTraditionLensesSheet(context),
                    icon: const Icon(PIcons.filter_alt_outlined, size: 14),
                    label: Text(
                      lensCfg.showAllLenses
                          ? l10n.toolKbAllLenses
                          : l10n.kbLensesButton,
                      style: const TextStyle(fontSize: 11),
                    ),
                  ),
              const SizedBox(width: 4),
              FilledButton.tonalIcon(
                key: const Key('kb_add_factoid_btn'),
                style: FilledButton.styleFrom(
                  visualDensity: AppDensity.compact,
                  padding:
                      const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                ),
                onPressed: () async {
                  final updated =
                      await showAddFactoidDialog(context, slug: slug);
                  if (updated != null && mounted) {
                    setState(() => _article = updated);
                  }
                },
                icon: const Icon(PIcons.add_rounded, size: 15),
                label:
                    Text(l10n.kbAddFactoidButton, style: const TextStyle(fontSize: 11)),
              ),
            ],
          );
            },
          ),
          const SizedBox(height: 6),
          if (visibleFactoids.isEmpty)
            Container(
              padding: const EdgeInsets.all(10),
              decoration: BoxDecoration(
                color: AppTheme.background.withValues(alpha: 0.55),
                borderRadius: BorderRadius.circular(10),
                border: Border.all(color: AppTheme.border),
              ),
              child: Row(
                children: [
                  Expanded(
                    child: Text(
                      allFactoids.isEmpty
                          ? l10n.toolKbNoFactoids
                          : l10n.toolKbFactoidsHidden(allFactoids.length),
                      style: TextStyle(color: AppTheme.textMuted, fontSize: 11.5),
                    ),
                  ),
                  if (allFactoids.isNotEmpty)
                    TextButton(
                      onPressed: () => AppThemeController.instance
                          .enableAllKnowledgeLenses(),
                      child: Text(l10n.actionShowAll,
                          style: const TextStyle(fontSize: 11)),
                    ),
                ],
              ),
            )
          else
            for (final f in visibleFactoids)
              Builder(
                builder: (_) {
                  final fid = (f['id'] as String?) ?? '';
                  final isMine = f['isUserContributed'] == true;
                  return KnowledgeFactoidCard(
                    key: Key('kb_factoid_card_$fid'),
                    factoid: f,
                    onDelete: isMine && fid.isNotEmpty
                        ? () {
                            final upd = removeAttachedKnowledgeFactoid(
                              slug: slug,
                              factoidId: fid,
                            );
                            if (upd != null && mounted) {
                              setState(() => _article = upd);
                              final term = (f['term'] as String?) ?? '';
                              showUndoToast(
                                context,
                                term.isEmpty
                                    ? l10n.shellRemoved
                                    : l10n.shellRemovedNamed(term),
                                () {
                                  final back = saveAttachedKnowledgeFactoid(
                                      slug: slug, factoid: f);
                                  if (back != null && mounted) {
                                    setState(() => _article = back);
                                  }
                                },
                              );
                            }
                          }
                        : null,
                  );
                },
              ),
          if (keywords.isNotEmpty) ...[
            const SizedBox(height: 12),
            Wrap(
              spacing: 6,
              runSpacing: 6,
              children: keywords
                  .map(
                    (k) => Chip(
                      label: Text(k, style: const TextStyle(fontSize: 11)),
                      visualDensity: AppDensity.compact,
                    ),
                  )
                  .toList(),
            ),
          ],
          if (presetKey != null && presetKey.isNotEmpty) ...[
            const SizedBox(height: 14),
            if (presetKey.startsWith('observatory:')) ...[
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [
                  ElevatedButton.icon(
                    key: const Key('kb_open_observatory_btn'),
                    onPressed: () {
                      final navContext = Navigator.of(context).context;
                      Navigator.pop(context);
                      FeatureRouteDispatcher.dispatch(
                        navContext,
                        presetKey,
                        title: art['title'] as String?,
                      );
                    },
                    icon: const Icon(PIcons.auto_awesome_mosaic_rounded, size: 17),
                    label: Text(l10n.actionOpenInObservatory),
                  ),
                  Builder(
                    builder: (_) {
                      final fid = presetKey.substring(12);
                      final pinned =
                          AppThemeController.instance.isFeaturePinned(fid);
                      return OutlinedButton.icon(
                        key: const Key('kb_pin_observatory_btn'),
                        onPressed: () =>
                            AppThemeController.instance.togglePinnedFeature(
                          PinnedFeatureRefConfig(
                            id: fid,
                            kind: 'observatory_page',
                            label: art['title'] as String?,
                          ),
                        ),
                        icon: Icon(
                          pinned
                              ? PIcons.push_pin_rounded
                              : PIcons.push_pin_outlined,
                          size: 16,
                        ),
                        label: Text(
                            pinned ? l10n.actionPinnedToDashboard : l10n.actionPinToDashboard),
                      );
                    },
                  ),
                ],
              ),
            ] else
              ElevatedButton.icon(
                onPressed: () {
                  Navigator.pop(context);
                  if (widget.onLoadPreset != null) {
                    widget.onLoadPreset!(presetKey);
                  } else {
                    Navigator.pushNamed(
                      context,
                      '/pattern_search',
                      arguments: {'presetKey': presetKey},
                    );
                  }
                },
                icon: const Icon(PIcons.saved_search_rounded, size: 18),
                label: Text(l10n.toolKbRunPatternButton),
              ),
          ],
          if (related.isNotEmpty) ...[
            const SizedBox(height: 14),
            Text(
              l10n.toolKbRelatedHeading,
              style: TextStyle(
                color: AppTheme.textMuted,
                fontSize: 10,
                fontWeight: FontWeight.w800,
                letterSpacing: 1.0,
              ),
            ),
            const SizedBox(height: 8),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: related
                  .map(
                    (s) => ActionChip(
                      avatar: Icon(PIcons.menu_book_rounded,
                          size: 14, color: AppTheme.secondary),
                      label: Text(s, style: const TextStyle(fontSize: 11)),
                      onPressed: () => _openRelated(s),
                    ),
                  )
                  .toList(),
            ),
          ],
          // The long read comes last, beside its sources, so notes stay within reach.
          if (inDepth.isNotEmpty) ...[
            const SizedBox(height: 14),
            _SectionCard(
              key: const Key('kb_section_in_depth'),
              title: l10n.kbSectionInDepth,
              icon: PIcons.auto_stories_rounded,
              body: inDepth,
            ),
          ],
          if (sources.isNotEmpty) ...[
            const SizedBox(height: 14),
            Text(
              l10n.toolKbSourcesHeading,
              style: TextStyle(
                color: AppTheme.textMuted,
                fontSize: 10,
                fontWeight: FontWeight.w800,
                letterSpacing: 1.0,
              ),
            ),
            const SizedBox(height: 4),
            for (final src in sources)
              Padding(
                padding: const EdgeInsets.only(bottom: 2),
                child: Text(
                  '• $src',
                  style: TextStyle(color: AppTheme.textMuted, fontSize: 11),
                ),
              ),
          ],
              ],
            );
          },
        );
      },
    );
  }
}

class _SectionCard extends StatelessWidget {
  final String title;
  final IconData icon;
  final String body;

  const _SectionCard({
    super.key,
    required this.title,
    required this.icon,
    required this.body,
  });

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: AppTheme.background.withValues(alpha: 0.65),
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: AppTheme.border),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(icon, size: 14, color: AppTheme.secondary),
              const SizedBox(width: 6),
              Expanded(
                child: Text(
                  title,
                  style: TextStyle(
                    color: AppTheme.secondary,
                    fontSize: 10,
                    fontWeight: FontWeight.w800,
                    letterSpacing: 1.0,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 6),
          Text(
            body,
            style: TextStyle(
              color: AppTheme.text,
              fontSize: 13,
              height: 1.45,
            ),
          ),
        ],
      ),
    );
  }
}


class KnowledgebaseBrowserView extends StatefulWidget {
  final void Function(String presetKey)? onLoadPreset;

  const KnowledgebaseBrowserView({super.key, this.onLoadPreset});

  @override
  State<KnowledgebaseBrowserView> createState() =>
      _KnowledgebaseBrowserViewState();
}

class _KnowledgebaseBrowserViewState extends State<KnowledgebaseBrowserView> {
  String _category = 'all';
  String _search = '';
  String? _activeTagFilter;
  String _sabianSignFilter = 'all';
  final TextEditingController _ageJumpCtrl = TextEditingController();
  final TextEditingController _sabianDegCtrl = TextEditingController();
  String? _ageJumpError;
  String? _sabianDegError;

  String? _cachedCatalogKey;
  List<Map<String, dynamic>> _cachedCatalog = const [];

  static const List<(int, String)> _yearMilestones = [
    (12, 'Age 12 ♃'),
    (18, 'Age 18 ☊'),
    (29, 'Age 29 ♄'),
    (36, 'Age 36 1H'),
    (42, 'Age 42 ♅☍'),
    (50, 'Age 50 ⚷'),
    (59, 'Age 59 ♄₂'),
    (75, 'Age 75 F2'),
    (84, 'Age 84 ♅'),
  ];

  @override
  void dispose() {
    _ageJumpCtrl.dispose();
    _sabianDegCtrl.dispose();
    super.dispose();
  }

  void _openYearByInput() {
    final raw = _ageJumpCtrl.text.trim();
    final parsed = int.tryParse(raw);
    if (parsed == null || parsed < 0 || parsed > kMaxYearOfLifeAge) {
      setState(() => _ageJumpError = l10nOf(context).toolKbEnterRange(0, kMaxYearOfLifeAge));
      return;
    }
    setState(() => _ageJumpError = null);
    showKnowledgebaseArticleSheet(
      context,
      slug: 'kb://years/age-$parsed',
      onLoadPreset: widget.onLoadPreset,
    );
  }

  void _openSabianByInput() {
    final raw = _sabianDegCtrl.text.trim();
    final parsed = int.tryParse(raw);
    if (parsed == null || parsed < 1 || parsed > 30) {
      setState(() => _sabianDegError = l10nOf(context).toolKbEnterRange(1, 30));
      return;
    }
    setState(() => _sabianDegError = null);
    final signSlug = _sabianSignFilter == 'all' ? 'aries' : _sabianSignFilter;
    showKnowledgebaseArticleSheet(
      context,
      slug: 'kb://sabian/$signSlug-$parsed',
      onLoadPreset: widget.onLoadPreset,
    );
  }

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: AppThemeController.instance,
      builder: (context, _) {
        final l10n = l10nOf(context);
        final ctrl = AppThemeController.instance;
        final activeLang = ctrl.activeLanguageCode;
        final lensSig = ctrl.knowledgeLenses.showAllLenses
            ? '*'
            : ctrl.knowledgeLenses.enabledLenses.join(',');
        final cacheKey =
            '$_category|$_search|${_activeTagFilter ?? ''}|${_category == 'sabian_symbols' ? _sabianSignFilter : ''}|${ctrl.knowledgeRevision}|$lensSig|$activeLang|${ParabolaBridge.isAvailable}';
        if (_cachedCatalogKey != cacheKey) {
          var fetched = resolveKnowledgeCatalog(
            category: _category,
            search: _search,
            tag: _activeTagFilter,
          );
          if (_category == 'sabian_symbols' && _sabianSignFilter != 'all') {
            final prefix = 'kb://sabian/$_sabianSignFilter-';
            fetched = fetched
                .where((a) => ((a['slug'] as String?) ?? '').startsWith(prefix))
                .toList();
          }
          _cachedCatalog = fetched;
          _cachedCatalogKey = cacheKey;
        }
        final articles = _cachedCatalog;
        final lenses = resolveTraditionLensCatalog().map((l) => KbLocalizer.localizeLens(l, activeLang)).toList();
        final categories = <(String, String)>[
          for (final raw in const [
            ('all', 'All'),
            ('signs', 'Zodiac Signs (12)'),
            ('decans', 'Decans / Faces (36)'),
            ('stars', 'Fixed Stars'),
            ('mansions', 'Lunar Mansions (28)'),
            ('nakshatras', 'Nakshatras (27)'),
            ('houses', 'Houses / Bhavas (12)'),
            ('bodies', 'Celestial Bodies (NASA)'),
            ('astronomy', 'Astronomy & Concepts'),
            ('traditions', 'Traditions & Terms'),
            ('relationships', 'Relationships & Synastry'),
            ('sabian_symbols', 'Sabian Symbols (360°)'),
            ('user_notes', 'My Notes'),
            ('years_of_life', 'Years of Life (0–120)'),
            ('transits', 'Returns & Transits'),
            ('aspects', 'Aspects'),
            ('lunations', 'Moon Phases'),
            ('cycles', 'Mundane Cycles'),
          ])
            (raw.$1, KbLocalizer.localizeCategory(raw.$1, raw.$2, activeLang)),
        ];

        return Column(
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 12, 16, 8),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  TextField(
                    key: const Key('kb_search_field'),
                    decoration: InputDecoration(
                      prefixIcon: const Icon(PIcons.search, size: 18),
                      hintText: l10n.kbSearchHint,
                    ),
                    onChanged: (v) => setState(() => _search = v),
                  ),
                  const SizedBox(height: 8),
                  // Status first, buttons at the end; long translations or large
                  // text move the buttons to the next line instead of overflowing.
                  Wrap(
                    alignment: WrapAlignment.spaceBetween,
                    crossAxisAlignment: WrapCrossAlignment.center,
                    spacing: 6,
                    runSpacing: 6,
                    children: [
                      Text(
                        ctrl.knowledgeLenses.showAllLenses
                            ? l10n.kbAllLensesActive
                            : l10n.kbSomeLensesActive(
                                ctrl.knowledgeLenses.enabledLenses.length,
                              ),
                        style: TextStyle(
                          color: AppTheme.textMuted,
                          fontSize: 11,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                      Wrap(
                        spacing: 6,
                        runSpacing: 6,
                        children: [
                          OutlinedButton.icon(
                            key: const Key('kb_lenses_manage_btn'),
                            style: OutlinedButton.styleFrom(
                              visualDensity: AppDensity.compact,
                              padding: const EdgeInsets.symmetric(
                                  horizontal: 10, vertical: 6),
                            ),
                            onPressed: () => showTraditionLensesSheet(context),
                            icon: const Icon(PIcons.filter_alt_outlined, size: 15),
                            label: Text(l10n.kbLensesButton,
                                style: const TextStyle(fontSize: 11.5)),
                          ),
                          FilledButton.tonalIcon(
                            key: const Key('kb_contribute_btn'),
                            style: FilledButton.styleFrom(
                              visualDensity: AppDensity.compact,
                              padding: const EdgeInsets.symmetric(
                                  horizontal: 10, vertical: 6),
                            ),
                            onPressed: () async {
                              final added =
                                  await showKnowledgeEntryEditorSheet(context);
                              if (added != null && context.mounted) {
                                ScaffoldMessenger.of(context).showSnackBar(
                                  SnackBar(
                                    content: Text(
                                        'Added "${added['title']}" to Knowledgebase (backed up with Vault).'),
                                  ),
                                );
                              }
                            },
                            icon: const Icon(PIcons.add_rounded, size: 15),
                            label: Text(l10n.kbContributeButton,
                                style: const TextStyle(fontSize: 11.5)),
                          ),
                        ],
                      ),
                    ],
                  ),
                  const SizedBox(height: 8),
                  TraditionLensChipBar(
                    lenses: lenses,
                    onOpenSheet: () => showTraditionLensesSheet(context),
                  ),
                  const SizedBox(height: 8),
                  SingleChildScrollView(
                    scrollDirection: Axis.horizontal,
                    child: Row(
                      children: [
                        if (_activeTagFilter != null)
                          Padding(
                            padding: const EdgeInsets.only(right: 6),
                            child: InputChip(
                              label: Text('#$_activeTagFilter',
                                  style: const TextStyle(fontSize: 11)),
                              onDeleted: () =>
                                  setState(() => _activeTagFilter = null),
                            ),
                          ),
                        ...categories.map(
                          (c) => Padding(
                            padding: const EdgeInsets.only(right: 6),
                            child: ChoiceChip(
                              key: Key('kb_cat_${c.$1}'),
                              label: Text(c.$2,
                                  style: const TextStyle(fontSize: 11)),
                              selected: _category == c.$1,
                              onSelected: (_) =>
                                  setState(() => _category = c.$1),
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                  if (_category == 'years_of_life') ...[
                    const SizedBox(height: 8),
                    Container(
                      key: const Key('kb_year_jump_bar'),
                      padding: const EdgeInsets.fromLTRB(10, 8, 10, 8),
                      decoration: BoxDecoration(
                        color: AppTheme.surface.withValues(alpha: 0.65),
                        borderRadius: BorderRadius.circular(12),
                        border: Border.all(color: AppTheme.border),
                      ),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          Row(
                            children: [
                              Expanded(
                                child: TextField(
                                  key: const Key('kb_year_jump_field'),
                                  controller: _ageJumpCtrl,
                                  keyboardType: TextInputType.number,
                                  inputFormatters: [
                                    FilteringTextInputFormatter.digitsOnly,
                                  ],
                                  decoration: InputDecoration(
                                    isDense: true,
                                    contentPadding: const EdgeInsets.symmetric(
                                        horizontal: 10, vertical: 8),
                                    hintText: l10n.toolKbJumpToAgeHint(kMaxYearOfLifeAge),
                                    errorText: _ageJumpError,
                                  ),
                                  onSubmitted: (_) => _openYearByInput(),
                                ),
                              ),
                              const SizedBox(width: 8),
                              FilledButton.tonal(
                                key: const Key('kb_year_jump_open_btn'),
                                style: FilledButton.styleFrom(
                                  visualDensity: AppDensity.compact,
                                  padding: const EdgeInsets.symmetric(
                                      horizontal: 12, vertical: 9),
                                ),
                                onPressed: _openYearByInput,
                                child: Text(l10n.actionOpen,
                                    style: const TextStyle(fontSize: 12)),
                              ),
                            ],
                          ),
                          const SizedBox(height: 6),
                          SingleChildScrollView(
                            scrollDirection: Axis.horizontal,
                            child: Row(
                              children: _yearMilestones
                                  .map(
                                    (m) => Padding(
                                      padding: const EdgeInsets.only(right: 6),
                                      child: ActionChip(
                                        key: Key('kb_year_quick_${m.$1}'),
                                        visualDensity: AppDensity.compact,
                                        label: Text('${l10n.toolKbAgeLabel(m.$1)}${m.$2.substring(m.$2.lastIndexOf(' '))}',
                                            style:
                                                const TextStyle(fontSize: 10.5)),
                                        onPressed: () =>
                                            showKnowledgebaseArticleSheet(
                                          context,
                                          slug: 'kb://years/age-${m.$1}',
                                          onLoadPreset: widget.onLoadPreset,
                                        ),
                                      ),
                                    ),
                                  )
                                  .toList(),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],
                  if (_category == 'sabian_symbols') ...[
                    const SizedBox(height: 8),
                    Container(
                      key: const Key('kb_sabian_jump_bar'),
                      padding: const EdgeInsets.fromLTRB(10, 8, 10, 8),
                      decoration: BoxDecoration(
                        color: AppTheme.surface.withValues(alpha: 0.65),
                        borderRadius: BorderRadius.circular(12),
                        border: Border.all(color: AppTheme.border),
                      ),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          SingleChildScrollView(
                            scrollDirection: Axis.horizontal,
                            child: Row(
                              children: [
                                Padding(
                                  padding: const EdgeInsets.only(right: 6),
                                  child: ChoiceChip(
                                    key: const Key('kb_sabian_sign_all'),
                                    visualDensity: AppDensity.compact,
                                    label: Text(l10n.toolKbAllSigns360,
                                        style: TextStyle(fontSize: 10.5)),
                                    selected: _sabianSignFilter == 'all',
                                    onSelected: (_) => setState(
                                        () => _sabianSignFilter = 'all'),
                                  ),
                                ),
                                ...kZodiacSignKbCatalog.map(
                                  (s) => Padding(
                                    padding: const EdgeInsets.only(right: 6),
                                    child: ChoiceChip(
                                      key: Key('kb_sabian_sign_${s.slug}'),
                                      visualDensity: AppDensity.compact,
                                      label: Text('${s.glyph} ${localizeAstroName(l10n, s.name)}',
                                          style:
                                              const TextStyle(fontSize: 10.5)),
                                      selected: _sabianSignFilter == s.slug,
                                      onSelected: (_) => setState(
                                          () => _sabianSignFilter = s.slug),
                                    ),
                                  ),
                                ),
                              ],
                            ),
                          ),
                          const SizedBox(height: 6),
                          Row(
                            children: [
                              Expanded(
                                child: TextField(
                                  key: const Key('kb_sabian_deg_field'),
                                  controller: _sabianDegCtrl,
                                  keyboardType: TextInputType.number,
                                  inputFormatters: [
                                    FilteringTextInputFormatter.digitsOnly,
                                  ],
                                  decoration: InputDecoration(
                                    isDense: true,
                                    contentPadding: const EdgeInsets.symmetric(
                                        horizontal: 10, vertical: 8),
                                    hintText:
                                        l10n.toolKbSabianDegreeHint(localizeAstroName(l10n, _sabianSignFilter == 'all' ? 'Aries' : kZodiacSignKbCatalog.firstWhere((e) => e.slug == _sabianSignFilter).name)),
                                    errorText: _sabianDegError,
                                  ),
                                  onSubmitted: (_) => _openSabianByInput(),
                                ),
                              ),
                              const SizedBox(width: 8),
                              FilledButton.tonal(
                                key: const Key('kb_sabian_jump_open_btn'),
                                style: FilledButton.styleFrom(
                                  visualDensity: AppDensity.compact,
                                  padding: const EdgeInsets.symmetric(
                                      horizontal: 12, vertical: 9),
                                ),
                                onPressed: _openSabianByInput,
                                child: Text(l10n.actionOpen,
                                    style: const TextStyle(fontSize: 12)),
                              ),
                            ],
                          ),
                          const SizedBox(height: 6),
                          Wrap(
                            spacing: 6,
                            runSpacing: 4,
                            children: [
                              ActionChip(
                                key: const Key('kb_sabian_overview_btn'),
                                visualDensity: AppDensity.compact,
                                label: Text(l10n.toolKbAboutSabian,
                                    style: TextStyle(fontSize: 10.5)),
                                onPressed: () => showKnowledgebaseArticleSheet(
                                  context,
                                  slug: 'kb://traditions/sabian-symbols',
                                  onLoadPreset: widget.onLoadPreset,
                                ),
                              ),
                            ],
                          ),
                        ],
                      ),
                    ),
                  ],
                ],
              ),
            ),
            Expanded(
              child: articles.isEmpty
                  ? Center(
                      child: SingleChildScrollView(
                        padding: const EdgeInsets.all(24),
                        child: Column(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Icon(PIcons.menu_book_outlined,
                                size: 40, color: AppTheme.textMuted),
                            const SizedBox(height: 10),
                            Text(
                              l10n.toolKbNoEntriesMatch,
                              textAlign: TextAlign.center,
                              style: TextStyle(
                                color: AppTheme.textMuted,
                                fontSize: 13,
                              ),
                            ),
                            const SizedBox(height: 12),
                            Wrap(
                              spacing: 8,
                              children: [
                                ElevatedButton.icon(
                                  key: const Key('kb_empty_show_all_lenses_btn'),
                                  onPressed: () {
                                    setState(() {
                                      _category = 'all';
                                      _search = '';
                                      _activeTagFilter = null;
                                    });
                                    AppThemeController.instance
                                        .enableAllKnowledgeLenses();
                                  },
                                  icon: const Icon(PIcons.auto_awesome_rounded,
                                      size: 16),
                                  label: Text(l10n.toolKbActivateAllLenses),
                                ),
                                OutlinedButton.icon(
                                  onPressed: () =>
                                      showKnowledgeEntryEditorSheet(context),
                                  icon: const Icon(PIcons.add_rounded, size: 16),
                                  label: Text(l10n.toolKbAddCustomEntry),
                                ),
                              ],
                            ),
                          ],
                        ),
                      ),
                    )
                  : ListView.builder(
                      padding: const EdgeInsets.fromLTRB(16, 4, 16, 24),
                      itemCount: articles.length,
                      itemBuilder: (ctx, idx) {
                        final a = articles[idx];
                        final imgAsset = a['imageAsset'] as String?;
                        final trads = ((a['traditions'] as List?) ?? const [])
                            .map((e) => e.toString())
                            .toList();
                        final uTags = ((a['userTags'] as List?) ?? const [])
                            .map((e) => e.toString())
                            .toList();
                        final isMine = a['isUserContributed'] == true;
                        final tileNakIdx = parseNakshatraSlugIndex(
                          (a['slug'] as String?) ?? '',
                        );
                        final tileHouseIdx = parseHouseSlugIndex(
                          (a['slug'] as String?) ?? '',
                        );

                        return Card(
                          margin: const EdgeInsets.only(bottom: 8),
                          child: ListTile(
                            key: Key('kb_article_tile_${a['slug']}'),
                            leading: tileNakIdx != null
                                ? Container(
                                    width: 44,
                                    height: 44,
                                    alignment: Alignment.center,
                                    decoration: BoxDecoration(
                                      color: AppTheme.gold
                                          .withValues(alpha: 0.12),
                                      borderRadius: BorderRadius.circular(10),
                                      border: Border.all(
                                        color: AppTheme.gold
                                            .withValues(alpha: 0.4),
                                      ),
                                    ),
                                    child: NakshatraPictogramIcon(
                                      index: tileNakIdx,
                                      size: 22,
                                      color: AppTheme.secondary,
                                    ),
                                  )
                                : tileHouseIdx != null
                                    ? Container(
                                        width: 44,
                                        height: 44,
                                        alignment: Alignment.center,
                                        decoration: BoxDecoration(
                                          color: AppTheme.primary
                                              .withValues(alpha: 0.14),
                                          borderRadius:
                                              BorderRadius.circular(10),
                                          border: Border.all(
                                            color: AppTheme.primary
                                                .withValues(alpha: 0.45),
                                          ),
                                        ),
                                        child: Text(
                                          kHouseKbCatalog[tileHouseIdx].roman,
                                          style: TextStyle(
                                            color: AppTheme.primaryText,
                                            fontSize: 13,
                                            fontWeight: FontWeight.w800,
                                          ),
                                        ),
                                      )
                                    : (imgAsset != null && imgAsset.isNotEmpty)
                                ? ClipRRect(
                                    borderRadius: BorderRadius.circular(8),
                                    child: SizedBox(
                                      width: 48,
                                      height: 48,
                                      child: Image.asset(
                                        imgAsset,
                                        fit: BoxFit.cover,
                                        cacheWidth: 360,
                                        errorBuilder: (_, _, _) => Center(
                                          child: Text(
                                            (a['symbol'] as String?) ?? '◈',
                                            style: TextStyle(
                                              fontFamily: 'AstroSymbols',
                                              fontSize: 20,
                                              color: AppTheme.secondary,
                                            ),
                                          ),
                                        ),
                                      ),
                                    ),
                                  )
                                : (a['category'] == 'years_of_life')
                                    ? Container(
                                        width: 42,
                                        height: 42,
                                        alignment: Alignment.center,
                                        decoration: BoxDecoration(
                                          color: AppTheme.primary
                                              .withValues(alpha: 0.14),
                                          borderRadius:
                                              BorderRadius.circular(10),
                                          border: Border.all(
                                            color: AppTheme.primary
                                                .withValues(alpha: 0.35),
                                          ),
                                        ),
                                        child: Text(
                                          (a['symbol'] as String?) ?? '0',
                                          style: TextStyle(
                                            fontSize: 14,
                                            fontWeight: FontWeight.w800,
                                            color: AppTheme.secondary,
                                          ),
                                        ),
                                      )
                                    : Text(
                                        (a['symbol'] as String?) ?? '◈',
                                        style: TextStyle(
                                          fontFamily: 'AstroSymbols',
                                          fontSize: 20,
                                          color: AppTheme.secondary,
                                        ),
                                      ),
                            title: Row(
                              children: [
                                Expanded(
                                  child: Text(
                                    (a['title'] as String?) ?? '',
                                    style: TextStyle(
                                      color: AppTheme.text,
                                      fontWeight: FontWeight.w700,
                                      fontSize: 13.5,
                                    ),
                                  ),
                                ),
                                if (isMine) ...[
                                  const SizedBox(width: 6),
                                  Container(
                                    padding: const EdgeInsets.symmetric(
                                        horizontal: 6, vertical: 2),
                                    decoration: BoxDecoration(
                                      color:
                                          AppTheme.gold.withValues(alpha: 0.16),
                                      borderRadius: BorderRadius.circular(6),
                                    ),
                                    child: Text(
                                      l10n.toolKbMyNote,
                                      style: TextStyle(
                                        color: AppTheme.gold,
                                        fontSize: 9,
                                        fontWeight: FontWeight.w800,
                                      ),
                                    ),
                                  ),
                                ],
                              ],
                            ),
                            subtitle: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  '${a['subtitle']} • ${a['slug']}',
                                  maxLines: 2,
                                  overflow: TextOverflow.ellipsis,
                                  style: TextStyle(
                                    color: AppTheme.textMuted,
                                    fontSize: 11,
                                  ),
                                ),
                                if (trads.isNotEmpty || uTags.isNotEmpty) ...[
                                  const SizedBox(height: 5),
                                  Wrap(
                                    spacing: 4,
                                    runSpacing: 4,
                                    children: [
                                      for (final t in trads.take(3))
                                        Container(
                                          padding: const EdgeInsets.symmetric(
                                              horizontal: 6, vertical: 1.5),
                                          decoration: BoxDecoration(
                                            color: colorForTraditionLens(t)
                                                .withValues(alpha: 0.13),
                                            borderRadius:
                                                BorderRadius.circular(6),
                                          ),
                                          child: Text(
                                            labelForTraditionLens(t),
                                            style: TextStyle(
                                              color: colorForTraditionLens(t),
                                              fontSize: 9.5,
                                              fontWeight: FontWeight.w700,
                                            ),
                                          ),
                                        ),
                                      for (final tg in uTags.take(2))
                                        InkWell(
                                          onTap: () => setState(
                                              () => _activeTagFilter = tg),
                                          child: Text(
                                            '#$tg',
                                            style: TextStyle(
                                              color: AppTheme.secondary,
                                              fontSize: 10,
                                              fontWeight: FontWeight.w700,
                                            ),
                                          ),
                                        ),
                                    ],
                                  ),
                                ],
                              ],
                            ),
                            trailing: Icon(PIcons.chevron_right_rounded,
                                color: AppTheme.textMuted),
                            onTap: () => showKnowledgebaseArticleSheet(
                              context,
                              slug: (a['slug'] as String?) ?? '',
                              onLoadPreset: widget.onLoadPreset,
                            ),
                          ),
                        );
                      },
                    ),
            ),
          ],
        );
      },
    );
  }
}

// ── Hidden experiments ─────────────────────────────────────────────────────

typedef _L = String Function(AppLocalizations l);
typedef ExperimentUnlockText = ({
  String id,
  _L blurb,
  _L turnOn,
  _L turnOff,
  _L onMessage,
  _L offMessage,
});

/// The only way into the hidden modes: a card at the end of one article each.
final Map<String, ExperimentUnlockText> kExperimentUnlockArticles = {
  'kb://traditions/human-design': (
    id: 'human_design',
    blurb: (l) => l.toolExpHumanDesignBlurb,
    turnOn: (l) => l.toolExpHumanDesignTurnOn,
    turnOff: (l) => l.toolExpHumanDesignTurnOff,
    onMessage: (l) => l.toolExpHumanDesignOnMessage,
    offMessage: (l) => l.toolExpHumanDesignOffMessage,
  ),
  'kb://traditions/tarot': (
    id: 'tarot',
    blurb: (l) => l.toolExpTarotBlurb,
    turnOn: (l) => l.toolExpTarotTurnOn,
    turnOff: (l) => l.toolExpTarotTurnOff,
    onMessage: (l) => l.toolExpTarotOnMessage,
    offMessage: (l) => l.toolExpTarotOffMessage,
  ),
  // Turning this one on goes through showNumerologyDisclaimer first.
  'kb://traditions/numerology': (
    id: kNumerologyExperiment,
    blurb: (l) => l.numerologyUnlockBlurb,
    turnOn: (l) => l.numerologyUnlockTurnOn,
    turnOff: (l) => l.numerologyUnlockTurnOff,
    onMessage: (l) => l.numerologyUnlockOnMessage,
    offMessage: (l) => l.numerologyUnlockOffMessage,
  ),
};

/// Switch for the hidden experiment tied to [slug]; nothing for other articles.
class ExperimentUnlockCard extends StatelessWidget {
  final String slug;
  const ExperimentUnlockCard({super.key, required this.slug});

  @override
  Widget build(BuildContext context) {
    final exp = kExperimentUnlockArticles[slug];
    if (exp == null) return const SizedBox.shrink();
    return ListenableBuilder(
      listenable: AppThemeController.instance,
      builder: (context, _) {
        final ctrl = AppThemeController.instance;
        final l10n = l10nOf(context);
        final on = ctrl.isExperimentUnlocked(exp.id);
        return Container(
          key: Key('experiment_unlock_card_${exp.id}'),
          padding: const EdgeInsets.all(12),
          decoration: BoxDecoration(
            color: AppTheme.secondary.withValues(alpha: 0.08),
            borderRadius: BorderRadius.circular(12),
            border: Border.all(color: AppTheme.secondary.withValues(alpha: 0.4)),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                l10n.toolExperimentalBadge,
                style: TextStyle(
                  color: AppTheme.secondary,
                  fontSize: 10,
                  fontWeight: FontWeight.w800,
                  letterSpacing: 1.0,
                ),
              ),
              const SizedBox(height: 6),
              Text(exp.blurb(l10n),
                  style: TextStyle(color: AppTheme.text, fontSize: 13, height: 1.4)),
              const SizedBox(height: 10),
              FilledButton.icon(
                key: Key('experiment_unlock_button_${exp.id}'),
                icon: Icon(on ? PIcons.visibility_off_outlined : PIcons.public_rounded,
                    size: 16),
                label: Text(on ? exp.turnOff(l10n) : exp.turnOn(l10n)),
                onPressed: () async {
                  if (!on &&
                      exp.id == kNumerologyExperiment &&
                      !await showNumerologyDisclaimer(context)) {
                    return;
                  }
                  if (!context.mounted) return;
                  ctrl.setExperimentUnlocked(exp.id, !on);
                  final msg = on ? exp.offMessage(l10n) : exp.onMessage(l10n);
                  announceForAccessibility(context, msg);
                  ScaffoldMessenger.maybeOf(context)
                      ?.showSnackBar(SnackBar(content: Text(msg)));
                },
              ),
            ],
          ),
        );
      },
    );
  }
}
