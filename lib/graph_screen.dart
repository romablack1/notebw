import 'dart:io';
import 'dart:math';

import 'package:flutter/material.dart';

import 'app_localizations.dart';
import 'note.dart';
import 'storage.dart';

/// A pannable, zoomable knowledge canvas. Connections come from wiki links,
/// investigation membership, or explicit edges created directly on the canvas.
class GraphScreen extends StatefulWidget {
  final List<Note> notes;
  final String? currentNoteId;
  final ValueChanged<Note> onNoteSelected;
  final ValueChanged<Note>? onNoteMoved;
  final Future<void> Function(Note source, Note target)? onConnect;
  final Future<void> Function(Note source, Note target)? onRemoveRelation;

  const GraphScreen({
    super.key,
    required this.notes,
    this.currentNoteId,
    required this.onNoteSelected,
    this.onNoteMoved,
    this.onConnect,
    this.onRemoveRelation,
  });

  @override
  State<GraphScreen> createState() => _GraphScreenState();
}

class _GraphScreenState extends State<GraphScreen> {
  static const double _boardWidth = 1600;
  static const double _boardHeight = 1100;
  static const double _nodeWidth = 220;
  static const double _nodeHeight = 92;
  final TransformationController _transform = TransformationController();
  final Map<String, Offset> _positions = {};
  String? _draggingId;
  String? _connectionSourceId;
  bool _connectionMode = false;

  @override
  void initState() {
    super.initState();
    _layout();
  }

