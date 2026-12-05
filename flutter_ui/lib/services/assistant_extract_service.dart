import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';

class AssistantExtractionOutput {
  final String rawJsonText;
  final String providerLabel;
  final List<String> notes;

  const AssistantExtractionOutput({
    required this.rawJsonText,
    required this.providerLabel,
    this.notes = const [],
  });
}

/// Optional Bring-Your-Own-Key Gemini & webpage/screenshot extractor +
/// Apple Intelligence / OS Assistant task prompt builder producing
/// `parabola-extract-v1` JSON or `parabola://v1/cast` links.
class AssistantExtractService {
  AssistantExtractService._();
  static final AssistantExtractService instance = AssistantExtractService._();

  String? _sessionApiKey;
  String _selectedModel = 'gemini-2.5-flash';

  @visibleForTesting
  Future<AssistantExtractionOutput> Function({
    required String apiKey,
    required String model,
    String? text,
    Uint8List? imageBytes,
    String? imageMimeType,
    String? pageUrl,
  })? extractWithGeminiOverride;

  @visibleForTesting
  Future<String> Function(String url)? fetchWebpageOverride;

  @visibleForTesting
  void resetForTest() {
    _sessionApiKey = null;
    _selectedModel = 'gemini-2.5-flash';
    extractWithGeminiOverride = null;
    fetchWebpageOverride = null;
  }

  String get selectedModel => _selectedModel;
  set selectedModel(String v) {
    final t = v.trim();
    if (t.isNotEmpty) _selectedModel = t;
  }

  File? _configFile() {
    try {
      final xdg = Platform.environment['XDG_CONFIG_HOME']?.trim();
      final home = Platform.environment['HOME']?.trim();
      final base = (xdg != null && xdg.isNotEmpty)
          ? xdg
          : ((home != null && home.isNotEmpty) ? '$home/.config' : null);
      if (base == null || base.isEmpty) return null;
      return File('$base/parabola/assistant_extract.json');
    } catch (_) {
      return null;
    }
  }

  Future<String?> loadApiKey() async {
    if (_sessionApiKey != null && _sessionApiKey!.trim().isNotEmpty) {
      return _sessionApiKey!.trim();
    }
    try {
      final envKey = Platform.environment['GEMINI_API_KEY']?.trim();
      if (envKey != null && envKey.isNotEmpty) {
        return envKey;
      }
      final f = _configFile();
      if (f != null && f.existsSync()) {
        final decoded = jsonDecode(await f.readAsString());
        if (decoded is Map) {
          final model = (decoded['model'] as String?)?.trim();
          if (model != null && model.isNotEmpty) {
            _selectedModel = model;
          }
          final key = (decoded['geminiApiKey'] as String?)?.trim();
          if (key != null && key.isNotEmpty) {
            _sessionApiKey = key;
            return key;
          }
        }
      }
    } catch (_) {}
    return null;
  }

  Future<void> saveApiKey(String key, {bool persist = true}) async {
    final clean = key.trim();
    _sessionApiKey = clean.isEmpty ? null : clean;
    if (!persist) return;
    try {
      final f = _configFile();
      if (f == null) return;
      if (!f.parent.existsSync()) {
        f.parent.createSync(recursive: true);
      }
      await f.writeAsString(jsonEncode({
        'geminiApiKey': clean,
        'model': _selectedModel,
      }));
    } catch (_) {}
  }

  String buildAssistantTaskPrompt({String? sourceHint}) {
    final hintLine = (sourceHint != null && sourceHint.trim().isNotEmpty)
        ? '\nContext hint: ${sourceHint.trim()}\n'
        : '';
    return '''Extract every birth chart, event chart, or historical chart visible on the current screen, webpage, screenshot, or text snippet and return ONLY valid JSON in the `parabola-extract-v1` schema (no markdown explanation).$hintLine

Schema:
{
  "schema": "parabola-extract-v1",
  "charts": [
    {
      "name": "Subject Name",
      "role": "natal",
      "category": "person",
      "year": 1990,
      "month": 7,
      "day": 15,
      "timeType": "EXACT",
      "timeStr": "14:30:00",
      "locationName": "City, Country",
      "timezone": "America/New_York",
      "utcOffsetHours": -4.0,
      "lat": 40.7128,
      "lon": -74.0060,
      "hsys": "W",
      "roddenRating": "AA",
      "notesMarkdown": "Optional source URL or quote"
    }
  ]
}

Rules:
- Use `timeType`: "EXACT" (known HH:MM[:SS]), "APPROXIMATE", or "UNKNOWN" (set `timeStr`: null when time is unknown).
- Use `role`: "natal" for people, "event" for mundane/historical/electional moments; `category`: "person" | "event" | "historical".
- Keep East longitudes positive (+) and West longitudes negative (-); keep North latitudes positive (+) and South negative (-).
- If you are constructing a direct mobile deep link for a SINGLE chart instead of JSON, format it as:
  parabola://v1/cast?name=NAME&date=YYYY-MM-DD&time=HH:MM&location=CITY&offset=%2BHH%3AMM

Assistant actions (use one of these when the user asks PARABOLA to open something):
- Public figure by name: search the web for the birth date, birth time (when published) and birth place, then emit
  parabola://v1/voice/figure?name=NAME&details=born%20DATE%20at%20TIME%20in%20PLACE
  Include the time only when a reliable source gives it; otherwise omit it and say the time is unknown.
- A chart already saved in PARABOLA: parabola://v1/voice/open?name=NAME
- Here and now: parabola://v1/open?feature=here_and_now
- Any moment described by date, time and place:
  parabola://v1/voice/moment?name=LABEL&at=DATE%20at%20TIME&place=PLACE''';
  }

