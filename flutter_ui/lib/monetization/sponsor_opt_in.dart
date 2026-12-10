import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/semantics.dart';

import '../l10n/parabola_l10n.dart';
import '../theme.dart';
import 'ad_bridge.dart';

/// Asks once (store editions, first run or first launch after updating) whether
/// to show sponsor placements. Nothing ad-related runs before the answer, and
/// "No thanks" (or closing the dialog) keeps every ad SDK off.
Future<void> maybeAskSponsorOptIn(BuildContext context) async {
  if (!AdEditionPolicy.shouldAskSponsorOptIn) return;
  final yes = await showDialog<bool>(
    context: context,
    barrierDismissible: false,
    builder: (ctx) => const SponsorOptInDialog(),
  );
  AdEditionPolicy.setUserAllowsSponsorPlacements(yes == true);
  if (yes == true && context.mounted) {
    final msg = l10nOf(context).adsOptInAccepted;
    ScaffoldMessenger.maybeOf(context)?.showSnackBar(SnackBar(content: Text(msg)));
    SemanticsService.sendAnnouncement(View.of(context), msg, Directionality.of(context));
  }
}

class SponsorOptInDialog extends StatelessWidget {
  const SponsorOptInDialog({super.key});

  @override
  Widget build(BuildContext context) {
    final l10n = l10nOf(context);
    final data = (Platform.isAndroid || Platform.isIOS)
        ? l10n.adsOptInMobileData
        : (Platform.isWindows || Platform.isMacOS)
            ? l10n.adsOptInDesktopData
            : l10n.adsOptInHouseData;
    return AlertDialog(
      backgroundColor: AppTheme.surface,
      title: Text(l10n.adsOptInTitle),
      content: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(l10n.adsOptInBody),
            const SizedBox(height: 12),
            Text(data, style: TextStyle(color: AppTheme.textMuted)),
            const SizedBox(height: 12),
            Text(l10n.adsOptInNoData, style: TextStyle(color: AppTheme.textMuted)),
          ],
        ),
      ),
      actions: [
        // The safe choice comes first and takes focus.
        TextButton(
          key: const Key('sponsor_opt_in_decline'),
          autofocus: true,
          onPressed: () => Navigator.of(context).pop(false),
          child: Text(l10n.adsOptInDecline),
        ),
        FilledButton(
          key: const Key('sponsor_opt_in_accept'),
          onPressed: () => Navigator.of(context).pop(true),
          child: Text(l10n.adsOptInAccept),
        ),
      ],
    );
  }
}