  @override
  void didUpdateWidget(GraphScreen oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.notes.map((n) => n.id).join('|') != widget.notes.map((n) => n.id).join('|')) {
      _layout();
    }
  }

  @override
  void dispose() {
    _transform.dispose();
    super.dispose();
  }

  void _layout() {
    final count = widget.notes.length;
    if (count == 0) {
      _positions.clear();
      return;
    }
    final radiusX = min(_boardWidth * .38, 600.0);
    final radiusY = min(_boardHeight * .34, 390.0);
    for (var i = 0; i < count; i++) {
      final note = widget.notes[i];
      if (note.canvasX != null && note.canvasY != null) {
        _positions[note.id] = Offset(
          (note.canvasX!.clamp(0.03, .97).toDouble() * _boardWidth),
          (note.canvasY!.clamp(0.05, .95).toDouble() * _boardHeight),
        );
      } else {
        final angle = (i / count) * 2 * pi - pi / 2;
        _positions[note.id] = Offset(
          _boardWidth / 2 + radiusX * cos(angle),
          _boardHeight / 2 + radiusY * sin(angle),
        );
      }
    }
    if (mounted) setState(() {});
  }

  void _move(Note note, Offset delta) {
    final current = _positions[note.id];
    if (current == null) return;
    setState(() {
      _positions[note.id] = Offset(
        (current.dx + delta.dx).clamp(_nodeWidth / 2, _boardWidth - _nodeWidth / 2).toDouble(),
        (current.dy + delta.dy).clamp(_nodeHeight / 2, _boardHeight - _nodeHeight / 2).toDouble(),
      );
    });
  }

  Future<void> _storePosition(Note note) async {
    final position = _positions[note.id];
    if (position == null) return;
    note.canvasX = position.dx / _boardWidth;
    note.canvasY = position.dy / _boardHeight;
    note.modified = DateTime.now();
    await StorageService.saveNote(note);
    widget.onNoteMoved?.call(note);
  }

  Future<void> _resetLayout() async {
    for (final note in widget.notes) {
      note.canvasX = null;
      note.canvasY = null;
    }
    _layout();
    await StorageService.saveNotes(widget.notes);
    _transform.value = Matrix4.identity();
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Column(children: [
      Padding(
        padding: const EdgeInsets.fromLTRB(16, 10, 12, 10),
        child: Row(children: [
          const Icon(Icons.hub_outlined, size: 19),
          const SizedBox(width: 9),
          Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(tr(context, 'graph.title'), style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w700)),
            Text(
              _connectionMode
                  ? (_connectionSourceId == null ? tr(context, 'graph.mode.first') : tr(context, 'graph.mode.second'))
                  : tr(context, 'graph.mode.canvas'),
              style: TextStyle(fontSize: 10, color: theme.textTheme.bodySmall?.color),
            ),
          ])),
          IconButton.filledTonal(
            tooltip: tr(context, _connectionMode ? 'graph.cancelConnect' : 'graph.createConnect'),
            onPressed: () => setState(() {
              _connectionMode = !_connectionMode;
              _connectionSourceId = null;
            }),
            icon: Icon(_connectionMode ? Icons.link_off : Icons.add_link, size: 19),
          ),
          IconButton(tooltip: tr(context, 'graph.reset'), onPressed: _resetLayout, icon: const Icon(Icons.restart_alt, size: 19)),
        ]),
      ),
      const Divider(height: 1),
      Expanded(child: widget.notes.isEmpty
          ? Center(child: Text(tr(context, 'graph.empty'), textAlign: TextAlign.center, style: TextStyle(color: theme.textTheme.bodySmall?.color)))
          : InteractiveViewer(
              transformationController: _transform,
              constrained: false,
              minScale: .25,
              maxScale: 2.5,
              boundaryMargin: const EdgeInsets.all(500),
              child: SizedBox(
                width: _boardWidth,
                height: _boardHeight,
                child: Stack(children: [
                  Positioned.fill(child: CustomPaint(painter: _ConnectionPainter(notes: widget.notes, positions: _positions, currentId: widget.currentNoteId))),
                  Positioned.fill(
                    child: GestureDetector(
                      behavior: HitTestBehavior.translucent,
                      onTapUp: (details) => _handleRelationLineTap(details.localPosition),
                      child: const SizedBox.expand(),
                    ),
                  ),
                  for (final note in widget.notes)
                    _node(note),
                ]),
              ),
            )),
      Padding(
        padding: const EdgeInsets.fromLTRB(12, 6, 12, 6),
        child: Row(children: [
          Icon(Icons.touch_app_outlined, size: 14, color: theme.textTheme.bodySmall?.color),
          const SizedBox(width: 6),
          Expanded(child: Text(_connectionMode ? tr(context, 'graph.mode.hintFirst') : tr(context, 'graph.mode.canvas'), style: TextStyle(fontSize: 10, color: theme.textTheme.bodySmall?.color))),
          Text('${widget.notes.length} ${tr(context, 'graph.nodes')}', style: TextStyle(fontSize: 10, color: theme.textTheme.bodySmall?.color)),
        ]),
      ),
    ]);
  }

  double _distanceToSegment(Offset point, Offset start, Offset end) {
    final delta = end - start;
    final lengthSquared = delta.dx * delta.dx + delta.dy * delta.dy;
    if (lengthSquared <= 0.0001) return (point - start).distance;
    final relative = point - start;
    final projection = ((relative.dx * delta.dx + relative.dy * delta.dy) / lengthSquared)
        .clamp(0.0, 1.0).toDouble();
    final nearest = start + delta * projection;
    return (point - nearest).distance;
  }

  Future<void> _handleRelationLineTap(Offset point) async {
    final removeRelation = widget.onRemoveRelation;
    if (_connectionMode || removeRelation == null) return;

    Note? source;
    Note? target;
    NoteRelation? relation;
    var nearestDistance = 16.0;

    for (final candidate in widget.notes) {
      final start = _positions[candidate.id];
      if (start == null) continue;
      for (final edge in candidate.relations) {
        Note? linked;
        for (final possibleTarget in widget.notes) {
          if (possibleTarget.id == edge.targetId) {
            linked = possibleTarget;
            break;
          }
        }
        if (linked == null) continue;
        final end = _positions[linked.id];
        if (end == null) continue;
        final distance = _distanceToSegment(point, start, end);
        if (distance < nearestDistance) {
          nearestDistance = distance;
          source = candidate;
          target = linked;
          relation = edge;
        }
      }
    }

    if (source == null || target == null || relation == null) return;
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: Text(tr(context, 'graph.removeTitle')),
        content: Text(tr(context, 'graph.removeBody').replaceAll('{source}', source!.title).replaceAll('{target}', target!.title).replaceAll('{label}', relation!.label)),
        actions: [
          TextButton(onPressed: () => Navigator.pop(dialogContext, false), child: Text(tr(context, 'graph.cancel'))),
          FilledButton.icon(
            onPressed: () => Navigator.pop(dialogContext, true),
            icon: const Icon(Icons.link_off),
            label: Text(tr(context, 'graph.remove')),
          ),
        ],
      ),
    );
    if (confirmed == true && mounted) {
      await removeRelation(source!, target!);
    }
  }

  Future<void> _handleNodeTap(Note note) async {
    if (!_connectionMode) {
      widget.onNoteSelected(note);
      return;
    }
    final sourceId = _connectionSourceId;
    if (sourceId == null) {
      setState(() => _connectionSourceId = note.id);
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(tr(context, 'graph.firstSelected').replaceAll('{title}', note.title))),
      );
      return;
    }
    if (sourceId == note.id) {
      setState(() => _connectionSourceId = null);
      return;
    }
    Note? source;
    for (final item in widget.notes) {
      if (item.id == sourceId) {
        source = item;
        break;
      }
    }
    if (source == null) {
      setState(() => _connectionSourceId = null);
      return;
    }
    final callback = widget.onConnect;
    if (callback == null) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(tr(context, 'graph.unavailable'))),
      );
      return;
    }
    await callback(source, note);
    if (!mounted) return;
    setState(() {
      _connectionSourceId = null;
      _connectionMode = false;
    });
  }

  Widget _node(Note note) {
    final center = _positions[note.id] ?? const Offset(_boardWidth / 2, _boardHeight / 2);
    final selected = note.id == widget.currentNoteId || note.id == _connectionSourceId;
    final isDragging = note.id == _draggingId;
    final typeIcon = switch (note.type) {
      'case' => Icons.folder_special_outlined,
      'evidence' => Icons.inventory_2_outlined,
      'person' => Icons.person_outline,
      'asset' => Icons.devices_other_outlined,
      'event' => Icons.schedule_outlined,
      _ => Icons.article_outlined,
    };
    final typeColor = note.type == 'case' ? const Color(0xFF9B79E8) : note.type == 'evidence' ? const Color(0xFF4F9B8B) : const Color(0xFF668DB8);
    NoteAttachment? previewImage;
    for (final attachment in note.attachments) {
      if (attachment.mimeType.startsWith('image/')) {
        previewImage = attachment;
        break;
      }
    }
    return Positioned(
      left: center.dx - _nodeWidth / 2,
      top: center.dy - _nodeHeight / 2,
      width: _nodeWidth,
      height: _nodeHeight,
      child: GestureDetector(
        onTap: () => _handleNodeTap(note),
        onPanStart: _connectionMode ? null : (_) => setState(() => _draggingId = note.id),
        onPanUpdate: _connectionMode ? null : (details) => _move(note, details.delta),
        onPanEnd: _connectionMode ? null : (_) async {
          setState(() => _draggingId = null);
          await _storePosition(note);
        },
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 100),
          padding: const EdgeInsets.all(10),
          decoration: BoxDecoration(
            color: Theme.of(context).colorScheme.surface,
            borderRadius: BorderRadius.circular(12),
            border: Border.all(color: selected || isDragging ? typeColor : Theme.of(context).dividerColor, width: selected || isDragging ? 2 : 1),
            boxShadow: isDragging ? [BoxShadow(color: Colors.black.withOpacity(.22), blurRadius: 18, offset: const Offset(0, 7))] : null,
          ),
          child: Row(children: [
            if (previewImage != null)
              FutureBuilder<File>(
                future: StorageService.attachmentFile(previewImage.storedName),
                builder: (context, snapshot) => ClipRRect(
                  borderRadius: BorderRadius.circular(8),
                  child: SizedBox(
                    width: 48,
                    height: 58,
                    child: snapshot.hasData
                        ? Image.file(snapshot.data!, fit: BoxFit.cover, errorBuilder: (_, __, ___) => Container(color: typeColor.withOpacity(.12), child: Icon(Icons.broken_image_outlined, color: typeColor)))
                        : Container(color: typeColor.withOpacity(.12), child: Icon(Icons.image_outlined, color: typeColor)),
                  ),
                ),
              )
            else
              Container(width: 33, height: 33, decoration: BoxDecoration(color: typeColor.withOpacity(.15), borderRadius: BorderRadius.circular(9)), child: Icon(typeIcon, color: typeColor, size: 18)),
            const SizedBox(width: 9),
            Expanded(child: Column(mainAxisAlignment: MainAxisAlignment.center, crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(note.title.isEmpty ? tr(context, 'home.noTitle') : localizedDefaultTitle(Localizations.localeOf(context).languageCode, note.type, note.title), maxLines: 2, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w700)),
              const SizedBox(height: 3),
              Text('${tr(context, 'type.${note.type}')} · ${note.wikiLinks.length + note.relations.length} ${tr(context, 'graph.links')} · ${note.attachments.length} ${tr(context, 'graph.files')}', maxLines: 2, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 9, color: Theme.of(context).textTheme.bodySmall?.color)),
            ])),
            Icon(Icons.drag_indicator, size: 15, color: Theme.of(context).disabledColor),
          ]),
        ),
      ),
    );
  }
}

