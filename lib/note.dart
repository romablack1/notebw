import 'dart:convert';
import 'dart:math';

import 'package:characters/characters.dart';

/// One record in the local knowledge base. Content is plain Markdown and has
/// deliberately no application-level length limit.
class Note {
  final String id;
  String title;
  String content;
  List<String> tags;
  String folder;
  String type; // note, case, evidence, person, asset, event
  String status;
  String severity;
  String? caseId;
  double? canvasX;
  double? canvasY;
  List<NoteAttachment> attachments;
  List<NoteRelation> relations;
  /// Quill Delta JSON for WYSIWYG fidelity; content remains portable Markdown.
  String? richTextDelta;
  bool isPinned;
  bool isArchived;
  int? colorValue;
  DateTime? deletedAt;
  final DateTime created;
  DateTime modified;

  Note({
    required this.id,
    this.title = '',
    this.content = '',
    List<String>? tags,
    this.folder = '',
    this.type = 'note',
    this.status = 'open',
    this.severity = 'info',
    this.caseId,
    this.canvasX,
    this.canvasY,
    List<NoteAttachment>? attachments,
    List<NoteRelation>? relations,
    this.richTextDelta,
    this.isPinned = false,
    this.isArchived = false,
    this.colorValue,
    this.deletedAt,
    DateTime? created,
    DateTime? modified,
  })  : tags = tags ?? <String>[],
        attachments = attachments ?? <NoteAttachment>[],
        relations = relations ?? <NoteRelation>[],
        created = created ?? DateTime.now(),
        modified = modified ?? DateTime.now();

  factory Note.create({String type = 'note', String? caseId}) {
    final now = DateTime.now();
    final suffix = Random.secure().nextInt(1 << 32).toRadixString(16);
    final title = switch (type) {
      'case' => 'Новое расследование',
      'evidence' => 'Новое свидетельство',
      'person' => 'Новая персона',
      'asset' => 'Новый объект',
      'event' => 'Новое событие',
      'checklist' => 'Новый список',
      _ => 'Новая заметка',
    };
    return Note(
      id: '${now.microsecondsSinceEpoch}_$suffix',
      title: title,
      type: type,
      caseId: caseId,
    );
  }

  factory Note.fromJson(Map<String, dynamic> json) => Note(
        id: (json['id'] ?? '${DateTime.now().microsecondsSinceEpoch}').toString(),
        title: json['title'] as String? ?? '',
        content: json['content'] as String? ?? '',
        tags: List<String>.from(json['tags'] as List? ?? const []),
        folder: json['folder'] as String? ?? '',
        type: json['type'] as String? ?? 'note',
        status: json['status'] as String? ?? 'open',
        severity: json['severity'] as String? ?? 'info',
        caseId: json['caseId'] as String?,
        canvasX: (json['canvasX'] as num?)?.toDouble(),
        canvasY: (json['canvasY'] as num?)?.toDouble(),
        attachments: (json['attachments'] as List? ?? const [])
            .whereType<Map>()
            .map((e) => NoteAttachment.fromJson(Map<String, dynamic>.from(e)))
            .toList(),
        relations: (json['relations'] as List? ?? const [])
            .whereType<Map>()
            .map((e) => NoteRelation.fromJson(Map<String, dynamic>.from(e)))
            .toList(),
        richTextDelta: json['richTextDelta'] as String?,
        isPinned: json['isPinned'] as bool? ?? false,
        isArchived: json['isArchived'] as bool? ?? false,
        colorValue: (json['colorValue'] as num?)?.toInt(),
        deletedAt: DateTime.tryParse(json['deletedAt'] as String? ?? ''),
        created: DateTime.tryParse(json['created'] as String? ?? '') ?? DateTime.now(),
        modified: DateTime.tryParse(json['modified'] as String? ?? '') ?? DateTime.now(),
      );

