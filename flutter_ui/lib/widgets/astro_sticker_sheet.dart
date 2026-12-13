import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../feature_gates.dart';
import '../ffi_bridge.dart';
import '../services/platform_service.dart';
import '../theme.dart';
import '../icons/parabola_icons.dart';

/// Opens PARABOLA's Astrological Sticker & Rich Messaging Studio modal sheet.
///
/// Renders transparent die-cut `512x512` PNGs in Rust, attaches accessible `altText`
/// and `parabola://v1/sticker` deep links, targets Google Messages on Android when
/// available, and stages multi-sticker packs for Gboard / iMessage Extensions.
Future<void> showAstroStickerSheet(
  BuildContext context, {
  required double jdUt,
  bool hasLocation = true,
  double lat = 51.4779,
  double lon = -0.0015,
  String hsys = 'W',
  String? title,
  String? subtitle,
  double? secondaryJdUt,
  int? siderealAyanamsa,
  Map<String, dynamic>? siderealConfig,
}) {
  if (!ParabolaFeatureGates.messagingStickersEnabled) {
    return Future<void>.value();
  }
  return showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    backgroundColor: AppTheme.surface,
    shape: const RoundedRectangleBorder(
      borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
    ),
    builder: (ctx) => _AstroStickerSheetContent(
      jdUt: jdUt,
      hasLocation: hasLocation,
      lat: lat,
      lon: lon,
      hsys: hsys,
      title: title,
      subtitle: subtitle,
      secondaryJdUt: secondaryJdUt,
      siderealAyanamsa: siderealAyanamsa,
      siderealConfig: siderealConfig,
    ),
  );
}

class _AstroStickerSheetContent extends StatefulWidget {
  final double jdUt;
  final bool hasLocation;
  final double lat;
  final double lon;
  final String hsys;
  final String? title;
  final String? subtitle;
  final double? secondaryJdUt;
  final int? siderealAyanamsa;
  final Map<String, dynamic>? siderealConfig;

  const _AstroStickerSheetContent({
    required this.jdUt,
    required this.hasLocation,
    required this.lat,
    required this.lon,
    required this.hsys,
    this.title,
    this.subtitle,
    this.secondaryJdUt,
    this.siderealAyanamsa,
    this.siderealConfig,
  });

  @override
  State<_AstroStickerSheetContent> createState() =>
      _AstroStickerSheetContentState();
}

class _AstroStickerSheetContentState extends State<_AstroStickerSheetContent> {
  static const List<Map<String, dynamic>> _fallbackTemplates = [
    {
      'id': 'natal_wheel',
      'title': 'Natal Wheel Die-Cut',
      'description': 'High-contrast nocturnal zodiac wheel sticker',
    },
    {
      'id': 'big_three_badge',
      'title': 'Big Three Crest',
      'description': 'Sun, Moon & Rising sign badge sticker',
    },
    {
      'id': 'moon_phase',
      'title': 'Lunar Phase Orb',
      'description': 'Lit lunar terminator disc with illumination %',
    },
    {
      'id': 'transit_alert',
      'title': 'Transit Alert Seal',
      'description': 'Tight transit or Saturn Return emblem',
    },
    {
      'id': 'synastry_spark',
      'title': 'Synastry Spark Biwheel',
      'description': 'Harmonic cross-aspect biwheel sticker',
    },
  ];

  List<Map<String, dynamic>> _templates = _fallbackTemplates;
  String _selectedTemplate = 'natal_wheel';
  bool _transparentDieCut =
      AppThemeController.instance.workspacePreferences.shareDefaults.stickerDieCut;
  bool _loading = false;
  bool _sharing = false;
  bool _syncingPack = false;

  Map<String, dynamic>? _renderedPayload;
  Uint8List? _pngBytes;
  MessagingCapabilities? _capabilities;
  String? _statusMsg;

  @override
  void initState() {
    super.initState();
    _initStudio();
  }

  Future<void> _initStudio() async {
    if (ParabolaBridge.isAvailable) {
      try {
        final list = ParabolaBridge().listStickerTemplates();
        if (list.isNotEmpty) {
          _templates = list;
        }
      } catch (_) {}
    }
    final caps = await ParabolaPlatformService.instance.getMessagingCapabilities();
    if (!mounted) return;
    setState(() {
      _capabilities = caps;
    });
    await _renderCurrentSticker();
  }

