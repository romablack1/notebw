/// Utilities for creating real Flutter Quill checklist documents.
///
/// Each task is terminated by a newline carrying the `unchecked` list
/// attribute. Quill renders that block as an interactive checkbox.
List<String> normalizeChecklistTasks(String source) {
  final tasks = source
      .split(RegExp(r'\r?\n'))
      .map((task) => task.trim())
      .where((task) => task.isNotEmpty)
      .toList();
  return tasks.isEmpty ? <String>[''] : tasks;
}

List<Map<String, dynamic>> buildChecklistDelta(Iterable<String> sourceTasks) {
  final tasks = sourceTasks.map((task) => task.trim()).toList();
  if (tasks.isEmpty) tasks.add('');
  final operations = <Map<String, dynamic>>[];
  for (final task in tasks) {
    if (task.isNotEmpty) operations.add({'insert': task});
    operations.add({
      'insert': '\n',
      'attributes': {'list': 'unchecked'},
    });
  }
  return operations;
}

String buildChecklistMarkdown(Iterable<String> sourceTasks) {
  final tasks = sourceTasks.toList();
  if (tasks.isEmpty) return '- [ ] ';
  return tasks.map((task) => '- [ ] $task').join('\n');
}
