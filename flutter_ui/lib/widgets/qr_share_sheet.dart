import 'dart:async';
import 'chart_code_view.dart';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../feature_gates.dart';
import '../ffi_bridge.dart';
import '../services/platform_service.dart';
import '../l10n/parabola_l10n.dart';
import '../theme.dart';
import 'astro_sticker_sheet.dart';
import 'qr_themes.dart';
import '../icons/parabola_icons.dart';
import '../design_tokens.dart';

export 'qr_themes.dart';

String _lastSelectedQrThemeId = QrVisualTheme.observatory.id;

@visibleForTesting
void resetQrShareThemeSelection() {
  _lastSelectedQrThemeId = QrVisualTheme.observatory.id;
}

/// Resolved chart snapshot parameters passed to the sticker studio.
class StickerChartContext {
  final double jdUt;
  final double lat;
  final double lon;
  final bool hasLocation;
  final String hsys;
  final String? title;
  final int? siderealAyanamsa;
  final Map<String, dynamic>? siderealConfig;

  const StickerChartContext({
    required this.jdUt,
    required this.lat,
    required this.lon,
    required this.hasLocation,
    required this.hsys,
    this.title,
    this.siderealAyanamsa,
    this.siderealConfig,
  });
}

int? _parseYearInt(dynamic raw) {
  if (raw is int) return raw;
  if (raw is num) return raw.toInt();
  if (raw is String) return int.tryParse(raw.trim());
  return null;
}

({int hour, int minute, int second}) _parseStickerTimeStr(String? raw) {
  if (raw == null || raw.trim().isEmpty) {
    return (hour: 12, minute: 0, second: 0);
  }
  final s = raw.trim().toLowerCase();
  if (s == 'unknown' || s == 'noon') {
    return (hour: 12, minute: 0, second: 0);
  }
  final m = RegExp(r'^(\d{1,2}):(\d{2})(?::(\d{2}))?\s*(am|pm)?$').firstMatch(s);
  if (m == null) {
    return (hour: 12, minute: 0, second: 0);
  }
  var h = int.parse(m.group(1)!);
  final min = int.parse(m.group(2)!).clamp(0, 59);
  final sec = m.group(3) != null ? int.parse(m.group(3)!).clamp(0, 59) : 0;
  final mer = m.group(4);
  if (mer == 'pm' && h < 12) h += 12;
  if (mer == 'am' && h == 12) h = 0;
  return (hour: h.clamp(0, 23), minute: min, second: sec);
}

