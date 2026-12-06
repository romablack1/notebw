import 'dart:convert';
import 'dart:io';

import 'package:path_provider/path_provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'app_localizations.dart';
import 'note.dart';

/// Local-first storage. Large note bodies are stored as individual files,
/// not in SharedPreferences. Preferences are used only for small settings.
class StorageService {
  static const _legacyNotesKey = 'notebw_notes_v1';
  static const _settingsKey = 'notebw_settings_v1';
  static late Directory _root;
  static late Directory _notesDir;
  static late Directory _attachmentsDir;
  static late Directory _workspaceDir;
  static late File _tombstonesFile;
  static SharedPreferences? _prefs;
  static final Map<String, Future<void>> _noteWriteQueues = {};
  static final Map<String, Future<void>> _fileWriteQueues = {};

  static Directory get rootDirectory => _root;
  static Directory get attachmentsDirectory => _attachmentsDir;
  static Directory get workspaceDirectory => _workspaceDir;

  static Future<void> init() async {
    _prefs = await SharedPreferences.getInstance();
    final base = await getApplicationSupportDirectory();
    _root = Directory('${base.path}${Platform.pathSeparator}NoteBW');
    _notesDir = Directory('${_root.path}${Platform.pathSeparator}notes');
    _attachmentsDir = Directory('${_root.path}${Platform.pathSeparator}attachments');
    _workspaceDir = Directory('${_root.path}${Platform.pathSeparator}workspace');
    _tombstonesFile = File('${_root.path}${Platform.pathSeparator}deleted.json');
    await _notesDir.create(recursive: true);
    await _attachmentsDir.create(recursive: true);
    await _workspaceDir.create(recursive: true);
    await _migrateLegacyNotes();
  }

  static Future<SharedPreferences> get _p async => _prefs ??= await SharedPreferences.getInstance();

  static Future<void> _migrateLegacyNotes() async {
    final prefs = await _p;
    final raw = prefs.getString(_legacyNotesKey);
    if (raw == null || raw.isEmpty) return;
    final existing = await _notesDir.list().where((e) => e is File && e.path.endsWith('.json')).isEmpty;
    if (existing) {
      try {
        final decoded = jsonDecode(raw) as List;
        final notes = decoded
            .whereType<Map>()
            .map((e) => Note.fromJson(Map<String, dynamic>.from(e)))
            .toList();
        for (final note in notes) {
          await saveNote(note);
        }
      } catch (_) {
        // Keep the legacy value untouched if migration cannot be completed.
        return;
      }
    }
    await prefs.remove(_legacyNotesKey);
  }

  static String _safeId(String id) => id.replaceAll(RegExp(r'[^a-zA-Z0-9_-]'), '_');

  static Future<List<Note>> loadNotes() async {
    final notes = <Note>[];
    await for (final entity in _notesDir.list()) {
      if (entity is! File || !entity.path.endsWith('.json')) continue;
      try {
        final decoded = jsonDecode(await entity.readAsString());
        if (decoded is! Map<String, dynamic>) continue;
        final note = Note.fromJson(decoded);
        final markdown = File('${_notesDir.path}${Platform.pathSeparator}${_safeId(note.id)}.md');
        if (await markdown.exists()) {
          note.content = await markdown.readAsString();
        } else {
          // Import/migrate older JSON-only records into a portable Markdown file.
          await saveNote(note);
        }
        notes.add(note);
      } catch (_) {
        // A damaged record is skipped; other notes remain available.
      }
    }
    notes.sort((a, b) => b.modified.compareTo(a.modified));
    return notes;
  }

  static Future<void> saveNote(Note note) {
    final id = _safeId(note.id);
    final markdown = File('${_notesDir.path}${Platform.pathSeparator}$id.md');
    final metadata = File('${_notesDir.path}${Platform.pathSeparator}$id.json');
    // Snapshot the data now so a queued write cannot observe later edits.
    final bodyBytes = utf8.encode(note.content);
    final data = note.toJson()..['content'] = '';
    final metadataBytes = utf8.encode(jsonEncode(data));
    final previous = _noteWriteQueues[id] ?? Future<void>.value();
    final operation = previous.catchError((Object _) {}).then((_) async {
      // Keep the body in plain Markdown so it remains portable.
      await _writeAtomic(markdown, bodyBytes);
      await _writeAtomic(metadata, metadataBytes);
    });
    _noteWriteQueues[id] = operation;
    return operation.whenComplete(() {
      if (identical(_noteWriteQueues[id], operation)) _noteWriteQueues.remove(id);
    });
  }

  static Future<void> _writeAtomic(File target, List<int> bytes) {
    final key = target.path;
    final previous = _fileWriteQueues[key] ?? Future<void>.value();
    final operation = previous.catchError((Object _) {}).then((_) async {
      final temp = File('${target.path}.${DateTime.now().microsecondsSinceEpoch}.tmp');
      final backup = File('${target.path}.bak');
      await temp.writeAsBytes(bytes, flush: true);
      try {
        if (await backup.exists()) await backup.delete();
        if (await target.exists()) await target.rename(backup.path);
        await temp.rename(target.path);
        if (await backup.exists()) await backup.delete();
      } catch (_) {
        if (!await target.exists() && await backup.exists()) await backup.rename(target.path);
        if (await temp.exists()) await temp.delete();
        rethrow;
      }
    });
    _fileWriteQueues[key] = operation;
    return operation.whenComplete(() {
      if (identical(_fileWriteQueues[key], operation)) _fileWriteQueues.remove(key);
    });
  }

  static Future<void> saveNotes(List<Note> notes) async {
    for (final note in notes) {
      await saveNote(note);
    }
  }

