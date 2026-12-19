import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:mornye/l10n/l10n.dart';
import 'package:mornye/models/settings.dart';
import 'package:mornye/models/track.dart';
import 'package:mornye/providers/library_collections_provider.dart';
import 'package:mornye/providers/settings_provider.dart';
import 'package:mornye/screens/playlist_reorder_page.dart';
import 'package:mornye/theme/mornye_theme.dart';
import 'package:mornye/widgets/app_icon.dart';
import 'package:mornye/widgets/create_playlist_sheet.dart';
import 'package:mornye/widgets/track_card.dart';

class _Settings extends SettingsNotifier {
  @override
  AppSettings build() => const AppSettings();
}

class _Collections extends LibraryCollectionsNotifier {
  final orders = <List<String>>[];
  final createdNames = <String>[];
  _Collections({this.failCreate = false});

  final bool failCreate;

  @override
  LibraryCollectionsState build() {
    final added = DateTime(2026, 10, 1);
    return LibraryCollectionsState(
      isLoaded: true,
      playlists: [
        UserPlaylistCollection(
          id: 'mix',
          name: 'Mix',
          createdAt: added,
          updatedAt: added,
          tracks: [
            for (final name in ['First', 'Second', 'Third'])
              CollectionTrackEntry(
                key: name,
                track: Track(
                  id: name,
                  name: name,
                  artistName: 'Artist',
                  albumName: 'Album',
                  duration: 180,
                ),
                addedAt: added,
              ),
          ],
        ),
      ],
    );
  }

  @override
  Future<bool> reorderPlaylistTracks(
    String playlistId,
    List<String> orderedKeys,
  ) async {
    orders.add(orderedKeys);
    return true;
  }

  @override
  Future<String> createPlaylist(String name) async {
    if (failCreate) throw StateError('disk full');
    createdNames.add(name);
    return name;
  }
}

Widget _app(Widget home, _Collections collections, {required bool mornye}) =>
    ProviderScope(
      overrides: [
        settingsProvider.overrideWith(_Settings.new),
        libraryCollectionsProvider.overrideWith(() => collections),
      ],
      child: MaterialApp(
        theme: mornye ? MornyeTheme.build(Brightness.light) : ThemeData(),
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        home: home,
      ),
    );

void main() {
  setUp(() => SharedPreferences.setMockInitialValues({}));
  setUpAll(() async {
    await (FontLoader('packages/cupertino_icons/CupertinoIcons')..addFont(
          rootBundle.load('packages/cupertino_icons/assets/CupertinoIcons.ttf'),
        ))
        .load();
  });

  testWidgets('a phone joins the rows to reorder as the playlist page does', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(393, 851);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      _app(
        const PlaylistReorderPage(playlistId: 'mix'),
        _Collections(),
        mornye: false,
      ),
    );
    await tester.pumpAndSettle();
    final segments = tester
        .widgetList<TrackCardSegment>(find.byType(TrackCardSegment))
        .toList();
    expect(
      [for (final s in segments) (s.first, s.last)],
      [(true, false), (false, false), (false, true)],
    );
    for (final card in tester.widgetList<TrackCard>(find.byType(TrackCard))) {
      expect(card.style, TrackCardStyle.filled);
    }
  });

  for (final mornye in [false, true]) {
    testWidgets('dragging a handle reorders and saves (Mornye: $mornye)', (
      tester,
    ) async {
      final collections = _Collections();
      await tester.pumpWidget(
        _app(
          Builder(
            builder: (context) => Scaffold(
              body: TextButton(
                onPressed: () => Navigator.of(context).push(
                  MaterialPageRoute<void>(
                    builder: (_) =>
                        const PlaylistReorderPage(playlistId: 'mix'),
                  ),
                ),
                child: const Text('open'),
              ),
            ),
          ),
          collections,
          mornye: mornye,
        ),
      );
      await tester.tap(find.text('open'));
      await tester.pumpAndSettle();
      expect(find.text('Save'), findsNothing);

      final handles = find.byWidgetPredicate(
        (widget) => widget is AppIcon && widget.icon == Icons.drag_handle,
      );
      expect(handles, findsNWidgets(3));
      final rowHeight =
          tester.getTopLeft(handles.at(1)).dy -
          tester.getTopLeft(handles.at(0)).dy;
      final gesture = await tester.startGesture(
        tester.getCenter(handles.at(2)),
      );
      await tester.pump();
      for (var step = 0; step < 10; step++) {
        await gesture.moveBy(Offset(0, -rowHeight * 0.25));
        await tester.pump();
      }
      await gesture.up();
      await tester.pumpAndSettle();

      await tester.tap(find.text('Save'));
      await tester.pumpAndSettle();
      expect(collections.orders, [
        ['Third', 'First', 'Second'],
      ]);
      expect(find.text('Playlist order saved'), findsOneWidget);
      expect(find.byType(PlaylistReorderPage), findsNothing);
    });

    testWidgets('create playlist offers three sources (Mornye: $mornye)', (
      tester,
    ) async {
      final collections = _Collections();
      await tester.pumpWidget(
        _app(
          Consumer(
            builder: (context, ref, _) => Scaffold(
              body: TextButton(
                onPressed: () => showCreatePlaylistSheet(context, ref),
                child: const Text('create'),
              ),
            ),
          ),
          collections,
          mornye: mornye,
        ),
      );
      await tester.tap(find.text('create'));
      await tester.pumpAndSettle();
      for (final title in [
        'Empty playlist',
        'From a folder',
        'Import playlist file',
      ]) {
        expect(find.text(title), findsOneWidget);
      }

      await tester.tap(find.text('Empty playlist'));
      await tester.pumpAndSettle();
      await tester.enterText(find.byType(EditableText), 'Evening');
      await tester.tap(find.text('Create'));
      await tester.pumpAndSettle();
      expect(collections.createdNames, ['Evening']);
    });

    testWidgets('a playlist that cannot be saved says so (Mornye: $mornye)', (
      tester,
    ) async {
      final collections = _Collections(failCreate: true);
      await tester.pumpWidget(
        _app(
          Consumer(
            builder: (context, ref, _) => Scaffold(
              body: TextButton(
                onPressed: () => showCreatePlaylistSheet(context, ref),
                child: const Text('create'),
              ),
            ),
          ),
          collections,
          mornye: mornye,
        ),
      );
      await tester.tap(find.text('create'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Empty playlist'));
      await tester.pumpAndSettle();
      await tester.enterText(find.byType(EditableText), 'Evening');
      await tester.tap(find.text('Create'));
      await tester.pumpAndSettle();
      expect(
        find.text("Couldn't create the playlist. Try again."),
        findsOneWidget,
      );
      expect(tester.takeException(), isNull);
    });
  }
}
