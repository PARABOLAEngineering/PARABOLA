import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../ffi_bridge.dart';
import '../l10n/parabola_l10n.dart';
import '../desktop_widget/desktop_widget_host.dart';
import '../services/platform_service.dart';
import '../services/widget_sync_service.dart';
import '../theme.dart';
import '../widgets/astro_widget_card.dart';
import '../widgets/body_categories.dart';
import '../widgets/midpoint_picker.dart';
import '../widgets/knowledgebase_sheet.dart';
import '../icons/parabola_icons.dart';
import '../widgets/app_feedback.dart';

class WidgetStudioScreen extends StatefulWidget {
  final String? initialWidgetId;
  final int initialTabIndex;

  const WidgetStudioScreen({
    super.key,
    this.initialWidgetId,
    this.initialTabIndex = 0,
  });

  @override
  State<WidgetStudioScreen> createState() => _WidgetStudioScreenState();
}

class _WidgetStudioScreenState extends State<WidgetStudioScreen> {
  final ParabolaBridge _bridge = ParabolaBridge();
  AppLocalizations get _l => l10nOf(context);

  String _tradLabel(String t) => switch (t) {
        'vedic' => _l.setWsTradVedic,
        'tropical' => _l.setWsTradTropical,
        'hybrid' => _l.setWsTradHybrid,
        'custom' => _l.setWsTradCustom,
        _ => t.toUpperCase(),
      };

  List<Map<String, dynamic>> _presets = const [];
  List<Map<String, dynamic>> _slots = const [];
  List<Map<String, dynamic>> _savedConfigs = const [];
  final Map<String, Map<String, dynamic>> _presetSnapshots = {};
  final Map<String, Map<String, dynamic>> _savedSnapshots = {};
  List<Map<String, dynamic>> _cases = const [];
  WidgetPlatformCapabilities _caps = const WidgetPlatformCapabilities();

  String _traditionFilter = 'all';
  String _previewSize = 'medium';
  String? _wallpaperId;

  // Custom Builder state
  final TextEditingController _customTitleCtrl = TextEditingController(
    text: 'My Astro Observatory',
  );
  final TextEditingController _pscriptCtrl = TextEditingController(
    text:
        'TITLE "Sky Check"\nSAMPLE FROM 2026-06-15 TO 2026-06-17 STEP 1d SELECT sign(Sun), sign(Moon), sep(Sun, Moon)',
  );
  String _customMode = 'modular_slots'; // 'modular_slots' | 'pscript'
  String _customTradition = 'hybrid';
  String _customSize = 'medium';
  String _customPrivacy = 'sky_only_when_locked';
  final List<String> _selectedSlots = ['sun_pos', 'moon_pos', 'tithi'];
  String? _linkedCaseId;
  String? _linkedChartId;
  Map<String, dynamic>? _customPreviewSnapshot;
  String? _customError;

  // Share & Install state
  String _shareTargetId = 'daily_sky_pulse';
  String _shareAspect = 'story_9x16';
  Map<String, dynamic>? _renderedCard;
  bool _routeArgsApplied = false;

  @override
  void initState() {
    super.initState();
    _loadAll();
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (!_routeArgsApplied) {
      _routeArgsApplied = true;
      final args = ModalRoute.of(context)?.settings.arguments;
      if (args is Map) {
        final wid = args['initialWidgetId']?.toString();
        if (wid != null && wid.isNotEmpty) {
          _shareTargetId = wid.replaceFirst('preset_', '');
        }
      } else if (widget.initialWidgetId != null &&
          widget.initialWidgetId!.isNotEmpty) {
        _shareTargetId = widget.initialWidgetId!.replaceFirst('preset_', '');
      }
    }
  }

  @override
  void dispose() {
    _customTitleCtrl.dispose();
    _pscriptCtrl.dispose();
    super.dispose();
  }