/// Resolves exact chart parameters (`jdUt`, location, houses, sidereal flags)
/// for message stickers from explicit `stickerContext`, `chartInput`, or vault
/// `caseId` / `chartId` so stickers never default to the current transit time
/// when a natal/event/wound chart is active.
@visibleForTesting
StickerChartContext resolveStickerChartContext({
  String? caseId,
  String? chartId,
  Map<String, dynamic>? chartInput,
  Map<String, dynamic>? stickerContext,
  Map<String, dynamic>? fallbackBundle,
  String? fallbackTitle,
  Map<String, dynamic>? Function(String caseId)? caseLookup,
}) {
  double? pickFiniteDouble(Map<String, dynamic>? m, List<String> keys) {
    if (m == null) return null;
    for (final k in keys) {
      final v = m[k];
      if (v is num && v.toDouble().isFinite) return v.toDouble();
    }
    return null;
  }

  bool? pickBool(Map<String, dynamic>? m, List<String> keys) {
    if (m == null) return null;
    for (final k in keys) {
      if (m[k] is bool) return m[k] as bool;
    }
    return null;
  }

  String? pickNonEmptyString(Map<String, dynamic>? m, List<String> keys) {
    if (m == null) return null;
    for (final k in keys) {
      final v = m[k];
      if (v is String && v.trim().isNotEmpty) return v.trim();
    }
    return null;
  }

  int? pickInt(Map<String, dynamic>? m, List<String> keys) {
    if (m == null) return null;
    for (final k in keys) {
      final v = m[k];
      if (v is num) return v.toInt();
    }
    return null;
  }

  Map<String, dynamic>? pickMap(Map<String, dynamic>? m, List<String> keys) {
    if (m == null) return null;
    for (final k in keys) {
      if (m[k] is Map) return (m[k] as Map).cast<String, dynamic>();
    }
    return null;
  }

  const jdKeys = ['jdUt', 'jd_ut', 'jdUtOverride', 'jd_ut_override'];

  // 1. Explicit JD on stickerContext or chartInput
  double? resolvedJd =
      pickFiniteDouble(stickerContext, jdKeys) ??
      pickFiniteDouble(chartInput, jdKeys);
  double? resolvedLat =
      pickFiniteDouble(stickerContext, ['lat']) ??
      pickFiniteDouble(chartInput, ['lat']);
  double? resolvedLon =
      pickFiniteDouble(stickerContext, ['lon']) ??
      pickFiniteDouble(chartInput, ['lon']);
  bool? resolvedHasLoc =
      pickBool(stickerContext, ['hasLocation', 'has_location', 'locationKnown']) ??
      pickBool(chartInput, ['hasLocation', 'has_location', 'locationKnown']);
  String? resolvedHsys =
      pickNonEmptyString(stickerContext, ['hsys']) ??
      pickNonEmptyString(chartInput, ['hsys']);
  int? resolvedAyanamsa =
      pickInt(stickerContext, ['siderealAyanamsa', 'sidereal_ayanamsa']) ??
      pickInt(chartInput, ['siderealAyanamsa', 'sidereal_ayanamsa']);
  Map<String, dynamic>? resolvedSidConfig =
      pickMap(stickerContext, ['siderealConfig', 'sidereal_config']) ??
      pickMap(chartInput, ['siderealConfig', 'sidereal_config']);
  String? resolvedTitle =
      pickNonEmptyString(stickerContext, ['title', 'label']) ??
      pickNonEmptyString(chartInput, ['title', 'label']);

  // 2. Vault lookup when opened for a persisted Case or Chart
  final cleanCaseId = caseId?.trim();
  if (cleanCaseId != null &&
      cleanCaseId.isNotEmpty &&
      (resolvedJd == null || resolvedLat == null || resolvedLon == null)) {
    final lookup =
        caseLookup ?? (ParabolaBridge.isAvailable ? ParabolaBridge().getCase : null);
    final caseObj = lookup?.call(cleanCaseId);
    if (caseObj != null) {
      final charts = (caseObj['charts'] as List?)
              ?.whereType<Map>()
              .map((e) => e.cast<String, dynamic>())
              .toList() ??
          const <Map<String, dynamic>>[];
      Map<String, dynamic>? targetChart;
      final cleanChartId = chartId?.trim();
      final primaryId = (caseObj['primaryChartId'] as String?)?.trim();
      if (cleanChartId != null && cleanChartId.isNotEmpty) {
        for (final ch in charts) {
          if (ch['id'] == cleanChartId) {
            targetChart = ch;
            break;
          }
        }
      }
      if (targetChart == null && primaryId != null && primaryId.isNotEmpty) {
        for (final ch in charts) {
          if (ch['id'] == primaryId) {
            targetChart = ch;
            break;
          }
        }
      }
      targetChart ??= charts.isNotEmpty ? charts.first : null;

      if (targetChart != null) {
        resolvedJd ??= pickFiniteDouble(targetChart, jdKeys);
        resolvedHasLoc ??= pickBool(
          targetChart,
          ['locationKnown', 'hasLocation', 'has_location'],
        );
        if (resolvedHasLoc != false) {
          resolvedLat ??= pickFiniteDouble(targetChart, ['lat']);
          resolvedLon ??= pickFiniteDouble(targetChart, ['lon']);
        }
        resolvedHsys ??= pickNonEmptyString(targetChart, ['hsys']);
        resolvedAyanamsa ??= pickInt(
          targetChart,
          ['siderealAyanamsa', 'sidereal_ayanamsa'],
        );
        resolvedSidConfig ??= pickMap(
          targetChart,
          ['siderealConfig', 'sidereal_config'],
        );
        resolvedTitle ??= pickNonEmptyString(targetChart, ['label', 'title']);
      }
      resolvedTitle ??= pickNonEmptyString(caseObj, ['title']);
    }
  }

  // 3. Reconstruct JD from calendar date/time components when chartInput omits jdUt
  if (resolvedJd == null) {
    final dateSource =
        (_parseYearInt(stickerContext?['year']) != null ? stickerContext : null) ??
        (_parseYearInt(chartInput?['year']) != null ? chartInput : null);
    if (dateSource != null) {
      final year = _parseYearInt(dateSource['year'])!;
      final month = (_parseYearInt(dateSource['month']) ?? 1).clamp(1, 12);
      final day = (_parseYearInt(dateSource['day']) ?? 1).clamp(1, 31);
      final tStr = pickNonEmptyString(dateSource, ['timeStr', 'time_str', 'time']);
      final tType =
          (pickNonEmptyString(dateSource, ['timeType', 'time_type']) ?? '')
              .toUpperCase();
      final tm = tType == 'UNKNOWN'
          ? (hour: 12, minute: 0, second: 0)
          : _parseStickerTimeStr(tStr);
      var jd = utcDateTimeToJd(
        DateTime.utc(year, month, day, tm.hour, tm.minute, tm.second),
      );
      final offset = pickFiniteDouble(
        dateSource,
        ['utcOffsetHours', 'utc_offset_hours'],
      );
      if (offset != null) {
        jd -= offset / 24.0;
      }
      if (jd.isFinite) {
        resolvedJd = jd;
      }
    }
  }

  // 4. Bundle fallbacks & safe defaults
  resolvedJd ??= pickFiniteDouble(fallbackBundle, jdKeys) ?? nowUtcJd();
  resolvedTitle ??=
      pickNonEmptyString(fallbackBundle, ['title']) ?? fallbackTitle;

  final effectiveHasLoc = resolvedHasLoc ?? true;
  return StickerChartContext(
    jdUt: resolvedJd,
    lat: resolvedLat ?? 51.4779,
    lon: resolvedLon ?? -0.0015,
    hasLocation: effectiveHasLoc,
    hsys: resolvedHsys ?? 'W',
    title: resolvedTitle,
    siderealAyanamsa: resolvedAyanamsa,
    siderealConfig: resolvedSidConfig,
  );
}

