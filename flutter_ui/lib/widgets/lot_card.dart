import 'package:flutter/material.dart';

import '../ffi_bridge.dart';
import '../l10n/parabola_l10n.dart';
import '../services/learning_trail.dart';
import '../services/suggestion_service.dart';
import '../theme.dart';
import 'knowledgebase_sheet.dart';

const String kZrArticleSlug = 'kb://traditions/zodiacal-releasing';

/// Opens the compact card for a lot ("Eros", "Fortune"). [chartArgs] are the
/// '/zr_view' arguments of the chart the lot belongs to.
Future<void> showLotCard(
  BuildContext context, {
  required String lotName,
  Map<String, dynamic>? chartArgs,
}) {
  final info =
      ParabolaBridge.isAvailable ? ParabolaBridge().getLotInfo(lotName) : null;
  if (info == null) return Future.value();
  SuggestionService.instance.focus(SuggestionService.lotNode('${info['id']}'));
  final nav = Navigator.of(context);
  return showModalBottomSheet<void>(
    context: context,
    backgroundColor: AppTheme.surface,
    isScrollControlled: true,
    shape: const RoundedRectangleBorder(
      borderRadius: BorderRadius.vertical(top: Radius.circular(16)),
    ),
    builder: (ctx) => LotCard(
      info: info,
      onRelease: info['zrLotIndex'] == null || chartArgs == null
          ? null
          : () {
              Navigator.pop(ctx);
              nav.pushNamed('/zr_view', arguments: {
                ...chartArgs,
                'initialLotIndex': (info['zrLotIndex'] as num).toInt(),
              });
            },
      onHowZr: () {
        LearningTrail.instance.start(
          kind: 'lot',
          id: '${info['id']}',
          name: '${info['name']}'.replaceFirst('Lot of ', ''),
          zrLotIndex: (info['zrLotIndex'] as num?)?.toInt(),
          chartArgs: chartArgs,
        );
        showKnowledgebaseArticleSheet(ctx, slug: kZrArticleSlug);
      },
    ),
  );
}

class LotCard extends StatelessWidget {
  final Map<String, dynamic> info;
  final VoidCallback? onRelease;
  final VoidCallback onHowZr;
  const LotCard({
    super.key,
    required this.info,
    required this.onHowZr,
    this.onRelease,
  });

  @override
  Widget build(BuildContext context) {
    final l = l10nOf(context);
    final slug = info['kbSlug'] as String?;
    final night = info['formulaNight'] as String?;
    final title = info['name'] as String;
    final meaning = info['meaning'] as String;
    final day = info['formulaDay'] as String;
    Widget action(String label, VoidCallback? onTap, {bool primary = false}) {
      final style = ButtonStyle(
          minimumSize: const WidgetStatePropertyAll(Size(0, 44)));
      return Padding(
        padding: const EdgeInsets.only(top: 8),
        child: primary
            ? FilledButton.tonal(
                onPressed: onTap, style: style, child: Text(label))
            : OutlinedButton(onPressed: onTap, style: style, child: Text(label)),
      );
    }

    return SafeArea(
      child: SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(20, 16, 20, 16),
        child: Column(
          key: const Key('lot_card'),
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Semantics(
              header: true,
              child: Text(title,
                  style: TextStyle(
                      color: AppTheme.text,
                      fontSize: 18,
                      fontWeight: FontWeight.w700)),
            ),
            const SizedBox(height: 6),
            Text(meaning,
                style: TextStyle(color: AppTheme.text, fontSize: 14)),
            const SizedBox(height: 10),
            Text(l.lotCardDay(day),
                style: TextStyle(color: AppTheme.textMuted, fontSize: 12)),
            if (night != null)
              Text(l.lotCardNight(night),
                  style: TextStyle(color: AppTheme.textMuted, fontSize: 12)),
            const SizedBox(height: 8),
            if (slug != null) action(l.lotCardAbout, () => showKnowledgebaseArticleSheet(context, slug: slug)),
            action(l.lotCardHowZr, onHowZr),
            if (onRelease != null) action(l.lotCardRelease, onRelease, primary: true),
          ],
        ),
      ),
    );
  }
}
