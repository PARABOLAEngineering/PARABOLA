import 'dart:async';
import 'dart:convert';
import 'dart:io' hide BytesBuilder;
import 'dart:math';
import 'dart:typed_data';

import 'package:flutter/foundation.dart';

import '../ffi_bridge.dart';
import 'platform_service.dart';

bool get _isFlutterTest => Platform.environment.containsKey('FLUTTER_TEST');

// ─────────────────────────────────────────────────────────────────────────────
// Pure-Dart FIPS 180-4 SHA-256 & RFC 7636 PKCE (Zero Third-Party Dependencies)
// ─────────────────────────────────────────────────────────────────────────────

const List<int> _kSha256InitialHash = [
  0x6a09e667,
  0xbb67ae85,
  0x3c6ef372,
  0xa54ff53a,
  0x510e527f,
  0x9b05688c,
  0x1f83d9ab,
  0x5be0cd19,
];

const List<int> _kSha256RoundConstants = [
  0x428a2f98, 0x71374491, 0xb5c0fbcf, 0xe9b5dba5, 0x3956c25b, 0x59f111f1,
  0x923f82a4, 0xab1c5ed5, 0xd807aa98, 0x12835b01, 0x243185be, 0x550c7dc3,
  0x72be5d74, 0x80deb1fe, 0x9bdc06a7, 0xc19bf174, 0xe49b69c1, 0xefbe4786,
  0x0fc19dc6, 0x240ca1cc, 0x2de92c6f, 0x4a7484aa, 0x5cb0a9dc, 0x76f988da,
  0x983e5152, 0xa831c66d, 0xb00327c8, 0xbf597fc7, 0xc6e00bf3, 0xd5a79147,
  0x06ca6351, 0x14292967, 0x27b70a85, 0x2e1b2138, 0x4d2c6dfc, 0x53380d13,
  0x650a7354, 0x766a0abb, 0x81c2c92e, 0x92722c85, 0xa2bfe8a1, 0xa81a664b,
  0xc24b8b70, 0xc76c51a3, 0xd192e819, 0xd6990624, 0xf40e3585, 0x106aa070,
  0x19a4c116, 0x1e376c08, 0x2748774c, 0x34b0bcb5, 0x391c0cb3, 0x4ed8aa4a,
  0x5b9cca4f, 0x682e6ff3, 0x748f82ee, 0x78a5636f, 0x84c87814, 0x8cc70208,
  0x90befffa, 0xa4506ceb, 0xbef9a3f7, 0xc67178f2,
];

int _rotr32(int x, int n) =>
    ((x & 0xFFFFFFFF) >>> n) | ((x << (32 - n)) & 0xFFFFFFFF);

/// Computes a FIPS 180-4 SHA-256 digest over [input].
Uint8List sha256Bytes(List<int> input) {
  final bitLen = input.length * 8;
  final padLen = ((56 - (input.length + 1)) % 64 + 64) % 64;
  final totalLen = input.length + 1 + padLen + 8;
  final padded = Uint8List(totalLen);
  padded.setAll(0, input);
  padded[input.length] = 0x80;

  // Append 64-bit big-endian bit length
  final hiLen = (bitLen ~/ 0x100000000) & 0xFFFFFFFF;
  final loLen = bitLen & 0xFFFFFFFF;
  padded[totalLen - 8] = (hiLen >> 24) & 0xFF;
  padded[totalLen - 7] = (hiLen >> 16) & 0xFF;
  padded[totalLen - 6] = (hiLen >> 8) & 0xFF;
  padded[totalLen - 5] = hiLen & 0xFF;
  padded[totalLen - 4] = (loLen >> 24) & 0xFF;
  padded[totalLen - 3] = (loLen >> 16) & 0xFF;
  padded[totalLen - 2] = (loLen >> 8) & 0xFF;
  padded[totalLen - 1] = loLen & 0xFF;

  final h = List<int>.from(_kSha256InitialHash);
  final w = List<int>.filled(64, 0);

  for (var offset = 0; offset < totalLen; offset += 64) {
    for (var i = 0; i < 16; i++) {
      final base = offset + i * 4;
      w[i] = ((padded[base] << 24) |
              (padded[base + 1] << 16) |
              (padded[base + 2] << 8) |
              padded[base + 3]) &
          0xFFFFFFFF;
    }
    for (var i = 16; i < 64; i++) {
      final s0 = _rotr32(w[i - 15], 7) ^
          _rotr32(w[i - 15], 18) ^
          ((w[i - 15] & 0xFFFFFFFF) >>> 3);
      final s1 = _rotr32(w[i - 2], 17) ^
          _rotr32(w[i - 2], 19) ^
          ((w[i - 2] & 0xFFFFFFFF) >>> 10);
      w[i] = (w[i - 16] + s0 + w[i - 7] + s1) & 0xFFFFFFFF;
    }

    var a = h[0];
    var b = h[1];
    var c = h[2];
    var d = h[3];
    var e = h[4];
    var f = h[5];
    var g = h[6];
    var hh = h[7];

    for (var i = 0; i < 64; i++) {
      final s1 = _rotr32(e, 6) ^ _rotr32(e, 11) ^ _rotr32(e, 25);
      final ch = (e & f) ^ ((~e & 0xFFFFFFFF) & g);
      final temp1 = (hh + s1 + ch + _kSha256RoundConstants[i] + w[i]) & 0xFFFFFFFF;
      final s0 = _rotr32(a, 2) ^ _rotr32(a, 13) ^ _rotr32(a, 22);
      final maj = (a & b) ^ (a & c) ^ (b & c);
      final temp2 = (s0 + maj) & 0xFFFFFFFF;

      hh = g;
      g = f;
      f = e;
      e = (d + temp1) & 0xFFFFFFFF;
      d = c;
      c = b;
      b = a;
      a = (temp1 + temp2) & 0xFFFFFFFF;
    }

    h[0] = (h[0] + a) & 0xFFFFFFFF;
    h[1] = (h[1] + b) & 0xFFFFFFFF;
    h[2] = (h[2] + c) & 0xFFFFFFFF;
    h[3] = (h[3] + d) & 0xFFFFFFFF;
    h[4] = (h[4] + e) & 0xFFFFFFFF;
    h[5] = (h[5] + f) & 0xFFFFFFFF;
    h[6] = (h[6] + g) & 0xFFFFFFFF;
    h[7] = (h[7] + hh) & 0xFFFFFFFF;
  }

  final out = Uint8List(32);
  for (var i = 0; i < 8; i++) {
    out[i * 4] = (h[i] >> 24) & 0xFF;
    out[i * 4 + 1] = (h[i] >> 16) & 0xFF;
    out[i * 4 + 2] = (h[i] >> 8) & 0xFF;
    out[i * 4 + 3] = h[i] & 0xFF;
  }
  return out;
}

