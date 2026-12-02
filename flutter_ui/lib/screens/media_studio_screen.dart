import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../ffi_bridge.dart';
import '../icons/parabola_icons.dart';
import '../media/studio/slide_renderer.dart';
import '../media/studio/slide_view.dart';
import '../media/studio/studio_subjects.dart';
import '../media/studio/studio_templates.dart';
import '../services/platform_service.dart';
import '../theme.dart';

/// Media Studio: turn a chart (yours, a friend's, a celebrity's) into a
/// 9:16 slide carousel to post. Route args (optional): `caseId`, `chartId`
/// to start with that person chosen.
class MediaStudioScreen extends StatefulWidget {
  const MediaStudioScreen({super.key});

  @override
  State<MediaStudioScreen> createState() => _MediaStudioScreenState();
}

class _MediaStudioScreenState extends State<MediaStudioScreen> {
  List<StudioCandidate> _candidates = const [];
  StudioTemplate? _template;
  final List<StudioCandidate> _picked = [];
  List<StudioSubject> _subjects = const [];
  List<StudioSlide> _slides = const [];
  final Map<String, String> _editedCaptions = {};
  StudioLook _look = StudioLook.cosmic;
  bool _showBirth = false;
  bool _showTag = true;
  int _page = 0;
  bool _exporting = false;
  String? _error;
  final _pager = PageController(viewportFraction: 0.86);
  bool _argsRead = false;

