import 'package:flutter/foundation.dart';

/// One change of a release: the heading its line begins with, else its first
/// sentence, and what follows.
@immutable
class ReleaseChange {
  const ReleaseChange(this.title, [this.text = '']);

  final String title;
  final String text;

  // Enough of the text to say what it is about, in whole sentences.
  static const _short = 90;
  static const _long = 150;
  static final _sentence = RegExp(r'[^.!?]+(?:[.!?]+(?=\s|$)|[.!?])*\s*');

  /// The first words of [text], in whole sentences.
  String get lead {
    final lead = StringBuffer();
    for (final match in _sentence.allMatches(text)) {
      final sentence = match[0]!;
      if (lead.isNotEmpty && lead.length + sentence.length > _long) break;
      lead.write(sentence);
      if (lead.length > _short) break;
    }
    return lead.toString().trim();
  }

  bool get hasMore => lead.length < text.length;
}

typedef ReleaseSection = ({String? title, List<ReleaseChange> changes});

/// What a release says of itself, read from its text on the releases page.
@immutable
class ReleaseNotes {
  const ReleaseNotes(this.sections);

  factory ReleaseNotes.parse(String body) {
    final sections = <ReleaseSection>[];
    for (final raw in linesOf(body)) {
      final line = raw.trim();
      if (_section.firstMatch(line) case final match?) {
        sections.add((title: match[1]!.trim(), changes: []));
      } else if (_item.firstMatch(line) case final match?) {
        if (sections.isEmpty) sections.add((title: null, changes: []));
        sections.last.changes.add(_change(match[1]!));
      }
    }
    return ReleaseNotes([
      for (final section in sections)
        if (section.changes.isNotEmpty) section,
    ]);
  }

  final List<ReleaseSection> sections;

  int get count =>
      sections.fold(0, (sum, section) => sum + section.changes.length);

  /// What matters most, which the notes put first.
  List<ReleaseChange> get highlights =>
      sections.firstOrNull?.changes.take(3).toList() ?? const [];

  static final _whatsNew = RegExp(
    r"###?\s*What'?s\s*New\s*\n",
    caseSensitive: false,
  );
  static final _end = RegExp(r'\n---|\n###?\s*Downloads', caseSensitive: false);
  static final _section = RegExp(r'^#{1,3}\s*(.+)$');
  static final _item = RegExp(r'^[-*]\s+(.+)$');
  static final _heading = RegExp(r'^\*\*(.+?)(?::\*\*|\*\*:)\s*(.*)$');
  static final _firstSentence = RegExp(r'^(.+?[.!?])\s+(.+)$');
  static final _link = RegExp(r'\[([^\]]+)\]\([^)]*\)');
  static final _bold = RegExp(r'\*\*([^*]+)\*\*');
  // *Emphasis*, but not a lone asterisk such as in "2 * 3".
  static final _emphasis = RegExp(r'(?<![*\w])\*([^*\s][^*]*)\*(?![*\w])');
  static final _code = RegExp(r'`([^`]+)`');

  /// The written notes alone, after "What's New" and before the commit list
  /// and the downloads.
  static List<String> linesOf(String body) {
    var content = body;
    if (_whatsNew.firstMatch(content) case final match?) {
      content = content.substring(match.end);
    }
    if (_end.firstMatch(content) case final match?) {
      content = content.substring(0, match.start);
    }
    return content.split('\n');
  }

  /// [text] without its marks.
  static String plain(String text) => [_link, _bold, _emphasis, _code]
      .fold(
        text,
        (text, marks) => text.replaceAllMapped(marks, (match) => match[1]!),
      )
      .trim();

  static ReleaseChange _change(String line) {
    if (_heading.firstMatch(line) case final match?) {
      return ReleaseChange(plain(match[1]!), plain(match[2]!));
    }
    final text = plain(line);
    final match = _firstSentence.firstMatch(text);
    final title = match?[1] ?? text;
    return ReleaseChange(
      title.endsWith('.') ? title.substring(0, title.length - 1) : title,
      match?[2] ?? '',
    );
  }
}
