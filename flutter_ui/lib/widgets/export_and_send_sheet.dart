import 'dart:convert';
import 'dart:io';

import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';

import '../ffi_bridge.dart';
import '../l10n/parabola_l10n.dart';
import '../print/print_sheet.dart';
import '../services/cloud_backup_service.dart';
import '../services/lan_sync_service.dart';
import '../services/platform_service.dart';
import '../theme.dart';
import '../icons/parabola_icons.dart';

/// Opens the unified Multi-Format Export, Google Drive Upload & Paired LAN
/// Device Handoff sheet for any chart, Case, calculation, ZR, ACG, ephemeris,
/// Arabic Parts, or Fixed Stars view.
Future<void> showExportAndSendSheet(
  BuildContext context, {
  required String artifactKind,
  required String title,
  String? caseId,
  String? itemId,
  double? jdUt,
  double? lat,
  double? lon,
  String? hsys,
  int? siderealAyanamsa,
  int? year,
  int? lotIndex,
  String? vargaDivision,
  Map<String, dynamic>? chartInput,
  Map<String, dynamic>? calculationRecord,
  PrintJobBuilder? printJob,
}) {
  return showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    backgroundColor: AppTheme.surface,
    shape: const RoundedRectangleBorder(
      borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
    ),
    builder: (_) => ExportAndSendSheet(
      // The preview opens from the screen underneath, after this sheet closes.
      onPrint: printJob == null
          ? null
          : () {
              Navigator.pop(context);
              showPrintSheet(context, printJob);
            },
      artifactKind: artifactKind,
      title: title,
      caseId: caseId,
      itemId: itemId,
      jdUt: jdUt,
      lat: lat,
      lon: lon,
      hsys: hsys,
      siderealAyanamsa: siderealAyanamsa,
      year: year,
      lotIndex: lotIndex,
      vargaDivision: vargaDivision,
      chartInput: chartInput,
      calculationRecord: calculationRecord,
    ),
  );
}

List<({String id, String label})> formatsForArtifactKind(
  String kind, {
  bool hasCaseId = false,
}) {
  switch (kind.toLowerCase()) {
    case 'case':
      return const [
        (id: 'parabola', label: '.parabola'),
        (id: 'json', label: 'JSON'),
        (id: 'md', label: 'Markdown'),
        (id: 'html', label: 'HTML'),
      ];
    case 'calculation':
      return const [
        (id: 'pcalc', label: '.pcalc.json'),
        (id: 'csv', label: 'CSV'),
        (id: 'md', label: 'Markdown'),
        (id: 'html', label: 'HTML'),
        (id: 'json', label: 'JSON'),
        (id: 'txt', label: 'Text'),
      ];
    case 'chart':
      return [
        const (id: 'md', label: 'Markdown'),
        const (id: 'csv', label: 'CSV'),
        const (id: 'json', label: 'JSON'),
        const (id: 'txt', label: 'Text'),
        const (id: 'html', label: 'HTML'),
        if (hasCaseId) const (id: 'parabola', label: '.parabola'),
      ];
    default:
      return const [
        (id: 'md', label: 'Markdown'),
        (id: 'csv', label: 'CSV'),
        (id: 'json', label: 'JSON'),
        (id: 'txt', label: 'Text'),
        (id: 'html', label: 'HTML'),
      ];
  }
}

class ExportAndSendSheet extends StatefulWidget {
  final String artifactKind;
  final String title;
  final String? caseId;
  final String? itemId;
  final double? jdUt;
  final double? lat;
  final double? lon;
  final String? hsys;
  final int? siderealAyanamsa;
  final int? year;
  final int? lotIndex;
  final String? vargaDivision;
  final Map<String, dynamic>? chartInput;
  final Map<String, dynamic>? calculationRecord;

  /// Opens the print preview; null hides the button.
  final VoidCallback? onPrint;