  @override
  void initState() {
    super.initState();
    _candidates = listStudioCandidates();
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_argsRead) return;
    _argsRead = true;
    final args = ModalRoute.of(context)?.settings.arguments;
    if (args is Map) {
      final chartId = args['chartId'] as String?;
      final match = _candidates.where((c) => c.chartId == chartId).firstOrNull;
      if (match != null) _picked.add(match);
    }
  }

  @override
  void dispose() {
    _pager.dispose();
    super.dispose();
  }

  bool get _ready => _template != null && _picked.length >= _template!.subjects;

  void _build() {
    final t = _template;
    if (t == null || !_ready) return;
    final subjects = <StudioSubject>[];
    for (final c in _picked.take(t.subjects)) {
      final s = loadStudioSubject(c);
      if (s == null) {
        setState(() => _error = 'Couldn\'t compute ${c.name}\'s chart.');
        return;
      }
      subjects.add(s);
    }
    Map<String, dynamic>? comparison;
    if (t == StudioTemplate.us) {
      comparison = ParabolaBridge()
          .compareCharts(queryA: subjects[0].query, queryB: subjects[1].query);
    }
    setState(() {
      _error = null;
      _subjects = subjects;
      _showBirth = subjects.every((s) => s.birthDetailsShownByDefault);
      _editedCaptions.clear();
      _slides = buildSlides(t, subjects,
          showBirthDetails: _showBirth, comparison: comparison);
      _page = 0;
    });
  }

  List<StudioSlide> get _finalSlides => [
        for (final s in _slides)
          if (s.kind == SlideKind.cover && !_showBirth && s.caption.isNotEmpty &&
              _subjects.any((x) => x.birthDetails == s.caption))
            s.withCaption('')
          else if (_editedCaptions[s.id] != null)
            s.withCaption(_editedCaptions[s.id]!)
          else
            s,
      ];

  void _rebuildForBirthToggle(bool v) {
    setState(() => _showBirth = v);
    final t = _template!;
    final comparison = t == StudioTemplate.us
        ? ParabolaBridge()
            .compareCharts(queryA: _subjects[0].query, queryB: _subjects[1].query)
        : null;
    setState(() => _slides =
        buildSlides(t, _subjects, showBirthDetails: v, comparison: comparison));
  }

  Future<void> _editCaption(StudioSlide slide) async {
    final ctrl = TextEditingController(text: slide.caption);
    final out = await showDialog<String>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Edit text'),
        content: TextField(
          key: const Key('studio_caption_field'),
          controller: ctrl,
          autofocus: true,
          maxLines: 4,
          maxLength: 140,
          textCapitalization: TextCapitalization.sentences,
        ),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(ctx), child: const Text('Cancel')),
          FilledButton(
              onPressed: () => Navigator.pop(ctx, ctrl.text.trim()),
              child: const Text('Done')),
        ],
      ),
    );
    if (out != null) setState(() => _editedCaptions[slide.id] = out);
  }

  Future<void> _export() async {
    final slides = _finalSlides;
    setState(() => _exporting = true);
    try {
      final dir = await Directory(
              '${Directory.systemTemp.path}${Platform.pathSeparator}parabola_post_${DateTime.now().millisecondsSinceEpoch}')
          .create(recursive: true);
      final paths = <String>[];
      for (final (i, s) in slides.indexed) {
        final png = await renderWidgetToPng(
          StudioSlideView(
            slide: s,
            look: _look,
            wheelSubject: s.kind == SlideKind.cover && _subjects.length == 1
                ? _subjects.first
                : null,
            showTag: _showTag,
            index: i,
            count: slides.length,
          ),
          kSlideSize,
        );
        final f = File(
            '${dir.path}${Platform.pathSeparator}slide_${(i + 1).toString().padLeft(2, '0')}.png');
        await f.writeAsBytes(png, flush: true);
        paths.add(f.path);
      }
      final caption = suggestedPostCaption(_template!, _subjects, slides);
      await Clipboard.setData(ClipboardData(text: caption));
      final ok = await ParabolaPlatformService.instance.shareFiles(
        paths,
        mimeType: 'image/png',
        title: 'Share your slides',
        text: caption,
      );
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(
        content: Text(ok
            ? '${paths.length} slides ready. Post caption copied.'
            : 'Slides saved to ${dir.path}. Post caption copied.'),
      ));
    } catch (e) {
      if (mounted) setState(() => _error = 'Export failed: $e');
    } finally {
      if (mounted) setState(() => _exporting = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('Media Studio'),
        leading: _slides.isNotEmpty
            ? IconButton(
                key: const Key('studio_back_btn'),
                tooltip: 'Back',
                icon: const Icon(PIcons.arrow_back_rounded),
                onPressed: () => setState(() => _slides = const []),
              )
            : null,
      ),
      body: SafeArea(
        child: _slides.isEmpty ? _setup() : _preview(),
      ),
    );
  }

  // ── Step 1 & 2: template and people ─────────────────────────────────────

  Widget _setup() {
    final t = _template;
    return Column(
      children: [
        Expanded(
          child: ListView(
            padding: const EdgeInsets.fromLTRB(16, 12, 16, 16),
            children: [
              _stepLabel('1', 'What are you making?'),
              for (final tpl in StudioTemplate.values)
                Card(
                  key: Key('studio_template_${tpl.name}'),
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(14),
                    side: BorderSide(
                        color: t == tpl ? AppTheme.primary : AppTheme.border,
                        width: t == tpl ? 2 : 1),
                  ),
                  child: ListTile(
                    title: Text(tpl.title,
                        style: const TextStyle(fontWeight: FontWeight.w700)),
                    subtitle: Text(tpl.blurb),
                    trailing: t == tpl
                        ? Icon(PIcons.check_circle_rounded, color: AppTheme.primary)
                        : null,
                    onTap: () => setState(() {
                      _template = tpl;
                      if (_picked.length > tpl.subjects) {
                        _picked.removeRange(tpl.subjects, _picked.length);
                      }
                    }),
                  ),
                ),
              const SizedBox(height: 16),
              _stepLabel('2', t == null
                  ? 'Who is it about?'
                  : t.subjects == 2
                      ? 'Pick two people (${_picked.length}/2)'
                      : 'Who is it about?'),
              if (_candidates.isEmpty)
                Padding(
                  padding: const EdgeInsets.symmetric(vertical: 12),
                  child: Text(
                    'Save a birth chart first (yours, a friend\'s or a celebrity\'s), then come back.',
                    style: TextStyle(color: AppTheme.textMuted),
                  ),
                ),
              for (final c in _candidates) _candidateTile(c),
            ],
          ),
        ),
        if (_error != null)
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16),
            child: Text(_error!, style: TextStyle(color: AppTheme.error)),
          ),
        Padding(
          padding: const EdgeInsets.all(16),
          child: SizedBox(
            width: double.infinity,
            child: FilledButton(
              key: const Key('studio_make_btn'),
              onPressed: _ready ? _build : null,
              child: Text(_ready ? 'Make slides' : 'Choose a template and who it\'s about'),
            ),
          ),
        ),
      ],
    );
  }

  Widget _stepLabel(String n, String text) => Padding(
        padding: const EdgeInsets.only(bottom: 8),
        child: Text('$n  ·  $text',
            style: TextStyle(
                color: AppTheme.secondary,
                fontWeight: FontWeight.w700,
                fontSize: 15)),
      );

  Widget _candidateTile(StudioCandidate c) {
    final selected = _picked.contains(c);
    final max = _template?.subjects ?? 1;
    final badge = c.isSelf ? 'YOU' : (c.isCelebrity ? 'CELEBRITY' : null);
    return CheckboxListTile.adaptive(
      key: Key('studio_person_${c.chartId}'),
      contentPadding: EdgeInsets.zero,
      value: selected,
      title: Row(
        children: [
          Flexible(child: Text(c.name, overflow: TextOverflow.ellipsis)),
          if (badge != null) ...[
            const SizedBox(width: 8),
            Text(badge,
                style: TextStyle(
                    fontSize: 11,
                    fontWeight: FontWeight.w800,
                    color: c.isCelebrity ? AppTheme.gold : AppTheme.primaryText)),
          ],
        ],
      ),
      subtitle: c.name == c.caseTitle ? null : Text(c.caseTitle),
      onChanged: (v) => setState(() {
        if (v == true) {
          if (max == 1) _picked.clear();
          if (_picked.length >= max) _picked.removeAt(0);
          _picked.add(c);
        } else {
          _picked.remove(c);
        }
      }),
    );
  }

  // ── Step 3: preview, edit, share ────────────────────────────────────────

  Widget _preview() {
    final slides = _finalSlides;
    final current = slides[_page.clamp(0, slides.length - 1)];
    final birthToggleMatters = _template != StudioTemplate.us;
    return Column(
      children: [
        Expanded(
          child: PageView.builder(
            key: const Key('studio_pager'),
            controller: _pager,
            itemCount: slides.length,
            onPageChanged: (i) => setState(() => _page = i),
            itemBuilder: (_, i) => Padding(
              padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 12),
              child: Semantics(
                label: 'Slide ${i + 1} of ${slides.length}: ${slides[i].altText}',
                child: ClipRRect(
                  borderRadius: BorderRadius.circular(18),
                  child: StudioSlideView(
                    slide: slides[i],
                    look: _look,
                    wheelSubject: slides[i].kind == SlideKind.cover &&
                            _subjects.length == 1
                        ? _subjects.first
                        : null,
                    showTag: _showTag,
                    index: i,
                    count: slides.length,
                  ),
                ),
              ),
            ),
          ),
        ),
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 0, 16, 4),
          child: Wrap(
            spacing: 8,
            runSpacing: 4,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              for (final l in StudioLook.values)
                ChoiceChip(
                  key: Key('studio_look_${l.name}'),
                  label: Text(l.label),
                  selected: _look == l,
                  onSelected: (_) => setState(() => _look = l),
                ),
              if (current.kind != SlideKind.cover || current.caption.isNotEmpty)
                ActionChip(
                  key: const Key('studio_edit_text_btn'),
                  avatar: const Icon(PIcons.edit_outlined, size: 16),
                  label: const Text('Edit text'),
                  onPressed: () => _editCaption(current),
                ),
            ],
          ),
        ),
        if (birthToggleMatters)
          SwitchListTile.adaptive(
            key: const Key('studio_birth_switch'),
            dense: true,
            contentPadding: const EdgeInsets.symmetric(horizontal: 16),
            title: const Text('Show birth date, time & place'),
            subtitle: Text(_subjects.any((s) => !s.isCelebrity)
                ? 'Off by default to protect privacy'
                : 'Public for celebrities'),
            value: _showBirth,
            onChanged: _rebuildForBirthToggle,
          ),
        SwitchListTile.adaptive(
          key: const Key('studio_tag_switch'),
          dense: true,
          contentPadding: const EdgeInsets.symmetric(horizontal: 16),
          title: const Text('Add a small PARABOLA tag'),
          value: _showTag,
          onChanged: (v) => setState(() => _showTag = v),
        ),
        if (_error != null)
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16),
            child: Text(_error!, style: TextStyle(color: AppTheme.error)),
          ),
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 4, 16, 16),
          child: SizedBox(
            width: double.infinity,
            child: FilledButton.icon(
              key: const Key('studio_share_btn'),
              onPressed: _exporting ? null : _export,
              icon: _exporting
                  ? const SizedBox(
                      width: 16,
                      height: 16,
                      child: CircularProgressIndicator.adaptive(strokeWidth: 2))
                  : const Icon(PIcons.ios_share_rounded),
              label: Text(_exporting
                  ? 'Making images…'
                  : 'Share ${slides.length} slides'),
            ),
          ),
        ),
      ],
    );
  }
}