  /// Move a note to the local recycle bin. Its Markdown and attachments remain
  /// intact so restore is lossless and sync can carry the deletedAt marker.
  static Future<void> trashNote(Note note) async {
    if (note.deletedAt != null) return;
    note.deletedAt = DateTime.now();
    note.isPinned = false;
    note.isArchived = false;
    note.modified = DateTime.now();
    await saveNote(note);
  }

  /// Restore a soft-deleted note and remove any legacy permanent-delete marker.
  static Future<void> restoreNote(Note note) async {
    if (note.deletedAt == null) return;
    note.deletedAt = null;
    note.modified = DateTime.now();
    final tombstones = await loadTombstones();
    if (tombstones.remove(note.id) != null) {
      await saveTombstones(tombstones);
    }
    await saveNote(note);
  }

  /// Permanently delete a note. Callers must also remove its attachment files.
  static Future<void> permanentlyDeleteNote(Note note) async {
    final tombstones = await loadTombstones();
    tombstones[note.id] = DateTime.now();
    await saveTombstones(tombstones);
    await deleteNoteFile(note);
  }

  /// Backward-compatible permanent-delete entry point for older call sites.
  static Future<void> deleteNote(Note note) => permanentlyDeleteNote(note);

  static Future<List<Note>> loadTrash() async {
    final notes = await loadNotes();
    final trashed = notes.where((note) => note.deletedAt != null).toList();
    trashed.sort((a, b) => b.deletedAt!.compareTo(a.deletedAt!));
    return trashed;
  }

  static Future<Map<String, DateTime>> loadTombstones() async {
    if (!await _tombstonesFile.exists()) return {};
    try {
      final raw = jsonDecode(await _tombstonesFile.readAsString());
      if (raw is! Map) return {};
      return raw.map((key, value) => MapEntry(
            key.toString(),
            DateTime.tryParse(value.toString()) ?? DateTime.fromMillisecondsSinceEpoch(0),
          ));
    } catch (_) {
      return {};
    }
  }

  static Future<void> saveTombstones(Map<String, DateTime> tombstones) async {
    final encoded = jsonEncode(tombstones.map((key, value) => MapEntry(key, value.toIso8601String())));
    await _writeAtomic(_tombstonesFile, utf8.encode(encoded));
  }

  static Future<File> workspaceFile(String fileName) async {
    final safeName = fileName.replaceAll(RegExp(r'[\\/:*?"<>|]'), '_').replaceAll('..', '_');
    return File('${_workspaceDir.path}${Platform.pathSeparator}$safeName');
  }

  static Future<File> attachmentFile(String storedName) async {
    final safeName = storedName.replaceAll(RegExp(r'[^a-zA-Z0-9_.-]'), '_');
    return File('${_attachmentsDir.path}${Platform.pathSeparator}$safeName');
  }

  static Future<void> mergeNotes(
    List<Note> incoming, {
    Map<String, DateTime> incomingTombstones = const {},
  }) async {
    final tombstones = await loadTombstones();
    for (final entry in incomingTombstones.entries) {
      final existing = tombstones[entry.key];
      if (existing == null || entry.value.isAfter(existing)) {
        tombstones[entry.key] = entry.value;
      }
    }

    final current = await loadNotes();
    final byId = {for (final n in current) n.id: n};
    for (final entry in tombstones.entries) {
      final currentNote = byId[entry.key];
      if (currentNote != null && !currentNote.modified.isAfter(entry.value)) {
        for (final attachment in currentNote.attachments) {
          final file = await attachmentFile(attachment.storedName);
          if (await file.exists()) await file.delete();
        }
        await deleteNoteFile(currentNote);
        byId.remove(entry.key);
      }
    }

    for (final candidate in incoming) {
      final deletedAt = tombstones[candidate.id];
      if (deletedAt != null) {
        if (!candidate.modified.isAfter(deletedAt)) continue;
        tombstones.remove(candidate.id);
      }
      final existing = byId[candidate.id];
      if (existing == null || candidate.modified.isAfter(existing.modified)) {
        byId[candidate.id] = candidate;
        await saveNote(candidate);
      }
    }
    await saveTombstones(tombstones);
  }

  static Future<void> deleteNoteFile(Note note) async {
    final id = _safeId(note.id);
    for (final suffix in ['.json', '.md', '.json.tmp', '.md.tmp', '.json.bak', '.md.bak']) {
      final file = File('${_notesDir.path}${Platform.pathSeparator}$id$suffix');
      if (await file.exists()) await file.delete();
    }
  }

  static Future<Map<String, String>> loadSettings() async {
    final p = await _p;
    final raw = p.getString(_settingsKey);
    if (raw == null) return {};
    try {
      final decoded = jsonDecode(raw) as Map<String, dynamic>;
      // Remove credentials and provider settings left by the former AI build.
      final clean = <String, String>{};
      if (decoded['theme'] != null) clean['theme'] = decoded['theme'].toString();
      if (decoded['language'] != null && noteBwSupportedLanguageCodes.contains(decoded['language'].toString())) {
        clean['language'] = decoded['language'].toString();
      }
      if (clean.length != decoded.length) await saveSettings(clean);
      return clean;
    } catch (_) {
      return {};
    }
  }

  static Future<void> saveSettings(Map<String, String> settings) async {
    final p = await _p;
    await p.setString(_settingsKey, jsonEncode(settings));
  }

  static Future<String> exportNotesJson(List<Note> notes) async =>
      const JsonEncoder.withIndent('  ').convert(notes.map((n) => n.toJson()).toList());

  static Future<List<Note>?> importNotesJson(String raw) async {
    try {
      final decoded = jsonDecode(raw) as List;
      return decoded
          .whereType<Map>()
          .map((e) => Note.fromJson(Map<String, dynamic>.from(e)))
          .toList();
    } catch (_) {
      return null;
    }
  }
}
