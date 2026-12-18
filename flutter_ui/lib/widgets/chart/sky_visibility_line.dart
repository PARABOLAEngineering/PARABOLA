import 'package:flutter/material.dart';

import '../../l10n/parabola_l10n.dart';
import '../../theme.dart';
import '../../utils/civil_time.dart';

/// One quiet line under a body's chips: whether it can really be seen from the
/// chart's place right now, and its Hellenistic phasis (a heliacal event or a
/// station within 7 days). Renders nothing when the engine had no place.
class SkyVisibilityLine extends StatelessWidget {
  /// A planetary-phenomena item (camelCase keys from the core).
  final Map<String, dynamic> pheno;

  const SkyVisibilityLine({super.key, required this.pheno});

  @override
  Widget build(BuildContext context) {
    final l10n = l10nOf(context);
    final parts = <String>[];
    final visible = pheno['actuallyVisible'];
    if (visible is bool) {
      final margin = (pheno['visibilityMarginMag'] as num?)?.toDouble();
      parts.add(visible && margin != null
          ? l10n.chartSkyVisibleMargin(margin.toStringAsFixed(1))
          : visible
              ? l10n.chartSkyVisibleMargin('0')
              : l10n.chartSkyNotVisible);
    }
    final phasis = pheno['phasis'];
    if (phasis is Map && phasis['jdUt'] is num && phasis['kind'] is String) {
      parts.add(l10n.chartPhasisLine(
        l10n.chartPhasisEvent(phasis['kind'] as String),
        formatJdDay((phasis['jdUt'] as num).toDouble(), context: context),
      ));
    }
    if (parts.isEmpty) return const SizedBox.shrink();
    final text = parts.join(' • ');
    return Semantics(
      container: true,
      label: text,
      child: ExcludeSemantics(
        child: Text(
          text,
          key: const Key('sky_visibility_line'),
          style: TextStyle(color: AppTheme.textMuted, fontSize: 11),
        ),
      ),
    );
  }
}
