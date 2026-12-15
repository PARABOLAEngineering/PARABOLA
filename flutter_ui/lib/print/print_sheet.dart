import 'dart:async';
import 'dart:io';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart' show RenderRepaintBoundary;

import '../accessibility/astro_semantics.dart';
import '../icons/parabola_icons.dart';
import '../l10n/parabola_l10n.dart';
import '../services/platform_service.dart';
import '../theme.dart';
import '../utils/civil_time.dart';
import 'print_document.dart';
import 'print_jobs.dart' show imageFigure;

/// Builds what to print. Called when the sheet opens, so it sees the screen as
/// it is at that moment.
typedef PrintJobBuilder = FutureOr<PrintJob?> Function(AppLocalizations l10n);

/// The printable screens on display, newest last.
final _printables = <_PrintScopeState>[];

/// Makes what is on screen printable with Ctrl/Cmd+P and File ▸ Print.
class PrintScope extends StatefulWidget {
  final PrintJobBuilder job;
  final Widget child;
  const PrintScope({super.key, required this.job, required this.child});

  @override
  State<PrintScope> createState() => _PrintScopeState();
}

class _PrintScopeState extends State<PrintScope> {
  // In the route on top, and not in a background tab.
  bool get _onScreen =>
      mounted && (ModalRoute.of(context)?.isCurrent ?? true) && TickerMode.valuesOf(context).enabled;

  @override
  void initState() {
    super.initState();
    _printables.add(this);
  }

  @override
  void dispose() {
    _printables.remove(this);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => widget.child;
}

/// Around the whole app, so any screen can be printed as it looks.
final screenPictureKey = GlobalKey();

Future<PrintJob?> _screenPictureJob(AppLocalizations l) async {
  final box = screenPictureKey.currentContext?.findRenderObject();
  if (box is! RenderRepaintBoundary) return null;
  final image = await box.toImage(pixelRatio: 3);
  return PrintJob(
    title: l.printScreenPicture,
    landscape: image.width > image.height,
    sections: [
      PrintSection(l.printScreenPicture, [imageFigure(image, label: l.printScreenPicture, maxHeight: 1)]),
    ],
  );
}

/// Prints whatever the current screen offers; a screen with no document of its
/// own prints as a picture.
void printCurrentScreen(BuildContext context) {
  final top = _printables.where((p) => p._onScreen).lastOrNull;
  if (top != null) {
    showPrintSheet(top.context, top.widget.job);
    return;
  }
  if (PrintPreviewScreen._open) return;
  showPrintSheet(context, _screenPictureJob);
}

/// An app-bar print button; its screen also answers to Ctrl/Cmd+P.
class PrintButton extends StatelessWidget {
  final PrintJobBuilder job;
  final Color? color;
  final double size;
  const PrintButton({super.key, required this.job, this.color, this.size = 18});

  @override
  Widget build(BuildContext context) => PrintScope(
        job: job,
        child: IconButton(
          tooltip: l10nOf(context).printAction,
          visualDensity: AppDensity.compact,
          icon: Icon(PIcons.print_rounded, size: size, color: color ?? AppTheme.secondary),
          onPressed: () => showPrintSheet(context, job),
        ),
      );
}

/// Opens the print preview for [build]'s document.
Future<void> showPrintSheet(BuildContext context, PrintJobBuilder build) async {
  final l10n = l10nOf(context);
  PrintJob? job;
  Object? error;
  // Large documents (a whole case) take a moment to gather.
  final busy = Timer(const Duration(milliseconds: 250), () {
    if (context.mounted) {
      ScaffoldMessenger.maybeOf(context)?.showSnackBar(
          SnackBar(content: Text(l10n.printPreparing), duration: const Duration(seconds: 20)));
    }
  });
  try {
    job = await build(l10n);
  } catch (e) {
    error = e is StateError ? e.message : e;
  }
  busy.cancel();
  if (!context.mounted) return;
  ScaffoldMessenger.maybeOf(context)?.hideCurrentSnackBar();
  if (job == null || job.sections.every((s) => s.blocks.isEmpty)) {
    final msg = error == null ? l10n.printNothingHere : l10n.printFailed('$error');
    ScaffoldMessenger.maybeOf(context)?.showSnackBar(SnackBar(content: Text(msg)));
    announceForAccessibility(context, msg);
    return;
  }
  PrintPreviewScreen._open = true;
  try {
    await Navigator.of(context, rootNavigator: true).push(
      MaterialPageRoute<void>(fullscreenDialog: true, builder: (_) => PrintPreviewScreen(job: job!)),
    );
  } finally {
    PrintPreviewScreen._open = false;
  }
}

PrintPaper? _lastPaper; // kept while the app runs, so a second print needs no setup
bool _lastGray = false;

class PrintPreviewScreen extends StatefulWidget {
  final PrintJob job;
  const PrintPreviewScreen({super.key, required this.job});

  static bool _open = false;

