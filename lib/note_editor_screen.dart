import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:characters/characters.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_quill/flutter_quill.dart';
import 'package:markdown_quill/markdown_quill.dart';

import 'app_localizations.dart';
import 'attachment_service.dart';
import 'case_choice_helper.dart';
import 'file_service.dart';
import 'note.dart';
import 'note_document.dart';
import 'office_document_screen.dart';
import 'storage.dart';
import 'workspace_service.dart';

enum _NoteFormatAction {
  bold,
  italic,
  underline,
  strike,
  inlineCode,
  quote,
  codeBlock,
  numberedList,
  bulletList,
  checklist,
  heading1,
  heading2,
  paragraph,
}

class NoteEditorScreen extends StatefulWidget {
  final Note note;
  final List<Note> allNotes;
  final bool embedded;
  final ValueChanged<Note> onChanged;
  final Future<void> Function(Note) onDeleted;
  final ValueChanged<Note>? onNoteSelected;
  final Future<void> Function(Note source, Note target)? onConnect;

  const NoteEditorScreen({
    super.key,
    required this.note,
    required this.allNotes,
    this.embedded = false,
    required this.onChanged,
    required this.onDeleted,
    this.onNoteSelected,
    this.onConnect,
  });

  @override
  State<NoteEditorScreen> createState() => _NoteEditorScreenState();
}

class _NoteEditorScreenState extends State<NoteEditorScreen> {
  late final TextEditingController _title;
  late final TextEditingController _folder;
  late final QuillController _quill;
  late final StreamSubscription<dynamic> _documentChanges;
  final FocusNode _editorFocus = FocusNode();
  Timer? _saveTimer;
  Future<void> _saveQueue = Future<void>.value();
  bool _dirty = false;
  bool _applyingTemplateLocalization = false;
  String? _lastTemplateLocale;
  final ValueNotifier<int> _statsTick = ValueNotifier<int>(0);
  bool _showToc = false;
  int _revision = 0;

  @override
  void initState() {
    super.initState();
    _title = TextEditingController(text: widget.note.title)
      ..addListener(_scheduleSave);
    _folder = TextEditingController(text: widget.note.folder)
      ..addListener(_scheduleSave);
    late final QuillController controller;
    controller = QuillController(
      document: _documentFor(widget.note),
      selection: const TextSelection.collapsed(offset: 0),
      // Do not carry bold/italic/etc. from the previous line to the next one.
      keepStyleOnNewLine: false,
      // This callback also receives text entered by soft keyboards. It lets
      // `1) ` start a real ordered list on Android/iOS, not only desktop.
      onReplaceText: (index, length, data) =>
          _handleAutoNumberOnReplace(index, length, data, controller),
    )..forceToggledStyle(const Style());
    _quill = controller;
    _documentChanges = _quill.changes.listen((_) {
      if (!_applyingTemplateLocalization) _scheduleSave();
    });
  }

