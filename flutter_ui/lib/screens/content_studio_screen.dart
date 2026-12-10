import 'package:flutter/material.dart';

import '../icons/parabola_icons.dart';
import '../l10n/parabola_l10n.dart';
import '../theme.dart';
import '../widgets/qr_themes.dart';

/// One home for making and sharing things: Sticker Studio, Motion Studio
/// (scripted chart videos with tooltips), the carousel studio, OS widgets, and
/// the defaults every share sheet starts from.
class ContentStudioScreen extends StatelessWidget {
  const ContentStudioScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final ctrl = AppThemeController.instance;
    return Scaffold(
      key: const Key('content_studio_screen'),
      backgroundColor: AppTheme.background,
      appBar: AppBar(title: Text(l10nOf(context).toolStudioCreateShare)),
      body: ListenableBuilder(
        listenable: ctrl,
        builder: (context, _) {
          final d = ctrl.workspacePreferences.shareDefaults;
          void set(ShareDefaultsConfig next) =>
              ctrl.updateWorkspacePreferences(ctrl.workspacePreferences.copyWith(shareDefaults: next));
          return ListView(
            padding: const EdgeInsets.fromLTRB(16, 8, 16, 32),
            children: [
              _Header(l10nOf(context).toolStudioMake),
              _Tool(
                key: const Key('studio_stickers_row'),
                icon: PIcons.emoji_emotions_rounded,
                title: l10nOf(context).toolStudioStickerStudio,
                subtitle: l10nOf(context).toolStudioRetrogradeAspectAndVibeStickersWithYourOwnWo,
                route: '/sticker_studio',
              ),
              _Tool(
                key: const Key('studio_motion_row'),
                icon: PIcons.videocam_rounded,
                title: l10nOf(context).toolStudioMotionStudio,
                subtitle: l10nOf(context).toolStudioScriptOrRecordChartVideosTooltipsPopUpOnTheP,
                route: '/motion_studio',
              ),
              _Tool(
                key: const Key('studio_carousel_row'),
                icon: PIcons.collections_bookmark_rounded,
                title: l10nOf(context).toolStudioCarouselStudio,
                subtitle: l10nOf(context).toolStudioTurnAChartIntoA916SlideCarouselToPost,
                route: '/media_studio',
              ),
              _Tool(
                key: const Key('studio_audio_row'),
                icon: PIcons.volume_up_rounded,
                title: l10nOf(context).toolStudioAudioStudio,
                subtitle: l10nOf(context).toolStudioCutFadeAndMixNarrationMusicBedsAndPlanetaryT,
                route: '/audio_studio',
              ),
              _Tool(
                key: const Key('studio_widgets_row'),
                icon: PIcons.widgets_rounded,
                title: l10nOf(context).toolStudioWidgetsCards,
                subtitle: l10nOf(context).toolStudioHomeScreenWidgetsAndPngCards,
                route: '/widget_studio',
              ),
              _Header(l10nOf(context).toolStudioShareDefaults),
              Text(l10nOf(context).toolStudioEveryShareSheetStartsWithTheseYouCanStillCha,
                  style: TextStyle(color: AppTheme.textMuted, fontSize: 13)),
              const SizedBox(height: 8),
              SwitchListTile.adaptive(
                key: const Key('share_default_code'),
                contentPadding: EdgeInsets.zero,
                title: Text(l10nOf(context).toolStudioShowTheChartCodeFirst),
                subtitle: Text(l10nOf(context).toolStudioAShortCodePeopleCanTypeBeforeTheQr),
                value: d.preferChartCode,
                onChanged: (v) => set(d.copyWith(preferChartCode: v)),
              ),
              SwitchListTile.adaptive(
                key: const Key('share_default_notes'),
                contentPadding: EdgeInsets.zero,
                title: Text(l10nOf(context).toolStudioIncludeNotes),
                value: d.includeNotes,
                onChanged: (v) => set(d.copyWith(includeNotes: v)),
              ),
              SwitchListTile.adaptive(
                key: const Key('share_default_zr'),
                contentPadding: EdgeInsets.zero,
                title: Text(l10nOf(context).toolStudioIncludeZodiacalReleasingPages),
                value: d.includeZr,
                onChanged: (v) => set(d.copyWith(includeZr: v)),
              ),
              SwitchListTile.adaptive(
                key: const Key('share_default_diecut'),
                contentPadding: EdgeInsets.zero,
                title: Text(l10nOf(context).toolStudioDieCutStickers),
                subtitle: Text(l10nOf(context).toolStudioTransparentBackgroundWithAWhitePeelOffEdge),
                value: d.stickerDieCut,
                onChanged: (v) => set(d.copyWith(stickerDieCut: v)),
              ),
              const SizedBox(height: 8),
              Semantics(
                header: true,
                child: Text(l10nOf(context).toolStudioQrStyle, style: TextStyle(color: AppTheme.text, fontWeight: FontWeight.w600)),
              ),
              const SizedBox(height: 8),
              Wrap(spacing: 8, runSpacing: 8, children: [
                for (final t in QrVisualTheme.all)
                  ChoiceChip(
                    key: Key('share_default_qr_${t.id}'),
                    label: Text(t.name),
                    selected: (d.qrThemeId ?? QrVisualTheme.observatory.id) == t.id,
                    onSelected: (_) => set(d.copyWith(qrThemeId: t.id)),
                  ),
              ]),
            ],
          );
        },
      ),
    );
  }
}

class _Header extends StatelessWidget {
  final String text;
  const _Header(this.text);

  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.only(top: 20, bottom: 8),
        child: Semantics(
          header: true,
          child: Text(text,
              style: TextStyle(color: AppTheme.textMuted, fontSize: 12, fontWeight: FontWeight.w700, letterSpacing: 1)),
        ),
      );
}

class _Tool extends StatelessWidget {
  final IconData icon;
  final String title;
  final String subtitle;
  final String route;
  const _Tool({super.key, required this.icon, required this.title, required this.subtitle, required this.route});

  @override
  Widget build(BuildContext context) => Card(
        color: AppTheme.surface,
        margin: const EdgeInsets.only(bottom: 10),
        child: ListTile(
          leading: Icon(icon, color: AppTheme.secondary),
          title: Text(title, style: TextStyle(color: AppTheme.text, fontWeight: FontWeight.w600)),
          subtitle: Text(subtitle, style: TextStyle(color: AppTheme.textMuted, fontSize: 12)),
          trailing: Icon(PIcons.chevron_right_rounded, color: AppTheme.textMuted),
          onTap: () => Navigator.pushNamed(context, route),
        ),
      );
}
