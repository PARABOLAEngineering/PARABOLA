import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../ffi_bridge.dart';
import '../icons/parabola_icons.dart';
import '../l10n/parabola_l10n.dart';
import '../services/collab_session.dart';
import '../services/screen_recorder.dart';
import '../theme.dart';
import '../widgets/app_feedback.dart';

/// Live sessions and recording, in one place: host or join a session, invite
/// people, point and talk over the chart, and record with your face in view.
Future<void> showCollabSessionSheet(BuildContext context) {
  return showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    useSafeArea: true,
    backgroundColor: AppTheme.surface,
    shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(20))),
    builder: (_) => const FractionallySizedBox(heightFactor: 0.92, child: CollabSessionSheet()),
  );
}

class CollabSessionSheet extends StatefulWidget {
  const CollabSessionSheet({super.key});

  @override
  State<CollabSessionSheet> createState() => _CollabSessionSheetState();
}

class _CollabSessionSheetState extends State<CollabSessionSheet> {
  final _s = CollabSession.instance;
  final _rec = ScreenRecorder.instance;
  final _title = TextEditingController();
  final _guestName = TextEditingController();
  final _invite = TextEditingController();
  final _myName = TextEditingController();
  final _note = TextEditingController();
  bool _consent = false;
  String? _lastLink;
  bool _working = false;

  AppLocalizations get _l => l10nOf(context);

  @override
  void dispose() {
    for (final c in [_title, _guestName, _invite, _myName, _note]) {
      c.dispose();
    }
    super.dispose();
  }

  void _toast(String? error, [String? ok]) {
    if (!mounted) return;
    if (error != null) {
      showAppToast(context, _errorText(error), kind: AppToastKind.error);
    } else if (ok != null) {
      showAppToast(context, ok, kind: AppToastKind.success);
    }
  }

  String _errorText(String code) => switch (code) {
        'invalidInvite' => _l.sessErrInvalidInvite,
        'sessionEnded' => _l.sessEnded,
        'unsupported' => _l.sessRecordUnsupported,
        'noFfmpeg' => _l.sessErrNoFfmpeg,
        'noCamera' => _l.sessErrNoCamera,
        'cameraStopped' => _l.sessErrCameraStopped,
        'notReady' => _l.sessErrNotReady,
        _ => code,
      };

  String? _recordingsDir() {
    try {
      final r = ParabolaBridge().dispatchIntent({
        'Link': {'action': 'recordingsDir', 'args': {}},
      });
      return ((r as Map)['LinkResult'] as Map)['data']['dir'] as String;
    } catch (_) {
      return null;
    }
  }

  Future<void> _startRecording() async {
    setState(() => _working = true);
    if (_s.isHost) {
      final err = _s.setRecording(true);
      if (err != null) {
        setState(() => _working = false);
        return _toast(err);
      }
    }
    final dir = _recordingsDir();
    final err = dir == null
        ? 'notReady'
        : await _rec.startRecording(dir, name: _s.active ? _s.title : _l.sessRecordingFileName);
    if (err != null && _s.isHost) _s.setRecording(false);
    if (mounted) setState(() => _working = false);
    _toast(err);
  }

