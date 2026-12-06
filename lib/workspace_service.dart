import 'dart:convert';
import 'dart:io';

import 'package:archive/archive.dart';
import 'package:excel/excel.dart';
import 'package:file_picker/file_picker.dart';
import 'package:open_filex/open_filex.dart';
import 'package:path/path.dart' as p;
import 'package:pdf/widgets.dart' as pw;

import 'storage.dart';
import 'app_localizations.dart';

/// Files owned by the NoteBW workspace. The app keeps copies in its private
/// support directory and delegates unknown formats to the operating system.
class WorkspaceService {
  static const supportedCreateTypes = <String, String>{
    'docx': 'Word · DOCX',
    'pptx': 'PowerPoint · PPTX',
    'xlsx': 'Excel · XLSX',
    'txt': 'Текст · TXT',
    'md': 'Markdown · MD',
    'csv': 'Таблица · CSV',
    'json': 'JSON',
    'html': 'HTML',
    'rtf': 'RTF',
    'xml': 'XML',
    'yaml': 'YAML',
    'log': 'Журнал · LOG',
    'py': 'Python · PY',
    'dart': 'Dart · DART',
    'sh': 'Shell · SH',
    'sql': 'SQL',
    'zip': 'ZIP-архив',
    'pdf': 'PDF · документ',
    'ini': 'INI · настройки',
    'conf': 'CONF · настройки',
    'toml': 'TOML · настройки',
    'env': 'ENV · переменные',
    'properties': 'PROPERTIES',
    'css': 'CSS',
    'js': 'JavaScript',
    'ts': 'TypeScript',
    'java': 'Java',
    'c': 'C',
    'h': 'C/C++ Header',
    'cpp': 'C++',
    'rs': 'Rust',
    'go': 'Go',
  };

  static Future<List<File>> listFiles() async {
    final files = <File>[];
    if (!await StorageService.workspaceDirectory.exists()) return files;
    await for (final entity in StorageService.workspaceDirectory.list(followLinks: false)) {
      if (entity is! File) continue;
      final name = p.basename(entity.path);
      if (name.endsWith('.notebw-tmp') || name.endsWith('.notebw-old')) continue;
      files.add(entity);
    }
    files.sort((a, b) => b.lastModifiedSync().compareTo(a.lastModifiedSync()));
    return files;
  }

  /// Picks any file and copies it into NoteBW so it remains available later.
  /// Streaming avoids loading large attachments into one giant byte array.
  static Future<File?> pickAndStoreAnyFile() async {
    final result = await FilePicker.platform.pickFiles(
      type: FileType.any,
      allowMultiple: false,
      withReadStream: true,
    );
    if (result == null || result.files.isEmpty) return null;

    final picked = result.files.single;
    final target = await _uniqueFile(picked.name);
    try {
      if (picked.readStream != null) {
        final sink = target.openWrite();
        try {
          await sink.addStream(picked.readStream!);
          await sink.flush();
        } finally {
          await sink.close();
        }
      } else if (picked.path != null && await File(picked.path!).exists()) {
        await File(picked.path!).copy(target.path);
      } else if (picked.bytes != null) {
        await target.writeAsBytes(picked.bytes!, flush: true);
      } else {
        throw StateError('Системный файловый диалог не предоставил содержимое выбранного файла.');
      }
      return target;
    } catch (_) {
      if (await target.exists()) await target.delete();
      rethrow;
    }
  }

  static const editableTextExtensions = <String>{
    '.txt', '.md', '.markdown', '.csv', '.json', '.html', '.htm', '.xml', '.yaml', '.yml',
    '.log', '.py', '.dart', '.sh', '.bash', '.sql', '.ini', '.conf', '.toml', '.env',
    '.properties', '.css', '.js', '.ts', '.jsx', '.tsx', '.java', '.c', '.h', '.cpp', '.rs', '.go',
    '.php', '.rb', '.swift', '.gradle', '.gitignore', '.dockerfile',
  };

  static const editableTextNames = <String>{'.gitignore', '.dockerignore', '.editorconfig', 'dockerfile', 'makefile'};

  static bool canEditText(File file) {
    final name = p.basename(file.path).toLowerCase();
    return editableTextExtensions.contains(p.extension(file.path).toLowerCase()) || editableTextNames.contains(name);
  }

