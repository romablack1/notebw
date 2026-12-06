import 'dart:convert';
import 'dart:io';
import 'dart:math';

import 'package:archive/archive.dart';
import 'package:crypto/crypto.dart';
import 'package:excel/excel.dart';
import 'package:file_picker/file_picker.dart';
import 'package:path_provider/path_provider.dart';
import 'package:share_plus/share_plus.dart';

import 'app_localizations.dart';
import 'extra_localizations.dart';
import 'note.dart';
import 'storage.dart';


class BackupImportResult {
  final int notesInArchive;
  final int newNotes;
  final int attachmentsRestored;
  final int workspaceFilesRestored;
  const BackupImportResult({
    required this.notesInArchive,
    required this.newNotes,
    required this.attachmentsRestored,
    this.workspaceFilesRestored = 0,
  });
}

class FileService {
  static Future<void> exportMarkdown(Note note) => _shareText(
        '# ${note.title}\n\n${note.content}\n',
        '${_safe(note.title)}.md',
        'text/markdown',
      );

  static Future<void> exportTxt(Note note) => _shareText(
        '${note.title}\n\n${note.content}\n',
        '${_safe(note.title)}.txt',
        'text/plain',
      );

  /// Exports Markdown structure into editable Word paragraph styles and runs.
  /// This is a portable DOCX export, not a full-fidelity Markdown renderer.
  static Future<void> exportWord(Note note) async {
    await _shareBytes(
      buildWordBytes(note),
      '${_safe(note.title)}.docx',
      'application/vnd.openxmlformats-officedocument.wordprocessingml.document',
    );
  }

  /// Pure OOXML builder exposed for the export smoke tests.
  static List<int> buildWordBytes(Note note) {
    final body = StringBuffer();
    body.write(_wordParagraph(note.title, style: 'Title'));
    var inCodeBlock = false;
    for (final rawLine in note.content.replaceAll('\r\n', '\n').split('\n')) {
      final line = rawLine.trimRight();
      if (line.trim().startsWith('```')) {
        inCodeBlock = !inCodeBlock;
        continue;
      }
      body.write(_wordParagraph(line, code: inCodeBlock));
    }
    final document = '''<?xml version="1.0" encoding="UTF-8" standalone="yes"?>
<w:document xmlns:w="http://schemas.openxmlformats.org/wordprocessingml/2006/main"><w:body>${body.toString()}<w:sectPr><w:pgSz w:w="11906" w:h="16838"/><w:pgMar w:top="1440" w:right="1440" w:bottom="1440" w:left="1440"/></w:sectPr></w:body></w:document>''';
    final archive = Archive();
    _addText(archive, '[Content_Types].xml', '''<?xml version="1.0" encoding="UTF-8" standalone="yes"?>
<Types xmlns="http://schemas.openxmlformats.org/package/2006/content-types"><Default Extension="rels" ContentType="application/vnd.openxmlformats-package.relationships+xml"/><Default Extension="xml" ContentType="application/xml"/><Override PartName="/word/document.xml" ContentType="application/vnd.openxmlformats-officedocument.wordprocessingml.document.main+xml"/><Override PartName="/word/styles.xml" ContentType="application/vnd.openxmlformats-officedocument.wordprocessingml.styles+xml"/></Types>''');
    _addText(archive, '_rels/.rels', '''<?xml version="1.0" encoding="UTF-8" standalone="yes"?>
<Relationships xmlns="http://schemas.openxmlformats.org/package/2006/relationships"><Relationship Id="rId1" Type="http://schemas.openxmlformats.org/officeDocument/2006/relationships/officeDocument" Target="word/document.xml"/></Relationships>''');
    _addText(archive, 'word/document.xml', document);
    _addText(archive, 'word/styles.xml', _wordStylesXml);
    _addText(archive, 'word/_rels/document.xml.rels', '''<?xml version="1.0" encoding="UTF-8" standalone="yes"?><Relationships xmlns="http://schemas.openxmlformats.org/package/2006/relationships"><Relationship Id="rId1" Type="http://schemas.openxmlformats.org/officeDocument/2006/relationships/styles" Target="styles.xml"/></Relationships>''');
    return ZipEncoder().encode(archive) ?? (throw StateError('Не удалось создать DOCX'));
  }

