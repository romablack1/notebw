import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_markdown/flutter_markdown.dart';
import 'package:flutter_staggered_grid_view/flutter_staggered_grid_view.dart';

import 'app_localizations.dart';
import 'attachment_service.dart';
import 'checklist_helper.dart';
import 'case_choice_helper.dart';
import 'file_manager_screen.dart';
import 'graph_screen.dart';
import 'note.dart';
import 'note_editor_screen.dart';
import 'settings_screen.dart';
import 'storage.dart';

class HomeScreen extends StatefulWidget {
  const HomeScreen({super.key});

  @override
  State<HomeScreen> createState() => _HomeScreenState();
}

class _HomeScreenState extends State<HomeScreen> {
  List<Note> _notes = [];
  Map<String, String> _settings = {};
  bool _loading = true;
  String _section = 'notes';
  String _query = '';
  String? _label;
  final TextEditingController _searchController = TextEditingController();
  final TextEditingController _quickController = TextEditingController();

  // Keep the desktop app bar search aligned with the right edge of the
  // fixed-width navigation rail below it.
  static const double _sidebarWidth = 248;

  static const Set<String> _investigationTypes = {
    'case',
    'evidence',
    'person',
    'asset',
    'event',
  };

  static const List<Color> _lightPalette = [
    Color(0xFFFFFFFF),
    Color(0xFFFFF3C7),
    Color(0xFFF9E1E1),
    Color(0xFFE2F0E7),
    Color(0xFFE3ECFC),
    Color(0xFFF0E4FA),
    Color(0xFFFFE7D5),
    Color(0xFFE7E9ED),
  ];

  static const List<Color> _darkPalette = [
    Color(0xFF202127),
    Color(0xFF443A22),
    Color(0xFF472B30),
    Color(0xFF263D32),
    Color(0xFF29364D),
    Color(0xFF3D2D4C),
    Color(0xFF493528),
    Color(0xFF343740),
  ];

  List<Note> get _allVisible =>
      _notes.where((note) => note.deletedAt == null).toList();

  List<Note> get _trash =>
      _notes.where((note) => note.deletedAt != null).toList()
        ..sort((a, b) => b.deletedAt!.compareTo(a.deletedAt!));

  List<Note> get _active => _notes
      .where((note) => note.deletedAt == null && !note.isArchived)
      .toList();

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void dispose() {
    _searchController.dispose();
    _quickController.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    try {
      final values = await Future.wait([
        StorageService.loadNotes(),
        StorageService.loadSettings(),
      ]);
      if (!mounted) return;
      setState(() {
        _notes = values[0] as List<Note>;
        _settings = values[1] as Map<String, String>;
        _loading = false;
      });
    } catch (error) {
      if (!mounted) return;
      setState(() => _loading = false);
      _message(
        tr(context, 'home.loadError').replaceAll('{error}', '$error'),
        error: true,
      );
    }
  }

  Future<void> _refresh() async {
    final notes = await StorageService.loadNotes();
    if (!mounted) return;
    setState(() => _notes = notes);
  }

