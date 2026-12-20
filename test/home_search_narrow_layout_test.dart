import 'dart:convert';

import 'package:crypto/crypto.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mornye/screens/home_tab.dart';

import 'support/search_results_fixture.dart';

/// What the Search tab paints, as text: every painting box with its global
/// rect and paint attributes, in paint order. Layout-only wrappers are left
/// out, so moving code between widgets keeps the fingerprint while any
/// change to the pixels changes it.
String _paintFingerprint(WidgetTester tester) {
  final lines = <String>[];
  String rect(RenderBox box) {
    final r = box.localToGlobal(Offset.zero) & box.size;
    return '${r.left.toStringAsFixed(1)},${r.top.toStringAsFixed(1)} '
        '${r.width.toStringAsFixed(1)}x${r.height.toStringAsFixed(1)}';
  }

  void visit(RenderObject object) {
    if (object is RenderBox && object.hasSize) {
      final description = switch (object) {
        RenderParagraph() =>
          'text ${object.text.toStringDeep(minLevel: DiagnosticLevel.info)}',
        RenderDecoratedBox() => 'box ${object.decoration}',
        RenderPhysicalShape() =>
          'shape ${object.color} ${object.elevation} ${object.clipper}',
        RenderPhysicalModel() =>
          'model ${object.color} ${object.elevation} ${object.borderRadius}',
        RenderClipRRect() => 'clip ${object.borderRadius}',
        RenderClipPath() => 'path ${object.clipper}',
        RenderClipOval() => 'oval',
        RenderImage() => 'image',
        RenderOpacity() => 'opacity ${object.opacity}',
        RenderCustomPaint() =>
          'paint ${object.painter?.runtimeType} '
              '${object.foregroundPainter?.runtimeType}',
        _ => null,
      };
      if (description != null) lines.add('${rect(object)} $description');
    }
    object.visitChildren(visit);
  }

  visit(tester.renderObject(find.byType(HomeTab)));
  return lines.join('\n');
}

/// SHA-1 of each fingerprint, recorded on the base layout (commit 44cbb57b)
/// before search results gained cover grids and shelves on wide screens, with
/// the Material values re-recorded when sort and view became a grouped
/// toolbar, the Material desktop value when Home took M3's 24dp window
/// margin, the Mornye values when blue became the default accent, and all
/// values after Search became its own tab and Mornye search rows and filter
/// chips dropped content-layer Liquid Glass. Re-recorded when a short window
/// kept its title in the toolbar (landscape phones), Mornye tab titles moved
/// under the status bar and the desktop search bar cleared the title bar.
/// The Mornye phone and tablet values were re-recorded for the reference
/// phone's 20pt margin, 44pt search field and higher tab title.
/// The Material phone, landscape and tablet values were re-recorded for the
/// refreshed look's neutral surfaces, bold type, pills and plain result rows.
/// The Mornye and desktop values, stale since their last recording, were
/// re-recorded with it; that refresh did not change what they paint.
/// The Material phone and landscape values were re-recorded when the result
/// rows became boxed connected runs again; the others did not change.
/// The Material phone, landscape and tablet values were re-recorded when the
/// refreshed look took the scheme's tinted surfaces and selected container
/// back; only colours changed, the others did not change.
/// The Material phone and landscape values were re-recorded when the pinned
/// bar became see-through and took the page's title; the others did not.
/// The Material phone and landscape values were re-recorded when result row
/// boxes gained the press's ink surface, an unclipped, unpainted shape.
/// The Material desktop value was re-recorded when a Material computer took
/// the refreshed theme; the Mornye values did not change.
/// The Material tablet and desktop values were re-recorded when an artist
/// without a picture took the tonal placeholder there; the others did not.
/// The Material phone, tablet and desktop values were re-recorded when every
/// refreshed bar became see-through, header lines only; Mornye did not change.
/// The Material tablet and desktop values were re-recorded when their
/// filter chips took the phone's pill; the phone and Mornye did not change.
/// The Material desktop value was re-recorded when a computer's root header
/// grew 12 dp to rest its title whole; the rows below only moved down.
/// The Material tablet and desktop values were re-recorded when Search took
/// the phone's boxed runs and headings there; the phone and Mornye did not.
/// The Mornye desktop value was re-recorded when a song without a cover took
/// the cover's 4dp clip around its placeholder, for the artwork repair.
/// A narrow layout must paint exactly these.
/// A deliberate change to
/// the phone rows records new values; the failure prints the fingerprint.
const _baseFingerprints = {
  'phone Material': '074bb8095d28bf02724cc6a27a32e0c49fe128e8',
  'phone Mornye': '059dfc1b88202475ca1baf0d98c02c194bad7ba8',
  'landscape phone Material': '7ff223fd184f5571a297ff6ca8d93291c92f2342',
  'landscape phone Mornye': 'ff442c40551f21d319aab76a5bb314ad2f6627dd',
  'portrait tablet Material': '6129db984ed02168ec9344e4017bec47a8d0e52f',
  'portrait tablet Mornye': '91ea867ef9db7f0c0609ac5c0e8ea603846593f3',
  'narrow desktop window Material': '1982f97b75b0602d5a59cd4e05f9bf40453432f2',
  'narrow desktop window Mornye': 'b0438fd3669f6db9f9cffd9a264c5c58285e5789',
};

void main() {
  for (final (name, size, desktop) in [
    ('phone', const Size(430, 1400), false),
    ('landscape phone', const Size(932, 430), false),
    ('portrait tablet', const Size(800, 1280), false),
    ('narrow desktop window', const Size(820, 1400), true),
  ]) {
    for (final mornye in [false, true]) {
      final key = '$name ${mornye ? 'Mornye' : 'Material'}';
      testWidgets('Search results on a $key paint the base layout', (
        tester,
      ) async {
        await pumpSearchFixture(
          tester,
          size: size,
          mornye: mornye,
          desktop: desktop,
        );
        expect(find.text('Found artist 0'), findsOneWidget);
        // A Mornye computer sets collections as flat rows in columns.
        expect(
          find.byType(SliverGrid),
          desktop && mornye ? findsWidgets : findsNothing,
        );

        final fingerprint = _paintFingerprint(tester);
        final hash = sha1.convert(utf8.encode(fingerprint)).toString();
        final expected = _baseFingerprints[key];
        if (hash != expected) debugPrint('$key: $hash\n$fingerprint');
        expect(hash, expected);
        expect(tester.takeException(), isNull);
      });
    }
  }
}
