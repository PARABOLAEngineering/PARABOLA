import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../services/platform_service.dart';
import '../services/support_service.dart';
import '../theme.dart';

/// Opens the pure-FOSS Support PARABOLA & Voluntary Sponsorship bottom sheet.
Future<void> showSupportParabolaSheet(BuildContext context) {
  return showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    backgroundColor: AppTheme.surface,
    shape: const RoundedRectangleBorder(
      borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
    ),
    builder: (_) => const _SupportParabolaSheet(),
  );
}

class _SupportParabolaSheet extends StatefulWidget {
  const _SupportParabolaSheet();

  @override
  State<_SupportParabolaSheet> createState() => _SupportParabolaSheetState();
}

class _SupportParabolaSheetState extends State<_SupportParabolaSheet> {
  late final List<SupportLinkOption> _supportLinks;
  bool _openingDonate = false;

  @override
  void initState() {
    super.initState();
    _supportLinks = SupportService.currentSupportLinks();
  }

  Future<void> _openUrl(String url, {String? label}) async {
    if (_openingDonate) return;
    setState(() => _openingDonate = true);
    try {
      final opened = await ParabolaPlatformService.instance.openExternalUrl(url);
      if (!mounted) return;
      if (!opened) {
        await Clipboard.setData(ClipboardData(text: url));
        if (!mounted) return;
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              'Could not launch browser directly — ${label ?? 'link'} copied to clipboard.',
            ),
          ),
        );
      }
    } finally {
      if (mounted) setState(() => _openingDonate = false);
    }
  }

  Future<void> _copyUrl(String url) async {
    await Clipboard.setData(ClipboardData(text: url));
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text('Copied link: $url')),
    );
  }

  IconData _iconForSupportId(String id) {
    switch (id) {
      case 'patreon':
        return Icons.workspace_premium_rounded;
      case 'kofi':
        return Icons.coffee_rounded;
      case 'strike':
        return Icons.bolt_rounded;
      case 'cashapp':
        return Icons.attach_money_rounded;
      case 'github_sponsors':
        return Icons.code_rounded;
      case 'x_social':
        return Icons.alternate_email_rounded;
      default:
        return Icons.favorite_rounded;
    }
  }

  Widget _buildSupportOptionRow(SupportLinkOption opt) {
    final activeUrl = opt.url;
    final key = Key(
      opt.kind == 'social' ? 'social_${opt.id}_btn' : 'sponsor_${opt.id}_btn',
    );
    return Padding(
      padding: const EdgeInsets.only(top: 6),
      child: Material(
        color: AppTheme.background.withValues(alpha: 0.7),
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(10),
          side: BorderSide(color: AppTheme.border.withValues(alpha: 0.85)),
        ),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          key: key,
          onTap: activeUrl != null
              ? () => _openUrl(activeUrl, label: opt.label)
              : null,
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
            child: Row(
              children: [
                Icon(
                  _iconForSupportId(opt.id),
                  size: 16,
                  color: opt.comingSoon ? AppTheme.textMuted : AppTheme.secondary,
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        opt.label,
                        style: TextStyle(
                          color: AppTheme.text,
                          fontSize: 12,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                      Text(
                        opt.handle,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          color: AppTheme.textMuted,
                          fontSize: 10.5,
                          fontFamily: opt.comingSoon ? null : 'monospace',
                        ),
                      ),
                    ],
                  ),
                ),
                if (opt.comingSoon || activeUrl == null)
                  Container(
                    padding:
                        const EdgeInsets.symmetric(horizontal: 7, vertical: 3),
                    decoration: BoxDecoration(
                      color: AppTheme.surfaceHighlight,
                      borderRadius: BorderRadius.circular(6),
                      border: Border.all(color: AppTheme.border),
                    ),
                    child: Text(
                      'LINK TO COME',
                      style: TextStyle(
                        color: AppTheme.textMuted,
                        fontSize: 9,
                        fontWeight: FontWeight.w700,
                        letterSpacing: 0.6,
                      ),
                    ),
                  )
                else ...[
                  IconButton(
                    tooltip: 'Copy ${opt.label} link',
                    style: IconButton.styleFrom(
                      tapTargetSize: MaterialTapTargetSize.padded,
                      minimumSize: const Size.square(36),
                      padding: EdgeInsets.zero,
                    ),
                    icon: Icon(Icons.copy_rounded,
                        size: 14, color: AppTheme.textMuted),
                    onPressed: () => _copyUrl(activeUrl),
                  ),
                  Icon(
                    Icons.open_in_new_rounded,
                    size: 14,
                    color: AppTheme.secondary,
                  ),
                ],
              ],
            ),
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final sponsorLinks = _supportLinks.where((l) => l.kind != 'social').toList();
    final socialLinks = _supportLinks.where((l) => l.kind == 'social').toList();
    final primaryDonateUrl = SupportService.defaultDonateUrl;

    return SafeArea(
      top: false,
      child: SingleChildScrollView(
        padding: EdgeInsets.only(
          left: 20,
          right: 20,
          top: 16,
          bottom: MediaQuery.of(context).viewInsets.bottom + 24,
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                Container(
                  padding: const EdgeInsets.all(8),
                  decoration: BoxDecoration(
                    color: AppTheme.primary.withValues(alpha: 0.16),
                    borderRadius: BorderRadius.circular(10),
                  ),
                  child: Icon(
                    Icons.volunteer_activism_rounded,
                    color: AppTheme.secondary,
                    size: 20,
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        'SUPPORT PARABOLA',
                        style: TextStyle(
                          color: AppTheme.text,
                          fontSize: 15,
                          fontWeight: FontWeight.w800,
                          letterSpacing: 1.3,
                        ),
                      ),
                      Text(
                        'Free & Open-Source Astrology • Zero Paywalls',
                        style: TextStyle(
                          color: AppTheme.textMuted,
                          fontSize: 11,
                        ),
                      ),
                    ],
                  ),
                ),
                IconButton(
                  tooltip: 'Close',
                  icon: Icon(Icons.close, color: AppTheme.textMuted),
                  onPressed: () => Navigator.pop(context),
                ),
              ],
            ),
            const SizedBox(height: 16),

            // Donate & Sponsorship Card
            Container(
              padding: const EdgeInsets.all(14),
              decoration: BoxDecoration(
                gradient: LinearGradient(
                  colors: [
                    AppTheme.surfaceHighlight,
                    AppTheme.primary.withValues(alpha: 0.14),
                  ],
                  begin: Alignment.topLeft,
                  end: Alignment.bottomRight,
                ),
                borderRadius: BorderRadius.circular(14),
                border: Border.all(
                  color: AppTheme.secondary.withValues(alpha: 0.35),
                ),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    'Help fund high-precision DE441 ephemeris packaging, cross-platform builds, and computational research — zero tracking, no paid tiers.',
                    style: TextStyle(
                      color: AppTheme.text,
                      fontSize: 12,
                      height: 1.35,
                    ),
                  ),
                  const SizedBox(height: 10),
                  Row(
                    children: [
                      Expanded(
                        child: ElevatedButton.icon(
                          key: const Key('donate_launch_btn'),
                          style: ElevatedButton.styleFrom(
                            backgroundColor: AppTheme.primary,
                            foregroundColor: Colors.white,
                            padding: const EdgeInsets.symmetric(vertical: 11),
                            shape: RoundedRectangleBorder(
                              borderRadius: BorderRadius.circular(10),
                            ),
                          ),
                          icon: const Icon(Icons.favorite_rounded, size: 17),
                          label: Text(
                            _openingDonate ? 'Opening...' : 'Sponsor on Patreon',
                            style: const TextStyle(fontWeight: FontWeight.w700),
                          ),
                          onPressed: _openingDonate
                              ? null
                              : () => _openUrl(
                                    primaryDonateUrl,
                                    label: 'Donate',
                                  ),
                        ),
                      ),
                      const SizedBox(width: 8),
                      OutlinedButton.icon(
                        key: const Key('donate_copy_btn'),
                        style: OutlinedButton.styleFrom(
                          foregroundColor: AppTheme.secondary,
                          side: BorderSide(color: AppTheme.border),
                          padding: const EdgeInsets.symmetric(
                            horizontal: 12,
                            vertical: 11,
                          ),
                          shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(10),
                          ),
                        ),
                        icon: const Icon(Icons.copy_rounded, size: 16),
                        label: const Text('Copy'),
                        onPressed: () => _copyUrl(primaryDonateUrl),
                      ),
                    ],
                  ),
                  const SizedBox(height: 10),
                  Text(
                    'SPONSORSHIP OPTIONS',
                    style: TextStyle(
                      color: AppTheme.textMuted,
                      fontSize: 10,
                      fontWeight: FontWeight.w800,
                      letterSpacing: 1.1,
                    ),
                  ),
                  for (final opt in sponsorLinks) _buildSupportOptionRow(opt),
                  if (socialLinks.isNotEmpty) ...[
                    const SizedBox(height: 10),
                    Text(
                      'SOCIAL',
                      style: TextStyle(
                        color: AppTheme.textMuted,
                        fontSize: 10,
                        fontWeight: FontWeight.w800,
                        letterSpacing: 1.1,
                      ),
                    ),
                    for (final opt in socialLinks) _buildSupportOptionRow(opt),
                  ],
                  const SizedBox(height: 12),
                  Align(
                    alignment: Alignment.centerLeft,
                    child: OutlinedButton.icon(
                      key: const Key('support_open_source_licenses_btn'),
                      icon: const Icon(Icons.gavel_rounded, size: 16),
                      label: const Text('Open-Source Licenses & Attributions'),
                      onPressed: () {
                        showLicensePage(
                          context: context,
                          applicationName: 'PARABOLA',
                          applicationVersion: '1.0.0',
                          applicationLegalese:
                              'Apache-2.0 • Laminar One (Clean-Room Rust + JPL DE441 & NASA AST300) • GeoNames CC BY 4.0 • DejaVu • Mononoki OFL-1.1',
                        );
                      },
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}