  Map<String, dynamic> toJson() => {
        'id': id,
        'title': title,
        'content': content,
        'tags': tags,
        'folder': folder,
        'type': type,
        'status': status,
        'severity': severity,
        'caseId': caseId,
        'canvasX': canvasX,
        'canvasY': canvasY,
        'attachments': attachments.map((a) => a.toJson()).toList(),
        'relations': relations.map((relation) => relation.toJson()).toList(),
        'richTextDelta': richTextDelta,
        'isPinned': isPinned,
        'isArchived': isArchived,
        'colorValue': colorValue,
        'deletedAt': deletedAt?.toIso8601String(),
        'created': created.toIso8601String(),
        'modified': modified.toIso8601String(),
      };

  List<String> get wikiLinks {
    final source = StringBuffer(content);
    final delta = richTextDelta;
    if (delta != null && delta.isNotEmpty) {
      try {
        final decoded = jsonDecode(delta);
        if (decoded is List) {
          for (final operation in decoded.whereType<Map>()) {
            final insert = operation['insert'];
            if (insert is String) source.write(insert);
          }
        }
      } catch (_) {
        // Markdown remains the portable source if rich text metadata is damaged.
      }
    }
    return RegExp(r'\[\[([^\]]+)\]\]')
        .allMatches(source.toString())
        .map((m) => m.group(1)!.trim())
        .where((s) => s.isNotEmpty)
        .toSet()
        .toList();
  }

  void updateTags() {
    final found = RegExp(r'(?<!\w)#([\w\u0400-\u04FF-]+)')
        .allMatches(content)
        .map((m) => m.group(1)!.toLowerCase())
        .toSet();
    tags = found.toList()..sort();
  }

  String get shortDate {
    const months = ['янв','фев','мар','апр','май','июн','июл','авг','сен','окт','ноя','дек'];
    return '${modified.day} ${months[modified.month - 1]}';
  }

  /// Text visible to the reader, without Markdown markers or Quill attributes.
  /// Rich Delta is preferred so formatting does not inflate character counts.
  String get plainTextContent {
    final delta = richTextDelta;
    if (delta != null && delta.isNotEmpty) {
      try {
        final decoded = jsonDecode(delta);
        if (decoded is List) {
          final buffer = StringBuffer();
          for (final operation in decoded.whereType<Map>()) {
            final insert = operation['insert'];
            if (insert is String) {
              buffer.write(insert);
            }
          }
          final richText = buffer.toString();
          if (richText.trim().isNotEmpty) return richText;
        }
      } catch (_) {
        // Fall back to the portable Markdown content if Delta is malformed.
      }
    }
    return markdownToPlainText(content);
  }

  /// Markdown excerpt for rich card rendering. Unlike previewText, this
  /// deliberately preserves headings, emphasis, links, quotes and code so the
  /// card preview looks like the actual note rather than flattened plain text.
  String get previewMarkdown => compactMarkdownPreview(
        content.trim().isNotEmpty ? content.trim() : plainTextContent.trim(),
      );

  /// Compact readable excerpt for legacy plain-text consumers and statistics.
  String get previewText {
    final source = content.trim().isNotEmpty
        ? markdownToPlainText(content)
        : plainTextContent;
    final lines = source
        .replaceAll('\r\n', '\n')
        .replaceAll('\r', '\n')
        .split('\n')
        .map((line) => line.replaceAll(RegExp(r'[\t ]+'), ' ').trim())
        .toList();
    final compact = <String>[];
    var previousWasEmpty = false;
    for (final line in lines) {
      final empty = line.isEmpty;
      if (empty) {
        if (compact.isNotEmpty && !previousWasEmpty) compact.add('');
      } else {
        compact.add(line);
      }
      previousWasEmpty = empty;
    }
    while (compact.isNotEmpty && compact.last.isEmpty) {
      compact.removeLast();
    }
    return compact.join('\n');
  }

  int get wordCount {
    final text = countableText.trim();
    if (text.isEmpty) return 0;
    return text.split(RegExp(r'\s+')).where((word) => word.isNotEmpty).length;
  }

  /// Excludes exactly Quill's required terminal newline, but preserves any
  /// additional trailing blank lines entered by the user.
  String get countableText => plainTextContent.replaceFirst(RegExp(r'\n$'), '');

  /// Counts user-perceived characters (grapheme clusters), including spaces
  /// and punctuation, rather than UTF-16 units or raw Unicode code points.
  int get characterCount => countableText.characters.length;