  const ExportAndSendSheet({
    super.key,
    this.onPrint,
    required this.artifactKind,
    required this.title,
    this.caseId,
    this.itemId,
    this.jdUt,
    this.lat,
    this.lon,
    this.hsys,
    this.siderealAyanamsa,
    this.year,
    this.lotIndex,
    this.vargaDivision,
    this.chartInput,
    this.calculationRecord,
  });

  @override
  State<ExportAndSendSheet> createState() => _ExportAndSendSheetState();
}

class _ExportAndSendSheetState extends State<ExportAndSendSheet> {
  late final List<({String id, String label})> _formats;
  late String _selectedFormat;
  Map<String, dynamic>? _exported;
  bool _generating = false;
  bool _busyAction = false;
  String? _statusMessage;
  String? _error;

  List<Map<String, dynamic>> _peers = const [];
  String? _selectedPeerId;
  bool _openImmediately = true;

  @override
  void initState() {
    super.initState();
    _formats = formatsForArtifactKind(
      widget.artifactKind,
      hasCaseId: widget.caseId != null && widget.caseId!.isNotEmpty,
    );
    _selectedFormat = _formats.first.id;
    _loadPeers();
    _generateDocument();
  }

  void _loadPeers() {
    try {
      final list = LanSyncService.instance.peers;
      setState(() {
        _peers = list;
        if (_peers.isNotEmpty) {
          _selectedPeerId ??= _peers.first['peerId'] as String?;
        }
      });
    } catch (_) {}
  }

  Future<void> _generateDocument({String? outputPath}) async {
    setState(() {
      _generating = true;
      _error = null;
    });
    try {
      final doc = ParabolaBridge().exportDocument(
        artifactKind: widget.artifactKind,
        format: _selectedFormat,
        caseId: widget.caseId,
        itemId: widget.itemId,
        jdUt: widget.jdUt,
        lat: widget.lat,
        lon: widget.lon,
        hsys: widget.hsys,
        siderealAyanamsa: widget.siderealAyanamsa,
        title: widget.title,
        year: widget.year,
        lotIndex: widget.lotIndex,
        vargaDivision: widget.vargaDivision,
        outputPath: outputPath,
      );
      if (mounted) {
        setState(() {
          _exported = doc;
          _generating = false;
        });
      }
    } catch (e) {
      if (mounted) {
        setState(() {
          _error = '$e';
          _generating = false;
        });
      }
    }
  }

  Future<File> _stageTempFile() async {
    final doc = _exported;
    if (doc == null) {
      throw StateError('Export payload has not been built yet.');
    }
    final fname = (doc['filename'] as String?) ?? 'parabola_export.txt';
    final b64 = (doc['contentBase64'] as String?) ?? '';
    final bytes = base64Decode(b64);
    final path =
        '${Directory.systemTemp.path}${Platform.pathSeparator}parabola_exp_${DateTime.now().microsecondsSinceEpoch}_$fname';
    final file = File(path);
    if (Platform.environment.containsKey('FLUTTER_TEST')) {
      file.writeAsBytesSync(bytes, flush: true);
    } else {
      await file.writeAsBytes(bytes, flush: true);
    }
    return file;
  }

  Future<void> _saveLocally() async {
    if (_exported == null) return;
    setState(() {
      _busyAction = true;
      _statusMessage = null;
      _error = null;
    });
    try {
      final staged = await _stageTempFile();
      final fname = (_exported!['filename'] as String?) ?? 'parabola_export.txt';
      final chosen = await ParabolaPlatformService.instance.saveBackupDocument(
        sourcePath: staged.path,
        suggestedName: fname,
      );
      final dest = chosen ?? staged.path;
      if (mounted) {
        setState(() {
          _busyAction = false;
          _statusMessage = l10nOf(context).shellExportSavedLocally(dest);
        });
      }
    } catch (e) {
      if (mounted) {
        setState(() {
          _busyAction = false;
          _error = l10nOf(context).shellExportLocalSaveFailed('$e');
        });
      }
    }
  }

