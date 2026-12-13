import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../accessibility/display_scale.dart';
import '../icons/parabola_icons.dart';
import '../services/platform_service.dart';
import '../services/report_diagnostics.dart';
import '../services/report_service.dart';
import '../theme.dart';

/// Anonymous "Report a problem" / bug / idea form. Sends only what is shown
/// in the preview; a reply address is optional.
Future<void> showReportProblemSheet(
  BuildContext context, {
  ReportKind initialKind = ReportKind.problem,
  bool includeErrors = false,
}) {
  return showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    useSafeArea: true,
    backgroundColor: AppTheme.surface,
    builder: (_) => _ReportProblemSheet(
      initialKind: initialKind,
      includeErrors: includeErrors,
    ),
  );
}

class _ReportProblemSheet extends StatefulWidget {
  final ReportKind initialKind;
  final bool includeErrors;
  const _ReportProblemSheet({
    required this.initialKind,
    required this.includeErrors,
  });

  @override
  State<_ReportProblemSheet> createState() => _ReportProblemSheetState();
}

class _ReportProblemSheetState extends State<_ReportProblemSheet> {
  late ReportKind _kind = widget.initialKind;
  final _message = TextEditingController();
  final _reply = TextEditingController();
  bool _includeDevice = true;
  late bool _includeErrors = widget.includeErrors;
  bool _includeChart = false;
  final _diag = ReportDiagnostics.instance;
  bool _sending = false;
  String? _error;
  bool _sent = false;

  @override
  void dispose() {
    _message.dispose();
    _reply.dispose();
    super.dispose();
  }

  ProblemReport _report(BuildContext context) {
    final a11y = AppThemeController.instance.accessibility;
    final view = View.of(context);
    final w = view.physicalSize.width / view.devicePixelRatio;
    final h = view.physicalSize.height / view.devicePixelRatio;
    return ProblemReport(
      kind: _kind,
      message: _message.text,
      replyTo: _reply.text,
      deviceDetails: _includeDevice
          ? reportDeviceDetails(
              textScale: MediaQuery.textScalerOf(context).scale(100) / 100,
              displayScale: DisplayScale.effectiveScale(a11y.displayScale, w),
              highVisibility: AppThemeController.instance.highVisibilityActive,
              themeId: AppThemeController.instance.activeTheme.id,
              locale: Localizations.localeOf(context).toLanguageTag(),
              screen: '${w.round()}×${h.round()} dp',
            )
          : null,
      diagnostics: _diag.sections(errors: _includeErrors, chart: _includeChart),
    );
  }

