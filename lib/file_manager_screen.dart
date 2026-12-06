import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:file_picker/file_picker.dart';
import 'package:path/path.dart' as p;
import 'package:share_plus/share_plus.dart';

import 'app_localizations.dart';
import 'workspace_service.dart';
import 'text_file_editor.dart';
import 'office_document_screen.dart';

class FileManagerScreen extends StatefulWidget {
  const FileManagerScreen({super.key});

  @override
  State<FileManagerScreen> createState() => _FileManagerScreenState();
}

class _FileManagerScreenState extends State<FileManagerScreen> {
  List<File> _files = [];
  bool _loading = true;
  String _query = '';

  @override
  void initState() {
    super.initState();
    _reload();
  }

  Future<void> _reload() async {
    setState(() => _loading = true);
    try {
      final files = await WorkspaceService.listFiles();
      if (!mounted) return;
      setState(() {
        _files = files;
        _loading = false;
      });
    } catch (error) {
      if (!mounted) return;
      setState(() => _loading = false);
      _message(tr(context, 'files.loadError').replaceAll('{error}', '$error'), error: true);
    }
  }

  void _message(String value, {bool error = false}) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(
      content: Text(value),
      backgroundColor: error ? Theme.of(context).colorScheme.error : null,
    ));
  }

  Future<void> _pickAny() async {
    try {
      final file = await WorkspaceService.pickAndStoreAnyFile();
      if (file == null) return;
      await _reload();
      _message(tr(context, 'files.added').replaceAll('{name}', p.basename(file.path)));
      await _openPreferred(file);
    } catch (error) {
      _message(tr(context, 'files.addError').replaceAll('{error}', '$error'), error: true);
    }
  }


  Future<void> _create(String extension) async {
    final controller = TextEditingController(text: _defaultName(extension));
    final name = await showDialog<String>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text(tr(context, 'files.createExt').replaceAll('{ext}', extension.toUpperCase())),
        content: TextField(
          controller: controller,
          autofocus: true,
          decoration: InputDecoration(labelText: tr(context, 'files.nameNoExt')),
          onSubmitted: (value) => Navigator.pop(context, value.trim()),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(context), child: Text(tr(context, 'files.cancel'))),
          FilledButton(onPressed: () => Navigator.pop(context, controller.text.trim()), child: Text(tr(context, 'files.createButton'))),
        ],
      ),
    );
    controller.dispose();
    if (name == null) return;
    try {
      final file = await WorkspaceService.createFile(
        name: name,
        extension: extension,
        languageCode: Localizations.localeOf(context).languageCode,
      );
      await _reload();
      _message(tr(context, 'files.created').replaceAll('{name}', p.basename(file.path)));
      await _openPreferred(file);
    } catch (error) {
      _message(tr(context, 'files.createError').replaceAll('{error}', '$error'), error: true);
    }
  }

  String _defaultName(String extension) => switch (extension) {
    'docx' => tr(context, 'files.defaultDocument'),
    'pptx' => tr(context, 'files.defaultPresentation'),
    'xlsx' => tr(context, 'files.defaultSpreadsheet'),
    'md' => tr(context, 'files.defaultNote'),
    'txt' => tr(context, 'files.defaultText'),
    _ => tr(context, 'files.defaultFile'),
  };

  Future<void> _editText(File file) async {
    if (!WorkspaceService.canEditText(file)) {
      _message(tr(context, 'files.textEditUnavailable'), error: true);
      return;
    }
    await Navigator.of(context).push(MaterialPageRoute(builder: (_) => TextFileEditorScreen(file: file)));
    await _reload();
  }

  static const Set<String> _officeExtensions = {
    'docx', 'doc', 'xlsx', 'xls', 'pptx', 'ppt',
    'odt', 'ods', 'odp', 'csv', 'tsv',
  };

  bool _isStructuredDocument(File file) {
    final extension = p.extension(file.path).replaceFirst('.', '').toLowerCase();
    if (extension == 'pdf') return !Platform.isLinux;
    return _officeExtensions.contains(extension);
  }

  Future<void> _openPreferred(File file) async {
    if (WorkspaceService.isOfficeDocument(file)) {
      await WorkspaceService.openOfficeForEditing(file);
    } else if (_isStructuredDocument(file)) {
      await _open(file);
    } else if (WorkspaceService.canEditText(file)) {
      await _editText(file);
    } else {
      await _open(file);
    }
  }

  Future<void> _open(File file) async {
    try {
      if (WorkspaceService.isOfficeDocument(file)) {
        await WorkspaceService.openOfficeForEditing(file);
      } else if (_isStructuredDocument(file)) {
        await Navigator.of(context).push(MaterialPageRoute<void>(
          builder: (_) => OfficeDocumentScreen(file: file),
        ));
      } else {
        await WorkspaceService.openFile(file);
      }
      await _reload();
    } catch (error) {
      _message(tr(context, 'files.openError').replaceAll('{name}', p.basename(file.path)).replaceAll('{error}', '$error'), error: true);
    }
  }

  Future<void> _preview(File file) async {
    try {
      if (!_isStructuredDocument(file)) return;
      await Navigator.of(context).push(MaterialPageRoute<void>(
        builder: (_) => OfficeDocumentScreen(file: file),
      ));
    } catch (error) {
      _message(tr(context, 'files.previewError').replaceAll('{error}', '$error'), error: true);
    }
  }

  Future<void> _share(File file) async {
    try {
      if (Platform.isLinux || Platform.isWindows || Platform.isMacOS) {
        final destination = await FilePicker.platform.saveFile(fileName: p.basename(file.path));
        if (destination == null) return;
        if (p.normalize(file.absolute.path) == p.normalize(destination)) {
          _message(tr(context, 'files.alreadyAtPath'));
          return;
        }
        await file.copy(destination);
        _message(tr(context, 'files.saved').replaceAll('{path}', destination));
      } else {
        await Share.shareXFiles([XFile(file.path)], text: tr(context, 'files.shareText').replaceAll('{name}', p.basename(file.path)));
      }
    } catch (error) {
      _message(tr(context, 'files.shareError').replaceAll('{error}', '$error'), error: true);
    }
  }

  Future<void> _copyPath(File file) async {
    await Clipboard.setData(ClipboardData(text: file.path));
    _message(tr(context, 'files.pathCopied'));
  }

  Future<void> _delete(File file) async {
    final approved = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text(tr(context, 'files.deleteTitle')),
        content: Text(tr(context, 'files.deleteConfirm').replaceAll('{name}', p.basename(file.path))),
        actions: [
          TextButton(onPressed: () => Navigator.pop(context, false), child: Text(tr(context, 'files.cancel'))),
          FilledButton(onPressed: () => Navigator.pop(context, true), child: Text(tr(context, 'files.delete'))),
        ],
      ),
    );
    if (approved != true) return;
    try {
      await WorkspaceService.deleteFile(file);
      await _reload();
    } catch (error) {
      _message(tr(context, 'files.deleteError').replaceAll('{error}', '$error'), error: true);
    }
  }

  @override
  Widget build(BuildContext context) {
    final filtered = _files.where((file) => p.basename(file.path).toLowerCase().contains(_query.toLowerCase())).toList();
    final wide = MediaQuery.sizeOf(context).width >= 760;
    return Scaffold(
      appBar: AppBar(
        title: Text(tr(context, 'files.title')),
        actions: [
          IconButton(tooltip: tr(context, 'files.refresh'), onPressed: _reload, icon: const Icon(Icons.refresh)),
          const SizedBox(width: 8),
        ],
      ),
      body: RefreshIndicator(
        onRefresh: _reload,
        child: ListView(
          padding: EdgeInsets.fromLTRB(wide ? 26 : 16, 16, wide ? 26 : 16, 32),
          children: [
            _SectionHeader(title: tr(context, 'files.quickActions'), subtitle: tr(context, 'files.quickActionsHint')),
            const SizedBox(height: 12),
            GridView.count(
              crossAxisCount: wide ? 4 : 2,
              shrinkWrap: true,
              physics: const NeverScrollableScrollPhysics(),
              mainAxisSpacing: 9,
              crossAxisSpacing: 9,
              childAspectRatio: wide ? 1.65 : 1.48,
              children: [
                _ActionTile(icon: Icons.folder_open_outlined, title: tr(context, 'files.openFile'), subtitle: tr(context, 'files.anyFormat'), onTap: _pickAny),
                _ActionTile(icon: Icons.file_download_outlined, title: tr(context, 'files.addFile'), subtitle: tr(context, 'files.copyAny'), onTap: _pickAny),
                _ActionTile(icon: Icons.description_outlined, title: 'Word DOCX', subtitle: tr(context, 'files.wordNew'), onTap: () => _create('docx')),
                _ActionTile(icon: Icons.table_chart_outlined, title: 'Excel XLSX', subtitle: tr(context, 'files.excelNew'), onTap: () => _create('xlsx')),
                _ActionTile(icon: Icons.slideshow_outlined, title: 'PowerPoint PPTX', subtitle: tr(context, 'files.powerpointNew'), onTap: () => _create('pptx')),
                _ActionTile(icon: Icons.text_snippet_outlined, title: 'TXT', subtitle: tr(context, 'files.textNew'), onTap: () => _create('txt')),
                _ActionTile(icon: Icons.code, title: 'Markdown MD', subtitle: tr(context, 'files.markdownNew'), onTap: () => _create('md')),
                _ActionTile(icon: Icons.add_box_outlined, title: tr(context, 'files.otherFormats'), subtitle: 'CSV · JSON · HTML · RTF · …', onTap: _showOtherFormats),
              ],
            ),
            const SizedBox(height: 26),
            Row(children: [
              Expanded(child: _SectionHeader(title: tr(context, 'files.myFiles'), subtitle: '${_files.length} ${tr(context, 'files.filesInWorkspace')}')),
              IconButton(tooltip: tr(context, 'files.appFolder'), onPressed: () => _message(tr(context, 'files.appFolderInfo')), icon: const Icon(Icons.info_outline)),
            ]),
            const SizedBox(height: 10),
            TextField(
              onChanged: (value) => setState(() => _query = value),
              decoration: InputDecoration(prefixIcon: const Icon(Icons.search), hintText: tr(context, 'files.searchName')),
            ),
            const SizedBox(height: 10),
            if (_loading)
              const Padding(padding: EdgeInsets.all(36), child: Center(child: CircularProgressIndicator()))
            else if (filtered.isEmpty)
              _EmptyFiles(hasFiles: _files.isNotEmpty)
            else
              ...filtered.map((file) => _FileRow(
                file: file,
                onOpen: () => _open(file),
                onPreview: () => _preview(file),
                onEditText: WorkspaceService.canEditText(file) ? () => _editText(file) : null,
                onShare: () => _share(file),
                onCopyPath: () => _copyPath(file),
                onDelete: () => _delete(file),
              )),
            const SizedBox(height: 12),
            Text(tr(context, 'files.instructions'), style: const TextStyle(fontSize: 11, height: 1.45, color: Colors.grey)),
          ],
        ),
      ),
    );
  }

  Future<void> _showOtherFormats() async {
    const types = <String>['pdf', 'csv', 'json', 'html', 'rtf', 'xml', 'yaml', 'log', 'py', 'dart', 'sh', 'sql', 'zip', 'ini', 'conf', 'toml', 'env', 'properties', 'css', 'js', 'ts', 'java', 'c', 'h', 'cpp', 'rs', 'go'];
    final selected = await showModalBottomSheet<String>(
      context: context,
      builder: (context) => SafeArea(
        child: ListView(
          shrinkWrap: true,
          padding: const EdgeInsets.all(16),
          children: [
            Text(tr(context, 'files.create'), style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w700)),
            const SizedBox(height: 12),
            ...types.map((type) => ListTile(
              leading: const Icon(Icons.insert_drive_file_outlined),
              title: Text(_createTypeLabel(context, type)),
              trailing: Text('.$type', style: const TextStyle(color: Colors.grey)),
              onTap: () => Navigator.pop(context, type),
            )),
            const Divider(),
            ListTile(leading: const Icon(Icons.extension_outlined), title: Text(tr(context, 'files.custom')), subtitle: Text(tr(context, 'files.customHint')), onTap: () => Navigator.pop(context, '__custom__')),
          ],
        ),
      ),
    );
    if (selected == '__custom__') {
      await _createCustom();
    } else if (selected != null) {
      await _create(selected);
    }
  }

  String _createTypeLabel(BuildContext context, String type) {
    const translatedTypes = <String, String>{
      'txt': 'files.type.text',
      'log': 'files.type.log',
      'zip': 'files.type.archive',
      'pdf': 'files.type.pdf',
      'ini': 'files.type.ini',
      'conf': 'files.type.conf',
      'env': 'files.type.env',
      'csv': 'files.type.table',
      'toml': 'files.type.toml',
    };
    final key = translatedTypes[type];
    if (key != null) return '${tr(context, key)} · ${type.toUpperCase()}';
    return WorkspaceService.supportedCreateTypes[type] ?? type.toUpperCase();
  }

  Future<void> _createCustom() async {
    final name = TextEditingController(text: tr(context, 'files.defaultFile'));
    final ext = TextEditingController(text: 'txt');
    final result = await showDialog<(String, String)>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text(tr(context, 'files.emptyTitle')),
        content: Column(mainAxisSize: MainAxisSize.min, children: [
          TextField(controller: name, autofocus: true, decoration: InputDecoration(labelText: tr(context, 'files.fileName'))),
          const SizedBox(height: 8),
          TextField(controller: ext, decoration: InputDecoration(labelText: tr(context, 'files.extension'), hintText: tr(context, 'files.extensionExample'))),
          const SizedBox(height: 8),
          Text(tr(context, 'files.unknownHint'), style: const TextStyle(fontSize: 11)),
        ]),
        actions: [
          TextButton(onPressed: () => Navigator.pop(context), child: Text(tr(context, 'files.cancel'))),
          FilledButton(onPressed: () => Navigator.pop(context, (name.text.trim(), ext.text.trim())), child: Text(tr(context, 'files.createButton'))),
        ],
      ),
    );
    name.dispose();
    ext.dispose();
    if (result == null) return;
    try {
      final file = await WorkspaceService.createEmptyFile(name: result.$1, extension: result.$2);
      await _reload();
      if (WorkspaceService.canEditText(file)) {
        await _editText(file);
      } else {
        _message(tr(context, 'files.emptyCreated').replaceAll('{name}', p.basename(file.path)));
      }
    } catch (error) {
      _message(tr(context, 'files.createError').replaceAll('{error}', '$error'), error: true);
    }
  }
}