  Future<void> _loadAll() async {
    final bundle = _bridge.listWidgetPresets();
    final presets = ((bundle['presets'] as List?) ?? const [])
        .whereType<Map>()
        .map((e) => e.cast<String, dynamic>())
        .toList();
    final slots = ((bundle['slots'] as List?) ?? const [])
        .whereType<Map>()
        .map((e) => e.cast<String, dynamic>())
        .toList();
    final saved = _bridge.listWidgetConfigs();

    List<Map<String, dynamic>> cases = const [];
    if (ParabolaBridge.isAvailable) {
      try {
        cases = _bridge.listCases();
      } catch (_) {}
    }

    final presetSnaps = <String, Map<String, dynamic>>{};
    for (final p in presets) {
      final pid = (p['id'] ?? '').toString();
      if (pid.isEmpty) continue;
      try {
        presetSnaps[pid] = _bridge.evaluateWidget(widgetId: pid);
      } catch (_) {}
    }

    final savedSnaps = <String, Map<String, dynamic>>{};
    for (final c in saved) {
      final cid = (c['id'] ?? '').toString();
      if (cid.isEmpty) continue;
      try {
        savedSnaps[cid] = _bridge.evaluateWidget(config: c);
      } catch (_) {}
    }

    final caps = await ParabolaPlatformService.instance.getWidgetCapabilities();
    if (!mounted) return;
    setState(() {
      _presets = presets;
      _slots = slots;
      _savedConfigs = saved;
      _cases = cases;
      _presetSnapshots
        ..clear()
        ..addAll(presetSnaps);
      _savedSnapshots
        ..clear()
        ..addAll(savedSnaps);
      _caps = caps;
    });
    _evaluateCustomPreview();
  }

  Map<String, dynamic> _buildDraftCustomConfig({String? idOverride}) {
    return {
      'id': idOverride ?? 'custom_draft',
      'presetId': 'custom',
      'title': _customTitleCtrl.text.trim().isEmpty
          ? 'Custom Observatory'
          : _customTitleCtrl.text.trim(),
      'tradition': _customTradition,
      'size': _customSize,
      'mode': _customMode,
      'slots': List<String>.from(_selectedSlots),
      if (_customMode == 'pscript') 'pscriptSource': _pscriptCtrl.text,
      if (_linkedCaseId != null && _linkedCaseId!.isNotEmpty)
        'caseId': _linkedCaseId,
      if (_linkedChartId != null && _linkedChartId!.isNotEmpty)
        'chartId': _linkedChartId,
      'privacyMode': _customPrivacy,
      'sunriseConvention': _customTradition == 'vedic'
          ? 'disc_center_geometric'
          : 'upper_limb_apparent',
      'refreshMinutes': 15,
      if (_wallpaperId != null) 'wallpaperId': _wallpaperId,
    };
  }

  void _evaluateCustomPreview() {
    try {
      final snap = _bridge.evaluateWidget(config: _buildDraftCustomConfig());
      setState(() {
        _customPreviewSnapshot = snap;
        _customError = null;
      });
    } catch (e) {
      setState(() {
        _customError = e.toString().replaceFirst('Bad state: ', '');
      });
    }
  }

