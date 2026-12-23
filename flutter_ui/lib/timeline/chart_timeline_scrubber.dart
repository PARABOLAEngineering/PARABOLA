import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/semantics.dart';

import '../ffi_bridge.dart';
import '../screens/chart_wheel_painter.dart';
import '../theme.dart';
import '../widgets/astro_info_tooltip.dart';
import '../widgets/knowledgebase_sheet.dart';
import 'timeline_controller.dart';
import 'timeline_models.dart';
import '../icons/parabola_icons.dart';
import '../design_tokens.dart';
import '../widgets/button_ink_well.dart';

Color _timelineCategoryColor(
  String category, {
  String? lensId,
  Color? primary,
  Color? secondary,
  Color? gold,
  Color? warning,
  Color? success,
  Color? fallback,
}) {
  if (lensId == 'zr_fortune') return const Color(0xFF2DD4BF);
  switch (category) {
    case 'ingress':
      return primary ?? AppTheme.primary;
    case 'station':
      return warning ?? AppTheme.warning;
    case 'lunation':
      return gold ?? AppTheme.gold;
    case 'conjunction':
    case 'aspect':
      return secondary ?? AppTheme.secondary;
    case 'return':
      return success ?? AppTheme.success;
    case 'zr':
      return const Color(0xFFB57BFF);
    case 'progression':
      return const Color(0xFFF472B6);
    case 'solar_arc':
      return const Color(0xFFFBBF24);
    case 'profection':
      return const Color(0xFFF59E0B);
    default:
      return fallback ?? AppTheme.text;
  }
}

/// Reusable YouTube-style chart timeline scrubber bar.
///
/// Decoupled from any single screen so future automated workflows (transits,
/// returns, pattern playback, case life-span timelines) can drop it beneath any
/// chart widget bound to a [TimelineController].
class ChartTimelineScrubberBar extends StatelessWidget {
  final TimelineController controller;
  final bool compact;
  final VoidCallback? onChapterActivated;
  final bool? showTransitJumpButtons;