String sha256Hex(String text) {
  final digest = sha256Bytes(utf8.encode(text));
  return digest.map((b) => b.toRadixString(16).padLeft(2, '0')).join();
}

String generatePkceVerifier() {
  final rng = Random.secure();
  final raw = List<int>.generate(48, (_) => rng.nextInt(256));
  return base64Url.encode(raw).replaceAll('=', '');
}

String computePkceS256Challenge(String verifier) {
  final digest = sha256Bytes(ascii.encode(verifier));
  return base64Url.encode(digest).replaceAll('=', '');
}

// ─────────────────────────────────────────────────────────────────────────────
// HTTP Transport & Credential Models (Zero Proprietary Google Play SDKs)
// ─────────────────────────────────────────────────────────────────────────────

class CloudHttpResponse {
  final int statusCode;
  final Uint8List bodyBytes;
  final Map<String, String> headers;

  const CloudHttpResponse({
    required this.statusCode,
    required this.bodyBytes,
    this.headers = const {},
  });

  String get bodyText => utf8.decode(bodyBytes, allowMalformed: true);
}

abstract class GoogleDriveHttpTransport {
  Future<CloudHttpResponse> send({
    required String method,
    required Uri uri,
    Map<String, String> headers = const {},
    List<int>? bodyBytes,
  });
}

class DartIoGoogleDriveTransport implements GoogleDriveHttpTransport {
  @override
  Future<CloudHttpResponse> send({
    required String method,
    required Uri uri,
    Map<String, String> headers = const {},
    List<int>? bodyBytes,
  }) async {
    final client = HttpClient()..connectionTimeout = const Duration(seconds: 20);
    try {
      final req = await client.openUrl(method, uri);
      headers.forEach((k, v) => req.headers.set(k, v));
      if (bodyBytes != null && bodyBytes.isNotEmpty) {
        req.contentLength = bodyBytes.length;
        req.add(bodyBytes);
      }
      final resp = await req.close();
      final bytes = <int>[];
      await for (final chunk in resp) {
        bytes.addAll(chunk);
      }
      final outHeaders = <String, String>{};
      resp.headers.forEach((name, values) {
        if (values.isNotEmpty) outHeaders[name.toLowerCase()] = values.first;
      });
      return CloudHttpResponse(
        statusCode: resp.statusCode,
        bodyBytes: Uint8List.fromList(bytes),
        headers: outHeaders,
      );
    } finally {
      client.close(force: true);
    }
  }
}

class GoogleDriveCredentials {
  final String clientId;
  final String accessToken;
  final String? refreshToken;
  final int expiresAtEpochSec;
  final String scope;
  final bool useAppDataFolder;

  const GoogleDriveCredentials({
    required this.clientId,
    required this.accessToken,
    this.refreshToken,
    required this.expiresAtEpochSec,
    required this.scope,
    this.useAppDataFolder = false,
  });

  bool get isExpired {
    final nowSec = DateTime.now().toUtc().millisecondsSinceEpoch ~/ 1000;
    return nowSec >= expiresAtEpochSec - 60;
  }

  factory GoogleDriveCredentials.fromJson(Map<String, dynamic> j) =>
      GoogleDriveCredentials(
        clientId: (j['clientId'] as String?) ?? '',
        accessToken: (j['accessToken'] as String?) ?? '',
        refreshToken: j['refreshToken'] as String?,
        expiresAtEpochSec: (j['expiresAtEpochSec'] as num?)?.toInt() ?? 0,
        scope: (j['scope'] as String?) ??
            'https://www.googleapis.com/auth/drive.file',
        useAppDataFolder: j['useAppDataFolder'] == true,
      );

  Map<String, dynamic> toJson() => {
        'clientId': clientId,
        'accessToken': accessToken,
        'refreshToken': ?refreshToken,
        'expiresAtEpochSec': expiresAtEpochSec,
        'scope': scope,
        'useAppDataFolder': useAppDataFolder,
      };
}

class CloudBackupItem {
  final String id;
  final String name;
  final int sizeBytes;
  final String modifiedUtc;
  final String provider; // 'google_drive' | 'icloud' | 'cloud_folder' | 'local'
  final String? blake3Hash8;
  final String? localPath;

  const CloudBackupItem({
    required this.id,
    required this.name,
    required this.sizeBytes,
    required this.modifiedUtc,
    required this.provider,
    this.blake3Hash8,
    this.localPath,
  });
}

class GoogleDriveCloudClient {
  GoogleDriveHttpTransport _transport;
  GoogleDriveCredentials? _credentials;

  GoogleDriveCloudClient({GoogleDriveHttpTransport? transport})
      : _transport = transport ?? DartIoGoogleDriveTransport();

  @visibleForTesting
  void setTransportForTest(GoogleDriveHttpTransport transport) {
    _transport = transport;
  }

  GoogleDriveCredentials? get credentials => _credentials;
  bool get isSignedIn =>
      _credentials != null && _credentials!.accessToken.trim().isNotEmpty;

  String _credentialFilePath() {
    final vaultDir = Platform.environment['PARABOLA_VAULT_DIR']?.trim();
    if (vaultDir != null && vaultDir.isNotEmpty) {
      return '$vaultDir${Platform.pathSeparator}.cloud_credentials.json';
    }
    if (ParabolaBridge.isAvailable) {
      final st = ParabolaBridge().getBackupStatus();
      final root = st?['vaultRoot'] as String?;
      if (root != null && root.isNotEmpty) {
        return '$root${Platform.pathSeparator}.cloud_credentials.json';
      }
    }
    return '../PARABOLA_VAULT/.cloud_credentials.json';
  }

