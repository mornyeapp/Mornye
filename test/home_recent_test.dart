import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mornye/providers/download_history_provider.dart';
import 'package:mornye/providers/recent_access_provider.dart';
import 'package:mornye/screens/home_tab.dart';
import 'package:shared_preferences/shared_preferences.dart';

class _Download extends DownloadHistoryItem {
  _Download(int index)
    : super(
        id: 'song-$index',
        trackName: 'Song $index',
        artistName: 'Artist',
        albumName: 'Album $index',
        filePath: '/music/$index.flac',
        service: 'example',
        downloadedAt: DateTime.utc(2026, 3, 1).subtract(Duration(days: index)),
      );

  int albumReads = 0;

  @override
  String get albumName {
    albumReads++;
    return super.albumName;
  }
}

class _Recents extends RecentAccessNotifier {
  @override
  RecentAccessState build() => const RecentAccessState();

  void update(RecentAccessState value) => state = value;
}

void main() {
  test('visiting an artist and hiding a recent reuse grouped downloads', () {
    SharedPreferences.setMockInitialValues({});
    final downloads = List.generate(48, _Download.new);
    List<DownloadHistoryItem> history = downloads;
    final recents = _Recents();
    final container = ProviderContainer.test(
      overrides: [
        downloadHistoryProvider.overrideWithBuild(
          (ref, notifier) => DownloadHistoryState(items: history),
        ),
        recentAccessProvider.overrideWith(() => recents),
      ],
    );
    List<String> ids() => [
      for (final item in container.read(recentAccessViewProvider).uniqueItems)
        item.id,
    ];
    expect(ids(), isEmpty);
    recents.update(const RecentAccessState(isLoaded: true));
    expect(ids(), [for (var i = 0; i < 10; i++) 'song-$i']);
    for (final download in downloads) {
      download.albumReads = 0;
    }
    final visited = RecentAccessState(
      isLoaded: true,
      items: [
        RecentAccessItem(
          id: 'artist',
          name: 'Artist',
          type: RecentAccessType.artist,
          accessedAt: DateTime.utc(2026, 3, 2),
        ),
        RecentAccessItem(
          id: 'artist',
          name: 'Earlier visit',
          providerId: 'example',
          type: RecentAccessType.artist,
          accessedAt: DateTime.utc(2026, 3, 1),
        ),
      ],
    );
    recents.update(visited);
    expect(ids(), ['artist', for (var i = 0; i < 9; i++) 'song-$i']);
    expect(
      container.read(recentAccessViewProvider).uniqueItems.first.name,
      'Artist',
    );
    recents.update(visited.copyWith(hiddenDownloadIds: {'song-0'}));
    expect(ids(), ['artist', for (var i = 1; i < 10; i++) 'song-$i']);
    expect(downloads.fold<int>(0, (sum, d) => sum + d.albumReads), 0);

    // A second song turns a single into an album. The newer file wins
    // even when it comes second, and clearing the older song splits it.
    history = [
      for (final index in [1, 0])
        downloads[index].copyWith(albumName: 'Shared', albumArtist: 'Group'),
    ];
    container.invalidate(downloadHistoryProvider);
    expect(ids(), ['artist', 'Shared|Group']);
    expect(
      container.read(recentAccessViewProvider).downloadFilePathByRecentKey,
      {'album:Shared|Group': downloads.first.filePath},
    );
    recents.update(
      visited.copyWith(downloadsClearedAt: downloads[1].downloadedAt),
    );
    expect(ids(), ['artist', 'song-0']);
  });
}