  const ChartTimelineScrubberBar({
    super.key,
    required this.controller,
    this.compact = false,
    this.onChapterActivated,
    this.showTransitJumpButtons,
  });

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: Listenable.merge([controller, AppThemeController.instance]),
      builder: (context, _) {
        final manifest = controller.manifest;
        final frame = controller.currentFrame;
        final showButtons =
            showTransitJumpButtons ?? controller.isPersonalTransitContext;
        final enabledLensIds = AppThemeController.instance.timelineActivityLenses;
        final availableTracks = showButtons
            ? controller.availableActivityTracks
            : const <TimelineActivityTrackModel>[];
        final activeTracks = availableTracks.isEmpty
            ? const <TimelineActivityTrackModel>[]
            : controller.activeActivityTracks(enabledLensIds);
        final transitButtons = showButtons
            ? controller.importantChaptersForLenses(enabledLensIds)
            : const <TimelineChapterModel>[];
        final activeChapter = showButtons
            ? controller.activeChapterForProgressAndLenses(
                controller.progress,
                enabledLensIds,
              )
            : controller.activeChapterForProgress(controller.progress);
        final previewProgress = controller.hoverProgress ??
            (controller.isScrubbing ? controller.progress : null);
        final currentParts =
            controller.momentPartsAt(controller.currentJd, context: context);
        final rawNowP = (nowUtcJd() - controller.spec.jdStartUt) /
            math.max(1.0, controller.spec.spanDays);
        final nowProgress =
            (rawNowP > 0.01 && rawNowP < 0.99) ? rawNowP : null;

        final leadCross = (frame != null && frame.crossAspects.isNotEmpty)
            ? frame.crossAspects.first
            : null;
        final leadAsp = (frame != null && frame.aspects.isNotEmpty)
            ? frame.aspects.first
            : null;
        final activeHeaderLabel = activeChapter != null
            ? '${activeChapter.glyph} ${activeChapter.title}'
            : leadCross != null
                ? '${bodyGlyph(leadCross['bodyA'] as String? ?? '')} ${kAspectGlyphs[leadCross['aspectName']] ?? leadCross['aspectName']} ${bodyGlyph(leadCross['bodyB'] as String? ?? '')}'
                : (frame?.activityLabel?.isNotEmpty == true
                    ? frame!.activityLabel!
                    : (leadAsp != null
                        ? '${bodyGlyph(leadAsp['bodyA'] as String? ?? '')} ${kAspectGlyphs[leadAsp['aspectName']] ?? leadAsp['aspectName']} ${bodyGlyph(leadAsp['bodyB'] as String? ?? '')}'
                        : null));
        // The same, in words, for screen readers (the label above is glyphs).
        String? asWords(Map? a) => a == null
            ? null
            : '${a['bodyA'] ?? ''} ${(a['aspectName'] as String? ?? '').toLowerCase()} ${a['bodyB'] ?? ''}'.trim();
        final activeHeaderSpoken = activeChapter?.title ??
            asWords(leadCross) ??
            (frame?.activityLabel?.isNotEmpty == true ? frame!.activityLabel! : asWords(leadAsp));
        final activeHeaderColor = activeChapter != null
            ? _categoryColor(activeChapter.category, lensId: activeChapter.lensId)
            : AppTheme.secondary;

        return Semantics(
          key: const Key('chart_timeline_scrubber_bar'),
          container: true,
          label:
              'Orbital timeline scrubber at ${currentParts.full}, ${(controller.progress * 100).round()} percent across ${manifest?.spanHumanLabel ?? "time span"}',
          child: Container(
            padding: EdgeInsets.fromLTRB(
              compact ? 10 : 14,
              compact ? 4 : 8,
              compact ? 10 : 14,
              compact ? 4 : 10,
            ),
            decoration: BoxDecoration(
              color: AppTheme.surface,
              border: Border(
                top: BorderSide(color: AppTheme.border),
              ),
              boxShadow: [
                BoxShadow(
                  color: Colors.black.withValues(alpha: 0.14),
                  blurRadius: 12,
                  offset: const Offset(0, -3),
                ),
              ],
            ),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                // Top readout & interactive active-transit / chapter KB tooltip pill
                Row(
                  children: [
                    Flexible(
                      child: Semantics(
                        key: const Key('timeline_year_readout'),
                        label:
                            '${currentParts.yearLabel}, ${currentParts.dateLabel}, ${currentParts.timeLabel}',
                        excludeSemantics: true,
                        child: Row(
                          crossAxisAlignment: CrossAxisAlignment.center,
                          children: [
                            // The year is what you are looking for when you
                            // scrub a 30,000-year span; it gets the loud type.
                            Flexible(
                              child: Text(
                                currentParts.yearLabel,
                                key: const Key('timeline_year_value'),
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                softWrap: false,
                                style: TextStyle(
                                  color: AppTheme.text,
                                  fontSize: compact ? 17 : 21,
                                  fontWeight: FontWeight.w800,
                                  letterSpacing: -0.4,
                                  height: 1,
                                  fontFeatures: const [
                                    FontFeature.tabularFigures(),
                                  ],
                                ),
                              ),
                            ),
                            const SizedBox(width: 8),
                            Flexible(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  Text(
                                    currentParts.dateLabel,
                                    key: const Key('timeline_date_value'),
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: TextStyle(
                                      color: AppTheme.text,
                                      fontSize: compact ? 11 : 12,
                                      fontWeight: FontWeight.w700,
                                      height: 1.2,
                                    ),
                                  ),
                                  Text(
                                    currentParts.timeLabel,
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: TextStyle(
                                      color: AppTheme.textMuted,
                                      fontSize: 10,
                                      fontWeight: FontWeight.w600,
                                      height: 1.2,
                                      fontFeatures: const [
                                        FontFeature.tabularFigures(),
                                      ],
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                    if (activeHeaderLabel != null) ...[
                      const SizedBox(width: 8),
                      Flexible(
                        child: TouchTarget(child: Semantics(
                          button: true,
                          label: 'Explain ${activeHeaderSpoken ?? activeHeaderLabel}',
                          excludeSemantics: true,
                          child: ButtonInkWell(
                          key: const Key('timeline_active_transit_tooltip_btn'),
                          borderRadius: BorderRadius.circular(10),
                          onTap: () {
                            final lensId = activeChapter?.lensId;
                            final cat = activeChapter?.category;
                            if (lensId == 'zr_spirit' ||
                                lensId == 'zr_fortune' ||
                                cat == 'zr') {
                              showKnowledgebaseArticleSheet(
                                context,
                                slug: 'kb://traditions/zodiacal-releasing',
                              );
                              return;
                            }
                            if (lensId == 'profections' || cat == 'profection') {
                              final ageMatch = RegExp(
                                r'\bAge\s+(\d{1,3})\b',
                                caseSensitive: false,
                              ).firstMatch(activeChapter?.title ?? '');
                              final age = ageMatch != null
                                  ? int.tryParse(ageMatch.group(1)!)
                                  : null;
                              final slug = (age != null &&
                                      age >= 0 &&
                                      age <= kMaxYearOfLifeAge)
                                  ? 'kb://years/age-$age'
                                  : 'kb://traditions/annual-profections';
                              showKnowledgebaseArticleSheet(
                                context,
                                slug: slug,
                              );
                              return;
                            }
                            final src = leadCross ?? leadAsp;
                            showTransitTooltipDialog(
                              context,
                              title: activeHeaderLabel,
                              subtitle: activeChapter != null
                                  ? '${activeChapter.title} (${activeChapter.displayUtc})'
                                  : frame?.activityLabel,
                              bodyA: src?['bodyA'] as String?,
                              bodyB: src?['bodyB'] as String?,
                              aspectName: src?['aspectName'] as String?,
                              headline: activeChapter?.title ??
                                  frame?.activityLabel ??
                                  activeHeaderLabel,
                              category: activeChapter?.category,
                              orbDeg: (src?['orbDeg'] as num?)?.toDouble(),
                              isApplying: src?['isApplying'] as bool?,
                              dateDisplay: currentParts.full,
                              accentColor: activeHeaderColor,
                            );
                          },
                          child: Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 8,
                              vertical: 2.5,
                            ),
                            decoration: BoxDecoration(
                              color: activeHeaderColor.withValues(alpha: 0.16),
                              borderRadius: BorderRadius.circular(10),
                              border: Border.all(
                                color:
                                    activeHeaderColor.withValues(alpha: 0.5),
                              ),
                            ),
                            child: Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                Icon(
                                  PIcons.menu_book_rounded,
                                  size: 11,
                                  color: activeHeaderColor,
                                ),
                                const SizedBox(width: 4),
                                Flexible(
                                  child: Text(
                                    activeHeaderLabel,
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: TextStyle(
                                      color: activeHeaderColor,
                                      fontSize: 10.5,
                                      fontWeight: FontWeight.w700,
                                      fontFamily: 'AstroSymbols',
                                      decoration: TextDecoration.underline,
                                      decorationColor: activeHeaderColor
                                          .withValues(alpha: 0.6),
                                    ),
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ))),
                      ),
                    ],
                    const Spacer(),
                    // Flexible so large text cannot squeeze the chips beside it to nothing.
                    if (manifest != null)
                      Flexible(
                        child: Text(
                          manifest.spanHumanLabel,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            color: AppTheme.textMuted,
                            fontSize: 11,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                      ),
                    if (controller.isLoadingManifest) ...[
                      const SizedBox(width: 6),
                      SizedBox(
                        width: 11,
                        height: 11,
                        child: CircularProgressIndicator.adaptive(
                          strokeWidth: 1.8,
                          valueColor: AlwaysStoppedAnimation<Color>(AppTheme.primary),
                        ),
                      ),
                    ],
                  ],
                ),
                const SizedBox(height: 2),
                // Tactile drag/tap/hover track with floating oversized transit tooltip card
                LayoutBuilder(
                  builder: (context, constraints) => Stack(
                    clipBehavior: Clip.none,
                    children: [
                      _buildTrack(
                        context,
                        manifest,
                        nowProgress,
                        transitButtons,
                        activeTracks: activeTracks,
                        showMundaneWave: availableTracks.isEmpty,
                      ),
                      if (previewProgress != null)
                        _buildPreviewPill(
                          context,
                          constraints.maxWidth,
                          previewProgress,
                          frame,
                          enabledLensIds: enabledLensIds,
                          showPersonalReadouts: showButtons,
                        ),
                    ],
                  ),
                ),
                // Boundary timestamps
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    Flexible(
                      child: Text(
                        manifest?.startDisplayUtc ??
                            deepTimeJdToDisplayUtc(controller.spec.jdStartUt),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          color: AppTheme.textMuted,
                          fontSize: 10,
                          fontFeatures: const [FontFeature.tabularFigures()],
                        ),
                      ),
                    ),
                    const SizedBox(width: 8),
                    if (frame != null)
                      Flexible(
                        flex: 2,
                        child: Text(
                          '${frame.moonPhaseName} • ${frame.zodiacMode}',
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            color: AppTheme.textMuted,
                            fontSize: 10,
                          ),
                        ),
                      ),
                    const SizedBox(width: 8),
                    Flexible(
                      child: Text(
                        manifest?.endDisplayUtc ??
                            deepTimeJdToDisplayUtc(controller.spec.jdEndUt),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        textAlign: TextAlign.right,
                        style: TextStyle(
                          color: AppTheme.textMuted,
                          fontSize: 10,
                          fontFeatures: const [FontFeature.tabularFigures()],
                        ),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 2),
                // Transport & personal transit bar
                _buildTransportRow(
                  context,
                  transitButtons,
                  activeChapter,
                  enabledLensIds,
                  activeTracks,
                ),
                if (showButtons && availableTracks.isNotEmpty) ...[
                  SizedBox(height: compact ? 2 : 4),
                  _buildActivityLensBar(
                    context,
                    availableTracks,
                    enabledLensIds,
                  ),
                ],
                if (transitButtons.isNotEmpty) ...[
                  SizedBox(height: compact ? 2 : 4),
                  SizedBox(
                    height: compact ? 24 : 28,
                    child: ListView.separated(
                      scrollDirection: Axis.horizontal,
                      itemCount: transitButtons.length,
                      separatorBuilder: (_, _) => const SizedBox(width: 6),
                      itemBuilder: (context, i) {
                        final ch = transitButtons[i];
                        final selected = activeChapter?.id == ch.id;
                        final accent = _categoryColor(
                          ch.category,
                          lensId: ch.lensId,
                        );
                        return Semantics(
                          button: true,
                          selected: selected,
                          label: 'Chapter ${ch.title} at ${ch.displayUtc}',
                          excludeSemantics: true,
                          child: TouchTarget(child: ButtonInkWell(
                            key: Key('timeline_chapter_chip_$i'),
                            onTap: () {
                              controller.jumpToChapter(ch);
                              onChapterActivated?.call();
                            },
                            borderRadius: BorderRadius.circular(14),
                            child: Container(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 9,
                                vertical: 4,
                              ),
                              decoration: BoxDecoration(
                                color: selected
                                    ? accent.withValues(alpha: 0.22)
                                    : AppTheme.surfaceHighlight,
                                borderRadius: BorderRadius.circular(14),
                                border: Border.all(
                                  color: selected
                                      ? accent
                                      : AppTheme.border,
                                ),
                              ),
                              child: Row(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  Text(
                                    ch.glyph,
                                    style: TextStyle(
                                      color: accent,
                                      fontSize: 11,
                                    ),
                                  ),
                                  const SizedBox(width: 4),
                                  Text(
                                    ch.title,
                                    style: TextStyle(
                                      color:
                                          selected ? AppTheme.text : AppTheme.textMuted,
                                      fontSize: 11,
                                      fontWeight: selected
                                          ? FontWeight.w700
                                          : FontWeight.w500,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          )),
                        );
                      },
                    ),
                  ),
                ],
              ],
            ),
          ),
        );
      },
    );
  }

  Widget _buildPreviewPill(
    BuildContext context,
    double maxWidth,
    double previewProgress,
    TimelineFrameModel? frame, {
    required List<String> enabledLensIds,
    required bool showPersonalReadouts,
  }) {
    final pillWidth = math.min(maxWidth, 340.0);
    final desiredLeft =
        (previewProgress.clamp(0.0, 1.0) * maxWidth) - (pillWidth / 2);
    final double clampedLeft =
        desiredLeft.clamp(0.0, math.max(0.0, maxWidth - pillWidth)).toDouble();

    final previewParts = controller.previewMomentPartsAtProgress(
      previewProgress,
      context: context,
    );
    final kf = controller.keyframeForProgress(previewProgress);
    final nearby = showPersonalReadouts
        ? controller.activeChapterForProgressAndLenses(
            previewProgress,
            enabledLensIds,
          )
        : controller.activeChapterForProgress(previewProgress);
    final lensReadouts = showPersonalReadouts
        ? controller.activeLensReadoutsAtProgress(
            previewProgress,
            enabledLensIds,
          )
        : const <({
            TimelineActivityTrackModel track,
            String label,
            double score,
          })>[];

    final activeAspects = (frame != null && frame.crossAspects.isNotEmpty)
        ? frame.crossAspects
        : (frame?.aspects ?? const <Map<String, dynamic>>[]);
    final sortedAspects = List<Map<String, dynamic>>.from(activeAspects)
      ..sort(
        (a, b) => ((a['orbDeg'] as num?)?.toDouble() ?? 99.0)
            .compareTo((b['orbDeg'] as num?)?.toDouble() ?? 99.0),
      );
    final topAspects = sortedAspects.take(2).toList();

    final highlightLabel = (kf?.activityLabel != null &&
            kf!.activityLabel!.isNotEmpty)
        ? kf.activityLabel!
        : (nearby?.title ??
            ((kf != null && kf.sunSign.isNotEmpty)
                ? '☉ ${kf.sunSign}${kf.moonSign.isNotEmpty ? " • ☽ ${kf.moonSign}" : ""}'
                : null));

    return Positioned(
      left: clampedLeft,
      bottom: compact ? 44.0 : 62.0,
      width: pillWidth,
      child: IgnorePointer(
        child: Container(
          key: const Key('timeline_scrub_preview_pill'),
          padding: const EdgeInsets.symmetric(horizontal: 13, vertical: 10),
          decoration: BoxDecoration(
            color: AppTheme.background.withValues(alpha: 0.97),
            borderRadius: BorderRadius.circular(14),
            border: Border.all(
              color: AppTheme.secondary.withValues(alpha: 0.65),
              width: 1.2,
            ),
            boxShadow: [
              BoxShadow(
                color: Colors.black.withValues(alpha: 0.36),
                blurRadius: 14,
                offset: const Offset(0, 4),
              ),
            ],
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                crossAxisAlignment: CrossAxisAlignment.baseline,
                textBaseline: TextBaseline.alphabetic,
                children: [
                  Flexible(
                    child: Text(
                      previewParts.yearLabel,
                      key: const Key('timeline_preview_year'),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      softWrap: false,
                      style: TextStyle(
                        color: AppTheme.text,
                        fontSize: 18,
                        fontWeight: FontWeight.w800,
                        letterSpacing: -0.3,
                        height: 1,
                        fontFeatures: const [FontFeature.tabularFigures()],
                      ),
                    ),
                  ),
                  const SizedBox(width: 7),
                  Expanded(
                    child: Text(
                      '${previewParts.dateLabel} · ${previewParts.timeLabel}',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        color: AppTheme.textMuted,
                        fontSize: 11,
                        fontWeight: FontWeight.w600,
                        fontFeatures: const [FontFeature.tabularFigures()],
                      ),
                    ),
                  ),
                  if (highlightLabel != null) ...[
                    const SizedBox(width: 8),
                    Flexible(
                      child: Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 7,
                          vertical: 2,
                        ),
                        decoration: BoxDecoration(
                          color: AppTheme.secondary.withValues(alpha: 0.16),
                          borderRadius: BorderRadius.circular(8),
                        ),
                        child: Text(
                          highlightLabel,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            color: AppTheme.secondary,
                            fontSize: 10.5,
                            fontWeight: FontWeight.w700,
                            fontFamily: 'AstroSymbols',
                          ),
                        ),
                      ),
                    ),
                  ],
                ],
              ),
              if (topAspects.isNotEmpty) ...[
                const SizedBox(height: 5),
                for (final asp in topAspects)
                  Padding(
                    padding: const EdgeInsets.only(bottom: 2),
                    child: Text(
                      '${bodyGlyph(asp['bodyA'] as String? ?? '')} ${asp['bodyA']} ${kAspectGlyphs[asp['aspectName']] ?? asp['aspectName']} ${bodyGlyph(asp['bodyB'] as String? ?? '')} ${asp['bodyB']} • ${((asp['orbDeg'] as num?)?.toDouble() ?? 0.0).toStringAsFixed(2)}° ${asp['isApplying'] == true ? "Applying" : "Separating"}',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        color: AppTheme.text,
                        fontSize: 11.5,
                        fontWeight: FontWeight.w600,
                        fontFamily: 'AstroSymbols',
                      ),
                    ),
                  ),
              ],
              if (lensReadouts.isNotEmpty) ...[
                const SizedBox(height: 5),
                for (final r in lensReadouts.take(4))
                  Padding(
                    padding: const EdgeInsets.only(bottom: 2),
                    child: Row(
                      children: [
                        Container(
                          width: 6,
                          height: 6,
                          decoration: BoxDecoration(
                            color: r.track.color,
                            shape: BoxShape.circle,
                          ),
                        ),
                        const SizedBox(width: 6),
                        Expanded(
                          child: Text(
                            '${r.track.shortLabel} • ${r.label}',
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              color: AppTheme.text,
                              fontSize: 11,
                              fontWeight: FontWeight.w600,
                              fontFamily: 'AstroSymbols',
                            ),
                          ),
                        ),
                        if (r.score > 0.05) ...[
                          const SizedBox(width: 6),
                          Text(
                            '${(r.score * 100).round()}%',
                            style: TextStyle(
                              color: r.score >= 0.65
                                  ? r.track.color
                                  : AppTheme.textMuted,
                              fontSize: 10.5,
                              fontWeight: FontWeight.w700,
                              fontFeatures: const [
                                FontFeature.tabularFigures(),
                              ],
                            ),
                          ),
                        ],
                      ],
                    ),
                  ),
                if (lensReadouts.length > 4)
                  Text(
                    '+${lensReadouts.length - 4} more active lenses',
                    style: TextStyle(
                      color: AppTheme.textMuted,
                      fontSize: 10,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
              ],
              const SizedBox(height: 4),
              Row(
                children: [
                  Icon(
                    PIcons.menu_book_rounded,
                    size: 11.5,
                    color: AppTheme.secondary,
                  ),
                  const SizedBox(width: 5),
                  Expanded(
                    child: Text(
                      'NASA Knowledgebase transit details available',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        color: AppTheme.secondary,
                        fontSize: 10.5,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildTrack(
    BuildContext context,
    TimelineManifestModel? manifest,
    double? nowProgress,
    List<TimelineChapterModel> markerButtons, {
    required List<TimelineActivityTrackModel> activeTracks,
    required bool showMundaneWave,
  }) {
    return LayoutBuilder(
      builder: (context, constraints) {
        final trackWidth = math.max(1.0, constraints.maxWidth);
        double dxToProgress(double dx) => (dx / trackWidth).clamp(0.0, 1.0);

        return Semantics(
          slider: true,
          label: 'Orbital timeline position scrubber',
          value:
              '${(controller.progress * 100).round()} percent, ${controller.displayAt(controller.currentJd)}',
          increasedValue:
              '${((controller.progress + 0.02).clamp(0.0, 1.0) * 100).round()} percent',
          decreasedValue:
              '${((controller.progress - 0.02).clamp(0.0, 1.0) * 100).round()} percent',
          onIncrease: () => controller.stepByFraction(0.02),
          onDecrease: () => controller.stepByFraction(-0.02),
          child: MouseRegion(
            cursor: SystemMouseCursors.click,
            onHover: (e) => controller.setHoverProgress(dxToProgress(e.localPosition.dx)),
            onExit: (_) => controller.setHoverProgress(null),
            child: GestureDetector(
              key: const Key('timeline_scrubber_track'),
              behavior: HitTestBehavior.opaque,
              onTapDown: (d) {
                controller.beginScrub();
                controller.scrubToProgress(dxToProgress(d.localPosition.dx));
              },
              onTapUp: (_) => controller.endScrub(),
              onHorizontalDragStart: (d) {
                controller.beginScrub();
                controller.scrubToProgress(dxToProgress(d.localPosition.dx));
              },
              onHorizontalDragUpdate: (d) {
                controller.scrubToProgress(dxToProgress(d.localPosition.dx));
              },
              onHorizontalDragEnd: (_) => controller.endScrub(),
              onHorizontalDragCancel: () => controller.endScrub(),
              child: SizedBox(
                height: compact ? math.max(40.0, AppDensity.minTap(context)) : 58,
                width: trackWidth,
                child: CustomPaint(
                  painter: _YoutubeTimelineTrackPainter(
                    progress: controller.progress,
                    hoverProgress: controller.hoverProgress,
                    nowProgress: nowProgress,
                    isScrubbing: controller.isScrubbing,
                    keyframes: manifest?.keyframes ?? const [],
                    chapters: markerButtons,
                    activeTracks: activeTracks,
                    showMundaneWave: showMundaneWave,
                    primaryColor: AppTheme.primary,
                    secondaryColor: AppTheme.secondary,
                    goldColor: AppTheme.gold,
                    warningColor: AppTheme.warning,
                    successColor: AppTheme.success,
                    trackBgColor: AppTheme.surfaceHighlight,
                    borderColor: AppTheme.border,
                    textColor: AppTheme.text,
                  ),
                ),
              ),
            ),
          ),
        );
      },
    );
  }

  Widget _buildTransportRow(
    BuildContext context,
    List<TimelineChapterModel> transitButtons,
    TimelineChapterModel? activeChapter,
    List<String> enabledLensIds,
    List<TimelineActivityTrackModel> activeTracks,
  ) {
    final controls = Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        _CompactIconBtn(
          key: const Key('timeline_prev_chapter_btn'),
          icon: PIcons.skip_previous_rounded,
          tooltip: transitButtons.isNotEmpty
              ? 'Previous key transit'
              : 'Step back',
          onPressed: () => controller.jumpToPreviousChapter(
            enabledLenses: enabledLensIds,
          ),
        ),
        const SizedBox(width: 4),
        SizedBox(
          height: 30,
          child: FilledButton.icon(
            key: const Key('timeline_play_pause_btn'),
            onPressed: controller.togglePlayPause,
            style: FilledButton.styleFrom(
              backgroundColor: AppTheme.primary,
              foregroundColor: AppTheme.background,
              padding: const EdgeInsets.symmetric(horizontal: 10),
              visualDensity: AppDensity.compact,
              minimumSize: const Size(0, 30),
            ),
            icon: Icon(
              controller.isPlaying
                  ? PIcons.pause_rounded
                  : PIcons.play_arrow_rounded,
              size: 16,
            ),
            label: Text(
              controller.isPlaying ? 'PAUSE' : 'PLAY',
              style: const TextStyle(
                fontSize: 10,
                fontWeight: FontWeight.w800,
                letterSpacing: 0.6,
              ),
            ),
          ),
        ),
        const SizedBox(width: 4),
        _CompactIconBtn(
          key: const Key('timeline_next_chapter_btn'),
          icon: PIcons.skip_next_rounded,
          tooltip: transitButtons.isNotEmpty
              ? 'Next key transit'
              : 'Step forward',
          onPressed: () => controller.jumpToNextChapter(
            enabledLenses: enabledLensIds,
          ),
        ),
        const SizedBox(width: 6),
        ButtonInkWell(
          key: const Key('timeline_speed_chip'),
          onTap: controller.cyclePlaybackSpeed,
          borderRadius: BorderRadius.circular(12),
          child: Container(
            padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 5),
            decoration: BoxDecoration(
              color: AppTheme.surfaceHighlight,
              borderRadius: BorderRadius.circular(12),
              border: Border.all(color: AppTheme.border),
            ),
            child: Text(
              '${controller.playbackSpeed.toStringAsFixed(controller.playbackSpeed >= 1 ? 0 : 1)}x',
              style: TextStyle(
                color: AppTheme.text,
                fontSize: 11,
                fontWeight: FontWeight.w700,
              ),
            ),
          ),
        ),
        const SizedBox(width: 6),
        _CompactIconBtn(
          key: const Key('timeline_zoom_in_btn'),
          icon: PIcons.zoom_in_rounded,
          tooltip: 'Zoom into current span (5x closer)',
          onPressed: () => controller.zoomInAroundCurrent(),
        ),
        _CompactIconBtn(
          key: const Key('timeline_zoom_out_btn'),
          icon: PIcons.zoom_out_rounded,
          tooltip: 'Zoom back out',
          onPressed: controller.canZoomOut ? controller.zoomOut : null,
        ),
      ],
    );

    return Row(
      children: [
        Expanded(
          child: SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            child: controls,
          ),
        ),
        if (transitButtons.isNotEmpty) ...[
          const SizedBox(width: 8),
          Text(
            (activeTracks.length > 1 ||
                    (activeTracks.length == 1 &&
                        activeTracks.first.id != 'transits'))
                ? '${transitButtons.length} peaks'
                : '${transitButtons.length} key transits',
            style: TextStyle(
              color: AppTheme.textMuted,
              fontSize: 11,
              fontWeight: FontWeight.w600,
            ),
          ),
        ],
      ],
    );
  }

  Widget _buildActivityLensBar(
    BuildContext context,
    List<TimelineActivityTrackModel> availableTracks,
    List<String> enabledLensIds,
  ) {
    final enabledSet = enabledLensIds.map((e) => e.trim().toLowerCase()).toSet();
    final allSelected = availableTracks.isNotEmpty &&
        availableTracks.every((t) => enabledSet.contains(t.id.toLowerCase()));
    final chipHeight = compact ? 22.0 : 26.0;

    return SizedBox(
      key: const Key('timeline_activity_lens_bar'),
      height: chipHeight,
      child: SingleChildScrollView(
        scrollDirection: Axis.horizontal,
        child: Row(
          children: [
            _buildLensChip(
              chipKey: const Key('timeline_lens_chip_all'),
              label: 'All',
              dotColor: AppTheme.gold,
              selected: allSelected,
              height: chipHeight,
              onTap: () =>
                  AppThemeController.instance.enableAllTimelineActivityLenses(),
            ),
            for (final track in availableTracks) ...[
              const SizedBox(width: 6),
              _buildLensChip(
                chipKey: Key('timeline_lens_chip_${track.id}'),
                label: track.shortLabel,
                dotColor: track.color,
                selected: enabledSet.contains(track.id.toLowerCase()),
                height: chipHeight,
                onTap: () => AppThemeController.instance
                    .toggleTimelineActivityLens(track.id),
              ),
            ],
          ],
        ),
      ),
    );
  }

  Widget _buildLensChip({
    required Key chipKey,
    required String label,
    required Color dotColor,
    required bool selected,
    required double height,
    required VoidCallback onTap,
  }) {
    return Semantics(
      button: true,
      selected: selected,
      label: '$label peak activity lens',
      child: ButtonInkWell(
        key: chipKey,
        onTap: onTap,
        borderRadius: BorderRadius.circular(11),
        child: Container(
          height: height,
          padding: EdgeInsets.symmetric(horizontal: compact ? 7 : 9),
          alignment: Alignment.center,
          decoration: BoxDecoration(
            color: selected
                ? dotColor.withValues(alpha: 0.20)
                : AppTheme.surfaceHighlight,
            borderRadius: BorderRadius.circular(11),
            border: Border.all(
              color: selected ? dotColor : AppTheme.border,
            ),
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Container(
                width: 6,
                height: 6,
                decoration: BoxDecoration(
                  color: dotColor,
                  shape: BoxShape.circle,
                ),
              ),
              const SizedBox(width: 5),
              Text(
                label,
                style: TextStyle(
                  color: selected ? AppTheme.text : AppTheme.textMuted,
                  fontSize: 10.5,
                  fontWeight: selected ? FontWeight.w700 : FontWeight.w500,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Color _categoryColor(String category, {String? lensId}) =>
      _timelineCategoryColor(category, lensId: lensId);
}

class _CompactIconBtn extends StatelessWidget {
  final IconData icon;
  final String tooltip;
  final VoidCallback? onPressed;

  const _CompactIconBtn({
    super.key,
    required this.icon,
    required this.tooltip,
    required this.onPressed,
  });

  @override
  Widget build(BuildContext context) {
    return Semantics(
      button: true,
      enabled: onPressed != null,
      label: tooltip,
      child: IconButton(
        onPressed: onPressed,
        tooltip: tooltip,
        style: IconButton.styleFrom(
          tapTargetSize: MaterialTapTargetSize.padded,
          minimumSize: const Size.square(36),
          padding: EdgeInsets.zero,
        ),
        icon: Icon(
          icon,
          size: 18,
          color: onPressed != null
              ? AppTheme.text
              : AppTheme.textMuted.withValues(alpha: 0.4),
        ),
      ),
    );
  }
}

class _YoutubeTimelineTrackPainter extends CustomPainter {
  final double progress;
  final double? hoverProgress;
  final double? nowProgress;
  final bool isScrubbing;
  final List<TimelineKeyframeModel> keyframes;
  final List<TimelineChapterModel> chapters;
  final List<TimelineActivityTrackModel> activeTracks;
  final bool showMundaneWave;
  final Color primaryColor;
  final Color secondaryColor;
  final Color goldColor;
  final Color warningColor;
  final Color successColor;
  final Color trackBgColor;
  final Color borderColor;
  final Color textColor;

  const _YoutubeTimelineTrackPainter({
    required this.progress,
    required this.hoverProgress,
    required this.nowProgress,
    required this.isScrubbing,
    required this.keyframes,
    required this.chapters,
    required this.activeTracks,
    required this.showMundaneWave,
    required this.primaryColor,
    required this.secondaryColor,
    required this.goldColor,
    required this.warningColor,
    required this.successColor,
    required this.trackBgColor,
    required this.borderColor,
    required this.textColor,
  });

  @override
  void paint(Canvas canvas, Size size) {
    final w = size.width;
    final h = size.height;
    final barY = h * 0.74;
    const barH = 6.0;
    final clampedProgress = progress.clamp(0.0, 1.0);
    final activeX = clampedProgress * w;
    const sparkTop = 4.0;
    final sparkBottom = barY - barH / 2 - 3.0;
    final sparkAmp = math.max(4.0, sparkBottom - sparkTop);
    const peakGold = Color(0xFFFFD166);

    // YouTube-style astrological activity waveform & rising/falling spikes above rail
    if (!showMundaneWave) {
      if (activeTracks.length == 1) {
        _paintWaveformSeries(
          canvas: canvas,
          w: w,
          sparkTop: sparkTop,
          sparkBottom: sparkBottom,
          sparkAmp: sparkAmp,
          activeX: activeX,
          track: activeTracks.first,
          drawBars: true,
          peakColor: peakGold,
          topFillAlpha: 0.28,
          botFillAlpha: 0.03,
          strokeAlpha: 0.78,
          strokeWidth: 1.4,
          haloRadius: 3.2,
          dotRadius: 1.7,
        );
      } else if (activeTracks.length >= 2) {
        var maxLen = 0;
        for (final track in activeTracks) {
          if (track.scores.length > maxLen) maxLen = track.scores.length;
          _paintWaveformSeries(
            canvas: canvas,
            w: w,
            sparkTop: sparkTop,
            sparkBottom: sparkBottom,
            sparkAmp: sparkAmp,
            activeX: activeX,
            track: track,
            drawBars: false,
            peakColor: track.color,
            topFillAlpha: 0.18,
            botFillAlpha: 0.02,
            strokeAlpha: 0.88,
            strokeWidth: 1.6,
            haloRadius: 2.5,
            dotRadius: 1.4,
          );
        }

        // Highlight convergence peaks where >= 2 lenses surge (>= 0.65) together
        if (maxLen >= 2) {
          final convLinePaint = Paint()
            ..color = peakGold.withValues(alpha: 0.72)
            ..strokeWidth = 2.0
            ..strokeCap = StrokeCap.round;
          final convHaloPaint = Paint()..color = peakGold.withValues(alpha: 0.30);
          final convDotPaint = Paint()..color = peakGold;
          for (var i = 0; i < maxLen; i++) {
            final frac = i / (maxLen - 1);
            var hotCount = 0;
            var peakNorm = 0.0;
            for (final track in activeTracks) {
              if (track.scores.isEmpty) continue;
              final idx = (frac * (track.scores.length - 1))
                  .round()
                  .clamp(0, track.scores.length - 1);
              final sc = track.scores[idx].clamp(0.0, 1.0);
              if (sc >= 0.65) {
                hotCount += 1;
                if (sc > peakNorm) peakNorm = sc;
              }
            }
            if (hotCount >= 2) {
              final x = frac * w;
              final y = sparkBottom - peakNorm * sparkAmp;
              canvas.drawLine(Offset(x, sparkBottom), Offset(x, y), convLinePaint);
              final center = Offset(x, y);
              canvas.drawCircle(center, 3.6, convHaloPaint);
              canvas.drawCircle(center, 1.8, convDotPaint);
            }
          }
        }
      }
    } else if (keyframes.length >= 2) {
      double maxScore = 0.001;
      bool hasActivityNorm = false;
      for (final kf in keyframes) {
        if (kf.tightAspectScore > maxScore) maxScore = kf.tightAspectScore;
        if (kf.activityNormalized > 0.0) hasActivityNorm = true;
      }
      final fillPath = Path()..moveTo(0, sparkBottom);
      final strokePath = Path();
      final barWidth =
          math.max(1.2, math.min(3.2, (w / keyframes.length) * 0.55));
      final peakDots = <Offset>[];

      for (var i = 0; i < keyframes.length; i++) {
        final kf = keyframes[i];
        final x = kf.progress.clamp(0.0, 1.0) * w;
        final norm = (hasActivityNorm
                ? kf.activityNormalized
                : (kf.tightAspectScore / maxScore))
            .clamp(0.0, 1.0);
        final y = sparkBottom - norm * sparkAmp;
        fillPath.lineTo(x, y);
        if (i == 0) {
          strokePath.moveTo(x, y);
        } else {
          strokePath.lineTo(x, y);
        }
        if (norm > 0.02) {
          final isHigh = norm >= 0.72 || kf.isActivityPeak;
          final proximity = (1.0 - (x - activeX).abs() / 56.0).clamp(0.0, 1.0);
          final barColor = isHigh
              ? peakGold.withValues(alpha: 0.70 + 0.25 * proximity)
              : Color.lerp(
                  primaryColor.withValues(alpha: 0.28 + 0.30 * norm),
                  secondaryColor.withValues(alpha: 0.50 + 0.38 * norm),
                  proximity,
                )!;
          canvas.drawLine(
            Offset(x, sparkBottom),
            Offset(x, y),
            Paint()
              ..color = barColor
              ..strokeWidth = isHigh ? math.max(barWidth, 2.0) : barWidth
              ..strokeCap = StrokeCap.round,
          );
        }
        if (kf.isActivityPeak && norm > 0.15) {
          peakDots.add(Offset(x, y));
        }
      }
      fillPath
        ..lineTo(w, sparkBottom)
        ..close();

      canvas.drawPath(
        fillPath,
        Paint()
          ..shader = LinearGradient(
            begin: Alignment.topCenter,
            end: Alignment.bottomCenter,
            colors: [
              primaryColor.withValues(alpha: 0.28),
              primaryColor.withValues(alpha: 0.03),
            ],
          ).createShader(Rect.fromLTWH(0, sparkTop, w, sparkAmp))
          ..style = PaintingStyle.fill,
      );
      canvas.drawPath(
        strokePath,
        Paint()
          ..color = secondaryColor.withValues(alpha: 0.55)
          ..style = PaintingStyle.stroke
          ..strokeWidth = 1.25,
      );
      for (final dot in peakDots) {
        canvas.drawCircle(
          dot,
          3.2,
          Paint()..color = peakGold.withValues(alpha: 0.28),
        );
        canvas.drawCircle(
          dot,
          1.7,
          Paint()..color = peakGold,
        );
      }
    }

    // Background rail
    final railRect = RRect.fromRectAndRadius(
      Rect.fromLTWH(0, barY - barH / 2, w, barH),
      const Radius.circular(3),
    );
    canvas.drawRRect(
      railRect,
      Paint()..color = trackBgColor,
    );
    canvas.drawRRect(
      railRect,
      Paint()
        ..color = borderColor.withValues(alpha: 0.5)
        ..style = PaintingStyle.stroke
        ..strokeWidth = 0.75,
    );

    // Subtle centered focus halo (symmetric orbital track — no spent progress bar)
    final focusHalf = math.min(w * 0.14, 24.0);
    final focusLeft = (activeX - focusHalf).clamp(0.0, w);
    final focusRight = (activeX + focusHalf).clamp(0.0, w);
    if (focusRight - focusLeft > 1.0) {
      canvas.drawRRect(
        RRect.fromRectAndRadius(
          Rect.fromLTRB(focusLeft, barY - barH / 2, focusRight, barY + barH / 2),
          const Radius.circular(3),
        ),
        Paint()..color = primaryColor.withValues(alpha: 0.48),
      );
    }

    // Subtle "Today / Now" center tick when current UTC lies inside window
    if (nowProgress != null) {
      final nx = nowProgress!.clamp(0.0, 1.0) * w;
      canvas.drawLine(
        Offset(nx, barY - 7),
        Offset(nx, barY + 7),
        Paint()
          ..color = secondaryColor.withValues(alpha: 0.55)
          ..strokeWidth = 1.4,
      );
    }

    // Symmetric hover crosshair (no cumulative left-side fill)
    if (hoverProgress != null) {
      final hx = hoverProgress!.clamp(0.0, 1.0) * w;
      canvas.drawLine(
        Offset(hx, barY - 10),
        Offset(hx, barY + 10),
        Paint()
          ..color = textColor.withValues(alpha: 0.65)
          ..strokeWidth = 1.3,
      );
      canvas.drawCircle(
        Offset(hx, barY),
        4.0,
        Paint()..color = secondaryColor.withValues(alpha: 0.35),
      );
    }

    // Chapter boundary tick notches
    for (final ch in chapters) {
      final cx = ch.progress.clamp(0.0, 1.0) * w;
      final tickColor = _timelineCategoryColor(
        ch.category,
        lensId: ch.lensId,
        primary: primaryColor,
        secondary: secondaryColor,
        gold: goldColor,
        warning: warningColor,
        success: successColor,
        fallback: textColor,
      );
      canvas.drawLine(
        Offset(cx, barY - barH / 2 - 2.5),
        Offset(cx, barY + barH / 2 + 2.5),
        Paint()
          ..color = tickColor
          ..strokeWidth = 2.0,
      );
    }

    // Thumb handle
    final thumbRadius = isScrubbing ? 8.5 : (hoverProgress != null ? 7.5 : 6.5);
    if (isScrubbing || hoverProgress != null) {
      canvas.drawCircle(
        Offset(activeX, barY),
        thumbRadius + 4.5,
        Paint()..color = primaryColor.withValues(alpha: 0.24),
      );
    }
    canvas.drawCircle(
      Offset(activeX, barY),
      thumbRadius,
      Paint()..color = primaryColor,
    );
    canvas.drawCircle(
      Offset(activeX, barY),
      math.max(2.0, thumbRadius * 0.42),
      Paint()..color = textColor,
    );
  }

  void _paintWaveformSeries({
    required Canvas canvas,
    required double w,
    required double sparkTop,
    required double sparkBottom,
    required double sparkAmp,
    required double activeX,
    required TimelineActivityTrackModel track,
    required bool drawBars,
    required Color peakColor,
    required double topFillAlpha,
    required double botFillAlpha,
    required double strokeAlpha,
    required double strokeWidth,
    required double haloRadius,
    required double dotRadius,
  }) {
    final scores = track.scores;
    if (scores.length < 2) return;
    final peakSet = track.peakIndices.toSet();
    final fillPath = Path()..moveTo(0, sparkBottom);
    final strokePath = Path();
    final barWidth = math.max(1.2, math.min(3.2, (w / scores.length) * 0.55));
    final peakDots = <Offset>[];
    final barPaint = drawBars ? (Paint()..strokeCap = StrokeCap.round) : null;

    for (var i = 0; i < scores.length; i++) {
      final frac = i / math.max(1, scores.length - 1);
      final x = frac * w;
      final norm = scores[i].clamp(0.0, 1.0);
      final y = sparkBottom - norm * sparkAmp;
      fillPath.lineTo(x, y);
      if (i == 0) {
        strokePath.moveTo(x, y);
      } else {
        strokePath.lineTo(x, y);
      }
      if (barPaint != null && norm > 0.02) {
        final isPeak = norm >= 0.72 || peakSet.contains(i);
        final proximity = (1.0 - (x - activeX).abs() / 56.0).clamp(0.0, 1.0);
        barPaint
          ..color = isPeak
              ? peakColor.withValues(alpha: 0.72 + 0.24 * proximity)
              : track.color.withValues(
                  alpha: 0.34 + 0.36 * norm + 0.16 * proximity,
                )
          ..strokeWidth = isPeak ? math.max(barWidth, 2.0) : barWidth;
        canvas.drawLine(Offset(x, sparkBottom), Offset(x, y), barPaint);
      }
      if (peakSet.contains(i) && norm > 0.15) {
        peakDots.add(Offset(x, y));
      }
    }
    fillPath
      ..lineTo(w, sparkBottom)
      ..close();

    canvas.drawPath(
      fillPath,
      Paint()
        ..shader = LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [
            track.color.withValues(alpha: topFillAlpha),
            track.color.withValues(alpha: botFillAlpha),
          ],
        ).createShader(Rect.fromLTWH(0, sparkTop, w, sparkAmp))
        ..style = PaintingStyle.fill,
    );
    canvas.drawPath(
      strokePath,
      Paint()
        ..color = track.color.withValues(alpha: strokeAlpha)
        ..style = PaintingStyle.stroke
        ..strokeWidth = strokeWidth,
    );
    final haloPaint = Paint()..color = peakColor.withValues(alpha: 0.28);
    final dotPaint = Paint()..color = peakColor;
    for (final dot in peakDots) {
      canvas.drawCircle(dot, haloRadius, haloPaint);
      canvas.drawCircle(dot, dotRadius, dotPaint);
    }
  }

  @override
  SemanticsBuilderCallback? get semanticsBuilder => (Size size) {
        final pct = (progress.clamp(0.0, 1.0) * 100).round();
        return [
          CustomPainterSemantics(
            rect: Offset.zero & size,
            properties: SemanticsProperties(
              label:
                  'Orbital timeline bar at $pct percent with ${chapters.length} chapter markers',
              textDirection: TextDirection.ltr,
            ),
          ),
        ];
      };

  static bool _sameTrackList(
    List<TimelineActivityTrackModel> a,
    List<TimelineActivityTrackModel> b,
  ) {
    if (identical(a, b)) return true;
    if (a.length != b.length) return false;
    for (var i = 0; i < a.length; i++) {
      if (a[i].id != b[i].id || a[i].scores.length != b[i].scores.length) {
        return false;
      }
    }
    return true;
  }

  @override
  bool shouldRepaint(covariant _YoutubeTimelineTrackPainter old) {
    return old.progress != progress ||
        old.hoverProgress != hoverProgress ||
        old.nowProgress != nowProgress ||
        old.isScrubbing != isScrubbing ||
        old.keyframes != keyframes ||
        old.keyframes.length != keyframes.length ||
        old.chapters.length != chapters.length ||
        old.showMundaneWave != showMundaneWave ||
        !_sameTrackList(old.activeTracks, activeTracks) ||
        old.primaryColor != primaryColor;
  }
}