  Future<void> _stopRecording() async {
    setState(() => _working = true);
    if (_s.isHost) _s.setRecording(false);
    final out = await _rec.stopRecording();
    if (mounted) setState(() => _working = false);
    _toast(out == null ? _l.sessErrNothingRecorded : null, out == null ? null : _l.sessSaved(out));
  }

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: Listenable.merge([_s, _rec]),
      builder: (context, _) => ListView(
        key: const Key('collab_session_sheet'),
        padding: const EdgeInsets.fromLTRB(18, 14, 18, 28),
        children: [
          Row(children: [
            Expanded(
              child: Semantics(
                header: true,
                child: Text(_s.active ? _s.title : _l.sessTitle,
                    style: TextStyle(color: AppTheme.text, fontSize: 22, fontWeight: FontWeight.w800)),
              ),
            ),
            IconButton(
              tooltip: _l.sessClose,
              icon: const Icon(PIcons.close_rounded),
              onPressed: () => Navigator.of(context).maybePop(),
            ),
          ]),
          const SizedBox(height: 4),
          Text(
            _s.isHost
                ? _l.sessHostingSub(_s.guestsHere.length)
                : _s.isGuest
                    ? _l.sessGuestSub
                    : _l.sessIntro,
            style: TextStyle(color: AppTheme.textMuted, fontSize: 14, height: 1.35),
          ),
          if (_s.ended) _banner(_l.sessEnded),
          const SizedBox(height: 14),
          if (!_s.active) ..._startOrJoin(),
          if (_s.isHost) ..._hostPanel(),
          if (_s.isGuest) ..._guestPanel(),
          const SizedBox(height: 18),
          ..._recordPanel(),
          if (_s.active) ...[const SizedBox(height: 18), ..._notesPanel()],
          if (_s.active) ...[
            const SizedBox(height: 22),
            OutlinedButton.icon(
              key: const Key('session_leave'),
              icon: const Icon(PIcons.close_rounded),
              label: Text(_s.isHost ? _l.sessEnd : _l.sessLeave),
              onPressed: () async {
                if (_rec.recording) await _stopRecording();
                await _s.leave();
              },
            ),
          ],
        ],
      ),
    );
  }

  Widget _banner(String text) => Container(
        margin: const EdgeInsets.only(top: 10),
        padding: const EdgeInsets.all(12),
        decoration: BoxDecoration(color: AppTheme.background, borderRadius: BorderRadius.circular(12)),
        child: Text(text, style: TextStyle(color: AppTheme.text)),
      );

  Widget _section(String title) => Padding(
        padding: const EdgeInsets.only(bottom: 8),
        child: Semantics(
          header: true,
          child: Text(title.toUpperCase(),
              style: TextStyle(color: AppTheme.textMuted, fontSize: 12, fontWeight: FontWeight.w700, letterSpacing: 0.6)),
        ),
      );

  List<Widget> _startOrJoin() => [
        _section(_l.sessHostHeader),
        TextField(
          key: const Key('session_title_field'),
          controller: _title,
          maxLength: 80,
          decoration: InputDecoration(labelText: _l.sessTitleLabel, hintText: _l.sessTitleHint),
        ),
        FilledButton.icon(
          key: const Key('session_start'),
          icon: const Icon(PIcons.people_outline_rounded),
          label: Text(_l.sessStart),
          onPressed: () => _toast(_s.start(_title.text)),
        ),
        const SizedBox(height: 22),
        _section(_l.sessJoinHeader),
        TextField(
          key: const Key('session_invite_field'),
          controller: _invite,
          decoration: InputDecoration(labelText: _l.sessInviteLabel, hintText: _l.sessInviteHint),
        ),
        TextField(
          key: const Key('session_name_field'),
          controller: _myName,
          maxLength: 60,
          decoration: InputDecoration(labelText: _l.sessYourName),
        ),
        SwitchListTile.adaptive(
          contentPadding: EdgeInsets.zero,
          value: _consent,
          onChanged: (v) => setState(() => _consent = v),
          title: Text(_l.sessConsentTitle),
          subtitle: Text(_l.sessConsentSub),
        ),
        FilledButton.tonalIcon(
          key: const Key('session_join'),
          icon: const Icon(PIcons.link_rounded),
          label: Text(_l.sessJoin),
          onPressed: _working
              ? null
              : () async {
                  setState(() => _working = true);
                  final err = await _s.join(_invite.text,
                      name: _myName.text.trim().isEmpty ? _l.sessGuest : _myName.text.trim(),
                      consentsToRecording: _consent);
                  if (mounted) setState(() => _working = false);
                  _toast(err);
                },
        ),
      ];

  List<Widget> _hostPanel() {
    final missing = _s.guestsHere.where((p) => !p.consentsToRecording).map((p) => p.name).toList();
    return [
      _section(_l.sessInviteHeader),
      Row(children: [
        Expanded(
          child: TextField(
            key: const Key('session_guest_name'),
            controller: _guestName,
            maxLength: 60,
            decoration: InputDecoration(labelText: _l.sessGuestNameLabel),
          ),
        ),
        const SizedBox(width: 8),
        FilledButton.tonal(
          key: const Key('session_make_invite'),
          onPressed: () {
            final r = _s.invite(_guestName.text);
            if (r.error != null) return _toast(r.error);
            Clipboard.setData(ClipboardData(text: r.link!));
            setState(() => _lastLink = r.link);
            _guestName.clear();
            _toast(null, _l.sessInviteCopied);
          },
          child: Text(_l.sessMakeInvite),
        ),
      ]),
      if (_lastLink != null)
        Padding(
          padding: const EdgeInsets.only(bottom: 8),
          child: Row(children: [
            Expanded(
              child: SelectableText(_lastLink!, maxLines: 2, style: TextStyle(color: AppTheme.textMuted, fontSize: 12)),
            ),
            IconButton(
              tooltip: _l.sessCopyInvite,
              icon: const Icon(PIcons.copy_rounded),
              onPressed: () => Clipboard.setData(ClipboardData(text: _lastLink!)),
            ),
          ]),
        ),
      Text(_l.sessInviteNote, style: TextStyle(color: AppTheme.textMuted, fontSize: 12)),
      const SizedBox(height: 14),
      _section(_l.sessPeopleHeader),
      if (_s.people.isEmpty) Text(_l.sessNobodyYet, style: TextStyle(color: AppTheme.textMuted)),
      for (final p in _s.people.values)
        ListTile(
          contentPadding: EdgeInsets.zero,
          leading: Icon(p.present ? PIcons.check_circle_rounded : PIcons.radio_button_unchecked_rounded,
              color: p.present ? AppTheme.primary : AppTheme.textMuted),
          title: Text(p.name),
          subtitle: Text([
            p.present ? _l.sessHere : _l.sessInvited,
            if (p.consentsToRecording) _l.sessAgreedToRecording,
          ].join(' · ')),
          trailing: IconButton(
            tooltip: _l.sessRemoveNamed(p.name),
            icon: const Icon(PIcons.remove_circle_outline),
            onPressed: () => _toast(_s.removeGuest(p.id)),
          ),
        ),
      if (missing.isNotEmpty && !_s.recording)
        Text(_l.sessWaitingConsent(missing.join(', ')), style: TextStyle(color: AppTheme.textMuted, fontSize: 12)),
    ];
  }

  List<Widget> _guestPanel() => [
        SwitchListTile.adaptive(
          contentPadding: EdgeInsets.zero,
          value: _s.people[_s.youId]?.consentsToRecording ?? false,
          onChanged: (v) async => _toast(await _s.setConsent(v)),
          title: Text(_l.sessConsentTitle),
          subtitle: Text(_l.sessConsentWithdrawSub),
        ),
      ];

  List<Widget> _recordPanel() {
    if (!ScreenRecorder.supported) {
      return [_section(_l.sessRecordHeader), Text(_l.sessRecordUnsupported, style: TextStyle(color: AppTheme.textMuted))];
    }
    // A guest's own copy would record others without the host's consent round.
    if (_s.isGuest) return const [];
    return [
      _section(_l.sessRecordHeader),
      Text(_l.sessRecordSub, style: TextStyle(color: AppTheme.textMuted, fontSize: 13, height: 1.35)),
      SwitchListTile.adaptive(
        key: const Key('session_facecam_switch'),
        contentPadding: EdgeInsets.zero,
        secondary: const Icon(PIcons.videocam_rounded),
        value: _rec.facecamOn,
        onChanged: (v) async => _toast(await _rec.setFacecam(v)),
        title: Text(_l.sessFacecam),
        subtitle: Text(_l.sessFacecamSub),
      ),
      if (_rec.facecamOn) ...[
        Row(children: [
          Expanded(
            child: Slider.adaptive(
              value: _rec.facecamSize,
              min: 96,
              max: 360,
              label: _l.sessFacecamSize,
              semanticFormatterCallback: (v) => _l.sessFacecamSizeValue(v.round()),
              onChanged: (v) => _rec.setFacecamLook(size: v),
            ),
          ),
          SegmentedButton<bool>(
            segments: [
              ButtonSegment(value: true, label: Text(_l.sessShapeRound)),
              ButtonSegment(value: false, label: Text(_l.sessShapeFrame)),
            ],
            selected: {_rec.facecamRound},
            onSelectionChanged: (s) => _rec.setFacecamLook(round: s.first),
          ),
        ]),
      ],
      SwitchListTile.adaptive(
        contentPadding: EdgeInsets.zero,
        secondary: const Icon(PIcons.record_voice_over_rounded),
        value: _rec.withMicrophone,
        onChanged: _rec.recording ? null : (v) => setState(() => _rec.withMicrophone = v),
        title: Text(_l.sessMicrophone),
      ),
      const SizedBox(height: 6),
      if (!_rec.recording)
        FilledButton.icon(
          key: const Key('session_record'),
          icon: const Icon(PIcons.videocam_rounded),
          label: Text(_s.isHost ? _l.sessRecordSession : _l.sessRecord),
          onPressed: _working ? null : _startRecording,
        )
      else
        FilledButton.icon(
          key: const Key('session_stop_record'),
          style: FilledButton.styleFrom(backgroundColor: const Color(0xFFB3261E)),
          icon: const Icon(PIcons.stop_circle_outlined),
          label: Text(_l.sessStopRecording),
          onPressed: _working ? null : _stopRecording,
        ),
      if (_rec.lastOutput != null && !_rec.recording)
        Padding(
          padding: const EdgeInsets.only(top: 8),
          child: SelectableText(_l.sessSaved(_rec.lastOutput!), style: TextStyle(color: AppTheme.textMuted, fontSize: 12)),
        ),
    ];
  }

  List<Widget> _notesPanel() => [
        _section(_l.sessNotesHeader),
        if (_s.notes.isEmpty) Text(_l.sessNoNotes, style: TextStyle(color: AppTheme.textMuted)),
        for (final n in _s.notes.reversed.take(50))
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 3),
            child: Text.rich(TextSpan(children: [
              TextSpan(text: _l.sessNoteFrom(n.fromName ?? _l.sessHost), style: const TextStyle(fontWeight: FontWeight.w700)),
              TextSpan(text: n.hand ? _l.sessRaisedHand : n.text),
            ]), style: TextStyle(color: AppTheme.text)),
          ),
        Row(children: [
          Expanded(
            child: TextField(
              key: const Key('session_note_field'),
              controller: _note,
              maxLength: 2000,
              decoration: InputDecoration(labelText: _l.sessNoteLabel),
              onSubmitted: (_) => _sendNote(),
            ),
          ),
          IconButton(tooltip: _l.sessSend, icon: const Icon(PIcons.send_rounded), onPressed: _sendNote),
          if (_s.isGuest)
            TextButton(
              key: const Key('session_raise_hand'),
              onPressed: () async => _toast(await _s.sendNote('', hand: true)),
              child: Text(_l.sessRaiseHand),
            ),
        ]),
      ];

  Future<void> _sendNote() async {
    final err = await _s.sendNote(_note.text);
    if (err == null) _note.clear();
    _toast(err);
  }
}
