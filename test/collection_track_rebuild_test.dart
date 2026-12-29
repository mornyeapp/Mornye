import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mornye/l10n/l10n.dart';
import 'package:mornye/models/download_item.dart';
import 'package:mornye/models/track.dart';
import 'package:mornye/providers/download_queue_provider.dart';
import 'package:mornye/providers/library_collections_provider.dart';
import 'package:mornye/providers/music_player_provider.dart';
import 'package:mornye/providers/recent_access_provider.dart';
import 'package:mornye/providers/settings_provider.dart';
import 'package:mornye/screens/album_screen.dart';
import 'package:mornye/screens/playlist_screen.dart';
import 'package:mornye/theme/app_theme.dart';
import 'package:mornye/theme/mornye_theme.dart';
import 'package:mornye/utils/desktop_platform.dart';
import 'package:mornye/widgets/album_detail_header.dart';
import 'package:mornye/widgets/collection_hero/hero_buttons.dart';
import 'package:mornye/widgets/desktop/track_table.dart';
import 'package:mornye/widgets/in_library_badge.dart';
import 'package:mornye/widgets/loaded_sliver_fade_in.dart';
import 'package:mornye/widgets/mornye_chrome.dart';
import 'package:mornye/widgets/track_list_tile.dart';
import 'package:mornye/widgets/track_detail_actions.dart';

import 'support/fixed_settings.dart';
import 'support/hero_search.dart';
import 'support/tooltip_finder.dart';

const _track = Track(
  id: 'example-track',
  name: 'Example song',
  artistName: 'Example artist',
  albumName: 'Example album',
  duration: 180,
);

class _Collections extends LibraryCollectionsNotifier {
  var _batchCalls = 0;
  @override
  LibraryCollectionsState build() => LibraryCollectionsState(isLoaded: true);

  CollectionTrackEntry get _entry => CollectionTrackEntry(
    key: trackCollectionKey(_track),
    track: _track,
    addedAt: DateTime.utc(2026),
  );

  void publishWishlist() => state = state.copyWith(wishlist: [_entry]);
  void publishLoved() => state = state.copyWith(loved: [_entry]);

  @override
  Future<({bool removed, int count})> toggleLovedTracks(
    Iterable<Track> tracks,
  ) async {
    _batchCalls++;
    final removed = state.loved.isNotEmpty;
    state = state.copyWith(loved: removed ? [] : [_entry]);
    return (removed: removed, count: 1);
  }
}

class _Recent extends RecentAccessNotifier {
  @override
  RecentAccessState build() => const RecentAccessState(isLoaded: true);

  @override
  void recordAlbumAccess({
    required String id,
    required String name,
    String? artistName,
    String? imageUrl,
    String? providerId,
  }) {}
}

Widget _app(ProviderContainer container, Widget child, {bool mornye = false}) =>
    UncontrolledProviderScope(
      container: container,
      child: MaterialApp(
        theme: mornye ? MornyeTheme.build(Brightness.light) : AppTheme.light(),
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        home: Scaffold(body: child),
      ),
    );

