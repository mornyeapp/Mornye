import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mornye/l10n/l10n.dart';
import 'package:mornye/models/unified_library_item.dart';
import 'package:mornye/providers/album_gap_fill_provider.dart';
import 'package:mornye/providers/album_track_sort_provider.dart';
import 'package:mornye/providers/collection_suggestions_provider.dart';
import 'package:mornye/providers/download_history_provider.dart';
import 'package:mornye/providers/library_browse_provider.dart';
import 'package:mornye/providers/music_player_provider.dart';
import 'package:mornye/screens/downloaded_album_screen.dart';
import 'package:mornye/screens/local_album_screen.dart';
import 'package:mornye/services/album_gap_fill.dart';
import 'package:mornye/services/collection_suggestions.dart';
import 'package:mornye/services/library_database.dart';
import 'package:mornye/theme/app_theme.dart';
import 'package:mornye/theme/mornye_theme.dart';
import 'package:mornye/widgets/album_track_tile.dart';
import 'package:mornye/widgets/cover_viewer.dart';
import 'package:mornye/widgets/disc_separator_chip.dart';
import 'package:mornye/widgets/local_library_artwork_builder.dart';
import 'package:mornye/widgets/queue_swipe.dart';
import 'package:mornye/widgets/track_card.dart';
import 'package:shared_preferences/shared_preferences.dart';

class _Song extends LocalLibraryItem {
  _Song(int disc, int number)
    : super(
        id: '$disc-$number',
        trackName: 'Song $disc-$number',
        artistName: 'Artist',
        albumName: 'Album',
        filePath: '/missing/$disc-$number.flac',
        scannedAt: DateTime(2026),
        discNumber: disc,
        trackNumber: number,
      );

  int coverReads = 0;

  @override
  String? get coverPath {
    coverReads++;
    return null;
  }
}

class _Player extends MusicPlayerController {
  final queued = <UnifiedLibraryItem>[];

  @override
  Future<void> enqueueLibraryItems(
    List<UnifiedLibraryItem> items, {
    bool playNext = false,
  }) async {
    expect(playNext, isTrue);
    queued.addAll(items);
  }
}

