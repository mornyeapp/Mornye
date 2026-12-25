import 'package:flutter/services.dart' show LogicalKeyboardKey;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mornye/l10n/l10n.dart';
import 'package:mornye/models/track.dart';
import 'package:mornye/providers/library_collections_provider.dart';
import 'package:mornye/providers/settings_provider.dart';
import 'package:mornye/theme/app_theme.dart';
import 'package:mornye/utils/desktop_platform.dart';
import 'package:mornye/widgets/playlist_picker_sheet.dart';
import 'package:mornye/widgets/playlist_pocket/playlist_pocket.dart';
import 'package:mornye/widgets/playlist_pocket/playlist_pocket_sheet.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'support/fixed_settings.dart';
import 'support/pocket_playlists.dart';
import 'support/pump_frames.dart';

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
          builder: (context, child) => MediaQuery(
            data: MediaQuery.of(context).copyWith(disableAnimations: still),
            child: child!,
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
    // The one used last comes first, behind New playlist.
    final starts = [
      for (final label in ['New playlist', 'Late, 6 tracks', 'Older, 4 tracks'])
        tester.getTopLeft(pocket(label)).dx,
    ];
    expect(starts, [...starts]..sort());
    isChecked(tester, 'Late, 6 tracks', false);

    await tester.tap(pocket('Older, 4 tracks'));
    await pumpFrames(tester, 30);
    expect(playlists.songsOf('Older').last, 'Song 8');
    isChecked(tester, 'Older, 5 tracks', true);
    // The pockets stay where they are.
    expect(tester.getTopLeft(pocket('Older, 5 tracks')).dx, starts.last);
    expect(find.byType(PlaylistPocketSheet), findsOneWidget);

    await tester.tap(pocket('Older, 5 tracks'));
    await pumpFrames(tester, 30);
    expect(playlists.songsOf('Older'), hasLength(4));
    isChecked(tester, 'Older, 4 tracks', false);
    expect(tester.takeException(), isNull);
  });

  testWidgets('a song that was there before returns to its place', (
    tester,
  ) async {
    await open(tester, [pocketSong(1)]);
    isChecked(tester, 'Late, 6 tracks', true);
    await tester.tap(pocket('Late, 6 tracks'));
    await pumpFrames(tester, 30);
    expect(playlists.songsOf('Late'), isNot(contains('Song 1')));
    await tester.tap(pocket('Late, 5 tracks'));
    await pumpFrames(tester, 30);
    expect(playlists.songsOf('Late'), [for (var i = 0; i < 6; i++) 'Song $i']);
    isChecked(tester, 'Late, 6 tracks', true);
  });

  testWidgets('a playlist that holds some of the songs takes the rest', (
    tester,
  ) async {
    await open(tester, [pocketSong(3), pocketSong(4), pocketSong(5)]);
    isChecked(tester, 'Late, 6 tracks', true);
    const some = 'Older, 1 of 3 in it';
    isChecked(tester, some, false);
    await tester.tap(pocket(some));
    await pumpFrames(tester, 40);
    expect(playlists.songsOf('Older'), [for (var i = 0; i < 6; i++) 'Song $i']);
    isChecked(tester, 'Older, 6 tracks', true);
  });

  testWidgets('a song that cannot be added leaves the pocket as it was', (
    tester,
  ) async {
    await open(tester, [pocketSong(8)]);
    playlists.failure = StateError('disk full');
    await tester.tap(pocket('Late, 6 tracks'));
    await pumpFrames(tester, 40);
    isChecked(tester, 'Late, 6 tracks', false);
    expect(find.textContaining('disk full'), findsOneWidget);

    playlists.failure = null;
    await tester.tap(pocket('Late, 6 tracks'));
    await pumpFrames(tester, 30);
    isChecked(tester, 'Late, 7 tracks', true);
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
    expect(pocket('Late, 6 tracks'), findsNothing);

    // Back is back to the pockets.
    await tester.binding.handlePopRoute();
    await pumpFrames(tester);
    expect(name, findsNothing);
    expect(pocket('Late, 6 tracks'), findsOneWidget);

    await tester.tap(pocket('New playlist'));
    await pumpFrames(tester);
    // Offered, not written: typing starts a name of its own.
    final field = tester.widget<TextField>(find.byType(TextField));
    expect(field.controller!.text, isEmpty);
    expect(field.decoration!.hintText, 'Given');
    await tester.enterText(find.byType(EditableText), 'Evening');
    await tester.tap(find.byKey(const ValueKey('new-playlist-create')));
    await pumpFrames(tester, 50);
    expect(playlists.names, ['Evening']);
    expect(playlists.songsOf('Evening'), ['Song 8', 'Song 9']);
    isChecked(tester, 'Evening, 2 tracks', true);
    expect(pocket('Late, 6 tracks'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('a playlist that cannot be made keeps its name', (tester) async {
    playlists.failure = StateError('disk full');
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
    playlists.failure = null;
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
    isChecked(tester, 'Late, 6 tracks', true);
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
    expect(pocket('Mix 13, 1 track'), findsOneWidget);
    expect(pocket('Mix 1, 1 track'), findsNothing);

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

  testWidgets('without animations the answer is there at once', (tester) async {
    await open(tester, [pocketSong(8)], still: true);
    await tester.tap(pocket('Late, 6 tracks'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 1));
    await tester.pump();
    isChecked(tester, 'Late, 7 tracks', true);
    await tester.pump(const Duration(milliseconds: 1));
    expect(tester.hasRunningAnimations, isFalse);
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
    isChecked(tester, 'Older, 5 tracks', true);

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