void main() {
  testWidgets(
    'queue progress leaves track rows untouched but membership updates',
    (tester) async {
      var lookup = const DownloadQueueLookup.empty();
      final snapshot = Provider<DownloadQueueLookup>((ref) => lookup);
      final container = ProviderContainer(
        overrides: [
          settingsProvider.overrideWith(FixedSettingsNotifier.new),
          libraryCollectionsProvider.overrideWith(_Collections.new),
          currentMediaItemProvider.overrideWithBuild(
            (ref, notifier) => Stream.value(null),
          ),
          downloadQueueLookupProvider.overrideWith(
            (ref) => ref.watch(snapshot),
          ),
        ],
      );
      addTearDown(container.dispose);
      await tester.pumpWidget(
        _app(
          container,
          TrackListTile(
            track: _track,
            history: Provider((_) => false),
            onDownload: ({bool forceQualityPicker = false}) {},
            leading: const Text('1'),
          ),
        ),
      );
      await tester.pumpAndSettle();
      var builds = 0;
      final previous = debugOnRebuildDirtyWidget;
      debugOnRebuildDirtyWidget = (element, builtOnce) {
        previous?.call(element, builtOnce);
        if (element.widget is TrackListTile) builds++;
      };
      addTearDown(() => debugOnRebuildDirtyWidget = previous);
      var item = DownloadItem(
        id: 'example-download',
        track: _track,
        service: 'example-provider',
        createdAt: DateTime.utc(2026),
      );
      Future<void> publish() async {
        lookup = DownloadQueueLookup.fromItems([item]);
        container.invalidate(snapshot);
        await tester.pump();
      }

      await publish();
      expect(builds, 1);
      builds = 0;
      for (var tick = 1; tick <= 30; tick++) {
        item = item.copyWith(
          progress: tick / 30,
          bytesReceived: tick * 1024,
          status: DownloadStatus.downloading,
        );
        await publish();
      }
      expect(builds, 0);
      lookup = const DownloadQueueLookup.empty();
      container.invalidate(snapshot);
      await tester.pump();
      expect(builds, 1);
      expect(find.text('Example song'), findsOneWidget);
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox());
    },
  );

  for (final mornye in [false, true]) {
    testWidgets(
      'Love All action keeps its add/remove feedback in Mornye=$mornye',
      (tester) async {
        final collections = _Collections();
        final container = ProviderContainer(
          overrides: [
            libraryCollectionsProvider.overrideWith(() => collections),
          ],
        );
        addTearDown(container.dispose);
        await tester.pumpWidget(
          _app(
            container,
            Consumer(
              builder: (context, ref, _) => TextButton(
                onPressed: () => loveAllTracks(context, ref, [_track]),
                child: const Text('Apply'),
              ),
            ),
            mornye: mornye,
          ),
        );
        await tester.tap(find.text('Apply'));
        await tester.pumpAndSettle();
        final context = tester.element(find.text('Apply'));
        expect(
          find.text(context.l10n.snackbarAddedTracksToLoved(1)),
          findsOneWidget,
        );
        // The Mornye style shows its glass message, not a plain bar.
        expect(
          find.ancestor(
            of: find.text(context.l10n.snackbarAddedTracksToLoved(1)),
            matching: find.byType(MornyeGlassPanel),
          ),
          mornye ? findsOneWidget : findsNothing,
        );
        ScaffoldMessenger.of(context).removeCurrentSnackBar();
        await tester.pumpAndSettle();
        await tester.tap(find.text('Apply'));
        await tester.pumpAndSettle();
        expect(
          find.text(context.l10n.snackbarRemovedTracksFromLoved(1)),
          findsOneWidget,
        );
        expect(collections._batchCalls, 2);
        expect(tester.takeException(), isNull);
      },
    );

    for (final album in [false, true]) {
      Future<ProviderContainer> pumpPage(
        WidgetTester tester,
        _Collections collections, {
        List<Track> tracks = const [_track],
        Provider<bool>? downloaded,
        List<int>? historyBatches,
        List<String>? historyStarts,
        bool desktop = false,
      }) async {
        if (desktop) {
          debugDesktopPlatformOverride = true;
          addTearDown(() => debugDesktopPlatformOverride = null);
        }
        tester.view.physicalSize = Size(desktop ? 1280 : 430, 1000);
        tester.view.devicePixelRatio = 1;
        addTearDown(tester.view.reset);
        final container = ProviderContainer(
          overrides: [
            settingsProvider.overrideWith(FixedSettingsNotifier.new),
            libraryCollectionsProvider.overrideWith(() => collections),
            recentAccessProvider.overrideWith(_Recent.new),
            currentMediaItemProvider.overrideWithBuild(
              (ref, notifier) => Stream.value(null),
            ),
            downloadQueueLookupProvider.overrideWithValue(
              const DownloadQueueLookup.empty(),
            ),
            downloadHistoryVisibleBatchExistsProvider.overrideWith((
              ref,
              request,
            ) {
              historyBatches?.add(request.tracks.length);
              historyStarts?.add(request.tracks.first.trackName);
              return {
                if (downloaded != null && ref.watch(downloaded))
                  request.lookupKeys.first,
              };
            }),
          ],
        );
        addTearDown(container.dispose);
        await tester.pumpWidget(
          _app(
            container,
            album
                ? AlbumScreen(
                    albumId: 'example-album',
                    albumName: 'Example album',
                    tracks: tracks,
                  )
                : PlaylistScreen(
                    playlistName: 'Example playlist',
                    tracks: tracks,
                  ),
            mornye: mornye,
          ),
        );
        await tester.pumpAndSettle();
        return container;
      }

      final page = album ? 'album' : 'playlist';
      // Cover both the Mornye album's marked rows and the Material table.
      if (mornye == album) {
        testWidgets('desktop $page checks history by original row', (
          tester,
        ) async {
          final batches = <int>[];
          final starts = <String>[];
          var saved = false;
          final snapshot = Provider<bool>((ref) => saved);
          final container = await pumpPage(
            tester,
            _Collections(),
            desktop: true,
            tracks: [
              for (var i = 0; i < 4000; i++)
                _track.copyWith(id: 'track-$i', name: 'Song $i'),
            ],
            historyBatches: batches,
            historyStarts: starts,
            downloaded: snapshot,
          );
          expect(batches, [64]);
          if (!album) {
            await tester.enterText(
              find.byKey(const ValueKey('collection-find-field')),
              '3968',
            );
            await tester.pumpAndSettle();
            // The block before it starts early.
            expect(batches, [64, 32, 64]);
            expect(find.text('Song 3968'), findsOneWidget);
          }
          SliverTrackTable table() =>
              tester.widget(find.byType(SliverTrackTable));
          final rows = table().rows;
          expect(rows.first.title, album ? 'Song 0' : 'Song 3968');
          expect(find.byType(InLibraryBadge), findsNothing);
          saved = true;
          container.invalidate(snapshot);
          await tester.pumpAndSettle();
          expect(find.byType(InLibraryBadge), findsOneWidget);
          expect(table().rows, same(rows));
          if (album) {
            await tester.tap(find.text('Song 0'));
            await tester.pumpAndSettle();
            expect(table().markedRow?.value, rows.first.id);
            final scroll = Scrollable.of(
              tester.element(find.text('Song 0')),
            ).position;
            scroll.jumpTo(8000);
            await tester.pumpAndSettle();
            expect(find.text('Song 0'), findsNothing);
            expect(table().markedRow?.value, rows.first.id);
            starts.clear();
            scroll.jumpTo(0);
            await tester.pumpAndSettle();
            expect(find.text('Song 0'), findsOneWidget);
            expect(starts, isNot(contains('Song 0')));
          }
          await tester.pumpWidget(const SizedBox());
        });
      }
      if (!mornye) {
        testWidgets('long $page checks history near the visible rows', (
          tester,
        ) async {
          final tracks = [
            for (var i = 0; i < 4000; i++)
              _track.copyWith(id: 'track-$i', name: 'Song $i'),
          ];
          final batches = <int>[];
          var saved = false;
          final snapshot = Provider<bool>((ref) => saved);
          final container = await pumpPage(
            tester,
            _Collections(),
            tracks: tracks,
            historyBatches: batches,
            downloaded: snapshot,
          );
          expect(batches, [64]);
          final rows = find.byType(TrackListTile);
          expectHeroSearchSkipsList(
            tester,
            find
                .ancestor(
                  of: rows.first,
                  matching: find.byType(LoadedSliverFadeIn),
                )
                .first,
          );
          final scroll = Scrollable.of(tester.element(rows.first)).position;
          for (final offset in [6000.0, 12000.0, 0.0]) {
            scroll.jumpTo(offset);
            await tester.pump();
            final first = tester.widget<TrackListTile>(rows.first);
            expect(first.queue, same(tracks));
            expect(first.track, same(tracks[first.queueIndex]));
            expect(first.queueIndex, offset == 0 ? 0 : greaterThan(64));
          }
          expect(batches.length, greaterThan(1));
          expect(batches, everyElement(lessThanOrEqualTo(64)));
          saved = true;
          container.invalidate(snapshot);
          await tester.pumpAndSettle();
          expect(find.byType(InLibraryBadge), findsOneWidget);
          await tester.pumpWidget(const SizedBox());
        });
      }

      testWidgets('history updates one $page row in Mornye=$mornye', (
        tester,
      ) async {
        var downloaded = false;
        final snapshot = Provider<bool>((ref) => downloaded);
        final container = await pumpPage(
          tester,
          _Collections(),
          tracks: [
            _track,
            _track.copyWith(id: 'other', name: 'Other'),
          ],
          downloaded: snapshot,
        );
        expect(find.byType(TrackListTile), findsNWidgets(2));
        expect(find.byType(InLibraryBadge), findsNothing);
        var pages = 0;
        final rebuilt = <String>[];
        final previous = debugOnRebuildDirtyWidget;
        debugOnRebuildDirtyWidget = (element, builtOnce) {
          previous?.call(element, builtOnce);
          final widget = element.widget;
          if (widget is AlbumScreen || widget is PlaylistScreen) pages++;
          if (widget is TrackListTile) rebuilt.add(widget.track.id);
        };
        addTearDown(() => debugOnRebuildDirtyWidget = previous);
        downloaded = true;
        container.invalidate(snapshot);
        await tester.pumpAndSettle();
        expect(pages, 0);
        expect(rebuilt, [_track.id]);
        expect(find.byType(InLibraryBadge), findsOneWidget);
        await tester.pumpWidget(const SizedBox());
      });

      testWidgets('Love All isolates the $page page in Mornye=$mornye', (
        tester,
      ) async {
        final collections = _Collections();
        await pumpPage(tester, collections);
        var pageBuilds = 0;
        var actionBuilds = 0;
        final previous = debugOnRebuildDirtyWidget;
        debugOnRebuildDirtyWidget = (element, builtOnce) {
          previous?.call(element, builtOnce);
          if (element.widget is AlbumScreen ||
              element.widget is PlaylistScreen) {
            pageBuilds++;
          }
          if (element.widget case HeaderCircleButton() || HeroRowButton()) {
            actionBuilds++;
          }
        };
        addTearDown(() => debugOnRebuildDirtyWidget = previous);
        collections.publishWishlist();
        await tester.pumpAndSettle();
        expect(pageBuilds, 0);
        expect(actionBuilds, 0);
        collections.publishLoved();
        await tester.pumpAndSettle();
        expect(pageBuilds, 0);
        expect(actionBuilds, greaterThan(0));
        final context = tester.element(find.byType(Scaffold).first);
        expect(
          findByTooltip(context.l10n.trackOptionRemoveFromLoved),
          findsWidgets,
        );
        expect(tester.takeException(), isNull);
        await tester.pumpWidget(const SizedBox());
      });
    }
  }
}
