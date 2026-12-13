import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../ffi_bridge.dart';
import '../services/platform_service.dart';
import '../theme.dart';
import '../icons/parabola_icons.dart';

/// Opens the QR / Share Code importer sheet. Returns the imported/updated
/// `InvestigationCase` map when confirmed, or `null` if cancelled.
Future<Map<String, dynamic>?> showQrImportSheet(
  BuildContext context, {
  String? targetCaseId,
  String? targetCaseTitle,
  List<String>? initialPayloads,
}) {
  return showModalBottomSheet<Map<String, dynamic>?>(
    context: context,
    isScrollControlled: true,
    useSafeArea: true,
    backgroundColor: AppTheme.surface,
    shape: const RoundedRectangleBorder(
      borderRadius: BorderRadius.vertical(top: Radius.circular(22)),
    ),
    builder: (ctx) => _QrImportSheetContent(
      targetCaseId: targetCaseId,
      targetCaseTitle: targetCaseTitle,
      initialPayloads: initialPayloads,
    ),
  );
}

class _QrImportSheetContent extends StatefulWidget {
  final String? targetCaseId;
  final String? targetCaseTitle;
  final List<String>? initialPayloads;

  const _QrImportSheetContent({
    this.targetCaseId,
    this.targetCaseTitle,
    this.initialPayloads,
  });

  @override
  State<_QrImportSheetContent> createState() => _QrImportSheetContentState();
}

class _QrImportSheetContentState extends State<_QrImportSheetContent> {
  final TextEditingController _uriCtrl = TextEditingController();
  final List<String> _accumulatedPayloads = [];
  Map<String, dynamic>? _inspection;
  String? _error;
  bool _busy = false;

  @override
  void initState() {
    super.initState();
    if (widget.initialPayloads != null && widget.initialPayloads!.isNotEmpty) {
      _addPayloads(widget.initialPayloads!);
    }
  }

  @override
  void dispose() {
    _uriCtrl.dispose();
    super.dispose();
  }

  void _addPayloads(List<String> items) {
    final incoming = items
        .map((s) => s.trim())
        .where((s) => s.isNotEmpty)
        .toList();
    if (incoming.isEmpty) return;

    for (final s in incoming) {
      if (!_accumulatedPayloads.contains(s)) {
        _accumulatedPayloads.add(s);
      }
    }
    _uriCtrl.text = _accumulatedPayloads.join('\n');
    _inspectCurrent();
  }

  void _inspectTextField() {
    final trimmed = _uriCtrl.text.trim();
    if (trimmed.startsWith('{')) {
      _accumulatedPayloads
        ..clear()
        ..add(trimmed);
      _inspectCurrent();
      return;
    }
    final lines = trimmed
        .split(RegExp(r'\s+'))
        .map((s) => s.trim())
        .where((s) => s.isNotEmpty)
        .toList();
    _accumulatedPayloads
      ..clear()
      ..addAll(lines);
    _inspectCurrent();
  }

  void _inspectCurrent() {
    if (_accumulatedPayloads.isEmpty) {
      setState(() {
        _inspection = null;
        _error = null;
      });
      return;
    }
    if (!ParabolaBridge.isAvailable) {
      setState(() {
        _inspection = null;
        _error = 'PARABOLA native core unavailable.';
      });
      return;
    }
    final res = ParabolaBridge().inspectSharePayloadDetailed(_accumulatedPayloads);
    setState(() {
      _inspection = res.inspection;
      _error = res.error;
    });
  }

