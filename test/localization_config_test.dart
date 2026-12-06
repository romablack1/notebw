import 'package:flutter_test/flutter_test.dart';
import 'package:notebw/app_localizations.dart';
import 'package:notebw/extra_localizations.dart';
import 'package:notebw/extra_localizations_tail.dart';
import 'package:notebw/extra_localizations_types.dart';

void main() {
  test('all language options are registered as Flutter locales', () {
    expect(noteBwSupportedLanguageCodes.length, 13);
    expect(noteBwLanguageOptions.toSet(), noteBwSupportedLanguageCodes);
    expect(noteBwLanguageNames.keys.toSet(), noteBwSupportedLanguageCodes);
    expect(
      noteBwSupportedLocales.map((locale) => locale.languageCode).toSet(),
      noteBwSupportedLanguageCodes,
    );
  });

  test('every offered language translates the investigation starter templates', () {
    const templateKeys = <String>[
      'template.case.goal',
      'template.evidence.title',
      'template.person.title',
      'template.asset.title',
      'template.event.title',
    ];
    for (final language in noteBwLanguageOptions) {
      for (final key in templateKeys) {
        final value = noteBwTranslate(language, key);
        expect(value, isNot(key), reason: '$language / $key');
      }
      expect(noteBwTranslate(language, 'workspace.section'), isNot('workspace.section'));
      expect(noteBwTranslate(language, 'export.sheetName'), isNot('export.sheetName'));
    }
  });

  test('all additional language packs cover the long-tail interface catalog', () {
    const extraLanguages = <String>[
      'es', 'fr', 'it', 'pt', 'pl', 'uk', 'tr', 'zh', 'ja', 'ko',
    ];
    const longTailKeys = <String>[
      'case.pickTitle',
      'editor.autosaveError',
      'files.instructions',
      'files.textNew',
      'graph.removeBody',
      'home.trashConfirm',
      'settings.aboutText',
      'textfile.saveError',
    ];

    for (final language in extraLanguages) {
      expect(noteBwExtraTailCatalog[language]?.length, 165, reason: language);
      for (final key in longTailKeys) {
        expect(
          noteBwTranslate(language, key),
          isNot(key),
          reason: '$language / $key',
        );
      }
      for (final key in noteBwExtraTailCatalog[language]!.keys) {
        final expected = RegExp(r'\{[A-Za-z]+\}')
            .allMatches(noteBwTranslate('en', key))
            .map((match) => match.group(0)!)
            .toList()
          ..sort();
        final actual = RegExp(r'\{[A-Za-z]+\}')
            .allMatches(noteBwTranslate(language, key))
            .map((match) => match.group(0)!)
            .toList()
          ..sort();
        expect(actual, expected, reason: '$language / $key placeholder mismatch');
      }
    }
  });

  test('file type labels are localized in every offered language', () {
    for (final language in noteBwLanguageOptions) {
      expect(noteBwFileTypeCatalog[language]?.length, 9, reason: language);
      for (final key in noteBwFileTypeCatalog[language]!.keys) {
        expect(noteBwTranslate(language, key), isNot(key), reason: '$language / $key');
      }
    }
  });

  test('synchronization warning is translated for all added languages', () {
    expect(noteBwTranslate('es', 'settings.syncWarning'), startsWith('Importante:'));
    expect(noteBwTranslate('tr', 'settings.syncWarning'), startsWith('Önemli:'));
    expect(noteBwTranslate('zh', 'settings.syncWarning'), startsWith('重要提示：'));
    expect(noteBwTranslate('ja', 'settings.syncWarning'), startsWith('重要：'));
    expect(noteBwTranslate('ko', 'settings.syncWarning'), startsWith('중요:'));
  });
}
