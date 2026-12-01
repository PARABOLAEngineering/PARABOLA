import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../theme.dart';
import 'astro_semantics.dart';
import '../icons/parabola_icons.dart';

/// Opens a structured, screen-reader-first chart reading view presenting spoken
/// planet placements, 12-hour clock-face wheel orientation, tightest aspects,
/// houses, and Hermetic Lots without raw unlabelled glyphs.
Future<void> showAccessibleChartBriefingSheet(
  BuildContext context, {
  required Map<String, dynamic> narration,
}) {
  return showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    backgroundColor: AppTheme.surface,
    shape: const RoundedRectangleBorder(
      borderRadius: BorderRadius.vertical(top: Radius.circular(22)),
    ),
    builder: (ctx) => _AccessibleChartBriefingSheet(narration: narration),
  );
}

class _AccessibleChartBriefingSheet extends StatelessWidget {
  final Map<String, dynamic> narration;

  const _AccessibleChartBriefingSheet({required this.narration});

  List<String> _strList(String key) => ((narration[key] as List?) ?? const [])
      .map((e) => e.toString())
      .toList();

  @override
  Widget build(BuildContext context) {
    final title = (narration['chartTitle'] as String?) ?? 'Chart Briefing';
    final headline = (narration['headline'] as String?) ?? '';
    final bigThree = (narration['bigThreeSummary'] as String?) ?? '';
    final elemSummary =
        (narration['elementAndModalitySummary'] as String?) ?? '';
    final angularAxes = _strList('angularAxes');
    final planets = _strList('planetNarrations');
    final houses = _strList('houseNarrations');
    final aspects = _strList('aspectNarrations');
    final lots = _strList('lotNarrations');
    final clockWalk = ((narration['wheelClockWalkthrough'] as List?) ?? const [])
        .whereType<Map>()
        .map((m) => m.cast<String, dynamic>())
        .toList();
    final fullScript = (narration['fullSpokenScript'] as String?) ?? headline;

    return DraggableScrollableSheet(
      expand: false,
      initialChildSize: 0.85,
      minChildSize: 0.5,
      maxChildSize: 0.96,
      builder: (ctx, scrollCtrl) {
        return ListView(
          controller: scrollCtrl,
          padding: const EdgeInsets.fromLTRB(16, 12, 16, 28),
          children: [
            Center(
              child: Container(
                width: 40,
                height: 4,
                decoration: BoxDecoration(
                  color: AppTheme.border,
                  borderRadius: BorderRadius.circular(2),
                ),
              ),
            ),
            const SizedBox(height: 12),
            Semantics(
              header: true,
              child: Row(
                children: [
                  Icon(PIcons.record_voice_over_rounded,
                      color: AppTheme.primary, size: 22),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          'SPOKEN CHART BRIEFING',
                          style: TextStyle(
                            color: AppTheme.secondary,
                            fontSize: 11,
                            fontWeight: FontWeight.w800,
                            letterSpacing: 1.2,
                          ),
                        ),
                        Text(
                          title,
                          style: TextStyle(
                            color: AppTheme.text,
                            fontSize: 17,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                      ],
                    ),
                  ),
                  IconButton(
                    tooltip: 'Close Spoken Chart Briefing',
                    icon: Icon(PIcons.close_rounded, color: AppTheme.textMuted),
                    onPressed: () => Navigator.pop(ctx),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 10),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                ElevatedButton.icon(
                  key: const Key('a11y_announce_summary_btn'),
                  onPressed: () {
                    announceForAccessibility(
                      context,
                      '$headline $bigThree',
                    );
                  },
                  icon: const Icon(PIcons.volume_up_rounded, size: 17),
                  label: const Text('Announce Summary'),
                ),
                OutlinedButton.icon(
                  key: const Key('a11y_copy_transcript_btn'),
                  onPressed: () async {
                    await Clipboard.setData(ClipboardData(text: fullScript));
                    if (!context.mounted) return;
                    announceForAccessibility(
                      context,
                      'Spoken chart transcript copied to clipboard.',
                    );
                    ScaffoldMessenger.of(context).showSnackBar(
                      const SnackBar(
                        content:
                            Text('Copied spoken chart transcript to clipboard'),
                      ),
                    );
                  },
                  icon: const Icon(PIcons.copy_rounded, size: 16),
                  label: const Text('Copy Transcript'),
                ),
              ],
            ),
            const SizedBox(height: 14),
            _BriefingSectionCard(
              title: 'Overview & Core Placements',
              lines: [
                if (headline.isNotEmpty) headline,
                if (bigThree.isNotEmpty) bigThree,
                if (elemSummary.isNotEmpty) elemSummary,
              ],
            ),
            if (angularAxes.isNotEmpty)
              _BriefingSectionCard(
                title: 'Horizon & Meridian Axes',
                lines: angularAxes,
              ),
            if (clockWalk.isNotEmpty)
              _BriefingSectionCard(
                title: '12-Hour Clock-Face Wheel Tour',
                subtitle:
                    '9 o\'clock is Ascendant (rising east), 12 o\'clock is Midheaven (top), 3 o\'clock is Descendant, 6 o\'clock is IC.',
                lines: clockWalk
                    .map((c) => (c['summary'] as String?) ?? '')
                    .where((s) => s.isNotEmpty)
                    .toList(),
              ),
            if (planets.isNotEmpty)
              _BriefingSectionCard(
                title: 'Planetary Positions (${planets.length})',
                lines: planets,
              ),
            if (aspects.isNotEmpty)
              _BriefingSectionCard(
                title: 'Major Aspects (${aspects.length})',
                lines: aspects,
              ),
            if (houses.isNotEmpty)
              _BriefingSectionCard(
                title: 'House Cusps & Occupants',
                lines: houses,
              ),
            if (lots.isNotEmpty)
              _BriefingSectionCard(
                title: 'Hermetic Lots',
                lines: lots,
              ),
          ],
        );
      },
    );
  }
}

class _BriefingSectionCard extends StatelessWidget {
  final String title;
  final String? subtitle;
  final List<String> lines;

  const _BriefingSectionCard({
    required this.title,
    this.subtitle,
    required this.lines,
  });

  @override
  Widget build(BuildContext context) {
    return Container(
      margin: const EdgeInsets.only(bottom: 12),
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: AppTheme.surfaceHighlight.withValues(alpha: 0.65),
        borderRadius: BorderRadius.circular(AppTheme.cornerRadius),
        border: Border.all(color: AppTheme.border.withValues(alpha: 0.6)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Semantics(
            header: true,
            child: Text(
              title,
              style: TextStyle(
                color: AppTheme.secondary,
                fontSize: 13,
                fontWeight: FontWeight.w700,
              ),
            ),
          ),
          if (subtitle != null && subtitle!.isNotEmpty) ...[
            const SizedBox(height: 4),
            Text(
              subtitle!,
              style: TextStyle(color: AppTheme.textMuted, fontSize: 11),
            ),
          ],
          const SizedBox(height: 8),
          ...lines.map(
            (line) => Semantics(
              container: true,
              label: line,
              excludeSemantics: true,
              child: Padding(
                padding: const EdgeInsets.only(bottom: 6),
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text('• ',
                        style: TextStyle(color: AppTheme.primaryText, fontSize: 13)),
                    Expanded(
                      child: Text(
                        line,
                        style: TextStyle(
                          color: AppTheme.text,
                          fontSize: 13,
                          height: 1.38,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}