  @override
  State<PrintPreviewScreen> createState() => _PrintPreviewScreenState();
}

class _PrintPreviewScreenState extends State<PrintPreviewScreen> {
  late PrintPaper _paper =
      _lastPaper ?? PrintPaper.forCountry(WidgetsBinding.instance.platformDispatcher.locale.countryCode);
  late bool _landscape = widget.job.landscape;
  bool _gray = _lastGray;
  late final Set<int> _sections = {
    for (final (i, s) in widget.job.sections.indexed)
      if (s.included && s.blocks.isNotEmpty) i,
  };
  late PrintLayout _layout;
  final _printed = DateTime.now();
  int? _rendering; // pages done, while a PDF is being made

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _relayout();
  }

  void _relayout() {
    final l10n = l10nOf(context);
    final date = formatCivilDate(_printed, context: context, weekday: false);
    _layout = PrintLayout(
      job: widget.job,
      paper: _paper,
      landscape: _landscape,
      sections: _sections,
      direction: Directionality.of(context),
      footer: (page, pages) => l10n.printFooter(date, page, pages),
    );
  }

  void _change(VoidCallback change) => setState(() {
        change();
        _lastPaper = _paper;
        _lastGray = _gray;
        _relayout();
      });

  void _say(String msg) {
    ScaffoldMessenger.maybeOf(context)?.showSnackBar(SnackBar(content: Text(msg)));
    announceForAccessibility(context, msg);
  }

  /// Makes the PDF and hands its path to [use], then says what [use] returns.
  Future<void> _withPdf(Future<String?> Function(AppLocalizations l10n, String path) use) async {
    final l10n = l10nOf(context);
    final language = Localizations.maybeLocaleOf(context)?.toLanguageTag();
    setState(() => _rendering = 0);
    try {
      final bytes = await _layout.toPdf(
        gray: _gray,
        language: language,
        onProgress: (n) {
          if (mounted) setState(() => _rendering = n);
        },
        cancelled: () => !mounted,
      );
      if (bytes == null || !mounted) return;
      final dir = await Directory.systemTemp.createTemp('parabola_print_');
      final file = File('${dir.path}${Platform.pathSeparator}${widget.job.fileName}.pdf');
      await file.writeAsBytes(bytes, flush: true);
      final said = await use(l10n, file.path);
      if (mounted && said != null) _say(said);
    } catch (e) {
      if (mounted) _say(l10n.printFailed('$e'));
    } finally {
      if (mounted) setState(() => _rendering = null);
    }
  }

  ParabolaPlatformService get _platform => ParabolaPlatformService.instance;

  void _print() => _withPdf((l10n, path) async => switch (await _platform.printPdf(path, title: widget.job.title)) {
        PrintOutcome.dialog => null,
        PrintOutcome.viewer => l10n.printOpenedInViewer,
        PrintOutcome.unavailable => l10n.printUnavailable,
      });

  void _save() => _withPdf((l10n, path) async {
        final to = await _platform.saveBackupDocument(
          sourcePath: path,
          suggestedName: '${widget.job.fileName}.pdf',
          mimeType: 'application/pdf',
        );
        return to == null ? null : l10n.printSaved(to);
      });

  void _share() => _withPdf((l10n, path) async =>
      await _platform.shareFile(path, mimeType: 'application/pdf', title: widget.job.title)
          ? null
          : l10n.shellShareUnavailable);