  static String _wordParagraph(String source, {String? style, bool code = false}) {
    var text = source;
    var paragraphStyle = style;
    if (code) {
      paragraphStyle = 'CodeBlock';
    } else {
      final heading = RegExp(r'^(#{1,6})\s+(.+)$').firstMatch(text.trim());
      if (heading != null) {
        paragraphStyle = 'Heading${heading.group(1)!.length}';
        text = heading.group(2)!;
      } else if (text.trimLeft().startsWith('>')) {
        paragraphStyle = 'Quote';
        text = text.trimLeft().substring(1).trimLeft();
      } else if (RegExp(r'^\s*- \[([ xX])\]\s+').hasMatch(text)) {
        final checked = RegExp(r'^\s*- \[([ xX])\]\s+').firstMatch(text)!.group(1)!.toLowerCase() == 'x';
        text = text.replaceFirst(RegExp(r'^\s*- \[([ xX])\]\s+'), checked ? '☑ ' : '☐ ');
      } else if (RegExp(r'^\s*[-*+]\s+').hasMatch(text)) {
        text = text.replaceFirst(RegExp(r'^\s*[-*+]\s+'), '• ');
      }
    }
    final pPr = paragraphStyle == null ? '' : '<w:pPr><w:pStyle w:val="$paragraphStyle"/></w:pPr>';
    return '<w:p>$pPr${_wordInlineRuns(text)}</w:p>';
  }

  static String _wordInlineRuns(String text) {
    final pattern = RegExp(r'(\*\*.+?\*\*|__.+?__|`.+?`|\*[^*]+?\*|_[^_]+?_|\[[^\]]+\]\([^)]+\)|\[\[[^\]]+\]\])');
    final out = StringBuffer();
    var cursor = 0;
    for (final match in pattern.allMatches(text)) {
      if (match.start > cursor) out.write(_wordRun(text.substring(cursor, match.start)));
      final token = match.group(0)!;
      if (token.startsWith('**') || token.startsWith('__')) {
        out.write(_wordRun(token.substring(2, token.length - 2), bold: true));
      } else if (token.startsWith('`')) {
        out.write(_wordRun(token.substring(1, token.length - 1), code: true));
      } else if (token.startsWith('*') || token.startsWith('_')) {
        out.write(_wordRun(token.substring(1, token.length - 1), italic: true));
      } else if (token.startsWith('[[')) {
        out.write(_wordRun(token.substring(2, token.length - 2)));
      } else {
        final link = RegExp(r'^\[([^\]]+)\]\(([^)]+)\)$').firstMatch(token);
        out.write(_wordRun(link == null ? token : '${link.group(1)} (${link.group(2)})'));
      }
      cursor = match.end;
    }
    if (cursor < text.length) out.write(_wordRun(text.substring(cursor)));
    return out.isEmpty ? '<w:r><w:t></w:t></w:r>' : out.toString();
  }

  static String _wordRun(String value, {bool bold = false, bool italic = false, bool code = false}) {
    final properties = StringBuffer();
    if (bold) properties.write('<w:b/>');
    if (italic) properties.write('<w:i/>');
    if (code) properties.write('<w:rFonts w:ascii="Consolas" w:hAnsi="Consolas"/><w:color w:val="777777"/>');
    final rPr = properties.isEmpty ? '' : '<w:rPr>${properties.toString()}</w:rPr>';
    return '<w:r>$rPr<w:t xml:space="preserve">${_xml(value)}</w:t></w:r>';
  }

  static String get _wordStylesXml => '''<?xml version="1.0" encoding="UTF-8" standalone="yes"?>
<w:styles xmlns:w="http://schemas.openxmlformats.org/wordprocessingml/2006/main"><w:style w:type="paragraph" w:default="1" w:styleId="Normal"><w:name w:val="Normal"/><w:rPr><w:rFonts w:ascii="Aptos" w:hAnsi="Aptos"/><w:sz w:val="22"/></w:rPr></w:style><w:style w:type="paragraph" w:styleId="Title"><w:name w:val="Title"/><w:basedOn w:val="Normal"/><w:pPr><w:spacing w:after="240"/></w:pPr><w:rPr><w:b/><w:sz w:val="36"/></w:rPr></w:style><w:style w:type="paragraph" w:styleId="Quote"><w:name w:val="Quote"/><w:basedOn w:val="Normal"/><w:pPr><w:ind w:left="360"/><w:spacing w:before="80" w:after="80"/></w:pPr><w:rPr><w:i/><w:color w:val="666666"/></w:rPr></w:style><w:style w:type="paragraph" w:styleId="CodeBlock"><w:name w:val="Code Block"/><w:basedOn w:val="Normal"/><w:pPr><w:shd w:fill="F2F2F2"/><w:ind w:left="180"/></w:pPr><w:rPr><w:rFonts w:ascii="Consolas" w:hAnsi="Consolas"/><w:sz w:val="18"/></w:rPr></w:style><w:style w:type="paragraph" w:styleId="Heading1"><w:name w:val="heading 1"/><w:basedOn w:val="Normal"/><w:pPr><w:keepNext/><w:spacing w:before="300" w:after="120"/></w:pPr><w:rPr><w:b/><w:sz w:val="32"/></w:rPr></w:style><w:style w:type="paragraph" w:styleId="Heading2"><w:name w:val="heading 2"/><w:basedOn w:val="Normal"/><w:pPr><w:keepNext/><w:spacing w:before="260" w:after="100"/></w:pPr><w:rPr><w:b/><w:sz w:val="28"/></w:rPr></w:style><w:style w:type="paragraph" w:styleId="Heading3"><w:name w:val="heading 3"/><w:basedOn w:val="Normal"/><w:rPr><w:b/><w:sz w:val="24"/></w:rPr></w:style><w:style w:type="paragraph" w:styleId="Heading4"><w:name w:val="heading 4"/><w:basedOn w:val="Normal"/><w:rPr><w:b/><w:sz w:val="22"/></w:rPr></w:style><w:style w:type="paragraph" w:styleId="Heading5"><w:name w:val="heading 5"/><w:basedOn w:val="Normal"/><w:rPr><w:b/><w:sz w:val="21"/></w:rPr></w:style><w:style w:type="paragraph" w:styleId="Heading6"><w:name w:val="heading 6"/><w:basedOn w:val="Normal"/><w:rPr><w:b/><w:sz w:val="20"/></w:rPr></w:style></w:styles>''';

