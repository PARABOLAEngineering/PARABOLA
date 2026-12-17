import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/semantics.dart';
import 'package:flutter/services.dart';

import '../ffi_bridge.dart';
import '../icons/parabola_icons.dart';
import '../l10n/astro_names.dart';
import '../l10n/parabola_l10n.dart';
import '../services/platform_service.dart';
import '../services/user_location_service.dart';
import '../theme.dart';
import '../widgets/app_feedback.dart';

/// Base designs that take studio text/icon/colour (the chart stickers don't).
const _chartTemplates = {'natal_wheel', 'big_three_badge', 'moon_phase', 'transit_alert', 'synastry_spark'};

/// Icons the core can draw (crates/parabola-store stickers.rs STICKER_ICON_IDS).
const stickerStudioIcons = <String, String>{
  'sparkles': 'Sparkles',
  'skull': 'Skull 💀',
  'broken_heart': 'Broken heart 💔',
  'low_battery': 'Low battery 🪫',
  'saturn': 'Ringed Saturn 🪐',
  'eclipse': 'Eclipse 🌑',
  'sleepy_moon': 'Sleepy Moon 🌙',
  'conjunction': 'Conjunction ☌',
  'sextile': 'Sextile ✶',
  'square': 'Square □',
  'trine': 'Trine △',
  'opposition': 'Opposition ☍',
  'glyph_sun': '☉ Sun',
  'glyph_moon': '☽ Moon',
  'glyph_mercury': '☿ Mercury',
  'glyph_venus': '♀ Venus',
  'glyph_mars': '♂ Mars',
  'glyph_jupiter': '♃ Jupiter',
  'glyph_saturn': '♄ Saturn',
  'glyph_uranus': '♅ Uranus',
  'glyph_neptune': '♆ Neptune',
  'glyph_pluto': '♇ Pluto',
  'glyph_chiron': '⚷ Chiron',
};

String _colourName(AppLocalizations l, String en) => switch (en) {
      'Cyan' => l.toolStickerColourCyan,
      'Violet' => l.toolStickerColourViolet,
      'Pink' => l.toolStickerColourPink,
      'Rose' => l.toolStickerColourRose,
      'Ember' => l.toolStickerColourEmber,
      'Gold' => l.toolStickerColourGold,
      'Mint' => l.toolStickerColourMint,
      'Periwinkle' => l.toolStickerColourPeriwinkle,
      _ => en,
    };

const _accents = <int, String>{
  0xFF00F0FF: 'Cyan',
  0xFFAA96FF: 'Violet',
  0xFFFF96C4: 'Pink',
  0xFFFF6686: 'Rose',
  0xFFFF8054: 'Ember',
  0xFFF5C85B: 'Gold',
  0xFF66E09A: 'Mint',
  0xFFB0C2FF: 'Periwinkle',
};

/// The sticker font draws only these; anything else would render blank.
final _stickerText = TextInputFormatter.withFunction((old, next) {
  final up = next.text.toUpperCase().replaceAll(RegExp(r"[^A-Z0-9 \-+/:.,%°'•|!?]"), '');
  return TextEditingValue(text: up, selection: TextSelection.collapsed(offset: up.length));
});

/// Sticker Studio: start from any vibe sticker (or a blank one), change its
/// words, icon and colour, then share it or add it to your keyboard /
/// Messages sticker pack. Route args (optional): `jdUt`, `lat`, `lon`.
class StickerStudioScreen extends StatefulWidget {
  const StickerStudioScreen({super.key});

  @override
  State<StickerStudioScreen> createState() => _StickerStudioScreenState();
}

class _StickerStudioScreenState extends State<StickerStudioScreen> {
  List<Map<String, dynamic>> _bases = const [];
  String _base = 'mercury_retrograde';
  String? _icon;
  int? _accent;
  final _banner = TextEditingController();
  final _tagline = TextEditingController();
  Timer? _debounce;
  Map<String, dynamic>? _rendered;
  Uint8List? _png;
  String? _status;
  bool _busy = false;
  double _jd = 0;
  double _lat = 0, _lon = 0;
  bool _argsRead = false;

