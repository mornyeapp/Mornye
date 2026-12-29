import 'dart:async';
import 'dart:ui' as ui;

import 'package:flutter/services.dart' show LogicalKeyboardKey;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mornye/l10n/l10n.dart';
import 'package:mornye/models/track.dart';
import 'package:mornye/providers/library_collections_provider.dart';
import 'package:mornye/providers/settings_provider.dart';
import 'package:mornye/theme/app_theme.dart';
import 'package:mornye/theme/material_motion.dart';
import 'package:mornye/utils/desktop_platform.dart';
import 'package:mornye/widgets/playlist_picker_sheet.dart';
import 'package:mornye/widgets/playlist_pocket/playlist_pocket.dart';
import 'package:mornye/widgets/playlist_pocket/playlist_pocket_sheet.dart';
import 'package:mornye/widgets/playlist_pocket/pocket_body_fade.dart';
import 'package:mornye/widgets/playlist_pocket/pocket_flight.dart';
import 'package:mornye/widgets/playlist_pocket/pocket_motion.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'support/fixed_settings.dart';
import 'support/pocket_playlists.dart';
import 'support/pump_frames.dart';

class _SlowPlaylists extends PocketPlaylists {
  _SlowPlaylists()
    : super([
        pocketPlaylist('Late', [pocketSong(1)]),
      ]);

  final _save = Completer<void>();
  int _removals = 0;

  @override
  Future<TakenPlaylistTracks> takeTracksOutOfPlaylist(
    String playlistId,
    Iterable<String> trackKeys, {
    bool everyPosition = false,
  }) async {
    _removals++;
    await _save.future;
    return super.takeTracksOutOfPlaylist(
      playlistId,
      trackKeys,
      everyPosition: everyPosition,
    );
  }
}

