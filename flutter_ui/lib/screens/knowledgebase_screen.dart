import 'package:flutter/material.dart';

import '../feature_gates.dart';
import '../l10n/parabola_l10n.dart';
import '../theme.dart';
import '../widgets/ios_chrome.dart';
import '../widgets/knowledgebase_sheet.dart';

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
        icon: Icon(Icons.filter_alt_outlined, color: AppTheme.secondary),
        onPressed: () => showTraditionLensesSheet(context),
      ),
      IconButton(
        key: const Key('kb_screen_contribute_btn'),
        tooltip: l10n.kbContributeButton,
        icon: Icon(Icons.add_circle_outline_rounded, color: AppTheme.primary),
        onPressed: () => showKnowledgeEntryEditorSheet(context),
      ),
    ];

    if (!ParabolaFeatureGates.knowledgeLibraryEnabled) {
      return Scaffold(
        key: const Key('knowledgebase_screen'),
        backgroundColor: AppTheme.background,
        appBar: AppBar(
          title: Text(l10n.kbScreenTitle),
          actions: appBarActions,
        ),
        body: KnowledgebaseBrowserView(
          onLoadPreset: handleLoadPreset,
        ),
      );
    }

    return DefaultTabController(
      length: 2,
      initialIndex: initialTab.clamp(0, 1),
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
                icon: const Icon(Icons.public_rounded, size: 18),
                text: l10n.kbTabScienceTraditions,
              ),
              Tab(
                key: const Key('kb_tab_library'),
                icon: const Icon(Icons.menu_book_rounded, size: 18),
                text: l10n.kbTabClassicalLibrary,
              ),
            ],
          ),
        ),
        body: TabBarView(
          children: [
            KnowledgebaseBrowserView(
              onLoadPreset: handleLoadPreset,
            ),
            const PublicDomainLibraryView(),
          ],
        ),
      ),
    );
  }
}