  bool get _allowDiskCredentialIo =>
      !Platform.environment.containsKey('FLUTTER_TEST') ||
      Platform.environment.containsKey('PARABOLA_VAULT_DIR');

  void loadStoredCredentials() {
    if (!_allowDiskCredentialIo) return;
    try {
      final f = File(_credentialFilePath());
      if (!f.existsSync()) return;
      final decoded = jsonDecode(f.readAsStringSync());
      if (decoded is Map && decoded['googleDrive'] is Map) {
        _credentials = GoogleDriveCredentials.fromJson(
          (decoded['googleDrive'] as Map).cast<String, dynamic>(),
        );
      }
    } catch (_) {}
  }

  void _saveCredentials(GoogleDriveCredentials? creds) {
    _credentials = creds;
    if (!_allowDiskCredentialIo) return;
    try {
      final f = File(_credentialFilePath());
      f.parent.createSync(recursive: true);
      Map<String, dynamic> doc = {};
      if (f.existsSync()) {
        final raw = jsonDecode(f.readAsStringSync());
        if (raw is Map) doc = raw.cast<String, dynamic>();
      }
      if (creds == null) {
        doc.remove('googleDrive');
      } else {
        doc['googleDrive'] = creds.toJson();
      }
      f.writeAsStringSync(const JsonEncoder.withIndent('  ').convert(doc));
      if (!Platform.isWindows) {
        try {
          Process.runSync('chmod', ['600', f.path]);
        } catch (_) {}
      }
    } catch (_) {}
  }

  void signOut() {
    _saveCredentials(null);
  }

  void connectWithAccessToken({
    required String accessToken,
    String clientId = 'manual_token',
    bool useAppDataFolder = false,
    int ttlSeconds = 3600,
  }) {
    final trimmed = accessToken.trim();
    if (trimmed.isEmpty) {
      throw ArgumentError('Access token must not be empty');
    }
    final nowSec = DateTime.now().toUtc().millisecondsSinceEpoch ~/ 1000;
    _saveCredentials(
      GoogleDriveCredentials(
        clientId: clientId.trim().isEmpty ? 'manual_token' : clientId.trim(),
        accessToken: trimmed,
        expiresAtEpochSec: nowSec + ttlSeconds,
        scope: useAppDataFolder
            ? 'https://www.googleapis.com/auth/drive.appdata'
            : 'https://www.googleapis.com/auth/drive.file',
        useAppDataFolder: useAppDataFolder,
      ),
    );
  }

  /// Launches Google's standard OAuth 2.0 PKCE browser consent screen using a
  /// temporary loopback callback server (`http://127.0.0.1:<port>/oauth2callback`).
  Future<GoogleDriveCredentials> signInWithLoopbackPkce({
    required String clientId,
    bool useAppDataFolder = false,
    Duration timeout = const Duration(minutes: 3),
  }) async {
    final cleanId = clientId.trim();
    if (cleanId.isEmpty) {
      throw StateError(
        'Enter your Google OAuth 2.0 Client ID (Desktop/Native) first.',
      );
    }
    final verifier = generatePkceVerifier();
    final challenge = computePkceS256Challenge(verifier);
    final state = generatePkceVerifier().substring(0, 24);
    final scope = useAppDataFolder
        ? 'https://www.googleapis.com/auth/drive.appdata'
        : 'https://www.googleapis.com/auth/drive.file';

    final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    final redirectUri = 'http://127.0.0.1:${server.port}/oauth2callback';

    try {
      final authUri = Uri.https('accounts.google.com', '/o/oauth2/v2/auth', {
        'client_id': cleanId,
        'redirect_uri': redirectUri,
        'response_type': 'code',
        'scope': scope,
        'code_challenge': challenge,
        'code_challenge_method': 'S256',
        'access_type': 'offline',
        'prompt': 'consent',
        'state': state,
      });

      final launched =
          await ParabolaPlatformService.instance.openExternalUrl(authUri.toString());
      if (!launched) {
        throw StateError('Could not open browser for Google OAuth consent.');
      }

      String? authCode;
      final completer = Completer<String>();
      final sub = server.listen((HttpRequest request) async {
        if (request.uri.path != '/oauth2callback') {
          request.response.statusCode = HttpStatus.notFound;
          await request.response.close();
          return;
        }
        final qp = request.uri.queryParameters;
        final err = qp['error'];
        final recvState = qp['state'];
        final code = qp['code'];
        request.response.headers.contentType = ContentType.html;
        if (err != null) {
          request.response.write(
            '<html><body><h2>Authorization Cancelled</h2><p>$err</p></body></html>',
          );
          await request.response.close();
          if (!completer.isCompleted) {
            completer.completeError(StateError('Google OAuth error: $err'));
          }
          return;
        }
        if (recvState != state || code == null || code.isEmpty) {
          request.response.write(
            '<html><body><h2>Invalid OAuth State</h2></body></html>',
          );
          await request.response.close();
          if (!completer.isCompleted) {
            completer.completeError(StateError('OAuth state mismatch.'));
          }
          return;
        }
        request.response.write(
          '<html><body style="font-family:sans-serif;background:#0B0C0F;color:#F5F5F7;padding:32px">'
          '<h2>PARABOLA Connected to Google Drive</h2>'
          '<p>You can close this tab and return to PARABOLA.</p></body></html>',
        );
        await request.response.close();
        if (!completer.isCompleted) completer.complete(code);
      });

      try {
        authCode = await completer.future.timeout(timeout);
      } finally {
        await sub.cancel();
      }

      return await _requestAndSaveToken(
        clientId: cleanId,
        params: {
          'client_id': cleanId,
          'code': authCode,
          'code_verifier': verifier,
          'redirect_uri': redirectUri,
          'grant_type': 'authorization_code',
        },
        errorPrefix: 'Token exchange failed',
        scope: scope,
        useAppDataFolder: useAppDataFolder,
      );
    } finally {
      await server.close(force: true);
    }
  }

