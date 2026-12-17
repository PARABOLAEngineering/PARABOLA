import 'package:flutter/material.dart';

import '../accessibility/astro_semantics.dart' show announceForAccessibility;
import '../ffi_bridge.dart';
import '../icons/parabola_icons.dart';
import '../l10n/parabola_l10n.dart';
import '../theme.dart';
import 'knowledgebase_sheet.dart';
import 'app_feedback.dart';

/// Experiment id of the numerology lens (an adjacent system, off by default).
const String kNumerologyExperiment = 'numerology';

/// The plain note shown before the lens turns on. With [askToAccept] it returns
/// true only after "I understand"; otherwise it is a read-only reminder.
Future<bool> showNumerologyDisclaimer(BuildContext context, {bool askToAccept = true}) async {
  final l = l10nOf(context);
  final ok = await showDialog<bool>(
    context: context,
    builder: (ctx) => AlertDialog(
      key: const Key('numerology_disclaimer_dialog'),
      backgroundColor: AppTheme.surface,
      title: Semantics(
        header: true,
        child: Text(l.numerologyDisclaimerTitle, style: TextStyle(color: AppTheme.text)),
      ),
      content: SingleChildScrollView(
        child: Text(l.numerologyDisclaimerBody,
            style: TextStyle(color: AppTheme.text, fontSize: 14, height: 1.45)),
      ),
      actions: askToAccept
          ? [
              TextButton(
                key: const Key('numerology_disclaimer_cancel'),
                onPressed: () => Navigator.of(ctx).pop(false),
                child: Text(l.numerologyDisclaimerCancel),
              ),
              FilledButton(
                key: const Key('numerology_disclaimer_accept'),
                onPressed: () => Navigator.of(ctx).pop(true),
                child: Text(l.numerologyDisclaimerAccept),
              ),
            ]
          : [
              TextButton(
                key: const Key('numerology_disclaimer_close'),
                onPressed: () => Navigator.of(ctx).pop(false),
                child: Text(l.numerologyDisclaimerClose),
              ),
            ],
    ),
  );
  return ok == true;
}

/// One-line reminder shown wherever numerology results appear, with a way back to the full note.
class NumerologyReminder extends StatelessWidget {
  const NumerologyReminder({super.key});

  @override
  Widget build(BuildContext context) {
    final l = l10nOf(context);
    return Row(
      children: [
        Icon(PIcons.info_outline_rounded, size: 14, color: AppTheme.textMuted),
        const SizedBox(width: 6),
        Expanded(
          child: Text(l.numerologyReminder,
              style: TextStyle(color: AppTheme.textMuted, fontSize: 11.5, height: 1.3)),
        ),
        TextButton(
          key: const Key('numerology_reminder_open'),
          onPressed: () => showNumerologyDisclaimer(context, askToAccept: false),
          child: Text(l.numerologyReminderOpen, style: const TextStyle(fontSize: 11.5)),
        ),
      ],
    );
  }
}

/// Compact numerology card for the chart view. Only built while the lens is on.
/// Computes on request from the chart's own date; a typed name is optional and
/// never filled in from the chart.
class NumerologyCard extends StatefulWidget {
  final String? caseId;
  final String? chartId;
  final int year;
  final int? month;
  final int? day;
  final String datePrecision;
  final String zodiacMode;

  const NumerologyCard({
    super.key,
    this.caseId,
    this.chartId,
    required this.year,
    this.month,
    this.day,
    this.datePrecision = 'exact_date',
    this.zodiacMode = 'tropical',
  });

  @override
  State<NumerologyCard> createState() => _NumerologyCardState();
}

class _NumerologyCardState extends State<NumerologyCard> {
  final _name = TextEditingController();
  late String _tradition;
  Map<String, dynamic>? _profile;
  Map<String, dynamic>? _stored;
  int _year = 0;
  int? _month;
  int? _day;
  String _precision = 'exact_date';
  String? _error;

  bool get _canSave => widget.caseId != null && widget.chartId != null;
  bool get _exact =>
      !const {'year_only', 'year_month', 'locked'}.contains(_precision) && _month != null && _day != null;

  @override
  void initState() {
    super.initState();
    _year = widget.year;
    _month = widget.month;
    _day = widget.day;
    _precision = widget.datePrecision;
    _loadStored();
    _tradition = (_stored?['tradition'] as String?) ??
        (widget.zodiacMode == 'sidereal' ? 'hindu' : 'western');
    _profile = _stored;
    _name.text = (_stored?['nameUsed'] as String?) ?? '';
  }