class _SectionHeader extends StatelessWidget {
  final String title;
  final String subtitle;
  const _SectionHeader({required this.title, required this.subtitle});
  @override
  Widget build(BuildContext context) => Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
    Text(title, style: Theme.of(context).textTheme.titleMedium?.copyWith(fontSize: 16)),
    const SizedBox(height: 3),
    Text(subtitle, style: Theme.of(context).textTheme.bodySmall),
  ]);
}

class _ActionTile extends StatelessWidget {
  final IconData icon;
  final String title;
  final String subtitle;
  final VoidCallback onTap;
  const _ActionTile({required this.icon, required this.title, required this.subtitle, required this.onTap});
  @override
  Widget build(BuildContext context) => Material(
    color: Theme.of(context).colorScheme.surfaceContainerHighest,
    borderRadius: BorderRadius.circular(12),
    child: InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(12),
      child: Padding(
        padding: const EdgeInsets.all(13),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, mainAxisAlignment: MainAxisAlignment.center, children: [
          Icon(icon, size: 23, color: Theme.of(context).colorScheme.primary),
          const Spacer(),
          Text(title, style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w700), maxLines: 1, overflow: TextOverflow.ellipsis),
          const SizedBox(height: 3),
          Text(subtitle, style: Theme.of(context).textTheme.bodySmall?.copyWith(fontSize: 10), maxLines: 1, overflow: TextOverflow.ellipsis),
        ]),
      ),
    ),
  );
}

