import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import 'app_localizations.dart';
import 'extra_localizations.dart';
import 'file_service.dart';
import 'locale_controller.dart';
import 'theme_controller.dart';
import 'note.dart';
import 'storage.dart';
import 'sync_service.dart';
import 'workspace_service.dart';
import 'theme.dart';

class SettingsScreen extends StatefulWidget {
  final List<Note> notes;
  final Map<String, String> settings;
  final VoidCallback onDataChanged;
  final bool embedded;
  const SettingsScreen({
    super.key,
    required this.notes,
    required this.settings,
    required this.onDataChanged,
    this.embedded = false,
  });

  @override
  State<SettingsScreen> createState() => _SettingsScreenState();
}

class _SettingsScreenState extends State<SettingsScreen> {
  late String _theme;
  late String _language;
  bool _busy = false;
  SyncHostInfo? _host;
  final _addressCtrl = TextEditingController();
  final _tokenCtrl = TextEditingController();

  @override
  void initState() {
    super.initState();
    _theme = widget.settings['theme'] ?? 'dark';
    _language = widget.settings['language'] ?? 'ru';
  }

  @override
  void dispose() {
    if (_host != null) unawaited(SyncService.stopHost());
    _addressCtrl.dispose();
    _tokenCtrl.dispose();
    super.dispose();
  }

  Future<void> _setTheme(String value) async {
    setState(() => _theme = value);
    final settings = await StorageService.loadSettings();
    settings['theme'] = value;
    await StorageService.saveSettings(settings);
    ThemeController.set(switch (value) {
      'light' => ThemeMode.light,
      'system' => ThemeMode.system,
      _ => ThemeMode.dark,
    });
  }

  Future<void> _setLanguage(String value) async {
    if (!noteBwSupportedLanguageCodes.contains(value)) return;
    setState(() => _language = value);
    final settings = await StorageService.loadSettings();
    settings['language'] = value;
    await StorageService.saveSettings(settings);
    LocaleController.setLanguage(value);
  }

