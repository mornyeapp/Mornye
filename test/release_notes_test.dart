import 'package:flutter_test/flutter_test.dart';
import 'package:mornye/services/release_notes.dart';

void main() {
  const body = '''
# Title

## What's New

### Added

- **Radio**: Stations from your country. Save the ones you like. The rest is in Settings, where it waits for you until you need it, and it says more about each of them there.
- A *Style* pane, `URL` columns and 2 * 3 * 4. See the [guide](https://example.com).

### Empty

### Fixed

* Covers load again

---

<details>

### New Features

- **scope**: A commit subject

</details>

### Downloads
''';

  test('reads the sections with their changes', () {
    final notes = ReleaseNotes.parse(body);
    expect(notes.sections.map((section) => section.title), ['Added', 'Fixed']);
    expect(notes.count, 3);
    final [radio, style] = notes.sections.first.changes;
    expect(radio.title, 'Radio');
    expect(radio.text, startsWith('Stations from your country.'));
    // Emphasis and code marks go, a lone asterisk stays.
    expect(style.title, 'A Style pane, URL columns and 2 * 3 * 4');
    expect(style.text, 'See the guide.');
    expect(notes.sections.last.changes.single.title, 'Covers load again');
    expect(notes.sections.last.changes.single.hasMore, isFalse);
  });

  test('begins with whole sentences', () {
    final radio = ReleaseNotes.parse(body).highlights.first;
    expect(radio.lead, 'Stations from your country. Save the ones you like.');
    expect(radio.hasMore, isTrue);
  });

  test('takes a plain list and one without any', () {
    final plain = ReleaseNotes.parse('- Better playback\n- A crash');
    expect(plain.sections.single.title, isNull);
    expect(plain.count, 2);
    expect(ReleaseNotes.parse('Nothing listed').sections, isEmpty);
    expect(ReleaseNotes.parse('').highlights, isEmpty);
  });

  test('shows three at most', () {
    final notes = ReleaseNotes.parse(
      ['### New', for (var i = 0; i < 9; i++) '- Change $i'].join('\n'),
    );
    expect(notes.highlights, hasLength(3));
    expect(notes.count, 9);
  });
}