class _FileRow extends StatelessWidget {
  final File file;
  final VoidCallback onOpen;
  final VoidCallback onPreview;
  final VoidCallback? onEditText;
  final VoidCallback onShare;
  final VoidCallback onCopyPath;
  final VoidCallback onDelete;
  const _FileRow({required this.file, required this.onOpen, required this.onPreview, required this.onEditText, required this.onShare, required this.onCopyPath, required this.onDelete});

  IconData get _icon {
    final ext = p.extension(file.path).toLowerCase();
    if (['.docx', '.doc', '.odt', '.rtf'].contains(ext)) return Icons.description_outlined;
    if (['.xlsx', '.xls', '.csv', '.ods'].contains(ext)) return Icons.table_chart_outlined;
    if (['.pptx', '.ppt', '.odp'].contains(ext)) return Icons.slideshow_outlined;
    if (['.png', '.jpg', '.jpeg', '.gif', '.webp', '.svg'].contains(ext)) return Icons.image_outlined;
    if (['.zip', '.7z', '.rar', '.tar', '.gz'].contains(ext)) return Icons.folder_zip_outlined;
    if (['.md', '.txt', '.log', '.json', '.yaml', '.yml', '.xml', '.html'].contains(ext)) return Icons.text_snippet_outlined;
    if (['.dart', '.py', '.js', '.ts', '.sh', '.sql', '.c', '.cpp', '.rs'].contains(ext)) return Icons.code;
    if (ext == '.pdf') return Icons.picture_as_pdf_outlined;
    return Icons.insert_drive_file_outlined;
  }

