import 'package:flutter/material.dart';

import '../icons/parabola_icons.dart';
import '../l10n/generated/app_localizations.dart';
import '../l10n/parabola_l10n.dart';
import '../services/suggestion_service.dart';
import '../theme.dart';
import 'knowledgebase_sheet.dart';

/// The suggestion sentence: "Love & relationships: Eros?" or "What about Eros?".
String? suggestionHint(AppLocalizations l, Suggestion? s) {
  if (s == null) return null;
  return s.wildcard && s.topic != null
      ? l.suggestionWildcard(s.topic!, s.title)
      : l.suggestionDirect(s.title);
}

/// Follow [s]: record it and open its article.
void followSuggestion(BuildContext context, Suggestion s) {
  SuggestionService.instance.markFollowed();
  final slug = s.kbSlug;
  if (slug != null) showKnowledgebaseArticleSheet(context, slug: slug);
}

/// One quiet line that offers the next thing worth a look (F9).
class SuggestionSpot extends StatelessWidget {
  const SuggestionSpot({super.key});

  @override
  Widget build(BuildContext context) {
    final l = l10nOf(context);
    final still = MediaQuery.maybeDisableAnimationsOf(context) ?? false;
    return ListenableBuilder(
      listenable: SuggestionService.instance,
      builder: (context, _) {
        final s = SuggestionService.instance.current;
        final text = suggestionHint(l, s);
        return AnimatedSwitcher(
          duration: still ? Duration.zero : const Duration(milliseconds: 200),
          child: s == null || text == null
              // Keeps its line when empty, so the wheel never jumps (F9: same spot).
              ? const SizedBox(
                  key: ValueKey('none'),
                  width: double.infinity,
                  height: 44,
                )
              : Semantics(
                  key: ValueKey(s.node),
                  container: true,
                  button: true,
                  label: text,
                  hint: l.suggestionHint,
                  excludeSemantics: true,
                  child: InkWell(
                    onTap: () => followSuggestion(context, s),
                    child: ConstrainedBox(
                      constraints: const BoxConstraints(minHeight: 44),
                      child: Padding(
                        padding: const EdgeInsets.symmetric(horizontal: 16),
                        child: Row(
                          children: [
                            Icon(
                              PIcons.auto_awesome,
                              size: 16,
                              color: AppTheme.primary,
                            ),
                            const SizedBox(width: 8),
                            Expanded(
                              child: Text(
                                text,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: TextStyle(
                                  color: AppTheme.textMuted,
                                  fontSize: 13,
                                ),
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),
                ),
        );
      },
    );
  }
}

/// The small trailing button after the suggestion in Home's search field.
class SuggestionHintButton extends StatelessWidget {
  const SuggestionHintButton({super.key});

  @override
  Widget build(BuildContext context) {
    final l = l10nOf(context);
    // Listens itself: a const instance is never rebuilt by its parent.
    return ListenableBuilder(
      listenable: SuggestionService.instance,
      builder: (context, _) {
        final s = SuggestionService.instance.current;
        return IconButton(
          tooltip: suggestionHint(l, s),
          constraints: const BoxConstraints(minWidth: 44, minHeight: 44),
          icon: Icon(
            PIcons.chevron_right_rounded,
            size: 18,
            color: AppTheme.primary,
          ),
          onPressed: s == null ? null : () => followSuggestion(context, s),
        );
      },
    );
  }
}
