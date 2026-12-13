import 'package:flutter/material.dart';

import '../theme.dart';

/// A loading placeholder that mirrors the shape of the content it replaces.
///
/// Static by design: a shimmer ticker would keep frames scheduled for as long
/// as the vault is being read, which costs battery on a phone and makes every
/// widget test that pumps-and-settles wait forever. The gradient alone reads
/// as "loading" because it is the same shape and tone as the real card.
class SkeletonBox extends StatelessWidget {
  final double? width;
  final double height;
  final BorderRadius radius;

  const SkeletonBox({
    super.key,
    this.width,
    required this.height,
    this.radius = const BorderRadius.all(Radius.circular(AppRadius.chip)),
  });

  @override
  Widget build(BuildContext context) {
    final base = AppTheme.surfaceHighlight;
    final sheen = AppTheme.textMuted.withValues(alpha: 0.10);
    return Container(
      width: width,
      height: height,
      decoration: BoxDecoration(
        borderRadius: radius,
        gradient: LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [
            base.withValues(alpha: 0.55),
            sheen,
            base.withValues(alpha: 0.40),
          ],
          stops: const [0.0, 0.55, 1.0],
        ),
      ),
    );
  }
}

/// Placeholder for one dashboard case card.
class SkeletonCaseCard extends StatelessWidget {
  const SkeletonCaseCard({super.key});

  @override
  Widget build(BuildContext context) {
    final radius = BorderRadius.circular(AppRadius.card);
    return Padding(
      padding: const EdgeInsets.only(bottom: AppSpace.md),
      child: DecoratedBox(
        decoration: BoxDecoration(
          borderRadius: radius,
          border: Border.all(
            color: AppTheme.border.withValues(alpha: 0.6),
          ),
        ),
        child: Padding(
          padding: const EdgeInsets.all(AppSpace.lg),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  const SkeletonBox(
                    width: 34,
                    height: 34,
                    radius: BorderRadius.all(
                      Radius.circular(AppRadius.card),
                    ),
                  ),
                  const SizedBox(width: AppSpace.md),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: const [
                        SkeletonBox(width: 140, height: 13),
                        SizedBox(height: AppSpace.sm),
                        SkeletonBox(width: 96, height: 10),
                      ],
                    ),
                  ),
                ],
              ),
              const SizedBox(height: AppSpace.md),
              const SkeletonBox(width: 220, height: 10),
              const SizedBox(height: AppSpace.sm),
              const SkeletonBox(width: 180, height: 10),
            ],
          ),
        ),
      ),
    );
  }
}

/// Placeholder list for the vault, three cards tall.
class SkeletonCaseList extends StatelessWidget {
  final int count;

  const SkeletonCaseList({super.key, this.count = 3});

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(
        AppSpace.lg,
        AppSpace.sm,
        AppSpace.lg,
        AppSpace.xxl,
      ),
      child: Column(
        children: [
          for (var i = 0; i < count; i++) const SkeletonCaseCard(),
        ],
      ),
    );
  }
}
