import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mornye/l10n/app_localizations.dart';
import 'package:mornye/models/track.dart';
import 'package:mornye/providers/library_collections_provider.dart';
import 'package:mornye/providers/library_search_provider.dart';
import 'package:mornye/providers/local_library_provider.dart';
import 'package:mornye/services/library_search.dart';
import 'package:mornye/widgets/cached_cover_image.dart';
import 'package:mornye/widgets/library_search_results.dart';
import 'package:mornye/widgets/playlist_cover.dart';

import 'support/empty_library_lyrics.dart';

class _Collections extends LibraryCollectionsNotifier {
  _Collections(this.playlists);

  final List<UserPlaylistCollection> playlists;

  @override
  LibraryCollectionsState build() =>
      LibraryCollectionsState(playlists: playlists, isLoaded: true);
}

class _Revision extends Notifier<int> {
  @override
  int build() => 0;

  void bump() => state++;
}

CollectionTrackEntry _song(int id, {String? cover}) => CollectionTrackEntry(
  key: 'example:$id',
  addedAt: DateTime.utc(2026),
  track: Track(
    id: 'example:$id',
    name: 'Song $id',
    artistName: 'Example Artist',
    albumName: 'Example Album',
    duration: 180,
    source: 'example',
    coverUrl: cover,
  ),
);

/// Two songs: the first stores no cover, the second one names a file.
UserPlaylistCollection _playlist({bool loaded = true, int day = 1}) =>
    UserPlaylistCollection(
      id: 'mix',
      name: 'Desk Mix',
      createdAt: DateTime.utc(2026),
      updatedAt: DateTime.utc(2026, 1, day),
      tracks: loaded ? [_song(1), _song(2, cover: '/covers/second.jpg')] : [],
      tracksLoaded: loaded,
      trackKeys: {'example:1', 'example:2'},
    );

String _shownCover(WidgetTester tester) => tester
    .widget<LocalOrNetworkCoverImage>(find.byType(LocalOrNetworkCoverImage))
    .url;

void main() {
  test('the first song gives the cover, loaded or not', () {
    final summary = _playlist(loaded: false).copyWith(
      previewCover: 'https://example.com/first.jpg',
      tracksLoaded: false,
    );
    expect(summary.firstSongCover, 'https://example.com/first.jpg');
    expect(_playlist(loaded: false).firstSongCover, isNull);
    expect(_playlist().firstSongCover, isNull);
    // The cover it was listed with goes with its last song.
    expect(summary.copyWith(tracks: const []).firstSongCover, isNull);
  });

  testWidgets('a playlist keeps its cover once its songs are loaded', (
    tester,
  ) async {
    final asked = <String?>[];
    var answer = Future<String?>.value('/covers/first.jpg');
    Future<void> show(UserPlaylistCollection playlist) => tester.pumpWidget(
      ProviderScope(
        overrides: [
          playlistCoverProvider.overrideWith((ref, request) {
            asked.add(request.cover);
            return answer;
          }),
        ],
        child: MaterialApp(home: PlaylistCover(playlist: playlist, size: 40)),
      ),
    );

    await show(_playlist(loaded: false));
    await tester.pump();
    expect(_shownCover(tester), '/covers/first.jpg');

    answer = Completer<String?>().future;
    await show(_playlist());
    await tester.pump();
    expect(_shownCover(tester), '/covers/first.jpg');
    expect(asked, [null]);
  });

  testWidgets('a cover stays while the changed Library is asked again', (
    tester,
  ) async {
    var answer = Future<String?>.value('/covers/first.jpg');
    final library = NotifierProvider<_Revision, int>(_Revision.new);
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          playlistCoverProvider.overrideWith((ref, request) {
            ref.watch(library);
            return answer;
          }),
        ],
        child: MaterialApp(
          home: PlaylistCover(playlist: _playlist(), size: 40),
        ),
      ),
    );
    await tester.pump();
    expect(_shownCover(tester), '/covers/first.jpg');

    answer = Completer<String?>().future;
    ProviderScope.containerOf(
      tester.element(find.byType(PlaylistCover)),
    ).read(library.notifier).bump();
    await tester.pump();
    await tester.pump();
    expect(_shownCover(tester), '/covers/first.jpg');
  });

  testWidgets('a playlist found in the Library shows its cover', (
    tester,
  ) async {
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          ...emptyLibraryLyrics,
          libraryCollectionsProvider.overrideWith(
            () => _Collections([_playlist()]),
          ),
          playlistCoverProvider.overrideWith(
            (ref, request) async => '/covers/first.jpg',
          ),
          librarySearchProvider.overrideWith(
            (_, request) async => request.kind == LibrarySearchKind.playlists
                ? const [
                    LibrarySearchHit(
                      kind: LibrarySearchKind.playlists,
                      id: 'mix',
                      title: 'Desk Mix',
                      trackCount: 2,
                    ),
                  ]
                : [],
          ),
        ],
        child: MaterialApp(
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          home: Scaffold(
            body: CustomScrollView(
              slivers: [
                LibrarySearchResults(query: 'Desk', onOpenArtist: (_) {}),
              ],
            ),
          ),
        ),
      ),
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 500));
    expect(find.text('Desk Mix'), findsOneWidget);
    expect(_shownCover(tester), '/covers/first.jpg');
  });
}
