import 'package:flutter_test/flutter_test.dart';
import 'package:notebw/app_localizations.dart';
import 'package:notebw/extra_localizations.dart';

void main() {
  test('existing case template headings follow the selected language', () {
    const source = '# Цель и область расследования\n\n'
        '## Краткое описание\n\n'
        'Текст, написанный пользователем, остаётся без изменений.\n';

    final localized = localizedTemplateMarkdown('es', 'case', source);

    expect(localized, contains('# Objetivo y alcance de la investigación'));
    expect(localized, contains('## Resumen'));
    expect(localized, contains('Текст, написанный пользователем, остаётся без изменений.'));
  });

  test('evidence template field labels follow the selected language', () {
    const source = '# Материал / улика\n\n'
        '**Источник и способ получения:**\n\n'
        '**Дата и время (UTC):**\n';

    final localized = localizedTemplateMarkdown('fr', 'evidence', source);

    expect(localized, contains('# Preuve / élément'));
    expect(localized, contains('**Source et méthode d’obtention :**'));
    expect(localized, contains('**Date et heure (UTC) :**'));
  });

  test('custom headings are not translated', () {
    const source = '# Моё собственное название\n\n'
        '## Пользовательский раздел\n';

    expect(
      localizedTemplateMarkdown('en', 'case', source),
      source,
    );
  });
  test('all built-in template labels can switch to every offered language', () {
    const sourceByType = <String, String>{
      'case': '# Цель и область расследования\n\n## Краткое описание\n',
      'evidence': '# Материал / улика\n\n**Источник и способ получения:**\n',
      'person': '# Персона\n\n## Идентификаторы и псевдонимы\n',
      // Legacy Russian heading from older saved asset templates.
      'asset': '# Актив / объект\n\n## Тип:\n',
      'event': '# Событие\n\n## Дата и время (UTC):\n',
    };
    const keyByType = <String, String>{
      'case': 'template.case.goal',
      'evidence': 'template.evidence.title',
      'person': 'template.person.title',
      'asset': 'template.asset.title',
      'event': 'template.event.title',
    };

    for (final language in noteBwLanguageOptions) {
      for (final entry in sourceByType.entries) {
        final translated = localizedTemplateMarkdown(
          language,
          entry.key,
          entry.value,
        );
        expect(
          translated,
          contains('# ${noteBwTranslate(language, keyByType[entry.key]!)}'),
          reason: '$language / ${entry.key}',
        );
      }
    }
  });

}