  Future<GoogleDriveCredentials> _requestAndSaveToken({
    required String clientId,
    required Map<String, String> params,
    required String errorPrefix,
    String? fallbackRefreshToken,
    String? fallbackAccessToken,
    required String scope,
    required bool useAppDataFolder,
  }) async {
    final encoded = params.entries
        .map((e) =>
            '${Uri.encodeQueryComponent(e.key)}=${Uri.encodeQueryComponent(e.value)}')
        .join('&');
    final resp = await _transport.send(
      method: 'POST',
      uri: Uri.parse('https://oauth2.googleapis.com/token'),
      headers: const {'Content-Type': 'application/x-www-form-urlencoded'},
      bodyBytes: utf8.encode(encoded),
    );
    if (resp.statusCode < 200 || resp.statusCode >= 300) {
      throw StateError('$errorPrefix (${resp.statusCode}): ${resp.bodyText}');
    }
    final j = jsonDecode(resp.bodyText) as Map<String, dynamic>;
    final expiresIn = (j['expires_in'] as num?)?.toInt() ?? 3600;
    final nowSec = DateTime.now().toUtc().millisecondsSinceEpoch ~/ 1000;
    final creds = GoogleDriveCredentials(
      clientId: clientId,
      accessToken: (j['access_token'] as String?) ?? fallbackAccessToken ?? '',
      refreshToken: (j['refresh_token'] as String?) ?? fallbackRefreshToken,
      expiresAtEpochSec: nowSec + expiresIn,
      scope: (j['scope'] as String?) ?? scope,
      useAppDataFolder: useAppDataFolder,
    );
    _saveCredentials(creds);
    return creds;
  }

  Future<String> _ensureValidAccessToken() async {
    final creds = _credentials;
    if (creds == null || creds.accessToken.trim().isEmpty) {
      throw StateError('Not signed in to Google Drive.');
    }
    if (!creds.isExpired) {
      return creds.accessToken;
    }
    final rt = creds.refreshToken;
    if (rt == null || rt.isEmpty) {
      throw StateError('Google Drive session expired. Please reconnect.');
    }
    final refreshed = await _requestAndSaveToken(
      clientId: creds.clientId,
      params: {
        'client_id': creds.clientId,
        'refresh_token': rt,
        'grant_type': 'refresh_token',
      },
      errorPrefix: 'Token refresh failed',
      fallbackRefreshToken: rt,
      fallbackAccessToken: creds.accessToken,
      scope: creds.scope,
      useAppDataFolder: creds.useAppDataFolder,
    );
    return refreshed.accessToken;
  }

  Future<String> _resolveTargetParentId(
    String token, {
    String folderName = 'PARABOLA Backups',
  }) async {
    if (_credentials?.useAppDataFolder == true) {
      return 'appDataFolder';
    }
    final escaped = folderName.replaceAll("'", "\\'");
    final queryUri = Uri.https('www.googleapis.com', '/drive/v3/files', {
      'q': "name='$escaped' and mimeType='application/vnd.google-apps.folder' and trashed=false",
      'fields': 'files(id,name)',
      'spaces': 'drive',
    });
    final listResp = await _transport.send(
      method: 'GET',
      uri: queryUri,
      headers: {'Authorization': 'Bearer $token'},
    );
    if (listResp.statusCode >= 200 && listResp.statusCode < 300) {
      final map = jsonDecode(listResp.bodyText) as Map<String, dynamic>;
      final files = (map['files'] as List?) ?? const [];
      if (files.isNotEmpty && files.first is Map) {
        final existingId = (files.first as Map)['id'] as String?;
        if (existingId != null && existingId.isNotEmpty) return existingId;
      }
    }

    final createResp = await _transport.send(
      method: 'POST',
      uri: Uri.https('www.googleapis.com', '/drive/v3/files', {'fields': 'id,name'}),
      headers: {
        'Authorization': 'Bearer $token',
        'Content-Type': 'application/json; charset=UTF-8',
      },
      bodyBytes: utf8.encode(
        jsonEncode({
          'name': folderName,
          'mimeType': 'application/vnd.google-apps.folder',
        }),
      ),
    );
    if (createResp.statusCode < 200 || createResp.statusCode >= 300) {
      throw StateError(
        'Could not create Google Drive folder (${createResp.statusCode}): ${createResp.bodyText}',
      );
    }
    final created = jsonDecode(createResp.bodyText) as Map<String, dynamic>;
    return (created['id'] as String?) ?? 'root';
  }

  Future<CloudBackupItem> _uploadFileMultipart({
    required File file,
    required String parentFolderName,
    required String contentMimeType,
    required String formatTag,
    required String description,
    String? blake3Hex,
  }) async {
    final token = await _ensureValidAccessToken();
    final parentId =
        await _resolveTargetParentId(token, folderName: parentFolderName);
    final fileName = file.path.split(Platform.pathSeparator).last;
    final bytes =
        _isFlutterTest ? file.readAsBytesSync() : await file.readAsBytes();
    final hash8 = (blake3Hex != null && blake3Hex.length >= 8)
        ? blake3Hex.substring(0, 8)
        : sha256Bytes(bytes)
            .take(4)
            .map((b) => b.toRadixString(16).padLeft(2, '0'))
            .join();

    final metadataJson = jsonEncode({
      'name': fileName,
      'parents': [parentId],
      'description': '$description (BLAKE3 $hash8)',
      'appProperties': {
        'parabolaFormat': formatTag,
        'blake3Hash8': hash8,
      },
    });

    final boundary = 'parabola_boundary_${DateTime.now().microsecondsSinceEpoch}';
    final bodyBuilder = BytesBuilder(copy: false)
      ..add(utf8.encode('--$boundary\r\n'))
      ..add(utf8.encode('Content-Type: application/json; charset=UTF-8\r\n\r\n'))
      ..add(utf8.encode(metadataJson))
      ..add(utf8.encode('\r\n--$boundary\r\n'))
      ..add(utf8.encode('Content-Type: $contentMimeType\r\n\r\n'))
      ..add(bytes)
      ..add(utf8.encode('\r\n--$boundary--\r\n'));

    final resp = await _transport.send(
      method: 'POST',
      uri: Uri.https('www.googleapis.com', '/upload/drive/v3/files', {
        'uploadType': 'multipart',
        'fields': 'id,name,size,modifiedTime,appProperties',
      }),
      headers: {
        'Authorization': 'Bearer $token',
        'Content-Type': 'multipart/related; boundary=$boundary',
      },
      bodyBytes: bodyBuilder.takeBytes(),
    );
    if (resp.statusCode < 200 || resp.statusCode >= 300) {
      throw StateError(
        'Google Drive upload failed (${resp.statusCode}): ${resp.bodyText}',
      );
    }
    final data = jsonDecode(resp.bodyText) as Map<String, dynamic>;
    final props = (data['appProperties'] as Map?)?.cast<String, dynamic>() ?? const {};
    return CloudBackupItem(
      id: (data['id'] as String?) ?? '',
      name: (data['name'] as String?) ?? fileName,
      sizeBytes: int.tryParse('${data['size'] ?? bytes.length}') ?? bytes.length,
      modifiedUtc: (data['modifiedTime'] as String?) ??
          DateTime.now().toUtc().toIso8601String(),
      provider: 'google_drive',
      blake3Hash8: (props['blake3Hash8'] as String?) ?? hash8,
    );
  }