  static Future<void> exportExcel(
    List<Note> notes, {
    String languageCode = 'ru',
  }) async {
    final book = Excel.createExcel();
    final defaultSheet = book.getDefaultSheet();
    final sheetName = noteBwTranslate(languageCode, 'export.sheetName');
    if (defaultSheet != null && defaultSheet != sheetName) book.delete(defaultSheet);
    final sheet = book[sheetName];
    final headers = noteBwExcelHeadersForLanguage(languageCode);
    for (var c = 0; c < headers.length; c++) {
      final cell = sheet.cell(CellIndex.indexByColumnRow(columnIndex: c, rowIndex: 0));
      cell.value = TextCellValue(headers[c]);
      cell.cellStyle = CellStyle(bold: true);
    }
    var rowIndex = 1;
    for (final n in notes) {
      const maxCellChars = 30000; // Excel cells are limited to 32,767 characters.
      final chunks = <String>[];
      if (n.content.isEmpty) {
        chunks.add('');
      } else {
        for (var start = 0; start < n.content.length; start += maxCellChars) {
          final end = min(start + maxCellChars, n.content.length);
          chunks.add(n.content.substring(start, end));
        }
      }
      for (var part = 0; part < chunks.length; part++) {
        final statusKey = switch (n.status) {
          'in_progress' => 'editor.status.inProgress',
          'closed' => 'editor.status.closed',
          'archived' => 'editor.status.archived',
          _ => 'editor.status.open',
        };
        final priorityKey = switch (n.severity) {
          'low' => 'editor.priority.low',
          'medium' => 'editor.priority.medium',
          'high' => 'editor.priority.high',
          'critical' => 'editor.priority.critical',
          _ => 'editor.priority.info',
        };
        final values = [
          n.title,
          noteBwTranslate(languageCode, 'type.${n.type}'),
          chunks[part],
          '${part + 1}/${chunks.length}',
          n.tags.join(', '),
          n.folder,
          noteBwTranslate(languageCode, statusKey),
          noteBwTranslate(languageCode, priorityKey),
          '${n.wordCount}',
          n.created.toIso8601String(),
          n.modified.toIso8601String(),
        ];
        for (var c = 0; c < values.length; c++) {
          sheet.cell(CellIndex.indexByColumnRow(columnIndex: c, rowIndex: rowIndex)).value = TextCellValue(values[c]);
        }
        rowIndex++;
      }
    }
    final bytes = book.encode();
    if (bytes == null) throw StateError('Не удалось создать XLSX');
    await _shareBytes(bytes, 'notebw_materials.xlsx',
        'application/vnd.openxmlformats-officedocument.spreadsheetml.sheet');
  }

  /// Creates a simple, editable PowerPoint deck with slides based on Markdown
  /// headings/sections. It is an outline export, not a full presentation editor.
  static Future<void> exportPowerPoint(Note note) async {
    await _shareBytes(
      buildPowerPointBytes(note),
      '${_safe(note.title)}.pptx',
      'application/vnd.openxmlformats-officedocument.presentationml.presentation',
    );
  }