  void _message(String value) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(value)));
  }

  Future<void> _startHosting() async {
    setState(() => _busy = true);
    try {
      final info = await SyncService.startHost();
      if (!mounted) {
        await SyncService.stopHost();
        return;
      }
      setState(() => _host = info);
      if (info.addresses.isEmpty) _message(tr(context, 'settings.hostNoIp'));
    } catch (e) {
      _message(
        tr(context, 'settings.hostStartError').replaceAll('{error}', '$e'),
      );
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _stopHosting() async {
    await SyncService.stopHost();
    if (mounted) setState(() => _host = null);
  }

  Future<void> _sync() async {
    setState(() => _busy = true);
    try {
      final result = await SyncService.syncWith(
        _addressCtrl.text.trim(),
        _tokenCtrl.text.trim(),
      );
      widget.onDataChanged();
      _message(
        tr(context, 'settings.syncDone')
            .replaceAll('{sent}', '${result.exported}')
            .replaceAll('{received}', '${result.imported}'),
      );
    } catch (e) {
      _message(tr(context, 'settings.syncError').replaceAll('{error}', '$e'));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _importOffice() async {
    setState(() => _busy = true);
    try {
      // Preserve the original Office package. Never flatten XLSX/DOCX/PPTX
      // into Markdown, because that discards their visual structure.
      final file = await WorkspaceService.pickAndStoreAnyFile();
      if (file == null) return;
      final name = file.uri.pathSegments.isEmpty
          ? file.path
          : file.uri.pathSegments.last;
      _message(tr(context, 'settings.officeAdded').replaceAll('{name}', name));
    } catch (e) {
      _message(
        tr(context, 'settings.officeAddError').replaceAll('{error}', '$e'),
      );
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _importBackup() async {
    setState(() => _busy = true);
    try {
      final notes = await FileService.importJsonBackup();
      if (notes == null) return;
      await StorageService.mergeNotes(notes);
      widget.onDataChanged();
      _message(
        tr(
          context,
          'settings.restoreMerged',
        ).replaceAll('{count}', '${notes.length}'),
      );
    } catch (e) {
      _message(
        tr(context, 'settings.restoreError').replaceAll('{error}', '$e'),
      );
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final dark = Theme.of(context).brightness == Brightness.dark;
    return Scaffold(
      appBar: widget.embedded
          ? null
          : AppBar(title: Text(tr(context, 'settings.title'))),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          _section(tr(context, 'settings.appearance')),
          Card(
            child: Column(
              children: [
                RadioListTile<String>(
                  value: 'dark',
                  groupValue: _theme,
                  title: Text(tr(context, 'settings.theme.dark')),
                  onChanged: (v) => _setTheme(v!),
                ),
                RadioListTile<String>(
                  value: 'light',
                  groupValue: _theme,
                  title: Text(tr(context, 'settings.theme.light')),
                  onChanged: (v) => _setTheme(v!),
                ),
                RadioListTile<String>(
                  value: 'system',
                  groupValue: _theme,
                  title: Text(tr(context, 'settings.theme.system')),
                  onChanged: (v) => _setTheme(v!),
                ),
              ],
            ),
          ),
          const SizedBox(height: 18),
          _section(tr(context, 'settings.language')),
          Card(
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    tr(context, 'settings.languageHint'),
                    style: TextStyle(
                      fontSize: 12,
                      color: Theme.of(context).textTheme.bodySmall?.color,
                    ),
                  ),
                  const SizedBox(height: 8),
                  DropdownButtonFormField<String>(
                    value: _language,
                    isExpanded: true,
                    decoration: const InputDecoration(
                      isDense: true,
                      border: OutlineInputBorder(),
                    ),
                    items: noteBwLanguageOptions.map((code) =>
                      DropdownMenuItem<String>(
                        value: code,
                        child: Text(noteBwLanguageNames[code] ?? code),
                      ),
                    ).toList(growable: false),
                    onChanged: _busy
                        ? null
                        : (value) {
                            if (value != null) _setLanguage(value);
                          },
                  ),
                ],
              ),
            ),
          ),
          const SizedBox(height: 22),
          _section(tr(context, 'settings.dataFiles')),
          Card(
            child: Column(
              children: [
                _action(
                  Icons.file_open_outlined,
                  tr(context, 'settings.addOffice'),
                  tr(context, 'settings.addOfficeHint'),
                  _importOffice,
                ),
                const Divider(height: 1),
                _action(
                  Icons.backup_outlined,
                  tr(context, 'settings.jsonBackup'),
                  tr(context, 'settings.jsonBackupHint'),
                  () async {
                    try {
                      await FileService.exportJsonBackup(widget.notes);
                    } catch (e) {
                      _message(
                        tr(
                          context,
                          'settings.exportError',
                        ).replaceAll('{error}', '$e'),
                      );
                    }
                  },
                ),
                const Divider(height: 1),
                _action(
                  Icons.archive_outlined,
                  tr(context, 'settings.fullBackup'),
                  tr(context, 'settings.fullBackupHint'),
                  () async {
                    try {
                      await FileService.exportFullBackup(widget.notes);
                    } catch (e) {
                      _message(
                        tr(
                          context,
                          'settings.archiveError',
                        ).replaceAll('{error}', '$e'),
                      );
                    }
                  },
                ),
                const Divider(height: 1),
                _action(
                  Icons.unarchive_outlined,
                  tr(context, 'settings.restoreFull'),
                  tr(context, 'settings.restoreFullHint'),
                  () async {
                    setState(() => _busy = true);
                    try {
                      final result = await FileService.importFullBackup();
                      if (result == null) return;
                      widget.onDataChanged();
                      _message(
                        tr(context, 'settings.restoreDone')
                            .replaceAll('{new}', '${result.newNotes}')
                            .replaceAll(
                              '{attachments}',
                              '${result.attachmentsRestored}',
                            )
                            .replaceAll(
                              '{files}',
                              '${result.workspaceFilesRestored}',
                            ),
                      );
                    } catch (e) {
                      _message(
                        tr(
                          context,
                          'settings.restoreArchiveError',
                        ).replaceAll('{error}', '$e'),
                      );
                    } finally {
                      if (mounted) setState(() => _busy = false);
                    }
                  },
                ),
                const Divider(height: 1),
                _action(
                  Icons.restore_outlined,
                  tr(context, 'settings.restoreJson'),
                  tr(context, 'settings.restoreJsonHint'),
                  _importBackup,
                ),
                const Divider(height: 1),
                _action(
                  Icons.table_chart_outlined,
                  tr(context, 'settings.exportExcel'),
                  tr(context, 'settings.exportExcelHint'),
                  () async {
                    try {
                      await FileService.exportExcel(
                        widget.notes,
                        languageCode: Localizations.localeOf(context).languageCode,
                      );
                    } catch (e) {
                      _message(
                        tr(
                          context,
                          'settings.exportError',
                        ).replaceAll('{error}', '$e'),
                      );
                    }
                  },
                ),
              ],
            ),
          ),
          const SizedBox(height: 22),
          _section(tr(context, 'settings.sync')),
          Card(
            child: Padding(
              padding: const EdgeInsets.all(14),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    tr(context, 'settings.localSync'),
                    style: const TextStyle(fontWeight: FontWeight.w600),
                  ),
                  const SizedBox(height: 5),
                  Text(
                    tr(context, 'settings.localSyncHint'),
                    style: TextStyle(
                      color: Theme.of(context).textTheme.bodySmall?.color,
                      height: 1.4,
                    ),
                  ),
                  const SizedBox(height: 12),
                  if (_host == null)
                    FilledButton.icon(
                      onPressed: _busy ? null : _startHosting,
                      icon: const Icon(Icons.wifi_tethering),
                      label: Text(tr(context, 'settings.accept')),
                    )
                  else ...[
                    Row(
                      children: [
                        const Icon(
                          Icons.check_circle,
                          color: Colors.green,
                          size: 18,
                        ),
                        const SizedBox(width: 8),
                        Text(tr(context, 'settings.receiving')),
                      ],
                    ),
                    const SizedBox(height: 8),
                    for (final ip in _host!.addresses)
                      SelectableText(
                        '$ip:${_host!.port}',
                        style: const TextStyle(fontWeight: FontWeight.w600),
                      ),
                    const SizedBox(height: 8),
                    Text(
                      tr(context, 'settings.pairCode'),
                      style: const TextStyle(fontSize: 12),
                    ),
                    SelectableText(
                      _host!.token,
                      style: const TextStyle(
                        fontFamily: 'monospace',
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    Align(
                      alignment: Alignment.centerLeft,
                      child: Wrap(
                        spacing: 8,
                        children: [
                          TextButton.icon(
                            onPressed: () => Clipboard.setData(
                              ClipboardData(
                                text:
                                    '${_host!.addresses.isNotEmpty ? _host!.addresses.first : 'IP'}:${_host!.port}\n${_host!.token}',
                              ),
                            ),
                            icon: const Icon(Icons.copy),
                            label: Text(tr(context, 'settings.copy')),
                          ),
                          TextButton.icon(
                            onPressed: _stopHosting,
                            icon: const Icon(Icons.stop),
                            label: Text(tr(context, 'settings.stop')),
                          ),
                        ],
                      ),
                    ),
                  ],
                  const Divider(height: 24),
                  Text(
                    tr(context, 'settings.connect'),
                    style: const TextStyle(fontWeight: FontWeight.w600),
                  ),
                  const SizedBox(height: 8),
                  TextField(
                    controller: _addressCtrl,
                    decoration: InputDecoration(
                      labelText: tr(context, 'settings.address'),
                      hintText: '192.168.1.20:38641',
                    ),
                  ),
                  const SizedBox(height: 8),
                  TextField(
                    controller: _tokenCtrl,
                    decoration: InputDecoration(
                      labelText: tr(context, 'settings.pairCodeHint'),
                    ),
                    autocorrect: false,
                  ),
                  const SizedBox(height: 10),
                  FilledButton.icon(
                    onPressed: _busy ? null : _sync,
                    icon: const Icon(Icons.sync),
                    label: Text(
                      _busy
                          ? tr(context, 'settings.syncBusy')
                          : tr(context, 'settings.syncNow'),
                    ),
                  ),
                  const SizedBox(height: 8),
                  Text(
                    tr(context, 'settings.syncWarning'),
                    style: TextStyle(
                      fontSize: 11,
                      color: dark ? Colors.orange[200] : Colors.brown,
                      height: 1.35,
                    ),
                  ),
                ],
              ),
            ),
          ),
          const SizedBox(height: 22),
          _section(tr(context, 'settings.storage')),
          Card(
            child: Padding(
              padding: const EdgeInsets.all(14),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    tr(context, 'settings.localDb'),
                    style: const TextStyle(fontWeight: FontWeight.w600),
                  ),
                  const SizedBox(height: 5),
                  Text(
                    tr(context, 'settings.localDbHint'),
                    style: TextStyle(
                      color: Theme.of(context).textTheme.bodySmall?.color,
                      height: 1.4,
                    ),
                  ),
                  const SizedBox(height: 8),
                  SelectableText(
                    StorageService.rootDirectory.path,
                    style: const TextStyle(
                      fontSize: 11,
                      fontFamily: 'monospace',
                    ),
                  ),
                  const SizedBox(height: 10),
                  Text(
                    '${widget.notes.length} ${tr(context, 'settings.items')} · ${widget.notes.fold<int>(0, (sum, n) => sum + n.attachments.length)} ${tr(context, 'settings.attachments')}',
                    style: const TextStyle(fontSize: 12),
                  ),
                ],
              ),
            ),
          ),
          const SizedBox(height: 22),
          _section(tr(context, 'settings.about')),
          Card(
            child: Padding(
              padding: EdgeInsets.all(14),
              child: Text(
                tr(context, 'settings.aboutText'),
                style: TextStyle(height: 1.45),
              ),
            ),
          ),
          if (_busy)
            const Padding(
              padding: EdgeInsets.all(16),
              child: Center(child: CircularProgressIndicator()),
            ),
        ],
      ),
    );
  }

  Widget _section(String text) => Padding(
    padding: const EdgeInsets.only(left: 4, bottom: 8),
    child: Text(
      text,
      style: const TextStyle(
        fontSize: 10,
        fontWeight: FontWeight.w700,
        letterSpacing: 1.1,
        color: AppTheme.text2,
      ),
    ),
  );

  Widget _action(
    IconData icon,
    String title,
    String subtitle,
    VoidCallback onTap,
  ) => ListTile(
    leading: Icon(icon),
    title: Text(
      title,
      style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w600),
    ),
    subtitle: Text(subtitle, style: const TextStyle(fontSize: 11)),
    trailing: const Icon(Icons.chevron_right, size: 18),
    onTap: _busy ? null : onTap,
  );
}