  Future<CloudBackupItem> uploadBackupFile(
    File archiveFile, {
    String? blake3Hex,
  }) async {
    return _uploadFileMultipart(
      file: archiveFile,
      parentFolderName: 'PARABOLA Backups',
      contentMimeType: 'application/vnd.parabola.backup+json',
      formatTag: 'parabola-vault-backup-v1',
      description: 'PARABOLA Vault Backup',
      blake3Hex: blake3Hex,
    );
  }

  /// Uploads an exported chart, `.pcalc.json` calculation, or Case document into
  /// the user's `PARABOLA Exports` folder on Google Drive.
  Future<CloudBackupItem> uploadExportFile(
    File file, {
    required String mimeType,
    String? blake3Hex,
    String? description,
  }) async {
    return _uploadFileMultipart(
      file: file,
      parentFolderName: 'PARABOLA Exports',
      contentMimeType: mimeType,
      formatTag: 'parabola-export-v1',
      description: description ?? 'PARABOLA Document Export',
      blake3Hex: blake3Hex,
    );
  }

  Future<List<CloudBackupItem>> listBackups() async {
    if (!isSignedIn) return const [];
    final token = await _ensureValidAccessToken();
    final useAppData = _credentials?.useAppDataFolder == true;
    final uri = Uri.https('www.googleapis.com', '/drive/v3/files', {
      'spaces': useAppData ? 'appDataFolder' : 'drive',
      'q': "trashed=false and (name contains '.parabola-backup' or appProperties has { key='parabolaFormat' and value='parabola-vault-backup-v1' })",
      'orderBy': 'modifiedTime desc',
      'fields': 'files(id,name,size,modifiedTime,appProperties)',
      'pageSize': '50',
    });
    final resp = await _transport.send(
      method: 'GET',
      uri: uri,
      headers: {'Authorization': 'Bearer $token'},
    );
    if (resp.statusCode < 200 || resp.statusCode >= 300) {
      throw StateError(
        'Failed listing Google Drive backups (${resp.statusCode}): ${resp.bodyText}',
      );
    }
    final parsed = jsonDecode(resp.bodyText) as Map<String, dynamic>;
    final files = (parsed['files'] as List?) ?? const [];
    final out = <CloudBackupItem>[];
    for (final raw in files) {
      if (raw is! Map) continue;
      final props = (raw['appProperties'] as Map?)?.cast<String, dynamic>() ?? const {};
      final name = (raw['name'] as String?) ?? 'backup.parabola-backup';
      if (!name.endsWith('.parabola-backup') &&
          props['parabolaFormat'] != 'parabola-vault-backup-v1') {
        continue;
      }
      out.add(
        CloudBackupItem(
          id: (raw['id'] as String?) ?? '',
          name: name,
          sizeBytes: int.tryParse('${raw['size'] ?? 0}') ?? 0,
          modifiedUtc: (raw['modifiedTime'] as String?) ?? '',
          provider: 'google_drive',
          blake3Hash8: props['blake3Hash8'] as String?,
        ),
      );
    }
    return out;
  }

  Future<String> downloadBackupToTemp(String fileId, String suggestedName) async {
    final token = await _ensureValidAccessToken();
    final uri = Uri.https('www.googleapis.com', '/drive/v3/files/$fileId', {
      'alt': 'media',
    });
    final resp = await _transport.send(
      method: 'GET',
      uri: uri,
      headers: {'Authorization': 'Bearer $token'},
    );
    if (resp.statusCode < 200 || resp.statusCode >= 300) {
      throw StateError(
        'Failed downloading Google Drive backup (${resp.statusCode}): ${resp.bodyText}',
      );
    }
    final tmpDir = Directory.systemTemp.createTempSync('parabola_gdrive_dl_');
    final safeName = suggestedName.replaceAll(RegExp(r'[/\\]'), '_');
    final dest = File('${tmpDir.path}${Platform.pathSeparator}$safeName');
    if (_isFlutterTest) {
      dest.writeAsBytesSync(resp.bodyBytes);
    } else {
      await dest.writeAsBytes(resp.bodyBytes);
    }
    return dest.path;
  }

  Future<bool> deleteRemoteBackup(String fileId) async {
    final token = await _ensureValidAccessToken();
    final uri = Uri.https('www.googleapis.com', '/drive/v3/files/$fileId');
    final resp = await _transport.send(
      method: 'DELETE',
      uri: uri,
      headers: {'Authorization': 'Bearer $token'},
    );
    return resp.statusCode == 204 || resp.statusCode == 200;
  }
}

// ─────────────────────────────────────────────────────────────────────────────
// Unified Cloud + Offline Backup Coordinator
// ─────────────────────────────────────────────────────────────────────────────