  static Future<String> readText(File file) async {
    if (!canEditText(file)) throw FormatException('Формат ${p.extension(file.path)} не является поддерживаемым текстовым файлом');
    if (!await file.exists()) throw StateError('Файл не найден');
    return utf8.decode(await file.readAsBytes(), allowMalformed: true);
  }

  static Future<void> writeText(File file, String content) async {
    if (!canEditText(file)) throw FormatException('Редактирование ${p.extension(file.path)} внутри NoteBW не поддерживается');
    final normalizedRoot = p.normalize(StorageService.workspaceDirectory.path);
    final normalizedPath = p.normalize(file.absolute.path);
    if (!p.isWithin(normalizedRoot, normalizedPath)) {
      throw StateError('Редактировать можно только файлы рабочей папки NoteBW');
    }
    final temp = File('${file.path}.notebw-tmp');
    final backup = File('${file.path}.notebw-old');
    try {
      await temp.writeAsString(content, encoding: utf8, flush: true);
      if (await backup.exists()) await backup.delete();
      if (await file.exists()) await file.rename(backup.path);
      try {
        await temp.rename(file.path);
        if (await backup.exists()) await backup.delete();
      } catch (_) {
        if (!await file.exists() && await backup.exists()) await backup.rename(file.path);
        rethrow;
      }
    } catch (_) {
      if (await temp.exists()) await temp.delete();
      rethrow;
    }
  }

  static Future<File> createEmptyFile({required String name, required String extension}) async {
    final ext = extension.toLowerCase().replaceFirst(RegExp(r'^\.'), '');
    if (!RegExp(r'^[a-z0-9][a-z0-9_-]{0,15}$').hasMatch(ext)) {
      throw const FormatException('Расширение должно содержать 1–16 латинских букв, цифр, _ или -');
    }
    final baseName = name.trim().replaceAll(RegExp(r'[\\/:*?"<>|]'), '_');
    final cleanName = baseName.isEmpty ? 'Новый файл' : baseName;
    final filename = cleanName.toLowerCase().endsWith('.$ext') ? cleanName : '$cleanName.$ext';
    final file = await _uniqueFile(filename);
    await file.writeAsBytes(const <int>[], flush: true);
    return file;
  }

  static const officeExtensions = <String>{
    '.docx', '.doc', '.xlsx', '.xls', '.pptx', '.ppt',
    '.odt', '.ods', '.odp', '.rtf', '.csv', '.tsv',
  };

  static bool isOfficeDocument(File file) =>
      officeExtensions.contains(p.extension(file.path).toLowerCase());

  /// Selects the LibreOffice module used to edit a document.
  /// Kept separate from launching the process so extension routing is testable.
  static String officeLaunchMode(String extension) => switch (
        extension.startsWith('.') ? extension.toLowerCase() : '.${extension.toLowerCase()}') {
        '.xlsx' || '.xls' || '.ods' || '.csv' || '.tsv' => '--calc',
        '.pptx' || '.ppt' || '.odp' => '--impress',
        '.docx' || '.doc' || '.odt' || '.rtf' => '--writer',
        _ => '--writer',
      };

  /// Opens an editable office document in a real office suite.
  /// On Linux prefer the matching LibreOffice module; on mobile/other desktop
  /// platforms ask the OS to open the document in its registered editor.
  static Future<void> openOfficeForEditing(File file) async {
    if (!await file.exists()) {
      throw StateError('Файл больше не существует: ${file.path}');
    }
    final extension = p.extension(file.path).toLowerCase();
    if (!officeExtensions.contains(extension)) {
      return openFile(file);
    }

    if (Platform.isLinux) {
      final mode = officeLaunchMode(extension);
      for (final executable in const ['libreoffice', 'soffice']) {
        try {
          await Process.start(
            executable,
            [mode, file.absolute.path],
            mode: ProcessStartMode.detached,
            runInShell: false,
          );
          return;
        } on ProcessException {
          // Try the other common LibreOffice executable name, then OS handler.
        }
      }
    }

    await openFile(file);
  }

  static Future<void> openFile(File file) async {
    if (!await file.exists()) throw StateError('Файл больше не существует: ${file.path}');
    final result = await OpenFilex.open(file.path);
    if (result.type != ResultType.done) {
      final message = result.message.isEmpty
          ? 'Нет приложения для открытия этого типа файла'
          : result.message;
      if (Platform.isLinux && isOfficeDocument(file)) {
        throw StateError('$message. Для редактирования DOCX/XLSX/PPTX установи LibreOffice (Writer, Calc, Impress) или назначь офисный редактор по умолчанию.');
      }
      throw StateError(message);
    }
  }

