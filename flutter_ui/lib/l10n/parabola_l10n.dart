import 'package:flutter/material.dart';

import '../theme.dart';
import 'generated/app_localizations.dart';
import 'kb_localizer.dart';
import '../icons/parabola_icons.dart';

export 'generated/app_localizations.dart';
export 'kb_localizer.dart';

/// Resolves [AppLocalizations] safely even inside isolated widget tests that do
/// not mount a full top-level localized [MaterialApp].
AppLocalizations l10nOf(BuildContext context) {
  final found = AppLocalizations.of(context);
  if (found != null) return found;
  try {
    return lookupAppLocalizations(AppThemeController.instance.activeLocale);
  } catch (_) {
    return lookupAppLocalizations(const Locale('en'));
  }
}

/// Compact pill button displayed ONLY when the investigator configured a
/// secondary language in addition to their default language, flipping UI and
/// Knowledgebase languages on the fly with one tap.
class LanguageQuickToggleButton extends StatelessWidget {
  const LanguageQuickToggleButton({super.key});

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: AppThemeController.instance,
      builder: (context, _) {
        final ctrl = AppThemeController.instance;
        if (!ctrl.hasDualLanguageToggle) return const SizedBox.shrink();
        final primaryOpt = languageOptionFor(ctrl.investigatorProfile.primaryLanguage);
        final secondaryOpt = languageOptionFor(ctrl.secondaryLanguageCode);
        final activeCode = ctrl.activeLanguageCode;
        final isPrimaryActive = activeCode == primaryOpt.code;
        final nextOpt = isPrimaryActive ? secondaryOpt : primaryOpt;
        final l10n = l10nOf(context);

        return Tooltip(
          message: l10n.profileDualToggleTooltip(nextOpt.nativeName),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 2),
            child: InkWell(
              key: const Key('dual_language_toggle_btn'),
              onTap: () => ctrl.toggleActiveLanguage(),
              borderRadius: BorderRadius.circular(14),
              child: Container(
                padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 4),
                decoration: BoxDecoration(
                  color: AppTheme.surfaceHighlight,
                  borderRadius: BorderRadius.circular(14),
                  border: Border.all(
                    color: AppTheme.secondary.withValues(alpha: 0.45),
                  ),
                ),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(
                      primaryOpt.shortBadge,
                      style: TextStyle(
                        color: isPrimaryActive
                            ? AppTheme.secondary
                            : AppTheme.textMuted,
                        fontSize: 10.5,
                        fontWeight:
                            isPrimaryActive ? FontWeight.w800 : FontWeight.w500,
                      ),
                    ),
                    Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 3),
                      child: Icon(
                        PIcons.swap_horiz_rounded,
                        size: 12,
                        color: AppTheme.textMuted,
                      ),
                    ),
                    Text(
                      secondaryOpt.shortBadge,
                      style: TextStyle(
                        color: !isPrimaryActive
                            ? AppTheme.secondary
                            : AppTheme.textMuted,
                        fontSize: 10.5,
                        fontWeight:
                            !isPrimaryActive ? FontWeight.w800 : FontWeight.w500,
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        );
      },
    );
  }
}
