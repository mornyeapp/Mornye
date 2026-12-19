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
import 'package:mornye/widgets/album_detail_header.dart';
import 'package:mornye/widgets/in_library_badge.dart';
import 'package:mornye/widgets/mornye_chrome.dart';
import 'package:mornye/widgets/track_list_tile.dart';
import 'package:mornye/widgets/track_detail_actions.dart';

import 'support/fixed_settings.dart';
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
      }) async {
        tester.view.physicalSize = const Size(430, 1000);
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
            downloadHistoryVisibleBatchExistsProvider.overrideWith(
              (ref, request) => {
                if (downloaded != null && ref.watch(downloaded))
                  request.lookupKeys.first,
              },
            ),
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
          if (element.widget is HeaderCircleButton) actionBuilds++;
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
        final context = tester.element(find.byType(HeaderCircleButton).first);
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