class BackupWriteOptions {
  final bool includeMedia;
  final bool encrypt;
  final String? passphrase;
  final bool useVaultKey;
  final String? platformKeyB64;
  final String? keyHint;
  final List<String>? caseIds;
  final List<String>? chartIds;
  final List<String>? noteIds;
  final List<String>? zrIds;
  final bool? includePreferences;

  const BackupWriteOptions({
    this.includeMedia = true,
    this.encrypt = false,
    this.passphrase,
    this.useVaultKey = false,
    this.platformKeyB64,
    this.keyHint,
    this.caseIds,
    this.chartIds,
    this.noteIds,
    this.zrIds,
    this.includePreferences,
  });

  BackupWriteOptions copyWith({bool? includeMedia}) => BackupWriteOptions(
        includeMedia: includeMedia ?? this.includeMedia,
        encrypt: encrypt,
        passphrase: passphrase,
        useVaultKey: useVaultKey,
        platformKeyB64: platformKeyB64,
        keyHint: keyHint,
        caseIds: caseIds,
        chartIds: chartIds,
        noteIds: noteIds,
        zrIds: zrIds,
        includePreferences: includePreferences,
      );
}

class CloudBackupService {
  CloudBackupService._();
  static final CloudBackupService instance = CloudBackupService._();

  GoogleDriveCloudClient googleDrive = GoogleDriveCloudClient();

  String get defaultGoogleDriveClientId {
    const defined = String.fromEnvironment('PARABOLA_GDRIVE_CLIENT_ID');
    if (defined.isNotEmpty) return defined;
    return Platform.environment['PARABOLA_GDRIVE_CLIENT_ID'] ?? '';
  }

  @visibleForTesting
  void resetForTest() {
    googleDrive = GoogleDriveCloudClient();
  }

  T _requireBridge<T>(T? value, String errorMessage) {
    if (!ParabolaBridge.isAvailable) {
      throw StateError('PARABOLA native core unavailable.');
    }
    if (value == null) throw StateError(errorMessage);
    return value;
  }

  static BackupWriteOptions _resolveOptions(
    BackupWriteOptions? options, {
    required bool includeMedia,
    bool? encrypt,
    String? passphrase,
    bool? useVaultKey,
    String? platformKeyB64,
    String? keyHint,
    List<String>? caseIds,
    List<String>? chartIds,
    List<String>? noteIds,
    List<String>? zrIds,
    bool? includePreferences,
  }) =>
      options ??
      BackupWriteOptions(
        includeMedia: includeMedia,
        encrypt: encrypt ?? false,
        passphrase: passphrase,
        useVaultKey: useVaultKey ?? false,
        platformKeyB64: platformKeyB64,
        keyHint: keyHint,
        caseIds: caseIds,
        chartIds: chartIds,
        noteIds: noteIds,
        zrIds: zrIds,
        includePreferences: includePreferences,
      );

  Map<String, dynamic> _createSnapshotOrThrow({
    required String label,
    required String providerTag,
    required BackupWriteOptions options,
    required String errorMessage,
    String? outputPath,
  }) {
    if (!ParabolaBridge.isAvailable) {
      throw StateError('PARABOLA native core unavailable.');
    }
    return _requireBridge(
      ParabolaBridge().createVaultBackup(
        label: label,
        outputPath: outputPath,
        includeMedia: options.includeMedia,
        providerTag: providerTag,
        encrypt: options.encrypt ? true : null,
        passphrase: options.passphrase,
        useVaultKey: options.useVaultKey ? true : null,
        platformKeyB64: options.platformKeyB64,
        keyHint: options.keyHint,
        caseIds: options.caseIds,
        chartIds: options.chartIds,
        noteIds: options.noteIds,
        zrIds: options.zrIds,
        includePreferences: options.includePreferences,
      ),
      errorMessage,
    );
  }

  Map<String, dynamic>? loadVaultStatus() {
    if (!ParabolaBridge.isAvailable) return null;
    googleDrive.loadStoredCredentials();
    return ParabolaBridge().getBackupStatus();
  }

  Map<String, dynamic>? updateSettings(Map<String, dynamic> settings) {
    if (!ParabolaBridge.isAvailable) return null;
    return ParabolaBridge().updateBackupSettings(settings);
  }

  /// Creates a local verified `.parabola-backup` archive and invokes the
  /// native Save-As picker (or [onNeedManualPath] when running headless).
  Future<({Map<String, dynamic> summary, String? exportedDestination})>
      exportManualBackupToFile({
    bool includeMedia = true,
    String? label,
    bool? encrypt,
    String? passphrase,
    bool? useVaultKey,
    String? platformKeyB64,
    String? keyHint,
    List<String>? caseIds,
    List<String>? chartIds,
    List<String>? noteIds,
    List<String>? zrIds,
    bool? includePreferences,
    BackupWriteOptions? options,
    Future<String?> Function(String suggestedPath, String fileName)?
        onNeedManualPath,
  }) async {
    final summary = _createSnapshotOrThrow(
      label: label ?? 'Manual File Backup',
      providerTag: 'manual_file',
      options: _resolveOptions(
        options,
        includeMedia: includeMedia,
        encrypt: encrypt,
        passphrase: passphrase,
        useVaultKey: useVaultKey,
        platformKeyB64: platformKeyB64,
        keyHint: keyHint,
        caseIds: caseIds,
        chartIds: chartIds,
        noteIds: noteIds,
        zrIds: zrIds,
        includePreferences: includePreferences,
      ),
      errorMessage: 'Failed to create vault backup archive.',
    );
    final sourcePath = summary['path'] as String;
    final fileName = (summary['fileName'] as String?) ??
        'parabola_backup.parabola-backup';
    String? dest = await ParabolaPlatformService.instance.saveBackupDocument(
      sourcePath: sourcePath,
      suggestedName: fileName,
    );
    if (dest == null && onNeedManualPath != null) {
      final manualDest = await onNeedManualPath(sourcePath, fileName);
      if (manualDest != null && manualDest.trim().isNotEmpty) {
        final trimmed = manualDest.trim();
        if (trimmed != sourcePath) {
          if (_isFlutterTest) {
            File(sourcePath).copySync(trimmed);
          } else {
            await File(sourcePath).copy(trimmed);
          }
        }
        dest = trimmed;
      }
    }
    return (summary: summary, exportedDestination: dest);
  }

