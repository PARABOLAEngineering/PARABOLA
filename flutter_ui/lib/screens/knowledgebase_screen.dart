import 'package:flutter/material.dart';

import '../feature_gates.dart';
import '../l10n/parabola_l10n.dart';
import '../theme.dart';
import '../widgets/ios_chrome.dart';
import '../widgets/knowledgebase_sheet.dart';
import '../widgets/kb/reading_list_view.dart';
import '../icons/parabola_icons.dart';

/// Dedicated full-screen Knowledgebase destination (`/knowledgebase`),
/// presenting NASA Full-HD scientific entries, tradition lenses, and user contributions.
class KnowledgebaseScreen extends StatelessWidget {
  const KnowledgebaseScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final l10n = l10nOf(context);
    final args =
        ModalRoute.of(context)?.settings.arguments as Map<String, dynamic>?;
    final initialTab = (args?['tab'] as num?)?.toInt() ?? 0;

    void handleLoadPreset(String presetKey) {
      Navigator.pushNamed(
        context,
        '/pattern_search',
        arguments: {'presetKey': presetKey},
      );
    }

    final appBarActions = <Widget>[
      const LanguageQuickToggleButton(),
      IconButton(
        key: const Key('kb_screen_lenses_btn'),
        tooltip: l10n.kbTraditionLensesTitle,
        icon: Icon(PIcons.filter_alt_outlined, color: AppTheme.secondary),
        onPressed: () => showTraditionLensesSheet(context),
      ),
      IconButton(
        key: const Key('kb_screen_contribute_btn'),
        tooltip: l10n.kbContributeButton,
        icon: Icon(PIcons.add_circle_outline_rounded, color: AppTheme.primary),
        onPressed: () => showKnowledgeEntryEditorSheet(context),
      ),
    ];

    if (!ParabolaFeatureGates.knowledgeLibraryEnabled) {
      return Scaffold(
        key: const Key('knowledgebase_screen'),
        backgroundColor: AppTheme.background,
        appBar: AppBar(title: Text(l10n.kbScreenTitle), actions: appBarActions),
        body: KnowledgebaseBrowserView(onLoadPreset: handleLoadPreset),
      );
    }

    return DefaultTabController(
      length: 3,
      initialIndex: initialTab.clamp(0, 2),
      child: Scaffold(
        key: const Key('knowledgebase_screen'),
        backgroundColor: AppTheme.background,
        appBar: AppBar(
          title: Text(l10n.kbScreenTitle),
          actions: appBarActions,
          bottom: TabBar(
            labelColor: AppTheme.secondary,
            unselectedLabelColor: AppTheme.textMuted,
            indicatorColor: AppTheme.primary,
            tabs: [
              Tab(
                key: const Key('kb_tab_articles'),
                icon: const Icon(PIcons.public_rounded, size: 18),
                text: l10n.kbTabScienceTraditions,
              ),
              Tab(
                key: const Key('kb_tab_library'),
                icon: const Icon(PIcons.menu_book_rounded, size: 18),
                text: l10n.kbTabClassicalLibrary,
              ),
              Tab(
                key: const Key('kb_tab_reading_list'),
                icon: const Icon(PIcons.auto_stories_rounded, size: 18),
                text: l10n.kbReadingTab,
              ),
            ],
          ),
        ),
        body: TabBarView(
          children: [
            KnowledgebaseBrowserView(onLoadPreset: handleLoadPreset),
            const PublicDomainLibraryView(),
            const ReadingListView(),
          ],
        ),
      ),
    );
  }
}