  @override
  Widget build(BuildContext context) {
    final l10n = l10nOf(context);
    final busy = _rendering != null;
    final empty = _sections.isEmpty;
    final wide = MediaQuery.sizeOf(context).width >= 820;
    final options = _options(l10n);
    final preview = _preview(l10n);
    return Scaffold(
      key: const Key('print_preview_screen'),
      backgroundColor: AppTheme.background,
      appBar: AppBar(
        backgroundColor: AppTheme.appBarSurface,
        title: Text(l10n.printTitle, maxLines: 1, overflow: TextOverflow.ellipsis),
        actions: [
          IconButton(
            key: const Key('print_save_pdf_btn'),
            tooltip: l10n.printSavePdf,
            icon: Icon(PIcons.save_alt_rounded, color: AppTheme.secondary),
            onPressed: busy || empty ? null : _save,
          ),
          IconButton(
            key: const Key('print_share_btn'),
            tooltip: l10n.shellShare,
            icon: Icon(PIcons.ios_share_rounded, color: AppTheme.secondary),
            onPressed: busy || empty ? null : _share,
          ),
          Padding(
            padding: const EdgeInsetsDirectional.only(start: 4, end: 12),
            child: FilledButton.icon(
              key: const Key('print_now_btn'),
              onPressed: busy || empty ? null : _print,
              icon: const Icon(PIcons.print_rounded, size: 18),
              label: Text(l10n.printAction),
            ),
          ),
        ],
      ),
      body: SafeArea(
        child: Column(
          children: [
            if (busy)
              Semantics(
                liveRegion: true,
                label: l10n.printPreparingPages(_rendering!, _layout.pageCount),
                child: LinearProgressIndicator(value: _rendering! / math.max(1, _layout.pageCount)),
              ),
            Expanded(
              child: wide
                  ? Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                      SizedBox(
                        width: 280,
                        child: SingleChildScrollView(padding: const EdgeInsets.all(16), child: options),
                      ),
                      VerticalDivider(width: 1, color: AppTheme.border),
                      Expanded(child: preview),
                    ])
                  : Column(children: [
                      ConstrainedBox(
                        constraints: BoxConstraints(maxHeight: MediaQuery.sizeOf(context).height * 0.36),
                        child: SingleChildScrollView(
                            padding: const EdgeInsets.fromLTRB(16, 10, 16, 10), child: options),
                      ),
                      Divider(height: 1, color: AppTheme.border),
                      Expanded(child: preview),
                    ]),
            ),
          ],
        ),
      ),
    );
  }

  Widget _options(AppLocalizations l10n) {
    final busy = _rendering != null;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(children: [
          Expanded(
            child: DropdownButtonFormField<PrintPaper>(
              key: const Key('print_paper'),
              initialValue: _paper,
              isExpanded: true,
              dropdownColor: AppTheme.surface,
              decoration: InputDecoration(labelText: l10n.printPaper, isDense: true),
              items: [for (final p in PrintPaper.values) DropdownMenuItem(value: p, child: Text(p.label))],
              onChanged: busy ? null : (p) => _change(() => _paper = p!),
            ),
          ),
          const SizedBox(width: 12),
          SegmentedButton<bool>(
            key: const Key('print_orientation'),
            showSelectedIcon: false,
            segments: [
              ButtonSegment(
                value: false,
                tooltip: l10n.printPortrait,
                icon: Icon(PIcons.crop_portrait, semanticLabel: l10n.printPortrait),
              ),
              ButtonSegment(
                value: true,
                tooltip: l10n.printLandscape,
                icon: Icon(PIcons.crop_landscape, semanticLabel: l10n.printLandscape),
              ),
            ],
            selected: {_landscape},
            onSelectionChanged: busy ? null : (v) => _change(() => _landscape = v.first),
          ),
        ]),
        SwitchListTile.adaptive(
          key: const Key('print_gray'),
          contentPadding: EdgeInsets.zero,
          dense: true,
          title: Text(l10n.printBlackAndWhite, style: TextStyle(color: AppTheme.text)),
          value: _gray,
          onChanged: busy ? null : (v) => _change(() => _gray = v),
        ),
        if (widget.job.sections.where((s) => s.blocks.isNotEmpty).length > 1) ...[
          const SizedBox(height: 4),
          Text(l10n.printInclude,
              style: TextStyle(color: AppTheme.textMuted, fontSize: 12, fontWeight: FontWeight.w700)),
          const SizedBox(height: 6),
          Wrap(
            spacing: 8,
            runSpacing: 6,
            children: [
              for (final (i, s) in widget.job.sections.indexed)
                if (s.blocks.isNotEmpty)
                  FilterChip(
                    key: Key('print_section_$i'),
                    label: Text(s.label),
                    selected: _sections.contains(i),
                    onSelected:
                        busy ? null : (on) => _change(() => on ? _sections.add(i) : _sections.remove(i)),
                  ),
            ],
          ),
        ],
      ],
    );
  }

  Widget _preview(AppLocalizations l10n) {
    if (_sections.isEmpty) {
      return Center(child: Text(l10n.printNothingIncluded, style: TextStyle(color: AppTheme.textMuted)));
    }
    final layout = _layout;
    return LayoutBuilder(builder: (context, box) {
      final w = math.min(box.maxWidth - 32, _landscape ? 900.0 : 640.0);
      final scale = w / layout.pageSize.width;
      return ListView.builder(
        key: const Key('print_preview_pages'),
        padding: const EdgeInsets.all(16),
        itemCount: layout.pageCount,
        itemBuilder: (_, i) {
          Widget page = CustomPaint(
            size: Size(w, layout.pageSize.height * scale),
            painter: _PagePainter(layout, i, scale),
          );
          if (_gray) {
            page = ColorFiltered(
              colorFilter: const ColorFilter.matrix(<double>[
                0.299, 0.587, 0.114, 0, 0, //
                0.299, 0.587, 0.114, 0, 0, //
                0.299, 0.587, 0.114, 0, 0, //
                0, 0, 0, 1, 0,
              ]),
              child: page,
            );
          }
          return Padding(
            padding: const EdgeInsets.only(bottom: 16),
            child: Center(
              child: Semantics(
                image: true,
                label: [l10n.printPageOf(i + 1, layout.pageCount), layout.spokenPage(i)].join('. '),
                child: DecoratedBox(
                  decoration: BoxDecoration(
                    color: Colors.white,
                    border: Border.all(color: AppTheme.border),
                    boxShadow: AppTheme.shadowSoft,
                  ),
                  child: RepaintBoundary(child: page),
                ),
              ),
            ),
          );
        },
      );
    });
  }
}

class _PagePainter extends CustomPainter {
  final PrintLayout layout;
  final int page;
  final double scale;
  const _PagePainter(this.layout, this.page, this.scale);

  @override
  void paint(Canvas canvas, Size size) {
    canvas.clipRect(Offset.zero & size);
    canvas.scale(scale);
    layout.paintPage(canvas, page);
  }

  @override
  bool shouldRepaint(_PagePainter old) =>
      old.layout != layout || old.page != page || old.scale != scale;
}
