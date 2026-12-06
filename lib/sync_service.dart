import 'dart:convert';
import 'dart:io';
import 'dart:math';
import 'dart:typed_data';

import 'package:archive/archive.dart';
import 'package:crypto/crypto.dart';

import 'note.dart';
import 'storage.dart';

class SyncHostInfo {
  final List<String> addresses;
  final String token;
  final int port;
  const SyncHostInfo({required this.addresses, required this.token, required this.port});
}

class SyncResult {
  final int imported;
  final int exported;
  const SyncResult({required this.imported, required this.exported});
}

/// Direct local-network sync. No account, cloud service, or third-party server.
/// Both devices must be on the same trusted Wi-Fi/LAN for this first version.
class SyncService {
  static const int port = 38641;
  static const int _maxBundleBytes = 128 * 1024 * 1024;
  static HttpServer? _server;
  static String? _activeToken;

  static bool get isHosting => _server != null;

  static Future<SyncHostInfo> startHost() async {
    if (_server != null && _activeToken != null) {
      return SyncHostInfo(
        addresses: await _safeLocalAddresses(),
        token: _activeToken!,
        port: port,
      );
    }
    final random = Random.secure();
    final token = List.generate(24, (_) => random.nextInt(256).toRadixString(16).padLeft(2, '0')).join();
    final server = await HttpServer.bind(InternetAddress.anyIPv4, port, shared: false);
    _server = server;
    _activeToken = token;
    server.listen(_handleRequest, onError: (_) {});
    return SyncHostInfo(addresses: await _safeLocalAddresses(), token: token, port: port);
  }

  static Future<void> stopHost() async {
    final server = _server;
    _server = null;
    _activeToken = null;
    await server?.close(force: true);
  }

  static Future<List<String>> _safeLocalAddresses() async {
    try {
      return await _localAddresses();
    } catch (_) {
      return [];
    }
  }

  static Future<List<String>> _localAddresses() async {
    final addresses = <String>{};
    final interfaces = await NetworkInterface.list(type: InternetAddressType.IPv4, includeLoopback: false);
    for (final interface in interfaces) {
      for (final address in interface.addresses) {
        if (!address.isLoopback && !address.isLinkLocal) addresses.add(address.address);
      }
    }
    return addresses.toList()..sort();
  }

  static Future<void> _handleRequest(HttpRequest request) async {
    final response = request.response;
    response.headers.set(HttpHeaders.cacheControlHeader, 'no-store');
    response.headers.contentType = ContentType.json;
    try {
      if (request.uri.path == '/health' && request.method == 'GET') {
        response.statusCode = HttpStatus.ok;
        response.write(jsonEncode({'service': 'NoteBW local sync', 'version': 1}));
        await response.close();
        return;
      }
      if (_activeToken == null || request.headers.value(HttpHeaders.authorizationHeader) != 'Bearer $_activeToken') {
        response.statusCode = HttpStatus.unauthorized;
        response.write(jsonEncode({'error': 'Неверный код сопряжения'}));
        await response.close();
        return;
      }
      if (request.uri.path == '/v1/export' && request.method == 'GET') {
        final bytes = await _buildBundle();
        response.statusCode = HttpStatus.ok;
        response.headers.contentType = ContentType('application', 'zip');
        response.headers.set(HttpHeaders.contentLengthHeader, bytes.length);
        response.add(bytes);
        await response.close();
        return;
      }
      if (request.uri.path == '/v1/import' && request.method == 'POST') {
        if (request.contentLength > _maxBundleBytes) {
          response.statusCode = HttpStatus.requestEntityTooLarge;
          response.write(jsonEncode({'error': 'Архив слишком большой'}));
          await response.close();
          return;
        }
        final bytes = await _readBody(request, _maxBundleBytes);
        final count = await _restoreBundle(bytes);
        response.statusCode = HttpStatus.ok;
        response.write(jsonEncode({'imported': count}));
        await response.close();
        return;
      }
      response.statusCode = HttpStatus.notFound;
      response.write(jsonEncode({'error': 'Маршрут не найден'}));
    } catch (e) {
      response.statusCode = HttpStatus.badRequest;
      response.write(jsonEncode({'error': e.toString()}));
    }
    await response.close();
  }

  static Future<List<int>> _readBody(HttpRequest request, int maxBytes) async {
    final out = BytesBuilder(copy: false);
    var size = 0;
    await for (final chunk in request) {
      size += chunk.length;
      if (size > maxBytes) throw const HttpException('Архив превышает допустимый размер');
      out.add(chunk);
    }
    return out.takeBytes();
  }

