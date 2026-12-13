import 'package:flutter/material.dart';

import '../ffi_bridge.dart';
import '../icons/parabola_icons.dart';
import '../l10n/astro_names.dart';
import '../l10n/locale_format.dart';
import '../l10n/parabola_l10n.dart';
import '../services/calendar_event_service.dart';
import '../theme.dart';

const _aspectNames = {
  'conjunct': 'Conjunction',
  'sextile': 'Sextile',
  'square': 'Square',
  'trine': 'Trine',
  'opposite': 'Opposition',
};

/// "Mars Trine natal Sun", localized.
String transitEventLabel(AppLocalizations l, Map<String, dynamic> e) => l.calTransitLine(
      localizeAstroName(l, '${e['transiting'] ?? ''}'),
      localizeAstroName(l, _aspectNames['${e['aspect']}'] ?? '${e['aspect'] ?? ''}'),
      localizeAstroName(l, '${e['natal'] ?? ''}'),
    );

/// Every exact transit (Sun to Pluto, five major aspects) to a saved chart
/// over twelve months from a chosen date; pick one to add it to the calendar.
Future<void> showTransitCalendarSheet(
  BuildContext context, {
  required String caseId,
  required String chartId,
  required String chartName,
  required double natalJd,
  double? lat,
  double? lon,
  String hsys = 'W',
}) =>
    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      backgroundColor: AppTheme.surface,
      builder: (_) => FractionallySizedBox(
        heightFactor: 0.85,
        child: TransitCalendarSheet(
          caseId: caseId,
          chartId: chartId,
          chartName: chartName,
          natalJd: natalJd,
          lat: lat,
          lon: lon,
          hsys: hsys,
        ),
      ),
    );

class TransitCalendarSheet extends StatefulWidget {
  final String caseId, chartId, chartName, hsys;
  final double natalJd;
  final double? lat, lon;
  const TransitCalendarSheet({
    super.key,
    required this.caseId,
    required this.chartId,
    required this.chartName,
    required this.natalJd,
    this.lat,
    this.lon,
    this.hsys = 'W',
  });

  @override
  State<TransitCalendarSheet> createState() => _TransitCalendarSheetState();
}

class _TransitCalendarSheetState extends State<TransitCalendarSheet> {
  DateTime _from = DateTime.now();
  List<Map<String, dynamic>> _events = const [];
  String? _error;
  bool _busy = false;

  @override
  void initState() {
    super.initState();
    _load();
  }

  void _load() {
    final from = DateTime(_from.year, _from.month, _from.day);
    final res = ParabolaBridge().dispatchIntent({
      'Link': {
        'action': 'transits',
        'args': {
          'chart': {'caseId': widget.caseId, 'chartId': widget.chartId},
          'from': from.millisecondsSinceEpoch / 1000,
          'to': from.add(const Duration(days: 365)).millisecondsSinceEpoch / 1000,
        },
      },
    });
    final link = res is Map ? res['LinkResult'] : null;
    final data = link is Map ? link['data'] : null;
    final events = data is Map ? data['events'] : null;
    setState(() {
      _error = res is Map && res['Error'] is Map ? '${res['Error']['reason']}' : null;
      _events = [
        if (events is List)
          for (final e in events.whereType<Map>()) e.cast<String, dynamic>(),
      ]..sort((a, b) => (a['jdUt'] as num).compareTo(b['jdUt'] as num));
    });
  }

  Future<void> _pickStart() async {
    final picked = await showDatePicker(
      context: context,
      initialDate: _from,
      firstDate: DateTime(1800),
      lastDate: DateTime(2300),
    );
    if (picked == null || !mounted) return;
    _from = picked;
    _load();
  }

  Future<void> _add(Map<String, dynamic> e) async {
    if (_busy) return;
    final l = l10nOf(context);
    final messenger = ScaffoldMessenger.maybeOf(context);
    setState(() => _busy = true);
    final jd = (e['jdUt'] as num).toDouble();
    final label = transitEventLabel(l, e);
    final png = await renderChartPicture(
      inner: momentQuery(widget.natalJd, lat: widget.lat, lon: widget.lon, hsys: widget.hsys),
      outer: momentQuery(jd, lat: widget.lat, lon: widget.lon, hsys: widget.hsys),
    );
    final ok = await CalendarEventService.add(CalendarEventRequest(
      title: [label, widget.chartName].join(' · '),
      startUtc: utcFromJd(jd),
      description: l.calTransitDescription(label, widget.chartName),
      deepLink: chartMomentLink(widget.caseId, widget.chartId, jd),
      chartPng: png,
    ));
    if (!mounted) return;
    setState(() => _busy = false);
    messenger?.showSnackBar(SnackBar(content: Text(ok ? l.calOpened : l.calNotOpened)));
  }

  @override
  Widget build(BuildContext context) {
    final l = l10nOf(context);
    final dateFmt = appDateFormat('yMMMd');
    final timeFmt = appDateFormat('jm');
    return SafeArea(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          ListTile(
            title: Text(l.calTransitsTitle(widget.chartName),
                style: TextStyle(color: AppTheme.text, fontWeight: FontWeight.w700)),
            subtitle: Text(l.calTransitsSubtitle, style: TextStyle(color: AppTheme.textMuted)),
          ),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16),
            child: Align(
              alignment: AlignmentDirectional.centerStart,
              child: OutlinedButton.icon(
                key: const Key('transit_calendar_from'),
                onPressed: _pickStart,
                icon: const Icon(PIcons.calendar_month_rounded, size: 16),
                label: Text(l.calFrom(dateFmt.format(_from))),
              ),
            ),
          ),
          const SizedBox(height: 8),
          if (_busy) const LinearProgressIndicator(),
          Expanded(
            child: _error != null
                ? Center(child: Text(l.calLoadFailed(_error!), style: TextStyle(color: AppTheme.textMuted)))
                : _events.isEmpty
                    ? Center(child: Text(l.calNoTransits, style: TextStyle(color: AppTheme.textMuted)))
                    : ListView.builder(
                        itemCount: _events.length,
                        itemBuilder: (context, i) {
                          final e = _events[i];
                          final when = utcFromJd((e['jdUt'] as num).toDouble()).toLocal();
                          return ListTile(
                            key: ValueKey('transit_calendar_row_$i'),
                            title: Text(transitEventLabel(l, e), style: TextStyle(color: AppTheme.text)),
                            subtitle: Text([dateFmt.format(when), timeFmt.format(when)].join(' · '),
                                style: TextStyle(color: AppTheme.textMuted)),
                            trailing: IconButton(
                              tooltip: l.calAddToCalendar,
                              icon: Icon(PIcons.event_available_rounded, color: AppTheme.primary),
                              onPressed: _busy ? null : () => _add(e),
                            ),
                            onTap: _busy ? null : () => _add(e),
                          );
                        },
                      ),
          ),
        ],
      ),
    );
  }
}