  Future<void> _exportToGoogleDrive() async {
    if (_exported == null) return;
    final cloud = CloudBackupService.instance;
    if (!cloud.googleDrive.isSignedIn) {
      if (!mounted) return;
      final go = await showDialog<bool>(
        context: context,
        builder: (ctx) => CupertinoAlertDialog(
          title: Text(l10nOf(ctx).shellConnectGoogleDrive),
          content: Text(l10nOf(ctx).shellConnectGoogleDriveBody),
          actions: [
            CupertinoDialogAction(
              onPressed: () => Navigator.pop(ctx, false),
              child: Text(l10nOf(ctx).actionCancel),
            ),
            CupertinoDialogAction(
              isDefaultAction: true,
              onPressed: () => Navigator.pop(ctx, true),
              child: Text(l10nOf(ctx).shellOpenCloudSync),
            ),
          ],
        ),
      );
      if (go == true && mounted) {
        Navigator.pop(context);
        Navigator.pushNamed(context, '/backup');
      }
      return;
    }

    setState(() {
      _busyAction = true;
      _statusMessage = null;
      _error = null;
    });
    try {
      final staged = await _stageTempFile();
      final mime = (_exported!['mimeType'] as String?) ?? 'application/octet-stream';
      final hash8 = _exported!['blake3Hash8'] as String?;
      final uploaded = await cloud.exportFileToGoogleDrive(
        staged,
        mimeType: mime,
        blake3Hex: hash8,
        description: '${widget.title} (${widget.artifactKind})',
      );
      if (mounted) {
        setState(() {
          _busyAction = false;
          _statusMessage =
              l10nOf(context).shellUploadedToDrive('${uploaded.name} (${uploaded.blake3Hash8})');
        });
      }
    } catch (e) {
      if (mounted) {
        setState(() {
          _busyAction = false;
          _error = l10nOf(context).shellDriveUploadFailed('$e');
        });
      }
    }
  }

  Future<void> _shareFile({bool nearby = false}) async {
    if (_exported == null) return;
    setState(() => _busyAction = true);
    try {
      final staged = await _stageTempFile();
      final mime = (_exported!['mimeType'] as String?) ?? 'application/octet-stream';
      final ok = nearby
          ? await ParabolaPlatformService.instance.shareNearby(
              staged.path,
              mimeType: mime,
              title: widget.title,
            )
          : await ParabolaPlatformService.instance.shareFile(
              staged.path,
              mimeType: mime,
              title: widget.title,
            );
      if (mounted) {
        setState(() {
          _busyAction = false;
          _statusMessage = ok
              ? l10nOf(context).shellShareOpened(staged.path.split(Platform.pathSeparator).last)
              : l10nOf(context).shellShareUnavailable;
        });
      }
    } catch (e) {
      if (mounted) {
        setState(() {
          _busyAction = false;
          _error = l10nOf(context).shellShareFailed('$e');
        });
      }
    }
  }

