import 'package:flutter/material.dart';

import '../../l10n/parabola_l10n.dart';
import '../../theme.dart';
import '../liquid_glass.dart';
import '../../icons/parabola_icons.dart';
import '../button_ink_well.dart';

/// One destination in the Computation Hub.
class ComputationHubAction {
  final IconData icon;
  final String title;
  final String subtitle;
  final VoidCallback onTap;
  final Color? accent;

  const ComputationHubAction({
    required this.icon,
    required this.title,
    required this.subtitle,
    required this.onTap,
    this.accent,
  });
}

/// The single entry point for chart computations.
///
/// The chart screen used to expose eight 10 pt pill buttons in three stacked
/// rows plus six app-bar icons. Apple/Xiaomi pattern: one labelled hub with
/// icons *and* one-line descriptions, ordered by recency of use.
Future<void> showComputationHubSheet(
  BuildContext context, {
  required String chartTitle,
  required List<ComputationHubAction> actions,
}) {
  return showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    backgroundColor: AppTheme.isLiquidGlass
        ? Colors.transparent
        : AppTheme.surface,
    shape: const RoundedRectangleBorder(
      borderRadius: BorderRadius.vertical(
        top: Radius.circular(AppRadius.sheet),
      ),
    ),
    builder: (sheetContext) {
      final body = _ComputationHubBody(
        chartTitle: chartTitle,
        actions: actions,
        sheetContext: sheetContext,
      );
      if (!AppTheme.isLiquidGlass) return body;
      return LiquidGlassSurface(
        borderRadius: const BorderRadius.vertical(
          top: Radius.circular(AppRadius.sheet),
        ),
        blurSigma: 22,
        refraction: 14,
        band: 18,
        specular: 0.5,
        tint: AppTheme.surface,
        tintAmount: 0.30,
        shadow: AppTheme.shadowRaised,
        child: body,
      );
    },
  );
}

class _ComputationHubBody extends StatelessWidget {
  final String chartTitle;
  final List<ComputationHubAction> actions;
  final BuildContext sheetContext;

  const _ComputationHubBody({
    required this.chartTitle,
    required this.actions,
    required this.sheetContext,
  });

  @override
  Widget build(BuildContext context) {
    final media = MediaQuery.of(context);
    return SafeArea(
      top: false,
      child: ConstrainedBox(
        constraints: BoxConstraints(maxHeight: media.size.height * 0.78),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            const SizedBox(height: AppSpace.sm),
            Center(
              child: Container(
                width: 38,
                height: 5,
                decoration: BoxDecoration(
                  color: AppTheme.textMuted.withValues(alpha: 0.45),
                  borderRadius: BorderRadius.circular(AppRadius.pill),
                ),
              ),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(
                AppSpace.xl,
                AppSpace.lg,
                AppSpace.xl,
                AppSpace.md,
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    l10nOf(context).chartHubTitle,
                    style: AppText.title(context).copyWith(
                      color: AppTheme.text,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                  const SizedBox(height: AppSpace.xs),
                  Text(
                    chartTitle,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: AppText.caption(context).copyWith(
                      color: AppTheme.textMuted,
                      fontWeight: FontWeight.w400,
                    ),
                  ),
                ],
              ),
            ),
            Flexible(
              child: SingleChildScrollView(
                padding: const EdgeInsets.fromLTRB(
                  AppSpace.lg,
                  0,
                  AppSpace.lg,
                  AppSpace.xl,
                ),
                child: LayoutBuilder(
                  builder: (context, constraints) {
                    const gap = AppSpace.md;
                    final columns = constraints.maxWidth >= 560 ? 2 : 1;
                    final tileWidth =
                        (constraints.maxWidth - gap * (columns - 1)) / columns;
                    return Wrap(
                      spacing: gap,
                      runSpacing: gap,
                      children: [
                        for (final action in actions)
                          SizedBox(
                            width: tileWidth,
                            child: _HubTile(
                              action: action,
                              onTap: () {
                                Navigator.of(sheetContext).pop();
                                // Let the sheet finish popping before pushing
                                // the destination, so the transition reads as
                                // one motion instead of two stacked routes.
                                WidgetsBinding.instance.addPostFrameCallback(
                                  (_) => action.onTap(),
                                );
                              },
                            ),
                          ),
                      ],
                    );
                  },
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _HubTile extends StatelessWidget {
  final ComputationHubAction action;
  final VoidCallback onTap;

  const _HubTile({required this.action, required this.onTap});

  @override
  Widget build(BuildContext context) {
    final accent = action.accent ?? AppTheme.secondary;
    return Material(
      color: Colors.transparent,
      clipBehavior: Clip.antiAlias,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(AppRadius.card),
        side: AppTheme.cardBorderSide,
      ),
      child: ButtonInkWell(
        onTap: onTap,
        child: Ink(
          decoration: BoxDecoration(gradient: AppTheme.cardGradient),
          child: ConstrainedBox(
            constraints: const BoxConstraints(
              minHeight: AppDensity.pointerTarget + 20,
            ),
            child: Padding(
              padding: const EdgeInsets.all(AppSpace.md),
              child: Row(
                children: [
                  Container(
                    width: 44,
                    height: 44,
                    decoration: BoxDecoration(
                      gradient: LinearGradient(
                        begin: Alignment.topLeft,
                        end: Alignment.bottomRight,
                        colors: [
                          accent.withValues(alpha: 0.22),
                          accent.withValues(alpha: 0.08),
                        ],
                      ),
                      borderRadius: BorderRadius.circular(AppRadius.chip),
                    ),
                    child: Icon(action.icon, size: 22, color: accent),
                  ),
                  const SizedBox(width: AppSpace.md),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Text(
                          action.title,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: AppText.headline(context).copyWith(
                            color: AppTheme.text,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                        const SizedBox(height: 2),
                        Text(
                          action.subtitle,
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                          style: AppText.caption(context).copyWith(
                            color: AppTheme.textMuted,
                            fontWeight: FontWeight.w400,
                          ),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(width: AppSpace.sm),
                  Icon(
                    PIcons.chevron_right_rounded,
                    size: 20,
                    color: AppTheme.textMuted,
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}
