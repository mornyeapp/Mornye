import 'dart:async';

import 'package:audio_service/audio_service.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mornye/l10n/app_localizations.dart';
import 'package:mornye/models/library_database_models.dart';
import 'package:mornye/models/settings.dart';
import 'package:mornye/models/unified_library_item.dart';
import 'package:mornye/providers/download_queue_provider.dart';
import 'package:mornye/providers/library_artist_songs_provider.dart';
import 'package:mornye/providers/library_browse_provider.dart';
import 'package:mornye/providers/music_player_provider.dart';
import 'package:mornye/providers/settings_provider.dart';
import 'package:mornye/screens/library_artist_screen.dart';
import 'package:mornye/screens/mornye_library_screen.dart'
    show LibraryBrowseArtwork;
import 'package:mornye/services/playable_media.dart' show PlayableMedia;
import 'package:mornye/theme/app_theme.dart';
import 'package:mornye/theme/mornye_theme.dart';
import 'package:mornye/utils/android_tv.dart';
import 'package:mornye/utils/desktop_platform.dart';
import 'package:mornye/widgets/album_detail_header.dart';
import 'package:mornye/widgets/collection_hero/album_carousel.dart';
import 'package:mornye/widgets/collection_hero/album_row.dart';
import 'package:mornye/widgets/collection_hero/hero_buttons.dart';
import 'package:mornye/widgets/library_view_toggle.dart';
import 'package:mornye/widgets/row_player.dart';
import 'package:mornye/widgets/track_card.dart';

import 'support/counting_list.dart';
import 'support/fixed_settings.dart';
import 'support/hero_search.dart';

const _album = LibraryBrowseEntry(
  source: 'local',
  key: 'first album|ana',
  name: 'First Album',
  artist: 'Ana',
  samplePath: '',
  trackCount: 2,
);

UnifiedLibraryItem _song(String id) => UnifiedLibraryItem.fromLocalLibrary(
  LocalLibraryItem(
    id: id,
    trackName: 'Song $id',
    artistName: 'Ana',
    albumName: 'Album $id',
    // Network songs need no file on disk to play.
    filePath: 'network://example/$id.flac',
    scannedAt: DateTime(2026, 11, 17),
    duration: 200,
  ),
);

class _History extends DownloadHistoryNotifier {
  @override
  DownloadHistoryState build() => DownloadHistoryState();
}

class _Player implements MusicPlayerController {
  final queues = <List<String>>[];

  @override
  Future<void> playAll(
    List<PlayableMedia> items, {
    int initialIndex = 0,
    Duration? initialPosition,
  }) async => queues.add([for (final media in items) media.source]);