void main() {
  for (final mornye in [false, true]) {
    for (final downloaded in [false, true]) {
      testWidgets('long album builds discs and related songs near the viewport '
          '(downloaded=$downloaded, Mornye=$mornye)', (tester) async {
        SharedPreferences.setMockInitialValues({});
        tester.view.physicalSize = const Size(430, 900);
        tester.view.devicePixelRatio = 1;
        addTearDown(tester.view.reset);
        final tracks = [
          for (var disc = 32; disc >= 1; disc--)
            for (final number in [2, 1]) _Song(disc, number),
        ];
        var suggestions = 0;
        var related = 0;
        final gap = Completer<AlbumGap?>();
        final player = _Player();
        await tester.pumpWidget(
          ProviderScope(
            overrides: [
              musicPlayerControllerProvider.overrideWithValue(player),
              libraryAlbumGapProvider.overrideWith((_, _) => gap.future),
              queueSwipeEnabledProvider.overrideWithValue(true),
              downloadedAlbumTracksProvider.overrideWith(
                (_, _) async => [
                  for (final item in tracks)
                    DownloadHistoryItem(
                      id: item.id,
                      trackName: item.trackName,
                      artistName: item.artistName,
                      albumName: item.albumName,
                      filePath: item.filePath,
                      service: 'example',
                      downloadedAt: item.scannedAt,
                      discNumber: item.discNumber,
                      trackNumber: item.trackNumber,
                    ),
                ],
              ),
              libraryBrowsePageLoaderProvider.overrideWithValue((_) async {
                related++;
                return const LibraryBrowsePage([]);
              }),
              collectionSuggestionsProvider.overrideWith((_, _) async {
                suggestions++;
                return CollectionSuggestions.empty;
              }),
            ],
            child: MaterialApp(
              theme: mornye
                  ? MornyeTheme.build(Brightness.light)
                  : AppTheme.light(),
              localizationsDelegates: AppLocalizations.localizationsDelegates,
              supportedLocales: AppLocalizations.supportedLocales,
              home: downloaded
                  ? const DownloadedAlbumScreen(
                      albumName: 'Album',
                      artistName: 'Artist',
                    )
                  : LocalAlbumScreen(
                      albumName: 'Album',
                      artistName: 'Artist',
                      tracks: tracks,
                    ),
            ),
          ),
        );
        await tester.pumpAndSettle();
        final labels = find.byType(DiscSeparatorChip, skipOffstage: false);
        final tiles = find.byType(AlbumTrackTile, skipOffstage: false);
        expect(labels.evaluate().length, lessThan(10));
        expect(tiles.evaluate().length, lessThan(20));
        expect((suggestions, related), (0, 0));
        expect(find.text('Song 1-1'), findsOneWidget);

        // A complete album has no new controls when its tag check finishes.
        final mounted = tester.widgetList<AlbumTrackTile>(tiles).toSet();
        gap.complete(null);
        await tester.pump();
        await tester.pump();
        final current = tester.widgetList<AlbumTrackTile>(tiles).toSet();
        expect(current.length, mounted.length);
        expect(current.difference(mounted).length, 0);

        int reads() => tracks.fold(0, (sum, song) => sum + song.coverReads);
        final before = reads();
        final screen = downloaded ? DownloadedAlbumScreen : LocalAlbumScreen;
        final cover = find.byWidgetPredicate(
          (widget) =>
              widget is Icon && widget.icon == Icons.album && widget.size == 48,
        );
        final image = tester.widget(cover.first);
        tester.element(find.byType(screen)).markNeedsBuild();
        await tester.pump();
        expect(reads() - before, 0);
        expect(tester.widget(cover.first), same(image));

        await tester.scrollUntilVisible(find.text('Song 32-2'), 500);
        await tester.pumpAndSettle();
        expect(
          tester.widgetList<DiscSeparatorChip>(labels).last.discNumber,
          32,
        );
        for (final number in [1, 2]) {
          final segment = tester.widget<TrackCardSegment>(
            find.byKey(ValueKey('32-$number')),
          );
          expect(segment.first, number == 1);
          expect(segment.last, number == 2);
        }
        expect((suggestions, related), (1, 1));
        await tester.scrollUntilVisible(find.text('Song 1-1'), -500);
        await tester.pumpAndSettle();
        expect(find.text('Song 1-1'), findsOneWidget);
        // The first track may already be visible below a collapsed header.
        Scrollable.of(tester.element(tiles.first)).position.jumpTo(0);
        await tester.pumpAndSettle();
        CoverViewerTap coverTap() =>
            tester.widget<CoverViewerTap>(find.byType(CoverViewerTap).first);
        expect(coverTap().songFile, '/missing/1-1.flac');
        // A custom order crosses discs and drops the separators.
        final container = ProviderScope.containerOf(
          tester.element(tiles.first),
        );
        container
            .read(albumTrackChoicesProvider.notifier)
            .setCustom((album: 'Album', artist: 'Artist'), ['Song 32-2']);
        await tester.pumpAndSettle();
        expect(labels, findsNothing);
        final first = tester.widget<AlbumTrackTile>(tiles.first);
        expect(first.trackName, 'Song 32-2');
        expect(coverTap().songFile, '/missing/32-2.flac');
        expect(coverTap().enabled, isFalse);
        if (!downloaded) {
          final artwork = tester.widget<LocalLibraryArtworkBuilder>(
            find.byType(LocalLibraryArtworkBuilder).first,
          );
          expect(artwork.filePath, '/missing/32-2.flac');
        }
        await first.queueSwipe!.enqueue(playNext: true);
        final queued = player.queued.single;
        expect(
          downloaded ? queued.historyItem?.id : queued.localItem?.id,
          '32-2',
        );
        await tester.scrollUntilVisible(find.text('Song 32-1'), 500);
        await tester.pumpAndSettle();
        expect((suggestions, related), (1, 1));
        expect(tester.takeException(), isNull);
      });
    }
  }
}
