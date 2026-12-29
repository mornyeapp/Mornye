import 'package:audio_service/audio_service.dart';
import 'package:flutter/gestures.dart' show PointerDeviceKind;
import 'package:flutter/rendering.dart' show BackdropFilterLayer;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mornye/l10n/l10n.dart';
import 'package:mornye/providers/music_player_provider.dart';
import 'package:mornye/providers/runtime_profile_provider.dart';
import 'package:mornye/providers/settings_provider.dart';
import 'package:mornye/theme/app_theme.dart';
import 'package:mornye/utils/desktop_platform.dart';
import 'package:mornye/widgets/collection_hero/collection_link.dart';
import 'package:mornye/widgets/desktop/track_table.dart';
import 'package:mornye/widgets/row_player_face.dart';
import 'package:mornye/widgets/top_bar_frost.dart';

import 'support/fixed_settings.dart';

const _count = 200;

/// The song that plays, by its place in the list; null for none.
class _Now extends Notifier<int?> {
  @override
  int? build() => null;

  void play(int? index) => state = index;
}

final _now = NotifierProvider<_Now, int?>(_Now.new);

final _playback = Provider.family<MediaPlaybackUi, int>(
  (ref, index) => (
    isCurrent: ref.watch(_now) == index,
    isPlaying: ref.watch(_now) == index,
    isLoading: false,
  ),
);

class _Player extends MusicPlayerController {
  final toggles = <bool>[];
  final seeks = <Duration>[];

  @override
  Future<void> togglePlayPause(bool isPlaying) async => toggles.add(isPlaying);

  @override
  Future<void> seek(Duration position) async => seeks.add(position);
}

class _Row extends TrackTableRow {
  _Row(int index)
    : super(
        id: '$index',
        title: 'Song $index',
        number: index + 1,
        artist: 'Artist',
        duration: const Duration(minutes: 3),
        cover: index ~/ 2,
        playback: _playback(index),
        trailing: const Text('Own'),
      );

  @override
  bool get trailingPlays => true;
}

class _Table {
  _Table(this.tester);

  final WidgetTester tester;
  final player = _Player();
  final scroll = ScrollController();
  final activated = <String>[];
  final menus = <String>[];
  ValueNotifier<PointedCover?>? link;

  Future<void> open({
    bool page = true,
    bool reduceMotion = false,
    bool blur = false,
  }) async {
    tester.view
      ..physicalSize = const Size(900, 700)
      ..devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    addTearDown(scroll.dispose);
    final rows = [for (var i = 0; i < _count; i++) _Row(i)];
    Widget list = Builder(
      builder: (context) {
        link = CollectionLink.maybeOf(context);
        return CustomScrollView(
          controller: scroll,
          slivers: [
            SliverTrackTable(
              rows: rows,
              columns: const [
                TrackTableColumn.number,
                TrackTableColumn.title,
                TrackTableColumn.artist,
                TrackTableColumn.duration,
              ],
              albumArtist: 'Artist',
              selectedIds: const {},
              onSelect: (_, _, _) {},
              onActivate: activated.add,
              onContextMenu: (id, _) => menus.add(id),
            ),
          ],
        );
      },
    );
    if (page) list = CollectionLink(child: list);
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          settingsProvider.overrideWith(FixedSettingsNotifier.new),
          backdropBlurEnabledProvider.overrideWithValue(blur),
          musicPlayerControllerProvider.overrideWithValue(player),
          currentMediaItemProvider.overrideWithBuild((ref, _) {
            final index = ref.watch(_now);
            return Stream.value(
              index == null
                  ? null
                  : MediaItem(
                      id: '$index',
                      title: 'Song $index',
                      duration: const Duration(minutes: 3),
                    ),
            );
          }),
          playbackStateProvider.overrideWith((ref) => const Stream.empty()),
          playbackPlayingProvider.overrideWithValue(true),
          playbackLoadingProvider.overrideWithValue(false),
          playbackPositionProvider.overrideWithValue(
            const Duration(minutes: 1),
          ),
        ],
        child: MaterialApp(
          theme: AppTheme.dark(),
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          builder: (context, child) => MediaQuery(
            data: MediaQuery.of(
              context,
            ).copyWith(disableAnimations: reduceMotion),
            child: child!,
          ),
          home: Scaffold(body: list),
        ),
      ),
    );
    await rest();
  }

  Future<void> rest() async {
    for (var i = 0; i < 60; i++) {
      await tester.pump(const Duration(milliseconds: 16));
    }
  }

  Future<void> play(int? index) async {
    ProviderScope.containerOf(
      tester.element(find.byType(SliverTrackTable)),
    ).read(_now.notifier).play(index);
    await rest();
  }

  double top(int index) => tester.getRect(find.text('Song $index')).center.dy;

  Future<void> close() async {
    await tester.pumpWidget(const SizedBox());
    await tester.pump(const Duration(seconds: 1));
    expect(tester.takeException(), isNull);
  }
}

