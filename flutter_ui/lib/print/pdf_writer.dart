import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

/// A page's pixels, compressed and ready to embed. Build it in an isolate: it
/// walks every pixel.
class PdfPageImage {
  final int width, height;
  final bool gray;
  final Uint8List data;
  const PdfPageImage(this.width, this.height, this.gray, this.data);

  /// Packs straight RGBA pixels, flattened onto white, with PNG "up" row
  /// prediction: mostly blank pages shrink to a few dozen kilobytes.
  factory PdfPageImage.fromRgba(Uint8List rgba, int width, int height, {bool gray = false}) {
    final n = gray ? 1 : 3;
    final stride = width * n;
    final out = Uint8List((stride + 1) * height);
    final prev = Uint8List(stride), row = Uint8List(stride);
    var o = 0, i = 0;
    for (var y = 0; y < height; y++) {
      for (var x = 0, r = 0; x < width; x++, i += 4) {
        final a = rgba[i + 3], pad = 255 * (255 - a);
        final red = (rgba[i] * a + pad) ~/ 255;
        final green = (rgba[i + 1] * a + pad) ~/ 255;
        final blue = (rgba[i + 2] * a + pad) ~/ 255;
        if (gray) {
          row[r++] = (red * 299 + green * 587 + blue * 114) ~/ 1000;
        } else {
          row[r++] = red;
          row[r++] = green;
          row[r++] = blue;
        }
      }
      out[o++] = 2; // PNG filter type: up
      for (var r = 0; r < stride; r++) {
        out[o++] = row[r] - prev[r]; // Uint8List wraps mod 256
      }
      prev.setAll(0, row);
    }
    return PdfPageImage(width, height, gray, Uint8List.fromList(ZLibEncoder(level: 6).convert(out)));
  }
}

/// Writes a PDF whose pages are full-page images, [widthPt] x [heightPt] each.
///
/// Pages are images on purpose: Flutter shapes every script the app supports
/// (Arabic, Devanagari, Tamil, CJK) and draws the charts, which PDF text
/// operators and the pure-Dart PDF packages cannot do.
// shortcut: text is not selectable; add an invisible text layer if people ask for search.
Uint8List writePdf({
  required List<PdfPageImage> pages,
  required double widthPt,
  required double heightPt,
  required String title,
  String? language,
}) {
  final out = BytesBuilder(copy: false);
  final offsets = <int>[];
  void text(String s) => out.add(latin1.encode(s));
  void object(String dict, [Uint8List? stream]) {
    offsets.add(out.length);
    text('${offsets.length} 0 obj\n');
    if (stream == null) {
      text('$dict\n');
    } else {
      text('${dict.substring(0, dict.length - 2)} /Length ${stream.length} >>\nstream\n');
      out.add(stream);
      text('\nendstream\n');
    }
    text('endobj\n');
  }

  String n(double v) => v.toStringAsFixed(2);
  // Text strings are UTF-16BE with a byte-order mark, as hex.
  String hex(String s) =>
      '<FEFF${s.codeUnits.map((c) => c.toRadixString(16).padLeft(4, '0')).join().toUpperCase()}>';

  out.add(const [0x25, 0x50, 0x44, 0x46, 0x2D, 0x31, 0x2E, 0x34, 0x0A, 0x25, 0xE2, 0xE3, 0xCF, 0xD3, 0x0A]); // %PDF-1.4
  final lang = language == null ? '' : ' /Lang ${hex(language)}';
  object('<< /Type /Catalog /Pages 2 0 R$lang /ViewerPreferences << /DisplayDocTitle true >> >>');
  object('<< /Type /Pages /Count ${pages.length} /Kids [${[for (var i = 0; i < pages.length; i++) '${4 + i * 3} 0 R'].join(' ')}] >>');
  object('<< /Title ${hex(title)} /Creator (PARABOLA) /Producer (PARABOLA) >>');
  for (final p in pages) {
    final id = offsets.length + 1;
    object('<< /Type /Page /Parent 2 0 R /MediaBox [0 0 ${n(widthPt)} ${n(heightPt)}] '
        '/Resources << /XObject << /Im ${id + 2} 0 R >> >> /Contents ${id + 1} 0 R >>');
    object('<< >>', latin1.encode('q ${n(widthPt)} 0 0 ${n(heightPt)} 0 0 cm /Im Do Q'));
    object(
      '<< /Type /XObject /Subtype /Image /Width ${p.width} /Height ${p.height} '
      '/ColorSpace /${p.gray ? 'DeviceGray' : 'DeviceRGB'} /BitsPerComponent 8 /Filter /FlateDecode '
      '/DecodeParms << /Predictor 15 /Colors ${p.gray ? 1 : 3} /BitsPerComponent 8 /Columns ${p.width} >> >>',
      p.data,
    );
  }
  final xref = out.length;
  text('xref\n0 ${offsets.length + 1}\n0000000000 65535 f \n');
  for (final o in offsets) {
    text('${o.toString().padLeft(10, '0')} 00000 n \n');
  }
  text('trailer\n<< /Size ${offsets.length + 1} /Root 1 0 R /Info 3 0 R >>\nstartxref\n$xref\n%%EOF\n');
  return out.takeBytes();
}