  /// A `parabola://v1/voice/figure` link for a public figure whose birth
  /// details the assistant found.
  String buildFigureLink({required String name, String? details}) =>
      Uri(
        scheme: 'parabola',
        host: 'v1',
        path: '/voice/figure',
        queryParameters: {
          'name': name.trim(),
          if (details != null && details.trim().isNotEmpty)
            'details': details.trim(),
        },
      ).toString();

  /// A link that opens a saved chart by its spoken name.
  String buildOpenChartLink(String name) => Uri(
        scheme: 'parabola',
        host: 'v1',
        path: '/voice/open',
        queryParameters: {'name': name.trim()},
      ).toString();

  /// A link that saves any moment by free-text date, time and place.
  String buildMomentLink({required String at, String? place, String? name}) =>
      Uri(
        scheme: 'parabola',
        host: 'v1',
        path: '/voice/moment',
        queryParameters: {
          'at': at.trim(),
          if (place != null && place.trim().isNotEmpty) 'place': place.trim(),
          if (name != null && name.trim().isNotEmpty) 'name': name.trim(),
        },
      ).toString();

  Future<String> fetchWebpageText(String rawUrl) async {
    final uri = Uri.tryParse(rawUrl.trim());
    if (uri == null ||
        !uri.hasScheme ||
        (uri.scheme != 'http' && uri.scheme != 'https')) {
      throw ArgumentError('Please enter a valid http:// or https:// URL.');
    }
    if (fetchWebpageOverride != null) {
      return fetchWebpageOverride!(uri.toString());
    }
    final client = HttpClient();
    client.connectionTimeout = const Duration(seconds: 12);
    try {
      final req = await client.getUrl(uri);
      req.headers.set(HttpHeaders.userAgentHeader,
          'PARABOLA-Astrology-Importer/1.0 (+local)');
      req.headers.set(HttpHeaders.acceptHeader,
          'text/html,application/xhtml+xml,text/plain,application/json;q=0.9,*/*;q=0.8');
      final resp = await req.close().timeout(const Duration(seconds: 15));
      if (resp.statusCode < 200 || resp.statusCode >= 400) {
        throw HttpException('HTTP ${resp.statusCode} fetching ${uri.host}',
            uri: uri);
      }
      final chunks = <int>[];
      const maxBytes = 1024 * 1024;
      await for (final c in resp) {
        chunks.addAll(c);
        if (chunks.length >= maxBytes) break;
      }
      final body = utf8.decode(chunks, allowMalformed: true);
      // Preserve Astro-Seek / JSON-LD / meta tags cleanly alongside stripped body up to 250k chars.
      if (body.length > 250000) {
        return body.substring(0, 250000);
      }
      return body;
    } finally {
      client.close(force: true);
    }
  }

