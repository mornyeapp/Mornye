import 'package:flutter/services.dart' show LogicalKeyboardKey;
import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mornye/l10n/app_localizations.dart';
import 'package:mornye/theme/app_theme.dart';
import 'package:mornye/theme/app_tokens.dart';
import 'package:mornye/theme/mornye_theme.dart';
import 'package:mornye/utils/desktop_platform.dart';
import 'package:mornye/widgets/desktop/desktop_table_columns.dart';
import 'package:mornye/widgets/desktop/track_table.dart';

const _columns = [
  TrackTableColumn.title,
  TrackTableColumn.artist,
  TrackTableColumn.album,
  TrackTableColumn.quality,
  TrackTableColumn.duration,
];

/// Pumps a songs table whose rows carry artwork and a play button, as the
/// Library's do, in a pane [width] wide.
Future<void> _pump(
  WidgetTester tester, {
  required double width,
  bool mornye = false,
  DesktopTableWidths? widths,
}) async {
  tester.view.physicalSize = Size(width, 600);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  await tester.pumpWidget(
    ProviderScope(
      child: MaterialApp(
        theme: mornye ? MornyeTheme.build(Brightness.light) : AppTheme.light(),
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        home: Scaffold(
          body: Builder(
            builder: (context) {
              final play = context.tokens.minTouchTarget;
              return CustomScrollView(
                slivers: [
                  SliverTrackTable(
                    rows: [
                      for (var i = 0; i < 3; i++)
                        TrackTableRow(
                          id: '$i',
                          title: 'Song title $i',
                          artist: 'Artist $i',
                          album: 'Album $i',
                          quality: '24-bit',
                          durationText: '3:0$i',
                          leading: const SizedBox.square(dimension: 32),
                          titleTrailing: SizedBox.square(dimension: play),
                        ),
                    ],
                    columns: _columns,
                    columnWidths: widths,
                    selectedIds: const {},
                    onSelect: (_, _, _) {},
                    onActivate: (_) {},
                  ),
                ],
              );
            },
          ),
        ),
      ),
    ),
  );
  await tester.pump();
}

List<TrackTableColumn> _shown(WidgetTester tester) {
  final context = tester.element(find.text('Song title 0'));
  return [
    for (final column in _columns)
      if (find
          .text(trackTableColumnLabel(context, column))
          .evaluate()
          .isNotEmpty)
        column,
  ];
}

/// The room the first title's text has before the next column.
double _titleRoom(WidgetTester tester) {
  final context = tester.element(find.text('Song title 0'));
  final next = find.text('Artist 0').evaluate().isNotEmpty
      ? tester.getTopLeft(find.text('Artist 0')).dx
      : tester.getTopLeft(find.text('3:00')).dx;
  return next -
      TrackTableLayout.gap -
      context.tokens.minTouchTarget -
      6 -
      tester.getTopLeft(find.text('Song title 0')).dx;
}

