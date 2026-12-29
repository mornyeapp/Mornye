part of 'home_tab.dart';

Future<void> _openExtensions(BuildContext context) => openSettingsPart(
  context,
  SettingsPart.extensions,
  page: (_) => const ExtensionsPage(),
);

/// The settings of the other side: the computer's from a phone, the phones'
/// from a computer.
Future<void> _openDevices(BuildContext context) => openSettingsPart(
  context,
  SettingsPart.devices,
  page: (_) => isDesktopPlatform
      ? const LinkDesktopSettingsPage()
      : const LinkSettingsPage(),
);

typedef _RecentAccessView = ({
  List<RecentAccessItem> uniqueItems,
  Map<String, String> downloadFilePathByRecentKey,
  bool hasHiddenDownloads,
});

extension _RecentKey on RecentAccessItem {
  // The same song can be visited and downloaded through different sources.
  String get recentKey => '${type.name}:$id';
}

class _CsvImportOptions {
  final bool confirmed;
  final bool skipDownloaded;

  const _CsvImportOptions({
    required this.confirmed,
    required this.skipDownloaded,
  });
}

const _homeHistoryPreviewLimit = 48;

class _HomeHistoryPreview {
  final List<DownloadHistoryItem> items;

  const _HomeHistoryPreview(this.items);

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is _HomeHistoryPreview && listEquals(items, other.items);

  @override
  int get hashCode => Object.hashAll(items);
}

/// Only a new preview or a change to the clear boundary can regroup songs.
final _recentDownloadsProvider = Provider((ref) {
  final preview = ref.watch(
    downloadHistoryProvider.select((s) {
      final items = s.items;
      if (items.length <= _homeHistoryPreviewLimit) {
        return _HomeHistoryPreview(items);
      }
      return _HomeHistoryPreview(
        items.take(_homeHistoryPreviewLimit).toList(growable: false),
      );
    }),
  );
  final (loaded, clearedAt) = ref.watch(
    recentAccessProvider.select((s) => (s.isLoaded, s.downloadsClearedAt)),
  );
  if (!loaded) {
    return (items: const <RecentAccessItem>[], paths: const <String, String>{});
  }

  String artist(DownloadHistoryItem item) =>
      (item.albumArtist?.isNotEmpty ?? false)
      ? item.albumArtist!
      : item.artistName;

  final albumGroups = <String, ({DownloadHistoryItem latest, bool single})>{};
  for (final h in preview.items) {
    if (!isRecentDownloadAfterClear(h.downloadedAt, clearedAt)) {
      continue;
    }
    final albumKey = '${h.albumName}|${artist(h)}';
    final previous = albumGroups[albumKey]?.latest;
    albumGroups[albumKey] = (
      latest: previous == null || h.downloadedAt.isAfter(previous.downloadedAt)
          ? h
          : previous,
      single: previous == null,
    );
  }

  final items = <RecentAccessItem>[];
  final paths = <String, String>{};
  for (final MapEntry(key: albumKey, value: (:latest, :single))
      in albumGroups.entries) {
    final recent = RecentAccessItem(
      id: single ? (latest.spotifyId ?? latest.id) : albumKey,
      name: single ? latest.trackName : latest.albumName,
      subtitle: single ? latest.artistName : artist(latest),
      imageUrl: latest.coverUrl,
      type: single ? RecentAccessType.track : RecentAccessType.album,
      accessedAt: latest.downloadedAt,
      providerId: 'download',
    );

    paths[recent.recentKey] = latest.filePath;
    items.add(recent);
  }
  return (items: items, paths: paths);
});

const _recentLimit = 10;

final _visibleRecentDownloadsProvider = Provider((ref) {
  final downloads = ref.watch(_recentDownloadsProvider);
  final hiddenIds = ref.watch(
    recentAccessProvider.select((s) => s.hiddenDownloadIds),
  );
  final visibleDownloads = [
    for (final item in downloads.items)
      if (!hiddenIds.contains(item.id)) item,
  ];
  visibleDownloads.sort((a, b) => b.accessedAt.compareTo(a.accessedAt));
  return (
    items: visibleDownloads.take(_recentLimit),
    paths: downloads.paths,
    hidden: hiddenIds.isNotEmpty,
  );
});

final recentAccessViewProvider = Provider<_RecentAccessView>((ref) {
  final downloads = ref.watch(_visibleRecentDownloadsProvider);
  final visits = ref.watch(recentAccessProvider.select((s) => s.items));
  final allItems = [...visits, ...downloads.items];
  allItems.sort((a, b) => b.accessedAt.compareTo(a.accessedAt));
  final seen = <String>{};
  return (
    uniqueItems: allItems
        .where((item) => seen.add(item.recentKey))
        .take(_recentLimit)
        .toList(),
    downloadFilePathByRecentKey: downloads.paths,
    hasHiddenDownloads: downloads.hidden,
  );
});