  /// Creates an editable outline deck, with one slide per Markdown section.
  static List<int> buildPowerPointBytes(Note note) {
    final sections = _sections(note);
    final slides = sections.isEmpty ? [(note.title, note.content)] : sections;
    final archive = Archive();
    final slideOverrides = slides.asMap().keys.map((i) => '<Override PartName="/ppt/slides/slide${i + 1}.xml" ContentType="application/vnd.openxmlformats-officedocument.presentationml.slide+xml"/>').join();
    _addText(archive, '[Content_Types].xml', '''<?xml version="1.0" encoding="UTF-8" standalone="yes"?>
<Types xmlns="http://schemas.openxmlformats.org/package/2006/content-types"><Default Extension="rels" ContentType="application/vnd.openxmlformats-package.relationships+xml"/><Default Extension="xml" ContentType="application/xml"/><Override PartName="/ppt/presentation.xml" ContentType="application/vnd.openxmlformats-officedocument.presentationml.presentation.main+xml"/><Override PartName="/ppt/slideMasters/slideMaster1.xml" ContentType="application/vnd.openxmlformats-officedocument.presentationml.slideMaster+xml"/><Override PartName="/ppt/slideLayouts/slideLayout1.xml" ContentType="application/vnd.openxmlformats-officedocument.presentationml.slideLayout+xml"/><Override PartName="/ppt/theme/theme1.xml" ContentType="application/vnd.openxmlformats-officedocument.theme+xml"/>$slideOverrides</Types>''');
    _addText(archive, '_rels/.rels', '''<?xml version="1.0" encoding="UTF-8" standalone="yes"?>
<Relationships xmlns="http://schemas.openxmlformats.org/package/2006/relationships"><Relationship Id="rId1" Type="http://schemas.openxmlformats.org/officeDocument/2006/relationships/officeDocument" Target="ppt/presentation.xml"/></Relationships>''');
    final slideIds = slides.asMap().entries.map((e) => '<p:sldId id="${256 + e.key}" r:id="rId${e.key + 2}"/>').join();
    _addText(archive, 'ppt/presentation.xml', '''<?xml version="1.0" encoding="UTF-8" standalone="yes"?>
<p:presentation xmlns:a="http://schemas.openxmlformats.org/drawingml/2006/main" xmlns:r="http://schemas.openxmlformats.org/officeDocument/2006/relationships" xmlns:p="http://schemas.openxmlformats.org/presentationml/2006/main"><p:sldMasterIdLst><p:sldMasterId id="2147483648" r:id="rId1"/></p:sldMasterIdLst><p:sldIdLst>$slideIds</p:sldIdLst><p:sldSz cx="12192000" cy="6858000" type="wide"/><p:notesSz cx="6858000" cy="9144000"/></p:presentation>''');
    final relationships = StringBuffer('<Relationships xmlns="http://schemas.openxmlformats.org/package/2006/relationships"><Relationship Id="rId1" Type="http://schemas.openxmlformats.org/officeDocument/2006/relationships/slideMaster" Target="slideMasters/slideMaster1.xml"/>');
    for (var i = 0; i < slides.length; i++) {
      relationships.write('<Relationship Id="rId${i + 2}" Type="http://schemas.openxmlformats.org/officeDocument/2006/relationships/slide" Target="slides/slide${i + 1}.xml"/>');
    }
    relationships.write('</Relationships>');
    _addText(archive, 'ppt/_rels/presentation.xml.rels', relationships.toString());
    _addText(archive, 'ppt/slideMasters/slideMaster1.xml', _slideMasterXml);
    _addText(archive, 'ppt/theme/theme1.xml', _pptxThemeXml);
    _addText(archive, 'ppt/slideMasters/_rels/slideMaster1.xml.rels', '''<?xml version="1.0" encoding="UTF-8" standalone="yes"?>
<Relationships xmlns="http://schemas.openxmlformats.org/package/2006/relationships"><Relationship Id="rId1" Type="http://schemas.openxmlformats.org/officeDocument/2006/relationships/slideLayout" Target="../slideLayouts/slideLayout1.xml"/><Relationship Id="rId2" Type="http://schemas.openxmlformats.org/officeDocument/2006/relationships/theme" Target="../theme/theme1.xml"/></Relationships>''');
    _addText(archive, 'ppt/slideLayouts/slideLayout1.xml', _slideLayoutXml);
    _addText(archive, 'ppt/slideLayouts/_rels/slideLayout1.xml.rels', '''<?xml version="1.0" encoding="UTF-8" standalone="yes"?>
<Relationships xmlns="http://schemas.openxmlformats.org/package/2006/relationships"><Relationship Id="rId1" Type="http://schemas.openxmlformats.org/officeDocument/2006/relationships/slideMaster" Target="../slideMasters/slideMaster1.xml"/></Relationships>''');
    for (var i = 0; i < slides.length; i++) {
      _addText(archive, 'ppt/slides/slide${i + 1}.xml', _slideXml(slides[i].$1, slides[i].$2));
      _addText(archive, 'ppt/slides/_rels/slide${i + 1}.xml.rels', '''<?xml version="1.0" encoding="UTF-8" standalone="yes"?>
<Relationships xmlns="http://schemas.openxmlformats.org/package/2006/relationships"><Relationship Id="rId1" Type="http://schemas.openxmlformats.org/officeDocument/2006/relationships/slideLayout" Target="../slideLayouts/slideLayout1.xml"/></Relationships>''');
    }
    return ZipEncoder().encode(archive) ?? (throw StateError('Не удалось создать PPTX'));
  }