  @override
  void dispose() {
    _name.dispose();
    super.dispose();
  }

  /// The saved chart record is the truth for its date and stored numbers.
  void _loadStored() {
    if (!_canSave || !ParabolaBridge.isAvailable) return;
    try {
      final charts = (ParabolaBridge().getCase(widget.caseId!)?['charts'] as List?) ?? const [];
      final rec = charts.whereType<Map>().where((c) => c['id'] == widget.chartId).firstOrNull;
      if (rec == null) return;
      _year = (rec['year'] as num?)?.toInt() ?? _year;
      _month = (rec['month'] as num?)?.toInt();
      _day = (rec['day'] as num?)?.toInt();
      _precision = (rec['datePrecision'] as String?) ?? _precision;
      final n = rec['numerology'];
      _stored = n is Map ? n.cast<String, dynamic>() : null;
    } catch (_) {}
  }

  String _slug(int n) => 'kb://numerology/${_profile?['tradition'] ?? _tradition}-$n';

  void _compute() {
    final l = l10nOf(context);
    final name = _name.text.trim();
    try {
      final p = ParabolaBridge().computeNumerology(
        year: _year,
        month: _month,
        day: _day,
        tradition: _tradition,
        name: name.isEmpty ? null : name,
      );
      setState(() {
        _profile = p;
        _error = null;
      });
      final lp = (p?['lifePath'] as num?)?.toInt();
      if (lp != null) {
        final label = _tradition == 'hindu' ? l.numerologyBhagyank : l.numerologyLifePath;
        announceForAccessibility(context, l.numerologyComputedAnnouncement(label, lp));
      }
    } catch (e) {
      final reason = e is StateError ? e.message : '$e';
      setState(() => _error =
          reason.contains('no Latin letters') ? l.numerologyNameNoLetters : l.numerologyFailed(reason));
      announceForAccessibility(context, _error!);
    }
  }

  /// Saves [profile] with the chart; null removes the saved one.
  void _save(Map<String, dynamic>? profile) {
    final before = _stored;
    try {
      final c = ParabolaBridge().setChartNumerology(
        caseId: widget.caseId!,
        chartId: widget.chartId!,
        profile: profile,
      );
      if (!mounted) return; // An undo after this card closed.
      final l = l10nOf(context);
      final rec = ((c?['charts'] as List?) ?? const [])
          .whereType<Map>()
          .where((x) => x['id'] == widget.chartId)
          .firstOrNull;
      final n = rec?['numerology'];
      setState(() {
        _stored = n is Map ? n.cast<String, dynamic>() : null;
        _profile = profile;
        _error = null;
      });
      if (profile == null) {
        return showUndoToast(context, l.numerologyRemovedMessage, () => _save(before));
      }
      final msg = l.numerologySavedMessage;
      announceForAccessibility(context, msg);
      ScaffoldMessenger.maybeOf(context)?.showSnackBar(SnackBar(content: Text(msg)));
    } catch (e) {
      if (!mounted) rethrow;
      setState(() => _error = l10nOf(context).numerologyFailed(e is StateError ? e.message : '$e'));
    }
  }

  bool get _savedMatches {
    final s = _stored, p = _profile;
    if (s == null || p == null) return false;
    return const ['tradition', 'lifePath', 'birthday', 'nameUsed', 'nameNumber'].every((k) => s[k] == p[k]);
  }

