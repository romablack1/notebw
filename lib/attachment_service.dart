import 'dart:io';
import 'dart:math';

import 'package:crypto/crypto.dart';
import 'package:file_picker/file_picker.dart';
import 'package:share_plus/share_plus.dart';

import 'note.dart';
import 'storage.dart';

class AttachmentService {
  static Future<List<NoteAttachment>> pickAndStore() async {
    final result = await FilePicker.platform.pickFiles(
      allowMultiple: true,
      withReadStream: true,
      type: FileType.any,
    );
    if (result == null) return [];

    final saved = <NoteAttachment>[];
    for (final picked in result.files) {
      final now = DateTime.now();
      final ext = picked.extension == null ? '' : '.${picked.extension}';
      final random = '${now.microsecondsSinceEpoch}_${Random.secure().nextInt(1 << 32).toRadixString(16)}';
      final storedName = '$random$ext';
      final file = await StorageService.attachmentFile(storedName);
      try {
        final digest = await _writePickedFile(picked, file);
        saved.add(NoteAttachment(
          id: random,
          name: picked.name,
          storedName: storedName,
          mimeType: _mimeFor(picked.extension),
          size: await file.length(),
          sha256: digest,
          added: now,
        ));
      } catch (_) {
        if (await file.exists()) await file.delete();
        rethrow;
      }
    }
    return saved;
  }

  static Future<String> _writePickedFile(PlatformFile picked, File target) async {
    if (picked.readStream != null) {
      final output = target.openWrite();
      final digestSink = _SingleDigestSink();
      final hashSink = sha256.startChunkedConversion(digestSink);
      var hashClosed = false;
      try {
        await for (final chunk in picked.readStream!) {
          output.add(chunk);
          hashSink.add(chunk);
        }
        hashSink.close();
        hashClosed = true;
        await output.flush();
        await output.close();
      } catch (_) {
        if (!hashClosed) {
          try {
            hashSink.close();
          } catch (_) {
            // Preserve the original stream/write error.
          }
        }
        await output.close();
        rethrow;
      }
      final digest = digestSink.value;
      if (digest == null) {
        throw StateError('Не удалось вычислить SHA-256 для ${picked.name}');
      }
      return digest.toString();
    }

    if (picked.path != null && await File(picked.path!).exists()) {
      await File(picked.path!).copy(target.path);
    } else if (picked.bytes != null) {
      await target.writeAsBytes(picked.bytes!, flush: true);
    } else {
      throw StateError('Системный файловый диалог не предоставил содержимое ${picked.name}.');
    }
    return (await sha256.bind(target.openRead()).first).toString();
  }

  static Future<bool> verify(NoteAttachment attachment) async {
    final file = await StorageService.attachmentFile(attachment.storedName);
    if (!await file.exists() || attachment.sha256.isEmpty) return false;
    final digest = (await sha256.bind(file.openRead()).first).toString();
    return digest.toLowerCase() == attachment.sha256.toLowerCase();
  }

  static Future<void> share(NoteAttachment attachment) async {
    final file = await StorageService.attachmentFile(attachment.storedName);
    if (!await file.exists()) throw StateError('Файл вложения не найден: ${attachment.name}');
    if (Platform.isLinux || Platform.isWindows || Platform.isMacOS) {
      final destination = await FilePicker.platform.saveFile(fileName: attachment.name);
      if (destination == null) return;
      await file.copy(destination);
      return;
    }
    await Share.shareXFiles([XFile(file.path)], text: attachment.name);
  }

  static Future<void> delete(NoteAttachment attachment) async {
    final file = await StorageService.attachmentFile(attachment.storedName);
    if (await file.exists()) await file.delete();
  }

  static String _mimeFor(String? ext) => switch ((ext ?? '').toLowerCase()) {
        'png' => 'image/png',
        'jpg' || 'jpeg' => 'image/jpeg',
        'gif' => 'image/gif',
        'webp' => 'image/webp',
        'pdf' => 'application/pdf',
        'docx' => 'application/vnd.openxmlformats-officedocument.wordprocessingml.document',
        'xlsx' => 'application/vnd.openxmlformats-officedocument.spreadsheetml.sheet',
        'pptx' => 'application/vnd.openxmlformats-officedocument.presentationml.presentation',
        'txt' => 'text/plain',
        'md' => 'text/markdown',
        'zip' => 'application/zip',
        _ => 'application/octet-stream',
      };
}

/// Collects the single digest emitted when a chunked hash conversion closes.
/// This avoids buffering an entire attachment in memory.
class _SingleDigestSink implements Sink<Digest> {
  Digest? value;
  bool _closed = false;

  @override
  void add(Digest data) {
    if (_closed) throw StateError('Digest sink is already closed.');
    if (value != null) throw StateError('A hash conversion emitted more than one digest.');
    value = data;
  }

  @override
  void close() {
    _closed = true;
  }
}
