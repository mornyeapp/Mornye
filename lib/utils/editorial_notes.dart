import 'package:html/dom.dart';
import 'package:html/parser.dart' as html;

/// Editorial text is display-only. Never load embedded media or execute markup.
DocumentFragment parseEditorialNotes(String value) {
  final fragment = html.parseFragment(value);
  for (final element in fragment.querySelectorAll(
    'script, style, iframe, object, template',
  )) {
    element.remove();
  }
  return fragment;
}

const _breakingTags = {
  'p',
  'div',
  'br',
  'li',
  'ul',
  'ol',
  'blockquote',
  'tr',
  'h1',
  'h2',
  'h3',
};
final _anySpace = RegExp(r'\s+');

/// [value] as one plain line for a short preview: markup dropped, and
/// paragraphs, list items and line breaks kept apart by a space.
String editorialNotesLine(String value) {
  final buffer = StringBuffer();
  void visit(Node node) {
    if (node is Text) {
      buffer.write(node.data);
      return;
    }
    final breaks = node is Element && _breakingTags.contains(node.localName);
    if (breaks) buffer.write(' ');
    for (final child in node.nodes) {
      visit(child);
    }
    if (breaks) buffer.write(' ');
  }

  visit(parseEditorialNotes(value));
  return buffer.toString().replaceAll(_anySpace, ' ').trim();
}

String? albumDescriptionFromMetadata(Map<String, dynamic>? metadata) {
  final notes =
      metadata?['editorial_notes'] ??
      metadata?['editorialNotes'] ??
      metadata?['description'];
  final candidates = notes is Map
      ? [notes['standard'], notes['short']]
      : [notes];
  for (final candidate in candidates) {
    if (candidate is String &&
        (parseEditorialNotes(candidate).text ?? '').trim().isNotEmpty) {
      return candidate.trim();
    }
  }
  return null;
}
