import 'package:flutter/material.dart';

import '../icons/parabola_icons.dart';
import '../services/report_service.dart';
import '../theme.dart';
import 'report_problem_sheet.dart';

/// A small, always-tappable "Beta" pill for the chart surface.
///
/// It is not a tooltip that follows the pointer: it is a real button, reachable
/// by keyboard and screen reader, so the explanation is never hover-only.
class BetaNoticeBadge extends StatelessWidget {
  final VoidCallback? onDismiss;

  const BetaNoticeBadge({super.key, this.onDismiss});

  @override
  Widget build(BuildContext context) {
    return Material(
      color: AppTheme.surface.withValues(alpha: 0.94),
      elevation: 2,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(AppRadius.pill),
        side: BorderSide(color: AppTheme.secondary.withValues(alpha: 0.5)),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          TouchTarget(
            child: Semantics(
              button: true,
              label: 'About the PARABOLA beta and how to send feedback',
              excludeSemantics: true,
              child: InkWell(
                key: const Key('beta_notice_badge'),
                onTap: () => showBetaInfoSheet(context),
                borderRadius: BorderRadius.circular(AppRadius.pill),
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(10, 5, 6, 5),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Icon(
                        PIcons.info_outline_rounded,
                        size: 14,
                        color: AppTheme.secondary,
                      ),
                      const SizedBox(width: 5),
                      Text(
                        'Beta',
                        style: AppText.micro(context).copyWith(
                          color: AppTheme.text,
                          fontWeight: FontWeight.w800,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
          if (onDismiss != null)
            TouchTarget(
              child: Semantics(
                button: true,
                label: 'Hide the beta notice',
                excludeSemantics: true,
                child: InkWell(
                  key: const Key('beta_notice_dismiss_btn'),
                  onTap: onDismiss,
                  customBorder: const CircleBorder(),
                  child: Padding(
                    padding: const EdgeInsets.fromLTRB(2, 5, 6, 5),
                    child: Icon(
                      PIcons.close_rounded,
                      size: 13,
                      color: AppTheme.textMuted,
                    ),
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  }
}

/// Explains the beta and offers the two useful paths out: share an idea or
/// report a problem. Both open the existing anonymous report sheet.
Future<void> showBetaInfoSheet(BuildContext context) {
  return showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    useSafeArea: true,
    backgroundColor: AppTheme.surface,
    showDragHandle: true,
    builder: (sheetContext) => _BetaInfoSheet(rootContext: context),
  );
}

class _BetaInfoSheet extends StatelessWidget {
  final BuildContext rootContext;

  const _BetaInfoSheet({required this.rootContext});

  @override
  Widget build(BuildContext context) {
    return SingleChildScrollView(
      key: const Key('beta_info_sheet'),
      padding: const EdgeInsets.fromLTRB(20, 4, 20, 20),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(PIcons.info_outline_rounded, color: AppTheme.secondary, size: 22),
              const SizedBox(width: 9),
              Expanded(
                child: Text(
                  'PARABOLA is in beta',
                  style: AppText.title(context).copyWith(
                    color: AppTheme.text,
                    fontWeight: FontWeight.w800,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 10),
          Text(
            'This is an early version, tested with a small group of people. '
            'Some parts may look or behave differently while we finish them. '
            'That is expected, not something you did wrong.',
            style: AppText.body(context).copyWith(
              color: AppTheme.text,
              height: 1.45,
            ),
          ),
          const SizedBox(height: 10),
          Text(
            'If something confuses you, that is useful information. Tell us '
            'what you expected and what happened. Reports are anonymous '
            'unless you add your email.',
            style: AppText.body(context).copyWith(
              color: AppTheme.textMuted,
              height: 1.45,
            ),
          ),
          const SizedBox(height: 18),
          SizedBox(
            width: double.infinity,
            child: FilledButton.icon(
              key: const Key('beta_share_idea_btn'),
              onPressed: () {
                Navigator.pop(context);
                showReportProblemSheet(rootContext,
                    initialKind: ReportKind.idea);
              },
              style: FilledButton.styleFrom(
                backgroundColor: AppTheme.primary,
                foregroundColor: AppTheme.background,
                minimumSize: Size(0, AppDensity.hit(context)),
              ),
              icon: const Icon(PIcons.auto_awesome_rounded, size: 18),
              label: const Text('Share an idea or suggestion'),
            ),
          ),
          const SizedBox(height: 8),
          SizedBox(
            width: double.infinity,
            child: OutlinedButton.icon(
              key: const Key('beta_report_problem_btn'),
              onPressed: () {
                Navigator.pop(context);
                showReportProblemSheet(rootContext,
                    initialKind: ReportKind.problem);
              },
              style: OutlinedButton.styleFrom(
                foregroundColor: AppTheme.text,
                side: BorderSide(color: AppTheme.border),
                minimumSize: Size(0, AppDensity.hit(context)),
              ),
              icon: const Icon(PIcons.bug_report_outlined, size: 18),
              label: const Text('Report a problem'),
            ),
          ),
          const SizedBox(height: 8),
          Align(
            alignment: Alignment.center,
            child: TextButton(
              key: const Key('beta_dismiss_btn'),
              onPressed: () => Navigator.pop(context),
              child: const Text('Keep exploring'),
            ),
          ),
        ],
      ),
    );
  }
}