  Future<void> _sendToPairedLanPeer() async {
    final peerId = _selectedPeerId;
    if (peerId == null || _exported == null) return;
    setState(() {
      _busyAction = true;
      _statusMessage = null;
      _error = null;
    });
    try {
      Map<String, dynamic> handoff;
      if (widget.chartInput != null && widget.artifactKind == 'chart') {
        handoff = {
          'kind': 'chart_handoff',
          'openImmediately': _openImmediately,
          if (widget.caseId != null) 'targetCaseId': widget.caseId,
          'title': widget.title,
          'chart': widget.chartInput,
          // The sender's core adds the chart's photo from these and strips them.
          if (widget.caseId != null && widget.itemId != null) ...{
            'sourceCaseId': widget.caseId,
            'sourceChartId': widget.itemId,
          },
        };
      } else if (widget.calculationRecord != null &&
          widget.artifactKind == 'calculation') {
        handoff = {
          'kind': 'calculation_handoff',
          'openImmediately': _openImmediately,
          if (widget.caseId != null) 'targetCaseId': widget.caseId,
          'title': widget.title,
          'calculation': widget.calculationRecord,
        };
      } else {
        handoff = {
          'kind': 'exported_file',
          'openImmediately': _openImmediately,
          if (widget.caseId != null) 'targetCaseId': widget.caseId,
          'title': widget.title,
          'filename': _exported!['filename'],
          'contentBase64': _exported!['contentBase64'],
        };
      }

      final ack = await LanSyncService.instance.sendDocumentToPeer(
        peerId: peerId,
        handoff: handoff,
      );
      if (mounted) {
        setState(() {
          _busyAction = false;
          _statusMessage =
              l10nOf(context).shellSentToPeer('${ack['message'] ?? l10nOf(context).shellDelivered}');
        });
      }
    } catch (e) {
      if (mounted) {
        setState(() {
          _busyAction = false;
          _error = l10nOf(context).shellLanDeliveryFailed('$e');
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final doc = _exported;
    final l10n = l10nOf(context);
    final preview = (doc?['textPreview'] as String?) ?? '';
    return SafeArea(
      child: Padding(
        padding: EdgeInsets.only(
          left: 20,
          right: 20,
          top: 14,
          bottom: 20 + MediaQuery.of(context).viewInsets.bottom,
        ),
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                children: [
                  Icon(PIcons.ios_share_rounded, color: AppTheme.primary),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          l10n.shellExportSendTitle,
                          style: TextStyle(
                            fontSize: 17,
                            fontWeight: FontWeight.w800,
                            color: AppTheme.text,
                          ),
                        ),
                        Text(
                          '${widget.title} • ${widget.artifactKind.toUpperCase()}',
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            fontSize: 12,
                            color: AppTheme.textMuted,
                          ),
                        ),
                      ],
                    ),
                  ),
                  IconButton(
                    tooltip: l10n.actionClose,
                    icon: const Icon(PIcons.close_rounded),
                    onPressed: () => Navigator.pop(context),
                  ),
                ],
              ),
              if (widget.onPrint != null) ...[
                const SizedBox(height: 12),
                FilledButton.tonalIcon(
                  key: const Key('export_print_btn'),
                  onPressed: widget.onPrint,
                  icon: const Icon(PIcons.print_rounded, size: 18),
                  label: Text(l10n.printOrPdf),
                ),
              ],
              const SizedBox(height: 12),
              Text(
                l10n.shellExportFormatHeading,
                style: TextStyle(
                  fontSize: 12,
                  fontWeight: FontWeight.w700,
                  color: AppTheme.textMuted,
                ),
              ),
              const SizedBox(height: 6),
              Wrap(
                spacing: 8,
                runSpacing: 6,
                children: _formats.map((f) {
                  final selected = f.id == _selectedFormat;
                  return ChoiceChip(
                    key: Key('export_fmt_${f.id}'),
                    label: Text(f.id == 'txt' ? l10n.shellFormatText : f.label),
                    selected: selected,
                    onSelected: (_) {
                      setState(() => _selectedFormat = f.id);
                      _generateDocument();
                    },
                  );
                }).toList(),
              ),
              const SizedBox(height: 12),
              if (_generating)
                const Padding(
                  padding: EdgeInsets.symmetric(vertical: 18),
                  child: Center(child: CircularProgressIndicator.adaptive()),
                )
              else if (doc != null) ...[
                Container(
                  padding: const EdgeInsets.all(10),
                  decoration: BoxDecoration(
                    color: AppTheme.background.withValues(alpha: 0.7),
                    borderRadius: BorderRadius.circular(10),
                    border: Border.all(color: AppTheme.border),
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        '${doc['filename']} • ${doc['sizeBytes']} B • BLAKE3 ${doc['blake3Hash8']}',
                        style: TextStyle(
                          fontSize: 11,
                          fontWeight: FontWeight.w700,
                          color: AppTheme.secondary,
                        ),
                      ),
                      const SizedBox(height: 6),
                      SizedBox(
                        height: 110,
                        child: SingleChildScrollView(
                          child: SelectableText(
                            preview,
                            style: TextStyle(
                              fontFamily: 'monospace',
                              fontSize: 11,
                              color: AppTheme.text,
                            ),
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ],
              if (_error != null) ...[
                const SizedBox(height: 10),
                Text(
                  _error!,
                  style: TextStyle(fontSize: 12, color: AppTheme.error),
                ),
              ],
              if (_statusMessage != null) ...[
                const SizedBox(height: 10),
                Container(
                  padding: const EdgeInsets.all(10),
                  decoration: BoxDecoration(
                    color: AppTheme.success.withValues(alpha: 0.14),
                    borderRadius: BorderRadius.circular(8),
                    border: Border.all(
                      color: AppTheme.success.withValues(alpha: 0.4),
                    ),
                  ),
                  child: Text(
                    _statusMessage!,
                    style: TextStyle(fontSize: 12, color: AppTheme.success),
                  ),
                ),
              ],
              const SizedBox(height: 14),
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [
                  ElevatedButton.icon(
                    key: const Key('export_save_local_btn'),
                    onPressed: _busyAction || doc == null ? null : _saveLocally,
                    icon: const Icon(PIcons.save_alt_rounded, size: 17),
                    label: Text(l10n.shellSaveLocally),
                  ),
                  ElevatedButton.icon(
                    key: const Key('export_google_drive_btn'),
                    onPressed:
                        _busyAction || doc == null ? null : _exportToGoogleDrive,
                    icon: const Icon(PIcons.add_to_drive_rounded, size: 17),
                    label: Text(
                      CloudBackupService.instance.googleDrive.isSignedIn
                          ? l10n.shellExportToDrive
                          : l10n.shellConnectExportToDrive,
                    ),
                  ),
                  OutlinedButton.icon(
                    key: const Key('export_share_file_btn'),
                    onPressed:
                        _busyAction || doc == null ? null : () => _shareFile(),
                    icon: const Icon(PIcons.share_rounded, size: 17),
                    label: Text(l10n.shellShare),
                  ),
                ],
              ),
              const SizedBox(height: 16),
              const Divider(),
              const SizedBox(height: 8),
              Row(
                children: [
                  Icon(PIcons.devices_rounded, size: 18, color: AppTheme.primary),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      l10n.shellSendToPairedHeading,
                      style: TextStyle(
                        fontSize: 13,
                        fontWeight: FontWeight.w700,
                        color: AppTheme.text,
                      ),
                    ),
                  ),
                  TextButton(
                    onPressed: () {
                      Navigator.pop(context);
                      Navigator.pushNamed(context, '/lan_sync');
                    },
                    child: Text(l10n.shellPairManage),
                  ),
                ],
              ),
              if (_peers.isEmpty)
                Text(
                  l10n.shellNoPairedPeers,
                  style: TextStyle(fontSize: 12, color: AppTheme.textMuted),
                )
              else ...[
                DropdownButtonFormField<String>(
                  initialValue: _selectedPeerId,
                  isExpanded: true,
                  decoration: InputDecoration(
                    labelText: l10n.shellDestinationDevice,
                    isDense: true,
                    border: const OutlineInputBorder(),
                  ),
                  items: _peers.map((p) {
                    return DropdownMenuItem<String>(
                      value: p['peerId'] as String?,
                      child: Text(
                        '${p['deviceName']} (${p['platform']} • ${p['fingerprint']})',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                    );
                  }).toList(),
                  onChanged: (v) => setState(() => _selectedPeerId = v),
                ),
                const SizedBox(height: 6),
                SwitchListTile.adaptive(
                  contentPadding: EdgeInsets.zero,
                  dense: true,
                  title: Text(l10n.shellOpenImmediately),
                  value: _openImmediately,
                  onChanged: (v) => setState(() => _openImmediately = v),
                ),
                SizedBox(
                  width: double.infinity,
                  child: FilledButton.icon(
                    key: const Key('export_send_lan_btn'),
                    onPressed:
                        _busyAction || doc == null || _selectedPeerId == null
                            ? null
                            : _sendToPairedLanPeer,
                    icon: const Icon(PIcons.cast_connected_rounded, size: 17),
                    label: Text(
                      _openImmediately
                          ? l10n.shellOpenOnPairedNow
                          : l10n.shellSendToPaired,
                    ),
                  ),
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}