void main() {
  setUp(() => debugDesktopPlatformOverride = true);
  tearDown(() => debugDesktopPlatformOverride = null);

  for (final adjustable in [false, true]) {
    final label = adjustable ? 'adjustable' : 'fixed';
    DesktopTableWidths? widths() =>
        adjustable ? DesktopTableWidths('example-widths') : null;

    testWidgets('a wide Material $label table shows every column', (
      tester,
    ) async {
      await _pump(tester, width: 1000, widths: widths());
      expect(_shown(tester), _columns);
      expect(tester.takeException(), isNull);
    });

    testWidgets('a Material $label table hides columns before the title', (
      tester,
    ) async {
      // A computer window of 800 x 600: Quality goes first.
      await _pump(tester, width: 704, widths: widths());
      expect(_shown(tester), [
        TrackTableColumn.title,
        TrackTableColumn.artist,
        TrackTableColumn.album,
        TrackTableColumn.duration,
      ]);
      expect(_titleRoom(tester), greaterThanOrEqualTo(120));
      // The same window at the largest interface size: then Album.
      await _pump(tester, width: 519, widths: widths());
      expect(_shown(tester), [
        TrackTableColumn.title,
        TrackTableColumn.artist,
        TrackTableColumn.duration,
      ]);
      expect(_titleRoom(tester), greaterThanOrEqualTo(120));
      // Then Artist, leaving the title its room.
      await _pump(tester, width: 420, widths: widths());
      expect(_shown(tester), [
        TrackTableColumn.title,
        TrackTableColumn.duration,
      ]);
      expect(_titleRoom(tester), greaterThanOrEqualTo(120));
      expect(tester.takeException(), isNull);
    });
  }

  for (final mornye in [false, true]) {
    testWidgets('a page built again keeps the rows that draw the same '
        '(${mornye ? 'Mornye' : 'Material'})', (tester) async {
      tester.view.physicalSize = const Size(1100, 600);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      var rows = [
        for (var i = 0; i < 4; i++)
          TrackTableRow(
            id: '$i',
            title: 'Song title $i',
            artist: 'Artist $i',
            album: 'Album $i',
            quality: '24-bit',
          ),
      ];
      var width = 1000.0;
      var selected = <String>{};
      List<String>? clicked;
      late StateSetter rebuild;
      await tester.pumpWidget(
        ProviderScope(
          child: MaterialApp(
            theme: mornye
                ? MornyeTheme.build(Brightness.light)
                : AppTheme.light(),
            localizationsDelegates: AppLocalizations.localizationsDelegates,
            supportedLocales: AppLocalizations.supportedLocales,
            home: Scaffold(
              body: StatefulBuilder(
                builder: (context, setState) {
                  rebuild = setState;
                  return Align(
                    alignment: Alignment.topLeft,
                    child: SizedBox(
                      width: width,
                      child: CustomScrollView(
                        slivers: [
                          SliverTrackTable(
                            rows: rows,
                            columns: [..._columns],
                            selectedIds: selected,
                            onSelect: (_, _, ids) => clicked = ids,
                            onActivate: (_) {},
                          ),
                        ],
                      ),
                    ),
                  );
                },
              ),
            ),
          ),
        ),
      );
      Widget title(int i) => tester.widget(find.text('Song title $i'));
      final before = [for (var i = 0; i < 4; i++) title(i)];
      final artist = tester.getTopLeft(find.text('Artist 0')).dx;
      for (var i = 0; i < 20; i++) {
        rebuild(() => width -= 5);
        await tester.pump();
      }
      for (var i = 0; i < 4; i++) {
        expect(title(i), same(before[i]));
      }
      expect(tester.getTopLeft(find.text('Artist 0')).dx, lessThan(artist));

      // Only the row that is selected draws anew.
      rebuild(() => selected = {'1'});
      await tester.pump();
      expect(title(1), isNot(same(before[1])));
      expect(title(2), same(before[2]));

      // A row kept while others trade places reports the order as it is now.
      rebuild(() => rows = [rows[1], rows[0], rows[2], rows[3]]);
      await tester.pump();
      expect(title(2), same(before[2]));
      await tester.sendKeyDownEvent(LogicalKeyboardKey.shiftLeft);
      await tester.tap(find.text('Song title 2'));
      await tester.sendKeyUpEvent(LogicalKeyboardKey.shiftLeft);
      await tester.pump();
      expect(clicked, ['1', '0', '2', '3']);

      if (!mornye) {
        rebuild(() => width = 420);
        await tester.pump();
        expect(_shown(tester), isNot(_columns));
      }
      expect(tester.takeException(), isNull);
    });
  }

  testWidgets('a narrow Material table keeps a dragged title wide enough', (
    tester,
  ) async {
    final widths = DesktopTableWidths('example-widths')
      ..value = const {'title': 40, 'artist': 400};
    await _pump(tester, width: 704, widths: widths);
    expect(_titleRoom(tester), greaterThanOrEqualTo(120));
    expect(tester.takeException(), isNull);
  });

  testWidgets('a Mornye table keeps every column', (tester) async {
    await _pump(tester, width: 704, mornye: true);
    expect(_shown(tester), _columns);
    await _pump(
      tester,
      width: 704,
      mornye: true,
      widths: DesktopTableWidths('example-widths'),
    );
    expect(_shown(tester), _columns);
    expect(tester.takeException(), isNull);
  });
}