  static Future<List<int>> _buildBundle() async {
    final notes = await StorageService.loadNotes();
    final archive = Archive();
    final json = utf8.encode(jsonEncode(notes.map((n) => n.toJson()).toList()));
    archive.addFile(ArchiveFile('notes.json', json.length, json));
    final tombstones = await StorageService.loadTombstones();
    final deleted = utf8.encode(jsonEncode(tombstones.map((key, value) => MapEntry(key, value.toIso8601String()))));
    archive.addFile(ArchiveFile('deleted.json', deleted.length, deleted));
    for (final note in notes) {
      for (final attachment in note.attachments) {
        final name = _safeName(attachment.storedName);
        final file = await StorageService.attachmentFile(name);
        if (!await file.exists()) {
          throw StateError('Не найден файл вложения «${attachment.name}»');
        }
        final bytes = await file.readAsBytes();
        archive.addFile(ArchiveFile('attachments/$name', bytes.length, bytes));
      }
    }
    // Include ordinary workspace files (DOCX/PPTX/PDF/code/etc.) in device sync.
    final workspaceHashes = <String, String>{};
    if (await StorageService.workspaceDirectory.exists()) {
      await for (final entity in StorageService.workspaceDirectory.list(followLinks: false)) {
        if (entity is! File) continue;
        final name = _safeWorkspaceName(entity.uri.pathSegments.last);
        if (name.isEmpty) continue;
        final bytes = await entity.readAsBytes();
        workspaceHashes[name] = sha256.convert(bytes).toString();
        archive.addFile(ArchiveFile('workspace/$name', bytes.length, bytes));
      }
    }
    final workspaceManifest = utf8.encode(jsonEncode(workspaceHashes));
    archive.addFile(ArchiveFile('workspace-manifest.json', workspaceManifest.length, workspaceManifest));
    final encoded = ZipEncoder().encode(archive);
    if (encoded == null) throw StateError('Не удалось собрать архив синхронизации');
    if (encoded.length > _maxBundleBytes) throw StateError('Архив больше 128 МБ');
    return encoded;
  }

  static Future<int> _restoreBundle(List<int> bytes) async {
    final archive = ZipDecoder().decodeBytes(bytes, verify: true);
    final notesFile = archive.findFile('notes.json');
    if (notesFile == null) throw const FormatException('В архиве отсутствует notes.json');
    final decoded = jsonDecode(utf8.decode(notesFile.content as List<int>));
    if (decoded is! List) throw const FormatException('Некорректный список заметок');
    final notes = decoded
        .whereType<Map>()
        .map((entry) => Note.fromJson(Map<String, dynamic>.from(entry)))
        .toList();
    final tombstones = <String, DateTime>{};
    final deletedFile = archive.findFile('deleted.json');
    if (deletedFile != null) {
      final deletedDecoded = jsonDecode(utf8.decode(deletedFile.content as List<int>));
      if (deletedDecoded is Map) {
        for (final entry in deletedDecoded.entries) {
          final date = DateTime.tryParse(entry.value.toString());
          if (date != null) tombstones[entry.key.toString()] = date;
        }
      }
    }

    final expectedHashes = <String, String>{};
    for (final note in notes) {
      for (final attachment in note.attachments) {
        final name = _safeName(attachment.storedName);
        if (name.isNotEmpty && attachment.sha256.isNotEmpty) {
          expectedHashes[name] = attachment.sha256.toLowerCase();
        }
      }
    }
    for (final entry in archive.files) {
      if (!entry.isFile || !entry.name.startsWith('attachments/')) continue;
      final name = _safeName(entry.name.substring('attachments/'.length));
      if (name.isEmpty) continue;
      final content = entry.content as List<int>;
      final expected = expectedHashes[name];
      if (expected != null && sha256.convert(content).toString() != expected) {
        throw FormatException('SHA-256 не совпадает для вложения $name');
      }
      final file = await StorageService.attachmentFile(name);
      await file.writeAsBytes(content, flush: true);
    }
    final workspaceManifestFile = archive.findFile('workspace-manifest.json');
    final workspaceHashes = <String, String>{};
    if (workspaceManifestFile != null) {
      final manifestData = jsonDecode(utf8.decode(workspaceManifestFile.content as List<int>));
      if (manifestData is Map) {
        for (final entry in manifestData.entries) {
          workspaceHashes[_safeWorkspaceName(entry.key.toString())] = entry.value.toString().toLowerCase();
        }
      }
    }
    for (final entry in archive.files) {
      if (!entry.isFile || !entry.name.startsWith('workspace/')) continue;
      final name = _safeWorkspaceName(entry.name.substring('workspace/'.length));
      if (name.isEmpty) continue;
      final content = entry.content as List<int>;
      final actualHash = sha256.convert(content).toString();
      final expectedHash = workspaceHashes[name];
      if (expectedHash != null && expectedHash != actualHash) {
        throw FormatException('SHA-256 не совпадает для файла рабочей папки $name');
      }
      await _saveSyncedWorkspaceFile(name, content, actualHash);
    }
    final before = (await StorageService.loadNotes()).map((n) => n.id).toSet();
    await StorageService.mergeNotes(notes, incomingTombstones: tombstones);
    final after = await StorageService.loadNotes();
    return after.where((n) => !before.contains(n.id)).length;
  }

