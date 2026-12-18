import 'package:flutter/material.dart';

import '../../l10n/astro_names.dart';
import '../../l10n/locale_format.dart';
import '../../l10n/parabola_l10n.dart';
import '../../theme.dart';
import '../knowledgebase_sheet.dart';

/// One conjunction of a fixed star with a planet or angle: the contact and orb,
/// then (when the star's lore has one) a short attributed reading. The whole
/// row opens the star's article (F3: the detail leads to the whole).
class FixedStarContactRow extends StatelessWidget {
  final Map<String, dynamic> star;
  final Map<String, dynamic> contact;
  final void Function(String slug)? onOpen;

  const FixedStarContactRow({
    super.key,
    required this.star,
    required this.contact,
    this.onOpen,
  });

  @override
  Widget build(BuildContext context) {
    final l10n = l10nOf(context);
    final id = (star['id'] as String?) ?? '';
    final starName = (star['name'] as String?) ?? '';
    final target = localizeAstroName(l10n, '${contact['targetName']}');
    final orb = formatDecimal((contact['orbDeg'] as num?)?.toDouble() ?? 0.0, 2);
    final reading = ((contact['interpretation'] as String?) ?? '').trim();
    final source = ((contact['interpretationSource'] as String?) ?? '').trim();
    final slug = 'kb://stars/$id';
    return Semantics(
      button: true,
      container: true,
      excludeSemantics: true,
      label: l10n.chartStarContactSemantics(target, starName, orb, reading),
      child: InkWell(
        key: Key('fixed_star_contact_$id${contact['targetName']}'),
        borderRadius: BorderRadius.circular(8),
        onTap: () => (onOpen ??
            (s) => showKnowledgebaseArticleSheet(context, slug: s))(slug),
        child: ConstrainedBox(
          constraints: const BoxConstraints(minHeight: 44),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 6),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  l10n.chartStarContactHeading(target, orb),
                  style: TextStyle(
                    color: AppTheme.gold,
                    fontSize: 11.5,
                    fontWeight: FontWeight.w700,
                  ),
                ),
                if (reading.isNotEmpty) ...[
                  const SizedBox(height: 2),
                  Text(
                    reading,
                    style: TextStyle(
                        color: AppTheme.text, fontSize: 12, height: 1.35),
                  ),
                  if (source.isNotEmpty)
                    Text(
                      l10n.chartStarContactSource(source),
                      style:
                          TextStyle(color: AppTheme.textMuted, fontSize: 10),
                    ),
                ],
              ],
            ),
          ),
        ),
      ),
    );
  }
}