  Future<void> _renderCurrentSticker() async {
    if (!ParabolaBridge.isAvailable) {
      if (!mounted) return;
      setState(() {
        _renderedPayload = {
          'template': _selectedTemplate,
          'title': widget.title ?? 'PARABOLA Chart',
          'altText':
              'PARABOLA $_selectedTemplate sticker at JD ${widget.jdUt.toStringAsFixed(2)}',
          'deepLinkUri':
              'parabola://v1/sticker?template=$_selectedTemplate&jd=${widget.jdUt.toStringAsFixed(6)}',
        };
        _pngBytes = null;
      });
      return;
    }

    setState(() => _loading = true);
    try {
      final res = ParabolaBridge().renderAstroSticker({
        'template': _selectedTemplate,
        'jdUt': widget.jdUt,
        'hasLocation': widget.hasLocation,
        'lat': widget.lat,
        'lon': widget.lon,
        'hsys': widget.hsys,
        if (widget.siderealAyanamsa != null)
          'siderealAyanamsa': widget.siderealAyanamsa,
        if (widget.siderealConfig != null)
          'siderealConfig': widget.siderealConfig,
        if (widget.title != null && widget.title!.trim().isNotEmpty)
          'title': widget.title!.trim(),
        if (widget.subtitle != null && widget.subtitle!.trim().isNotEmpty)
          'subtitle': widget.subtitle!.trim(),
        if (widget.secondaryJdUt != null)
          'secondaryJdUt': widget.secondaryJdUt,
        'transparentDieCut': _transparentDieCut,
      });
      Uint8List? decoded;
      final b64 = res?['pngBase64'] as String?;
      if (b64 != null && b64.isNotEmpty) {
        decoded = base64Decode(b64);
      }
      if (!mounted) return;
      setState(() {
        _renderedPayload = res;
        _pngBytes = decoded;
        _loading = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _loading = false;
        _statusMsg = e.toString();
      });
    }
  }

  Future<String?> _writeStickerToTempFile() async {
    final bytes = _pngBytes;
    if (bytes == null || bytes.isEmpty) return null;
    final dir = await ParabolaPlatformService.instance.stageNativeStickerPack(
      jdUt: widget.jdUt,
      hasLocation: widget.hasLocation,
      lat: widget.lat,
      lon: widget.lon,
      hsys: widget.hsys,
      title: widget.title,
    );
    if (dir != null && dir['manifestPath'] is String) {
      final items = (dir['items'] as List?)?.whereType<Map>().toList() ?? const [];
      for (final item in items) {
        if (item['template'] == _selectedTemplate && item['filePath'] is String) {
          return item['filePath'] as String;
        }
      }
    }
    return null;
  }

  Future<void> _sendSticker({required bool preferGoogleMessages}) async {
    setState(() => _sharing = true);
    try {
      String? filePath = _renderedPayload?['outputPath'] as String?;
      if ((filePath == null || filePath.isEmpty) && ParabolaBridge.isAvailable) {
        final dir = await ParabolaPlatformService.instance.getMessagingCapabilities();
        final staging = dir.stagingDir;
        if (staging.isNotEmpty) {
          final target = '$staging/${_selectedTemplate}_share.png';
          final rendered = ParabolaBridge().renderAstroSticker({
            'template': _selectedTemplate,
            'jdUt': widget.jdUt,
            'hasLocation': widget.hasLocation,
            'lat': widget.lat,
            'lon': widget.lon,
            'hsys': widget.hsys,
            if (widget.siderealAyanamsa != null)
              'siderealAyanamsa': widget.siderealAyanamsa,
            if (widget.siderealConfig != null)
              'siderealConfig': widget.siderealConfig,
            if (widget.title != null && widget.title!.trim().isNotEmpty)
              'title': widget.title!.trim(),
            if (widget.subtitle != null && widget.subtitle!.trim().isNotEmpty)
              'subtitle': widget.subtitle!.trim(),
            if (widget.secondaryJdUt != null)
              'secondaryJdUt': widget.secondaryJdUt,
            'transparentDieCut': _transparentDieCut,
            'outputPath': target,
          });
          filePath = rendered?['outputPath'] as String?;
        } else {
          filePath = await _writeStickerToTempFile();
        }
      }
      final title = (_renderedPayload?['title'] as String?) ??
          widget.title ??
          'PARABOLA Sticker';
      final altText = (_renderedPayload?['altText'] as String?) ?? title;
      final deepLink = (_renderedPayload?['deepLinkUri'] as String?) ??
          'parabola://v1/sticker?template=$_selectedTemplate';

      final ok = await ParabolaPlatformService.instance.shareRichSticker(
        filePath: filePath ?? '',
        title: title,
        altText: altText,
        deepLinkUri: deepLink,
        preferGoogleMessages: preferGoogleMessages,
      );
      if (!mounted) return;
      setState(() {
        _sharing = false;
        _statusMsg = ok
            ? (preferGoogleMessages
                ? 'Sent sticker & deep link to Google Messages.'
                : 'Opened native sticker share sheet.')
            : 'Unable to open share target for sticker.';
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _sharing = false;
        _statusMsg = e.toString();
      });
    }
  }