Future<void> showQrShareSheet(
  BuildContext context, {
  String? caseId,
  String? chartId,
  Map<String, dynamic>? chartInput,
  Map<String, dynamic>? stickerContext,
  String? fallbackTitle,
  Map<String, dynamic>? initialBundle,
  String? initialThemeId,
}) {
  return showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    useSafeArea: true,
    backgroundColor: AppTheme.surface,
    shape: const RoundedRectangleBorder(
      borderRadius: BorderRadius.vertical(top: Radius.circular(22)),
    ),
    builder: (ctx) => _QrShareSheetContent(
      caseId: caseId,
      chartId: chartId,
      chartInput: chartInput,
      stickerContext: stickerContext,
      fallbackTitle: fallbackTitle,
      initialBundle: initialBundle,
      initialThemeId: initialThemeId,
    ),
  );
}

class _QrShareSheetContent extends StatefulWidget {
  final String? caseId;
  final String? chartId;
  final Map<String, dynamic>? chartInput;
  final Map<String, dynamic>? stickerContext;
  final String? fallbackTitle;
  final Map<String, dynamic>? initialBundle;
  final String? initialThemeId;

  const _QrShareSheetContent({
    this.caseId,
    this.chartId,
    this.chartInput,
    this.stickerContext,
    this.fallbackTitle,
    this.initialBundle,
    this.initialThemeId,
  });

  @override
  State<_QrShareSheetContent> createState() => _QrShareSheetContentState();
}

class _QrShareSheetContentState extends State<_QrShareSheetContent> {
  // Start from the saved share defaults (Content Studio → Share defaults).
  final _defaults = AppThemeController.instance.workspacePreferences.shareDefaults;
  late bool _includeNotes = _defaults.includeNotes;
  late bool _includeZr = _defaults.includeZr;
  bool _includePhotos = true;
  late bool _showCode = _defaults.preferChartCode;
  Map<String, dynamic>? _bundle;
  String? _error;

