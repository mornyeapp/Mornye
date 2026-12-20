import 'package:audio_service/audio_service.dart' show MediaItem;
import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mornye/l10n/app_localizations.dart';
import 'package:mornye/providers/music_player_provider.dart';
import 'package:mornye/theme/app_theme.dart';
import 'package:mornye/theme/app_tokens.dart';
import 'package:mornye/theme/mornye_theme.dart';
import 'package:mornye/theme/player_artwork_theme.dart';
import 'package:mornye/utils/desktop_platform.dart';
import 'package:mornye/widgets/desktop/track_table.dart';
import 'package:mornye/widgets/settings_group.dart';

class _StaticPalette extends PlayerArtworkPalette {
  @override
  ColorScheme peek(String source, Brightness brightness) =>
      ColorScheme.fromSeed(seedColor: Colors.amber, brightness: brightness);

  @override
  Future<ColorScheme?> resolve(String source, Brightness brightness) async =>
      peek(source, brightness);
}

final _current = Provider<MediaPlaybackUi>(
  (ref) => (isCurrent: true, isPlaying: false, isLoading: false),
);

Future<void> _pump(
  WidgetTester tester, {
  required bool mornye,
  double margin = TrackTableLayout.materialMargin,
}) async {
  tester.view.physicalSize = const Size(1000, 700);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  await tester.pumpWidget(
    ProviderScope(
      overrides: [
        currentMediaItemProvider.overrideWithBuild(
          (ref, notifier) => Stream.value(
            MediaItem(
              id: 'b',
              title: 'Playing',
              artUri: Uri.parse('file:///music/cover.jpg'),
            ),
          ),
        ),
      ],
      child: MaterialApp(
        theme: mornye ? MornyeTheme.build(Brightness.light) : AppTheme.light(),
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        home: Scaffold(
          body: CustomScrollView(
            slivers: [
              SliverTrackTable(
                rows: [
                  const TrackTableRow(id: 'a', title: 'Resting', number: 1),
                  TrackTableRow(
                    id: 'b',
                    title: 'Playing',
                    number: 2,
                    playback: _current,
                  ),
                  const TrackTableRow(id: 'c', title: 'Selected', number: 3),
                ],
                columns: const [
                  TrackTableColumn.number,
                  TrackTableColumn.title,
                  TrackTableColumn.duration,
                ],
                selectedIds: const {'c'},
                onSelect: (_, _, _) {},
                onActivate: (_) {},
                materialMargin: margin,
              ),
            ],
          ),
        ),
      ),
    ),
  );
  await tester.pump();
  await tester.pump(const Duration(seconds: 1));
}

Material _rowFill(WidgetTester tester, String title) => tester.widget(
  find.ancestor(of: find.text(title), matching: find.byType(Material)).first,
);

void main() {
  setUp(() {
    debugDesktopPlatformOverride = true;
    PlayerArtworkTheme.debugPalette = _StaticPalette();
  });
  tearDown(() {
    debugDesktopPlatformOverride = null;
    PlayerArtworkTheme.debugPalette = null;
  });

  testWidgets('a Material table sets its rows on one group box', (
    tester,
  ) async {
    await _pump(tester, mornye: false);
    final context = tester.element(find.text('Resting'));
    final tokens = context.tokens;
    final group = tester.widget<DecoratedSliver>(find.byType(DecoratedSliver));
    final box = group.decoration as BoxDecoration;
    expect(box.color, settingsGroupColor(context));
    expect(box.borderRadius, BorderRadius.circular(tokens.radiusCard));
    // The box starts with a detail header's artwork, its rows inset in it.
    expect(
      tester.getRect(find.byWidget(_rowFill(tester, 'Resting'))).left,
      TrackTableLayout.materialMargin + tokens.gapXs,
    );
    // A resting row shows the box; its own fill appears for a state, with
    // corners concentric with the box.
    final pill = BorderRadius.circular(tokens.radiusCard - tokens.gapXs);
    expect(_rowFill(tester, 'Resting').color!.a, 0);
    expect(_rowFill(tester, 'Resting').borderRadius, pill);
    final scheme = Theme.of(context).colorScheme;
    expect(_rowFill(tester, 'Selected').color, scheme.secondaryContainer);
    // The playing row takes the playing song's cover family, as a phone row
    // and the player bar do.
    final cover = ColorScheme.fromSeed(
      seedColor: Colors.amber,
      brightness: Brightness.light,
    );
    expect(_rowFill(tester, 'Playing').color, cover.primaryContainer);
    expect(
      tester.widget<Text>(find.text('Playing')).style?.color,
      cover.onPrimaryContainer,
    );
    // No hairline under the column labels.
    expect(
      find.byWidgetPredicate(
        (widget) =>
            widget is DecoratedBox &&
            widget.decoration is BoxDecoration &&
            (widget.decoration as BoxDecoration).border != null,
      ),
      findsNothing,
    );
    expect(tester.takeException(), isNull);
  });

  testWidgets('a Material table starts its box at the page edge it is given', (
    tester,
  ) async {
    await _pump(tester, mornye: false, margin: 16);
    final tokens = tester.element(find.text('Resting')).tokens;
    final row = tester.getRect(find.byWidget(_rowFill(tester, 'Resting')));
    expect(row.left, 16 + tokens.gapXs);
    expect(row.right, 1000 - 16 - tokens.gapXs);
    expect(tester.takeException(), isNull);
  });

  testWidgets('a Mornye table keeps its plain rows', (tester) async {
    await _pump(tester, mornye: true);
    expect(find.byType(DecoratedSliver), findsNothing);
    final tokens = tester.element(find.text('Resting')).tokens;
    expect(
      tester.getRect(find.byWidget(_rowFill(tester, 'Resting'))).left,
      tokens.gapXs,
    );
    expect(
      find.byWidgetPredicate(
        (widget) =>
            widget is DecoratedBox &&
            widget.decoration is BoxDecoration &&
            (widget.decoration as BoxDecoration).border != null,
      ),
      findsOneWidget,
    );
    expect(tester.takeException(), isNull);
  });
}
