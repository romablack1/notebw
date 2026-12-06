import 'dart:convert';

import 'package:flutter_quill/flutter_quill.dart';
import 'package:markdown/markdown.dart' as md;
import 'package:markdown_quill/markdown_quill.dart';

import 'note.dart';

/// Builds a Quill document without failing for a brand-new empty note.
///
/// Rich Delta remains the highest-fidelity source. Portable Markdown is used
/// when Delta is absent or damaged. An empty note always gets Quill's valid
/// one-newline document instead of an empty Delta, which can leave the editor
/// surface mounted without an editable text line.
Document documentForNote(Note note) {
  final rawDelta = note.richTextDelta?.trim();
  if (rawDelta != null && rawDelta.isNotEmpty) {
    try {
      final decoded = jsonDecode(rawDelta);
      if (decoded is List && decoded.isNotEmpty) {
        return Document.fromJson(decoded);
      }
    } catch (_) {
      // Continue with the portable Markdown body.
    }
  }

  if (note.content.trim().isEmpty) {
    return Document.fromJson(const [ {'insert': '\n'} ]);
  }

  final markdownDelta = MarkdownToDelta(
    markdownDocument: md.Document(
      encodeHtml: false,
      extensionSet: md.ExtensionSet.gitHubFlavored,
    ),
  ).convert(note.content);

  return Document.fromDelta(markdownDelta);
}