  String _size(int bytes) {
    if (bytes < 1024) return '$bytes B';
    if (bytes < 1024 * 1024) return '${(bytes / 1024).toStringAsFixed(1)} KB';
    if (bytes < 1024 * 1024 * 1024) return '${(bytes / (1024 * 1024)).toStringAsFixed(1)} MB';
    return '${(bytes / (1024 * 1024 * 1024)).toStringAsFixed(2)} GB';
  }

  @override
  Widget build(BuildContext context) {
    final name = p.basename(file.path);
    final size = file.existsSync() ? file.lengthSync() : 0;
    final modified = file.existsSync() ? file.lastModifiedSync() : DateTime.now();
    return Card(
      child: ListTile(
        onTap: () {
          if (onEditText != null) {
            onEditText!.call();
          } else {
            onOpen();
          }
        },
        leading: Container(
          width: 42, height: 42,
          decoration: BoxDecoration(color: Theme.of(context).colorScheme.primary.withValues(alpha: 0.12), borderRadius: BorderRadius.circular(10)),
          child: Icon(_icon, color: Theme.of(context).colorScheme.primary),
        ),
        title: Text(name, maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontWeight: FontWeight.w600, fontSize: 13)),
        subtitle: Text('${_size(size)} · ${modifiedAtLabel(context, modified)}', style: Theme.of(context).textTheme.bodySmall),
        trailing: PopupMenuButton<String>(
          tooltip: tr(context, 'card.actions'),
          onSelected: (value) => switch (value) {
            'open' => onOpen(),
            'preview' => onPreview(),
            'edit' => onEditText?.call(),
            'share' => onShare(),
            'path' => onCopyPath(),
            'delete' => onDelete(),
            _ => null,
          },
          itemBuilder: (context) => [
            PopupMenuItem(value: 'open', child: ListTile(dense: true, leading: const Icon(Icons.edit_document), title: Text(WorkspaceService.isOfficeDocument(file) ? tr(context, 'files.editOffice') : tr(context, 'files.openExternal')))),
            if (WorkspaceService.isOfficeDocument(file)) PopupMenuItem(value: 'preview', child: ListTile(dense: true, leading: const Icon(Icons.visibility_outlined), title: Text(tr(context, 'files.preview')))),
            if (onEditText != null) PopupMenuItem(value: 'edit', child: ListTile(dense: true, leading: const Icon(Icons.edit_outlined), title: Text(tr(context, 'files.edit')))),
            PopupMenuItem(value: 'share', child: ListTile(dense: true, leading: const Icon(Icons.share_outlined), title: Text(tr(context, 'files.share')))),
            PopupMenuItem(value: 'path', child: ListTile(dense: true, leading: const Icon(Icons.copy), title: Text(tr(context, 'files.copyPath')))),
            PopupMenuItem(value: 'delete', child: ListTile(dense: true, leading: const Icon(Icons.delete_outline), title: Text(tr(context, 'files.delete')))),
          ],
        ),
      ),
    );
  }
}

class _EmptyFiles extends StatelessWidget {
  final bool hasFiles;
  const _EmptyFiles({required this.hasFiles});
  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.symmetric(vertical: 38),
    child: Column(children: [
      Icon(Icons.folder_open_outlined, size: 42, color: Theme.of(context).disabledColor),
      const SizedBox(height: 10),
      Text(hasFiles ? tr(context, 'files.notFound') : tr(context, 'files.noFiles'), style: Theme.of(context).textTheme.titleMedium),
      const SizedBox(height: 4),
      Text(hasFiles ? tr(context, 'files.trySearch') : tr(context, 'files.createOrOpen'), style: Theme.of(context).textTheme.bodySmall),
    ]),
  );
}