  late QrVisualTheme _selectedTheme;
  Timer? _cycleTimer;
  int _frameIndex = 0;
  bool _playing = true;
  bool _exportingPng = false;
  bool _exportingBundle = false;

  bool get _isWholeCaseShare =>
      widget.caseId != null &&
      widget.chartId == null &&
      widget.chartInput == null;

  @override
  void initState() {
    super.initState();
    _selectedTheme = QrVisualTheme.byId(
      widget.initialThemeId ?? _defaults.qrThemeId ?? _lastSelectedQrThemeId,
    );
    if (widget.initialBundle != null) {
      _bundle = widget.initialBundle;
      _syncCycleTimer();
    } else {
      _encodeNow();
    }
  }

  @override
  void dispose() {
    _cycleTimer?.cancel();
    super.dispose();
  }

  void _selectTheme(QrVisualTheme theme) {
    setState(() {
      _selectedTheme = theme;
      _lastSelectedQrThemeId = theme.id;
    });
  }

  void _encodeNow() {
    if (!ParabolaBridge.isAvailable) {
      setState(() => _error = 'PARABOLA native core unavailable.');
      return;
    }

    final res = _isWholeCaseShare
        ? ParabolaBridge().encodeCaseShareQrDetailed(
            caseId: widget.caseId!,
            includeNotes: _includeNotes,
            includeZr: _includeZr,
          )
        : ParabolaBridge().encodeChartShareQrDetailed(
            caseId: widget.caseId,
            chartId: widget.chartId,
            chart: widget.chartInput,
          );

    setState(() {
      _bundle = res.bundle;
      _error = res.error;
      _frameIndex = 0;
    });
    _syncCycleTimer();
  }

  void _syncCycleTimer() {
    _cycleTimer?.cancel();
    final frames = (_bundle?['frames'] as List?) ?? const [];
    if (frames.length <= 1 || !_playing) return;
    _cycleTimer = Timer.periodic(const Duration(milliseconds: 650), (_) {
      if (!mounted) return;
      final list = (_bundle?['frames'] as List?) ?? const [];
      if (list.length <= 1) return;
      setState(() => _frameIndex = (_frameIndex + 1) % list.length);
    });
  }

  void _togglePlay() {
    setState(() => _playing = !_playing);
    _syncCycleTimer();
  }

