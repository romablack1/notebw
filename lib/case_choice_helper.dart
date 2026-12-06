import 'note.dart';

/// Returns one selectable case per normalized title.
///
/// Duplicate records are not deleted or modified. If the current note is
/// already linked to one of the duplicates, that exact case remains the
/// selectable representative. Otherwise the oldest record is selected as
/// the stable representative so the dropdown does not jump between entries.
List<Note> uniqueCasesByTitle(
  Iterable<Note> cases, {
  String? preferredId,
}) {
  final groups = <String, List<Note>>{};

  for (final note in cases) {
    if (note.type != 'case' || note.deletedAt != null) continue;

    final normalizedTitle = note.title
        .trim()
        .replaceAll(RegExp(r'\s+'), ' ')
        .toLowerCase();
    // Untitled cases are kept separate; unrelated empty titles must not merge.
    final key = normalizedTitle.isEmpty ? '__untitled__:${note.id}' : normalizedTitle;
    groups.putIfAbsent(key, () => <Note>[]).add(note);
  }

  final result = <Note>[];
  for (final group in groups.values) {
    Note selected;
    final preferred = group.where((note) => note.id == preferredId).toList();
    if (preferred.isNotEmpty) {
      selected = preferred.first;
    } else {
      group.sort((a, b) {
        final byCreated = a.created.compareTo(b.created);
        return byCreated != 0 ? byCreated : a.id.compareTo(b.id);
      });
      selected = group.first;
    }
    result.add(selected);
  }

  result.sort((a, b) {
    final byTitle = a.title.trim().toLowerCase().compareTo(b.title.trim().toLowerCase());
    if (byTitle != 0) return byTitle;
    return a.created.compareTo(b.created);
  });
  return result;
}

String formatCaseCreatedDate(
  DateTime created, {
  String languageCode = 'ru',
}) {
  final local = created.toLocal();
  final day = local.day.toString().padLeft(2, '0');
  final month = local.month.toString().padLeft(2, '0');
  return switch (languageCode) {
    'en' => '$month/$day/${local.year}',
    'zh' || 'ja' => '${local.year}/$month/$day',
    'ko' => '${local.year}.$month.$day',
    _ => '$day.$month.${local.year}',
  };
}