  static Future<void> exportFullBackup(List<Note> notes) async {
    final archive = Archive();
    final notesBytes = utf8.encode(jsonEncode(notes.map((n) => n.toJson()).toList()));
    _addText(archive, 'notes.json', utf8.decode(notesBytes));
    final tombstones = await StorageService.loadTombstones();
    _addText(archive, 'deleted.json', jsonEncode(tombstones.map((key, value) => MapEntry(key, value.toIso8601String()))));
    _addText(archive, 'notebw-manifest.json', jsonEncode({
      'format': 'notebw-backup',
      'version': 2,
      'created': DateTime.now().toIso8601String(),
    }));
    for (final note in notes) {
      for (final attachment in note.attachments) {
        final name = _safeStoredName(attachment.storedName);
        final file = await StorageService.attachmentFile(name);
        if (!await file.exists()) {
          throw StateError('Не найден файл вложения «${attachment.name}»');
        }
        final bytes = await file.readAsBytes();
        archive.addFile(ArchiveFile('attachments/$name', bytes.length, bytes));
      }
    }
    final workspaceHashes = <String, String>{};
    if (await StorageService.workspaceDirectory.exists()) {
      await for (final entity in StorageService.workspaceDirectory.list(followLinks: false)) {
        if (entity is! File) continue;
        final name = _safeWorkspaceStoredName(entity.uri.pathSegments.last);
        if (name.isEmpty) continue;
        final workspaceBytes = await entity.readAsBytes();
        workspaceHashes[name] = sha256.convert(workspaceBytes).toString();
        archive.addFile(ArchiveFile('workspace/$name', workspaceBytes.length, workspaceBytes));
      }
    }
    _addText(archive, 'workspace-manifest.json', jsonEncode(workspaceHashes));
    final bytes = ZipEncoder().encode(archive);
    if (bytes == null) throw StateError('Не удалось создать архив базы');
    if (bytes.length > 128 * 1024 * 1024) throw StateError('Архив базы превышает 128 МБ');
    await _shareBytes(bytes, 'notebw_full_backup_${DateTime.now().toIso8601String().substring(0, 10)}.zip', 'application/zip');
  }

