import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_ui/l10n/kb_localizer.dart';

Map<String, dynamic> _rawDecan() => {
      'slug': 'kb://decans/aries-1',
      'title': '♈ Aries Decan I (0°–9°)',
      'subtitle': 'Chaldean Face: Mars',
      'astronomy': 'A uniform 10° arc.',
      'astrology': 'English astrology body.',
      'expansion': {
        'disambiguation': 'English disambiguation.',
        'inDepth': 'English in-depth notes.',
        'ambiguities': [
          {
            'term': 'Face',
            'meanings': [
              {'traditionOrAuthor': 'Picatrix', 'meaning': 'A planetary image.'},
            ],
          },
        ],
        'sources': ['Austin Coppock — 36 Faces (2014)'],
      },
    };

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() {
    KbLocalizer.clearCacheForTest();
  });

  test('localizes a dynamic article and leaves its expansion as the core sent it', () async {
    await KbLocalizer.ensureLoaded('ar');

    final out = KbLocalizer.localizeArticle(_rawDecan(), 'ar');
    expect(out['slug'], 'kb://decans/aries-1');
    expect(out['title'], isNot('♈ Aries Decan I (0°–9°)'));

    // The core localizes the expansion; a second pass here would be redundant.
    expect(out['expansion'], _rawDecan()['expansion']);
  });

  test('English leaves the curated expansion untouched', () {
    final out = KbLocalizer.localizeArticle(_rawDecan(), 'en');
    final expansion = out['expansion'] as Map<String, dynamic>;
    expect(expansion['disambiguation'], 'English disambiguation.');
    expect(expansion['sources'], ['Austin Coppock — 36 Faces (2014)']);
  });
}