  Future<void> _send() async {
    setState(() {
      _sending = true;
      _error = null;
    });
    final result = await ReportService.instance.send(_report(context));
    if (!mounted) return;
    setState(() {
      _sending = false;
      switch (result) {
        case ReportSent():
          _sent = true;
        case ReportFailed(:final reason):
          _error = reason;
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    final inset = MediaQuery.viewInsetsOf(context).bottom;
    if (_sent) {
      return Padding(
        key: const Key('report_sent'),
        padding: const EdgeInsets.fromLTRB(20, 24, 20, 28),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(
              PIcons.check_circle_rounded,
              size: 40,
              color: AppTheme.success,
            ),
            const SizedBox(height: 10),
            Text(
              'Thanks, your report was sent.',
              style: Theme.of(context).textTheme.titleMedium,
            ),
            const SizedBox(height: 6),
            Text(
              _reply.text.trim().isEmpty
                  ? 'It was sent without any way to identify you.'
                  : 'Replies will go to ${_reply.text.trim()}.',
              textAlign: TextAlign.center,
              style: TextStyle(color: AppTheme.textMuted),
            ),
            const SizedBox(height: 14),
            FilledButton(
              onPressed: () => Navigator.pop(context),
              child: const Text('Done'),
            ),
          ],
        ),
      );
    }
    final report = _report(context);
    return Padding(
      key: const Key('report_problem_sheet'),
      padding: EdgeInsets.fromLTRB(16, 12, 16, 16 + inset),
      child: SingleChildScrollView(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(
              'Report a problem',
              style: Theme.of(context).textTheme.titleLarge,
            ),
            const SizedBox(height: 4),
            Text(
              'Goes straight to the developer. Anonymous unless you add an email address.',
              style: TextStyle(color: AppTheme.textMuted, fontSize: 13),
            ),
            const SizedBox(height: 6),
            InkWell(
              key: const Key('report_direct_email'),
              onTap: () async {
                final opened = await ParabolaPlatformService.instance
                    .openExternalUrl('mailto:$kReportsEmail?subject=PARABOLA');
                if (opened) return;
                await Clipboard.setData(
                  const ClipboardData(text: kReportsEmail),
                );
                if (!context.mounted) return;
                ScaffoldMessenger.of(
                  context,
                ).showSnackBar(const SnackBar(content: Text('Address copied')));
              },
              child: Padding(
                padding: const EdgeInsets.symmetric(vertical: 4),
                child: Text.rich(
                  TextSpan(
                    children: [
                      TextSpan(
                        text:
                            'Want to talk it through, or not be anonymous? Email ',
                        style: TextStyle(
                          color: AppTheme.textMuted,
                          fontSize: 13,
                        ),
                      ),
                      TextSpan(
                        text: kReportsEmail,
                        style: TextStyle(
                          color: AppTheme.primaryText,
                          fontSize: 13,
                          fontWeight: FontWeight.w600,
                          decoration: TextDecoration.underline,
                        ),
                      ),
                      TextSpan(
                        text: ' directly.',
                        style: TextStyle(
                          color: AppTheme.textMuted,
                          fontSize: 13,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
            const SizedBox(height: 12),
            Wrap(
              spacing: 8,
              children: [
                for (final k in ReportKind.values)
                  ChoiceChip(
                    key: Key('report_kind_${k.name}'),
                    label: Text(k.label),
                    selected: _kind == k,
                    onSelected: (_) => setState(() => _kind = k),
                  ),
              ],
            ),
            const SizedBox(height: 4),
            Text(
              _kind.hint,
              style: TextStyle(color: AppTheme.textMuted, fontSize: 12),
            ),
            const SizedBox(height: 12),
            TextField(
              key: const Key('report_message_field'),
              controller: _message,
              minLines: 4,
              maxLines: 10,
              maxLength: 4000,
              textCapitalization: TextCapitalization.sentences,
              onChanged: (_) => setState(() {}),
              decoration: const InputDecoration(
                labelText: 'What happened?',
                hintText:
                    'What you were doing, what you expected, and what happened instead.',
                alignLabelWithHint: true,
              ),
            ),
            const SizedBox(height: 4),
            TextField(
              key: const Key('report_reply_field'),
              controller: _reply,
              keyboardType: TextInputType.emailAddress,
              autocorrect: false,
              onChanged: (_) => setState(() {}),
              decoration: const InputDecoration(
                labelText: 'Your email (optional)',
                helperText:
                    'Only if you want a reply. Leave empty to stay anonymous.',
              ),
            ),
            SwitchListTile.adaptive(
              key: const Key('report_include_device_switch'),
              contentPadding: EdgeInsets.zero,
              title: const Text('Include app & device details'),
              subtitle: const Text(
                'Version, OS, screen and display settings. Never your charts or birth data.',
              ),
              value: _includeDevice,
              onChanged: (v) => setState(() => _includeDevice = v),
            ),
            if (_diag.hasErrorsOrActions)
              SwitchListTile.adaptive(
                key: const Key('report_include_errors_switch'),
                contentPadding: EdgeInsets.zero,
                title: Text(
                  _diag.recentErrors.isEmpty
                      ? 'Include recent app actions'
                      : 'Include recent errors (${_diag.recentErrors.length}) and actions',
                ),
                subtitle: const Text(
                  'Error messages and the names of the last few things the app did. Helps find crashes.',
                ),
                value: _includeErrors,
                onChanged: (v) => setState(() => _includeErrors = v),
              ),
            if (_diag.hasRecentChart)
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 4),
                child: Material(
                  key: const Key('report_chart_offer'),
                  color: AppTheme.surfaceHighlight,
                  borderRadius: BorderRadius.circular(12),
                  child: Padding(
                    padding: const EdgeInsets.fromLTRB(12, 4, 4, 4),
                    child: SwitchListTile.adaptive(
                      key: const Key('report_include_chart_switch'),
                      contentPadding: EdgeInsets.zero,
                      title: const Text('Include the chart you just used?'),
                      subtitle: const Text(
                        'Helps if a position looks wrong. Sends only its date, time and place, '
                        'plus which fields were filled in (like "name: yes"), never what they say.',
                      ),
                      value: _includeChart,
                      onChanged: (v) => setState(() => _includeChart = v),
                    ),
                  ),
                ),
              ),
            ExpansionTile(
              key: const Key('report_preview'),
              tilePadding: EdgeInsets.zero,
              title: const Text('See exactly what will be sent'),
              children: [
                Container(
                  width: double.infinity,
                  padding: const EdgeInsets.all(10),
                  decoration: BoxDecoration(
                    color: AppTheme.surfaceHighlight,
                    borderRadius: BorderRadius.circular(8),
                  ),
                  child: SelectableText(
                    [
                      'Subject: ${report.subject}',
                      if (report.replyTo.trim().isNotEmpty)
                        'Reply to: ${report.replyTo.trim()}',
                      '',
                      report.body.trim().isEmpty
                          ? '(your message)'
                          : report.body,
                    ].join('\n'),
                    style: const TextStyle(fontSize: 12),
                  ),
                ),
              ],
            ),
            if (_error != null) ...[
              const SizedBox(height: 8),
              Text(
                _error!,
                key: const Key('report_error'),
                style: TextStyle(color: AppTheme.error),
              ),
              Wrap(
                spacing: 8,
                children: [
                  TextButton(
                    onPressed: () => ParabolaPlatformService.instance.shareText(
                      report.body,
                      subject: report.subject,
                    ),
                    child: const Text('Share instead'),
                  ),
                  TextButton(
                    onPressed: () async {
                      await Clipboard.setData(
                        ClipboardData(
                          text: '${report.subject}\n\n${report.body}',
                        ),
                      );
                      if (!context.mounted) return;
                      ScaffoldMessenger.of(context).showSnackBar(
                        const SnackBar(content: Text('Report copied')),
                      );
                    },
                    child: const Text('Copy report'),
                  ),
                ],
              ),
            ],
            const SizedBox(height: 8),
            FilledButton.icon(
              key: const Key('report_send_btn'),
              onPressed: _sending || _message.text.trim().length < 5
                  ? null
                  : _send,
              icon: _sending
                  ? const SizedBox(
                      width: 16,
                      height: 16,
                      child: CircularProgressIndicator.adaptive(strokeWidth: 2),
                    )
                  : const Icon(PIcons.send_rounded),
              label: Text(_sending ? 'Sending…' : 'Send report'),
            ),
          ],
        ),
      ),
    );
  }
}