  static Future<BackupImportResult?> importFullBackup() async {
    final result = await FilePicker.platform.pickFiles(
      type: FileType.custom,
      allowedExtensions: ['zip'],
      withData: true,
    );
    if (result == null || result.files.isEmpty) return null;
    final bytes = result.files.first.bytes;
    if (bytes == null) throw StateError('Архив не удалось прочитать');
    if (bytes.length > 128 * 1024 * 1024) throw StateError('Архив базы превышает 128 МБ');
    final archive = ZipDecoder().decodeBytes(bytes, verify: true);
    final manifest = archive.findFile('notebw-manifest.json');
    final notesFile = archive.findFile('notes.json');
    if (manifest == null || notesFile == null) {
      throw const FormatException('Это не полный архив NoteBW');
    }
    final manifestData = jsonDecode(utf8.decode(manifest.content as List<int>));
    if (manifestData is! Map || manifestData['format'] != 'notebw-backup') {
      throw const FormatException('Неизвестный формат архива NoteBW');
    }
    final notesData = jsonDecode(utf8.decode(notesFile.content as List<int>));
    if (notesData is! List) throw const FormatException('Список заметок в архиве повреждён');
    final notes = notesData
        .whereType<Map>()
        .map((entry) => Note.fromJson(Map<String, dynamic>.from(entry)))
        .toList();
    final tombstones = <String, DateTime>{};
    final deletedFile = archive.findFile('deleted.json');
    if (deletedFile != null) {
      final deletedData = jsonDecode(utf8.decode(deletedFile.content as List<int>));
      if (deletedData is Map) {
        for (final entry in deletedData.entries) {
          final date = DateTime.tryParse(entry.value.toString());
          if (date != null) tombstones[entry.key.toString()] = date;
        }
      }
    }
    final expectedHashes = <String, String>{};
    for (final note in notes) {
      for (final attachment in note.attachments) {
        final name = _safeStoredName(attachment.storedName);
        if (name.isNotEmpty && attachment.sha256.isNotEmpty) {
          expectedHashes[name] = attachment.sha256.toLowerCase();
        }
      }
    }
    var attachmentCount = 0;
    for (final entry in archive.files) {
      if (!entry.isFile || !entry.name.startsWith('attachments/')) continue;
      final name = _safeStoredName(entry.name.substring('attachments/'.length));
      if (name.isEmpty) continue;
      final content = entry.content as List<int>;
      final expected = expectedHashes[name];
      if (expected != null && sha256.convert(content).toString() != expected) {
        throw FormatException('SHA-256 не совпадает для вложения $name');
      }
      final file = await StorageService.attachmentFile(name);
      await file.writeAsBytes(content, flush: true);
      attachmentCount++;
    }
    final workspaceManifest = archive.findFile('workspace-manifest.json');
    final workspaceHashes = <String, String>{};
    if (workspaceManifest != null) {
      final decodedManifest = jsonDecode(utf8.decode(workspaceManifest.content as List<int>));
      if (decodedManifest is Map) {
        for (final entry in decodedManifest.entries) {
          workspaceHashes[_safeWorkspaceStoredName(entry.key.toString())] = entry.value.toString().toLowerCase();
        }
      }
    }
    var workspaceCount = 0;
    for (final entry in archive.files) {
      if (!entry.isFile || !entry.name.startsWith('workspace/')) continue;
      final name = _safeWorkspaceStoredName(entry.name.substring('workspace/'.length));
      if (name.isEmpty) continue;
      final content = entry.content as List<int>;
      final actual = sha256.convert(content).toString();
      final expected = workspaceHashes[name];
      if (expected != null && expected != actual) {
        throw FormatException('SHA-256 не совпадает для файла $name');
      }
      var target = await StorageService.workspaceFile(name);
      if (await target.exists()) {
        final current = sha256.convert(await target.readAsBytes()).toString();
        if (current == actual) continue;
        final dot = name.lastIndexOf('.');
        final stem = dot > 0 ? name.substring(0, dot) : name;
        final ext = dot > 0 ? name.substring(dot) : '';
        target = await StorageService.workspaceFile('$stem (backup-${actual.substring(0, 8)})$ext');
        if (await target.exists()) {
          final conflictHash = sha256.convert(await target.readAsBytes()).toString();
          if (conflictHash == actual) continue;
          throw StateError('Конфликт файла из архива: $name');
        }
      }
      await target.writeAsBytes(content, flush: true);
      workspaceCount++;
    }
    final before = (await StorageService.loadNotes()).map((n) => n.id).toSet();
    await StorageService.mergeNotes(notes, incomingTombstones: tombstones);
    final after = await StorageService.loadNotes();
    return BackupImportResult(
      notesInArchive: notes.length,
      newNotes: after.where((n) => !before.contains(n.id)).length,
      attachmentsRestored: attachmentCount,
      workspaceFilesRestored: workspaceCount,
    );
  }

  static String _safeStoredName(String value) => value
      .split(RegExp(r'[/\\]'))
      .last
      .replaceAll(RegExp(r'[^a-zA-Z0-9_.-]'), '_');

  static String _safeWorkspaceStoredName(String value) => value
      .split(RegExp(r'[/\\]'))
      .last
      .replaceAll(RegExp(r'[\\/:*?"<>|]'), '_')
      .replaceAll('..', '_')
      .trim();

  static Future<List<Note>?> importJsonBackup() async {
    final result = await FilePicker.platform.pickFiles(
      type: FileType.custom,
      allowedExtensions: ['json'],
      withData: true,
    );
    if (result == null || result.files.isEmpty || result.files.first.bytes == null) return null;
    return StorageService.importNotesJson(utf8.decode(result.files.first.bytes!, allowMalformed: true));
  }

  static Future<void> exportJsonBackup(List<Note> notes) async {
    final json = await StorageService.exportNotesJson(notes);
    await _shareText(json, 'notebw_backup_${DateTime.now().toIso8601String().substring(0, 10)}.json', 'application/json');
  }

  static List<(String, String)> _sections(Note note) {
    final sections = <(String, String)>[];
    var heading = note.title;
    var buffer = <String>[];
    void flush({bool force = false}) {
      if (buffer.isEmpty && !force) return;
      const maxLines = 18;
      const maxCharsPerLine = 160;
      final lines = <String>[];
      for (final line in buffer) {
        if (line.length <= maxCharsPerLine) {
          lines.add(line);
        } else {
          for (var start = 0; start < line.length; start += maxCharsPerLine) {
            lines.add(line.substring(start, min(start + maxCharsPerLine, line.length)));
          }
        }
      }
      final total = max(1, (lines.length / maxLines).ceil());
      if (lines.isEmpty) {
        sections.add((heading, ''));
      } else {
        for (var start = 0, part = 0; start < lines.length; start += maxLines, part++) {
          final end = min(start + maxLines, lines.length);
          final slideTitle = total > 1 ? '$heading (${part + 1}/$total)' : heading;
          sections.add((slideTitle, lines.sublist(start, end).join('\n')));
        }
      }
      buffer = [];
    }
    for (final line in note.content.split('\n')) {
      final match = RegExp(r'^#{1,3}\s+(.+)$').firstMatch(line.trim());
      if (match != null) {
        flush();
        heading = match.group(1)!.trim();
      } else {
        buffer.add(line);
      }
    }
    flush(force: sections.isEmpty);
    if (sections.isEmpty) sections.add((note.title, ''));
    return sections;
  }

