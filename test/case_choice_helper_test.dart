import 'package:flutter_test/flutter_test.dart';
import 'package:notebw/case_choice_helper.dart';
import 'package:notebw/note.dart';

void main() {
  group('uniqueCasesByTitle', () {
    test('shows only one entry for duplicate case titles', () {
      final older = Note(
        id: 'case-older',
        title: 'Новое расследование',
        type: 'case',
        created: DateTime(2026, 12, 4),
      );
      final newer = Note(
        id: 'case-newer',
        title: '  новое   расследование ',
        type: 'case',
        created: DateTime(2026, 12, 5),
      );

      final result = uniqueCasesByTitle([newer, older]);

      expect(result, hasLength(1));
      expect(result.single.id, 'case-older');
    });

    test('keeps the case already linked to the edited note', () {
      final older = Note(
        id: 'case-older',
        title: 'Новое расследование',
        type: 'case',
        created: DateTime(2026, 12, 4),
      );
      final linked = Note(
        id: 'case-linked',
        title: 'Новое расследование',
        type: 'case',
        created: DateTime(2026, 12, 5),
      );

      final result = uniqueCasesByTitle(
        [older, linked],
        preferredId: 'case-linked',
      );

      expect(result, hasLength(1));
      expect(result.single.id, 'case-linked');
    });

    test('keeps differently named cases and separate untitled cases', () {
      final first = Note(id: 'a', title: 'Сканирование', type: 'case');
      final second = Note(id: 'b', title: 'Фишинг', type: 'case');
      final blank1 = Note(id: 'blank-1', title: '', type: 'case');
      final blank2 = Note(id: 'blank-2', title: '', type: 'case');

      final result = uniqueCasesByTitle([first, second, blank1, blank2]);

      expect(result, hasLength(4));
    });
  });
  test('case creation date follows the selected locale format', () {
    final date = DateTime(2026, 12, 6);
    expect(formatCaseCreatedDate(date, languageCode: 'ru'), '06.12.2026');
    expect(formatCaseCreatedDate(date, languageCode: 'en'), '12/06/2026');
    expect(formatCaseCreatedDate(date, languageCode: 'zh'), '2026/12/06');
    expect(formatCaseCreatedDate(date, languageCode: 'ko'), '2026.12.06');
  });

}