  @override
  Future<void> setShuffle(bool enabled) async {}

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

const _phone = Size(390, 844);

/// [mornye] is the page on a television, the only one with a switch.
Future<_Player> _pump(
  WidgetTester tester, {
  required bool mornye,
  List<UnifiedLibraryItem>? tracks,
  Stream<MediaItem?>? current,
  Size size = _phone,
}) async {
  debugAndroidTvOverride = mornye;
  addTearDown(() => debugAndroidTvOverride = null);
  tester.view.physicalSize = size;
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  final player = _Player();
  final artists = <String>[];
  await tester.pumpWidget(
    ProviderScope(
      overrides: [
        settingsProvider.overrideWith(
          () => FixedSettingsNotifier(
            const AppSettings(listeningStatisticsEnabled: false),
          ),
        ),
        downloadHistoryProvider.overrideWith(_History.new),
        if (current != null) ...[
          currentMediaItemProvider.overrideWithBuild((_, _) => current),
          playbackPlayingProvider.overrideWithValue(true),
        ],
        libraryBrowsePageLoaderProvider.overrideWithValue((request) async {
          artists.add(request.browse.artist ?? '');
          return const LibraryBrowsePage([_album]);
        }),
        libraryArtistSongsProvider.overrideWith(
          (ref, artist) async =>
              artist == 'Ana' ? tracks ?? [_song('a1'), _song('a2')] : const [],
        ),
        musicPlayerControllerProvider.overrideWithValue(player),
      ],
      child: MaterialApp(
        theme: mornye ? MornyeTheme.build(Brightness.dark) : AppTheme.dark(),
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        home: const LibraryArtistScreen(artist: 'Ana'),
      ),
    ),
  );
  await _settle(tester);
  expect(artists.toSet(), mornye ? {'Ana'} : isEmpty);
  return player;
}

Future<void> _settle(WidgetTester tester) async {
  for (var i = 0; i < 12; i++) {
    await tester.pump(const Duration(milliseconds: 100));
  }
}

void main() {
  testWidgets('playback changes do not rescan the artist song list', (
    tester,
  ) async {
    final songs = CountingList([for (var i = 0; i < 4000; i++) _song('$i')]);
    final media = StreamController<MediaItem?>();
    addTearDown(media.close);
    await _pump(tester, mornye: true, tracks: songs, current: media.stream);
    // A connected group lays out each label twice.
    await tester.tap(find.text('Songs').hitTestable().first);
    await _settle(tester);
    Future<void> play(String id) async {
      media.add(
        MediaItem(
          id: id,
          title: 'Song $id',
          extras: {'source': 'network://example/$id.flac'},
        ),
      );
      await _settle(tester);
    }

    await play('other');
    songs.reads = 0;
    final actions = find.byType(AlbumPlayActions);
    await play('3999');
    expect(tester.widget<AlbumPlayActions>(actions).isPlaying, isTrue);
    await play('outside');
    expect(tester.widget<AlbumPlayActions>(actions).isPlaying, isFalse);
    expect(songs.reads, 0);
    expectHeroSearchSkipsList(tester, find.byType(RowPlayerHeroes));
  });

  for (final (name, size, desktop, row) in [
    ('phone', _phone, false, false),
    ('upright tablet', const Size(800, 1280), false, true),
    ('lying tablet', const Size(1280, 800), false, true),
    ('computer', const Size(1200, 900), true, true),
  ]) {
    testWidgets('a Material $name shows an artist\'s albums and songs on one '
        'page, without rescanning the songs as they play', (tester) async {
      debugDesktopPlatformOverride = desktop;
      addTearDown(() => debugDesktopPlatformOverride = null);
      final songs = CountingList([for (var i = 0; i < 4000; i++) _song('$i')]);
      final media = StreamController<MediaItem?>();
      addTearDown(media.close);
      final player = await _pump(
        tester,
        mornye: false,
        tracks: songs,
        current: media.stream,
        size: size,
      );
      expect(find.byType(LibraryViewToggle), findsNothing);
      expect(find.byType(row ? AlbumRow : AlbumCarousel), findsOneWidget);
      expect(find.bySemanticsLabel('Show all Albums'), findsOneWidget);
      expect(find.text('Songs'), findsOneWidget);

      final play = find.byType(HeroMainButton);
      expect(play, findsOneWidget);
      for (final (id, playing) in [
        ('other', false),
        ('3999', true),
        ('outside', false),
      ]) {
        // The first song to play indexes the list once.
        if (id == '3999') songs.reads = 0;
        media.add(
          MediaItem(
            id: id,
            title: 'Song $id',
            extras: {'source': 'network://example/$id.flac'},
          ),
        );
        await _settle(tester);
        expect(tester.widget<HeroMainButton>(play).playing, playing);
      }
      expect(songs.reads, 0);
      if (!desktop) {
        // A phone's songs start below the screen.
        expectHeroSearchSkipsList(
          tester,
          find.byType(RowPlayerHeroes, skipOffstage: false),
        );
      }

      await tester.tap(play);
      await _settle(tester);
      expect(player.queues.single, hasLength(4000));

      // Every album in the grid the shelf used to be.
      await tester.tap(find.bySemanticsLabel('Show all Albums'));
      await _settle(tester);
      expect(find.byType(LibraryBrowseArtwork), findsOneWidget);
      expect(find.text('First Album'), findsOneWidget);
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox());
      await tester.pump(const Duration(seconds: 5));
    });
  }

  testWidgets('an artist\'s albums start on the page edge', (tester) async {
    await _pump(tester, mornye: true);
    final cover = tester.getRect(find.byType(LibraryBrowseArtwork));
    expect(cover.left, 20);
  });

  testWidgets('a television opens an artist on their albums and switches to '
      'all their songs', (tester) async {
    final player = await _pump(tester, mornye: true);

    expect(find.text('Ana'), findsWidgets);
    expect(find.text('First Album'), findsOneWidget);
    expect(find.byType(TrackCard), findsNothing);
    expect(find.text('Artist Page'), findsOneWidget);

    // A connected group lays out each label twice.
    await tester.tap(find.text('Songs').hitTestable().first);
    await _settle(tester);

    expect(find.text('First Album'), findsNothing);
    expect(find.byType(TrackCard), findsNWidgets(2));
    expect(find.text('Song a1'), findsOneWidget);
    expect(find.text('2 songs'), findsOneWidget);
    // The switch and the artist link stay on the songs view.
    expect(find.text('Artist Page'), findsOneWidget);

    await tester.tap(find.text('Play'));
    await _settle(tester);
    expect(player.queues.single, [
      'network://example/a1.flac',
      'network://example/a2.flac',
    ]);

    await tester.tap(find.text('Albums').hitTestable().first);
    await _settle(tester);
    expect(find.text('First Album'), findsOneWidget);
    expect(find.byType(TrackCard), findsNothing);
    expect(tester.takeException(), isNull);
  });
}
