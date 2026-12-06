import 'dart:convert';
import 'package:flutter_test/flutter_test.dart';
import 'package:notebw/note.dart';
import 'package:notebw/note_document.dart';
import 'package:notebw/checklist_helper.dart';

void main() {
  test('a brand-new empty note receives an editable Quill document', () {
    final document = documentForNote(Note.create());
    expect(document.toPlainText(), '\n');
    expect(document.length, 1);
  });

  test('empty or invalid rich Delta safely falls back to Markdown or an empty document', () {
    final emptyDelta = Note(id: 'empty-delta', richTextDelta: '[]');
    expect(documentForNote(emptyDelta).toPlainText(), '\n');
    final invalidDelta = Note(id: 'invalid-delta', richTextDelta: '{broken', content: 'Обычный текст');
    expect(documentForNote(invalidDelta).toPlainText(), 'Обычный текст\n');
  });

  test('checklist builder creates interactive unchecked lines for every task', () {
    final tasks = normalizeChecklistTasks('Проверить сеть\n\nСохранить отчёт');
    final delta = buildChecklistDelta(tasks);
    expect(delta, [
      {'insert': 'Проверить сеть'},
      {'insert': '\n', 'attributes': {'list': 'unchecked'}},
      {'insert': 'Сохранить отчёт'},
      {'insert': '\n', 'attributes': {'list': 'unchecked'}},
    ]);
    expect(buildChecklistMarkdown(tasks), '- [ ] Проверить сеть\n- [ ] Сохранить отчёт');
  });

  test('checklist has a distinct label and survives serialization', () {
    final note = Note.create(type: 'checklist');
    note.content = '- [ ] Проверить список';
    note.richTextDelta = jsonEncode([
      {'insert': 'Проверить список'},
      {'insert': '\n', 'attributes': {'list': 'unchecked'}},
    ]);
    final restored = Note.fromJson(note.toJson());
    expect(restored.type, 'checklist');
    expect(restored.typeLabel, 'Список');
    expect(restored.richTextDelta, contains('unchecked'));
  });

  group('Note model', () {
    test('keeps long content and calculates words', () {
      final content = List.filled(15000, 'evidence').join(' ');
      final note = Note(id: 'long', title: 'Long note', content: content);
      expect(note.wordCount, 15000);
      expect(Note.fromJson(note.toJson()).content, content);
    });

    test('extracts wiki links and tags', () {
      final note = Note(
        id: 'links',
        content: 'See [[Case Alpha]] and [[Evidence 01]]. #osint #утечка',
      );
      expect(note.wikiLinks, containsAll(['Case Alpha', 'Evidence 01']));
      note.updateTags();
      expect(note.tags, containsAll(['osint', 'утечка']));
    });

    test('round-trips trash, pin, archive, colour and rich-text metadata', () {
      final deleted = DateTime.utc(2026, 12, 5, 0, 5);
      const delta = '[{"insert":"See [[Evidence A]]\\n"}]';
      final note = Note(
        id: 'keep-card',
        title: 'Pinned evidence',
        isPinned: true,
        isArchived: false,
        colorValue: 0xFFFFF3C7,
        deletedAt: deleted,
        richTextDelta: delta,
      );
      final restored = Note.fromJson(note.toJson());
      expect(restored.isPinned, isTrue);
      expect(restored.isArchived, isFalse);
      expect(restored.colorValue, 0xFFFFF3C7);
      expect(restored.deletedAt, deleted);
      expect(restored.richTextDelta, delta);
      expect(restored.wikiLinks, contains('Evidence A'));
    });

    test('round-trips explicit graph relations', () {
      final note = Note(id: 'graph-source');
      note.relations.add(NoteRelation(
        targetId: 'graph-target',
        label: 'указывает на',
        createdAt: DateTime.utc(2026, 12, 5),
      ));
      final restored = Note.fromJson(note.toJson());
      expect(restored.relations, hasLength(1));
      expect(restored.relations.single.targetId, 'graph-target');
      expect(restored.relations.single.label, 'указывает на');
    });

    test('round-trips investigation metadata and attachment hashes', () {
      final note = Note.create(type: 'case');
      note.status = 'in_progress';
      note.severity = 'high';
      note.canvasX = .42;
      note.canvasY = .67;
      note.attachments.add(NoteAttachment(
        id: 'att-1',
        name: 'capture.png',
        storedName: 'capture_1.png',
        size: 12,
        sha256: List.filled(64, 'a').join(),
        added: DateTime.utc(2026, 12, 5),
      ));
      final restored = Note.fromJson(note.toJson());
      expect(restored.type, 'case');
      expect(restored.status, 'in_progress');
      expect(restored.severity, 'high');
      expect(restored.canvasX, .42);
      expect(restored.canvasY, .67);
      expect(restored.attachments.single.sha256, List.filled(64, 'a').join());
    });
  });
}
