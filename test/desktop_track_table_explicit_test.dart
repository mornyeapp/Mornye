import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mornye/l10n/l10n.dart';
import 'package:mornye/theme/mornye_theme.dart';
import 'package:mornye/utils/desktop_platform.dart';
import 'package:mornye/widgets/desktop/track_table.dart';

import 'support/tooltip_finder.dart';

void main() {
  setUp(() => debugDesktopPlatformOverride = true);
  tearDown(() => debugDesktopPlatformOverride = null);

  testWidgets('an explicit song shows a small square before More', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(1000, 400);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      ProviderScope(
        child: MaterialApp(
          theme: MornyeTheme.build(Brightness.dark),
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          home: Scaffold(
            body: CustomScrollView(
              slivers: [
                SliverTrackTable(
                  libraryLayout: true,
                  rows: const [
                    TrackTableRow(id: 'a', title: 'Clean song'),
                    TrackTableRow(id: 'b', title: 'Loud song', explicit: true),
                  ],
                  columns: const [
                    TrackTableColumn.title,
                    TrackTableColumn.duration,
                  ],
                  selectedIds: const {},
                  onSelect: (_, _, _) {},
                  onActivate: (_) {},
                  onContextMenu: (_, _) {},
                ),
              ],
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    final badge = find.text('E');
    expect(badge, findsOneWidget);
    expect(tester.widget<Text>(badge).style?.fontSize, 7);
    expect(tester.widget<Text>(badge).style?.fontWeight, FontWeight.w700);
    expect(findByTooltip('Explicit'), findsOneWidget);

    // A 9 pt square on the explicit row, centered on it, ending 6.5 pt
    // before the dots of its More button (they start 4.85 pt into it).
    final square = find.ancestor(of: badge, matching: find.byType(Container));
    expect(tester.getSize(square.first), const Size.square(9));
    final row = find
        .ancestor(of: find.text('Loud song'), matching: find.byType(InkWell))
        .first;
    expect(tester.getCenter(square.first).dy, tester.getCenter(row).dy);
    final more = find.descendant(
      of: row,
      matching: findByTooltip(
        const DefaultMaterialLocalizations().showMenuTooltip,
      ),
    );
    expect(
      tester.getTopLeft(more).dx - tester.getTopRight(square.first).dx,
      1.5,
    );
    expect(tester.takeException(), isNull);
  });

  testWidgets('an album row sets the square 4 pt after the title', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(1000, 400);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      ProviderScope(
        child: MaterialApp(
          theme: MornyeTheme.build(Brightness.dark),
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          home: Scaffold(
            body: CustomScrollView(
              slivers: [
                SliverTrackTable(
                  albumLayout: true,
                  rows: const [
                    TrackTableRow(
                      id: 'b',
                      title: 'Loud song',
                      number: 1,
                      explicit: true,
                    ),
                  ],
                  columns: const [
                    TrackTableColumn.number,
                    TrackTableColumn.title,
                    TrackTableColumn.duration,
                  ],
                  selectedIds: const {},
                  onSelect: (_, _, _) {},
                  onActivate: (_) {},
                ),
              ],
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    final square = find
        .ancestor(of: find.text('E'), matching: find.byType(Container))
        .first;
    expect(tester.getSize(square), const Size.square(9));
    expect(
      tester.getTopLeft(square).dx -
          tester.getTopRight(find.text('Loud song')).dx,
      4,
    );
    final fill = tester.widget<Container>(square).decoration! as BoxDecoration;
    final scheme = Theme.of(tester.element(square)).colorScheme;
    expect(fill.color, scheme.onSurface.withValues(alpha: 0.37));
    expect(tester.takeException(), isNull);
  });
}