  Widget _row(String id, String label, int n) {
    final meaning = (resolveKnowledgeArticle(_slug(n))?['subtitle'] as String?) ?? '';
    return MergeSemantics(
      child: Semantics(
        button: true,
        label: l10nOf(context).numerologyRowSemantic(label, n, meaning),
        excludeSemantics: true,
        child: InkWell(
          key: Key('numerology_row_$id'),
          borderRadius: BorderRadius.circular(10),
          onTap: () => showKnowledgebaseArticleSheet(context, slug: _slug(n)),
          child: Padding(
            padding: const EdgeInsets.symmetric(vertical: 6, horizontal: 4),
            child: Row(
              children: [
                Container(
                  width: 40,
                  height: 40,
                  alignment: Alignment.center,
                  decoration: BoxDecoration(
                    color: AppTheme.secondary.withValues(alpha: 0.12),
                    borderRadius: BorderRadius.circular(10),
                    border: Border.all(color: AppTheme.secondary.withValues(alpha: 0.4)),
                  ),
                  child: Text('$n',
                      style: TextStyle(color: AppTheme.text, fontSize: 16, fontWeight: FontWeight.w800)),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(label,
                          style: TextStyle(color: AppTheme.text, fontSize: 13, fontWeight: FontWeight.w700)),
                      if (meaning.isNotEmpty)
                        Text(meaning, style: TextStyle(color: AppTheme.textMuted, fontSize: 12)),
                    ],
                  ),
                ),
                Icon(PIcons.chevron_right_rounded, color: AppTheme.textMuted, size: 18),
              ],
            ),
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final l = l10nOf(context);
    final p = _profile;
    final hindu = (p?['tradition'] ?? _tradition) == 'hindu';
    int? value(String k) {
      final v = (p?[k] as num?)?.toInt();
      return (v == null || v == 0) ? null : v;
    }

    final lifePath = value('lifePath'), birthday = value('birthday'), nameNum = value('nameNumber');
    return Container(
      key: const Key('numerology_card'),
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: AppTheme.surface,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: AppTheme.border),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Expanded(
                child: Semantics(
                  header: true,
                  child: Text(l.numerologyCardTitle,
                      style: TextStyle(color: AppTheme.text, fontSize: 15, fontWeight: FontWeight.w800)),
                ),
              ),
              Text(l.numerologyCardBadge,
                  style: TextStyle(
                      color: AppTheme.secondary, fontSize: 10, fontWeight: FontWeight.w800, letterSpacing: 1.0)),
            ],
          ),
          const NumerologyReminder(),
          if (!_exact)
            Text(l.numerologyNeedsExactDate,
                key: const Key('numerology_needs_exact_date'),
                style: TextStyle(color: AppTheme.textMuted, fontSize: 12.5, height: 1.4))
          else ...[
            const SizedBox(height: 6),
            Semantics(
              label: l.numerologyTraditionSemantic,
              child: SegmentedButton<String>(
                key: const Key('numerology_tradition'),
                segments: [
                  ButtonSegment(value: 'western', label: Text(l.numerologyTraditionWestern)),
                  ButtonSegment(value: 'hindu', label: Text(l.numerologyTraditionHindu)),
                ],
                selected: {_tradition},
                onSelectionChanged: (s) {
                  setState(() => _tradition = s.first);
                  if (_profile != null) _compute();
                },
              ),
            ),
            const SizedBox(height: 10),
            TextField(
              key: const Key('numerology_name_field'),
              controller: _name,
              textCapitalization: TextCapitalization.words,
              style: TextStyle(color: AppTheme.text, fontSize: 13),
              decoration: InputDecoration(
                isDense: true,
                labelText: l.numerologyNameLabel,
                hintText: l.numerologyNameHint,
                border: const OutlineInputBorder(),
              ),
              onSubmitted: (_) => _compute(),
            ),
            const SizedBox(height: 10),
            Wrap(
              spacing: 8,
              runSpacing: 6,
              children: [
                FilledButton.tonal(
                  key: const Key('numerology_compute'),
                  onPressed: _compute,
                  child: Text(p == null ? l.numerologyCompute : l.numerologyRecompute),
                ),
                if (_canSave && p != null && !_savedMatches)
                  OutlinedButton(
                    key: const Key('numerology_save'),
                    onPressed: () => _save(_profile),
                    child: Text(l.numerologySave),
                  ),
                if (_canSave && _stored != null)
                  TextButton(
                    key: const Key('numerology_remove'),
                    onPressed: () => _save(null),
                    child: Text(l.numerologyRemove),
                  ),
              ],
            ),
            if (_error != null)
              Padding(
                padding: const EdgeInsets.only(top: 6),
                child: Text(_error!, style: TextStyle(color: AppTheme.error, fontSize: 12)),
              ),
            if (lifePath != null) ...[
              const SizedBox(height: 8),
              _row('life_path', hindu ? l.numerologyBhagyank : l.numerologyLifePath, lifePath),
              if (birthday != null) _row('birthday', hindu ? l.numerologyMulank : l.numerologyBirthday, birthday),
              if (nameNum != null) _row('name', l.numerologyNameNumber, nameNum),
              if (_savedMatches || !_canSave)
                Text(
                  _savedMatches ? l.numerologyStoredNote : l.numerologyAdHocNote,
                  style: TextStyle(color: AppTheme.textMuted, fontSize: 11),
                ),
            ],
          ],
        ],
      ),
    );
  }
}