  @override
  void initState() {
    super.initState();
    final loc = UserLocationService.instance.currentLocation;
    _lat = loc.lat;
    _lon = loc.lon;
    if (ParabolaBridge.isAvailable) {
      _bases = [
        ...ParabolaBridge().listStickerTemplates().where((t) => !_chartTemplates.contains(t['id'])),
        {'id': 'custom', 'title': 'Blank ✨'},
      ];
    }
    _banner.addListener(_schedule);
    _tagline.addListener(_schedule);
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_argsRead) return;
    _argsRead = true;
    final args = ModalRoute.of(context)?.settings.arguments;
    if (args is Map) {
      _jd = (args['jdUt'] as num?)?.toDouble() ?? 0;
      _lat = (args['lat'] as num?)?.toDouble() ?? _lat;
      _lon = (args['lon'] as num?)?.toDouble() ?? _lon;
    }
    _render();
  }

  @override
  void dispose() {
    _debounce?.cancel();
    _banner.dispose();
    _tagline.dispose();
    super.dispose();
  }

  /// The design as saved in preferences and sent to the core.
  Map<String, dynamic> get _spec => {
        'template': _base,
        if (_banner.text.trim().isNotEmpty) 'banner': _banner.text.trim(),
        if (_tagline.text.trim().isNotEmpty) 'tagline': _tagline.text.trim(),
        if (_accent != null) 'accentArgb': _accent,
        if (_icon != null) 'icon': _icon,
      };

  Map<String, dynamic> _request({String? outputPath}) => {
        ..._spec,
        'jdUt': _jd > 0 ? _jd : nowUtcJd(),
        'lat': _lat,
        'lon': _lon,
        'transparentDieCut':
            AppThemeController.instance.workspacePreferences.shareDefaults.stickerDieCut,
        'outputPath': ?outputPath,
      };

  void _schedule() {
    _debounce?.cancel();
    _debounce = Timer(const Duration(milliseconds: 250), _render);
  }

  void _render() {
    if (!ParabolaBridge.isAvailable) return;
    try {
      final res = ParabolaBridge().renderAstroSticker(_request());
      final b64 = res?['pngBase64'] as String?;
      setState(() {
        _rendered = res;
        _png = b64 == null ? null : base64Decode(b64);
        _status = null;
      });
    } catch (e) {
      setState(() => _status = '$e');
    }
  }

  void _pickBase(String id) {
    setState(() {
      _base = id;
      _icon = null;
    });
    _render();
  }

  Future<void> _share() async {
    setState(() => _busy = true);
    try {
      final caps = await ParabolaPlatformService.instance.getMessagingCapabilities();
      final dir = caps.stagingDir.isNotEmpty ? caps.stagingDir : Directory.systemTemp.path;
      final out = ParabolaBridge().renderAstroSticker(
          _request(outputPath: '$dir${Platform.pathSeparator}studio_${DateTime.now().millisecondsSinceEpoch}.png'));
      final ok = await ParabolaPlatformService.instance.shareRichSticker(
        filePath: (out?['outputPath'] as String?) ?? '',
        title: (out?['title'] as String?) ?? 'PARABOLA sticker',
        altText: (out?['altText'] as String?) ?? '',
        deepLinkUri: (out?['deepLinkUri'] as String?) ?? 'parabola://v1/sticker?template=$_base',
      );
      _say(ok ? l10nOf(context).toolStickerShareOpened : l10nOf(context).toolStickerShareFailed);
    } catch (e) {
      _say('$e');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  void _savePrefs(List<Map<String, dynamic>> stickers) {
    final c = AppThemeController.instance;
    c.updateWorkspacePreferences(c.workspacePreferences.copyWith(customStickers: stickers));
  }

  Future<void> _addToPack() async {
    final mine = AppThemeController.instance.workspacePreferences.customStickers;
    if (mine.length >= 48) return _say(l10nOf(context).toolStickerPackFull(48));
    _savePrefs([...mine, _spec]);
    await _syncPack(l10nOf(context).toolStickerAdded);
  }

  Future<void> _syncPack(String done) async {
    setState(() => _busy = true);
    try {
      final m = await ParabolaPlatformService.instance.stageNativeStickerPack(
          jdUt: _jd > 0 ? _jd : nowUtcJd(), lat: _lat, lon: _lon);
      _say(m == null ? l10nOf(context).toolStickerSavedPhoneSync : done);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  void _say(String msg) {
    if (!mounted) return;
    setState(() => _status = msg);
    SemanticsService.sendAnnouncement(View.of(context), msg, Directionality.of(context));
  }

  @override
  Widget build(BuildContext context) {
    final mine = AppThemeController.instance.workspacePreferences.customStickers;
    final wide = MediaQuery.sizeOf(context).width >= 760;
    final preview = _Preview(png: _png, altText: (_rendered?['altText'] as String?) ?? '');
    final controls = _controls(mine);
    return Scaffold(
      key: const Key('sticker_studio_screen'),
      backgroundColor: AppTheme.background,
      appBar: AppBar(title: Text(l10nOf(context).toolStickerStickerStudio)),
      body: SafeArea(
        child: !ParabolaBridge.isAvailable
            ? Center(child: Text(l10nOf(context).toolStickerStickersNeedTheParabolaCore, style: TextStyle(color: AppTheme.textMuted)))
            : wide
                ? Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    Expanded(flex: 5, child: Padding(padding: const EdgeInsets.all(24), child: preview)),
                    Expanded(flex: 6, child: ListView(padding: const EdgeInsets.all(16), children: controls)),
                  ])
                : ListView(padding: const EdgeInsets.all(16), children: [
                    SizedBox(height: 300, child: preview),
                    const SizedBox(height: 12),
                    ...controls,
                  ]),
      ),
    );
  }

  List<Widget> _controls(List<Map<String, dynamic>> mine) {
    Widget label(String t) => Padding(
          padding: const EdgeInsets.only(top: 16, bottom: 8),
          child: Semantics(
              header: true,
              child: Text(t, style: TextStyle(color: AppTheme.textMuted, fontSize: 12, fontWeight: FontWeight.w700))),
        );
    return [
      label(l10nOf(context).toolStickerStartFrom),
      Wrap(spacing: 8, runSpacing: 8, children: [
        for (final b in _bases)
          ChoiceChip(
            key: Key('studio_base_${b['id']}'),
            label: Text('${b['title']}'),
            selected: _base == b['id'],
            onSelected: (_) => _pickBase('${b['id']}'),
          ),
      ]),
      label(l10nOf(context).toolStickerWords),
      TextField(
        key: const Key('studio_banner'),
        controller: _banner,
        maxLength: 18,
        inputFormatters: [_stickerText],
        decoration: InputDecoration(
            labelText: l10nOf(context).toolStickerBigText, hintText: l10nOf(context).toolStickerLeaveEmpty, helperText: l10nOf(context).toolStickerAllowedChars),
      ),
      TextField(
        key: const Key('studio_tagline'),
        controller: _tagline,
        maxLength: 34,
        inputFormatters: [_stickerText],
        decoration: InputDecoration(labelText: l10nOf(context).toolStickerSmallText, hintText: l10nOf(context).toolStickerLeaveEmpty),
      ),
      label(l10nOf(context).toolStickerIcon),
      Wrap(spacing: 6, runSpacing: 6, children: [
        ChoiceChip(
            key: const Key('studio_icon_default'),
            label: Text(l10nOf(context).toolStickerOriginal),
            selected: _icon == null,
            onSelected: (_) => setState(() {
                  _icon = null;
                  _render();
                })),
        for (final e in stickerStudioIcons.entries)
          ChoiceChip(
            key: Key('studio_icon_${e.key}'),
            label: Text(localizeAstroPhrase(l10nOf(context), e.value)),
            selected: _icon == e.key,
            onSelected: (_) => setState(() {
              _icon = e.key;
              _render();
            }),
          ),
      ]),
      label(l10nOf(context).toolStickerColour),
      Wrap(spacing: 10, runSpacing: 10, children: [
        _Swatch(color: null, name: l10nOf(context).toolStickerOriginal, selected: _accent == null, onTap: () => setState(() {
              _accent = null;
              _render();
            })),
        for (final e in _accents.entries)
          _Swatch(
              color: Color(e.key),
              name: _colourName(l10nOf(context), e.value),
              selected: _accent == e.key,
              onTap: () => setState(() {
                    _accent = e.key;
                    _render();
                  })),
      ]),
      const SizedBox(height: 20),
      Wrap(spacing: 10, runSpacing: 10, children: [
        FilledButton.icon(
          key: const Key('studio_share_btn'),
          onPressed: _busy || _png == null ? null : _share,
          icon: const Icon(PIcons.ios_share_rounded, size: 18),
          label: Text(l10nOf(context).toolStickerShare),
        ),
        OutlinedButton.icon(
          key: const Key('studio_add_to_pack_btn'),
          onPressed: _busy || _png == null ? null : _addToPack,
          icon: const Icon(PIcons.add_rounded, size: 18),
          label: Text(l10nOf(context).toolStickerAddToMyStickerPack),
        ),
      ]),
      if (_status != null)
        Padding(
          padding: const EdgeInsets.only(top: 10),
          child: Text(_status!, key: const Key('studio_status'), style: TextStyle(color: AppTheme.textMuted)),
        ),
      label(l10nOf(context).toolStickerMyPack(mine.length)),
      if (mine.isEmpty)
        Text(l10nOf(context).toolStickerStickersYouAddShowUpInYourKeyboardAndMessage,
            style: TextStyle(color: AppTheme.textMuted, fontSize: 13)),
      for (var i = 0; i < mine.length; i++)
        ListTile(
          key: Key('studio_mine_$i'),
          dense: true,
          contentPadding: EdgeInsets.zero,
          leading: Icon(PIcons.emoji_emotions_rounded, color: AppTheme.secondary),
          title: Text('${mine[i]['banner'] ?? _titleOf(mine[i]['template'])}', style: TextStyle(color: AppTheme.text)),
          subtitle: Text('${mine[i]['tagline'] ?? _titleOf(mine[i]['template'])}',
              style: TextStyle(color: AppTheme.textMuted, fontSize: 12)),
          trailing: IconButton(
            tooltip: l10nOf(context).toolStickerRemoveFromPack,
            icon: const Icon(PIcons.delete_outline_rounded),
            onPressed: () {
              _savePrefs([...mine]..removeAt(i));
              _syncPack(l10nOf(context).toolStickerRemoved);
              showUndoToast(context, l10nOf(context).toolStickerRemoved, () async {
                final now = [
                  ...AppThemeController.instance.workspacePreferences.customStickers
                ];
                _savePrefs(now..insert(i < now.length ? i : now.length, mine[i]));
                if (mounted) await _syncPack(l10nOf(context).toolStickerAdded);
              });
            },
          ),
        ),
    ];
  }

  String _titleOf(Object? id) =>
      '${_bases.where((b) => b['id'] == id).firstOrNull?['title'] ?? id}';
}

class _Preview extends StatelessWidget {
  final Uint8List? png;
  final String altText;
  const _Preview({required this.png, required this.altText});

  @override
  Widget build(BuildContext context) => DecoratedBox(
        decoration: BoxDecoration(
          color: AppTheme.surface,
          borderRadius: BorderRadius.circular(24),
          border: Border.all(color: AppTheme.secondary.withValues(alpha: 0.25)),
        ),
        child: Center(
          child: png == null
              ? const CircularProgressIndicator.adaptive()
              : Semantics(
                  key: const Key('studio_preview'),
                  image: true,
                  label: altText,
                  liveRegion: true,
                  child: ExcludeSemantics(
                      child: Padding(
                          padding: const EdgeInsets.all(16),
                          child: Image.memory(png!, gaplessPlayback: true, fit: BoxFit.contain))),
                ),
        ),
      );
}

class _Swatch extends StatelessWidget {
  final Color? color;
  final String name;
  final bool selected;
  final VoidCallback onTap;
  const _Swatch({required this.color, required this.name, required this.selected, required this.onTap});

  @override
  Widget build(BuildContext context) => Semantics(
        button: true,
        selected: selected,
        label: l10nOf(context).toolStickerColourSemantics(name),
        child: Tooltip(
          message: name,
          child: InkResponse(
            onTap: onTap,
            radius: 24,
            child: Container(
              width: 36,
              height: 36,
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                color: color ?? AppTheme.surface,
                border: Border.all(
                    color: selected ? AppTheme.text : AppTheme.textMuted.withValues(alpha: 0.4),
                    width: selected ? 3 : 1),
              ),
              child: color == null ? Icon(PIcons.auto_awesome_rounded, size: 16, color: AppTheme.textMuted) : null,
            ),
          ),
        ),
      );
}
