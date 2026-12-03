import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_ui/services/platform_service.dart';

void main() {
  test('voice follows the script of what is said', () {
    expect(speechLanguageFor('आप और Meena: 36 में से 24 गुण'), 'hi-IN');
    expect(speechLanguageFor('आप और Meena', appLanguage: 'mr'), 'mr-IN');
    expect(speechLanguageFor('நீங்கள் மற்றும் Meena: 36-க்கு 24'), 'ta-IN');
    expect(speechLanguageFor('You and Meena: 72 out of 100', appLanguage: 'mr'), 'en-US');
    expect(speechLanguageFor('Tú y Meena', appLanguage: 'es'), 'es-ES');
    expect(speechLanguageFor('আপনি এবং মীনা'), 'bn-IN');
  });
}
