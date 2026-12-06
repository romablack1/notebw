import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:notebw/note.dart';

void main() {
  group('Note card preview and statistics', () {
    test('Markdown preview removes formatting markers and keeps list structure', () {
      const markdown = '''
# Заголовок

**Важный** текст и *курсив*.

1) Первый пункт
2) Второй пункт
- [ ] Проверить файл

```dart
final answer_value = 42;
```
''';
      final plain = markdownToPlainText(markdown);

      expect(plain, contains('Заголовок'));
      expect(plain, contains('Важный текст и курсив.'));
      expect(plain, contains('1) Первый пункт'));
      expect(plain, contains('2) Второй пункт'));
      expect(plain, contains('☐ Проверить файл'));
      expect(plain, contains('final answer_value = 42;'));
      expect(plain, isNot(contains('**')));
      expect(plain, isNot(contains('```')));
      expect(markdownToPlainText('Use `snake_case` here.'), contains('snake_case'));
    });

    test('card Markdown preview preserves formatting instead of flattening it', () {
      final note = Note(
        id: 'markdown-card',
        content: '# Заголовок\n\n**Важный** текст, *курсив*, `snake_case`.\n\n> Цитата',
      );
      expect(note.previewMarkdown, contains('# Заголовок'));
      expect(note.previewMarkdown, contains('**Важный**'));
      expect(note.previewMarkdown, contains('*курсив*'));
      expect(note.previewMarkdown, contains('`snake_case`'));
      expect(note.previewMarkdown, contains('> Цитата'));
    });

    test('long card preview truncates at a readable word boundary', () {
      final note = Note(id: 'long-preview', content: 'Оченьдлинныйтекст ' * 200);
      expect(note.previewMarkdown.length, lessThanOrEqualTo(440));
      expect(note.previewMarkdown, endsWith('…'));
      expect(note.previewMarkdown, isNotEmpty);
    });

    test('card preview renders friendly numbering as Markdown lists and visible checklist boxes', () {
      final preview = compactMarkdownPreview('1) Первый пункт\n2) Второй пункт\n- [ ] Проверить файл\n- [x] Готово');
      expect(preview, contains('1. Первый пункт'));
      expect(preview, contains('2. Второй пункт'));
      expect(preview, contains('☐ Проверить файл'));
      expect(preview, contains('☑ Готово'));
    });

    test('truncated card preview adds only one ellipsis marker', () {
      final preview = compactMarkdownPreview('Короткая строка\n${'слово ' * 300}', maxLines: 5, maxChars: 80);
      expect(preview, endsWith('…'));
      expect(preview, isNot(endsWith('……')));
    });

    test('Quill Delta is preferred for visible text and counts', () {
      final note = Note(
        id: 'delta-note',
        title: 'Delta',
        content: 'Привет мир',
        richTextDelta: jsonEncode([
          {'insert': 'Привет мир'},
          {'insert': '\n'},
        ]),
      );

      expect(note.plainTextContent, 'Привет мир\n');
      expect(note.previewText, 'Привет мир');
      expect(note.wordCount, 2);
      expect(note.characterCount, 10);
    });

    test('malformed Delta falls back to readable Markdown', () {
      final note = Note(
        id: 'bad-delta',
        content: '## Заголовок\n\n**текст**',
        richTextDelta: '{broken json',
      );

      expect(note.previewText, 'Заголовок\n\nтекст');
      expect(note.wordCount, 2);
      expect(note.characterCount, 16);
    });

    test('character count counts visible graphemes and excludes only Quill terminal newline', () {
      final note = Note(
        id: 'grapheme-count',
        richTextDelta: jsonEncode([
          {'insert': 'A😀e\u0301'},
          {'insert': '\n'},
        ]),
      );

      // A, emoji, and e + combining acute accent are three visible characters.
      expect(note.characterCount, 3);
    });

    test('character count retains user-entered trailing blank lines', () {
      final note = Note(
        id: 'trailing-lines',
        richTextDelta: jsonEncode([
          {'insert': 'a\n\n'},
        ]),
      );

      // The final newline is Quill's mandatory terminator; the preceding one
      // was entered by the user and remains part of the count.
      expect(note.characterCount, 2);
    });

    test('modified label contains the local time', () {
      final note = Note(
        id: 'modified-label',
        modified: DateTime.now(),
      );

      expect(note.modifiedLabel, contains(':'));
    });
  });
}
