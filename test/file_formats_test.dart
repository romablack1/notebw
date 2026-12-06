import 'dart:convert';
import 'dart:io';

import 'package:archive/archive.dart';
import 'package:excel/excel.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:notebw/file_service.dart';
import 'package:notebw/note.dart';
import 'package:notebw/workspace_service.dart';

void main() {
  group('Office exports', () {
    final note = Note(
      id: 'format-test',
      title: 'Отчёт по расследованию',
      content: '# Краткое резюме\n\nТекст с **важным фактом** и `кодом`.\n\n## Хронология\n\n- Первое событие\n- Второе событие\n',
    );

    test('DOCX is a ZIP package with real Word document and heading styles', () {
      final archive = ZipDecoder().decodeBytes(FileService.buildWordBytes(note), verify: true);
      final document = archive.findFile('word/document.xml');
      expect(document, isNotNull);
      expect(archive.findFile('word/styles.xml'), isNotNull);
      final xml = utf8.decode(document!.content as List<int>);
      expect(xml, contains('w:pStyle w:val="Heading1"'));
      expect(xml, contains('w:pStyle w:val="Heading2"'));
      expect(xml, contains('<w:b/>'));
      expect(xml, contains('важным фактом'));
    });

    test('PPTX contains a presentation, master and section slides', () {
      final archive = ZipDecoder().decodeBytes(FileService.buildPowerPointBytes(note), verify: true);
      expect(archive.findFile('ppt/presentation.xml'), isNotNull);
      expect(archive.findFile('ppt/slideMasters/slideMaster1.xml'), isNotNull);
      expect(archive.findFile('ppt/slides/slide1.xml'), isNotNull);
      expect(archive.findFile('ppt/slides/slide2.xml'), isNotNull);
    });
  });

  group('File templates', () {
    test('creates real Office and PDF packages plus editable text templates', () async {
      final docx = await WorkspaceService.buildTemplateBytes('Документ', 'docx');
      expect(ZipDecoder().decodeBytes(docx, verify: true).findFile('word/document.xml'), isNotNull);

      final pptx = await WorkspaceService.buildTemplateBytes('Презентация', 'pptx');
      expect(ZipDecoder().decodeBytes(pptx, verify: true).findFile('ppt/presentation.xml'), isNotNull);

      final xlsx = await WorkspaceService.buildTemplateBytes('Таблица', 'xlsx');
      final workbook = Excel.decodeBytes(xlsx);
      expect(workbook.tables.keys, contains('Лист1'));
      expect(workbook.tables['Лист1']!.rows.length, greaterThan(0));

      final pdf = await WorkspaceService.buildTemplateBytes('PDF', 'pdf');
      expect(utf8.decode(pdf.take(4).toList()), '%PDF');

      final markdown = await WorkspaceService.buildTemplateBytes('Заметка', 'md');
      expect(utf8.decode(markdown), startsWith('# Заметка'));

      final json = await WorkspaceService.buildTemplateBytes('Данные', 'json');
      expect(json, isNotEmpty);
      expect(() => jsonDecode(utf8.decode(json)), returnsNormally);
    });

    test('routes Office documents to the matching editable LibreOffice module', () {
      expect(WorkspaceService.officeLaunchMode('xlsx'), '--calc');
      expect(WorkspaceService.officeLaunchMode('.xls'), '--calc');
      expect(WorkspaceService.officeLaunchMode('pptx'), '--impress');
      expect(WorkspaceService.officeLaunchMode('.ppt'), '--impress');
      expect(WorkspaceService.officeLaunchMode('docx'), '--writer');
      expect(WorkspaceService.officeLaunchMode('.odt'), '--writer');
    });

    test('recognizes safe text formats but not Office binaries', () {
      expect(WorkspaceService.canEditText(File('/tmp/notes.md')), isTrue);
      expect(WorkspaceService.canEditText(File('/tmp/config.json')), isTrue);
      expect(WorkspaceService.canEditText(File('/tmp/source.dart')), isTrue);
      expect(WorkspaceService.canEditText(File('/tmp/report.docx')), isFalse);
      expect(WorkspaceService.canEditText(File('/tmp/deck.pptx')), isFalse);
      expect(WorkspaceService.canEditText(File('/tmp/table.xlsx')), isFalse);
    });

    test('supports common code and configuration templates', () async {
      for (final extension in ['py', 'dart', 'sh', 'sql', 'ini', 'toml', 'env', 'css', 'js', 'ts', 'rs', 'go']) {
        final bytes = await WorkspaceService.buildTemplateBytes('test', extension);
        expect(bytes, isNotEmpty, reason: 'template .$extension should not be empty');
      }
    });
  });
}
