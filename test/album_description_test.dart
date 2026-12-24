import 'package:flutter/gestures.dart' show kPressTimeout;
import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mornye/l10n/l10n.dart';
import 'package:mornye/theme/mornye_theme.dart';
import 'package:mornye/utils/adaptive_layout.dart' show desktopReadingMaxWidth;
import 'package:mornye/utils/desktop_platform.dart';
import 'package:mornye/utils/editorial_notes.dart';
import 'package:mornye/widgets/album_description.dart';
import 'package:mornye/widgets/album_detail_header.dart'
    show HeaderCircleButton;
import 'package:mornye/widgets/desktop/desktop_page_controls.dart'
    show DesktopTextAction;
import 'package:mornye/widgets/desktop/desktop_push_button.dart';
import 'package:mornye/widgets/expressive_pressable.dart';

import 'support/tooltip_finder.dart';

void main() {
  test(
    'editorial notes prefer full text and fall back to a usable summary',
    () {
      expect(
        albumDescriptionFromMetadata({
          'editorial_notes': {
            'standard': '<p>Full notes.</p>',
            'short': 'Short notes.',
          },
        }),
        '<p>Full notes.</p>',
      );
      expect(
        albumDescriptionFromMetadata({
          'editorial_notes': {
            'standard': '<p>&nbsp;</p>',
            'short': 'Short notes.',
          },
        }),
        'Short notes.',
      );
      expect(
        albumDescriptionFromMetadata({'description': 'Plain notes.'}),
        'Plain notes.',
      );
      expect(albumDescriptionFromMetadata({'editorial_notes': null}), isNull);
      expect(albumDescriptionFromMetadata({'editorial_notes': 42}), isNull);
      expect(
        albumDescriptionFromMetadata({
          'editorial_notes': {'standard': '<script>hidden</script>'},
        }),
        isNull,
      );
    },
  );

  for (final style in ['mornye-light', 'mornye-dark', 'material']) {
    testWidgets('short album notes have no More action ($style)', (
      tester,
    ) async {
      final mornye = style.startsWith('mornye');
      tester.view.physicalSize = const Size(393, 700);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      for (final description in [
        'A short description.',
        '<p>A <b>bold</b> sound.</p>\n\n',
        '<div><p>First line.<br>Second line.</p></div>',
      ]) {
        await tester.pumpWidget(
          MaterialApp(
            theme: mornye
                ? MornyeTheme.build(
                    style.endsWith('light')
                        ? Brightness.light
                        : Brightness.dark,
                  )
                : ThemeData(),
            home: Scaffold(
              body: AlbumDescription(title: 'Album', description: description),
            ),
          ),
        );
        await tester.pumpAndSettle();
        expect(find.text(mornye ? 'MORE' : 'More'), findsNothing);
        final tap = tester.widget<InkWell>(find.byType(InkWell));
        expect(tap.onTap, isNull);
        expect(tester.takeException(), isNull);
      }
    });

    testWidgets('More responds to album preview width and text size ($style)', (
      tester,
    ) async {
      final mornye = style.startsWith('mornye');
      final scale = ValueNotifier(1.0);
      addTearDown(scale.dispose);
      tester.view.physicalSize = const Size(393, 700);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      await tester.pumpWidget(
        MaterialApp(
          theme: mornye
              ? MornyeTheme.build(
                  style.endsWith('light') ? Brightness.light : Brightness.dark,
                )
              : ThemeData(),
          home: ValueListenableBuilder<double>(
            valueListenable: scale,
            builder: (context, value, child) => MediaQuery(
              data: MediaQuery.of(
                context,
              ).copyWith(textScaler: TextScaler.linear(value)),
              child: child!,
            ),
            child: const Scaffold(
              body: AlbumDescription(
                title: 'Album',
                description: 'New sounds and new stories.',
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      final more = find.text(mornye ? 'MORE' : 'More');
      expect(more, findsNothing);
      tester.view.physicalSize = const Size(180, 700);
      await tester.pumpAndSettle();
      expect(more, findsOneWidget);
      tester.view.physicalSize = const Size(393, 700);
      await tester.pumpAndSettle();
      expect(more, findsNothing);
      scale.value = 2.5;
      await tester.pumpAndSettle();
      expect(more, findsOneWidget);
      expect(tester.takeException(), isNull);
    });

    testWidgets('album description opens a formatted reading sheet ($style)', (
      tester,
    ) async {
      await tester.binding.setSurfaceSize(const Size(393, 700));
      addTearDown(() => tester.binding.setSurfaceSize(null));
      final mornye = style.startsWith('mornye');
      await tester.pumpWidget(
        ProviderScope(
          child: MaterialApp(
            theme: mornye
                ? MornyeTheme.build(
                    style.endsWith('light')
                        ? Brightness.light
                        : Brightness.dark,
                  )
                : ThemeData(),
            localizationsDelegates: AppLocalizations.localizationsDelegates,
            supportedLocales: AppLocalizations.supportedLocales,
            home: Navigator(
              onGenerateRoute: (_) => MaterialPageRoute<void>(
                builder: (_) => Scaffold(
                  body: AlbumDescription(
                    title: 'Example Album',
                    description:
                        'A <i>new direction</i> &amp; a <b>bold sound</b>.\n\n'
                        'A second paragraph.\nOne line break remains.\n\n'
                        '${List.filled(12, '<p>The artists explore melodies and new ideas in these songs.</p>').join()}'
                        '<p>Final paragraph.</p><script>hidden script</script>',
                  ),
                ),
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      final preview = tester.widget<Text>(
        find.byWidgetPredicate(
          (widget) => widget is Text && widget.textSpan != null,
        ),
      );
      expect(preview.maxLines, 2);
      expect(
        preview.textSpan!.toPlainText(),
        contains('new direction & a bold sound.\n\n'),
      );
      expect(preview.textSpan!.toPlainText(), isNot(contains('hidden script')));
      expect(
        preview.textSpan!.toPlainText(),
        contains('sound.\n\nA second paragraph.\nOne line break remains.\n\n'),
      );

      Iterable<TextSpan> spans(InlineSpan span) sync* {
        if (span is TextSpan) {
          yield span;
          for (final child in span.children ?? <InlineSpan>[]) {
            yield* spans(child);
          }
        }
      }

      expect(
        spans(preview.textSpan!).any(
          (span) =>
              span.style?.fontStyle == FontStyle.italic &&
              span.toPlainText() == 'new direction',
        ),
        isTrue,
      );

      await tester.tap(find.text(mornye ? 'MORE' : 'More'));
      await tester.pumpAndSettle();
      expect(find.text('Example Album'), findsOneWidget);
      expect(find.byType(SelectionArea), findsOneWidget);
      expect(
        ModalRoute.of(tester.element(find.byType(SelectionArea)))!.navigator,
        tester.state<NavigatorState>(find.byType(Navigator).first),
      );
      expect(findByTooltip('Close').hitTestable(), findsOneWidget);
      await tester.drag(
        find.byType(SingleChildScrollView),
        const Offset(0, -600),
      );
      await tester.pumpAndSettle();
      final scroll = tester.state<ScrollableState>(
        find.descendant(
          of: find.byType(SingleChildScrollView),
          matching: find.byType(Scrollable),
        ),
      );
      expect(scroll.position.pixels, greaterThan(0));
      expect(findByTooltip('Close').hitTestable(), findsOneWidget);
      await tester.tap(findByTooltip('Close'));
      await tester.pumpAndSettle();
      expect(find.byType(SelectionArea), findsNothing);
      expect(tester.takeException(), isNull);
    });
  }

  testWidgets('a phone boxes the notes as a row that gives under a press', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(393, 700);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      MaterialApp(
        theme: ThemeData(),
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        home: Scaffold(
          body: AlbumDescription(
            title: 'Example Album',
            description: List.filled(6, 'Songs about the sea.').join(' '),
            underSheetEdge: true,
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    final box = find.byKey(const ValueKey('album-description-box'));
    expect(box, findsOneWidget);
    // A box in the rows' fill, not a rule under loose text.
    expect(find.byType(Divider), findsNothing);
    final surface = find.descendant(
      of: box,
      matching: find.byType(ExpressivePressable),
    );
    final rest = tester.getRect(surface).width;
    final gesture = await tester.startGesture(tester.getCenter(surface));
    await tester.pump(kPressTimeout);
    await tester.pump(const Duration(milliseconds: 200));
    final material = find.descendant(
      of: surface,
      matching: find.byType(Material),
    );
    final pressed = tester.getRect(material.first).width;
    expect(pressed, lessThan(rest));
    await gesture.up();
    await tester.pumpAndSettle();
    // The reading sheet takes the app's sheet title and keeps Close.
    expect(
      find.byKey(const ValueKey('album-description-sheet')),
      findsOneWidget,
    );
    expect(find.byType(HeaderCircleButton), findsNothing);
    await tester.tap(findByTooltip('Close'));
    await tester.pumpAndSettle();
    expect(find.byType(SelectionArea), findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets('a wide window keeps the notes box at the list column\'s start '
      'a reading length long, and under a sheet edge it adds no space above '
      'itself', (tester) async {
    debugDesktopPlatformOverride = true;
    addTearDown(() => debugDesktopPlatformOverride = null);
    tester.view.physicalSize = const Size(1440, 700);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    Future<Rect> box({required bool edge}) async {
      await tester.pumpWidget(
        MaterialApp(
          theme: ThemeData(),
          home: Scaffold(
            body: Align(
              alignment: Alignment.topCenter,
              child: AlbumDescription(
                title: 'Album',
                description: 'A short description.',
                underSheetEdge: edge,
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      return tester.getRect(
        find
            .descendant(
              of: find.byKey(const ValueKey('album-description-box')),
              matching: find.byType(ExpressivePressable),
            )
            .first,
      );
    }

    final plain = await box(edge: false);
    final tight = await box(edge: true);
    expect(plain.top, 8);
    expect(tight.top, 0);
    // The list's centred 1280 dp column and its 16 dp row margin; a
    // computer keeps the lines to a reading length.
    expect(plain.left, 80 + 16);
    expect(plain.right, 80 + 16 + desktopReadingMaxWidth);
    expect(find.byType(Divider), findsNothing);
    expect(tester.takeException(), isNull);
  });

  test('notes flatten to one line with blocks kept apart', () {
    expect(
      editorialNotesLine(
        '<p>One&nbsp;line.</p><p>Two<br>three <b>bold</b></p>'
        '<ul><li>a</li><li>b</li></ul><script>x()</script>',
      ),
      'One line. Two three bold a b',
    );
    expect(editorialNotesLine('  Plain\n\ntext  '), 'Plain text');
    expect(editorialNotesLine(''), '');
  });

  testWidgets('a Mornye computer shows 13 pt notes, a More link and a '
      'panel with a Close capsule', (tester) async {
    debugDesktopPlatformOverride = true;
    addTearDown(() => debugDesktopPlatformOverride = null);
    await tester.binding.setSurfaceSize(const Size(1000, 700));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await tester.pumpWidget(
      ProviderScope(
        child: MaterialApp(
          theme: MornyeTheme.build(Brightness.dark),
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          home: Scaffold(
            body: AlbumDescription(
              title: 'Example Album',
              description: List.filled(
                8,
                '<p>The artists explore melodies and new ideas.</p>',
              ).join(),
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(
      find.byKey(const ValueKey('album-description-desktop-preview')),
      findsOneWidget,
    );
    expect(find.byType(InkWell), findsNothing);
    final preview = tester.widget<Text>(
      find.byWidgetPredicate((w) => w is Text && w.textSpan != null),
    );
    expect(preview.style?.fontSize, 13);
    final more = find.byType(DesktopTextAction);
    expect(more, findsOneWidget);
    expect(find.text('MORE'), findsNothing);

    await tester.tap(more);
    await tester.pumpAndSettle();
    expect(
      find.byKey(const ValueKey('album-description-desktop')),
      findsOneWidget,
    );
    final body = tester.widget<Text>(
      find.descendant(
        of: find.byType(SelectionArea),
        matching: find.byWidgetPredicate(
          (w) => w is Text && w.textSpan != null,
        ),
      ),
    );
    expect(body.style?.fontSize, 13);
    // No round close disc in the header: a capsule ends the panel.
    expect(find.byType(HeaderCircleButton), findsNothing);
    final close = find.byType(DesktopPushButton);
    expect(close, findsOneWidget);
    expect(tester.getSize(close).height, 28);
    await tester.tap(close);
    await tester.pumpAndSettle();
    expect(find.byType(SelectionArea), findsNothing);
    expect(tester.takeException(), isNull);
  });

  for (final long in [false, true]) {
    testWidgets('header notes take three lines and end with MORE only when '
        'longer (long: $long)', (tester) async {
      debugDesktopPlatformOverride = true;
      addTearDown(() => debugDesktopPlatformOverride = null);
      await tester.binding.setSurfaceSize(const Size(1000, 700));
      addTearDown(() => tester.binding.setSurfaceSize(null));
      await tester.pumpWidget(
        ProviderScope(
          child: MaterialApp(
            theme: MornyeTheme.build(Brightness.dark),
            localizationsDelegates: AppLocalizations.localizationsDelegates,
            supportedLocales: AppLocalizations.supportedLocales,
            home: Scaffold(
              body: Align(
                alignment: Alignment.topLeft,
                child: SizedBox(
                  width: 500,
                  child: AlbumDescription(
                    title: 'Example Album',
                    description: long
                        ? List.filled(
                            8,
                            '<p>The artists explore melodies and new ideas.</p>',
                          ).join()
                        : 'Short notes.',
                    inHeader: true,
                  ),
                ),
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      final header = find.byKey(const ValueKey('album-description-header'));
      expect(header, findsOneWidget);
      final more = find.text('MORE');
      expect(more, long ? findsOneWidget : findsNothing);
      expect(find.byType(DesktopTextAction), findsNothing);
      final lines = tester.getSize(header).height / 16;
      expect(lines, long ? 3 : 1);
      if (long) {
        // MORE ends the third line at the column's end.
        final box = tester.getRect(header);
        final label = tester.getRect(more);
        expect(label.right, moreOrLessEquals(box.right));
        expect(label.top, greaterThan(box.top + 32));
        await tester.tap(more);
        await tester.pumpAndSettle();
        expect(
          find.byKey(const ValueKey('album-description-desktop')),
          findsOneWidget,
        );
      }
      expect(tester.takeException(), isNull);
    });
  }
}