  Future<AssistantExtractionOutput> extractWithGemini({
    required String apiKey,
    String? model,
    String? text,
    Uint8List? imageBytes,
    String? imageMimeType,
    String? pageUrl,
  }) async {
    final cleanKey = apiKey.trim();
    if (cleanKey.isEmpty) {
      throw StateError(
          'Gemini API key is empty. Paste a key or use Copy Task Prompt for external AI / offline extraction.');
    }
    final useModel =
        (model != null && model.trim().isNotEmpty) ? model.trim() : _selectedModel;

    if (extractWithGeminiOverride != null) {
      return extractWithGeminiOverride!(
        apiKey: cleanKey,
        model: useModel,
        text: text,
        imageBytes: imageBytes,
        imageMimeType: imageMimeType,
        pageUrl: pageUrl,
      );
    }

    String? effectiveText = text?.trim();
    if ((effectiveText == null || effectiveText.isEmpty) &&
        pageUrl != null &&
        pageUrl.trim().isNotEmpty) {
      effectiveText = await fetchWebpageText(pageUrl);
    }
    if ((effectiveText == null || effectiveText.isEmpty) &&
        (imageBytes == null || imageBytes.isEmpty)) {
      throw StateError(
          'Provide a webpage URL, pasted text, or a screenshot image to extract.');
    }

    final parts = <Map<String, dynamic>>[
      {'text': buildAssistantTaskPrompt(sourceHint: pageUrl)},
    ];
    if (effectiveText != null && effectiveText.isNotEmpty) {
      final snippet = effectiveText.length > 120000
          ? effectiveText.substring(0, 120000)
          : effectiveText;
      parts.add({'text': 'SOURCE TEXT / WEBPAGE:\n$snippet'});
    }
    if (imageBytes != null && imageBytes.isNotEmpty) {
      parts.add({
        'inlineData': {
          'mimeType': imageMimeType ?? 'image/png',
          'data': base64Encode(imageBytes),
        },
      });
    }

    final endpoint = Uri.parse(
        'https://generativelanguage.googleapis.com/v1beta/models/${Uri.encodeComponent(useModel)}:generateContent');
    final client = HttpClient();
    client.connectionTimeout = const Duration(seconds: 15);
    try {
      final req = await client.postUrl(endpoint);
      req.headers.set('x-goog-api-key', cleanKey);
      req.headers.set(HttpHeaders.contentTypeHeader, 'application/json');
      req.add(utf8.encode(jsonEncode({
        'contents': [
          {'role': 'user', 'parts': parts},
        ],
        'generationConfig': {
          'temperature': 0.1,
          'responseMimeType': 'application/json',
        },
      })));
      final resp = await req.close().timeout(const Duration(seconds: 45));
      final body = await resp.transform(utf8.decoder).join();
      if (resp.statusCode < 200 || resp.statusCode >= 300) {
        throw HttpException(
            'Gemini API error (${resp.statusCode}): ${_summarizeErrorBody(body)}',
            uri: endpoint);
      }
      final decoded = jsonDecode(body);
      final normalized = _normalizeGeminiResponseToParabolaJson(decoded);
      return AssistantExtractionOutput(
        rawJsonText: normalized,
        providerLabel: 'Gemini ($useModel)',
      );
    } finally {
      client.close(force: true);
    }
  }

  String _summarizeErrorBody(String body) {
    try {
      final decoded = jsonDecode(body);
      if (decoded is Map && decoded['error'] is Map) {
        final msg = decoded['error']['message']?.toString();
        if (msg != null && msg.isNotEmpty) return msg;
      }
    } catch (_) {}
    return body.length > 240 ? body.substring(0, 240) : body;
  }

  String _normalizeGeminiResponseToParabolaJson(dynamic decoded) {
    String raw = '';
    if (decoded is Map && decoded['candidates'] is List) {
      final cands = decoded['candidates'] as List;
      if (cands.isNotEmpty && cands.first is Map) {
        final content = (cands.first as Map)['content'];
        if (content is Map && content['parts'] is List) {
          final buf = StringBuffer();
          for (final p in (content['parts'] as List).whereType<Map>()) {
            final t = p['text']?.toString();
            if (t != null) buf.writeln(t);
          }
          raw = buf.toString().trim();
        }
      }
    }
    if (raw.isEmpty) {
      throw StateError('Gemini returned an empty response.');
    }
    raw = _stripCodeFences(raw);
    final parsed = jsonDecode(raw);
    if (parsed is Map) {
      final copy = Map<String, dynamic>.from(parsed);
      copy.putIfAbsent('schema', () => 'parabola-extract-v1');
      if (copy['charts'] is! List) {
        copy['charts'] = <dynamic>[];
      }
      return const JsonEncoder.withIndent('  ').convert(copy);
    }
    if (parsed is List) {
      return const JsonEncoder.withIndent('  ').convert({
        'schema': 'parabola-extract-v1',
        'charts': parsed,
      });
    }
    throw StateError('Gemini output was not valid chart JSON.');
  }

  String _stripCodeFences(String text) {
    var t = text.trim();
    if (t.startsWith('```')) {
      final firstNl = t.indexOf('\n');
      if (firstNl >= 0) {
        t = t.substring(firstNl + 1);
      }
      if (t.endsWith('```')) {
        t = t.substring(0, t.length - 3);
      }
    }
    return t.trim();
  }
}