  Future<Map<String, dynamic>> createLocalSnapshot({
    bool includeMedia = true,
    String? label,
    bool? encrypt,
    String? passphrase,
    bool? useVaultKey,
    String? platformKeyB64,
    String? keyHint,
    List<String>? caseIds,
    List<String>? chartIds,
    List<String>? noteIds,
    List<String>? zrIds,
    bool? includePreferences,
    BackupWriteOptions? options,
  }) async =>
      _createSnapshotOrThrow(
        label: label ?? 'Local Snapshot',
        providerTag: 'local',
        options: _resolveOptions(
          options,
          includeMedia: includeMedia,
          encrypt: encrypt,
          passphrase: passphrase,
          useVaultKey: useVaultKey,
          platformKeyB64: platformKeyB64,
          keyHint: keyHint,
          caseIds: caseIds,
          chartIds: chartIds,
          noteIds: noteIds,
          zrIds: zrIds,
          includePreferences: includePreferences,
        ),
        errorMessage: 'Could not create local snapshot.',
      );

  Map<String, dynamic> inspectBackupFile(
    String path, {
    String? passphrase,
    String? platformKeyB64,
  }) {
    if (!ParabolaBridge.isAvailable) {
      throw StateError('PARABOLA native core unavailable.');
    }
    return _requireBridge(
      ParabolaBridge().inspectVaultBackup(
        path,
        passphrase: passphrase,
        platformKeyB64: platformKeyB64,
      ),
      'Could not inspect backup archive.',
    );
  }

  Future<Map<String, dynamic>> inspectBackupFileAsync(
    String path, {
    String? passphrase,
    String? platformKeyB64,
  }) async {
    if (!ParabolaBridge.isAvailable) {
      throw StateError('PARABOLA native core unavailable.');
    }
    return _requireBridge(
      await ParabolaBridge().inspectVaultBackupAsync(
        path,
        passphrase: passphrase,
        platformKeyB64: platformKeyB64,
      ),
      'Could not inspect backup archive.',
    );
  }

  Map<String, dynamic> restoreFromBackupFile(
    String path, {
    String mode = 'merge',
    String? passphrase,
    String? platformKeyB64,
  }) {
    if (!ParabolaBridge.isAvailable) {
      throw StateError('PARABOLA native core unavailable.');
    }
    final report = ParabolaBridge().restoreVaultBackup(
      path,
      mode: mode,
      passphrase: passphrase,
      platformKeyB64: platformKeyB64,
    );
    if (report == null) {
      throw StateError('Failed restoring vault backup.');
    }
    return report;
  }

  Future<Map<String, dynamic>> restoreFromBackupFileAsync(
    String path, {
    String mode = 'merge',
    String? passphrase,
    String? platformKeyB64,
  }) async {
    if (!ParabolaBridge.isAvailable) {
      throw StateError('PARABOLA native core unavailable.');
    }
    final report = await ParabolaBridge().restoreVaultBackupAsync(
      path,
      mode: mode,
      passphrase: passphrase,
      platformKeyB64: platformKeyB64,
    );
    if (report == null) {
      throw StateError('Failed restoring vault backup.');
    }
    return report;
  }

  Future<Map<String, dynamic>> backupToICloud({
    bool includeMedia = true,
    bool? encrypt,
    String? passphrase,
    bool? useVaultKey,
    String? platformKeyB64,
    String? keyHint,
    List<String>? caseIds,
    List<String>? chartIds,
    List<String>? noteIds,
    List<String>? zrIds,
    bool? includePreferences,
    BackupWriteOptions? options,
  }) async {
    final snap = _createSnapshotOrThrow(
      label: 'iCloud Backup',
      providerTag: 'icloud',
      options: _resolveOptions(
        options,
        includeMedia: includeMedia,
        encrypt: encrypt,
        passphrase: passphrase,
        useVaultKey: useVaultKey,
        platformKeyB64: platformKeyB64,
        keyHint: keyHint,
        caseIds: caseIds,
        chartIds: chartIds,
        noteIds: noteIds,
        zrIds: zrIds,
        includePreferences: includePreferences,
      ),
      errorMessage: 'Failed building vault snapshot.',
    );
    final sourcePath = snap['path'] as String;
    final fileName =
        (snap['fileName'] as String?) ?? 'parabola_icloud.parabola-backup';

    final nativeRes = await ParabolaPlatformService.instance.saveBackupToICloud(
      sourcePath: sourcePath,
      fileName: fileName,
    );
    if (nativeRes['saved'] == true) {
      return {
        'saved': true,
        'summary': snap,
        'destination': nativeRes['path'] ?? nativeRes['identifier'] ?? fileName,
      };
    }

    // Fallback to desktop iCloud Drive sync folder when configured (e.g. macOS/tests)
    final status = ParabolaBridge().getBackupStatus();
    final detected = ((status?['detectedCloudFolders'] as List?) ?? const [])
        .whereType<Map>()
        .where((m) => m['provider'] == 'icloud')
        .toList();
    if (detected.isNotEmpty) {
      final folderPath = (detected.first['path'] as String?)?.trim();
      if (folderPath != null && folderPath.isNotEmpty) {
        final dir = Directory(folderPath);
        if (!dir.existsSync()) dir.createSync(recursive: true);
        final safeName = fileName.replaceAll(RegExp(r'[/\\]'), '_');
        final destPath = '$folderPath${Platform.pathSeparator}$safeName';
        if (_isFlutterTest) {
          File(sourcePath).copySync(destPath);
        } else {
          await File(sourcePath).copy(destPath);
        }
        return {
          'saved': true,
          'summary': {...snap, 'path': destPath},
          'destination': destPath,
        };
      }
    }

    throw StateError(
      (nativeRes['error'] as String?) ??
          'iCloud Drive is unavailable on this device. Use Manual File Backup or select a synced folder.',
    );
  }

