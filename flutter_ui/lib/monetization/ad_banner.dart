import 'package:flutter/material.dart';

import '../l10n/parabola_l10n.dart';
import '../services/platform_service.dart';
import '../widgets/app_feedback.dart';
import '../theme.dart';
import 'ad_bridge.dart';
import 'ad_slot.dart';
import 'edition.dart';
import '../icons/parabola_icons.dart';

/// A placement that renders nothing at all in the FOSS edition.
///
/// In `foss` it returns a `const SizedBox.shrink()` and never schedules work,
/// allocates, or reaches the platform. Store editions resolve the provider once
/// and then either host a publisher banner or fall back to a house card.
class AdBannerSlot extends StatefulWidget {
  final AdSlot slot;

  /// Store editions must let the user hide a placement for the session.
  final bool dismissible;

  const AdBannerSlot({
    super.key,
    required this.slot,
    this.dismissible = true,
  });

  @override
  State<AdBannerSlot> createState() => _AdBannerSlotState();
}

class _AdBannerSlotState extends State<AdBannerSlot> {
  static final Set<String> _dismissed = <String>{};

  AdRender? _render;
  bool _loading = false;

  @override
  void initState() {
    super.initState();
    AppThemeController.instance.addListener(_onPrefsChanged);
    _load();
  }

  @override
  void dispose() {
    AppThemeController.instance.removeListener(_onPrefsChanged);
    super.dispose();
  }

  // The "Show sponsor placements" switch applies at once, both ways.
  void _onPrefsChanged() {
    if (!mounted) return;
    _load();
    setState(() {});
  }

  void _load() {
    if (!AdEditionPolicy.adsAllowed || _render != null || _loading) return;
    _loading = true;
    AdBridge.load(widget.slot).then((render) {
      _loading = false;
      if (!mounted) return;
      setState(() => _render = render);
    });
  }

  @override
  Widget build(BuildContext context) {
    if (!AdEditionPolicy.adsAllowed) return const SizedBox.shrink();
    if (_dismissed.contains(widget.slot.id)) return const SizedBox.shrink();

    final render = _render;
    if (render == null || render.isEmpty) return const SizedBox.shrink();

    switch (render.kind) {
      case AdRenderKind.none:
        return const SizedBox.shrink();
      case AdRenderKind.house:
        return HouseAdCard(
          render: render,
          onOpen: render.actionUrl.isEmpty
              ? null
              : () {
                  AdBridge.reportClick(widget.slot);
                  ParabolaPlatformService.instance.openExternalUrl(
                    render.actionUrl,
                  );
                },
          onDismiss: widget.dismissible ? _dismiss : null,
          onTurnOff: _turnOff,
        );
      case AdRenderKind.banner:
        final banner = AdBridge.buildBanner(context, widget.slot);
        if (banner == null) return const SizedBox.shrink();
        return Padding(
          padding: const EdgeInsets.only(bottom: AppSpace.md),
          child: Row(
            children: [
              Expanded(child: SizedBox(height: AdBridge.bannerHeight, child: banner)),
              _HideMenu(onDismiss: widget.dismissible ? _dismiss : null, onTurnOff: _turnOff),
            ],
          ),
        );
    }
  }

  void _dismiss() {
    setState(() => _dismissed.add(widget.slot.id));
  }

  void _turnOff() {
    final message = l10nOf(context).adsPlacementsTurnedOff;
    AdEditionPolicy.setUserAllowsSponsorPlacements(false);
    showAppToast(context, message);
  }
}

/// "Hide for now" (this session) or "Turn off sponsor placements" (saved).
class _HideMenu extends StatelessWidget {
  final VoidCallback? onDismiss;
  final VoidCallback onTurnOff;

  const _HideMenu({required this.onDismiss, required this.onTurnOff});

  @override
  Widget build(BuildContext context) {
    final l10n = l10nOf(context);
    return PopupMenuButton<VoidCallback>(
      key: const Key('ad_hide_menu'),
      tooltip: l10n.adsHidePlacement,
      iconSize: 16,
      icon: Icon(PIcons.close_rounded, color: AppTheme.textMuted),
      onSelected: (action) => action(),
      itemBuilder: (_) => [
        if (onDismiss != null) PopupMenuItem(value: onDismiss, child: Text(l10n.adsHideForNow)),
        PopupMenuItem(value: onTurnOff, child: Text(l10n.adsTurnOffPlacements)),
      ],
    );
  }
}

/// Painted, SDK-free placement (public so a store provider can fall back to it) used wherever a publisher banner is
/// unavailable (desktop store builds, no-fill, or unconfigured unit IDs).
class HouseAdCard extends StatelessWidget {
  final AdRender render;
  final VoidCallback? onOpen;
  final VoidCallback? onDismiss;
  final VoidCallback? onTurnOff;

  const HouseAdCard({super.key, required this.render, this.onOpen, this.onDismiss, this.onTurnOff});

  @override
  Widget build(BuildContext context) {
    if (render.title.isEmpty && render.body.isEmpty) {
      return const SizedBox.shrink();
    }
    final radius = BorderRadius.circular(AppRadius.card);
    return Padding(
      padding: const EdgeInsets.only(bottom: AppSpace.md),
      child: DecoratedBox(
        decoration: BoxDecoration(
          borderRadius: radius,
          border: Border.all(color: AppTheme.border.withValues(alpha: 0.55)),
          gradient: AppTheme.cardGradient,
        ),
        child: InkWell(
          borderRadius: radius,
          onTap: onOpen,
          child: Padding(
            padding: const EdgeInsets.all(AppSpace.md),
            child: Row(
              children: [
                Icon(
                  PIcons.favorite_rounded,
                  size: 18,
                  color: AppTheme.secondary.withValues(alpha: 0.85),
                ),
                const SizedBox(width: AppSpace.md),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      if (render.title.isNotEmpty)
                        Text(
                          render.title,
                          style: AppText.caption(context).copyWith(
                            color: AppTheme.text,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                      if (render.body.isNotEmpty) ...[
                        const SizedBox(height: 2),
                        Text(
                          render.body,
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                          style: AppText.micro(context).copyWith(
                            color: AppTheme.textMuted,
                            fontWeight: FontWeight.w400,
                          ),
                        ),
                      ],
                      if (render.actionLabel.isNotEmpty) ...[
                        const SizedBox(height: AppSpace.xs),
                        Text(
                          render.actionLabel,
                          style: AppText.micro(context).copyWith(
                            color: AppTheme.secondary,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                      ],
                    ],
                  ),
                ),
                if (onTurnOff case final turnOff?) _HideMenu(onDismiss: onDismiss, onTurnOff: turnOff),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