  String get modifiedLabel {
    final value = modified.toLocal();
    final now = DateTime.now();
    final today = DateTime(now.year, now.month, now.day);
    final date = DateTime(value.year, value.month, value.day);
    final time = '${value.hour.toString().padLeft(2, '0')}:${value.minute.toString().padLeft(2, '0')}';
    const months = ['янв', 'фев', 'мар', 'апр', 'май', 'июн', 'июл', 'авг', 'сен', 'окт', 'ноя', 'дек'];
    if (date == today) return 'сегодня, $time';
    if (date == today.subtract(const Duration(days: 1))) return 'вчера, $time';
    final dayMonth = '${value.day} ${months[value.month - 1]}';
    return value.year == now.year ? '$dayMonth, $time' : '$dayMonth ${value.year}, $time';
  }

  String get typeLabel => switch (type) {
        'case' => 'Расследование',
        'evidence' => 'Материал',
        'person' => 'Персона',
        'asset' => 'Объект',
        'event' => 'Событие',
        'checklist' => 'Список',
        _ => 'Заметка',
      };
}


/// Limits the Markdown rendered in a masonry card without stripping its
/// semantic formatting. It keeps whole lines and closes an open fenced block.
String compactMarkdownPreview(String markdown, {int maxLines = 12, int maxChars = 420}) {
  // Use Markdown's standard ordered-list marker in previews. Quill and the
  // editor accept the friendly `1) ` syntax, while CommonMark renderers expect
  // `1. ` for a semantic ordered list.
  final normalized = markdown
      .replaceAll('\r\n', '\n')
      .replaceAll('\r', '\n')
      .replaceAllMapped(
        RegExp(r'^(\s*)(\d{1,4})\)(?=\s+)', multiLine: true),
        (match) => '${match.group(1)}${match.group(2)}.',
      )
      .replaceAllMapped(
        RegExp(r'^(\s*)[-*+]\s+\[([ xX])\]\s+', multiLine: true),
        (match) => '${match.group(1)}${match.group(2)!.trim().isEmpty ? '☐' : '☑'} ',
      )
      .trim();
  if (normalized.isEmpty) return '';

  final output = <String>[];
  var visibleLines = 0;
  var charCount = 0;
  var inFence = false;
  var truncated = false;
  var partialLineAdded = false;
  for (final line in normalized.split('\n')) {
    final isFence = RegExp(r'^\s*(```|~~~)').hasMatch(line);
    final nextVisibleLines = line.trim().isEmpty ? visibleLines : visibleLines + 1;
    final separatorLength = output.isEmpty ? 0 : 1;
    final nextCharCount = charCount + line.runes.length + separatorLength;
    if (nextVisibleLines > maxLines || nextCharCount > maxChars) {
      final remaining = maxChars - charCount - separatorLength;
      if (nextVisibleLines <= maxLines && remaining >= 24) {
        final runes = line.runes.toList();
        var cut = remaining.clamp(0, runes.length).toInt();
        final candidate = String.fromCharCodes(runes.take(cut));
        final wordBoundary = candidate.lastIndexOf(' ');
        if (wordBoundary >= (remaining * .6).floor()) cut = wordBoundary;
        final partial = String.fromCharCodes(runes.take(cut)).trimRight();
        if (partial.isNotEmpty) {
          output.add('$partial…');
          partialLineAdded = true;
        }
      }
      truncated = true;
      break;
    }
    output.add(line);
    visibleLines = nextVisibleLines;
    charCount = nextCharCount;
    if (isFence) inFence = !inFence;
  }
  while (output.isNotEmpty && output.last.trim().isEmpty) {
    output.removeLast();
  }
  if (truncated) {
    if (inFence) output.add('```');
    if (!partialLineAdded) output.add('…');
  }
  return output.join('\n');
}