void main() {
  setUp(() => debugDesktopPlatformOverride = true);
  tearDown(() => debugDesktopPlatformOverride = null);

  for (final reduceMotion in [false, true]) {
    testWidgets('the row that plays is the player and makes its own room '
        '(reduced motion: $reduceMotion)', (tester) async {
      final table = _Table(tester);
      await table.open(reduceMotion: reduceMotion);
      expect(find.byType(TableRowPlayer), findsNothing);
      final step = table.top(1) - table.top(0);
      expect(table.top(6) - table.top(5), closeTo(step, 0.1));

      await table.play(3);
      expect(find.byType(TableRowPlayer), findsOneWidget);
      final extra =
          TableRowPlayer.heightFor(tester.element(find.byType(Scaffold))) -
          (step - 2);
      expect(extra, greaterThan(10));
      expect(table.top(4) - table.top(2), closeTo(step * 2 + extra, 0.5));

      // Its number and own Play make way for the cover and the menu.
      await tester.tap(find.byKey(const ValueKey('table-player-play-pause')));
      expect(table.player.toggles, [true]);
      expect(table.activated, isEmpty);

      await table.play(5);
      expect(find.byType(TableRowPlayer), findsOneWidget);
      expect(table.top(4) - table.top(2), closeTo(step * 2, 0.5));
      expect(table.top(6) - table.top(4), closeTo(step * 2 + extra, 0.5));

      await table.play(null);
      expect(find.byType(TableRowPlayer), findsNothing);
      expect(table.top(6) - table.top(4), closeTo(step * 2, 0.5));
      await table.close();
    });
  }

  testWidgets('a row that grows above the view leaves the page still', (
    tester,
  ) async {
    final table = _Table(tester);
    await table.open();
    table.scroll.jumpTo(3000);
    await table.rest();
    final shown = find.textContaining('Song ').evaluate().elementAt(8);
    final title = (shown.widget as Text).data!;
    final before = tester.getRect(find.text(title));
    await table.play(2);
    expect(tester.getRect(find.text(title)).top, closeTo(before.top, 0.5));
    table.scroll.jumpTo(table.scroll.position.maxScrollExtent);
    await table.rest();
    expect(find.text('Song ${_count - 1}'), findsOneWidget);
    await table.close();
  });

  testWidgets('the pointer turns a number into Play, lights the song\'s cover '
      'and finds the menu', (tester) async {
    final table = _Table(tester);
    await table.open();
    final mouse = await tester.createGesture(kind: PointerDeviceKind.mouse);
    await mouse.addPointer(location: Offset.zero);
    addTearDown(mouse.removePointer);
    await mouse.moveTo(tester.getCenter(find.text('Song 4')));
    await table.rest();
    expect(find.text('5'), findsNothing);
    expect(table.link!.value, (cover: 2, onCover: false));
    await tester.tap(
      find.byKey(const ValueKey('row-number-play')),
      kind: PointerDeviceKind.mouse,
    );
    expect(table.activated, ['4']);
    // The row's own button only plays, so the menu stands there.
    expect(find.text('Own'), findsNothing);
    await tester.tap(
      find.byIcon(Icons.more_horiz).at(4),
      kind: PointerDeviceKind.mouse,
    );
    expect(table.menus, ['4']);
    await mouse.moveTo(const Offset(5, 5));
    await table.rest();
    expect(find.text('5'), findsOneWidget);
    expect(table.link!.value, isNull);
    await table.close();
  });

  testWidgets('a click on the wave moves through the song', (tester) async {
    final table = _Table(tester);
    await table.open();
    await table.play(1);
    final player = tester.getRect(find.byType(TableRowPlayer));
    await tester.tapAt(
      Offset(player.left + player.width * 0.75, player.center.dy),
      kind: PointerDeviceKind.mouse,
    );
    await table.rest();
    expect(table.player.seeks, hasLength(1));
    expect(table.player.seeks.single, greaterThan(const Duration(minutes: 1)));
    await table.close();
  });

  testWidgets('names the artist only where a song has another one', (
    tester,
  ) async {
    final table = _Table(tester);
    await table.open();
    expect(find.text('Artist'), findsNothing);
    await table.close();
    final plain = _Table(tester);
    await plain.open(page: false);
    expect(find.text('Artist'), findsWidgets);
    expect(find.text('Own'), findsWidgets);
    await plain.play(3);
    expect(find.byType(TableRowPlayer), findsNothing);
    await plain.close();
  });

  testWidgets('the column names share one frost with the bar above them', (
    tester,
  ) async {
    Finder names() => find.text('Title');
    final table = _Table(tester);
    await table.open(blur: true);
    int filters() => tester.layers.whereType<BackdropFilterLayer>().length;
    expect(filters(), 0);
    table.scroll.jumpTo(400);
    await table.rest();
    expect(filters(), 1);
    // It starts over the names, at the top of the bar, and ends with them.
    final frost = tester.getRect(find.byType(TopBarFrost));
    expect(frost.top, lessThan(-kToolbarHeight + 1));
    expect(frost.bottom, greaterThan(tester.getRect(names()).bottom));
    await table.close();

    final solid = _Table(tester);
    await solid.open();
    solid.scroll.jumpTo(400);
    await solid.rest();
    expect(find.byType(TopBarFrost), findsNothing);
    expect(names(), findsOneWidget);
    expect(filters(), 0);
    await solid.close();
  });
}