  static Future<File> createFile({required String name, required String extension, String languageCode = 'ru'}) async {
    final ext = extension.toLowerCase().replaceFirst(RegExp(r'^\.'), '');
    if (!supportedCreateTypes.containsKey(ext)) {
      throw FormatException('Создание .$ext не поддерживается');
    }
    final baseName = name.trim().isEmpty ? 'Новый файл' : name.trim();
    final cleanName = baseName.replaceAll(RegExp(r'[\\/:*?"<>|]'), '_');
    final filename = cleanName.toLowerCase().endsWith('.$ext') ? cleanName : '$cleanName.$ext';
    final file = await _uniqueFile(filename);
    final title = p.basenameWithoutExtension(cleanName);
    final bytes = await buildTemplateBytes(title, ext, languageCode: languageCode);
    await file.writeAsBytes(bytes, flush: true);
    return file;
  }

  static Future<void> deleteFile(File file) async {
    final normalizedRoot = p.normalize(StorageService.workspaceDirectory.path);
    final normalizedPath = p.normalize(file.path);
    if (!p.isWithin(normalizedRoot, normalizedPath)) {
      throw StateError('Удаление разрешено только для файлов рабочей папки NoteBW');
    }
    if (await file.exists()) await file.delete();
  }

  static Future<File> _uniqueFile(String originalName) async {
    final normalized = originalName.replaceAll(RegExp(r'[\\/:*?"<>|]'), '_');
    final ext = p.extension(normalized);
    final stem = p.basenameWithoutExtension(normalized).trim().isEmpty
        ? 'file'
        : p.basenameWithoutExtension(normalized).trim();
    var candidate = await StorageService.workspaceFile('$stem$ext');
    var index = 1;
    while (await candidate.exists()) {
      candidate = await StorageService.workspaceFile('$stem ($index)$ext');
      index++;
    }
    return candidate;
  }