  Future<List<CloudBackupItem>> listICloudBackups() async {
    final nativeList = await ParabolaPlatformService.instance.listICloudBackups();
    if (nativeList.isNotEmpty) {
      return nativeList
          .map(
            (m) => CloudBackupItem(
              id: (m['identifier'] as String?) ?? '',
              name: (m['name'] as String?) ?? 'backup.parabola-backup',
              sizeBytes: (m['sizeBytes'] as num?)?.toInt() ?? 0,
              modifiedUtc: (m['modifiedUtc'] as String?) ?? '',
              provider: 'icloud',
              localPath: m['path'] as String?,
            ),
          )
          .where((i) => i.id.isNotEmpty)
          .toList();
    }

    if (ParabolaBridge.isAvailable) {
      final status = ParabolaBridge().getBackupStatus();
      final detected = ((status?['detectedCloudFolders'] as List?) ?? const [])
          .whereType<Map>()
          .where((m) => m['provider'] == 'icloud')
          .toList();
      if (detected.isNotEmpty) {
        final dir = '${detected.first['path']}/PARABOLA Backups';
        final rows = ParabolaBridge().listLocalBackups(dir: dir);
        return rows
            .map(
              (r) => CloudBackupItem(
                id: (r['path'] as String?) ?? '',
                name: (r['fileName'] as String?) ?? 'backup.parabola-backup',
                sizeBytes: (r['sizeBytes'] as num?)?.toInt() ?? 0,
                modifiedUtc: (r['createdUtc'] as String?) ?? '',
                provider: 'icloud',
                blake3Hash8: r['hash8'] as String?,
                localPath: r['path'] as String?,
              ),
            )
            .toList();
      }
    }
    return const [];
  }

  Future<String> downloadICloudBackupForRestore(CloudBackupItem item) async {
    if (item.localPath != null && File(item.localPath!).existsSync()) {
      return item.localPath!;
    }
    final downloaded =
        await ParabolaPlatformService.instance.downloadICloudBackup(item.id);
    if (downloaded != null && File(downloaded).existsSync()) {
      return downloaded;
    }
    throw StateError('Failed downloading "${item.name}" from iCloud Drive.');
  }

  Future<Map<String, dynamic>> backupToAndroidSafCloudFolder({
    bool includeMedia = true,
    bool? encrypt,
    String? passphrase,
    bool? useVaultKey,
    String? platformKeyB64,
    String? keyHint,
    List<String>? caseIds,
    List<String>? chartIds,
    List<String>? noteIds,
    List<String>? zrIds,
    bool? includePreferences,
    BackupWriteOptions? options,
  }) async {
    final snap = _createSnapshotOrThrow(
      label: 'Cloud Folder Sync',
      providerTag: 'google_drive',
      options: _resolveOptions(
        options,
        includeMedia: includeMedia,
        encrypt: encrypt,
        passphrase: passphrase,
        useVaultKey: useVaultKey,
        platformKeyB64: platformKeyB64,
        keyHint: keyHint,
        caseIds: caseIds,
        chartIds: chartIds,
        noteIds: noteIds,
        zrIds: zrIds,
        includePreferences: includePreferences,
      ),
      errorMessage: 'Failed creating archive for cloud folder.',
    );
    final res = await ParabolaPlatformService.instance.saveToCloudFolder(
      sourcePath: snap['path'] as String,
      fileName:
          (snap['fileName'] as String?) ?? 'parabola_drive.parabola-backup',
    );
    if (res['saved'] != true) {
      throw StateError(
        (res['error'] as String?) ?? 'Could not write backup into SAF folder.',
      );
    }
    return {'saved': true, 'summary': snap, 'uri': res['uri']};
  }

  Future<CloudBackupItem> uploadBackupToGoogleDriveApi({
    bool includeMedia = true,
    bool? encrypt,
    String? passphrase,
    bool? useVaultKey,
    String? platformKeyB64,
    String? keyHint,
    List<String>? caseIds,
    List<String>? chartIds,
    List<String>? noteIds,
    List<String>? zrIds,
    bool? includePreferences,
    BackupWriteOptions? options,
  }) async {
    final snap = _createSnapshotOrThrow(
      label: 'Google Drive Backup',
      providerTag: 'google_drive',
      options: _resolveOptions(
        options,
        includeMedia: includeMedia,
        encrypt: encrypt,
        passphrase: passphrase,
        useVaultKey: useVaultKey,
        platformKeyB64: platformKeyB64,
        keyHint: keyHint,
        caseIds: caseIds,
        chartIds: chartIds,
        noteIds: noteIds,
        zrIds: zrIds,
        includePreferences: includePreferences,
      ),
      errorMessage: 'Failed building vault snapshot.',
    );
    final path = snap['path'] as String;
    final hash8 = snap['hash8'] as String?;
    return googleDrive.uploadBackupFile(File(path), blake3Hex: hash8);
  }

  /// Exports any generated PARABOLA document (`.md`, `.csv`, `.json`, `.txt`,
  /// `.html`, `.pcalc.json`, `.parabola`) into the user's `PARABOLA Exports`
  /// Google Drive folder.
  Future<CloudBackupItem> exportFileToGoogleDrive(
    File file, {
    required String mimeType,
    String? blake3Hex,
    String? description,
  }) async {
    return googleDrive.uploadExportFile(
      file,
      mimeType: mimeType,
      blake3Hex: blake3Hex,
      description: description,
    );
  }

  /// Exports any generated PARABOLA document into the configured iCloud Drive
  /// or Android Storage Access Framework cloud folder.
  Future<Map<String, dynamic>> exportFileToCloudFolder(
    File file, {
    String? fileName,
  }) async {
    final name = fileName ?? file.path.split(Platform.pathSeparator).last;
    if (Platform.isIOS || Platform.isMacOS) {
      return ParabolaPlatformService.instance.saveBackupToICloud(
        sourcePath: file.path,
        fileName: name,
      );
    }
    final res = await ParabolaPlatformService.instance.saveToCloudFolder(
      sourcePath: file.path,
      fileName: name,
    );
    if (res['saved'] != true) {
      throw StateError(
        (res['error'] as String?) ?? 'Could not export into cloud folder.',
      );
    }
    return res;
  }
}