/// Turns Markdown into readable text for note-card excerpts and statistics.
/// It deliberately keeps list markers and code contents, while removing the
/// syntax characters that should not be counted or shown to the reader.
String markdownToPlainText(String markdown) {
  final preservedCode = <String>[];
  String preserveCode(String value) {
    final marker = '\uE000NBW${preservedCode.length}\uE001';
    preservedCode.add(value);
    return marker;
  }

  var text = markdown
      // Protect code so underscores, paths and symbols are not mistaken for Markdown.
      .replaceAllMapped(
        RegExp(r'^[ \t]*```[^\n]*\n([\s\S]*?)\n[ \t]*```', multiLine: true),
        (match) => preserveCode(match.group(1)!),
      )
      .replaceAllMapped(
        RegExp(r'`([^`\n]+)`'),
        (match) => preserveCode(match.group(1)!),
      )
      .replaceAllMapped(
        RegExp(r'!\[([^\]]*)\]\([^)]+\)'),
        (match) => match.group(1)?.trim().isNotEmpty == true
            ? match.group(1)!.trim()
            : 'Изображение',
      )
      .replaceAllMapped(
        RegExp(r'\[([^\]]+)\]\([^)]+\)'),
        (match) => match.group(1)!,
      )
      .replaceAll(RegExp(r'^ {0,3}#{1,6}[ \t]*', multiLine: true), '')
      .replaceAll(RegExp(r'^[ \t]*[-*+][ \t]+\[[ xX]\][ \t]*', multiLine: true), '☐ ')
      .replaceAll(RegExp(r'^[ \t]*[-*+][ \t]+', multiLine: true), '• ')
      .replaceAllMapped(
        RegExp(r'^[ \t]*(\d+[.)])[ \t]+', multiLine: true),
        (match) => '${match.group(1)} ',
      )
      .replaceAll(RegExp(r'^[ \t]*>+[ \t]?', multiLine: true), '')
      .replaceAll(RegExp(r'^[ \t]*(?:---+|___+|\*\*\*+)[ \t]*$', multiLine: true), '')
      .replaceAllMapped(
        RegExp(r'\[\[([^\]]+)\]\]'),
        (match) => match.group(1)!,
      )
      .replaceAll(RegExp(r'<[^>]+>'), ' ')
      .replaceAll(RegExp(r'(\*\*|__|~~|(?<!\\)[*_])'), '');

  for (var index = 0; index < preservedCode.length; index++) {
    text = text.replaceAll('\uE000NBW$index\uE001', preservedCode[index]);
  }
  return text;
}

class NoteAttachment {
  final String id;
  final String name;
  final String storedName;
  final String mimeType;
  final int size;
  final String sha256;
  final DateTime added;

  const NoteAttachment({
    required this.id,
    required this.name,
    required this.storedName,
    this.mimeType = 'application/octet-stream',
    this.size = 0,
    this.sha256 = '',
    required this.added,
  });

  factory NoteAttachment.fromJson(Map<String, dynamic> json) => NoteAttachment(
        id: json['id'] as String? ?? '',
        name: json['name'] as String? ?? 'Файл',
        storedName: json['storedName'] as String? ?? '',
        mimeType: json['mimeType'] as String? ?? 'application/octet-stream',
        size: (json['size'] as num?)?.toInt() ?? 0,
        sha256: json['sha256'] as String? ?? '',
        added: DateTime.tryParse(json['added'] as String? ?? '') ?? DateTime.now(),
      );

  Map<String, dynamic> toJson() => {
        'id': id,
        'name': name,
        'storedName': storedName,
        'mimeType': mimeType,
        'size': size,
        'sha256': sha256,
        'added': added.toIso8601String(),
      };
}


/// Explicit directed connection between two knowledge records.
/// Kept separately from note text so links can be created on the graph canvas.
class NoteRelation {
  final String targetId;
  final String label;
  final DateTime createdAt;

  const NoteRelation({
    required this.targetId,
    this.label = 'связано',
    required this.createdAt,
  });

  factory NoteRelation.fromJson(Map<String, dynamic> json) => NoteRelation(
        targetId: json['targetId'] as String? ?? '',
        label: json['label'] as String? ?? 'связано',
        createdAt: DateTime.tryParse(json['createdAt'] as String? ?? '') ?? DateTime.now(),
      );

  Map<String, dynamic> toJson() => {
        'targetId': targetId,
        'label': label,
        'createdAt': createdAt.toIso8601String(),
      };
}