  static Future<List<int>> buildTemplateBytes(String title, String ext, {String languageCode = 'ru'}) async {
    switch (ext) {
      case 'docx':
        return _docx(title);
      case 'pptx':
        return _pptx(title);
      case 'pdf':
        final document = pw.Document();
        // A genuine one-page PDF shell; content can be added in a PDF editor.
        document.addPage(pw.Page(build: (_) => pw.Container()));
        return await document.save();
      case 'xlsx':
        final excel = Excel.createExcel();
        final defaultSheet = excel.getDefaultSheet();
        final sheetName = noteBwTranslate(languageCode, 'workspace.sheetName');
        if (defaultSheet != null && defaultSheet != sheetName) excel.delete(defaultSheet);
        final sheet = excel[sheetName];
        sheet.cell(CellIndex.indexByColumnRow(columnIndex: 0, rowIndex: 0)).value = TextCellValue(noteBwTranslate(languageCode, 'workspace.title'));
        sheet.cell(CellIndex.indexByColumnRow(columnIndex: 1, rowIndex: 0)).value = TextCellValue(noteBwTranslate(languageCode, 'workspace.value'));
        sheet.cell(CellIndex.indexByColumnRow(columnIndex: 0, rowIndex: 0)).cellStyle = CellStyle(bold: true);
        sheet.cell(CellIndex.indexByColumnRow(columnIndex: 1, rowIndex: 0)).cellStyle = CellStyle(bold: true);
        return excel.encode() ?? (throw StateError('Не удалось создать XLSX'));
      case 'md':
        return utf8.encode('# $title\n\n## ${noteBwTranslate(languageCode, 'workspace.section')}\n\n');
      case 'txt':
        return utf8.encode('$title\n\n');
      case 'csv':
        return utf8.encode('${noteBwTranslate(languageCode, 'workspace.csvHeaders')}\n');
      case 'json':
        return utf8.encode('${const JsonEncoder.withIndent('  ').convert({'title': title, 'items': []})}\n');
      case 'html':
        return utf8.encode('<!doctype html>\n<html lang="$languageCode">\n<head>\n<meta charset="utf-8">\n<meta name="viewport" content="width=device-width, initial-scale=1">\n<title>${_xml(title)}</title>\n</head>\n<body>\n<h1>${_xml(title)}</h1>\n</body>\n</html>\n');
      case 'rtf':
        return utf8.encode(r'{\rtf1\ansi\deff0 {\fonttbl {\f0 Arial;}}\f0\fs24 ' + _rtf(title) + r'\par }');
      case 'xml':
        return utf8.encode('<?xml version="1.0" encoding="UTF-8"?>\n<document title="${_xml(title)}">\n</document>\n');
      case 'yaml':
        return utf8.encode('title: "${title.replaceAll('"', r'\"')}"\nitems: []\n');
      case 'log':
        return utf8.encode('# $title\n');
      case 'py':
        return utf8.encode('"""$title"""\n\n\ndef main():\n    pass\n\n\nif __name__ == "__main__":\n    main()\n');
      case 'dart':
        return utf8.encode('void main() {\n  // $title\n}\n');
      case 'sh':
        return utf8.encode('#!/usr/bin/env bash\nset -euo pipefail\n\n# $title\n');
      case 'sql':
        return utf8.encode('-- $title\n\n');
      case 'ini':
      case 'conf':
      case 'toml':
        return utf8.encode('# $title\n\n');
      case 'env':
        return utf8.encode('# $title\n');
      case 'properties':
        return utf8.encode('# $title\n');
      case 'css':
        return utf8.encode('/* $title */\n\n');
      case 'js':
        return utf8.encode('// $title\n\n');
      case 'ts':
        return utf8.encode('// $title\n\n');
      case 'java':
        return utf8.encode('// $title\n\n');
      case 'c':
      case 'cpp':
      case 'h':
        return utf8.encode('// $title\n\n');
      case 'rs':
        return utf8.encode('// $title\n\nfn main() {\n}\n');
      case 'go':
        return utf8.encode('// $title\npackage main\n\nfunc main() {\n}\n');
      case 'zip':
        final archive = Archive();
        final readme = utf8.encode('Архив NoteBW: $title\n');
        archive.addFile(ArchiveFile('README.txt', readme.length, readme));
        return ZipEncoder().encode(archive) ?? (throw StateError('Не удалось создать ZIP'));
      default:
        return <int>[];
    }
  }

  static List<int> _docx(String title) {
    final archive = Archive();
    final document = '''<?xml version="1.0" encoding="UTF-8" standalone="yes"?>
<w:document xmlns:w="http://schemas.openxmlformats.org/wordprocessingml/2006/main"><w:body><w:p><w:pPr><w:pStyle w:val="Title"/></w:pPr><w:r><w:t xml:space="preserve">${_xml(title)}</w:t></w:r></w:p><w:p><w:r><w:t></w:t></w:r></w:p><w:sectPr><w:pgSz w:w="11906" w:h="16838"/><w:pgMar w:top="1440" w:right="1440" w:bottom="1440" w:left="1440"/></w:sectPr></w:body></w:document>''';
    _zipText(archive, '[Content_Types].xml', '''<?xml version="1.0" encoding="UTF-8" standalone="yes"?><Types xmlns="http://schemas.openxmlformats.org/package/2006/content-types"><Default Extension="rels" ContentType="application/vnd.openxmlformats-package.relationships+xml"/><Default Extension="xml" ContentType="application/xml"/><Override PartName="/word/document.xml" ContentType="application/vnd.openxmlformats-officedocument.wordprocessingml.document.main+xml"/><Override PartName="/word/styles.xml" ContentType="application/vnd.openxmlformats-officedocument.wordprocessingml.styles+xml"/></Types>''');
    _zipText(archive, '_rels/.rels', '''<?xml version="1.0" encoding="UTF-8" standalone="yes"?><Relationships xmlns="http://schemas.openxmlformats.org/package/2006/relationships"><Relationship Id="rId1" Type="http://schemas.openxmlformats.org/officeDocument/2006/relationships/officeDocument" Target="word/document.xml"/></Relationships>''');
    _zipText(archive, 'word/document.xml', document);
    _zipText(archive, 'word/styles.xml', '''<?xml version="1.0" encoding="UTF-8" standalone="yes"?><w:styles xmlns:w="http://schemas.openxmlformats.org/wordprocessingml/2006/main"><w:style w:type="paragraph" w:styleId="Title"><w:name w:val="Title"/><w:rPr><w:b/><w:sz w:val="32"/></w:rPr></w:style></w:styles>''');
    _zipText(archive, 'word/_rels/document.xml.rels', '''<?xml version="1.0" encoding="UTF-8" standalone="yes"?><Relationships xmlns="http://schemas.openxmlformats.org/package/2006/relationships"><Relationship Id="rId1" Type="http://schemas.openxmlformats.org/officeDocument/2006/relationships/styles" Target="styles.xml"/></Relationships>''');
    return ZipEncoder().encode(archive) ?? (throw StateError('Не удалось создать DOCX'));
  }

  static List<int> _pptx(String title) {
    final archive = Archive();
    _zipText(archive, '[Content_Types].xml', '''<?xml version="1.0" encoding="UTF-8" standalone="yes"?><Types xmlns="http://schemas.openxmlformats.org/package/2006/content-types"><Default Extension="rels" ContentType="application/vnd.openxmlformats-package.relationships+xml"/><Default Extension="xml" ContentType="application/xml"/><Override PartName="/ppt/presentation.xml" ContentType="application/vnd.openxmlformats-officedocument.presentationml.presentation.main+xml"/><Override PartName="/ppt/slides/slide1.xml" ContentType="application/vnd.openxmlformats-officedocument.presentationml.slide+xml"/><Override PartName="/ppt/slideMasters/slideMaster1.xml" ContentType="application/vnd.openxmlformats-officedocument.presentationml.slideMaster+xml"/><Override PartName="/ppt/slideLayouts/slideLayout1.xml" ContentType="application/vnd.openxmlformats-officedocument.presentationml.slideLayout+xml"/><Override PartName="/ppt/theme/theme1.xml" ContentType="application/vnd.openxmlformats-officedocument.theme+xml"/></Types>''');
    _zipText(archive, '_rels/.rels', '''<?xml version="1.0" encoding="UTF-8" standalone="yes"?><Relationships xmlns="http://schemas.openxmlformats.org/package/2006/relationships"><Relationship Id="rId1" Type="http://schemas.openxmlformats.org/officeDocument/2006/relationships/officeDocument" Target="ppt/presentation.xml"/></Relationships>''');
    _zipText(archive, 'ppt/presentation.xml', '''<?xml version="1.0" encoding="UTF-8" standalone="yes"?><p:presentation xmlns:a="http://schemas.openxmlformats.org/drawingml/2006/main" xmlns:r="http://schemas.openxmlformats.org/officeDocument/2006/relationships" xmlns:p="http://schemas.openxmlformats.org/presentationml/2006/main"><p:sldMasterIdLst><p:sldMasterId id="2147483648" r:id="rId1"/></p:sldMasterIdLst><p:sldIdLst><p:sldId id="256" r:id="rId2"/></p:sldIdLst><p:sldSz cx="12192000" cy="6858000" type="wide"/><p:notesSz cx="6858000" cy="9144000"/></p:presentation>''');
    _zipText(archive, 'ppt/_rels/presentation.xml.rels', '''<?xml version="1.0" encoding="UTF-8" standalone="yes"?><Relationships xmlns="http://schemas.openxmlformats.org/package/2006/relationships"><Relationship Id="rId1" Type="http://schemas.openxmlformats.org/officeDocument/2006/relationships/slideMaster" Target="slideMasters/slideMaster1.xml"/><Relationship Id="rId2" Type="http://schemas.openxmlformats.org/officeDocument/2006/relationships/slide" Target="slides/slide1.xml"/></Relationships>''');
    _zipText(archive, 'ppt/slideMasters/slideMaster1.xml', _slideMaster());
    _zipText(archive, 'ppt/theme/theme1.xml', _pptxTheme());
    _zipText(archive, 'ppt/slideMasters/_rels/slideMaster1.xml.rels', '''<?xml version="1.0" encoding="UTF-8" standalone="yes"?><Relationships xmlns="http://schemas.openxmlformats.org/package/2006/relationships"><Relationship Id="rId1" Type="http://schemas.openxmlformats.org/officeDocument/2006/relationships/slideLayout" Target="../slideLayouts/slideLayout1.xml"/><Relationship Id="rId2" Type="http://schemas.openxmlformats.org/officeDocument/2006/relationships/theme" Target="../theme/theme1.xml"/></Relationships>''');
    _zipText(archive, 'ppt/slideLayouts/slideLayout1.xml', _slideLayout());
    _zipText(archive, 'ppt/slideLayouts/_rels/slideLayout1.xml.rels', '''<?xml version="1.0" encoding="UTF-8" standalone="yes"?><Relationships xmlns="http://schemas.openxmlformats.org/package/2006/relationships"><Relationship Id="rId1" Type="http://schemas.openxmlformats.org/officeDocument/2006/relationships/slideMaster" Target="../slideMasters/slideMaster1.xml"/></Relationships>''');
    final slide = '''<?xml version="1.0" encoding="UTF-8" standalone="yes"?><p:sld xmlns:a="http://schemas.openxmlformats.org/drawingml/2006/main" xmlns:r="http://schemas.openxmlformats.org/officeDocument/2006/relationships" xmlns:p="http://schemas.openxmlformats.org/presentationml/2006/main"><p:cSld><p:spTree><p:nvGrpSpPr><p:cNvPr id="1" name=""/><p:cNvGrpSpPr/><p:nvPr/></p:nvGrpSpPr><p:grpSpPr><a:xfrm><a:off x="0" y="0"/><a:ext cx="0" cy="0"/><a:chOff x="0" y="0"/><a:chExt cx="0" cy="0"/></a:xfrm></p:grpSpPr>${_pptxTextShape(2, 'Title', 650000, 500000, 10800000, 1150000, title, 3200, true)}</p:spTree></p:cSld><p:clrMapOvr><a:masterClrMapping/></p:clrMapOvr></p:sld>''';
    _zipText(archive, 'ppt/slides/slide1.xml', slide);
    _zipText(archive, 'ppt/slides/_rels/slide1.xml.rels', '''<?xml version="1.0" encoding="UTF-8" standalone="yes"?><Relationships xmlns="http://schemas.openxmlformats.org/package/2006/relationships"><Relationship Id="rId1" Type="http://schemas.openxmlformats.org/officeDocument/2006/relationships/slideLayout" Target="../slideLayouts/slideLayout1.xml"/></Relationships>''');
    return ZipEncoder().encode(archive) ?? (throw StateError('Не удалось создать PPTX'));
  }

  static String _pptxTextShape(int id, String name, int x, int y, int w, int h, String text, int size, bool bold) {
    final b = bold ? ' b="1"' : '';
    return '<p:sp><p:nvSpPr><p:cNvPr id="$id" name="$name"/><p:cNvSpPr txBox="1"/><p:nvPr/></p:nvSpPr><p:spPr><a:xfrm><a:off x="$x" y="$y"/><a:ext cx="$w" cy="$h"/></a:xfrm><a:prstGeom prst="rect"><a:avLst/></a:prstGeom><a:noFill/><a:ln><a:noFill/></a:ln></p:spPr><p:txBody><a:bodyPr wrap="square"/><a:lstStyle/><a:p><a:r><a:rPr lang="ru-RU" sz="$size"$b/><a:t>${_xml(text)}</a:t></a:r><a:endParaRPr lang="ru-RU"/></a:p></p:txBody></p:sp>';
  }

  static String _pptxTheme() => '''<?xml version="1.0" encoding="UTF-8" standalone="yes"?><a:theme xmlns:a="http://schemas.openxmlformats.org/drawingml/2006/main" name="NoteBW"><a:themeElements><a:clrScheme name="NoteBW"><a:dk1><a:sysClr val="windowText" lastClr="000000"/></a:dk1><a:lt1><a:sysClr val="window" lastClr="FFFFFF"/></a:lt1><a:dk2><a:srgbClr val="222222"/></a:dk2><a:lt2><a:srgbClr val="F1F1F1"/></a:lt2><a:accent1><a:srgbClr val="8C75D7"/></a:accent1><a:accent2><a:srgbClr val="5B8DEF"/></a:accent2><a:accent3><a:srgbClr val="4CAF50"/></a:accent3><a:accent4><a:srgbClr val="F0A44B"/></a:accent4><a:accent5><a:srgbClr val="D36B8A"/></a:accent5><a:accent6><a:srgbClr val="5CA7A5"/></a:accent6><a:hlink><a:srgbClr val="0563C1"/></a:hlink><a:folHlink><a:srgbClr val="954F72"/></a:folHlink></a:clrScheme><a:fontScheme name="NoteBW"><a:majorFont><a:latin typeface="Aptos Display"/><a:ea typeface=""/><a:cs typeface=""/></a:majorFont><a:minorFont><a:latin typeface="Aptos"/><a:ea typeface=""/><a:cs typeface=""/></a:minorFont></a:fontScheme><a:fmtScheme name="NoteBW"><a:fillStyleLst><a:solidFill><a:schemeClr val="phClr"/></a:solidFill><a:solidFill><a:schemeClr val="phClr"/></a:solidFill><a:solidFill><a:schemeClr val="phClr"/></a:solidFill></a:fillStyleLst><a:lnStyleLst><a:ln w="6350"><a:solidFill><a:schemeClr val="phClr"/></a:solidFill></a:ln><a:ln w="12700"><a:solidFill><a:schemeClr val="phClr"/></a:solidFill></a:ln><a:ln w="19050"><a:solidFill><a:schemeClr val="phClr"/></a:solidFill></a:ln></a:lnStyleLst><a:effectStyleLst><a:effectStyle><a:effectLst/></a:effectStyle><a:effectStyle><a:effectLst/></a:effectStyle><a:effectStyle><a:effectLst/></a:effectStyle></a:effectStyleLst><a:bgFillStyleLst><a:solidFill><a:schemeClr val="phClr"/></a:solidFill><a:solidFill><a:schemeClr val="phClr"/></a:solidFill><a:solidFill><a:schemeClr val="phClr"/></a:solidFill></a:bgFillStyleLst></a:fmtScheme></a:themeElements><a:objectDefaults/><a:extraClrSchemeLst/></a:theme>''';

  static String _slideMaster() => '''<?xml version="1.0" encoding="UTF-8" standalone="yes"?><p:sldMaster xmlns:a="http://schemas.openxmlformats.org/drawingml/2006/main" xmlns:r="http://schemas.openxmlformats.org/officeDocument/2006/relationships" xmlns:p="http://schemas.openxmlformats.org/presentationml/2006/main"><p:cSld><p:spTree><p:nvGrpSpPr><p:cNvPr id="1" name=""/><p:cNvGrpSpPr/><p:nvPr/></p:nvGrpSpPr><p:grpSpPr><a:xfrm><a:off x="0" y="0"/><a:ext cx="0" cy="0"/><a:chOff x="0" y="0"/><a:chExt cx="0" cy="0"/></a:xfrm></p:grpSpPr></p:spTree></p:cSld><p:clrMap bg1="lt1" tx1="dk1" bg2="lt2" tx2="dk2" accent1="accent1" accent2="accent2" accent3="accent3" accent4="accent4" accent5="accent5" accent6="accent6" hlink="hlink" folHlink="folHlink"/><p:sldLayoutIdLst><p:sldLayoutId id="1" r:id="rId1"/></p:sldLayoutIdLst></p:sldMaster>''';

  static String _slideLayout() => '''<?xml version="1.0" encoding="UTF-8" standalone="yes"?><p:sldLayout xmlns:a="http://schemas.openxmlformats.org/drawingml/2006/main" xmlns:r="http://schemas.openxmlformats.org/officeDocument/2006/relationships" xmlns:p="http://schemas.openxmlformats.org/presentationml/2006/main" type="blank" preserve="1"><p:cSld name="Blank"><p:spTree><p:nvGrpSpPr><p:cNvPr id="1" name=""/><p:cNvGrpSpPr/><p:nvPr/></p:nvGrpSpPr><p:grpSpPr><a:xfrm><a:off x="0" y="0"/><a:ext cx="0" cy="0"/><a:chOff x="0" y="0"/><a:chExt cx="0" cy="0"/></a:xfrm></p:grpSpPr></p:spTree></p:cSld><p:clrMapOvr><a:masterClrMapping/></p:clrMapOvr></p:sldLayout>''';

  static void _zipText(Archive archive, String name, String content) {
    final bytes = utf8.encode(content);
    archive.addFile(ArchiveFile(name, bytes.length, bytes));
  }

  static String _xml(String value) => value
      .replaceAll('&', '&amp;')
      .replaceAll('<', '&lt;')
      .replaceAll('>', '&gt;')
      .replaceAll('"', '&quot;')
      .replaceAll("'", '&apos;');

  static String _rtf(String value) => value
      .replaceAll(r'\', r'\\')
      .replaceAll('{', r'\{')
      .replaceAll('}', r'\}');
}