  Future<void> _copyCode() async {
    final text = (_bundle?['allUrisText'] as String?) ?? '';
    if (text.isEmpty) return;
    await Clipboard.setData(ClipboardData(text: text));
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(content: Text('PARABOLA share URI copied to clipboard')),
    );
  }

  Future<void> _shareLink() async {
    final text = (_bundle?['allUrisText'] as String?) ?? '';
    if (text.isEmpty) return;
    final title =
        (_bundle?['title'] as String?) ?? widget.fallbackTitle ?? 'PARABOLA Share';
    await ParabolaPlatformService.instance.shareText(
      '$title\n\n$text',
      subject: 'PARABOLA: $title',
    );
  }

  Future<void> _sharePng() async {
    final b = _bundle;
    if (b == null || _exportingPng) return;
    setState(() => _exportingPng = true);
    try {
      final path = await renderQrSharePngCard(
        b,
        frameIndex: _frameIndex,
        theme: _selectedTheme,
      );
      if (path != null) {
        final title = (b['title'] as String?) ?? 'PARABOLA QR';
        await ParabolaPlatformService.instance.shareFile(
          path,
          mimeType: 'image/png',
          title: 'Share $title QR (${_selectedTheme.name})',
          text: (b['primaryUri'] as String?) ?? '',
        );
      }
    } finally {
      if (mounted) setState(() => _exportingPng = false);
    }
  }

  Future<void> _shareNearby() async {
    if (_exportingBundle) return;
    setState(() => _exportingBundle = true);
    try {
      final rawTitle = (_bundle?['title'] as String?) ??
          widget.fallbackTitle ??
          'parabola_share';
      final safeTitle = rawTitle
          .replaceAll(RegExp(r'[^A-Za-z0-9._-]+'), '_')
          .replaceAll(RegExp(r'^_+|_+$'), '');
      final baseName = safeTitle.isEmpty ? 'parabola_share' : safeTitle;
      final outPath =
          '${Directory.systemTemp.path}${Platform.pathSeparator}${baseName}_${DateTime.now().millisecondsSinceEpoch}.parabola';

      String? bundlePath;
      String? title;
      if (ParabolaBridge.isAvailable &&
          (widget.caseId != null ||
              widget.chartId != null ||
              widget.chartInput != null)) {
        final exported = ParabolaBridge().exportShareBundleFileDetailed(
          caseId: widget.caseId,
          chartId: widget.chartId,
          chart: widget.chartInput,
          includeNotes: _includeNotes,
          includeZr: _includeZr,
          includePhotos: _includePhotos,
          outputPath: outPath,
        );
        bundlePath = exported.path;
        title = exported.title ?? rawTitle;
        if (bundlePath == null && mounted) {
          setState(() => _error = exported.error);
          return;
        }
      } else if (_bundle != null && (_bundle!['primaryUri'] as String?) != null) {
        final f = File(outPath);
        f.writeAsStringSync(_bundle!['primaryUri'] as String);
        bundlePath = f.path;
        title = rawTitle;
      }

      if (bundlePath != null) {
        await ParabolaPlatformService.instance.shareNearby(
          bundlePath,
          mimeType: 'application/vnd.parabola+json',
          title: 'Share ${title ?? rawTitle} (.parabola)',
          text: (_bundle?['primaryUri'] as String?) ?? '',
        );
      }
    } finally {
      if (mounted) setState(() => _exportingBundle = false);
    }
  }

  /// A single chart can be shared as a Chart Code; whole cases need QR.
  bool get _canShowCode =>
      !_isWholeCaseShare &&
      ((widget.caseId != null && widget.chartId != null) || widget.stickerContext?['jdUt'] is num);

  Widget _modeSwitch() => Center(
        child: SegmentedButton<bool>(
          key: const Key('share_mode_switch'),
          segments: const [
            ButtonSegment(value: true, label: Text('Chart Code')),
            ButtonSegment(value: false, label: Text('QR (with notes)')),
          ],
          selected: {_showCode},
          onSelectionChanged: (v) => setState(() => _showCode = v.first),
        ),
      );

  Widget _buildCodeMode(BuildContext context) {
    final title = (widget.stickerContext?['title'] as String?) ??
        (_bundle?['title'] as String?) ??
        widget.fallbackTitle ??
        'Chart';
    return SingleChildScrollView(
      key: const Key('chart_code_share_sheet'),
      padding: EdgeInsets.fromLTRB(20, 16, 20, 20 + MediaQuery.of(context).viewInsets.bottom),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(children: [
            Expanded(
              child: Semantics(
                header: true,
                child: Text('Share $title',
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(color: AppTheme.text, fontSize: 16, fontWeight: FontWeight.w800)),
              ),
            ),
            IconButton(
              tooltip: 'Close',
              icon: Icon(PIcons.close_rounded, color: AppTheme.textMuted),
              onPressed: () => Navigator.pop(context),
            ),
          ]),
          const SizedBox(height: 8),
          _modeSwitch(),
          const SizedBox(height: 14),
          ChartCodePanel(
            caseId: widget.caseId,
            chartId: widget.chartId,
            chartContext: widget.stickerContext,
            title: title,
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    if (_canShowCode && _showCode) return _buildCodeMode(context);
    final b = _bundle;
    final frames = (b?['frames'] as List?) ?? const [];
    final currentFrame = frames.isNotEmpty
        ? (frames[_frameIndex.clamp(0, frames.length - 1)] as Map)
            .cast<String, dynamic>()
        : null;
    final rows = ((currentFrame?['rows'] as List?) ?? const [])
        .map((e) => e.toString())
        .toList();
    final isMultipart = frames.length > 1;
    final omittedMedia = (b?['omittedMediaCount'] as num?)?.toInt() ?? 0;

    return SingleChildScrollView(
      padding: EdgeInsets.fromLTRB(
        20,
        16,
        20,
        20 + MediaQuery.of(context).viewInsets.bottom,
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Center(
            child: Container(
              width: 38,
              height: 4,
              decoration: BoxDecoration(
                color: AppTheme.border,
                borderRadius: BorderRadius.circular(2),
              ),
            ),
          ),
          const SizedBox(height: 14),
          Row(
            children: [
              Icon(PIcons.qr_code_2_rounded,
                  color: _selectedTheme.cardAccent, size: 22),
              const SizedBox(width: 10),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      (b?['title'] as String?) ??
                          widget.fallbackTitle ??
                          'SHARE VIA QR',
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        color: AppTheme.text,
                        fontSize: 16,
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                    if ((b?['subtitle'] as String?)?.isNotEmpty == true)
                      Text(
                        b!['subtitle'] as String,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                            color: AppTheme.textMuted, fontSize: 12),
                      ),
                  ],
                ),
              ),
              IconButton(
                tooltip: 'Close',
                icon: Icon(PIcons.close_rounded, color: AppTheme.textMuted),
                onPressed: () => Navigator.pop(context),
              ),
            ],
          ),
          if (_canShowCode) ...[const SizedBox(height: 8), _modeSwitch()],
          if (widget.caseId != null) ...[
            const SizedBox(height: 10),
            Semantics(
              hint: l10nOf(context).photoShareIncludeHint,
              child: FilterChip(
                key: const Key('share_include_photos'),
                label: Text(l10nOf(context).photoShareIncludeInFile),
                tooltip: l10nOf(context).photoShareIncludeHint,
                selected: _includePhotos,
                onSelected: (v) => setState(() => _includePhotos = v),
              ),
            ),
          ],
          if (_isWholeCaseShare) ...[
            const SizedBox(height: 10),
            Wrap(
              spacing: 8,
              runSpacing: 6,
              children: [
                FilterChip(
                  label: const Text('Include Notes'),
                  selected: _includeNotes,
                  onSelected: (v) {
                    setState(() => _includeNotes = v);
                    _encodeNow();
                  },
                ),
                FilterChip(
                  label: const Text('Include Saved ZR'),
                  selected: _includeZr,
                  onSelected: (v) {
                    setState(() => _includeZr = v);
                    _encodeNow();
                  },
                ),
              ],
            ),
          ],
          const SizedBox(height: 12),
          if (_error != null)
            Container(
              padding: const EdgeInsets.all(14),
              decoration: BoxDecoration(
                color: AppTheme.error.withValues(alpha: 0.12),
                borderRadius: BorderRadius.circular(12),
                border: Border.all(
                  color: AppTheme.error.withValues(alpha: 0.45),
                ),
              ),
              child: Text(
                _error!,
                style: TextStyle(color: AppTheme.error, fontSize: 13),
              ),
            )
          else if (rows.isNotEmpty) ...[
            SizedBox(
              height: 38,
              child: SingleChildScrollView(
                key: const Key('qr_theme_strip'),
                scrollDirection: Axis.horizontal,
                child: Row(
                  children: [
                    for (var idx = 0; idx < QrVisualTheme.all.length; idx++) ...[
                      if (idx > 0) const SizedBox(width: 8),
                      Builder(
                        builder: (context) {
                          final t = QrVisualTheme.all[idx];
                          final selected = t.id == _selectedTheme.id;
                          return InkWell(
                            borderRadius: BorderRadius.circular(20),
                            onTap: () => _selectTheme(t),
                            child: AnimatedContainer(
                              duration: AppMotion.fast,
                              padding: const EdgeInsets.symmetric(
                                  horizontal: 11, vertical: 6),
                              decoration: BoxDecoration(
                                color: selected
                                    ? t.cardAccent.withValues(alpha: 0.16)
                                    : AppTheme.surfaceHighlight,
                                borderRadius: BorderRadius.circular(20),
                                border: Border.all(
                                  color: selected
                                      ? t.cardAccent
                                      : AppTheme.border,
                                  width: selected ? 1.5 : 1.0,
                                ),
                              ),
                              child: Row(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  Container(
                                    width: 14,
                                    height: 14,
                                    decoration: BoxDecoration(
                                      shape: BoxShape.circle,
                                      gradient: LinearGradient(
                                        colors: [t.cardBgStart, t.cardAccent],
                                      ),
                                      border: Border.all(
                                        color: t.cardAccent,
                                        width: 1.2,
                                      ),
                                    ),
                                  ),
                                  const SizedBox(width: 6),
                                  Text(
                                    '${t.glyph} ${t.name}',
                                    style: TextStyle(
                                      color: selected
                                          ? t.cardAccent
                                          : AppTheme.text,
                                      fontSize: 11.5,
                                      fontWeight: selected
                                          ? FontWeight.w800
                                          : FontWeight.w600,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          );
                        },
                      ),
                    ],
                  ],
                ),
              ),
            ),
            const SizedBox(height: 6),
            Text(
              _selectedTheme.tagline,
              textAlign: TextAlign.center,
              style: TextStyle(
                color: _selectedTheme.cardAccent.withValues(alpha: 0.85),
                fontSize: 11,
                fontWeight: FontWeight.w600,
              ),
            ),
            const SizedBox(height: 10),
            ParabolaThemedQrCard(
              rows: rows,
              theme: _selectedTheme,
            ),
            const SizedBox(height: 12),
            if (isMultipart)
              Container(
                padding:
                    const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                decoration: BoxDecoration(
                  color: AppTheme.surfaceHighlight,
                  borderRadius: BorderRadius.circular(12),
                  border: Border.all(color: AppTheme.border),
                ),
                child: Wrap(
                  alignment: WrapAlignment.spaceBetween,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  spacing: 8,
                  runSpacing: 6,
                  children: [
                    Text(
                      'Animated Multipart QR • Frame ${_frameIndex + 1} / ${frames.length}',
                      style: TextStyle(
                        color: AppTheme.secondary,
                        fontSize: 12,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        IconButton(
                          visualDensity: AppDensity.compact,
                          tooltip: 'Previous Frame',
                          icon: Icon(PIcons.chevron_left_rounded,
                              color: AppTheme.text),
                          onPressed: () {
                            setState(() {
                              _playing = false;
                              _frameIndex = (_frameIndex - 1 + frames.length) %
                                  frames.length;
                            });
                            _syncCycleTimer();
                          },
                        ),
                        IconButton(
                          visualDensity: AppDensity.compact,
                          tooltip:
                              _playing ? 'Pause Animation' : 'Play Animation',
                          icon: Icon(
                            _playing
                                ? PIcons.pause_circle_outline_rounded
                                : PIcons.play_circle_outline_rounded,
                            color: AppTheme.secondary,
                          ),
                          onPressed: _togglePlay,
                        ),
                        IconButton(
                          visualDensity: AppDensity.compact,
                          tooltip: 'Next Frame',
                          icon: Icon(PIcons.chevron_right_rounded,
                              color: AppTheme.text),
                          onPressed: () {
                            setState(() {
                              _playing = false;
                              _frameIndex = (_frameIndex + 1) % frames.length;
                            });
                            _syncCycleTimer();
                          },
                        ),
                      ],
                    ),
                  ],
                ),
              ),
            const SizedBox(height: 10),
            Wrap(
              spacing: 8,
              runSpacing: 6,
              alignment: WrapAlignment.center,
              children: [
                _metaChip(
                  ((b?['kind'] as String?) ?? 'chart').toUpperCase(),
                  AppTheme.primary,
                ),
                _metaChip(
                  'BLAKE3 ${(b?['hash8'] as String?) ?? ''}',
                  AppTheme.success,
                ),
                _metaChip(
                  '${b?['compressedBytes'] ?? 0} B compressed',
                  AppTheme.secondary,
                ),
              ],
            ),
            if (omittedMedia > 0) ...[
              const SizedBox(height: 10),
              Container(
                padding:
                    const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                decoration: BoxDecoration(
                  color: AppTheme.warning.withValues(alpha: 0.12),
                  borderRadius: BorderRadius.circular(10),
                  border: Border.all(
                    color: AppTheme.warning.withValues(alpha: 0.4),
                  ),
                ),
                child: Text(
                  '$omittedMedia attached media file(s) are omitted from the compact QR payload. Share files directly from the Media tab.',
                  style: TextStyle(color: AppTheme.warning, fontSize: 11),
                ),
              ),
            ],
            const SizedBox(height: 14),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              alignment: WrapAlignment.center,
              children: [
                ElevatedButton.icon(
                  onPressed: _exportingPng ? null : _sharePng,
                  icon: const Icon(PIcons.image_outlined, size: 17),
                  label: Text(
                    _exportingPng
                        ? 'Rendering...'
                        : (isMultipart ? 'Save Frame PNG' : 'Share QR Image'),
                  ),
                ),
                OutlinedButton.icon(
                  key: const Key('nearby_share_bundle_btn'),
                  onPressed: _exportingBundle ? null : _shareNearby,
                  icon: const Icon(PIcons.near_me_rounded, size: 17),
                  label: Text(
                    _exportingBundle
                        ? 'Bundling...'
                        : ParabolaPlatformService.instance.nearbyShareLabel,
                  ),
                  style: OutlinedButton.styleFrom(
                    foregroundColor: AppTheme.gold,
                    side: BorderSide(
                      color: AppTheme.gold.withValues(alpha: 0.55),
                    ),
                  ),
                ),
                OutlinedButton.icon(
                  onPressed: _shareLink,
                  icon: const Icon(PIcons.share_rounded, size: 16),
                  label: const Text('Share Link'),
                  style: OutlinedButton.styleFrom(
                    foregroundColor: AppTheme.secondary,
                    side: BorderSide(
                      color: AppTheme.secondary.withValues(alpha: 0.5),
                    ),
                  ),
                ),
                OutlinedButton.icon(
                  onPressed: _copyCode,
                  icon: const Icon(PIcons.copy_rounded, size: 16),
                  label: const Text('Copy Code'),
                  style: OutlinedButton.styleFrom(
                    foregroundColor: AppTheme.text,
                    side: BorderSide(color: AppTheme.border),
                  ),
                ),
                if (ParabolaFeatureGates.messagingStickersEnabled)
                  OutlinedButton.icon(
                    key: const Key('open_sticker_studio_btn'),
                    onPressed: () {
                      final resolved = resolveStickerChartContext(
                        caseId: widget.caseId,
                        chartId: widget.chartId,
                        chartInput: widget.chartInput,
                        stickerContext: widget.stickerContext,
                        fallbackBundle: _bundle,
                        fallbackTitle: widget.fallbackTitle,
                      );
                      showAstroStickerSheet(
                        context,
                        jdUt: resolved.jdUt,
                        hasLocation: resolved.hasLocation,
                        lat: resolved.lat,
                        lon: resolved.lon,
                        hsys: resolved.hsys,
                        title: resolved.title,
                        siderealAyanamsa: resolved.siderealAyanamsa,
                        siderealConfig: resolved.siderealConfig,
                      );
                    },
                    icon: const Icon(PIcons.auto_awesome_rounded, size: 16),
                    label: const Text('Stickers & Messages'),
                    style: OutlinedButton.styleFrom(
                      foregroundColor: AppTheme.gold,
                      side: BorderSide(
                        color: AppTheme.gold.withValues(alpha: 0.55),
                      ),
                    ),
                  ),
              ],
            ),
          ],
        ],
      ),
    );
  }

  Widget _metaChip(String text, Color color) => Container(
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
        decoration: BoxDecoration(
          color: color.withValues(alpha: 0.14),
          borderRadius: BorderRadius.circular(8),
          border: Border.all(color: color.withValues(alpha: 0.35)),
        ),
        child: Text(
          text,
          style: TextStyle(
            color: color,
            fontSize: 10,
            fontWeight: FontWeight.w800,
          ),
        ),
      );
}