  static String get _pptxThemeXml => '''<?xml version="1.0" encoding="UTF-8" standalone="yes"?><a:theme xmlns:a="http://schemas.openxmlformats.org/drawingml/2006/main" name="NoteBW"><a:themeElements><a:clrScheme name="NoteBW"><a:dk1><a:sysClr val="windowText" lastClr="000000"/></a:dk1><a:lt1><a:sysClr val="window" lastClr="FFFFFF"/></a:lt1><a:dk2><a:srgbClr val="222222"/></a:dk2><a:lt2><a:srgbClr val="F1F1F1"/></a:lt2><a:accent1><a:srgbClr val="8C75D7"/></a:accent1><a:accent2><a:srgbClr val="5B8DEF"/></a:accent2><a:accent3><a:srgbClr val="4CAF50"/></a:accent3><a:accent4><a:srgbClr val="F0A44B"/></a:accent4><a:accent5><a:srgbClr val="D36B8A"/></a:accent5><a:accent6><a:srgbClr val="5CA7A5"/></a:accent6><a:hlink><a:srgbClr val="0563C1"/></a:hlink><a:folHlink><a:srgbClr val="954F72"/></a:folHlink></a:clrScheme><a:fontScheme name="NoteBW"><a:majorFont><a:latin typeface="Aptos Display"/><a:ea typeface=""/><a:cs typeface=""/></a:majorFont><a:minorFont><a:latin typeface="Aptos"/><a:ea typeface=""/><a:cs typeface=""/></a:minorFont></a:fontScheme><a:fmtScheme name="NoteBW"><a:fillStyleLst><a:solidFill><a:schemeClr val="phClr"/></a:solidFill><a:solidFill><a:schemeClr val="phClr"/></a:solidFill><a:solidFill><a:schemeClr val="phClr"/></a:solidFill></a:fillStyleLst><a:lnStyleLst><a:ln w="6350"><a:solidFill><a:schemeClr val="phClr"/></a:solidFill></a:ln><a:ln w="12700"><a:solidFill><a:schemeClr val="phClr"/></a:solidFill></a:ln><a:ln w="19050"><a:solidFill><a:schemeClr val="phClr"/></a:solidFill></a:ln></a:lnStyleLst><a:effectStyleLst><a:effectStyle><a:effectLst/></a:effectStyle><a:effectStyle><a:effectLst/></a:effectStyle><a:effectStyle><a:effectLst/></a:effectStyle></a:effectStyleLst><a:bgFillStyleLst><a:solidFill><a:schemeClr val="phClr"/></a:solidFill><a:solidFill><a:schemeClr val="phClr"/></a:solidFill><a:solidFill><a:schemeClr val="phClr"/></a:solidFill></a:bgFillStyleLst></a:fmtScheme></a:themeElements><a:objectDefaults/><a:extraClrSchemeLst/></a:theme>''';

  static String get _slideMasterXml => '''<?xml version="1.0" encoding="UTF-8" standalone="yes"?>
<p:sldMaster xmlns:a="http://schemas.openxmlformats.org/drawingml/2006/main" xmlns:r="http://schemas.openxmlformats.org/officeDocument/2006/relationships" xmlns:p="http://schemas.openxmlformats.org/presentationml/2006/main"><p:cSld><p:spTree><p:nvGrpSpPr><p:cNvPr id="1" name=""/><p:cNvGrpSpPr/><p:nvPr/></p:nvGrpSpPr><p:grpSpPr><a:xfrm><a:off x="0" y="0"/><a:ext cx="0" cy="0"/><a:chOff x="0" y="0"/><a:chExt cx="0" cy="0"/></a:xfrm></p:grpSpPr></p:spTree></p:cSld><p:clrMap bg1="lt1" tx1="dk1" bg2="lt2" tx2="dk2" accent1="accent1" accent2="accent2" accent3="accent3" accent4="accent4" accent5="accent5" accent6="accent6" hlink="hlink" folHlink="folHlink"/><p:sldLayoutIdLst><p:sldLayoutId id="1" r:id="rId1"/></p:sldLayoutIdLst></p:sldMaster>''';