  void _message(String message, {bool error = false}) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(message),
        backgroundColor: error ? Theme.of(context).colorScheme.error : null,
      ),
    );
  }

  bool get _isWide => MediaQuery.sizeOf(context).width >= 900;

  List<Note> _notesForSection() {
    final query = _query.trim().toLowerCase();
    Iterable<Note> result;
    switch (_section) {
      case 'cases':
        // Show one visible case card per title. Legacy duplicate case records
        // remain stored (and their linked materials are preserved), but they
        // no longer create duplicate entries throughout the UI.
        final activeCases = _active.where((note) => note.type == 'case');
        final materials = _active.where(
          (note) =>
              _investigationTypes.contains(note.type) && note.type != 'case',
        );
        result = <Note>[...uniqueCasesByTitle(activeCases), ...materials];
        break;
      case 'archive':
        result = _notes.where(
          (note) => note.deletedAt == null && note.isArchived,
        );
        break;
      case 'trash':
        result = _trash;
        break;
      case 'all':
        result = _active;
        break;
      case 'notes':
      default:
        result = _active.where(
          (note) => !_investigationTypes.contains(note.type),
        );
    }
    if (_label != null) {
      result = result.where(
        (note) =>
            note.tags.contains(_label) ||
            note.folder.toLowerCase() == _label!.toLowerCase(),
      );
    }
    if (query.isNotEmpty) {
      result = result.where(
        (note) =>
            note.title.toLowerCase().contains(query) ||
            note.content.toLowerCase().contains(query) ||
            note.tags.any((tag) => tag.toLowerCase().contains(query)) ||
            note.folder.toLowerCase().contains(query) ||
            tr(context, 'type.${note.type}').toLowerCase().contains(query),
      );
    }
    final notes = result.toList();
    notes.sort((a, b) {
      if (_section != 'trash' && a.isPinned != b.isPinned) {
        return a.isPinned ? -1 : 1;
      }
      return b.modified.compareTo(a.modified);
    });
    return notes;
  }

  Future<void> _create(String type, {String initialText = ''}) async {
    // Do not create another untouched default case with the same placeholder
    // title. Reopen the existing draft; rename it first to create a separate case.
    if (type == 'case') {
      const legacyDefaultCaseTitles = {
        'новое расследование',
        'new investigation',
        'neue ermittlung',
      };
      final existingDefaultCases = uniqueCasesByTitle(
        _active.where(
          (candidate) =>
              candidate.type == 'case' &&
              (candidate.title.trim().toLowerCase() ==
                      tr(context, 'home.defaultCase').toLowerCase() ||
                  legacyDefaultCaseTitles.contains(
                    candidate.title.trim().toLowerCase(),
                  )),
        ),
      );
      if (existingDefaultCases.isNotEmpty) {
        _message(
          tr(
            context,
            'home.caseDraftExists',
          ).replaceAll('{title}', tr(context, 'home.defaultCase')),
        );
        await _openNote(existingDefaultCases.first);
        return;
      }
    }

    Note? parentCase;
    if (_investigationTypes.contains(type) && type != 'case') {
      final cases = uniqueCasesByTitle(
        _active.where((candidate) => candidate.type == 'case'),
      );
      if (cases.length == 1) {
        parentCase = cases.single;
      } else if (cases.length > 1) {
        final selectedId = await showModalBottomSheet<String>(
          context: context,
          showDragHandle: true,
          builder: (sheetContext) => SafeArea(
            child: ListView(
              shrinkWrap: true,
              padding: const EdgeInsets.fromLTRB(12, 4, 12, 18),
              children: [
                ListTile(
                  title: Text(
                    tr(sheetContext, 'case.pickTitle'),
                    style: const TextStyle(fontWeight: FontWeight.w800),
                  ),
                ),
                for (final item in cases)
                  ListTile(
                    leading: const Icon(Icons.folder_special_outlined),
                    title: Text(
                      item.title.trim().isEmpty
                          ? tr(sheetContext, 'home.noTitle')
                          : localizedDefaultTitle(
                              Localizations.localeOf(sheetContext).languageCode,
                              item.type,
                              item.title,
                            ),
                    ),
                    subtitle: Text(
                      '${localizedCaseStatus(sheetContext, item.status)} · ${tr(sheetContext, 'case.created')} ${formatCaseCreatedDate(
                          item.created,
                          languageCode: Localizations.localeOf(sheetContext).languageCode,
                        )}',
                    ),
                    onTap: () => Navigator.pop(sheetContext, item.id),
                  ),
                ListTile(
                  leading: const Icon(Icons.link_off),
                  title: Text(tr(sheetContext, 'case.noLink')),
                  onTap: () => Navigator.pop(sheetContext, ''),
                ),
              ],
            ),
          ),
        );
        if (selectedId == null) return;
        if (selectedId.isNotEmpty) {
          for (final item in cases) {
            if (item.id == selectedId) {
              parentCase = item;
              break;
            }
          }
        }
      }
    }
    final note = Note.create(
      type: type,
      caseId: type == 'case' ? null : parentCase?.id,
    );
    note.title = switch (type) {
      'case' => tr(context, 'home.defaultCase'),
      'evidence' => tr(context, 'home.defaultEvidence'),
      'person' => tr(context, 'home.defaultPerson'),
      'asset' => tr(context, 'home.defaultAsset'),
      'event' => tr(context, 'home.defaultEvent'),
      'checklist' => tr(context, 'home.defaultChecklist'),
      _ => tr(context, 'home.defaultNote'),
    };
    if (initialText.isNotEmpty && type != 'checklist') {
      note.title = initialText.trim().length <= 90
          ? initialText.trim()
          : '${initialText.trim().substring(0, 87)}…';
      note.content = '';
    } else {
      switch (type) {
        case 'case':
          note.content =
              '# ${tr(context, 'template.case.goal')}\n\n'
              '## ${tr(context, 'template.case.summary')}\n\n'
              '## ${tr(context, 'template.case.plan')}\n\n'
              '## ${tr(context, 'template.case.timeline')}\n\n'
              '## ${tr(context, 'template.case.hypotheses')}\n\n'
              '## ${tr(context, 'template.case.artifacts')}\n\n'
              '## ${tr(context, 'template.case.related')}\n\n'
              '## ${tr(context, 'template.case.conclusions')}\n';
          break;
        case 'evidence':
          note.content =
              '# ${tr(context, 'template.evidence.title')}\n\n'
              '**${tr(context, 'template.evidence.source')}**\n\n'
              '**${tr(context, 'template.evidence.time')}**\n\n'
              '**${tr(context, 'template.evidence.hash')}**\n\n'
              '**${tr(context, 'template.evidence.chain')}**\n\n'
              '**${tr(context, 'template.evidence.description')}**\n\n'
              '## ${tr(context, 'template.case.related')}\n\n';
          break;
        case 'person':
          note.content =
              '# ${tr(context, 'template.person.title')}\n\n'
              '## ${tr(context, 'template.person.ids')}\n\n'
              '## ${tr(context, 'template.person.accounts')}\n\n'
              '## ${tr(context, 'template.person.facts')}\n\n'
              '## ${tr(context, 'template.person.sources')}\n\n';
          break;
        case 'asset':
          note.content =
              '# ${tr(context, 'template.asset.title')}\n\n'
              '**${tr(context, 'template.asset.kind')}**\n\n'
              '**${tr(context, 'template.asset.address')}**\n\n'
              '**${tr(context, 'template.asset.owner')}**\n\n'
              '## ${tr(context, 'template.asset.services')}\n\n'
              '## ${tr(context, 'template.asset.vulnerabilities')}\n\n'
              '## ${tr(context, 'template.asset.sources')}\n\n';
          break;
        case 'event':
          note.content =
              '# ${tr(context, 'template.event.title')}\n\n'
              '**${tr(context, 'template.event.time')}**\n\n'
              '**${tr(context, 'template.event.timeSource')}**\n\n'
              '**${tr(context, 'template.event.description')}**\n\n'
              '**${tr(context, 'template.event.artifacts')}**\n\n'
              '**${tr(context, 'template.event.related')}**\n';
          break;
        case 'checklist':
          // Real Quill checklist lines, not plain text that only looks like tasks.
          note.title = tr(context, 'home.defaultChecklist');
          final tasks = normalizeChecklistTasks(initialText);
          note.richTextDelta = jsonEncode(buildChecklistDelta(tasks));
          note.content = buildChecklistMarkdown(tasks);
          break;
        default:
          break;
      }
    }
    await StorageService.saveNote(note);
    if (!mounted) return;
    setState(() {
      _notes.insert(0, note);
      _section = _investigationTypes.contains(type) ? 'cases' : 'notes';
      _label = null;
    });
    await _openNote(note);
  }

  Future<void> _quickCreate({bool checklist = false}) async {
    final value = _quickController.text.trim();
    if (value.isEmpty && !checklist) {
      await _showCreateChooser();
      return;
    }
    _quickController.clear();
    await _create(checklist ? 'checklist' : 'note', initialText: value);
  }

  Future<void> _quickAttach() async {
    final note = Note.create();
    try {
      final files = await AttachmentService.pickAndStore();
      if (files.isEmpty) return;
      note.attachments.addAll(files);
      await StorageService.saveNote(note);
      if (!mounted) return;
      setState(() {
        _notes.insert(0, note);
        _section = 'notes';
      });
      await _openNote(note);
    } catch (error) {
      _message(
        tr(context, 'home.attachmentAddError').replaceAll('{error}', '$error'),
        error: true,
      );
    }
  }

  Future<void> _showCreateChooser() async {
    final result = await showModalBottomSheet<String>(
      context: context,
      showDragHandle: true,
      isScrollControlled: true,
      builder: (context) => SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(18, 8, 18, 24),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                tr(context, 'home.createTitle'),
                style: const TextStyle(
                  fontSize: 20,
                  fontWeight: FontWeight.w800,
                ),
              ),
              const SizedBox(height: 12),
              GridView.count(
                crossAxisCount: MediaQuery.sizeOf(context).width > 650 ? 3 : 2,
                shrinkWrap: true,
                physics: const NeverScrollableScrollPhysics(),
                mainAxisSpacing: 8,
                crossAxisSpacing: 8,
                childAspectRatio: 2.45,
                children: [
                  _CreateChoice(
                    value: 'note',
                    icon: Icons.note_add_outlined,
                    label: tr(context, 'type.note'),
                  ),
                  _CreateChoice(
                    value: 'checklist',
                    icon: Icons.checklist_outlined,
                    label: tr(context, 'type.checklist'),
                  ),
                  _CreateChoice(
                    value: 'case',
                    icon: Icons.folder_special_outlined,
                    label: tr(context, 'type.case'),
                  ),
                  _CreateChoice(
                    value: 'evidence',
                    icon: Icons.inventory_2_outlined,
                    label: tr(context, 'type.evidence'),
                  ),
                  _CreateChoice(
                    value: 'person',
                    icon: Icons.person_outline,
                    label: tr(context, 'type.person'),
                  ),
                  _CreateChoice(
                    value: 'asset',
                    icon: Icons.devices_other_outlined,
                    label: tr(context, 'type.asset'),
                  ),
                  _CreateChoice(
                    value: 'event',
                    icon: Icons.timeline_outlined,
                    label: tr(context, 'type.event'),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
    if (result != null) await _create(result);
  }

  Future<void> _openNote(Note note) async {
    if (!mounted) return;
    if (_isWide) {
      await showDialog<void>(
        context: context,
        barrierColor: Colors.black54,
        builder: (dialogContext) {
          final screen = MediaQuery.sizeOf(dialogContext);
          final width = (screen.width - 56).clamp(520.0, 980.0).toDouble();
          final height = (screen.height - 44).clamp(420.0, 1000.0).toDouble();
          final surface = Theme.of(dialogContext).colorScheme.surface;
          return Dialog(
            backgroundColor: surface,
            surfaceTintColor: Colors.transparent,
            insetPadding: const EdgeInsets.symmetric(
              horizontal: 28,
              vertical: 22,
            ),
            clipBehavior: Clip.antiAlias,
            child: SizedBox(
              width: width,
              height: height,
              child: Material(
                color: surface,
                child: NoteEditorScreen(
                  key: ValueKey(note.id),
                  note: note,
                  allNotes: _allVisible,
                  embedded: true,
                  onChanged: _noteChanged,
                  onDeleted: (value) => _trashNote(value, closeEditor: true),
                  onConnect: _connectNotes,
                  onNoteSelected: (linked) {
                    Navigator.of(dialogContext).pop();
                    _openNote(linked);
                  },
                ),
              ),
            ),
          );
        },
      );
    } else {
      await Navigator.of(context).push(
        MaterialPageRoute<void>(
          builder: (_) => NoteEditorScreen(
            key: ValueKey(note.id),
            note: note,
            allNotes: _allVisible,
            onChanged: _noteChanged,
            onDeleted: (value) => _trashNote(value, closeEditor: true),
            onConnect: _connectNotes,
            onNoteSelected: _openNote,
          ),
        ),
      );
    }
    await _refresh();
  }

  void _noteChanged(Note note) {
    if (!mounted) return;
    setState(() {
      final index = _notes.indexWhere((candidate) => candidate.id == note.id);
      if (index >= 0) _notes[index] = note;
    });
  }

  Future<void> _trashNote(Note note, {bool closeEditor = false}) async {
    final approved = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: Text(tr(dialogContext, 'home.trashConfirmTitle')),
        content: Text(
          tr(
            dialogContext,
            'home.trashConfirm',
          ).replaceAll('{title}', note.title),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogContext, false),
            child: Text(tr(dialogContext, 'home.cancel')),
          ),
          FilledButton.icon(
            onPressed: () => Navigator.pop(dialogContext, true),
            icon: const Icon(Icons.delete_outline),
            label: Text(tr(dialogContext, 'home.moveToTrash')),
          ),
        ],
      ),
    );
    if (approved != true) return;
    await StorageService.trashNote(note);
    if (!mounted) return;
    setState(() {
      final index = _notes.indexWhere((candidate) => candidate.id == note.id);
      if (index >= 0) _notes[index] = note;
    });
    if (closeEditor && Navigator.of(context).canPop()) {
      Navigator.of(context).pop();
    }
    _message(tr(context, 'home.moveToTrash'));
  }

  Future<void> _restoreNote(Note note) async {
    await StorageService.restoreNote(note);
    if (!mounted) return;
    setState(() {
      final index = _notes.indexWhere((candidate) => candidate.id == note.id);
      if (index >= 0) _notes[index] = note;
    });
    _message(tr(context, 'home.restore'));
  }

  Future<void> _permanentlyDelete(Note note) async {
    final approved = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: Text(tr(dialogContext, 'home.permanentDeleteTitle')),
        content: Text(
          tr(
            dialogContext,
            'home.permanentDeleteConfirm',
          ).replaceAll('{title}', note.title),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogContext, false),
            child: Text(tr(dialogContext, 'home.cancel')),
          ),
          FilledButton(
            style: FilledButton.styleFrom(
              backgroundColor: Theme.of(context).colorScheme.error,
            ),
            onPressed: () => Navigator.pop(dialogContext, true),
            child: Text(tr(dialogContext, 'home.deleteForever')),
          ),
        ],
      ),
    );
    if (approved != true) return;
    await _deletePermanently(note);
    if (!mounted) return;
    setState(() => _notes.removeWhere((candidate) => candidate.id == note.id));
    _message(tr(context, 'home.deleteForever'));
  }

  Future<void> _deletePermanently(Note note) async {
    for (final attachment in note.attachments) {
      try {
        await AttachmentService.delete(attachment);
      } catch (_) {
        // Continue deleting the record; report missing/orphaned files separately.
      }
    }
    await StorageService.permanentlyDeleteNote(note);
  }

  Future<void> _emptyTrash() async {
    final items = _trash;
    if (items.isEmpty) return;
    final approved = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: Text(tr(dialogContext, 'home.emptyTrashTitle')),
        content: Text(
          tr(
            dialogContext,
            'home.emptyTrashConfirm',
          ).replaceAll('{count}', '${items.length}'),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogContext, false),
            child: Text(tr(dialogContext, 'home.cancel')),
          ),
          FilledButton(
            style: FilledButton.styleFrom(
              backgroundColor: Theme.of(context).colorScheme.error,
            ),
            onPressed: () => Navigator.pop(dialogContext, true),
            child: Text(tr(dialogContext, 'home.emptyTrash')),
          ),
        ],
      ),
    );
    if (approved != true) return;
    for (final note in items) {
      await _deletePermanently(note);
    }
    if (!mounted) return;
    setState(() => _notes.removeWhere((note) => note.deletedAt != null));
    _message(tr(context, 'home.emptyTrash'));
  }

  Future<void> _togglePin(Note note) async {
    note.isPinned = !note.isPinned;
    note.modified = DateTime.now();
    await StorageService.saveNote(note);
    _noteChanged(note);
  }

  Future<void> _toggleArchive(Note note) async {
    note.isArchived = !note.isArchived;
    note.modified = DateTime.now();
    await StorageService.saveNote(note);
    if (!mounted) return;
    setState(() => _notes = _notes);
    _message(
      note.isArchived
          ? tr(context, 'home.archiveMoved')
          : tr(context, 'home.archiveRestored'),
    );
  }

  Future<void> _setColor(Note note) async {
    final dark = Theme.of(context).brightness == Brightness.dark;
    final palette = dark ? _darkPalette : _lightPalette;
    final selected = await showModalBottomSheet<int?>(
      context: context,
      showDragHandle: true,
      builder: (context) => Padding(
        padding: const EdgeInsets.fromLTRB(18, 12, 18, 28),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              tr(context, 'home.noteColor'),
              style: const TextStyle(fontSize: 17, fontWeight: FontWeight.w700),
            ),
            const SizedBox(height: 14),
            Wrap(
              spacing: 12,
              runSpacing: 12,
              children: [
                for (var index = 0; index < palette.length; index++)
                  InkWell(
                    borderRadius: BorderRadius.circular(30),
                    onTap: () =>
                        Navigator.pop(context, palette[index].toARGB32()),
                    child: Container(
                      width: 42,
                      height: 42,
                      decoration: BoxDecoration(
                        color: palette[index],
                        shape: BoxShape.circle,
                        border: Border.all(
                          color: Theme.of(context).colorScheme.outlineVariant,
                        ),
                      ),
                      child: note.colorValue == palette[index].toARGB32()
                          ? Icon(
                              Icons.check,
                              color: dark ? Colors.white : Colors.black,
                            )
                          : null,
                    ),
                  ),
                OutlinedButton.icon(
                  onPressed: () => Navigator.pop(context, 0),
                  icon: const Icon(Icons.format_color_reset),
                  label: Text(tr(context, 'home.noColor')),
                ),
              ],
            ),
          ],
        ),
      ),
    );
    if (selected == null) return;
    note.colorValue = selected == 0 ? null : selected;
    note.modified = DateTime.now();
    await StorageService.saveNote(note);
    _noteChanged(note);
  }

  Future<void> _cardAction(Note note, String action) async {
    switch (action) {
      case 'pin':
        await _togglePin(note);
        break;
      case 'archive':
        await _toggleArchive(note);
        break;
      case 'color':
        await _setColor(note);
        break;
      case 'trash':
        await _trashNote(note);
        break;
      case 'restore':
        await _restoreNote(note);
        break;
      case 'delete':
        await _permanentlyDelete(note);
        break;
    }
  }

  Future<void> _connectNotes(Note source, Note target) async {
    if (source.id == target.id) return;
    if (source.relations.any((relation) => relation.targetId == target.id)) {
      _message(tr(context, 'home.alreadyConnected'));
      return;
    }
    final labelController = TextEditingController(
      text: tr(context, 'graph.defaultRelation'),
    );
    final label = await showDialog<String>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: Text(tr(dialogContext, 'graph.newRelation')),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              '«${source.title}» → «${target.title}»',
              maxLines: 3,
              overflow: TextOverflow.ellipsis,
            ),
            const SizedBox(height: 12),
            TextField(
              controller: labelController,
              autofocus: true,
              maxLength: 48,
              decoration: InputDecoration(
                labelText: tr(dialogContext, 'graph.relationType'),
                hintText: tr(dialogContext, 'graph.relationHint'),
              ),
            ),
          ],
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogContext),
            child: Text(tr(dialogContext, 'home.cancel')),
          ),
          FilledButton(
            onPressed: () =>
                Navigator.pop(dialogContext, labelController.text.trim()),
            child: Text(tr(dialogContext, 'graph.create')),
          ),
        ],
      ),
    );
    labelController.dispose();
    if (label == null) return;
    source.relations.add(
      NoteRelation(
        targetId: target.id,
        label: label.isEmpty ? tr(context, 'graph.defaultRelation') : label,
        createdAt: DateTime.now(),
      ),
    );
    source.modified = DateTime.now();
    await StorageService.saveNote(source);
    if (!mounted) return;
    setState(() {
      final index = _notes.indexWhere((note) => note.id == source.id);
      if (index >= 0) _notes[index] = source;
    });
    _message(
      tr(context, 'home.connectionCreated')
          .replaceAll('{source}', source.title)
          .replaceAll('{target}', target.title),
    );
  }

  Future<void> _disconnectNotes(Note source, Note target) async {
    final before = source.relations.length;
    source.relations.removeWhere((relation) => relation.targetId == target.id);
    if (source.relations.length == before) return;

    source.modified = DateTime.now();
    await StorageService.saveNote(source);
    if (!mounted) return;
    setState(() {
      final index = _notes.indexWhere((note) => note.id == source.id);
      if (index >= 0) _notes[index] = source;
    });
    _message(
      tr(context, 'home.connectionDeleted')
          .replaceAll('{source}', source.title)
          .replaceAll('{target}', target.title),
    );
  }

  Future<void> _openFiles() async {
    await Navigator.of(
      context,
    ).push(MaterialPageRoute<void>(builder: (_) => const FileManagerScreen()));
    await _refresh();
  }

  Future<void> _openSettings() async {
    await Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => SettingsScreen(
          notes: _notes,
          settings: _settings,
          onDataChanged: _refresh,
        ),
      ),
    );
    _settings = await StorageService.loadSettings();
    await _refresh();
  }

  void _selectSection(String section, {String? label}) {
    setState(() {
      _section = section;
      _label = label;
      _query = '';
      _searchController.clear();
    });
    if (Navigator.of(context).canPop() && !_isWide) {
      Navigator.of(context).pop();
    }
  }

  @override
  Widget build(BuildContext context) {
    if (_loading) {
      return const Scaffold(body: Center(child: CircularProgressIndicator()));
    }
    final wide = MediaQuery.sizeOf(context).width >= 900;
    return Scaffold(
      drawer: wide ? null : Drawer(child: SafeArea(child: _sidebar())),
      appBar: _appBar(wide),
      body: wide
          ? Row(
              children: [
                SizedBox(width: _sidebarWidth, child: _sidebar()),
                const VerticalDivider(width: 1),
                Expanded(child: _mainView()),
              ],
            )
          : _mainView(),
    );
  }

  PreferredSizeWidget _appBar(bool wide) {
    return AppBar(
      automaticallyImplyLeading: !wide,
      titleSpacing: wide ? 18 : 8,
      title: Row(
        children: [
          if (wide)
            SizedBox(
              // AppBar titleSpacing is 18 px on desktop. Reserving the rest of
              // the 248 px sidebar width makes the search field start exactly
              // where the sidebar ends.
              width: _sidebarWidth - 18,
              child: Row(
                children: [
                  ClipRRect(
                    borderRadius: BorderRadius.circular(8),
                    child: Image.asset(
                      'assets/icon/notebw_logo.png',
                      width: 32,
                      height: 32,
                      fit: BoxFit.cover,
                    ),
                  ),
                  const SizedBox(width: 10),
                  const Text(
                    'NoteBW',
                    style: TextStyle(
                      fontWeight: FontWeight.w800,
                      letterSpacing: .2,
                    ),
                  ),
                ],
              ),
            ),
          Expanded(
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 650),
              child: TextField(
                controller: _searchController,
                onChanged: (value) => setState(() => _query = value),
                decoration: InputDecoration(
                  hintText: tr(context, 'search.hint'),
                  prefixIcon: const Icon(Icons.search, size: 20),
                  suffixIcon: _query.isEmpty
                      ? null
                      : IconButton(
                          tooltip: tr(context, 'search.clear'),
                          onPressed: () {
                            _searchController.clear();
                            setState(() => _query = '');
                          },
                          icon: const Icon(Icons.close),
                        ),
                  isDense: true,
                  filled: true,
                  border: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(28),
                    borderSide: BorderSide.none,
                  ),
                  contentPadding: const EdgeInsets.symmetric(
                    vertical: 12,
                    horizontal: 18,
                  ),
                ),
              ),
            ),
          ),
        ],
      ),
      actions: [
        IconButton(
          tooltip: tr(context, 'home.files'),
          onPressed: _openFiles,
          icon: const Icon(Icons.folder_open_outlined),
        ),
        IconButton(
          tooltip: tr(context, 'home.graph'),
          onPressed: () => _selectSection('graph'),
          icon: const Icon(Icons.hub_outlined),
        ),
        IconButton.filledTonal(
          tooltip: tr(context, 'home.create'),
          onPressed: _showCreateChooser,
          icon: const Icon(Icons.add),
        ),
        IconButton(
          tooltip: tr(context, 'home.settings'),
          onPressed: _openSettings,
          icon: const Icon(Icons.settings_outlined),
        ),
        const SizedBox(width: 8),
      ],
    );
  }

  Widget _sidebar() {
    final activeNotes = _active;
    final labels = <String>{};
    for (final note in activeNotes) {
      labels.addAll(note.tags);
    }
    final folders =
        activeNotes
            .map((note) => note.folder.trim())
            .where((folder) => folder.isNotEmpty)
            .toSet()
            .toList()
          ..sort();
    final selected = _section;
    return Container(
      color: Theme.of(context).colorScheme.surface,
      child: ListView(
        padding: const EdgeInsets.fromLTRB(10, 12, 10, 12),
        children: [
          if (!_isWide)
            Padding(
              padding: const EdgeInsets.fromLTRB(12, 4, 12, 14),
              child: Row(
                children: [
                  ClipRRect(
                    borderRadius: BorderRadius.circular(8),
                    child: Image.asset(
                      'assets/icon/notebw_logo.png',
                      width: 35,
                      height: 35,
                    ),
                  ),
                  const SizedBox(width: 10),
                  const Text(
                    'NoteBW',
                    style: TextStyle(fontSize: 19, fontWeight: FontWeight.w800),
                  ),
                ],
              ),
            ),
          _navTile(
            'notes',
            Icons.lightbulb_outline,
            tr(context, 'nav.notes'),
            count: _active.where((note) => note.type != 'case').length,
          ),
          _navTile(
            'cases',
            Icons.folder_special_outlined,
            tr(context, 'nav.cases'),
            count:
                uniqueCasesByTitle(_active.where((note) => note.type == 'case'))
                    .length +
                _active
                    .where(
                      (note) =>
                          _investigationTypes.contains(note.type) &&
                          note.type != 'case',
                    )
                    .length,
          ),
          _navTile(
            'archive',
            Icons.archive_outlined,
            tr(context, 'nav.archive'),
            count: _notes
                .where((note) => note.deletedAt == null && note.isArchived)
                .length,
          ),
          _navTile(
            'trash',
            Icons.delete_outline,
            tr(context, 'nav.trash'),
            count: _trash.length,
          ),
          if (labels.isNotEmpty) ...[
            const Divider(height: 24),
            for (final tag in labels.toList()..sort())
              ListTile(
                dense: true,
                visualDensity: const VisualDensity(vertical: -2),
                selected: selected == 'label' && _label == tag,
                leading: const Icon(Icons.label_outline, size: 18),
                title: Text(
                  tag,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(fontSize: 12),
                ),
                onTap: () => _selectSection('label', label: tag),
                trailing: Text(
                  '${activeNotes.where((note) => note.tags.contains(tag)).length}',
                  style: TextStyle(
                    fontSize: 10,
                    color: Theme.of(context).disabledColor,
                  ),
                ),
              ),
          ],
          if (folders.isNotEmpty) ...[
            const Divider(height: 20),
            Padding(
              padding: const EdgeInsets.fromLTRB(12, 4, 8, 7),
              child: Text(
                tr(context, 'nav.folders'),
                style: TextStyle(
                  fontSize: 10,
                  fontWeight: FontWeight.w800,
                  letterSpacing: 1,
                  color: Theme.of(context).textTheme.bodySmall?.color,
                ),
              ),
            ),
            for (final folder in folders)
              ListTile(
                dense: true,
                visualDensity: const VisualDensity(vertical: -2),
                selected: selected == 'label' && _label == folder,
                leading: const Icon(Icons.folder_outlined, size: 18),
                title: Text(
                  folder,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(fontSize: 12),
                ),
                onTap: () => _selectSection('label', label: folder),
              ),
          ],
          const SizedBox(height: 18),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 12),
            child: Text(
              tr(
                context,
                'nav.local',
              ).replaceAll('{count}', '${_notes.length}'),
              style: TextStyle(
                fontSize: 10,
                color: Theme.of(context).disabledColor,
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _navTile(String section, IconData icon, String title, {int? count}) {
    final isSelected =
        _section == section || (section == 'notes' && _section == 'all');
    return ListTile(
      dense: true,
      selected: isSelected,
      selectedTileColor: Theme.of(context).colorScheme.secondaryContainer
          .withValues(alpha: .55),
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(22)),
      leading: Icon(icon, size: 19),
      title: Text(
        title,
        style: TextStyle(
          fontSize: 12,
          fontWeight: isSelected ? FontWeight.w700 : FontWeight.normal,
        ),
      ),
      trailing: count == null || count == 0
          ? null
          : Text(
              '$count',
              style: TextStyle(
                fontSize: 10,
                color: Theme.of(context).disabledColor,
              ),
            ),
      onTap: () => _selectSection(section),
    );
  }

  Widget _mainView() {
    if (_section == 'graph') {
      return GraphScreen(
        notes: _active,
        onNoteSelected: _openNote,
        onNoteMoved: _noteChanged,
        onConnect: _connectNotes,
        onRemoveRelation: _disconnectNotes,
      );
    }
    if (_section == 'trash') return _trashView();
    if (_section == 'archive') return _archiveView();
    return _notesView();
  }

  Widget _notesView() {
    final visible = _notesForSection();
    final pinned = visible.where((note) => note.isPinned).toList();
    final others = visible.where((note) => !note.isPinned).toList();
    return LayoutBuilder(
      builder: (context, constraints) {
        final columns = (constraints.maxWidth / 252)
            .floor()
            .clamp(1, 6)
            .toInt();
        return SingleChildScrollView(
          padding: EdgeInsets.fromLTRB(
            _isWide ? 28 : 14,
            18,
            _isWide ? 28 : 14,
            36,
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              _quickEntry(),
              const SizedBox(height: 26),
              if (_label != null)
                Padding(
                  padding: const EdgeInsets.only(bottom: 16),
                  child: Row(
                    children: [
                      const Icon(Icons.label_outline, size: 18),
                      const SizedBox(width: 8),
                      Text(
                        _label!,
                        style: const TextStyle(
                          fontSize: 18,
                          fontWeight: FontWeight.w800,
                        ),
                      ),
                      const Spacer(),
                      TextButton(
                        onPressed: () => _selectSection(
                          _section == 'cases' ? 'cases' : 'notes',
                        ),
                        child: Text(tr(context, 'home.resetLabel')),
                      ),
                    ],
                  ),
                ),
              if (_section == 'cases')
                Padding(
                  padding: EdgeInsets.only(bottom: 16),
                  child: Text(
                    tr(context, 'home.casesSubtitle'),
                    style: const TextStyle(fontSize: 13),
                  ),
                ),
              if (pinned.isNotEmpty) ...[
                _sectionLabel(tr(context, 'home.pinned')),
                const SizedBox(height: 10),
                _masonry(pinned, columns),
                const SizedBox(height: 24),
              ],
              if (others.isNotEmpty) ...[
                _sectionLabel(
                  _section == 'cases'
                      ? tr(context, 'home.casesSubtitle')
                      : tr(context, 'home.more'),
                ),
                const SizedBox(height: 10),
                _masonry(others, columns),
              ],
              if (visible.isEmpty)
                _emptyState(
                  icon: _section == 'cases'
                      ? Icons.folder_special_outlined
                      : Icons.note_add_outlined,
                  title: _query.isEmpty
                      ? tr(context, 'home.empty')
                      : tr(context, 'home.noResults'),
                  description: _query.isEmpty
                      ? tr(context, 'home.emptyDescription')
                      : tr(context, 'home.noResultsDescription'),
                  action: _section == 'cases'
                      ? tr(context, 'home.newCase')
                      : tr(context, 'home.newNote'),
                  onAction: () =>
                      _create(_section == 'cases' ? 'case' : 'note'),
                ),
            ],
          ),
        );
      },
    );
  }

  Widget _quickEntry() {
    return Center(
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 620),
        child: Material(
          color: Theme.of(context).colorScheme.surfaceContainerHighest,
          elevation: 2,
          borderRadius: BorderRadius.circular(14),
          child: Padding(
            padding: const EdgeInsets.fromLTRB(16, 5, 8, 5),
            child: Row(
              children: [
                Expanded(
                  child: TextField(
                    controller: _quickController,
                    onSubmitted: (_) => _quickCreate(),
                    decoration: InputDecoration(
                      hintText: tr(context, 'home.quick'),
                      border: InputBorder.none,
                      filled: false,
                      contentPadding: EdgeInsets.symmetric(vertical: 12),
                    ),
                  ),
                ),
                IconButton(
                  tooltip: tr(context, 'home.newChecklist'),
                  onPressed: () => _quickCreate(checklist: true),
                  icon: const Icon(Icons.check_box_outlined),
                ),
                IconButton(
                  tooltip: tr(context, 'home.attach'),
                  onPressed: _quickAttach,
                  icon: const Icon(Icons.image_outlined),
                ),
                IconButton.filledTonal(
                  tooltip: tr(context, 'home.create'),
                  onPressed: () => _quickCreate(),
                  icon: const Icon(Icons.add),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _sectionLabel(String label) => Text(
    label,
    style: TextStyle(
      fontSize: 10,
      fontWeight: FontWeight.w800,
      letterSpacing: 1,
      color: Theme.of(context).textTheme.bodySmall?.color,
    ),
  );

  Widget _masonry(List<Note> notes, int columns) {
    return MasonryGridView.count(
      crossAxisCount: columns,
      mainAxisSpacing: 10,
      crossAxisSpacing: 10,
      shrinkWrap: true,
      physics: const NeverScrollableScrollPhysics(),
      itemCount: notes.length,
      itemBuilder: (context, index) => _noteCard(notes[index]),
    );
  }

  Widget _noteCard(Note note) {
    final dark = Theme.of(context).brightness == Brightness.dark;
    final background = note.colorValue == null
        ? Theme.of(context).colorScheme.surfaceContainerLow
        : Color(note.colorValue!);
    final textColor = note.colorValue != null && !dark
        ? const Color(0xFF242424)
        : Theme.of(context).colorScheme.onSurface;
    final secondary = textColor.withValues(alpha: .72);
    final images = note.attachments
        .where((item) => item.mimeType.startsWith('image/'))
        .toList();
    final files = note.attachments
        .where((item) => !item.mimeType.startsWith('image/'))
        .toList();
    return Card(
      margin: EdgeInsets.zero,
      color: background,
      clipBehavior: Clip.antiAlias,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(13),
        side: BorderSide(color: textColor.withValues(alpha: .14)),
      ),
      child: InkWell(
        onTap: () => _openNote(note),
        child: Padding(
          padding: const EdgeInsets.fromLTRB(14, 12, 10, 11),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisSize: MainAxisSize.min,
            children: [
              Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Expanded(
                    child: Text(
                      note.title.trim().isEmpty
                          ? tr(context, 'home.noTitle')
                          : localizedDefaultTitle(
                              Localizations.localeOf(context).languageCode,
                              note.type,
                              note.title,
                            ),
                      maxLines: 3,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: 14,
                        height: 1.25,
                        fontWeight: FontWeight.w700,
                        color: textColor,
                      ),
                    ),
                  ),
                  PopupMenuButton<String>(
                    tooltip: tr(context, 'card.actions'),
                    padding: EdgeInsets.zero,
                    iconSize: 18,
                    onSelected: (action) => _cardAction(note, action),
                    itemBuilder: (_) => [
                      PopupMenuItem(
                        value: 'pin',
                        child: ListTile(
                          leading: Icon(
                            note.isPinned
                                ? Icons.push_pin
                                : Icons.push_pin_outlined,
                          ),
                          title: Text(
                            note.isPinned
                                ? tr(context, 'card.unpin')
                                : tr(context, 'card.pin'),
                          ),
                        ),
                      ),
                      PopupMenuItem(
                        value: 'color',
                        child: ListTile(
                          leading: const Icon(Icons.palette_outlined),
                          title: Text(tr(context, 'card.color')),
                        ),
                      ),
                      PopupMenuItem(
                        value: 'archive',
                        child: ListTile(
                          leading: Icon(
                            note.isArchived
                                ? Icons.unarchive_outlined
                                : Icons.archive_outlined,
                          ),
                          title: Text(
                            note.isArchived
                                ? tr(context, 'card.unarchive')
                                : tr(context, 'card.archive'),
                          ),
                        ),
                      ),
                      const PopupMenuDivider(),
                      PopupMenuItem(
                        value: 'trash',
                        child: ListTile(
                          leading: const Icon(Icons.delete_outline),
                          title: Text(tr(context, 'card.trash')),
                        ),
                      ),
                    ],
                  ),
                ],
              ),
              if (note.previewMarkdown.trim().isNotEmpty) ...[
                const SizedBox(height: 7),
                _notePreview(note, secondary, background),
              ],
              if (images.isNotEmpty) ...[
                const SizedBox(height: 9),
                _cardImage(images.first),
              ],
              if (files.isNotEmpty) ...[
                const SizedBox(height: 8),
                Wrap(
                  spacing: 5,
                  runSpacing: 5,
                  children: files
                      .take(3)
                      .map(
                        (file) => Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 7,
                            vertical: 5,
                          ),
                          decoration: BoxDecoration(
                            color: textColor.withValues(alpha: .08),
                            borderRadius: BorderRadius.circular(7),
                            border: Border.all(
                              color: textColor.withValues(alpha: .12),
                            ),
                          ),
                          child: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Icon(_fileIcon(file), size: 13, color: secondary),
                              const SizedBox(width: 4),
                              ConstrainedBox(
                                constraints: const BoxConstraints(
                                  maxWidth: 130,
                                ),
                                child: Text(
                                  file.name,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: TextStyle(
                                    fontSize: 9,
                                    color: textColor,
                                  ),
                                ),
                              ),
                            ],
                          ),
                        ),
                      )
                      .toList(),
                ),
              ],
              if (note.tags.isNotEmpty || note.folder.isNotEmpty) ...[
                const SizedBox(height: 9),
                Wrap(
                  spacing: 5,
                  runSpacing: 5,
                  children: [
                    if (note.folder.isNotEmpty)
                      _smallLabel(note.folder, textColor),
                    ...note.tags
                        .take(4)
                        .map((tag) => _smallLabel('#$tag', textColor)),
                  ],
                ),
              ],
              const SizedBox(height: 9),
              _noteMetadata(note, secondary),
            ],
          ),
        ),
      ),
    );
  }

  Widget _noteMetadata(Note note, Color secondary, {bool showType = true}) {
    final smallStyle = TextStyle(fontSize: 9, height: 1.2, color: secondary);
    if (!showType) return const SizedBox.shrink();
    // Card footer intentionally contains only the record type. Modified time,
    // words and characters belong inside the note editor, not on the card.
    return Row(
      children: [
        _typeIcon(note.type),
        const SizedBox(width: 5),
        Expanded(
          child: Text(
            tr(context, 'type.${note.type}'),
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: smallStyle,
          ),
        ),
        if (note.isPinned) Icon(Icons.push_pin, size: 12, color: secondary),
      ],
    );
  }

  Widget _notePreview(Note note, Color color, Color cardBackground) {
    final accent = Theme.of(context).colorScheme.primary;
    final sheet = MarkdownStyleSheet(
      p: TextStyle(fontSize: 11.5, height: 1.42, color: color),
      h1: TextStyle(
        fontSize: 15,
        height: 1.22,
        fontWeight: FontWeight.w800,
        color: color,
      ),
      h2: TextStyle(
        fontSize: 13.5,
        height: 1.23,
        fontWeight: FontWeight.w700,
        color: color,
      ),
      h3: TextStyle(
        fontSize: 12.5,
        height: 1.25,
        fontWeight: FontWeight.w700,
        color: color,
      ),
      h4: TextStyle(
        fontSize: 12,
        height: 1.25,
        fontWeight: FontWeight.w700,
        color: color,
      ),
      h5: TextStyle(
        fontSize: 11.5,
        height: 1.25,
        fontWeight: FontWeight.w700,
        color: color,
      ),
      h6: TextStyle(
        fontSize: 11,
        height: 1.25,
        fontWeight: FontWeight.w700,
        color: color,
      ),
      h1Padding: const EdgeInsets.only(top: 5, bottom: 3),
      h2Padding: const EdgeInsets.only(top: 4, bottom: 2),
      h3Padding: const EdgeInsets.only(top: 3, bottom: 2),
      h4Padding: const EdgeInsets.only(top: 2, bottom: 1),
      h5Padding: const EdgeInsets.only(top: 2, bottom: 1),
      h6Padding: const EdgeInsets.only(top: 2, bottom: 1),
      pPadding: const EdgeInsets.only(bottom: 2),
      strong: TextStyle(fontWeight: FontWeight.w800, color: color),
      em: TextStyle(fontStyle: FontStyle.italic, color: color),
      del: TextStyle(
        decoration: TextDecoration.lineThrough,
        color: color.withValues(alpha: .76),
      ),
      a: TextStyle(color: accent, decoration: TextDecoration.underline),
      code: TextStyle(
        fontFamily: 'monospace',
        fontSize: 10.5,
        color: color,
        backgroundColor: color.withValues(alpha: .085),
      ),
      blockquote: TextStyle(
        fontSize: 11,
        height: 1.38,
        color: color.withValues(alpha: .88),
      ),
      blockquotePadding: const EdgeInsets.symmetric(horizontal: 8, vertical: 5),
      blockquoteDecoration: BoxDecoration(
        color: color.withValues(alpha: .055),
        border: Border(
          left: BorderSide(color: accent.withValues(alpha: .8), width: 2),
        ),
        borderRadius: const BorderRadius.horizontal(right: Radius.circular(6)),
      ),
      codeblockPadding: const EdgeInsets.all(7),
      codeblockDecoration: BoxDecoration(
        color: Color.alphaBlend(
          cardBackground.withValues(alpha: .10),
          color.withValues(alpha: .075),
        ),
        borderRadius: BorderRadius.circular(7),
        border: Border.all(color: color.withValues(alpha: .10)),
      ),
      tableHead: TextStyle(
        fontSize: 10.5,
        fontWeight: FontWeight.w800,
        color: color,
      ),
      tableBody: TextStyle(fontSize: 10, color: color),
      tableBorder: TableBorder.all(
        color: color.withValues(alpha: .16),
        width: .5,
      ),
      tableCellsPadding: const EdgeInsets.symmetric(horizontal: 5, vertical: 4),
      tablePadding: const EdgeInsets.only(bottom: 4),
      horizontalRuleDecoration: BoxDecoration(
        border: Border(
          top: BorderSide(color: color.withValues(alpha: .22), width: .7),
        ),
      ),
      listBullet: TextStyle(fontSize: 11.5, color: accent),
      blockSpacing: 4,
      listIndent: 13,
      listBulletPadding: const EdgeInsets.only(right: 4),
    );
    // Clip the preview to the card's content area. The Markdown source is
    // truncated on readable block/word boundaries in Note.previewMarkdown,
    // while MarkdownBody keeps headings, emphasis, links, lists and code styled.
    final markdown = localizedTemplateMarkdown(
      Localizations.localeOf(context).languageCode,
      note.type,
      note.previewMarkdown,
    );
    final preview = MarkdownBody(
      data: markdown,
      styleSheet: sheet,
      shrinkWrap: true,
      softLineBreak: true,
      selectable: false,
    );
    // Long paragraphs can wrap into dozens of visual lines even when the
    // source contains only one Markdown line. Limit the visual height as well
    // as the source excerpt so masonry cards stay balanced and readable.
    if (markdown.runes.length > 300) {
      return ClipRect(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxHeight: 184),
          child: ShaderMask(
            blendMode: BlendMode.dstIn,
            shaderCallback: (bounds) => LinearGradient(
              begin: Alignment.topCenter,
              end: Alignment.bottomCenter,
              colors: [Colors.black, Colors.black, Colors.transparent],
              stops: const [0, .82, 1],
            ).createShader(bounds),
            child: preview,
          ),
        ),
      );
    }
    return ClipRect(child: preview);
  }

  Widget _cardImage(NoteAttachment image) {
    return FutureBuilder<File>(
      future: StorageService.attachmentFile(image.storedName),
      builder: (context, snapshot) {
        if (!snapshot.hasData) {
          return Container(
            height: 120,
            decoration: BoxDecoration(
              color: Theme.of(context).colorScheme.surfaceContainerHighest,
              borderRadius: BorderRadius.circular(9),
            ),
            child: const Center(child: Icon(Icons.image_outlined)),
          );
        }
        return ClipRRect(
          borderRadius: BorderRadius.circular(9),
          child: Image.file(
            snapshot.data!,
            width: double.infinity,
            height: 150,
            fit: BoxFit.cover,
            errorBuilder: (_, __, ___) => Container(
              height: 90,
              color: Theme.of(context).colorScheme.surfaceContainerHighest,
              child: const Center(child: Icon(Icons.broken_image_outlined)),
            ),
          ),
        );
      },
    );
  }

  Widget _smallLabel(String label, Color textColor) => Container(
    padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 3),
    decoration: BoxDecoration(
      color: textColor.withValues(alpha: .08),
      borderRadius: BorderRadius.circular(6),
    ),
    child: Text(
      label,
      style: TextStyle(fontSize: 9, color: textColor.withValues(alpha: .85)),
    ),
  );

  Widget _typeIcon(String type) {
    final tuple = switch (type) {
      'case' => (Icons.folder_special_outlined, const Color(0xFF9B79E8)),
      'evidence' => (Icons.inventory_2_outlined, const Color(0xFF4F9B8B)),
      'person' => (Icons.person_outline, const Color(0xFF6D96BF)),
      'asset' => (Icons.devices_other_outlined, const Color(0xFFB88C68)),
      'event' => (Icons.timeline_outlined, const Color(0xFFB78DBD)),
      'checklist' => (Icons.checklist_outlined, const Color(0xFF4F9B8B)),
      _ => (Icons.note_alt_outlined, Theme.of(context).colorScheme.primary),
    };
    return Icon(tuple.$1, size: 13, color: tuple.$2);
  }

  IconData _fileIcon(NoteAttachment file) {
    if (file.mimeType.contains('pdf')) return Icons.picture_as_pdf_outlined;
    if (file.mimeType.contains('sheet') ||
        file.name.toLowerCase().endsWith('.xlsx'))
      return Icons.table_chart_outlined;
    if (file.mimeType.contains('presentation') ||
        file.name.toLowerCase().endsWith('.pptx'))
      return Icons.slideshow_outlined;
    if (file.mimeType.contains('word') ||
        file.name.toLowerCase().endsWith('.docx'))
      return Icons.description_outlined;
    return Icons.attach_file;
  }

  Widget _emptyState({
    required IconData icon,
    required String title,
    required String description,
    required String action,
    required VoidCallback onAction,
  }) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 55, horizontal: 20),
      child: Center(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(icon, size: 48, color: Theme.of(context).disabledColor),
            const SizedBox(height: 12),
            Text(
              title,
              style: const TextStyle(fontSize: 17, fontWeight: FontWeight.w800),
            ),
            const SizedBox(height: 7),
            Text(
              description,
              textAlign: TextAlign.center,
              style: TextStyle(
                fontSize: 12,
                color: Theme.of(context).textTheme.bodySmall?.color,
              ),
            ),
            const SizedBox(height: 15),
            FilledButton.icon(
              onPressed: onAction,
              icon: const Icon(Icons.add),
              label: Text(action),
            ),
          ],
        ),
      ),
    );
  }

  Widget _archiveView() {
    final archived =
        _notes
            .where((note) => note.deletedAt == null && note.isArchived)
            .toList()
          ..sort((a, b) => b.modified.compareTo(a.modified));
    return LayoutBuilder(
      builder: (context, constraints) {
        final columns = (constraints.maxWidth / 252)
            .floor()
            .clamp(1, 6)
            .toInt();
        return SingleChildScrollView(
          padding: const EdgeInsets.all(20),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Expanded(
                    child: Text(
                      tr(context, 'home.archiveTitle'),
                      style: const TextStyle(
                        fontSize: 21,
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                  ),
                  Text(
                    '${archived.length} ${tr(context, 'home.archiveCount')}',
                    style: TextStyle(
                      color: Theme.of(context).disabledColor,
                      fontSize: 11,
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 16),
              if (archived.isEmpty)
                _emptyState(
                  icon: Icons.archive_outlined,
                  title: tr(context, 'home.archiveEmpty'),
                  description: tr(context, 'home.archiveDescription'),
                  action: tr(context, 'home.backToNotes'),
                  onAction: () => _selectSection('notes'),
                )
              else
                MasonryGridView.count(
                  crossAxisCount: columns,
                  mainAxisSpacing: 10,
                  crossAxisSpacing: 10,
                  shrinkWrap: true,
                  physics: const NeverScrollableScrollPhysics(),
                  itemCount: archived.length,
                  itemBuilder: (context, index) {
                    final note = archived[index];
                    return _archiveCard(note);
                  },
                ),
            ],
          ),
        );
      },
    );
  }

  Widget _archiveCard(Note note) {
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Expanded(
                  child: Text(
                    localizedDefaultTitle(
                      Localizations.localeOf(context).languageCode,
                      note.type,
                      note.title,
                    ),
                    style: const TextStyle(fontWeight: FontWeight.w700),
                  ),
                ),
                PopupMenuButton<String>(
                  onSelected: (value) => _cardAction(note, value),
                  itemBuilder: (_) => [
                    PopupMenuItem(
                      value: 'archive',
                      child: Text(tr(context, 'card.unarchive')),
                    ),
                    PopupMenuItem(
                      value: 'trash',
                      child: Text(tr(context, 'home.moveToTrash')),
                    ),
                  ],
                ),
              ],
            ),
            if (note.previewMarkdown.isNotEmpty) ...[
              const SizedBox(height: 7),
              _notePreview(
                note,
                Theme.of(context).colorScheme.onSurfaceVariant,
                Theme.of(context).colorScheme.surfaceContainerLow,
              ),
            ],
            const SizedBox(height: 9),
            _noteMetadata(
              note,
              Theme.of(context).textTheme.bodySmall?.color ??
                  Theme.of(context).disabledColor,
            ),
          ],
        ),
      ),
    );
  }

  Widget _trashView() {
    final trash = _trash;
    return LayoutBuilder(
      builder: (context, constraints) {
        final columns = (constraints.maxWidth / 252)
            .floor()
            .clamp(1, 6)
            .toInt();
        return SingleChildScrollView(
          padding: const EdgeInsets.all(20),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Expanded(
                    child: Text(
                      tr(context, 'home.trashTitle'),
                      style: const TextStyle(
                        fontSize: 21,
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                  ),
                  Text(
                    '${trash.length} ${tr(context, 'home.trashCount')}',
                    style: TextStyle(
                      color: Theme.of(context).disabledColor,
                      fontSize: 11,
                    ),
                  ),
                  const SizedBox(width: 8),
                  OutlinedButton.icon(
                    onPressed: trash.isEmpty ? null : _emptyTrash,
                    icon: const Icon(Icons.delete_forever_outlined, size: 17),
                    label: Text(tr(context, 'home.emptyTrash')),
                  ),
                ],
              ),
              const SizedBox(height: 8),
              Text(
                tr(context, 'home.trashDescription'),
                style: TextStyle(
                  fontSize: 11,
                  color: Theme.of(context).textTheme.bodySmall?.color,
                ),
              ),
              const SizedBox(height: 16),
              if (trash.isEmpty)
                _emptyState(
                  icon: Icons.delete_outline,
                  title: tr(context, 'home.trashEmpty'),
                  description: tr(context, 'home.trashDescription'),
                  action: tr(context, 'home.returnToNotes'),
                  onAction: () => _selectSection('notes'),
                )
              else
                MasonryGridView.count(
                  crossAxisCount: columns,
                  mainAxisSpacing: 10,
                  crossAxisSpacing: 10,
                  shrinkWrap: true,
                  physics: const NeverScrollableScrollPhysics(),
                  itemCount: trash.length,
                  itemBuilder: (context, index) => _trashCard(trash[index]),
                ),
            ],
          ),
        );
      },
    );
  }

  Widget _trashCard(Note note) {
    return Card(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(13, 11, 9, 10),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Expanded(
                  child: Text(
                    localizedDefaultTitle(
                      Localizations.localeOf(context).languageCode,
                      note.type,
                      note.title,
                    ),
                    style: const TextStyle(
                      fontWeight: FontWeight.w700,
                      fontSize: 14,
                    ),
                  ),
                ),
                PopupMenuButton<String>(
                  tooltip: tr(context, 'home.actions'),
                  onSelected: (value) => _cardAction(note, value),
                  itemBuilder: (_) => [
                    PopupMenuItem(
                      value: 'restore',
                      child: ListTile(
                        leading: Icon(Icons.restore),
                        title: Text(tr(context, 'home.restore')),
                      ),
                    ),
                    PopupMenuItem(
                      value: 'delete',
                      child: ListTile(
                        leading: Icon(Icons.delete_forever),
                        title: Text(tr(context, 'home.deleteForever')),
                      ),
                    ),
                  ],
                ),
              ],
            ),
            if (note.previewMarkdown.isNotEmpty) ...[
              const SizedBox(height: 7),
              _notePreview(
                note,
                Theme.of(context).colorScheme.onSurfaceVariant,
                Theme.of(context).colorScheme.surfaceContainerLow,
              ),
            ],
            const SizedBox(height: 9),
            _noteMetadata(
              note,
              Theme.of(context).textTheme.bodySmall?.color ??
                  Theme.of(context).disabledColor,
            ),
            const SizedBox(height: 8),
            Text(
              '${tr(context, 'home.deletedAt')} ${modifiedAtLabel(context, note.deletedAt!)}',
              style: TextStyle(
                fontSize: 10,
                color: Theme.of(context).disabledColor,
              ),
            ),
            const SizedBox(height: 8),
            Row(
              children: [
                Expanded(
                  child: OutlinedButton.icon(
                    onPressed: () => _restoreNote(note),
                    icon: const Icon(Icons.restore, size: 16),
                    label: Text(tr(context, 'home.restore')),
                  ),
                ),
                const SizedBox(width: 7),
                IconButton(
                  tooltip: tr(context, 'home.deleteForever'),
                  color: Theme.of(context).colorScheme.error,
                  onPressed: () => _permanentlyDelete(note),
                  icon: const Icon(Icons.delete_forever_outlined),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

class _CreateChoice extends StatelessWidget {
  final String value;
  final IconData icon;
  final String label;

  const _CreateChoice({
    required this.value,
    required this.icon,
    required this.label,
  });

  @override
  Widget build(BuildContext context) {
    return OutlinedButton.icon(
      onPressed: () => Navigator.of(context).pop(value),
      icon: Icon(icon, size: 18),
      label: Text(label, maxLines: 1, overflow: TextOverflow.ellipsis),
      style: OutlinedButton.styleFrom(alignment: Alignment.centerLeft),
    );
  }
}