  Document _documentFor(Note note) => documentForNote(note);

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final languageCode = Localizations.localeOf(context).languageCode;
    if (_lastTemplateLocale == languageCode) return;
    _lastTemplateLocale = languageCode;
    final currentTitle = _title.text;
    final translatedTitle = localizedDefaultTitle(
      languageCode,
      widget.note.type,
      currentTitle,
    );
    final titleChanged = translatedTitle != currentTitle;
    if (titleChanged) {
      _title.removeListener(_scheduleSave);
      _title.text = translatedTitle;
      _title.addListener(_scheduleSave);
    }
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted ||
          Localizations.localeOf(context).languageCode != languageCode) {
        return;
      }
      final templateChanged = _applyTemplateLocalization(languageCode);
      // Save only when a known built-in title/label changed. User-authored
      // paragraphs are never modified by this locale update.
      if (titleChanged || templateChanged) _scheduleSave();
    });
  }

  /// Rewrites only exact built-in template labels in the live Quill document.
  /// Ordinary user paragraphs and headings are not translated or overwritten.
  bool _applyTemplateLocalization(String languageCode) {
    final translations = templateLineTranslations(
      widget.note.type,
      languageCode,
    );
    if (translations.isEmpty) return false;

    final plainText = _quill.document.toPlainText();
    final replacements = <({int start, int length, String value})>[];
    var offset = 0;
    for (final line in plainText.split('\n')) {
      final leading = line.length - line.trimLeft().length;
      final content = line.trim();
      final translated = translations[content];
      if (translated != null && translated != content) {
        replacements.add((
          start: offset + leading,
          length: content.length,
          value: translated,
        ));
      }
      offset += line.length + 1;
    }
    if (replacements.isEmpty) return false;

    final oldSelection = _quill.selection;
    int remapOffset(int value) {
      var mapped = value;
      for (final replacement in replacements) {
        if (value >= replacement.start + replacement.length) {
          mapped += replacement.value.length - replacement.length;
        } else if (value > replacement.start) {
          return replacement.start + replacement.value.length;
        }
      }
      return mapped.clamp(0, _quill.document.length - 1).toInt();
    }

    _applyingTemplateLocalization = true;
    try {
      // Descending offsets keep all remaining source positions stable.
      for (final replacement in replacements.reversed) {
        _quill.replaceText(
          replacement.start,
          replacement.length,
          replacement.value,
          TextSelection.collapsed(
            offset: replacement.start + replacement.value.length,
          ),
        );
      }
      _quill.updateSelection(
        TextSelection(
          baseOffset: remapOffset(oldSelection.baseOffset),
          extentOffset: remapOffset(oldSelection.extentOffset),
        ),
        ChangeSource.local,
      );
    } finally {
      _applyingTemplateLocalization = false;
    }
    return true;
  }

  @override
  void dispose() {
    _saveTimer?.cancel();
    if (_dirty) {
      unawaited(
        _persist().catchError((Object error) {
          debugPrint('NoteBW: final autosave failed: $error');
        }),
      );
    }
    _documentChanges.cancel();
    _quill.dispose();
    _title.dispose();
    _folder.dispose();
    _editorFocus.dispose();
    _statsTick.dispose();
    super.dispose();
  }

  void _scheduleSave() {
    widget.note.modified = DateTime.now();
    _revision++;
    _statsTick.value++;
    _dirty = true;
    _saveTimer?.cancel();
    _saveTimer = Timer(
      const Duration(milliseconds: 500),
      _persistAutomatically,
    );
  }

  Future<void> _persist() {
    _saveTimer?.cancel();
    final revision = _revision;
    final delta = _quill.document.toDelta();
    final markdown = DeltaToMarkdown().convert(delta);
    final deltaJson = jsonEncode(delta.toJson());

    widget.note
      ..title = _title.text.trim().isEmpty
          ? tr(context, 'editor.noTitle')
          : _title.text.trim()
      ..folder = _folder.text.trim()
      ..content = markdown
      ..richTextDelta = deltaJson
      ..modified = DateTime.now()
      ..updateTags();
    _statsTick.value++;

    final operation = _saveQueue.catchError((Object _) {}).then((_) async {
      await StorageService.saveNote(widget.note);
      if (revision == _revision) _dirty = false;
      if (mounted) widget.onChanged(widget.note);
    });
    _saveQueue = operation;
    return operation;
  }

  // Autosave is silent on success. Only failures are shown to the user.
  void _persistAutomatically() {
    unawaited(
      _persist().catchError((Object error) {
        if (mounted)
          _message(
            tr(context, 'editor.autosaveError').replaceAll('{error}', '$error'),
            error: true,
          );
        debugPrint('NoteBW: autosave failed: $error');
      }),
    );
  }

  Future<void> _saveNow() async {
    try {
      await _persist();
    } catch (error) {
      if (mounted)
        _message(
          tr(context, 'editor.saveError').replaceAll('{error}', '$error'),
          error: true,
        );
    }
  }

  void _message(String text, {bool error = false}) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(text),
        backgroundColor: error ? Theme.of(context).colorScheme.error : null,
      ),
    );
  }

  Future<void> _deleteCurrent() async {
    await _persist();
    await widget.onDeleted(widget.note);
  }

  Future<void> _attach() async {
    try {
      final added = await AttachmentService.pickAndStore();
      if (added.isEmpty) return;
      widget.note.attachments.addAll(added);
      await _saveNow();
      if (mounted) setState(() {});
    } catch (error) {
      _message(
        tr(
          context,
          'editor.attachmentAddError',
        ).replaceAll('{error}', '$error'),
        error: true,
      );
    }
  }

  Future<void> _removeAttachment(NoteAttachment item) async {
    final index = widget.note.attachments.indexWhere(
      (value) => value.id == item.id,
    );
    if (index < 0) return;
    widget.note.attachments.removeAt(index);
    try {
      await _persist();
      await AttachmentService.delete(item);
      if (mounted) setState(() {});
    } catch (error) {
      widget.note.attachments.insert(index, item);
      if (mounted) setState(() {});
      _message(
        tr(
          context,
          'editor.attachmentRemoveError',
        ).replaceAll('{error}', '$error'),
        error: true,
      );
    }
  }

  Future<void> _insertWikiLink() async {
    final candidates =
        widget.allNotes
            .where(
              (note) => note.id != widget.note.id && note.deletedAt == null,
            )
            .toList()
          ..sort(
            (a, b) => a.title.toLowerCase().compareTo(b.title.toLowerCase()),
          );
    final selected = await showModalBottomSheet<Note>(
      context: context,
      showDragHandle: true,
      isScrollControlled: true,
      builder: (context) => SafeArea(
        child: SizedBox(
          height: MediaQuery.sizeOf(context).height * .65,
          child: Column(
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(18, 8, 18, 12),
                child: Align(
                  alignment: Alignment.centerLeft,
                  child: Text(
                    tr(context, 'graph.linkRecord'),
                    style: const TextStyle(
                      fontSize: 18,
                      fontWeight: FontWeight.w800,
                    ),
                  ),
                ),
              ),
              Expanded(
                child: candidates.isEmpty
                    ? Center(child: Text(tr(context, 'graph.noOtherRecords')))
                    : ListView.builder(
                        itemCount: candidates.length,
                        itemBuilder: (context, index) {
                          final note = candidates[index];
                          return ListTile(
                            leading: const Icon(Icons.link),
                            title: Text(
                              note.title,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                            ),
                            subtitle: Text(tr(context, 'type.${note.type}')),
                            onTap: () => Navigator.pop(context, note),
                          );
                        },
                      ),
              ),
            ],
          ),
        ),
      ),
    );
    if (selected == null) return;
    final selection = _quill.selection;
    final start = selection.isValid
        ? selection.start.clamp(0, _quill.document.length - 1).toInt()
        : _quill.document.length - 1;
    final length = selection.isValid ? selection.end - selection.start : 0;
    final insertion = '[[${selected.title}]]';
    _quill.replaceText(
      start,
      length,
      insertion,
      TextSelection.collapsed(offset: start + insertion.length),
    );
    _editorFocus.requestFocus();
  }

  Future<void> _createGraphRelation() async {
    final callback = widget.onConnect;
    if (callback == null) {
      _message(tr(context, 'graph.unavailable'), error: true);
      return;
    }
    final candidates =
        widget.allNotes
            .where(
              (note) => note.id != widget.note.id && note.deletedAt == null,
            )
            .toList()
          ..sort(
            (a, b) => a.title.toLowerCase().compareTo(b.title.toLowerCase()),
          );
    final selected = await showModalBottomSheet<Note>(
      context: context,
      showDragHandle: true,
      isScrollControlled: true,
      builder: (sheetContext) => SafeArea(
        child: SizedBox(
          height: MediaQuery.sizeOf(sheetContext).height * .65,
          child: Column(
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(18, 8, 18, 12),
                child: Align(
                  alignment: Alignment.centerLeft,
                  child: Text(
                    tr(sheetContext, 'graph.connectTo'),
                    style: const TextStyle(
                      fontSize: 18,
                      fontWeight: FontWeight.w800,
                    ),
                  ),
                ),
              ),
              Expanded(
                child: candidates.isEmpty
                    ? Center(
                        child: Text(tr(sheetContext, 'graph.createAnother')),
                      )
                    : ListView.builder(
                        itemCount: candidates.length,
                        itemBuilder: (context, index) {
                          final candidate = candidates[index];
                          final alreadyLinked = widget.note.relations.any(
                            (r) => r.targetId == candidate.id,
                          );
                          return ListTile(
                            leading: Icon(
                              alreadyLinked ? Icons.link : Icons.add_link,
                            ),
                            title: Text(
                              candidate.title,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                            ),
                            subtitle: Text(
                              '${tr(context, 'type.${candidate.type}')}${alreadyLinked ? ' · ${tr(context, 'graph.alreadyLinked')}' : ''}',
                            ),
                            enabled: !alreadyLinked,
                            onTap: alreadyLinked
                                ? null
                                : () => Navigator.pop(sheetContext, candidate),
                          );
                        },
                      ),
              ),
            ],
          ),
        ),
      ),
    );
    if (selected == null) return;
    await callback(widget.note, selected);
    if (mounted) {
      _message(tr(context, 'editor.linkCreated'), error: false);
    }
  }

  Future<void> _setCase(String? caseId) async {
    widget.note.caseId = caseId;
    widget.note.modified = DateTime.now();
    await _persist();
    if (mounted) setState(() {});
  }

  Future<void> _export(String format) async {
    try {
      await _persist();
      switch (format) {
        case 'docx':
          await FileService.exportWord(widget.note);
          break;
        case 'pptx':
          await FileService.exportPowerPoint(widget.note);
          break;
        case 'xlsx':
          await FileService.exportExcel([
            widget.note,
          ], languageCode: Localizations.localeOf(context).languageCode);
          break;
        case 'md':
          await FileService.exportMarkdown(widget.note);
          break;
        case 'txt':
          await FileService.exportTxt(widget.note);
          break;
      }
    } catch (error) {
      _message(
        tr(context, 'editor.exportError').replaceAll('{error}', '$error'),
        error: true,
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final actions = <Widget>[
      IconButton(
        tooltip: tr(context, 'editor.attachTooltip'),
        onPressed: _attach,
        icon: const Icon(Icons.attach_file),
      ),
      IconButton(
        tooltip: tr(context, 'editor.wikiTooltip'),
        onPressed: _insertWikiLink,
        icon: const Icon(Icons.account_tree_outlined),
      ),
      IconButton(
        tooltip: tr(context, 'editor.linkTooltip'),
        onPressed: _createGraphRelation,
        icon: const Icon(Icons.add_link),
      ),
      IconButton(
        tooltip: tr(context, 'editor.tocTooltip'),
        onPressed: () => setState(() => _showToc = !_showToc),
        icon: Icon(
          Icons.format_list_bulleted,
          color: _showToc ? Theme.of(context).colorScheme.primary : null,
        ),
      ),
      PopupMenuButton<String>(
        tooltip: tr(context, 'editor.exportTooltip'),
        onSelected: _export,
        itemBuilder: (menuContext) => [
          PopupMenuItem(
            value: 'docx',
            child: Text(tr(menuContext, 'editor.export.docx')),
          ),
          PopupMenuItem(
            value: 'pptx',
            child: Text(tr(menuContext, 'editor.export.pptx')),
          ),
          PopupMenuItem(
            value: 'xlsx',
            child: Text(tr(menuContext, 'editor.export.xlsx')),
          ),
          PopupMenuItem(
            value: 'md',
            child: Text(tr(menuContext, 'editor.export.md')),
          ),
          PopupMenuItem(
            value: 'txt',
            child: Text(tr(menuContext, 'editor.export.txt')),
          ),
        ],
      ),
      IconButton(
        tooltip: tr(context, 'editor.trashTooltip'),
        onPressed: _deleteCurrent,
        icon: const Icon(Icons.delete_outline),
      ),
    ];

    final body = Column(
      children: [
        Padding(
          padding: EdgeInsets.fromLTRB(
            widget.embedded ? 22 : 16,
            16,
            widget.embedded ? 22 : 16,
            8,
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Expanded(
                    child: TextField(
                      controller: _title,
                      maxLines: 2,
                      minLines: 1,
                      style: TextStyle(
                        fontSize: widget.embedded ? 23 : 21,
                        fontWeight: FontWeight.w800,
                        letterSpacing: -.35,
                      ),
                      decoration: InputDecoration(
                        hintText: tr(context, 'editor.titleHint'),
                        border: InputBorder.none,
                        filled: false,
                        contentPadding: EdgeInsets.zero,
                      ),
                    ),
                  ),
                  if (widget.embedded) ...actions,
                ],
              ),
              _editorStatsBar(),
              const SizedBox(height: 7),
              _metadataBar(),
            ],
          ),
        ),
        Padding(
          padding: EdgeInsets.symmetric(horizontal: widget.embedded ? 18 : 12),
          child: _toolbar(),
        ),
        if (_showToc) _tableOfContents(),
        const SizedBox(height: 7),
        Expanded(child: _editorBody()),
        _relatedPanel(),
        _attachmentPanel(),
      ],
    );

    if (widget.embedded) return body;
    return Scaffold(
      appBar: AppBar(
        title: Text(
          tr(context, 'type.${widget.note.type}'),
          style: const TextStyle(fontSize: 13),
        ),
        actions: actions,
      ),
      body: SafeArea(child: body),
    );
  }

  Widget _editorStatsBar() => AnimatedBuilder(
    animation: _statsTick,
    builder: (context, _) {
      final text = _quill.document.toPlainText().replaceFirst(
        RegExp(r'\n$'),
        '',
      );
      final trimmed = text.trim();
      final words = trimmed.isEmpty
          ? 0
          : trimmed
                .split(RegExp(r'\s+'))
                .where((word) => word.isNotEmpty)
                .length;
      final characters = text.characters.length;
      final date = modifiedAtLabel(context, widget.note.modified);
      final style = TextStyle(
        fontSize: 10.5,
        height: 1.2,
        color: Theme.of(context).colorScheme.onSurfaceVariant
            .withValues(alpha: .9),
      );
      return Container(
        margin: const EdgeInsets.only(top: 3, bottom: 6),
        padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 6),
        decoration: BoxDecoration(
          color: Theme.of(context).colorScheme.surfaceContainerHighest
              .withValues(alpha: .42),
          borderRadius: BorderRadius.circular(8),
        ),
        child: Wrap(
          spacing: 12,
          runSpacing: 4,
          crossAxisAlignment: WrapCrossAlignment.center,
          children: [
            Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(
                  Icons.schedule_outlined,
                  size: 13,
                  color: Theme.of(context).colorScheme.primary,
                ),
                const SizedBox(width: 5),
                Text('${tr(context, 'editor.modified')}: $date', style: style),
              ],
            ),
            Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(
                  Icons.text_fields,
                  size: 13,
                  color: Theme.of(context).colorScheme.primary,
                ),
                const SizedBox(width: 5),
                Text(
                  '$words ${wordCountLabel(context, words)} · $characters ${characterCountLabel(context, characters)}',
                  style: style,
                ),
              ],
            ),
          ],
        ),
      );
    },
  );

  Widget _historyButton({required bool undo}) => AnimatedBuilder(
    animation: _quill,
    builder: (context, _) {
      final available = undo ? _quill.hasUndo : _quill.hasRedo;
      return IconButton(
        tooltip: tr(context, undo ? 'editor.undo' : 'editor.redo'),
        visualDensity: VisualDensity.compact,
        onPressed: available
            ? () {
                if (undo) {
                  _quill.undo();
                } else {
                  _quill.redo();
                }
                _editorFocus.requestFocus();
              }
            : null,
        icon: Icon(undo ? Icons.undo_rounded : Icons.redo_rounded, size: 19),
      );
    },
  );

  Widget _metadataBar() {
    final isCase = widget.note.type == 'case';
    final parentCases = uniqueCasesByTitle(
      widget.allNotes.where(
        (note) =>
            note.type == 'case' &&
            note.id != widget.note.id &&
            note.deletedAt == null,
      ),
      preferredId: widget.note.caseId,
    );
    return Wrap(
      spacing: 7,
      runSpacing: 7,
      crossAxisAlignment: WrapCrossAlignment.center,
      children: [
        _badge(tr(context, 'type.${widget.note.type}')),
        ActionChip(
          visualDensity: VisualDensity.compact,
          avatar: const Icon(Icons.add_link, size: 15),
          label: Text(tr(context, 'editor.linkButton')),
          tooltip: tr(context, 'editor.linkTooltip'),
          onPressed: _createGraphRelation,
        ),
        SizedBox(
          width: 155,
          child: TextField(
            controller: _folder,
            style: const TextStyle(fontSize: 11),
            decoration: InputDecoration(
              prefixIcon: const Icon(Icons.folder_outlined, size: 15),
              hintText: tr(context, 'editor.folderHint'),
              isDense: true,
              contentPadding: EdgeInsets.symmetric(horizontal: 8, vertical: 8),
            ),
          ),
        ),
        if (!isCase && parentCases.isNotEmpty)
          SizedBox(
            width: 250,
            child: DropdownButton<String?>(
              isExpanded: true,
              value: parentCases.any((note) => note.id == widget.note.caseId)
                  ? widget.note.caseId
                  : null,
              hint: Text(
                tr(context, 'editor.linkToCase'),
                style: const TextStyle(fontSize: 11),
                overflow: TextOverflow.ellipsis,
              ),
              underline: const SizedBox.shrink(),
              items: [
                DropdownMenuItem<String?>(
                  value: null,
                  child: Text(tr(context, 'editor.noCase')),
                ),
                ...parentCases.map((note) {
                  final displayTitle = note.title.trim().isEmpty
                      ? tr(context, 'editor.noTitle')
                      : localizedDefaultTitle(
                          Localizations.localeOf(context).languageCode,
                          note.type,
                          note.title,
                        );
                  final subtitle =
                      '${tr(context, 'case.created')} ${formatCaseCreatedDate(note.created, languageCode: Localizations.localeOf(context).languageCode)}';

                  return DropdownMenuItem<String?>(
                    value: note.id,
                    child: SizedBox(
                      width: 225,
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            displayTitle,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(fontSize: 12),
                          ),
                          const SizedBox(height: 2),
                          Text(
                            subtitle,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              fontSize: 10,
                              color: Theme.of(context)
                                  .colorScheme
                                  .onSurfaceVariant,
                            ),
                          ),
                        ],
                      ),
                    ),
                  );
                }),
              ],
              onChanged: _setCase,
            ),
          ),
        if (isCase) ...[
          DropdownButton<String>(
            value:
                const [
                  'open',
                  'in_progress',
                  'closed',
                  'archived',
                ].contains(widget.note.status)
                ? widget.note.status
                : 'open',
            underline: const SizedBox.shrink(),
            items: [
              DropdownMenuItem(
                value: 'open',
                child: Text(tr(context, 'editor.status.open')),
              ),
              DropdownMenuItem(
                value: 'in_progress',
                child: Text(tr(context, 'editor.status.inProgress')),
              ),
              DropdownMenuItem(
                value: 'closed',
                child: Text(tr(context, 'editor.status.closed')),
              ),
              DropdownMenuItem(
                value: 'archived',
                child: Text(tr(context, 'editor.status.archived')),
              ),
            ],
            onChanged: (value) {
              if (value == null) return;
              widget.note.status = value;
              _scheduleSave();
            },
          ),
          DropdownButton<String>(
            value:
                const [
                  'info',
                  'low',
                  'medium',
                  'high',
                  'critical',
                ].contains(widget.note.severity)
                ? widget.note.severity
                : 'info',
            underline: const SizedBox.shrink(),
            items: [
              DropdownMenuItem(
                value: 'info',
                child: Text(tr(context, 'editor.priority.info')),
              ),
              DropdownMenuItem(
                value: 'low',
                child: Text(tr(context, 'editor.priority.low')),
              ),
              DropdownMenuItem(
                value: 'medium',
                child: Text(tr(context, 'editor.priority.medium')),
              ),
              DropdownMenuItem(
                value: 'high',
                child: Text(tr(context, 'editor.priority.high')),
              ),
              DropdownMenuItem(
                value: 'critical',
                child: Text(tr(context, 'editor.priority.critical')),
              ),
            ],
            onChanged: (value) {
              if (value == null) return;
              widget.note.severity = value;
              _scheduleSave();
            },
          ),
        ],
      ],
    );
  }

  Widget _badge(String label) => Container(
    padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 5),
    decoration: BoxDecoration(
      color: Theme.of(context).colorScheme.secondaryContainer,
      borderRadius: BorderRadius.circular(7),
    ),
    child: Text(
      label,
      style: const TextStyle(fontSize: 10, fontWeight: FontWeight.w700),
    ),
  );

  void _clearSelectedFormatting() {
    final removable = <Attribute>[
      Attribute.bold,
      Attribute.italic,
      Attribute.underline,
      Attribute.strikeThrough,
      Attribute.inlineCode,
      Attribute.color,
      Attribute.background,
      Attribute.link,
      Attribute.blockQuote,
      Attribute.codeBlock,
      Attribute.ol,
      Attribute.ul,
      Attribute.unchecked,
      Attribute.indentL1,
      Attribute.indentL2,
      Attribute.indentL3,
      Attribute.font,
      Attribute.size,
      Attribute.lineHeight,
      Attribute.align,
      HeaderAttribute(level: 1),
    ];
    for (final attribute in removable) {
      _quill.formatSelection(Attribute.clone(attribute, null));
    }
    _quill.formatSelection(HeaderAttribute(level: null));
    _quill.forceToggledStyle(const Style());
    _editorFocus.requestFocus();
  }

  void _applyFormat(_NoteFormatAction action) {
    if (action == _NoteFormatAction.paragraph) {
      _clearSelectedFormatting();
      return;
    }
    final attribute = switch (action) {
      _NoteFormatAction.bold => Attribute.bold,
      _NoteFormatAction.italic => Attribute.italic,
      _NoteFormatAction.underline => Attribute.underline,
      _NoteFormatAction.strike => Attribute.strikeThrough,
      _NoteFormatAction.inlineCode => Attribute.inlineCode,
      _NoteFormatAction.quote => Attribute.blockQuote,
      _NoteFormatAction.codeBlock => Attribute.codeBlock,
      _NoteFormatAction.numberedList => Attribute.ol,
      _NoteFormatAction.bulletList => Attribute.ul,
      _NoteFormatAction.checklist => Attribute.unchecked,
      _NoteFormatAction.heading1 => HeaderAttribute(level: 1),
      _NoteFormatAction.heading2 => HeaderAttribute(level: 2),
      _NoteFormatAction.paragraph => HeaderAttribute(level: null),
    };
    _quill.formatSelection(attribute);
    _editorFocus.requestFocus();
  }

  Widget _formatMenu() => PopupMenuButton<_NoteFormatAction>(
    tooltip: tr(context, 'editor.format'),
    icon: const Icon(Icons.text_format),
    onSelected: _applyFormat,
    itemBuilder: (_) => [
      PopupMenuItem(
        value: _NoteFormatAction.bold,
        child: ListTile(
          dense: true,
          leading: Icon(Icons.format_bold),
          title: Text(tr(context, 'format.bold')),
        ),
      ),
      PopupMenuItem(
        value: _NoteFormatAction.italic,
        child: ListTile(
          dense: true,
          leading: Icon(Icons.format_italic),
          title: Text(tr(context, 'format.italic')),
        ),
      ),
      PopupMenuItem(
        value: _NoteFormatAction.underline,
        child: ListTile(
          dense: true,
          leading: Icon(Icons.format_underlined),
          title: Text(tr(context, 'format.underline')),
        ),
      ),
      PopupMenuItem(
        value: _NoteFormatAction.strike,
        child: ListTile(
          dense: true,
          leading: Icon(Icons.strikethrough_s),
          title: Text(tr(context, 'format.strike')),
        ),
      ),
      PopupMenuItem(
        value: _NoteFormatAction.inlineCode,
        child: ListTile(
          dense: true,
          leading: Icon(Icons.code),
          title: Text(tr(context, 'format.inlineCode')),
        ),
      ),
      PopupMenuDivider(),
      PopupMenuItem(
        value: _NoteFormatAction.heading1,
        child: ListTile(
          dense: true,
          leading: Icon(Icons.looks_one_outlined),
          title: Text(tr(context, 'format.heading1')),
        ),
      ),
      PopupMenuItem(
        value: _NoteFormatAction.heading2,
        child: ListTile(
          dense: true,
          leading: Icon(Icons.looks_two_outlined),
          title: Text(tr(context, 'format.heading2')),
        ),
      ),
      PopupMenuItem(
        value: _NoteFormatAction.paragraph,
        child: ListTile(
          dense: true,
          leading: Icon(Icons.notes),
          title: Text(tr(context, 'format.paragraph')),
        ),
      ),
      PopupMenuDivider(),
      PopupMenuItem(
        value: _NoteFormatAction.quote,
        child: ListTile(
          dense: true,
          leading: Icon(Icons.format_quote),
          title: Text(tr(context, 'format.quote')),
        ),
      ),
      PopupMenuItem(
        value: _NoteFormatAction.codeBlock,
        child: ListTile(
          dense: true,
          leading: Icon(Icons.code),
          title: Text(tr(context, 'format.codeBlock')),
        ),
      ),
      PopupMenuItem(
        value: _NoteFormatAction.numberedList,
        child: ListTile(
          dense: true,
          leading: Icon(Icons.format_list_numbered),
          title: Text(tr(context, 'format.numbered')),
        ),
      ),
      PopupMenuItem(
        value: _NoteFormatAction.bulletList,
        child: ListTile(
          dense: true,
          leading: Icon(Icons.format_list_bulleted),
          title: Text(tr(context, 'format.bulleted')),
        ),
      ),
      PopupMenuItem(
        value: _NoteFormatAction.checklist,
        child: ListTile(
          dense: true,
          leading: Icon(Icons.check_box_outlined),
          title: Text(tr(context, 'format.checklist')),
        ),
      ),
    ],
  );

  Widget _toolbar() => Material(
    color: Theme.of(context).colorScheme.surfaceContainerHighest,
    borderRadius: BorderRadius.circular(10),
    child: Row(
      children: [
        _historyButton(undo: true),
        _historyButton(undo: false),
        const VerticalDivider(width: 1, indent: 7, endIndent: 7),
        _formatMenu(),
        const VerticalDivider(width: 1, indent: 7, endIndent: 7),
        Expanded(
          child: SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            child: QuillSimpleToolbar(
              controller: _quill,
              config: const QuillSimpleToolbarConfig(
                axis: Axis.horizontal,
                multiRowsDisplay: false,
                showFontFamily: false,
                showFontSize: false,
                showDirection: false,
                showSearchButton: false,
                showAlignmentButtons: true,
                showBoldButton: true,
                showItalicButton: true,
                showUnderLineButton: true,
                showStrikeThrough: true,
                showInlineCode: true,
                showColorButton: true,
                showBackgroundColorButton: true,
                showClearFormat: true,
                showHeaderStyle: true,
                showListNumbers: true,
                showListBullets: true,
                showListCheck: true,
                showCodeBlock: true,
                showQuote: true,
                showIndent: true,
                showLink: true,
                showUndo: false,
                showRedo: false,
              ),
            ),
          ),
        ),
        const VerticalDivider(width: 1, indent: 7, endIndent: 7),
        Tooltip(
          message: tr(context, 'editor.editMode'),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 10),
            child: Icon(
              Icons.edit_outlined,
              color: Theme.of(context).colorScheme.primary,
              size: 18,
            ),
          ),
        ),
      ],
    ),
  );

  /// Converts a line containing only `1)` into an ordered-list item when a
  /// space is typed. Returning false cancels the literal space after the
  /// prefix has been transformed. This callback works with hardware and soft
  /// keyboards, unlike Quill's platform-limited SpaceShortcutEvent.
  bool _handleAutoNumberOnReplace(
    int index,
    int length,
    Object? data,
    QuillController controller,
  ) {
    if (length != 0 || data != ' ') return true;

    final documentText = controller.document.toPlainText();
    if (index < 0 || index > documentText.length) return true;

    final beforeCursor = documentText.substring(0, index);
    final lineStart = beforeCursor.lastIndexOf('\n') + 1;
    final prefix = beforeCursor.substring(lineStart);
    if (!RegExp(r'^\d{1,4}\)$').hasMatch(prefix)) return true;

    controller.replaceText(
      lineStart,
      prefix.length,
      '',
      TextSelection.collapsed(offset: lineStart),
    );
    // The existing newline remains at lineStart and receives the ordered-list
    // block format. Enter then continues the sequence automatically.
    controller.formatText(lineStart, 1, Attribute.ol);
    return false;
  }

  Widget? _numberedListLeading(Node node, LeadingConfig config) {
    if (config.attribute.key != Attribute.ol.key ||
        config.attribute.value != Attribute.ol.value) {
      return null;
    }
    final rawNumber =
        config.getIndexNumberByIndent ??
        config.index?.toString() ??
        config.count.toString();
    final digits = rawNumber.replaceFirst(RegExp(r'\D+$'), '');
    final label = '${digits.isEmpty ? '1' : digits})';
    return SizedBox(
      width: config.width ?? 32,
      child: Padding(
        padding: EdgeInsets.only(right: config.padding ?? 0),
        child: Align(
          alignment: AlignmentDirectional.centerEnd,
          child: Text(label, style: config.style),
        ),
      ),
    );
  }

  Widget _editorBody() {
    final theme = Theme.of(context);
    final safeBaseTextStyle =
        (theme.textTheme.bodyMedium ?? const TextStyle(fontSize: 14)).copyWith(
          color: theme.colorScheme.onSurface,
          fontWeight: FontWeight.w400,
          decoration: TextDecoration.none,
        );

    return Material(
      type: MaterialType.transparency,
      child: DefaultTextStyle(
        // Do not let Quill inherit WidgetsApp's diagnostic red/yellow style
        // from the State context above the route's Scaffold.
        style: safeBaseTextStyle,
        child: Builder(
          builder: (editorContext) {
            final theme = Theme.of(editorContext);
            final defaults = DefaultStyles.getInstance(editorContext);
            final baseParagraph = defaults.paragraph;
            final normalParagraphStyle =
                (baseParagraph?.style ??
                        theme.textTheme.bodyMedium ??
                        const TextStyle(fontSize: 14))
                    .copyWith(
                      color: theme.colorScheme.onSurface,
                      fontWeight: FontWeight.w400,
                      decoration: TextDecoration.none,
                    );
            DefaultTextBlockStyle blockStyle(TextStyle style) =>
                DefaultTextBlockStyle(
                  style,
                  HorizontalSpacing.zero,
                  VerticalSpacing.zero,
                  VerticalSpacing.zero,
                  null,
                );

            DefaultTextBlockStyle headingStyle(
              DefaultTextBlockStyle? base,
              double fontSize,
              FontWeight weight,
            ) {
              final source = base ?? blockStyle(normalParagraphStyle);
              return source.copyWith(
                style: source.style.copyWith(
                  fontSize: fontSize,
                  fontWeight: weight,
                  height: 1.24,
                  color: theme.colorScheme.onSurface,
                  decoration: TextDecoration.none,
                ),
              );
            }

            final paragraph =
                baseParagraph?.copyWith(style: normalParagraphStyle) ??
                blockStyle(normalParagraphStyle);

            final placeholderBase =
                defaults.placeHolder ?? blockStyle(normalParagraphStyle);
            final placeholderStyle = placeholderBase.copyWith(
              style: placeholderBase.style.copyWith(
                color: theme.colorScheme.onSurfaceVariant,
                fontSize: theme.textTheme.bodyMedium?.fontSize ?? 13,
                fontWeight: FontWeight.w400,
                decoration: TextDecoration.none,
              ),
            );
            final h1 = headingStyle(defaults.h1, 24, FontWeight.w700);
            final h2 = headingStyle(defaults.h2, 19, FontWeight.w700);
            final h3 = headingStyle(defaults.h3, 16, FontWeight.w600);
            final h4 = headingStyle(defaults.h4, 15, FontWeight.w600);
            final h5 = headingStyle(defaults.h5, 14, FontWeight.w600);
            final h6 = headingStyle(defaults.h6, 13, FontWeight.w600);
            final codeBase =
                defaults.code ??
                DefaultTextBlockStyle(
                  const TextStyle(fontFamily: 'monospace', fontSize: 13),
                  HorizontalSpacing.zero,
                  VerticalSpacing.zero,
                  VerticalSpacing.zero,
                  null,
                );
            final codeBlock = codeBase.copyWith(
              style: codeBase.style.copyWith(
                fontFamily: 'monospace',
                fontWeight: FontWeight.w400,
                fontSize: 13,
                color: theme.colorScheme.onSurface,
                decoration: TextDecoration.none,
              ),
              decoration: BoxDecoration(
                color: theme.colorScheme.surfaceContainerHighest,
                borderRadius: BorderRadius.circular(9),
                border: Border.all(
                  color: theme.dividerColor.withValues(alpha: .55),
                ),
              ),
            );
            final quoteBase =
                defaults.quote ??
                DefaultTextBlockStyle(
                  normalParagraphStyle,
                  HorizontalSpacing.zero,
                  VerticalSpacing.zero,
                  VerticalSpacing.zero,
                  null,
                );
            final quoteBlock = quoteBase.copyWith(
              style: quoteBase.style.copyWith(
                fontWeight: FontWeight.w400,
                fontStyle: FontStyle.italic,
                color: theme.colorScheme.onSurface,
                decoration: TextDecoration.none,
              ),
              decoration: BoxDecoration(
                color: theme.colorScheme.primary.withValues(alpha: .055),
                border: Border(
                  left: BorderSide(color: theme.colorScheme.primary, width: 3),
                ),
                borderRadius: const BorderRadius.horizontal(
                  right: Radius.circular(8),
                ),
              ),
            );
            final editorStyles = defaults.merge(
              DefaultStyles(
                h1: h1,
                h2: h2,
                h3: h3,
                h4: h4,
                h5: h5,
                h6: h6,
                paragraph: paragraph,
                placeHolder: placeholderStyle,
                code: codeBlock,
                quote: quoteBlock,
              ),
            );

            final edit = Container(
              color: theme.colorScheme.surface,
              padding: const EdgeInsets.symmetric(horizontal: 17, vertical: 8),
              child: CallbackShortcuts(
                bindings: <ShortcutActivator, VoidCallback>{
                  const SingleActivator(
                    LogicalKeyboardKey.keyZ,
                    control: true,
                  ): () {
                    if (_quill.hasUndo) _quill.undo();
                  },
                  const SingleActivator(
                    LogicalKeyboardKey.keyY,
                    control: true,
                  ): () {
                    if (_quill.hasRedo) _quill.redo();
                  },
                  const SingleActivator(
                    LogicalKeyboardKey.keyZ,
                    control: true,
                    shift: true,
                  ): () {
                    if (_quill.hasRedo) _quill.redo();
                  },
                  const SingleActivator(
                    LogicalKeyboardKey.keyZ,
                    meta: true,
                  ): () {
                    if (_quill.hasUndo) _quill.undo();
                  },
                  const SingleActivator(
                    LogicalKeyboardKey.keyZ,
                    meta: true,
                    shift: true,
                  ): () {
                    if (_quill.hasRedo) _quill.redo();
                  },
                },
                child: QuillEditor.basic(
                  controller: _quill,
                  focusNode: _editorFocus,
                  config: QuillEditorConfig(
                    expands: true,
                    scrollable: true,
                    padding: const EdgeInsets.fromLTRB(6, 8, 6, 28),
                    placeholder: tr(editorContext, 'editor.startWriting'),
                    customStyles: editorStyles,
                    customLeadingBlockBuilder: _numberedListLeading,
                    // Standard Markdown shortcuts; `1) ` is handled by onReplaceText
                    // above so it also works with Android/iOS soft keyboards.
                    spaceShortcutEvents: standardSpaceShorcutEvents,
                    characterShortcutEvents: standardCharactersShortcutEvents,
                    showCodeBlockLineNumbers: true,
                  ),
                ),
              ),
            );

            return edit;
          },
        ),
      ),
    );
  }

  Widget _tableOfContents() {
    final markdown = DeltaToMarkdown().convert(_quill.document.toDelta());
    final headings = <(String, int)>[];
    final plainText = _quill.document.toPlainText();
    var searchFrom = 0;
    for (final line in markdown.split('\n')) {
      final match = RegExp(r'^(#{1,6})\s+(.+)$').firstMatch(line.trim());
      if (match == null) continue;
      final title = match.group(2)!.trim();
      final offset = plainText.indexOf(title, searchFrom);
      if (offset >= 0) {
        headings.add((title, offset));
        searchFrom = offset + title.length;
      }
    }
    if (headings.isEmpty) {
      return Container(
        width: double.infinity,
        padding: const EdgeInsets.all(10),
        child: Text(
          tr(context, 'editor.tocEmpty'),
          style: TextStyle(
            fontSize: 11,
            color: Theme.of(context).disabledColor,
          ),
        ),
      );
    }
    return Container(
      constraints: const BoxConstraints(maxHeight: 150),
      decoration: BoxDecoration(
        border: Border(
          bottom: BorderSide(
            color: Theme.of(context).dividerColor.withValues(alpha: .45),
          ),
        ),
      ),
      child: ListView.builder(
        shrinkWrap: true,
        itemCount: headings.length,
        itemBuilder: (context, index) {
          final item = headings[index];
          return ListTile(
            dense: true,
            visualDensity: const VisualDensity(vertical: -3),
            leading: const Icon(Icons.segment, size: 14),
            title: Text(
              item.$1,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(fontSize: 11),
            ),
            onTap: () {
              _quill.updateSelection(
                TextSelection.collapsed(
                  offset: item.$2.clamp(0, _quill.document.length - 1).toInt(),
                ),
                ChangeSource.local,
              );
              _editorFocus.requestFocus();
            },
          );
        },
      ),
    );
  }

  Widget _relatedPanel() {
    final byId = <String, Note>{
      for (final note in widget.allNotes) note.id: note,
    };
    final linkedById = <String, Note>{};
    final relationLabels = <String, String>{};
    for (final target in widget.note.wikiLinks) {
      for (final candidate in widget.allNotes) {
        if (candidate.deletedAt == null &&
            candidate.title.toLowerCase() == target.toLowerCase()) {
          linkedById[candidate.id] = candidate;
        }
      }
    }
    for (final relation in widget.note.relations) {
      final target = byId[relation.targetId];
      if (target != null && target.deletedAt == null) {
        linkedById[target.id] = target;
        relationLabels[target.id] = relation.label;
      }
    }
    for (final candidate in widget.allNotes) {
      if (candidate.deletedAt != null || candidate.id == widget.note.id)
        continue;
      if (candidate.wikiLinks.any(
            (link) => link.toLowerCase() == widget.note.title.toLowerCase(),
          ) ||
          candidate.relations.any(
            (relation) => relation.targetId == widget.note.id,
          )) {
        linkedById[candidate.id] = candidate;
        relationLabels.putIfAbsent(candidate.id, () {
          for (final relation in candidate.relations) {
            if (relation.targetId == widget.note.id) return relation.label;
          }
          return tr(context, 'graph.defaultBacklink');
        });
      }
    }
    if (widget.note.type == 'case') {
      for (final child in widget.allNotes.where(
        (note) => note.caseId == widget.note.id && note.deletedAt == null,
      )) {
        linkedById[child.id] = child;
        relationLabels.putIfAbsent(
          child.id,
          () => tr(context, 'graph.defaultCaseMaterial'),
        );
      }
    }
    final all = linkedById.values.toList()
      ..sort((a, b) => a.title.toLowerCase().compareTo(b.title.toLowerCase()));
    if (all.isEmpty) return const SizedBox.shrink();
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.fromLTRB(16, 8, 16, 8),
      decoration: BoxDecoration(
        border: Border(
          top: BorderSide(
            color: Theme.of(context).dividerColor.withValues(alpha: .4),
          ),
        ),
      ),
      child: Wrap(
        spacing: 7,
        runSpacing: 4,
        crossAxisAlignment: WrapCrossAlignment.center,
        children: [
          Text(
            tr(context, 'editor.links'),
            style: TextStyle(
              fontSize: 9,
              fontWeight: FontWeight.w800,
              letterSpacing: .7,
              color: Theme.of(context).textTheme.bodySmall?.color,
            ),
          ),
          ...all.map(
            (related) => ActionChip(
              visualDensity: VisualDensity.compact,
              avatar: Icon(
                widget.note.wikiLinks.any(
                          (value) =>
                              value.toLowerCase() ==
                              related.title.toLowerCase(),
                        ) ||
                        widget.note.relations.any(
                          (relation) => relation.targetId == related.id,
                        )
                    ? Icons.arrow_outward
                    : Icons.call_received,
                size: 12,
              ),
              label: Text(
                relationLabels.containsKey(related.id)
                    ? '${relationLabels[related.id]}: ${related.title}'
                    : related.title,
                style: const TextStyle(fontSize: 10),
              ),
              onPressed: () => widget.onNoteSelected?.call(related),
            ),
          ),
        ],
      ),
    );
  }

  Widget _attachmentPanel() {
    if (widget.note.attachments.isEmpty) return const SizedBox.shrink();
    final images = widget.note.attachments
        .where((item) => item.mimeType.startsWith('image/'))
        .toList();
    final files = widget.note.attachments
        .where((item) => !item.mimeType.startsWith('image/'))
        .toList();
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.fromLTRB(16, 8, 16, 8),
      decoration: BoxDecoration(
        border: Border(
          top: BorderSide(
            color: Theme.of(context).dividerColor.withValues(alpha: .45),
          ),
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (images.isNotEmpty) ...[
            Padding(
              padding: EdgeInsets.only(bottom: 6),
              child: Text(
                tr(context, 'editor.images'),
                style: TextStyle(
                  fontSize: 9,
                  fontWeight: FontWeight.w800,
                  letterSpacing: .7,
                ),
              ),
            ),
            SizedBox(
              height: 108,
              child: ListView.separated(
                scrollDirection: Axis.horizontal,
                itemCount: images.length,
                separatorBuilder: (_, __) => const SizedBox(width: 8),
                itemBuilder: (context, index) {
                  final item = images[index];
                  return FutureBuilder<File>(
                    future: StorageService.attachmentFile(item.storedName),
                    builder: (context, snapshot) => InkWell(
                      onTap: () => _showImage(item),
                      borderRadius: BorderRadius.circular(9),
                      child: SizedBox(
                        width: 126,
                        child: Column(
                          children: [
                            Expanded(
                              child: Stack(
                                children: [
                                  Positioned.fill(
                                    child: snapshot.hasData
                                        ? ClipRRect(
                                            borderRadius: BorderRadius.circular(
                                              8,
                                            ),
                                            child: Image.file(
                                              snapshot.data!,
                                              fit: BoxFit.cover,
                                              errorBuilder: (_, __, ___) =>
                                                  const Icon(
                                                    Icons.broken_image_outlined,
                                                  ),
                                            ),
                                          )
                                        : const Center(
                                            child: Icon(Icons.image_outlined),
                                          ),
                                  ),
                                  Positioned(
                                    right: 3,
                                    top: 3,
                                    child: Material(
                                      color: Colors.black54,
                                      borderRadius: BorderRadius.circular(20),
                                      child: InkWell(
                                        onTap: () => _removeAttachment(item),
                                        borderRadius: BorderRadius.circular(20),
                                        child: const Padding(
                                          padding: EdgeInsets.all(4),
                                          child: Icon(
                                            Icons.close,
                                            size: 13,
                                            color: Colors.white,
                                          ),
                                        ),
                                      ),
                                    ),
                                  ),
                                ],
                              ),
                            ),
                            const SizedBox(height: 3),
                            Text(
                              item.name,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: const TextStyle(fontSize: 9),
                            ),
                          ],
                        ),
                      ),
                    ),
                  );
                },
              ),
            ),
            const SizedBox(height: 7),
          ],
          if (files.isNotEmpty)
            Wrap(
              spacing: 7,
              runSpacing: 7,
              children: files
                  .map(
                    (item) => InputChip(
                      avatar: Icon(_attachmentIcon(item), size: 16),
                      label: ConstrainedBox(
                        constraints: const BoxConstraints(maxWidth: 180),
                        child: Text(item.name, overflow: TextOverflow.ellipsis),
                      ),
                      tooltip: item.sha256.isEmpty
                          ? item.name
                          : 'SHA-256: ${item.sha256}',
                      onPressed: () => _openAttachment(item),
                      onDeleted: () => _removeAttachment(item),
                    ),
                  )
                  .toList(),
            ),
        ],
      ),
    );
  }

  Future<void> _showImage(NoteAttachment item) async {
    final file = await StorageService.attachmentFile(item.storedName);
    if (!await file.exists() || !mounted) return;
    await showDialog<void>(
      context: context,
      builder: (dialogContext) => Dialog(
        child: Padding(
          padding: const EdgeInsets.all(10),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Row(
                children: [
                  Expanded(
                    child: Text(
                      item.name,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                  ),
                  IconButton(
                    onPressed: () => Navigator.pop(dialogContext),
                    icon: const Icon(Icons.close),
                  ),
                ],
              ),
              Flexible(
                child: InteractiveViewer(
                  child: Image.file(file, fit: BoxFit.contain),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Future<void> _openAttachment(NoteAttachment item) async {
    try {
      final file = await StorageService.attachmentFile(item.storedName);
      if (!await file.exists() || !mounted) return;
      final extension = item.name.split('.').last.toLowerCase();
      const officeExtensions = {
        'docx',
        'doc',
        'xlsx',
        'xls',
        'pptx',
        'ppt',
        'odt',
        'ods',
        'odp',
        'csv',
        'tsv',
      };
      if (officeExtensions.contains(extension)) {
        // Office files are opened in an actual editor (LibreOffice on Linux),
        // not rendered as a non-editable picture inside the note.
        await WorkspaceService.openOfficeForEditing(file);
        return;
      }
      if (extension == 'pdf' && !Platform.isLinux) {
        await Navigator.of(context).push(
          MaterialPageRoute<void>(
            builder: (_) => OfficeDocumentScreen(file: file),
          ),
        );
        return;
      }
      await WorkspaceService.openFile(file);
    } catch (error) {
      _message(
        tr(context, 'editor.openFileError').replaceAll('{error}', '$error'),
        error: true,
      );
    }
  }

  IconData _attachmentIcon(NoteAttachment item) {
    if (item.mimeType.startsWith('image/')) return Icons.image_outlined;
    if (item.mimeType == 'application/pdf')
      return Icons.picture_as_pdf_outlined;
    if (item.mimeType.contains('word') ||
        item.name.toLowerCase().endsWith('.docx'))
      return Icons.description_outlined;
    if (item.mimeType.contains('sheet') ||
        item.name.toLowerCase().endsWith('.xlsx'))
      return Icons.table_chart_outlined;
    if (item.mimeType.contains('presentation') ||
        item.name.toLowerCase().endsWith('.pptx'))
      return Icons.slideshow_outlined;
    return Icons.attach_file;
  }
}