  static String get _slideLayoutXml => '''<?xml version="1.0" encoding="UTF-8" standalone="yes"?>
<p:sldLayout xmlns:a="http://schemas.openxmlformats.org/drawingml/2006/main" xmlns:r="http://schemas.openxmlformats.org/officeDocument/2006/relationships" xmlns:p="http://schemas.openxmlformats.org/presentationml/2006/main" type="blank" preserve="1"><p:cSld name="Blank"><p:spTree><p:nvGrpSpPr><p:cNvPr id="1" name=""/><p:cNvGrpSpPr/><p:nvPr/></p:nvGrpSpPr><p:grpSpPr><a:xfrm><a:off x="0" y="0"/><a:ext cx="0" cy="0"/><a:chOff x="0" y="0"/><a:chExt cx="0" cy="0"/></a:xfrm></p:grpSpPr></p:spTree></p:cSld><p:clrMapOvr><a:masterClrMapping/></p:clrMapOvr></p:sldLayout>''';

  static String _slideXml(String title, String body) {
    String shape(int id, String name, int x, int y, int w, int h, String text, int size, {bool bold = false}) {
      final runs = text.split('\n').map((line) => '<a:p><a:r><a:rPr lang="ru-RU" sz="$size"${bold ? ' b="1"' : ''}/><a:t xml:space="preserve">${_xml(line)}</a:t></a:r><a:endParaRPr lang="ru-RU"/></a:p>').join();
      return '<p:sp><p:nvSpPr><p:cNvPr id="$id" name="$name"/><p:cNvSpPr txBox="1"/><p:nvPr/></p:nvSpPr><p:spPr><a:xfrm><a:off x="$x" y="$y"/><a:ext cx="$w" cy="$h"/></a:xfrm><a:prstGeom prst="rect"><a:avLst/></a:prstGeom><a:noFill/><a:ln><a:noFill/></a:ln></p:spPr><p:txBody><a:bodyPr wrap="square"/><a:lstStyle/>$runs</p:txBody></p:sp>';
    }
    final cleanBody = body;
    final tree = '<p:nvGrpSpPr><p:cNvPr id="1" name=""/><p:cNvGrpSpPr/><p:nvPr/></p:nvGrpSpPr><p:grpSpPr><a:xfrm><a:off x="0" y="0"/><a:ext cx="0" cy="0"/><a:chOff x="0" y="0"/><a:chExt cx="0" cy="0"/></a:xfrm></p:grpSpPr>${shape(2, 'Title', 650000, 500000, 10800000, 1150000, title, 3000, bold: true)}${shape(3, 'Content', 700000, 1900000, 10800000, 4400000, cleanBody, 1800)}';
    return '<?xml version="1.0" encoding="UTF-8" standalone="yes"?><p:sld xmlns:a="http://schemas.openxmlformats.org/drawingml/2006/main" xmlns:r="http://schemas.openxmlformats.org/officeDocument/2006/relationships" xmlns:p="http://schemas.openxmlformats.org/presentationml/2006/main"><p:cSld><p:spTree>$tree</p:spTree></p:cSld><p:clrMapOvr><a:masterClrMapping/></p:clrMapOvr></p:sld>';
  }

  static void _addText(Archive archive, String name, String content) {
    final bytes = utf8.encode(content);
    archive.addFile(ArchiveFile(name, bytes.length, bytes));
  }

  static String _xml(String value) => value
      .replaceAll('&', '&amp;')
      .replaceAll('<', '&lt;')
      .replaceAll('>', '&gt;')
      .replaceAll('"', '&quot;')
      .replaceAll("'", '&apos;');

  static String _safe(String value) {
    final out = value.replaceAll(RegExp(r'[\\/:*?"<>|]'), '_').trim();
    return out.isEmpty ? 'NoteBW' : out.substring(0, min(out.length, 80));
  }

  static Future<void> _shareText(String value, String name, String mime) =>
      _shareBytes(utf8.encode(value), name, mime);

  static Future<void> _shareBytes(List<int> bytes, String name, String mime) async {
    if (Platform.isLinux || Platform.isWindows || Platform.isMacOS) {
      final destination = await FilePicker.platform.saveFile(fileName: name);
      if (destination == null) return;
      await File(destination).writeAsBytes(bytes, flush: true);
      return;
    }
    final temp = await getTemporaryDirectory();
    final path = '${temp.path}${Platform.pathSeparator}$name';
    final file = File(path);
    await file.writeAsBytes(bytes, flush: true);
    await Share.shareXFiles([XFile(file.path, mimeType: mime)], text: name);
  }
}