  Future<void> _savePresetOrCustom(Map<String, dynamic> cfg) async {
    final saved = _bridge.saveWidgetConfig(cfg);
    if (saved == null) return;
    await WidgetSyncService.instance.syncWidget(saved);
    await _loadAll();
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(_l.setWsSavedSynced('${saved['title']}')),
      ),
    );
  }

  Future<void> _saveCustomBuilder() async {
    _evaluateCustomPreview();
    if (_customError != null) return;
    final id = 'custom_${DateTime.now().millisecondsSinceEpoch}';
    final cfg = _buildDraftCustomConfig(idOverride: id);
    await _savePresetOrCustom(cfg);
  }

  Future<void> _deleteSavedWidget(Map<String, dynamic> cfg) async {
    final id = (cfg['id'] ?? '').toString();
    final failed = _l.shellUndoFailed;
    _bridge.deleteWidgetConfig(id);
    showUndoToast(context, _l.shellRemovedNamed((cfg['title'] ?? id).toString()), () async {
      if (_bridge.saveWidgetConfig(cfg) == null) throw StateError(failed);
      await WidgetSyncService.instance.syncWidget(cfg);
      if (mounted) await _loadAll();
    });
    await WidgetSyncService.instance.syncAllActiveWidgets();
    await _loadAll();
  }

  void _renderShareCardNow() {
    final card = _bridge.renderWidgetShareCard(
      widgetId: _shareTargetId,
      aspect: _shareAspect,
    );
    setState(() => _renderedCard = card);
  }

  Future<void> _saveOrShareRenderedCard() async {
    _renderShareCardNow();
    final card = _renderedCard;
    if (card == null) return;
    final b64 = (card['pngBase64'] ?? '').toString();
    if (b64.isEmpty) return;
    final bytes = base64Decode(b64);
    final tmpPath =
        '${Directory.systemTemp.path}/parabola_widget_${DateTime.now().millisecondsSinceEpoch}.png';
    await File(tmpPath).writeAsBytes(bytes, flush: true);
    await ParabolaPlatformService.instance.shareFile(
      tmpPath,
      mimeType: 'image/png',
      title: 'PARABOLA Astro Widget',
      text: (card['altText'] ?? '').toString(),
    );
  }

  Future<void> _pinAndroidWidget(String sizeFamily) async {
    final ok = await ParabolaPlatformService.instance.requestPinAndroidWidget(
      sizeFamily: sizeFamily,
      widgetId: _shareTargetId,
    );
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(
          ok
              ? _l.setWsPinOpened(sizeFamily)
              : _l.setWsPinUnsupported,
        ),
      ),
    );
  }

  String _bodySlotLabel(String sid) {
    final spec = sid.substring(sid.indexOf(':') + 1);
    final id = int.tryParse(spec);
    return id == null ? spec : ParabolaBridge().bodyName(id);
  }

  /// Any points as `body:<id>` slots, within the 6-slot limit.
  Future<void> _chooseBodySlots() async {
    bool isBody(String s) => s.startsWith('body:');
    final others = _selectedSlots.where((s) => !isBody(s)).toList();
    final picked = await showBodySelectionSheet(
      context,
      title: _l.setWsBodiesSheetTitle,
      initial: [
        for (final s in _selectedSlots.where(isBody))
          if (int.tryParse(s.substring(5)) case final id?) id
      ],
      maxCount: 6 - others.length,
      allowEmpty: others.isNotEmpty,
    );
    if (picked == null || !mounted) return;
    setState(() {
      _selectedSlots
        ..removeWhere(isBody)
        ..addAll([for (final id in picked) 'body:$id']);
    });
    _evaluateCustomPreview();
  }

  @override
  Widget build(BuildContext context) {
    final tabs = [
      Tab(text: _l.setWsTabPresets),
      Tab(text: _l.setWsTabMine),
      Tab(text: _l.setWsTabCustom),
      Tab(text: _l.setWsTabShare),
    ];

    return DefaultTabController(
      length: tabs.length,
      initialIndex: widget.initialTabIndex.clamp(0, tabs.length - 1),
      child: Scaffold(
        backgroundColor: AppTheme.background,
        appBar: AppBar(
          backgroundColor: AppTheme.appBarSurface,
          title: Text(_l.setWsTitle),
          actions: [
            const LanguageQuickToggleButton(),
            if (Platform.isAndroid || Platform.isIOS)
              IconButton(
                key: const Key('widget_studio_wheel_widget_btn'),
                tooltip: _l.wwTitle,
                icon: const Icon(PIcons.widgets_rounded),
                onPressed: () => Navigator.of(context).pushNamed('/wheel_widget'),
              ),
            if (DesktopWidgetHost.isDesktop)
              IconButton(
                key: const Key('widget_studio_desktop_widget_btn'),
                tooltip: _l.lwStudioEntry,
                icon: const Icon(PIcons.widgets_rounded),
                onPressed: () =>
                    Navigator.of(context).pushNamed('/desktop_widgets'),
              ),
            IconButton(
              key: const Key('widget_studio_sync_all_btn'),
              tooltip: _l.setWsSyncAllTooltip,
              icon: const Icon(PIcons.sync_rounded),
              onPressed: () async {
                final ok = await WidgetSyncService.instance
                    .syncAllActiveWidgets();
                if (!context.mounted) return;
                ScaffoldMessenger.of(context).showSnackBar(
                  SnackBar(
                    content: Text(
                      ok
                          ? _l.setWsSyncedTo(_caps.platformKind)
                          : _l.setWsEvaluatedLocally(_caps.platformKind),
                    ),
                  ),
                );
              },
            ),
          ],
          bottom: TabBar(
            isScrollable: true,
            tabs: tabs,
            indicatorColor: AppTheme.gold,
            labelColor: AppTheme.text,
            unselectedLabelColor: AppTheme.textMuted,
          ),
        ),
        body: TabBarView(
          children: [
            _buildPresetsTab(),
            _buildMyWidgetsTab(),
            _buildCustomBuilderTab(),
            _buildShareInstallTab(),
          ],
        ),
      ),
    );
  }

  Widget _buildPresetsTab() {
    final filtered = _presets.where((p) {
      if (_traditionFilter == 'all') return true;
      return (p['tradition'] ?? '').toString() == _traditionFilter;
    }).toList();

    final sizeOptions = [
      ('lock_inline', _l.setWsSizeLockInline),
      ('lock_circular', _l.setWsSizeLockRing),
      ('lock_rect', _l.setWsSizeLockRect),
      ('small', _l.setWsSizeSmall),
      ('medium', _l.setWsSizeMedium),
      ('large', _l.setWsSizeLarge),
    ];

    return SingleChildScrollView(
      padding: const EdgeInsets.all(16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          _buildWallpaperPicker(),
          const SizedBox(height: 12),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: ['all', 'vedic', 'tropical', 'hybrid'].map((t) {
              return ChoiceChip(
                key: Key('widget_filter_$t'),
                label: Text(
                  t == 'all' ? _l.setWsFilterAll(_presets.length) : _tradLabel(t),
                ),
                selected: _traditionFilter == t,
                onSelected: (_) => setState(() => _traditionFilter = t),
              );
            }).toList(),
          ),
          const SizedBox(height: 10),
          SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            child: Row(
              children: sizeOptions.map((opt) {
                return Padding(
                  padding: const EdgeInsets.only(right: 8),
                  child: ChoiceChip(
                    key: Key('widget_size_preview_${opt.$1}'),
                    label: Text(opt.$2),
                    selected: _previewSize == opt.$1,
                    onSelected: (_) => setState(() => _previewSize = opt.$1),
                  ),
                );
              }).toList(),
            ),
          ),
          const SizedBox(height: 14),
          for (final preset in filtered) ...[
            Builder(
              builder: (context) {
                final pid = (preset['id'] ?? '').toString();
                final snap = _presetSnapshots[pid];
                return Padding(
                  padding: const EdgeInsets.only(bottom: 14),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      if (snap != null)
                        AstroWidgetCard(
                          snapshot: snap,
                          sizeOverride: _previewSize,
                          wallpaperId: _wallpaperId,
                          onOpenKbSlug: (slug) => showKnowledgebaseArticleSheet(
                            context,
                            slug: slug,
                          ),
                        )
                      else
                        ListTile(
                          title: Text((preset['title'] ?? pid).toString()),
                          subtitle: Text((preset['tagline'] ?? '').toString()),
                        ),
                      const SizedBox(height: 6),
                      Wrap(
                        spacing: 8,
                        runSpacing: 4,
                        children: [
                          TextButton.icon(
                            icon: const Icon(
                              PIcons.bookmark_add_outlined,
                              size: 17,
                            ),
                            label: Text(_l.setWsSaveSync),
                            onPressed: () {
                              final cfg = {
                                'id': 'saved_$pid',
                                'presetId': pid,
                                'title': preset['title'],
                                'tradition': preset['tradition'],
                                'size': _previewSize,
                                'mode': 'preset',
                                'slots': preset['defaultSlots'] ?? const [],
                                'privacyMode': 'sky_only_when_locked',
                                'sunriseConvention':
                                    preset['tradition'] == 'vedic'
                                    ? 'disc_center_geometric'
                                    : 'upper_limb_apparent',
                                'refreshMinutes': 15,
                                if (_wallpaperId != null)
                                  'wallpaperId': _wallpaperId,
                              };
                              _savePresetOrCustom(cfg);
                            },
                          ),
                          TextButton.icon(
                            icon: const Icon(
                              PIcons.ios_share_rounded,
                              size: 17,
                            ),
                            label: Text(_l.setWsCard),
                            onPressed: () {
                              setState(() => _shareTargetId = pid);
                              _renderShareCardNow();
                              DefaultTabController.of(context).animateTo(3);
                            },
                          ),
                        ],
                      ),
                    ],
                  ),
                );
              },
            ),
          ],
        ],
      ),
    );
  }

  Widget _buildMyWidgetsTab() {
    if (_savedConfigs.isEmpty) {
      return Center(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(PIcons.widgets_outlined, size: 48, color: AppTheme.gold),
              const SizedBox(height: 12),
              Text(
                _l.setWsNoSavedTitle,
                style: TextStyle(
                  color: AppTheme.text,
                  fontSize: 18,
                  fontWeight: FontWeight.w700,
                ),
              ),
              const SizedBox(height: 6),
              Text(
                _l.setWsNoSavedBody,
                textAlign: TextAlign.center,
                style: TextStyle(color: AppTheme.textMuted),
              ),
            ],
          ),
        ),
      );
    }

    return ListView.separated(
      padding: const EdgeInsets.all(16),
      itemCount: _savedConfigs.length,
      separatorBuilder: (_, _) => const SizedBox(height: 12),
      itemBuilder: (context, idx) {
        final cfg = _savedConfigs[idx];
        final cid = (cfg['id'] ?? '').toString();
        final snap = _savedSnapshots[cid];
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            if (snap != null)
              AstroWidgetCard(
                snapshot: snap,
                onOpenKbSlug: (slug) =>
                    showKnowledgebaseArticleSheet(context, slug: slug),
                trailingAction: IconButton(
                  tooltip: _l.setWsDeleteWidget,
                  icon: Icon(
                    PIcons.delete_outline,
                    size: 18,
                    color: AppTheme.error,
                  ),
                  onPressed: () => _deleteSavedWidget(cfg),
                ),
              )
            else
              ListTile(
                title: Text((cfg['title'] ?? cid).toString()),
                subtitle: Text('${cfg['mode']} · ${cfg['size']}'),
                trailing: IconButton(
                  tooltip: _l.setWsDeleteSavedWidget,
                  icon: const Icon(PIcons.delete_outline),
                  onPressed: () => _deleteSavedWidget(cfg),
                ),
              ),
          ],
        );
      },
    );
  }

  /// One wallpaper choice for the studio: it applies to previews, preset
  /// saves and custom widgets alike.
  Widget _buildWallpaperPicker() {
    Widget tile(String? id, String label, Widget thumb) {
      final selected = _wallpaperId == id;
      return Semantics(
        button: true,
        selected: selected,
        label: _l.setWsWallpaperLabel(label),
        child: GestureDetector(
          key: Key('widget_wallpaper_${id ?? 'none'}'),
          onTap: () {
            setState(() => _wallpaperId = id);
            _evaluateCustomPreview();
          },
          child: Column(
            children: [
              AnimatedContainer(
                duration: const Duration(milliseconds: 180),
                width: 64,
                height: 64,
                decoration: BoxDecoration(
                  borderRadius: BorderRadius.circular(16),
                  border: Border.all(
                    color: selected ? AppTheme.gold : Colors.white24,
                    width: selected ? 2.2 : 0.8,
                  ),
                ),
                child: ClipRRect(
                  borderRadius: BorderRadius.circular(14),
                  child: thumb,
                ),
              ),
              const SizedBox(height: 4),
              SizedBox(
                width: 70,
                child: Text(
                  label,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  textAlign: TextAlign.center,
                  style: TextStyle(
                    fontSize: 10.5,
                    color: selected ? AppTheme.text : AppTheme.textMuted,
                    fontWeight: selected ? FontWeight.w700 : FontWeight.w500,
                  ),
                ),
              ),
            ],
          ),
        ),
      );
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          _l.setWsWallpaperHeader,
          style: TextStyle(
            color: AppTheme.textMuted,
            fontSize: 11,
            fontWeight: FontWeight.w700,
            letterSpacing: 1.0,
          ),
        ),
        const SizedBox(height: 8),
        // Sized by its content, so long labels or large text grow it.
        SingleChildScrollView(
          scrollDirection: Axis.horizontal,
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              tile(
                null,
                _l.setWsTheme,
                ColoredBox(
                  color: AppTheme.surface,
                  child: Icon(PIcons.format_color_reset_rounded, color: AppTheme.textMuted),
                ),
              ),
              for (final p in kChartWallpaperPresets)
                Padding(
                  padding: const EdgeInsetsDirectional.only(start: 10),
                  child: tile(
                    p.id,
                    localizedWallpaperTitle(_l, p),
                    p.assetPath != null
                        ? Image.asset(
                            p.assetPath!,
                            fit: BoxFit.cover,
                            cacheWidth: 160,
                          )
                        : DecoratedBox(
                            decoration: BoxDecoration(
                              gradient: LinearGradient(
                                colors: p.gradientColors,
                              ),
                            ),
                          ),
                  ),
                ),
            ],
          ),
        ),
      ],
    );
  }

  Widget _buildCustomBuilderTab() {
    return SingleChildScrollView(
      padding: const EdgeInsets.all(16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          _buildWallpaperPicker(),
          const SizedBox(height: 12),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              ChoiceChip(
                key: const Key('custom_mode_slots_chip'),
                label: Text(_l.setWsModeSlots),
                selected: _customMode == 'modular_slots',
                onSelected: (_) {
                  setState(() => _customMode = 'modular_slots');
                  _evaluateCustomPreview();
                },
              ),
              ChoiceChip(
                key: const Key('custom_mode_script_chip'),
                label: Text(_l.setWsModeFormula),
                selected: _customMode == 'pscript',
                onSelected: (_) {
                  setState(() => _customMode = 'pscript');
                  _evaluateCustomPreview();
                },
              ),
            ],
          ),
          const SizedBox(height: 12),
          TextField(
            key: const Key('custom_widget_title_field'),
            controller: _customTitleCtrl,
            decoration: InputDecoration(
              labelText: _l.setWsWidgetTitle,
              border: OutlineInputBorder(),
            ),
            onChanged: (_) => _evaluateCustomPreview(),
          ),
          const SizedBox(height: 12),
          Wrap(
            spacing: 8,
            runSpacing: 6,
            children: ['vedic', 'tropical', 'hybrid', 'custom'].map((tr) {
              return ChoiceChip(
                label: Text(_tradLabel(tr)),
                selected: _customTradition == tr,
                onSelected: (_) {
                  setState(() => _customTradition = tr);
                  _evaluateCustomPreview();
                },
              );
            }).toList(),
          ),
          const SizedBox(height: 8),
          Wrap(
            spacing: 8,
            runSpacing: 6,
            children:
                [
                  'lock_inline',
                  'lock_circular',
                  'lock_rect',
                  'small',
                  'medium',
                  'large',
                ].map((sz) {
                  return ChoiceChip(
                    label: Text(sz),
                    selected: _customSize == sz,
                    onSelected: (_) {
                      setState(() => _customSize = sz);
                      _evaluateCustomPreview();
                    },
                  );
                }).toList(),
          ),
          const SizedBox(height: 8),
          Wrap(
            spacing: 8,
            runSpacing: 6,
            children:
                [
                  ('sky_only_when_locked', _l.setWsPrivacyRedact),
                  ('always_allow_natal', _l.setWsPrivacyNatal),
                  ('sky_only', _l.setWsPrivacySky),
                ].map((pm) {
                  return ChoiceChip(
                    label: Text(pm.$2),
                    selected: _customPrivacy == pm.$1,
                    onSelected: (_) {
                      setState(() => _customPrivacy = pm.$1);
                      _evaluateCustomPreview();
                    },
                  );
                }).toList(),
          ),
          if (_cases.isNotEmpty) ...[
            const SizedBox(height: 10),
            DropdownButtonFormField<String>(
              isExpanded: true,
              initialValue: _linkedCaseId,
              decoration: InputDecoration(
                labelText: _l.setWsLinkedCase,
                border: OutlineInputBorder(),
              ),
              items: [
                DropdownMenuItem<String>(
                  value: null,
                  child: Text(
                    _l.setWsNoneSkyOnly,
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
                ..._cases.map((c) {
                  final id = (c['id'] ?? '').toString();
                  final title = (c['title'] ?? id).toString();
                  return DropdownMenuItem<String>(
                    value: id,
                    child: Text(title, overflow: TextOverflow.ellipsis),
                  );
                }),
              ],
              onChanged: (val) {
                setState(() {
                  _linkedCaseId = val;
                  _linkedChartId = null;
                });
                _evaluateCustomPreview();
              },
            ),
          ],
          const SizedBox(height: 14),
          if (_customMode == 'modular_slots') ...[
            Text(
              _l.setWsPickSlots(_selectedSlots.length),
              style: TextStyle(
                color: AppTheme.text,
                fontWeight: FontWeight.w600,
              ),
            ),
            const SizedBox(height: 8),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: _slots.map<Widget>((s) {
                final sid = (s['id'] ?? '').toString();
                final lbl = (s['label'] ?? sid).toString();
                final selected = _selectedSlots.contains(sid);
                return FilterChip(
                  key: Key('slot_chip_$sid'),
                  label: Text(lbl),
                  selected: selected,
                  onSelected: (on) {
                    setState(() {
                      if (on) {
                        if (_selectedSlots.length < 6 &&
                            !_selectedSlots.contains(sid)) {
                          _selectedSlots.add(sid);
                        }
                      } else if (_selectedSlots.length > 1) {
                        _selectedSlots.remove(sid);
                      }
                    });
                    _evaluateCustomPreview();
                  },
                );
              }).toList()
                ..addAll([
                  // Chosen midpoints, e.g. slot "midpoint:Sun/Moon".
                  for (final sid in _selectedSlots.where((x) =>
                      x.startsWith('midpoint:') || x.startsWith('body:')))
                    InputChip(
                      key: Key('slot_chip_$sid'),
                      label: Text(_bodySlotLabel(sid)),
                      selected: true,
                      onDeleted: _selectedSlots.length > 1
                          ? () {
                              setState(() => _selectedSlots.remove(sid));
                              _evaluateCustomPreview();
                            }
                          : null,
                    ),
                  ActionChip(
                    key: const Key('slot_choose_bodies'),
                    avatar: const Icon(PIcons.adjust_rounded, size: 16),
                    label: Text(_l.setWsBodies),
                    onPressed: _chooseBodySlots,
                  ),
                  ActionChip(
                    key: const Key('slot_add_midpoint'),
                    avatar: const Icon(PIcons.add, size: 16),
                    label: Text(_l.setWsMidpoint),
                    onPressed: _selectedSlots.length >= 6
                        ? null
                        : () async {
                            final id = await showMidpointPicker(context);
                            if (id == null) return;
                            final sid = 'midpoint:${midpointLabel(id)}';
                            if (_selectedSlots.contains(sid)) return;
                            setState(() => _selectedSlots.add(sid));
                            _evaluateCustomPreview();
                          },
                  ),
                ]),
            ),
          ] else ...[
            Text(
              _l.setWsFormulaHeader,
              style: TextStyle(
                color: AppTheme.text,
                fontWeight: FontWeight.w600,
              ),
            ),
            const SizedBox(height: 8),
            TextField(
              key: const Key('custom_pscript_field'),
              controller: _pscriptCtrl,
              minLines: 4,
              maxLines: 8,
              style: const TextStyle(fontFamily: 'monospace', fontSize: 12.5),
              decoration: const InputDecoration(
                border: OutlineInputBorder(),
                hintText:
                    'TITLE "My Scan"\nSAMPLE FROM 2026-06-15 TO 2026-06-17 STEP 1d SELECT sign(Sun), sign(Moon)',
              ),
            ),
            const SizedBox(height: 8),
            Align(
              alignment: Alignment.centerLeft,
              child: ElevatedButton.icon(
                key: const Key('custom_eval_script_btn'),
                onPressed: _evaluateCustomPreview,
                icon: const Icon(PIcons.play_arrow_rounded),
                label: Text(_l.setWsEvaluateFormula),
              ),
            ),
          ],
          if (_customError != null) ...[
            const SizedBox(height: 10),
            Container(
              padding: const EdgeInsets.all(12),
              decoration: BoxDecoration(
                color: AppTheme.error.withValues(alpha: 0.14),
                borderRadius: BorderRadius.circular(12),
                border: Border.all(color: AppTheme.error),
              ),
              child: Text(
                _customError!,
                style: TextStyle(color: AppTheme.error, fontSize: 12.5),
              ),
            ),
          ],
          const SizedBox(height: 14),
          if (_customPreviewSnapshot != null) ...[
            Text(
              _l.setWsLivePreview,
              style: TextStyle(
                color: AppTheme.textMuted,
                fontSize: 11,
                fontWeight: FontWeight.w700,
                letterSpacing: 1.0,
              ),
            ),
            const SizedBox(height: 6),
            AstroWidgetCard(
              snapshot: _customPreviewSnapshot!,
              onOpenKbSlug: (slug) =>
                  showKnowledgebaseArticleSheet(context, slug: slug),
            ),
          ],
          const SizedBox(height: 14),
          FilledButton.icon(
            key: const Key('custom_save_widget_btn'),
            onPressed: _saveCustomBuilder,
            icon: const Icon(PIcons.save_alt_rounded),
            label: Text(_l.setWsSaveCustom),
          ),
        ],
      ),
    );
  }

  Widget _buildShareInstallTab() {
    final adaptiveCard = _bridge.exportWidgetAdaptiveCard(
      widgetId: _shareTargetId,
    );
    final adaptiveJson = const JsonEncoder.withIndent(
      '  ',
    ).convert(adaptiveCard);
    final webEmbed =
        '<script type="module" src="/parabola-widget.js"></script>\n<parabola-widget src="/widget_timeline.json" preset="$_shareTargetId" size="medium"></parabola-widget>';

    final targetItems = <DropdownMenuItem<String>>[
      ..._presets.map(
        (p) => DropdownMenuItem<String>(
          value: (p['id'] ?? '').toString(),
          child: Text((p['title'] ?? '').toString()),
        ),
      ),
      ..._savedConfigs.map(
        (c) => DropdownMenuItem<String>(
          value: (c['id'] ?? '').toString(),
          child: Text(_l.setWsCustomItem('${c['title'] ?? c['id']}')),
        ),
      ),
    ];

    final effectiveTarget = targetItems.any((e) => e.value == _shareTargetId)
        ? _shareTargetId
        : (targetItems.isNotEmpty ? targetItems.first.value : null);

    return SingleChildScrollView(
      padding: const EdgeInsets.all(16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (targetItems.isNotEmpty)
            DropdownButtonFormField<String>(
              isExpanded: true,
              initialValue: effectiveTarget,
              decoration: InputDecoration(
                labelText: _l.setWsExportTarget,
                border: OutlineInputBorder(),
              ),
              items: targetItems,
              onChanged: (v) {
                if (v != null) {
                  setState(() {
                    _shareTargetId = v;
                    _renderedCard = null;
                  });
                }
              },
            ),
          const SizedBox(height: 12),
          Text(
            _l.setWsShareCardHeader,
            style: TextStyle(color: AppTheme.text, fontWeight: FontWeight.w700),
          ),
          const SizedBox(height: 8),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children:
                [
                  ('story_9x16', _l.setWsAspectStory),
                  ('square_1x1', _l.setWsAspectSquare),
                  ('wide_16x9', _l.setWsAspectWide),
                ].map((a) {
                  return ChoiceChip(
                    label: Text(a.$2),
                    selected: _shareAspect == a.$1,
                    onSelected: (_) => setState(() {
                      _shareAspect = a.$1;
                      _renderedCard = null;
                    }),
                  );
                }).toList(),
          ),
          const SizedBox(height: 10),
          Wrap(
            spacing: 10,
            runSpacing: 8,
            children: [
              ElevatedButton.icon(
                key: const Key('share_render_png_btn'),
                onPressed: _renderShareCardNow,
                icon: const Icon(PIcons.image_outlined),
                label: Text(_l.setWsRenderCard),
              ),
              OutlinedButton.icon(
                onPressed: _saveOrShareRenderedCard,
                icon: const Icon(PIcons.share_rounded),
                label: Text(_l.setWsShareCard),
              ),
            ],
          ),
          if (_renderedCard != null &&
              (_renderedCard!['pngBase64'] ?? '').toString().isNotEmpty) ...[
            const SizedBox(height: 12),
            Container(
              constraints: const BoxConstraints(maxHeight: 280),
              padding: const EdgeInsets.all(8),
              decoration: BoxDecoration(
                color: AppTheme.surface,
                borderRadius: BorderRadius.circular(14),
                border: Border.all(color: AppTheme.border),
              ),
              child: Image.memory(
                base64Decode(_renderedCard!['pngBase64'].toString()),
                fit: BoxFit.contain,
              ),
            ),
          ],
          const Divider(height: 32),
          Text(
            _l.setWsPlatformInstall(_caps.platformKind.toUpperCase()),
            style: TextStyle(color: AppTheme.text, fontWeight: FontWeight.w700),
          ),
          const SizedBox(height: 6),
          Text(
            _caps.setupSummary.isEmpty
                ? _l.setWsSupportsSummary
                : _caps.setupSummary,
            style: TextStyle(color: AppTheme.textMuted, fontSize: 12.5),
          ),
          const SizedBox(height: 10),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              for (final sz in const ['small', 'medium', 'large'])
                OutlinedButton.icon(
                  key: Key('android_pin_$sz'),
                  // One pin marks the group; the sizes speak for themselves.
                  icon: sz == 'small'
                      ? const Icon(PIcons.push_pin_outlined, size: 17)
                      : null,
                  label: Text(
                    sz == 'small'
                        ? _l.setWsPinAndroidSmall
                        : sz == 'medium'
                            ? _l.setWsPinMedium
                            : _l.setWsPinLarge,
                  ),
                  onPressed: () => _pinAndroidWidget(sz),
                ),
            ],
          ),
          const SizedBox(height: 16),
          ListTile(
            contentPadding: EdgeInsets.zero,
            title: Text(_l.setWsCopyAdaptive),
            trailing: IconButton(
              tooltip: _l.setWsCopyAdaptiveTooltip,
              icon: const Icon(PIcons.copy_rounded),
              onPressed: () {
                Clipboard.setData(ClipboardData(text: adaptiveJson));
                ScaffoldMessenger.of(context).showSnackBar(
                  SnackBar(
                    content: Text(_l.setWsCopiedAdaptive),
                  ),
                );
              },
            ),
          ),
          ListTile(
            contentPadding: EdgeInsets.zero,
            title: Text(_l.setWsCopyEmbed),
            trailing: IconButton(
              tooltip: _l.setWsCopyEmbedTooltip,
              icon: const Icon(PIcons.copy_rounded),
              onPressed: () {
                Clipboard.setData(ClipboardData(text: webEmbed));
                ScaffoldMessenger.of(context).showSnackBar(
                  SnackBar(
                    content: Text(_l.setWsCopiedEmbed),
                  ),
                );
              },
            ),
          ),
        ],
      ),
    );
  }
}