void main() {
  late PocketPlaylists playlists;

  setUp(() {
    SharedPreferences.setMockInitialValues({});
    playlists = PocketPlaylists([
      pocketPlaylist('Older', [
        for (var i = 0; i < 4; i++) pocketSong(i),
      ], age: 9),
      pocketPlaylist('Late', [for (var i = 0; i < 6; i++) pocketSong(i)]),
      pocketPlaylist('Empty', const []),
    ]);
  });
  tearDown(() => debugDesktopPlatformOverride = null);

  Future<void> open(
    WidgetTester tester,
    List<Track> songs, {
    Size size = const Size(412, 892),
    bool still = false,
    MaterialMotionTier tier = MaterialMotionTier.flagship,
    bool naming = false,
    String? prefill,
  }) async {
    tester.view
      ..physicalSize = size
      ..devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          settingsProvider.overrideWith(FixedSettingsNotifier.new),
          ...pocketOverrides(playlists),
        ],
        child: MaterialApp(
          theme: AppTheme.dark(),
          localizationsDelegates: appLocalizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          builder: (context, child) => MaterialMotionScope(
            tier: tier,
            child: MediaQuery(
              data: MediaQuery.of(context).copyWith(disableAnimations: still),
              child: child!,
            ),
          ),
          home: Consumer(
            builder: (context, ref, _) => Scaffold(
              body: TextButton(
                onPressed: () => showAddTracksToPlaylistSheet(
                  context,
                  ref,
                  songs,
                  playlistNamePrefill: prefill,
                  toNewPlaylist: naming,
                ),
                child: const Text('Open'),
              ),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('Open'));
    await pumpFrames(tester);
  }

  Finder pocket(String label) => find.bySemanticsLabel(label);

  void isChecked(WidgetTester tester, String label, bool checked) => expect(
    tester.getSemantics(pocket(label)),
    isSemantics(isButton: true, hasCheckedState: true, isChecked: checked),
    reason: label,
  );

  testWidgets('a song goes in with a tap and comes out with another', (
    tester,
  ) async {
    await open(tester, [pocketSong(8)]);
    expect(
      find.byWidgetPredicate(
        (widget) => widget is PocketSongCover && widget.song.id == 'song-8',
        skipOffstage: false,
      ),
      findsOneWidget,
      reason: 'the hand already holds the cover for the flight',
    );
    // The one used last comes first, behind New playlist.
    final starts = [
      for (final label in ['New playlist', 'Late, 6 songs', 'Older, 4 songs'])
        tester.getTopLeft(pocket(label)).dx,
    ];
    expect(starts, [...starts]..sort());
    isChecked(tester, 'Late, 6 songs', false);

    await tester.tap(pocket('Older, 4 songs'));
    await pumpFrames(tester, 30);
    expect(playlists.songsOf('Older').last, 'Song 8');
    isChecked(tester, 'Older, 5 songs', true);
    // The pockets stay where they are.
    expect(tester.getTopLeft(pocket('Older, 5 songs')).dx, starts.last);
    expect(find.byType(PlaylistPocketSheet), findsOneWidget);

    await tester.tap(pocket('Older, 5 songs'));
    await pumpFrames(tester, 30);
    expect(playlists.songsOf('Older'), hasLength(4));
    isChecked(tester, 'Older, 4 songs', false);
    expect(tester.takeException(), isNull);
  });

  testWidgets('a song that was there before returns to its place', (
    tester,
  ) async {
    await open(tester, [pocketSong(1)]);
    isChecked(tester, 'Late, 6 songs', true);
    await tester.tap(pocket('Late, 6 songs'));
    await pumpFrames(tester, 30);
    expect(playlists.songsOf('Late'), isNot(contains('Song 1')));
    await tester.tap(pocket('Late, 5 songs'));
    await pumpFrames(tester, 30);
    expect(playlists.songsOf('Late'), [for (var i = 0; i < 6; i++) 'Song $i']);
    isChecked(tester, 'Late, 6 songs', true);
  });

  testWidgets('a playlist that holds some of the songs takes the rest', (
    tester,
  ) async {
    await open(tester, [pocketSong(3), pocketSong(4), pocketSong(5)]);
    isChecked(tester, 'Late, 6 songs', true);
    const some = 'Older, 1 of 3 in it';
    isChecked(tester, some, false);
    await tester.tap(pocket(some));
    await pumpFrames(tester, 40);
    expect(playlists.songsOf('Older'), [for (var i = 0; i < 6; i++) 'Song $i']);
    isChecked(tester, 'Older, 6 songs', true);
  });

  testWidgets('a song that cannot be added leaves the pocket as it was', (
    tester,
  ) async {
    await open(tester, [pocketSong(8)]);
    playlists.setWriteFailure(StateError('disk full'));
    await tester.tap(pocket('Late, 6 songs'));
    await pumpFrames(tester, 40);
    isChecked(tester, 'Late, 6 songs', false);
    expect(find.textContaining('disk full'), findsOneWidget);

    playlists.setWriteFailure(null);
    await tester.tap(pocket('Late, 6 songs'));
    await pumpFrames(tester, 30);
    isChecked(tester, 'Late, 7 songs', true);
    expect(find.textContaining('disk full'), findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets('a new playlist takes the songs and joins the others', (
    tester,
  ) async {
    await open(tester, [pocketSong(8), pocketSong(9)], prefill: 'Given');
    await tester.tap(pocket('New playlist'));
    await pumpFrames(tester);
    final name = find.byKey(const ValueKey('new-playlist-name'));
    expect(name, findsOneWidget);
    expect(pocket('Late, 6 songs'), findsNothing);

    // Back is back to the pockets.
    await tester.binding.handlePopRoute();
    await pumpFrames(tester);
    expect(name, findsNothing);
    expect(pocket('Late, 6 songs'), findsOneWidget);

    await tester.tap(pocket('New playlist'));
    await pumpFrames(tester);
    // Offered, not written: typing starts a name of its own.
    final field = tester.widget<TextField>(find.byType(TextField));
    expect(field.controller!.text, isEmpty);
    expect(field.decoration!.hintText, 'Given');
    final create = find.byKey(const ValueKey('new-playlist-create'));
    final button = tester.widget(create);
    await tester.enterText(find.byType(EditableText), 'Evening');
    await tester.pump();
    expect(tester.widget(create), same(button));
    await tester.tap(create);
    await pumpFrames(tester, 50);
    expect(playlists.names, ['Evening']);
    expect(playlists.songsOf('Evening'), ['Song 8', 'Song 9']);
    isChecked(tester, 'Evening, 2 songs', true);
    expect(pocket('Late, 6 songs'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('a playlist that cannot be made keeps its name', (tester) async {
    playlists.setWriteFailure(StateError('disk full'));
    await open(tester, [pocketSong(8)], naming: true);
    await tester.enterText(find.byType(EditableText), 'Evening');
    await tester.tap(find.byKey(const ValueKey('new-playlist-create')));
    await pumpFrames(tester);
    expect(find.textContaining('disk full'), findsOneWidget);
    expect(
      tester.widget<EditableText>(find.byType(EditableText)).controller.text,
      'Evening',
    );

    // Opened for a new playlist, it closes on it.
    playlists.setWriteFailure(null);
    await tester.tap(find.byKey(const ValueKey('new-playlist-create')));
    await pumpFrames(tester, 70);
    expect(playlists.songsOf('Evening'), ['Song 8']);
    expect(find.byType(PlaylistPocketSheet), findsNothing);
  });

  testWidgets('without a name typed the playlist gets the one it shows', (
    tester,
  ) async {
    await open(tester, [pocketSong(0), pocketSong(4)], naming: true);
    // Both songs are by one artist.
    await tester.tap(find.byKey(const ValueKey('new-playlist-create')));
    await pumpFrames(tester, 4);
    expect(
      tester.widget<EditableText>(find.byType(EditableText)).controller.text,
      'Artist 0',
    );
    await pumpFrames(tester, 40);
    expect(playlists.names, ['Artist 0']);
  });

  testWidgets('back at the pockets a check comes with its pocket', (
    tester,
  ) async {
    await open(tester, [pocketSong(1)]);
    isChecked(tester, 'Late, 6 songs', true);
    await tester.tap(pocket('New playlist'));
    await pumpFrames(tester);
    await tester.binding.handlePopRoute();
    await tester.pump();
    for (final check in find.byType(PocketCheck).evaluate()) {
      final coming = check.findAncestorWidgetOfExactType<FadeTransition>()!;
      expect(coming.opacity.value, 0);
    }
    expect(find.byType(PocketCheck), findsWidgets);
    await pumpFrames(tester);
    for (final check in find.byType(PocketCheck).evaluate()) {
      final coming = check.findAncestorWidgetOfExactType<FadeTransition>()!;
      expect(coming.opacity.value, 1);
    }
    expect(tester.takeException(), isNull);
  });

  testWidgets('a search finds a playlist or names a new one', (tester) async {
    // The search waits until there are more playlists than one look takes in.
    playlists = PocketPlaylists([
      for (var i = 0; i < 14; i++)
        pocketPlaylist('Mix $i', [pocketSong(i)], age: i),
    ]);
    await open(tester, [pocketSong(20)]);
    await tester.tap(find.byKey(const ValueKey('playlist-pockets-find')));
    await pumpFrames(tester);
    final field = find.byKey(const ValueKey('playlist-pockets-field'));
    await tester.enterText(field, 'mix 13');
    await pumpFrames(tester);
    expect(pocket('Mix 13, 1 song'), findsOneWidget);
    expect(pocket('Mix 1, 1 song'), findsNothing);
    // Moving the caret does not run the search or rebuild the results.
    final covers = find.byType(PlaylistPocket);
    final before = tester.widgetList<PlaylistPocket>(covers).toList();
    expect(before, isNotEmpty);
    tester
        .widget<EditableText>(find.byType(EditableText))
        .controller
        .selection = const TextSelection.collapsed(
      offset: 2,
    );
    await tester.pump();
    expect(tester.widgetList<PlaylistPocket>(covers), before);

    await tester.enterText(field, 'Harbour');
    await pumpFrames(tester);
    await tester.tap(pocket('Harbour, New playlist'));
    await pumpFrames(tester);
    expect(
      tester.widget<EditableText>(find.byType(EditableText)).controller.text,
      'Harbour',
    );
    expect(tester.takeException(), isNull);
  });

  testWidgets('an offscreen playlist shows its covers and check when found', (
    tester,
  ) async {
    playlists = PocketPlaylists([
      for (var i = 0; i < 200; i++)
        pocketPlaylist('Mix $i', [pocketSong(i)], age: i),
    ]);
    await open(tester, [pocketSong(199)]);
    expect(pocket('Mix 199, 1 song'), findsNothing);
    await tester.tap(find.byKey(const ValueKey('playlist-pockets-find')));
    await pumpFrames(tester);
    await tester.enterText(find.byType(EditableText), 'mix 199');
    await pumpFrames(tester);
    isChecked(tester, 'Mix 199, 1 song', true);
    expect(
      tester.widget<PocketCheck>(find.byType(PocketCheck)).motion.check.value,
      1,
    );
    final covers = find.descendant(
      of: find.byType(PlaylistPocket),
      matching: find.byType(PocketSongCover),
    );
    expect(tester.widget<PocketSongCover>(covers).song.name, 'Song 199');
  });

  testWidgets(
    'an instant pocket still waits for a slow write before a second tap',
    (tester) async {
      final slow = _SlowPlaylists();
      playlists = slow;
      await open(tester, [pocketSong(1)], tier: MaterialMotionTier.low);
      await tester.tap(pocket('Late, 1 song'));
      await pumpFrames(tester, 3);
      await tester.tap(pocket('Late, 1 song'));
      slow._save.complete();
      await pumpFrames(tester, 3);
      expect(slow._removals, 1);
      expect(slow.songsOf('Late'), isEmpty);
      await tester.tap(pocket('Late, 0 songs'));
      await pumpFrames(tester, 3);
      expect(slow.songsOf('Late'), ['Song 1']);
    },
  );

  testWidgets('without animations the answer is there at once', (tester) async {
    await open(tester, [pocketSong(8)], still: true);
    await tester.tap(pocket('Late, 6 songs'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 1));
    await tester.pump();
    isChecked(tester, 'Late, 7 songs', true);
    await tester.pump(const Duration(milliseconds: 1));
    expect(tester.hasRunningAnimations, isFalse);
  });

  testWidgets('a rolling count keeps the same digits while they move', (
    tester,
  ) async {
    Future<void> show(int count, MaterialMotionTier tier) => tester.pumpWidget(
      MaterialApp(
        home: Center(
          child: MaterialMotionScope(
            tier: tier,
            child: RollingCount(value: count, text: '$count songs'),
          ),
        ),
      ),
    );
    await show(12, MaterialMotionTier.mid);
    await show(13, MaterialMotionTier.mid);
    final digit = find.text('3');
    final text = tester.widget<Text>(digit);
    final start = tester.getCenter(digit);
    await tester.pump(const Duration(milliseconds: 120));
    expect(tester.widget<Text>(digit), same(text));
    expect(tester.getCenter(digit).dy, lessThan(start.dy));
    await tester.pumpAndSettle();
    expect(find.text('13 songs'), findsOneWidget);
    await show(12, MaterialMotionTier.high);
    expect(find.text('2'), findsOneWidget);
    await show(12, MaterialMotionTier.low);
    expect(find.text('12 songs'), findsOneWidget);
    await show(11, MaterialMotionTier.low);
    expect(find.text('11 songs'), findsOneWidget);
  });

  for (final tier in [MaterialMotionTier.low, MaterialMotionTier.mid]) {
    testWidgets('a ${tier.name} pocket updates a batch without waiting for '
        'covers to arrive', (tester) async {
      await open(tester, [pocketSong(8), pocketSong(9)], tier: tier);
      await tester.tap(pocket('Late, 6 songs'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 16));
      isChecked(tester, 'Late, 8 songs', true);
      expect(playlists.songsOf('Late').last, 'Song 9');
      await pumpFrames(tester, 10);
      await tester.tap(pocket('Late, 8 songs'));
      await pumpFrames(tester, 10);
      isChecked(tester, 'Late, 6 songs', false);
      expect(playlists.songsOf('Late'), hasLength(6));
    });
  }

  testWidgets('turning off motion lands pending covers once', (tester) async {
    final key = GlobalKey<PocketFlightsState>();
    final motion = PocketMotion();
    addTearDown(motion.dispose);
    Widget page(bool still) => MaterialApp(
      home: MediaQuery(
        data: MediaQueryData(disableAnimations: still),
        child: PocketFlights(key: key, child: const SizedBox.expand()),
      ),
    );
    await tester.pumpWidget(page(false));
    var landed = 0;
    for (var i = 1; i <= 2; i++) {
      key.currentState!.intoPocket(
        pocketSong(i),
        from: const Rect.fromLTWH(100, 0, 40, 40),
        to: () => const Rect.fromLTWH(150, 300, 120, 120),
        motion: motion,
        wait: i * .1,
        onLanded: () => landed++,
      );
    }
    await tester.pump();
    expect(landed, 0);
    await tester.pumpWidget(page(true));
    expect(landed, 2);
    await tester.pumpAndSettle();
    expect(motion.cards.map((card) => card.song.name), ['Song 1', 'Song 2']);
    expect(landed, 2);
  });

  Invocation fadingImage(WidgetTester tester, Finder layer) {
    final canvas = TestRecordingCanvas();
    tester
        .widget<CustomPaint>(layer)
        .painter!
        .paint(canvas, tester.getSize(layer));
    return canvas.invocations
        .singleWhere((call) => call.invocation.memberName == #drawImageRect)
        .invocation;
  }

  testWidgets('the pocket sheet releases a fading image without a frame', (
    tester,
  ) async {
    final key = GlobalKey<PocketBodyFadeState>();
    final binding = tester.binding;
    final lifecycle = binding.handleAppLifecycleStateChanged;
    lifecycle(AppLifecycleState.resumed);
    addTearDown(() => lifecycle(AppLifecycleState.resumed));
    await tester.pumpWidget(
      MaterialApp(
        home: PocketBodyFade(
          key: key,
          child: const ColoredBox(color: Colors.teal),
        ),
      ),
    );
    final layer = find.descendant(
      of: find.byKey(key),
      matching: find.byType(CustomPaint),
    );
    key.currentState!.leave(null);
    await tester.pump();
    final first = fadingImage(tester, layer).positionalArguments[0] as ui.Image;
    binding.handleMemoryPressure();
    expect(first.debugDisposed, isTrue);
    await tester.pump();
    expect(layer, findsNothing);

    key.currentState!.leave(null);
    await tester.pump();
    final next = fadingImage(tester, layer).positionalArguments[0] as ui.Image;
    lifecycle(AppLifecycleState.inactive);
    expect(next.debugDisposed, isFalse);
    lifecycle(AppLifecycleState.hidden);
    lifecycle(AppLifecycleState.paused);
    lifecycle(AppLifecycleState.hidden);
    // A new playlist can finish while the app is still hidden.
    key.currentState!.leave(null);
    lifecycle(AppLifecycleState.inactive);
    lifecycle(AppLifecycleState.resumed);
    expect(next.debugDisposed, isTrue);
    await tester.pump();
    expect(layer, findsNothing);
  });

  testWidgets('only a high tier keeps a fading copy of the previous sheet', (
    tester,
  ) async {
    tester.view
      ..devicePixelRatio = 1
      ..physicalSize = const Size(5000, 80);
    addTearDown(tester.view.reset);
    final key = GlobalKey<PocketBodyFadeState>();
    Widget page(MaterialMotionTier tier) => MaterialApp(
      home: MaterialMotionScope(
        tier: tier,
        child: PocketBodyFade(
          key: key,
          child: const ColoredBox(color: Colors.red),
        ),
      ),
    );
    final layer = find.descendant(
      of: find.byKey(key),
      matching: find.byType(CustomPaint),
    );
    await tester.pumpWidget(page(MaterialMotionTier.mid));
    key.currentState!.leave(null);
    await tester.pump();
    expect(layer, findsNothing);
    await tester.pumpWidget(page(MaterialMotionTier.high));
    key.currentState!.leave(null);
    await tester.pump();
    expect(layer, findsOneWidget);
    final size = tester.getSize(layer);
    final draw = fadingImage(tester, layer);
    final source = draw.positionalArguments[1] as Rect;
    expect(source.width, lessThan(size.width));
    expect(
      source.width,
      closeTo(size.width * MaterialMotionTier.high.snapshotRatio(size, 1), 1),
    );
    expect(draw.positionalArguments[2], Offset.zero & size);
    await tester.pumpWidget(page(MaterialMotionTier.low));
    await tester.pump();
    expect(layer, findsNothing);
  });

  testWidgets('a new playlist does not inherit the keyboard selection', (
    tester,
  ) async {
    debugDesktopPlatformOverride = true;
    await open(tester, [pocketSong(8)], size: const Size(1280, 800));
    await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown);
    await tester.pump();
    await tester.tap(pocket('New playlist'));
    await pumpFrames(tester);
    await tester.enterText(find.byType(EditableText), 'Evening');
    await tester.pump();
    await tester.tap(find.byKey(const ValueKey('new-playlist-create')));
    await pumpFrames(tester, 50);
    expect(playlists.songsOf('Evening'), ['Song 8']);
    await tester.testTextInput.receiveAction(TextInputAction.done);
    await pumpFrames(tester, 30);
    expect(playlists.songsOf('Evening'), ['Song 8']);
    expect(playlists.songsOf('Late'), hasLength(6));
  });

  testWidgets('a computer picks with the keys', (tester) async {
    debugDesktopPlatformOverride = true;
    await open(tester, [pocketSong(8)], size: const Size(1280, 800));
    // The field has the focus from the start.
    await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown);
    await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown);
    await tester.testTextInput.receiveAction(TextInputAction.done);
    await pumpFrames(tester, 30);
    expect(playlists.songsOf('Older').last, 'Song 8');
    isChecked(tester, 'Older, 5 songs', true);

    // A name nobody has starts a playlist.
    await tester.enterText(find.byType(EditableText), 'Harbour');
    await tester.testTextInput.receiveAction(TextInputAction.done);
    await pumpFrames(tester);
    expect(find.byKey(const ValueKey('new-playlist-name')), findsOneWidget);
    debugDesktopPlatformOverride = null;
  });

  testWidgets('no playlists says so, and so does a failed read', (
    tester,
  ) async {
    playlists = PocketPlaylists([]);
    await open(tester, [pocketSong(8)]);
    expect(find.text('No playlists yet'), findsOneWidget);
    expect(pocket('New playlist'), findsOneWidget);

    await tester.pumpWidget(
      ProviderScope(
        key: UniqueKey(),
        overrides: [
          settingsProvider.overrideWith(FixedSettingsNotifier.new),
          libraryCollectionsProvider.overrideWith(() => PocketPlaylists([])),
          libraryPlaylistPickerSummariesProvider.overrideWith(
            (ref, request) async => throw StateError('unreadable'),
          ),
          playlistPocketSongsProvider.overrideWith((ref) async => const {}),
        ],
        child: MaterialApp(
          theme: AppTheme.dark(),
          localizationsDelegates: appLocalizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          home: Scaffold(body: PlaylistPocketSheet(tracks: [pocketSong(8)])),
        ),
      ),
    );
    await pumpFrames(tester);
    expect(find.text("Couldn't load your playlists"), findsOneWidget);
    expect(find.text('No playlists yet'), findsNothing);
  });
}