class _ConnectionPainter extends CustomPainter {
  final List<Note> notes;
  final Map<String, Offset> positions;
  final String? currentId;
  const _ConnectionPainter({required this.notes, required this.positions, this.currentId});

  @override
  void paint(Canvas canvas, Size size) {
    final byTitle = <String, Note>{for (final n in notes) n.title.toLowerCase(): n};
    final byId = <String, Note>{for (final n in notes) n.id: n};
    final drawn = <String>{};
    for (final note in notes) {
      final from = positions[note.id];
      if (from == null) continue;
      for (final link in note.wikiLinks) {
        final target = byTitle[link.toLowerCase()];
        if (target == null) continue;
        final to = positions[target.id];
        if (to == null) continue;
        final key = '${note.id}->${target.id}';
        if (!drawn.add(key)) continue;
        final active = note.id == currentId || target.id == currentId;
        final paint = Paint()
          ..color = active ? const Color(0xFF9B79E8).withOpacity(.9) : const Color(0xFF8A96A6).withOpacity(.55)
          ..strokeWidth = active ? 2.4 : 1.4
          ..style = PaintingStyle.stroke;
        canvas.drawLine(from, to, paint);
        final direction = to - from;
        final angle = atan2(direction.dy, direction.dx);
        const arrow = 9.0;
        final p1 = to - Offset(cos(angle - .45) * arrow, sin(angle - .45) * arrow);
        final p2 = to - Offset(cos(angle + .45) * arrow, sin(angle + .45) * arrow);
        canvas.drawLine(to, p1, paint);
        canvas.drawLine(to, p2, paint);
      }
    }

    // Explicit relations are created by selecting two nodes on the canvas.
    for (final note in notes) {
      final from = positions[note.id];
      if (from == null) continue;
      for (final relation in note.relations) {
        final target = byId[relation.targetId];
        if (target == null) continue;
        final to = positions[target.id];
        if (to == null) continue;
        final key = 'relation:${note.id}->${target.id}';
        if (!drawn.add(key)) continue;
        final paint = Paint()
          ..color = const Color(0xFFD49A52).withValues(alpha: .9)
          ..strokeWidth = note.id == currentId || target.id == currentId ? 2.8 : 2.0
          ..style = PaintingStyle.stroke;
        canvas.drawLine(from, to, paint);
        final direction = to - from;
        final angle = atan2(direction.dy, direction.dx);
        const arrow = 10.0;
        final p1 = to - Offset(cos(angle - .45) * arrow, sin(angle - .45) * arrow);
        final p2 = to - Offset(cos(angle + .45) * arrow, sin(angle + .45) * arrow);
        canvas.drawLine(to, p1, paint);
        canvas.drawLine(to, p2, paint);
        final midpoint = Offset((from.dx + to.dx) / 2, (from.dy + to.dy) / 2);
        final textPainter = TextPainter(
          text: TextSpan(text: relation.label, style: const TextStyle(color: Color(0xFFD49A52), fontSize: 11, fontWeight: FontWeight.w700)),
          textDirection: TextDirection.ltr,
        )..layout(maxWidth: 140);
        textPainter.paint(canvas, midpoint + const Offset(5, -15));
      }
    }

    // Investigation membership is also a first-class edge. A material that
    // has caseId points to its parent case even if it has no wiki-link text.
    for (final note in notes) {
      final parentId = note.caseId;
      if (parentId == null) continue;
      final parent = byId[parentId];
      if (parent == null) continue;
      final from = positions[note.id];
      final to = positions[parent.id];
      if (from == null || to == null) continue;
      final key = 'case:${note.id}->${parent.id}';
      if (!drawn.add(key)) continue;
      final paint = Paint()
        ..color = const Color(0xFF4F9B8B).withValues(alpha: .82)
        ..strokeWidth = note.id == currentId || parent.id == currentId ? 2.6 : 1.8
        ..style = PaintingStyle.stroke;
      canvas.drawLine(from, to, paint);
      final direction = to - from;
      final angle = atan2(direction.dy, direction.dx);
      const arrow = 9.0;
      final p1 = to - Offset(cos(angle - .45) * arrow, sin(angle - .45) * arrow);
      final p2 = to - Offset(cos(angle + .45) * arrow, sin(angle + .45) * arrow);
      canvas.drawLine(to, p1, paint);
      canvas.drawLine(to, p2, paint);
    }
  }

  @override
  bool shouldRepaint(_ConnectionPainter old) => true;
}
