import 'dart:io';

/// Saves an exported text file to the user's Downloads folder on desktop and
/// returns its path; null on mobile, where callers keep the clipboard copy.
// shortcut: desktop Downloads only; add a share sheet / document picker for mobile when a plugin lands.
Future<String?> saveExportFile(String fileName, String text, {String? downloadsDir}) async {
  final file = await uniqueExportFile(fileName, downloadsDir: downloadsDir);
  if (file == null) return null;
  await file.writeAsString(text, flush: true);
  return file.path;
}

/// A not-yet-existing file named [fileName] (or "name (2).ext", …) in the
/// desktop Downloads folder, or in [downloadsDir] when given; null on mobile.
Future<File?> uniqueExportFile(String fileName, {String? downloadsDir}) async {
  final home = Platform.environment[Platform.isWindows ? 'USERPROFILE' : 'HOME'];
  final dirPath = downloadsDir ??
      ((Platform.isLinux || Platform.isMacOS || Platform.isWindows) && home != null
          ? '$home${Platform.pathSeparator}Downloads'
          : null);
  if (dirPath == null) return null;
  final dir = Directory(dirPath);
  if (!await dir.exists()) await dir.create(recursive: true);
  final safe = fileName.replaceAll(RegExp(r'[\\/:*?"<>|\x00-\x1f]'), '_').trim();
  final dot = safe.lastIndexOf('.');
  final stem = dot > 0 ? safe.substring(0, dot) : safe;
  final ext = dot > 0 ? safe.substring(dot) : '';
  var file = File('${dir.path}${Platform.pathSeparator}$safe');
  for (var n = 2; await file.exists(); n++) {
    file = File('${dir.path}${Platform.pathSeparator}$stem ($n)$ext');
  }
  return file;
}
