import 'dart:async';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_markdown/flutter_markdown.dart';
import 'package:path/path.dart' as p;

import 'app_localizations.dart';
import 'workspace_service.dart';

enum _TextFileMode { edit, preview }

/// In-app editor for UTF-8 text files. Binary and office files are deliberately
/// opened through the operating system instead of being rewritten as text.
class TextFileEditorScreen extends StatefulWidget {
  final File file;
  const TextFileEditorScreen({super.key, required this.file});

  @override
  State<TextFileEditorScreen> createState() => _TextFileEditorScreenState();
}

class _TextFileEditorScreenState extends State<TextFileEditorScreen> {
  final TextEditingController _controller = TextEditingController();
  final FocusNode _focusNode = FocusNode();
  Timer? _saveTimer;
  Future<void> _writeQueue = Future<void>.value();
  _TextFileMode _mode = _TextFileMode.edit;
  bool _loading = true;
  bool _dirty = false;
  bool _saving = false;
  String? _loadError;
  int _revision = 0;

  String get _extension => p.extension(widget.file.path).toLowerCase();
  bool get _isMarkdown => _extension == '.md' || _extension == '.markdown';

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    try {
      final text = await WorkspaceService.readText(widget.file);
      if (!mounted) return;
      _controller.text = text;
      _controller.addListener(_scheduleSave);
      setState(() {
        _loading = false;
        _dirty = false;
      });
    } catch (error) {
      if (!mounted) return;
      setState(() {
        _loading = false;
        _loadError = error.toString();
      });
    }
  }

  void _scheduleSave() {
    _revision++;
    if (!_dirty) setState(() => _dirty = true);
    if (!_saving) setState(() => _saving = true);
    _saveTimer?.cancel();
    _saveTimer = Timer(const Duration(milliseconds: 650), () {
      unawaited(_save());
    });
  }

  Future<bool> _save() async {
    if (_loading || _loadError != null) return false;
    _saveTimer?.cancel();
    final revision = _revision;
    final snapshot = _controller.text;
    try {
      final operation = _writeQueue.catchError((_) {}).then((_) => WorkspaceService.writeText(widget.file, snapshot));
      _writeQueue = operation;
      await operation;
      if (mounted && revision == _revision) {
        setState(() {
          _dirty = false;
          _saving = false;
        });
      }
      return true;
    } catch (error) {
      if (mounted) {
        setState(() => _saving = false);
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(tr(context, 'textfile.saveError').replaceAll('{error}', '$error'))));
      }
      return false;
    }
  }

  Future<void> _saveNow() async {
    final saved = await _save();
    if (saved && mounted) {
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(tr(context, 'textfile.saved'))));
    }
  }

  Future<void> _saveAndPop() async {
    while (mounted && _dirty) {
      final saved = await _save();
      if (!saved) return;
    }
    if (mounted) Navigator.of(context).pop();
  }

  @override
  void dispose() {
    _saveTimer?.cancel();
    if (_dirty && _loadError == null) {
      final snapshot = _controller.text;
      unawaited(_writeQueue.catchError((_) {}).then((_) => WorkspaceService.writeText(widget.file, snapshot)));
    }
    _controller.dispose();
    _focusNode.dispose();
    super.dispose();
  }

  void _insert(String before, String after, {String placeholder = ''}) {
    final value = _controller.value;
    final selection = value.selection;
    final start = (selection.isValid ? selection.start : value.text.length).clamp(0, value.text.length).toInt();
    final end = (selection.isValid ? selection.end : start).clamp(start, value.text.length).toInt();
    final selected = value.text.substring(start, end);
    final replacement = '$before${selected.isEmpty ? placeholder : selected}$after';
    _controller.value = TextEditingValue(
      text: value.text.replaceRange(start, end, replacement),
      selection: TextSelection.collapsed(offset: start + before.length + (selected.isEmpty ? placeholder.length : selected.length)),
    );
    _focusNode.requestFocus();
  }

  @override
  Widget build(BuildContext context) {
    final name = p.basename(widget.file.path);
    return PopScope<Object?>(
      canPop: !_dirty,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop && _dirty) unawaited(_saveAndPop());
      },
      child: Scaffold(
        appBar: AppBar(
          title: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(name, maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w700)),
            Text(_saving ? tr(context, 'textfile.saving') : _dirty ? tr(context, 'textfile.unsaved') : tr(context, 'textfile.local'), style: TextStyle(fontSize: 10, color: _dirty ? Colors.orange : Theme.of(context).textTheme.bodySmall?.color)),
          ]),
          actions: [
            if (_isMarkdown)
              IconButton(
                tooltip: tr(context, _mode == _TextFileMode.edit ? 'textfile.preview' : 'textfile.edit'),
                onPressed: () async {
                  if (_mode == _TextFileMode.edit) await _save();
                  if (mounted) setState(() => _mode = _mode == _TextFileMode.edit ? _TextFileMode.preview : _TextFileMode.edit);
                },
                icon: Icon(_mode == _TextFileMode.edit ? Icons.visibility_outlined : Icons.edit_outlined),
              ),
            IconButton(tooltip: tr(context, 'textfile.save'), onPressed: _loading || _loadError != null ? null : _saveNow, icon: const Icon(Icons.save_outlined)),
          ],
        ),
        body: _loading
            ? const Center(child: CircularProgressIndicator())
            : _loadError != null
                ? Center(child: Padding(padding: const EdgeInsets.all(24), child: Text(tr(context, 'textfile.readError').replaceAll('{error}', _loadError ?? ''), textAlign: TextAlign.center)))
                : Column(children: [
                    if (_mode == _TextFileMode.edit && _isMarkdown) _toolbar(),
                    Expanded(child: _mode == _TextFileMode.preview ? _preview() : _editor()),
                    Container(
                      padding: const EdgeInsets.fromLTRB(14, 7, 14, 7),
                      decoration: BoxDecoration(border: Border(top: BorderSide(color: Theme.of(context).dividerColor.withOpacity(.4)))),
                      child: Row(children: [
                        Icon(_saving ? Icons.sync : Icons.check_circle_outline, size: 13, color: _saving ? Colors.orange : Colors.green),
                        const SizedBox(width: 6),
                        Text(_saving ? tr(context, 'textfile.saving') : _dirty ? tr(context, 'textfile.unsavedState') : tr(context, 'textfile.savedState'), style: const TextStyle(fontSize: 10)),
                        const Spacer(),
                        Text('${_controller.text.runes.length} ${tr(context, 'textfile.characters')}', style: TextStyle(fontSize: 10, color: Theme.of(context).textTheme.bodySmall?.color)),
                      ]),
                    ),
                  ]),
      ),
    );
  }

  Widget _toolbar() => Container(
    margin: const EdgeInsets.fromLTRB(12, 8, 12, 6),
    decoration: BoxDecoration(color: Theme.of(context).colorScheme.surfaceContainerHighest, borderRadius: BorderRadius.circular(9)),
    child: SingleChildScrollView(
      scrollDirection: Axis.horizontal,
      child: Row(children: [
        _tool(Icons.format_bold, tr(context, 'textfile.bold'), () => _insert('**', '**', placeholder: tr(context, 'textfile.placeholder'))),
        _tool(Icons.format_italic, tr(context, 'textfile.italic'), () => _insert('*', '*', placeholder: tr(context, 'textfile.placeholder'))),
        _tool(Icons.strikethrough_s, tr(context, 'textfile.strike'), () => _insert('~~', '~~', placeholder: tr(context, 'textfile.placeholder'))),
        _tool(Icons.title, tr(context, 'textfile.heading1'), () => _insert('\n# ', '', placeholder: tr(context, 'textfile.heading1Placeholder'))),
        _tool(Icons.text_fields, tr(context, 'textfile.heading2'), () => _insert('\n## ', '', placeholder: tr(context, 'textfile.heading2Placeholder'))),
        _tool(Icons.notes, tr(context, 'textfile.heading3'), () => _insert('\n### ', '', placeholder: tr(context, 'textfile.heading3Placeholder'))),
        _tool(Icons.format_quote, tr(context, 'textfile.quote'), () => _insert('\n> ', '', placeholder: tr(context, 'textfile.quotePlaceholder'))),
        _tool(Icons.format_list_bulleted, tr(context, 'textfile.list'), () => _insert('\n- ', '', placeholder: tr(context, 'textfile.listPlaceholder'))),
        _tool(Icons.check_box_outlined, tr(context, 'textfile.task'), () => _insert('\n- [ ] ', '', placeholder: tr(context, 'textfile.taskPlaceholder'))),
        _tool(Icons.code, tr(context, 'textfile.code'), () => _insert('\n```text\n', '\n```', placeholder: tr(context, 'textfile.codePlaceholder'))),
        _tool(Icons.horizontal_rule, tr(context, 'textfile.rule'), () => _insert('\n---\n', '')),
      ]),
    ),
  );

  Widget _tool(IconData icon, String tooltip, VoidCallback action) => IconButton(
    tooltip: tooltip,
    visualDensity: VisualDensity.compact,
    onPressed: action,
    icon: Icon(icon, size: 18),
  );

  Widget _editor() => TextField(
    controller: _controller,
    focusNode: _focusNode,
    expands: true,
    maxLines: null,
    minLines: null,
    keyboardType: TextInputType.multiline,
    textAlignVertical: TextAlignVertical.top,
    autocorrect: false,
    enableSuggestions: false,
    style: const TextStyle(fontFamily: 'monospace', fontSize: 13, height: 1.55),
    decoration: InputDecoration(
      hintText: tr(context, 'textfile.startWriting'),
      border: InputBorder.none,
      filled: false,
      contentPadding: EdgeInsets.fromLTRB(16, 10, 16, 20),
    ),
  );

  Widget _preview() => SingleChildScrollView(
    padding: const EdgeInsets.all(20),
    child: MarkdownBody(data: _controller.text, selectable: true, styleSheet: MarkdownStyleSheet.fromTheme(Theme.of(context))),
  );
}