  Future<void> _syncStickerPack() async {
    setState(() => _syncingPack = true);
    try {
      final manifest =
          await ParabolaPlatformService.instance.stageNativeStickerPack(
        jdUt: widget.jdUt,
        hasLocation: widget.hasLocation,
        lat: widget.lat,
        lon: widget.lon,
        hsys: widget.hsys,
        title: widget.title,
      );
      if (!mounted) return;
      final count = (manifest?['items'] as List?)?.length ?? 5;
      setState(() {
        _syncingPack = false;
        _statusMsg = manifest != null
            ? 'Synced $count die-cut stickers to native messaging keyboard / iMessage pack.'
            : 'Sticker pack staging prepared (FFI library not loaded).';
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _syncingPack = false;
        _statusMsg = e.toString();
      });
    }
  }

  Future<void> _copyDeepLink() async {
    final link = (_renderedPayload?['deepLinkUri'] as String?) ??
        'parabola://v1/sticker?template=$_selectedTemplate&jd=${widget.jdUt.toStringAsFixed(6)}';
    await Clipboard.setData(ClipboardData(text: link));
    if (!mounted) return;
    setState(() {
      _statusMsg = 'Copied rich sticker deep link to clipboard.';
    });
  }

  @override
  Widget build(BuildContext context) {
    final caps = _capabilities;
    final altText = (_renderedPayload?['altText'] as String?) ??
        'PARABOLA $_selectedTemplate sticker';
    final deepLink = (_renderedPayload?['deepLinkUri'] as String?) ??
        'parabola://v1/sticker?template=$_selectedTemplate';
    final showGoogleMessages = caps?.googleMessagesAvailable == true;

    return SafeArea(
      key: const Key('astro_sticker_sheet'),
      child: ConstrainedBox(
        constraints: BoxConstraints(
          maxHeight: MediaQuery.of(context).size.height * 0.90,
        ),
        child: SingleChildScrollView(
          padding: const EdgeInsets.fromLTRB(18, 12, 18, 22),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Center(
                child: Container(
                  width: 38,
                  height: 4,
                  margin: const EdgeInsets.only(bottom: 12),
                  decoration: BoxDecoration(
                    color: AppTheme.border,
                    borderRadius: BorderRadius.circular(2),
                  ),
                ),
              ),
              Row(
                children: [
                  Icon(PIcons.auto_awesome_rounded,
                      color: AppTheme.gold, size: 20),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      'Stickers & Rich Messaging',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        color: AppTheme.text,
                        fontSize: 17,
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                  ),
                  IconButton(
                    tooltip: 'Close',
                    onPressed: () => Navigator.of(context).pop(),
                    icon: const Icon(PIcons.close_rounded),
                  ),
                ],
              ),
              Text(
                '${(widget.title != null && widget.title!.trim().isNotEmpty) ? '${widget.title!.trim()} • ' : ''}${formatJdUtc(widget.jdUt)}',
                key: const Key('sticker_sheet_epoch_text'),
                style: TextStyle(
                  color: AppTheme.secondary,
                  fontSize: 11.5,
                  fontWeight: FontWeight.w700,
                ),
              ),
              const SizedBox(height: 2),
              Text(
                'Transparent 512x512 die-cut PNGs with accessible captions & parabola:// chart deep links.',
                style: TextStyle(color: AppTheme.textMuted, fontSize: 12),
              ),
              const SizedBox(height: 12),
              SingleChildScrollView(
                scrollDirection: Axis.horizontal,
                child: Row(
                  children: [
                    for (final t in _templates)
                      Padding(
                        padding: const EdgeInsets.only(right: 8),
                        child: ChoiceChip(
                          key: Key('sticker_template_${t['id']}'),
                          label: Text((t['title'] as String?) ?? ''),
                          selected: _selectedTemplate == t['id'],
                          onSelected: (_) {
                            setState(() {
                              _selectedTemplate =
                                  (t['id'] as String?) ?? 'natal_wheel';
                            });
                            _renderCurrentSticker();
                          },
                        ),
                      ),
                  ],
                ),
              ),
              const SizedBox(height: 10),
              SwitchListTile.adaptive(
                key: const Key('sticker_die_cut_switch'),
                dense: true,
                contentPadding: EdgeInsets.zero,
                title: Text(
                  'Transparent Die-Cut Silhouette',
                  style: TextStyle(
                    color: AppTheme.text,
                    fontSize: 13,
                    fontWeight: FontWeight.w600,
                  ),
                ),
                subtitle: Text(
                  'Ideal for iMessage peel-and-stick & Gboard stickers',
                  style: TextStyle(color: AppTheme.textMuted, fontSize: 11),
                ),
                value: _transparentDieCut,
                onChanged: (v) {
                  setState(() => _transparentDieCut = v);
                  _renderCurrentSticker();
                },
              ),
              const SizedBox(height: 8),
              Center(
                child: Semantics(
                  label: altText,
                  image: true,
                  child: Container(
                    width: 216,
                    height: 216,
                    padding: const EdgeInsets.all(10),
                    decoration: BoxDecoration(
                      color: AppTheme.surfaceHighlight,
                      borderRadius: BorderRadius.circular(18),
                      border: Border.all(
                        color: AppTheme.primary.withValues(alpha: 0.35),
                      ),
                    ),
                    child: _loading
                        ? const Center(child: CircularProgressIndicator.adaptive())
                        : (_pngBytes != null
                            ? Image.memory(
                                _pngBytes!,
                                fit: BoxFit.contain,
                                semanticLabel: altText,
                              )
                            : Column(
                                mainAxisAlignment: MainAxisAlignment.center,
                                children: [
                                  Icon(
                                    PIcons.style_rounded,
                                    size: 48,
                                    color: AppTheme.gold,
                                  ),
                                  const SizedBox(height: 8),
                                  Text(
                                    _selectedTemplate.replaceAll('_', ' ').toUpperCase(),
                                    textAlign: TextAlign.center,
                                    style: TextStyle(
                                      color: AppTheme.text,
                                      fontWeight: FontWeight.w700,
                                      fontSize: 12,
                                    ),
                                  ),
                                ],
                              )),
                  ),
                ),
              ),
              const SizedBox(height: 10),
              Container(
                padding: const EdgeInsets.all(10),
                decoration: BoxDecoration(
                  color: AppTheme.surfaceHighlight,
                  borderRadius: BorderRadius.circular(12),
                  border: Border.all(color: AppTheme.border),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'Screen-Reader Caption & Alt Text',
                      style: TextStyle(
                        color: AppTheme.primaryText,
                        fontSize: 11,
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                    const SizedBox(height: 4),
                    Text(
                      altText,
                      style: TextStyle(color: AppTheme.text, fontSize: 11.5),
                    ),
                    const SizedBox(height: 6),
                    Text(
                      deepLink,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        color: AppTheme.textMuted,
                        fontSize: 10.5,
                        fontFamily: 'monospace',
                      ),
                    ),
                  ],
                ),
              ),
              if (_statusMsg != null) ...[
                const SizedBox(height: 8),
                Container(
                  padding: const EdgeInsets.symmetric(
                      horizontal: 10, vertical: 8),
                  decoration: BoxDecoration(
                    color: AppTheme.primary.withValues(alpha: 0.12),
                    borderRadius: BorderRadius.circular(10),
                    border: Border.all(
                      color: AppTheme.primary.withValues(alpha: 0.35),
                    ),
                  ),
                  child: Text(
                    _statusMsg!,
                    style: TextStyle(color: AppTheme.text, fontSize: 11.5),
                  ),
                ),
              ],
              const SizedBox(height: 12),
              Wrap(
                spacing: 8,
                runSpacing: 8,
                alignment: WrapAlignment.center,
                children: [
                  ElevatedButton.icon(
                    key: const Key('share_rich_sticker_btn'),
                    onPressed: _sharing
                        ? null
                        : () => _sendSticker(preferGoogleMessages: false),
                    icon: const Icon(PIcons.send_rounded, size: 16),
                    label: Text(_sharing ? 'Sending...' : 'Send Sticker'),
                  ),
                  if (showGoogleMessages)
                    OutlinedButton.icon(
                      key: const Key('share_google_messages_btn'),
                      onPressed: _sharing
                          ? null
                          : () => _sendSticker(preferGoogleMessages: true),
                      icon: const Icon(PIcons.chat_bubble_outline_rounded,
                          size: 16),
                      label: const Text('Google Messages'),
                      style: OutlinedButton.styleFrom(
                        foregroundColor: AppTheme.secondary,
                        side: BorderSide(
                          color: AppTheme.secondary.withValues(alpha: 0.5),
                        ),
                      ),
                    ),
                  OutlinedButton.icon(
                    key: const Key('sync_sticker_pack_btn'),
                    onPressed: _syncingPack ? null : _syncStickerPack,
                    icon: const Icon(PIcons.collections_bookmark_outlined,
                        size: 16),
                    label: Text(
                      _syncingPack
                          ? 'Syncing...'
                          : 'Sync Sticker Pack (iMessage / Keyboard)',
                    ),
                    style: OutlinedButton.styleFrom(
                      foregroundColor: AppTheme.gold,
                      side: BorderSide(
                        color: AppTheme.gold.withValues(alpha: 0.5),
                      ),
                    ),
                  ),
                  OutlinedButton.icon(
                    key: const Key('copy_sticker_link_btn'),
                    onPressed: _copyDeepLink,
                    icon: const Icon(PIcons.link_rounded, size: 16),
                    label: const Text('Copy Deep Link'),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }
}