  Future<void> _scanWithCamera() async {
    setState(() => _busy = true);
    try {
      final res = await ParabolaPlatformService.instance.scanQrCode();
      if (!mounted || res == null) return;
      if (res.error != null && res.payloads.isEmpty) {
        setState(() => _error = res.error);
        return;
      }
      if (res.payloads.isNotEmpty) {
        _addPayloads(res.payloads);
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _pickQrImage() async {
    setState(() => _busy = true);
    try {
      final res = await ParabolaPlatformService.instance.pickAndDecodeQrImage();
      if (!mounted) return;
      if (res.error != null && res.payloads.isEmpty) {
        setState(() => _error = res.error);
        return;
      }
      if (res.payloads.isNotEmpty) {
        _addPayloads(res.payloads);
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _pickBundleFile() async {
    setState(() => _busy = true);
    try {
      final picked = await ParabolaPlatformService.instance.pickMediaFiles(
        allowMultiple: false,
      );
      if (!mounted || picked.isEmpty) return;
      final file = picked.first;
      try {
        final rawText = await File(file.path).readAsString();
        if (mounted && rawText.trim().isNotEmpty) {
          _addPayloads([rawText.trim()]);
        } else if (mounted) {
          setState(() => _error = 'Selected .parabola bundle file is empty.');
        }
      } catch (e) {
        if (mounted) {
          setState(() => _error = 'Failed to read "${file.name}": $e');
        }
      } finally {
        await ParabolaPlatformService.instance.safeDeleteTempFile(file);
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _pasteClipboard() async {
    final data = await Clipboard.getData(Clipboard.kTextPlain);
    final txt = data?.text?.trim() ?? '';
    if (txt.isEmpty) {
      setState(() => _error = 'Clipboard is empty.');
      return;
    }
    _addPayloads([txt]);
  }

  void _importNow() {
    if (_accumulatedPayloads.isEmpty || !ParabolaBridge.isAvailable) return;
    final res = ParabolaBridge().importSharePayloadDetailed(
      payloads: _accumulatedPayloads,
      targetCaseId: widget.targetCaseId,
    );
    if (res.caseData != null) {
      Navigator.pop(context, res.caseData);
    } else {
      setState(() => _error = res.error ?? 'Import failed.');
    }
  }

  @override
  Widget build(BuildContext context) {
    final insp = _inspection;
    final status = insp?['status'] as String?;
    final isReady = status == 'ready';
    final isIncomplete = status == 'incomplete';
    final canImportIntoTarget = widget.targetCaseId != null &&
        (insp?['kind'] as String?) == 'chart';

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
              Icon(PIcons.qr_code_scanner_rounded,
                  color: AppTheme.secondary, size: 22),
              const SizedBox(width: 10),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'IMPORT CHART OR CASE QR',
                      style: TextStyle(
                        color: AppTheme.text,
                        fontSize: 15,
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                    Text(
                      widget.targetCaseTitle != null
                          ? 'Charts import into "${widget.targetCaseTitle}"; full cases open a new Vault case'
                          : 'Scan with camera, pick a QR screenshot, or paste a parabola:// link',
                      style: TextStyle(
                          color: AppTheme.textMuted, fontSize: 11),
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
          const SizedBox(height: 14),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              if (ParabolaPlatformService.instance.supportsLiveCameraScanner)
                ElevatedButton.icon(
                  onPressed: _busy ? null : _scanWithCamera,
                  icon: const Icon(PIcons.photo_camera_outlined, size: 17),
                  label: const Text('Scan Camera QR'),
                ),
              OutlinedButton.icon(
                onPressed: _busy ? null : _pickQrImage,
                icon: const Icon(PIcons.image_search_outlined, size: 17),
                label: const Text('Pick QR Image'),
                style: OutlinedButton.styleFrom(
                  foregroundColor: AppTheme.secondary,
                  side: BorderSide(color: AppTheme.secondary.withValues(alpha: 0.5)),
                ),
              ),
              OutlinedButton.icon(
                key: const Key('import_pick_bundle_btn'),
                onPressed: _busy ? null : _pickBundleFile,
                icon: const Icon(PIcons.folder_open_rounded, size: 17),
                label: const Text('Open .parabola File'),
                style: OutlinedButton.styleFrom(
                  foregroundColor: AppTheme.gold,
                  side: BorderSide(color: AppTheme.gold.withValues(alpha: 0.5)),
                ),
              ),
              OutlinedButton.icon(
                onPressed: _busy ? null : _pasteClipboard,
                icon: const Icon(PIcons.content_paste_rounded, size: 16),
                label: const Text('Paste'),
                style: OutlinedButton.styleFrom(
                  foregroundColor: AppTheme.text,
                  side: BorderSide(color: AppTheme.border),
                ),
              ),
            ],
          ),
          const SizedBox(height: 12),
          TextField(
            controller: _uriCtrl,
            maxLines: 3,
            minLines: 2,
            onChanged: (_) => _inspectTextField(),
            style: TextStyle(
              color: AppTheme.text,
              fontSize: 11,
              fontFamily: 'monospace',
            ),
            decoration: InputDecoration(
              labelText: 'parabola://v1/... Share URI(s)',
              hintText: 'parabola://v1/s/...',
              suffixIcon: IconButton(
                tooltip: 'Verify Payload',
                icon: Icon(PIcons.verified_outlined,
                    color: AppTheme.secondary, size: 19),
                onPressed: _inspectTextField,
              ),
            ),
          ),
          if (_error != null) ...[
            const SizedBox(height: 12),
            Container(
              padding: const EdgeInsets.all(12),
              decoration: BoxDecoration(
                color: AppTheme.error.withValues(alpha: 0.12),
                borderRadius: BorderRadius.circular(10),
                border: Border.all(color: AppTheme.error.withValues(alpha: 0.45)),
              ),
              child: Text(
                _error!,
                style: TextStyle(color: AppTheme.error, fontSize: 12),
              ),
            ),
          ],
          if (isIncomplete) ...[
            const SizedBox(height: 12),
            Container(
              padding: const EdgeInsets.all(12),
              decoration: BoxDecoration(
                color: AppTheme.warning.withValues(alpha: 0.12),
                borderRadius: BorderRadius.circular(12),
                border: Border.all(color: AppTheme.warning.withValues(alpha: 0.45)),
              ),
              child: Text(
                'Multipart QR in progress (${(insp!['receivedParts'] as List?)?.length ?? 0} of ${insp['totalParts'] ?? 0} frames, hash ${insp['hash8']}). Add or scan remaining frames.',
                style: TextStyle(color: AppTheme.warning, fontSize: 12),
              ),
            ),
          ],
          if (isReady) ...[
            const SizedBox(height: 12),
            _buildReadyPreviewCard(insp!),
          ],
          const SizedBox(height: 16),
          SizedBox(
            width: double.infinity,
            child: Wrap(
              alignment: WrapAlignment.spaceBetween,
              crossAxisAlignment: WrapCrossAlignment.center,
              spacing: 8,
              runSpacing: 8,
              children: [
                TextButton(
                  onPressed: () => Navigator.pop(context),
                  child: Text('Cancel',
                      style: TextStyle(color: AppTheme.textMuted)),
                ),
                ElevatedButton.icon(
                  onPressed: isReady ? _importNow : null,
                  icon: const Icon(PIcons.download_done_rounded, size: 18),
                  label: Text(
                    canImportIntoTarget
                        ? 'ADD CHART TO CASE'
                        : 'IMPORT TO CASE VAULT',
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildReadyPreviewCard(Map<String, dynamic> insp) {
    final kind = ((insp['kind'] as String?) ?? 'chart').toUpperCase();
    final hash8 = (insp['hash8'] as String?) ?? '';
    final title = (insp['title'] as String?) ?? 'Shared Item';
    final subtitle = (insp['subtitle'] as String?) ?? '';
    final preview = ((insp['chartsPreview'] as List?) ?? const [])
        .map((e) => e.toString())
        .toList();
    final noteCount = (insp['noteCount'] as num?)?.toInt() ?? 0;
    final zrCount = (insp['zrCount'] as num?)?.toInt() ?? 0;
    final omittedMedia = (insp['omittedMediaCount'] as num?)?.toInt() ?? 0;

    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: AppTheme.surfaceHighlight,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: AppTheme.success.withValues(alpha: 0.5)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Wrap(
            spacing: 8,
            runSpacing: 6,
            children: [
              _badge('✓ BLAKE3 VERIFIED ($hash8)', AppTheme.success),
              _badge(kind, AppTheme.primary),
            ],
          ),
          const SizedBox(height: 8),
          Text(
            title,
            style: TextStyle(
              color: AppTheme.text,
              fontSize: 16,
              fontWeight: FontWeight.w800,
            ),
          ),
          if (subtitle.isNotEmpty) ...[
            const SizedBox(height: 2),
            Text(
              subtitle,
              style: TextStyle(color: AppTheme.textMuted, fontSize: 12),
            ),
          ],
          if (preview.isNotEmpty) ...[
            const SizedBox(height: 8),
            for (final line in preview.take(5))
              Padding(
                padding: const EdgeInsets.only(bottom: 2),
                child: Text(
                  '• $line',
                  style: TextStyle(
                      color: AppTheme.secondary, fontSize: 11),
                ),
              ),
          ],
          if (noteCount > 0 || zrCount > 0 || omittedMedia > 0) ...[
            const SizedBox(height: 6),
            Text(
              [
                if (noteCount > 0) '$noteCount note(s)',
                if (zrCount > 0) '$zrCount ZR page(s)',
                if (omittedMedia > 0)
                  '$omittedMedia media file(s) not included in QR',
              ].join(' • '),
              style: TextStyle(color: AppTheme.textMuted, fontSize: 11),
            ),
          ],
        ],
      ),
    );
  }

  Widget _badge(String text, Color color) => Container(
        padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2),
        decoration: BoxDecoration(
          color: color.withValues(alpha: 0.16),
          borderRadius: BorderRadius.circular(6),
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
