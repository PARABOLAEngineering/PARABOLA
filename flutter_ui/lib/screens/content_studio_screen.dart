import 'package:flutter/material.dart';

import '../icons/parabola_icons.dart';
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
      appBar: AppBar(title: const Text('Create & Share')),
      body: ListenableBuilder(
        listenable: ctrl,
        builder: (context, _) {
          final d = ctrl.workspacePreferences.shareDefaults;
          void set(ShareDefaultsConfig next) =>
              ctrl.updateWorkspacePreferences(ctrl.workspacePreferences.copyWith(shareDefaults: next));
          return ListView(
            padding: const EdgeInsets.fromLTRB(16, 8, 16, 32),
            children: [
              const _Header('MAKE'),
              _Tool(
                key: const Key('studio_stickers_row'),
                icon: PIcons.emoji_emotions_rounded,
                title: 'Sticker Studio',
                subtitle: 'Retrograde, aspect and vibe stickers with your own words, icon and colour',
                route: '/sticker_studio',
              ),
              _Tool(
                key: const Key('studio_motion_row'),
                icon: PIcons.videocam_rounded,
                title: 'Motion Studio',
                subtitle: 'Script or record chart videos: tooltips pop up on the planets you pick',
                route: '/motion_studio',
              ),
              _Tool(
                key: const Key('studio_carousel_row'),
                icon: PIcons.collections_bookmark_rounded,
                title: 'Carousel Studio',
                subtitle: 'Turn a chart into a 9:16 slide carousel to post',
                route: '/media_studio',
              ),
              _Tool(
                key: const Key('studio_widgets_row'),
                icon: PIcons.widgets_rounded,
                title: 'Widgets & Cards',
                subtitle: 'Home-screen widgets and PNG cards',
                route: '/widget_studio',
              ),
              const _Header('SHARE DEFAULTS'),
              Text('Every share sheet starts with these. You can still change them each time.',
                  style: TextStyle(color: AppTheme.textMuted, fontSize: 13)),
              const SizedBox(height: 8),
              SwitchListTile.adaptive(
                key: const Key('share_default_code'),
                contentPadding: EdgeInsets.zero,
                title: const Text('Show the chart code first'),
                subtitle: const Text('A short code people can type, before the QR'),
                value: d.preferChartCode,
                onChanged: (v) => set(d.copyWith(preferChartCode: v)),
              ),
              SwitchListTile.adaptive(
                key: const Key('share_default_notes'),
                contentPadding: EdgeInsets.zero,
                title: const Text('Include notes'),
                value: d.includeNotes,
                onChanged: (v) => set(d.copyWith(includeNotes: v)),
              ),
              SwitchListTile.adaptive(
                key: const Key('share_default_zr'),
                contentPadding: EdgeInsets.zero,
                title: const Text('Include Zodiacal Releasing pages'),
                value: d.includeZr,
                onChanged: (v) => set(d.copyWith(includeZr: v)),
              ),
              SwitchListTile.adaptive(
                key: const Key('share_default_diecut'),
                contentPadding: EdgeInsets.zero,
                title: const Text('Die-cut stickers'),
                subtitle: const Text('Transparent background with a white peel-off edge'),
                value: d.stickerDieCut,
                onChanged: (v) => set(d.copyWith(stickerDieCut: v)),
              ),
              const SizedBox(height: 8),
              Semantics(
                header: true,
                child: Text('QR style', style: TextStyle(color: AppTheme.text, fontWeight: FontWeight.w600)),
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
