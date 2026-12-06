import 'dart:io';

import 'package:flutter/material.dart';
import 'package:office_viewer/office_viewer.dart';

import 'app_localizations.dart';
import 'workspace_service.dart';

OfficeViewerStrings _officeStrings(BuildContext context) => OfficeViewerStrings(
  loading: tr(context, 'office.loading'),
  tryAgain: tr(context, 'office.tryAgain'),
  passwordTitle: tr(context, 'office.passwordTitle'),
  passwordLabel: tr(context, 'office.passwordLabel'),
  passwordWrong: tr(context, 'office.passwordWrong'),
  open: tr(context, 'office.open'),
  cancel: tr(context, 'office.cancel'),
  nextPartAction: tr(context, 'office.nextPart'),
  previousPartAction: tr(context, 'office.previousPart'),
  zoomInAction: tr(context, 'office.zoomIn'),
  zoomOutAction: tr(context, 'office.zoomOut'),
  copy: tr(context, 'office.copy'),
  selectAll: tr(context, 'office.selectAll'),
  copied: tr(context, 'office.copied'),
  search: tr(context, 'office.search'),
  searchNoResults: tr(context, 'office.searchNoResults'),
  searchPrevious: tr(context, 'office.searchPrevious'),
  searchNext: tr(context, 'office.searchNext'),
  searchClose: tr(context, 'office.searchClose'),
  outline: tr(context, 'office.outlineTitle'),
  outlineEmpty: tr(context, 'office.outlineEmpty'),
);

/// Structured, read-only Office viewer. Original bytes are never rewritten.
/// Editing is delegated to the installed office suite.
class OfficeDocumentScreen extends StatefulWidget {
  final File file;

  const OfficeDocumentScreen({super.key, required this.file});

  @override
  State<OfficeDocumentScreen> createState() => _OfficeDocumentScreenState();
}

class _OfficeDocumentScreenState extends State<OfficeDocumentScreen> {
  late final OfficeDocumentController _controller;
  bool _showSearch = false;

  @override
  void initState() {
    super.initState();
    _controller = OfficeDocumentController();
    _controller.load(DocumentSource.file(widget.file.path));
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  Future<void> _openForEditing() async {
    try {
      await WorkspaceService.openOfficeForEditing(widget.file);
    } catch (error) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(tr(context, 'office.externalOpenError').replaceAll('{error}', '$error')),
        ),
      );
    }
  }

  Future<void> _showOutline() async {
    await showModalBottomSheet<void>(
      context: context,
      showDragHandle: true,
      isScrollControlled: true,
      builder: (sheetContext) => SafeArea(
        child: SizedBox(
          height: MediaQuery.sizeOf(sheetContext).height * .72,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(18, 8, 18, 12),
                child: Text(
                  tr(sheetContext, 'office.outlineTitle'),
                  style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w800),
                ),
              ),
              Expanded(
                child: OfficeOutlineView(
                  controller: _controller,
                  strings: _officeStrings(sheetContext),
                  padding: const EdgeInsets.fromLTRB(8, 0, 8, 12),
                  onSelected: (_) => Navigator.of(sheetContext).pop(),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final name = widget.file.uri.pathSegments.isEmpty
        ? widget.file.path
        : widget.file.uri.pathSegments.last;

    return Scaffold(
      appBar: AppBar(
        title: Text(name, maxLines: 1, overflow: TextOverflow.ellipsis),
        actions: [
          IconButton(
            tooltip: tr(context, 'office.editTooltip'),
            onPressed: _openForEditing,
            icon: const Icon(Icons.edit_document),
          ),
          IconButton(
            tooltip: tr(context, 'office.searchTooltip'),
            onPressed: () => setState(() => _showSearch = !_showSearch),
            icon: Icon(_showSearch ? Icons.search_off : Icons.search),
          ),
          IconButton(
            tooltip: tr(context, 'office.outlineTooltip'),
            onPressed: _showOutline,
            icon: const Icon(Icons.toc),
          ),
          IconButton(
            tooltip: tr(context, 'office.zoomOut'),
            onPressed: _controller.zoomOut,
            icon: const Icon(Icons.zoom_out),
          ),
          IconButton(
            tooltip: tr(context, 'office.fitWidth'),
            onPressed: _controller.fitWidth,
            icon: const Icon(Icons.fit_screen),
          ),
          IconButton(
            tooltip: tr(context, 'office.zoomIn'),
            onPressed: _controller.zoomIn,
            icon: const Icon(Icons.zoom_in),
          ),
          PopupMenuButton<String>(
            tooltip: tr(context, 'office.moreActions'),
            onSelected: (value) {
              if (value == 'edit') _openForEditing();
              if (value == 'first') _controller.firstPart();
              if (value == 'last') _controller.lastPart();
            },
            itemBuilder: (_) => [
              PopupMenuItem(
                value: 'edit',
                child: ListTile(
                  leading: Icon(Icons.open_in_new),
                  title: Text(tr(context, 'office.editExternal')),
                ),
              ),
              PopupMenuDivider(),
              PopupMenuItem(
                value: 'first',
                child: ListTile(
                  leading: Icon(Icons.first_page),
                  title: Text(tr(context, 'office.firstPart')),
                ),
              ),
              PopupMenuItem(
                value: 'last',
                child: ListTile(
                  leading: Icon(Icons.last_page),
                  title: Text(tr(context, 'office.lastPart')),
                ),
              ),
            ],
          ),
          const SizedBox(width: 6),
        ],
      ),
      body: Column(
        children: [
          if (_showSearch)
            Padding(
              padding: const EdgeInsets.fromLTRB(12, 8, 12, 6),
              child: OfficeSearchBar(
                controller: _controller,
                strings: _officeStrings(context),
                onClose: () => setState(() => _showSearch = false),
              ),
            ),
          Expanded(
            child: OfficeDocumentView(
              controller: _controller,
              strings: _officeStrings(context),
              backgroundColor: Theme.of(context).brightness == Brightness.dark
                  ? const Color(0xFF202127)
                  : const Color(0xFFE9E9EC),
              onCopied: (text) {
                if (!mounted || text.isEmpty) return;
                ScaffoldMessenger.of(context).showSnackBar(
                  SnackBar(content: Text(tr(context, 'office.copied'))),
                );
              },
            ),
          ),
          ValueListenableBuilder<List<PartInfo>>(
            valueListenable: _controller.partsListenable,
            builder: (context, parts, _) {
              if (parts.length <= 1) return const SizedBox.shrink();
              return SizedBox(
                height: 118,
                child: DecoratedBox(
                  decoration: BoxDecoration(
                    border: Border(
                      top: BorderSide(color: Theme.of(context).dividerColor),
                    ),
                  ),
                  child: OfficeThumbnailStrip(
                    controller: _controller,
                    axis: Axis.horizontal,
                    thumbnailWidth: 112,
                    padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
                    spacing: 9,
                  ),
                ),
              );
            },
          ),
        ],
      ),
    );
  }
}