  static String _safeWorkspaceName(String value) => value
      .split(RegExp(r'[/\\]'))
      .last
      .replaceAll(RegExp(r'[\\/:*?"<>|]'), '_')
      .replaceAll('..', '_')
      .trim();

  static Future<void> _saveSyncedWorkspaceFile(String name, List<int> bytes, String hash) async {
    var target = await StorageService.workspaceFile(name);
    if (await target.exists()) {
      final existingHash = sha256.convert(await target.readAsBytes()).toString();
      if (existingHash == hash) return;
      final extension = name.contains('.') ? '.${name.split('.').last}' : '';
      final stem = extension.isEmpty ? name : name.substring(0, name.length - extension.length);
      target = await StorageService.workspaceFile('$stem (conflict-${hash.substring(0, 8)})$extension');
      if (await target.exists()) {
        final conflictHash = sha256.convert(await target.readAsBytes()).toString();
        if (conflictHash == hash) return;
        throw StateError('Конфликт имён файлов синхронизации: $name');
      }
    }
    await target.writeAsBytes(bytes, flush: true);
  }

  static Future<SyncResult> syncWith(String address, String token) async {
    final normalized = address.contains('://') ? address : 'http://$address';
    final base = Uri.parse(normalized.trim());
    if (base.scheme != 'http' || base.host.isEmpty) {
      throw const FormatException('Укажи адрес в формате 192.168.1.10:38641');
    }
    final client = HttpClient()..connectionTimeout = const Duration(seconds: 8);
    try {
      final localBundle = await _buildBundle();
      final uploadUri = base.replace(path: '/v1/import', query: null, fragment: null);
      final upload = await client.postUrl(uploadUri);
      upload.headers.set(HttpHeaders.authorizationHeader, 'Bearer ${token.trim()}');
      upload.headers.contentType = ContentType('application', 'zip');
      upload.add(localBundle);
      final uploadResponse = await upload.close();
      final uploadBody = await utf8.decoder.bind(uploadResponse).join();
      if (uploadResponse.statusCode != HttpStatus.ok) {
        throw HttpException('Приёмник отклонил отправку (${uploadResponse.statusCode}): $uploadBody');
      }
      final uploadJson = jsonDecode(uploadBody) as Map<String, dynamic>;

      final download = await client.getUrl(base.replace(path: '/v1/export', query: null, fragment: null));
      download.headers.set(HttpHeaders.authorizationHeader, 'Bearer ${token.trim()}');
      final downloadResponse = await download.close();
      if (downloadResponse.statusCode != HttpStatus.ok) {
        final body = await utf8.decoder.bind(downloadResponse).join();
        throw HttpException('Не удалось получить данные (${downloadResponse.statusCode}): $body');
      }
      final received = await _readStream(downloadResponse, _maxBundleBytes);
      final imported = await _restoreBundle(received);
      return SyncResult(
        imported: imported,
        exported: (uploadJson['imported'] as num?)?.toInt() ?? 0,
      );
    } finally {
      client.close(force: true);
    }
  }

  static Future<List<int>> _readStream(Stream<List<int>> stream, int maxBytes) async {
    final out = BytesBuilder(copy: false);
    var length = 0;
    await for (final chunk in stream) {
      length += chunk.length;
      if (length > maxBytes) throw const HttpException('Полученный архив превышает 128 МБ');
      out.add(chunk);
    }
    return out.takeBytes();
  }

  static String _safeName(String value) => value
      .split(RegExp(r'[/\\]'))
      .last
      .replaceAll(RegExp(r'[^a-zA-Z0-9_.-]'), '_');
}
