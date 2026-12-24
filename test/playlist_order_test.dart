import 'dart:convert';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mornye/models/settings.dart';
import 'package:mornye/providers/library_collections_provider.dart';
import 'package:mornye/providers/playlist_order_provider.dart';
import 'package:mornye/providers/settings_provider.dart';
import 'package:mornye/widgets/desktop/desktop_navigation.dart';
import 'package:shared_preferences/shared_preferences.dart';

UserPlaylistCollection _playlist(String id, int day) => UserPlaylistCollection(
  id: id,
  name: id,
  createdAt: DateTime(2026, 1, day),
  updatedAt: DateTime(2026, 2, day),
  tracks: const [],
);

class _Settings extends SettingsNotifier {
  @override
  AppSettings build() => const AppSettings(historySortMode: 'a-z');
}

class _Collections extends LibraryCollectionsNotifier {
  @override
  LibraryCollectionsState build() => LibraryCollectionsState(
    isLoaded: true,
    playlists: [_playlist('b', 3), _playlist('c', 2), _playlist('a', 1)],
  );

  void show(List<UserPlaylistCollection> playlists) =>
      state = state.copyWith(playlists: playlists);
}

ProviderContainer _container() {
  final container = ProviderContainer(
    overrides: [
      settingsProvider.overrideWith(_Settings.new),
      libraryCollectionsProvider.overrideWith(_Collections.new),
    ],
  );
  addTearDown(container.dispose);
  return container;
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUp(() => SharedPreferences.setMockInitialValues({}));

  List<String> ids(List<UserPlaylistCollection> playlists) => [
    for (final playlist in playlists) playlist.id,
  ];

  test('new playlists come first and a deleted one keeps its place', () {
    const order = PlaylistOrder(ids: ['c', 'gone', 'a', 'b']);
    final shown = [
      _playlist('a', 1),
      _playlist('b', 2),
      _playlist('c', 3),
      _playlist('new', 4),
      _playlist('newer', 5),
    ];
    expect(ids(order.arrange(shown)), ['newer', 'new', 'c', 'a', 'b']);
    // Restored, it stands where it was.
    expect(ids(order.arrange([...shown, _playlist('gone', 9)])), [
      'newer',
      'new',
      'c',
      'gone',
      'a',
      'b',
    ]);
    // A new order keeps the missing one behind the playlist it followed.
    expect(order.withOrder(['b', 'c', 'a']), ['b', 'c', 'gone', 'a']);
    expect(const PlaylistOrder(ids: ['gone', 'a']).withOrder(['b', 'a']), [
      'gone',
      'b',
      'a',
    ]);
  });

  test('the sort follows Songs until one is chosen, then is kept', () async {
    final first = _container();
    expect(first.read(playlistSortProvider), PlaylistSort.nameAsc);
    // The sidebar keeps its own order until the custom one is chosen.
    expect(ids(first.read(desktopSidebarPlaylistsProvider)), ['b', 'c', 'a']);

    final orders = first.read(playlistOrderProvider.notifier);
    await orders.setSort(PlaylistSort.custom, shown: ['a', 'b', 'c']);
    expect(ids(first.read(desktopSidebarPlaylistsProvider)), ['a', 'b', 'c']);
    await orders.setOrder(['c', 'a', 'b']);
    expect(ids(first.read(desktopSidebarPlaylistsProvider)), ['c', 'a', 'b']);
    // Another sort leaves the custom order for later.
    await orders.setSort(PlaylistSort.oldest);
    await orders.setSort(PlaylistSort.custom, shown: ['a', 'b', 'c']);
    await pumpEventQueue();

    final second = _container();
    second.read(playlistOrderProvider);
    await pumpEventQueue();
    expect(second.read(playlistSortProvider), PlaylistSort.custom);
    expect(ids(second.read(desktopSidebarPlaylistsProvider)), ['c', 'a', 'b']);
  });

  for (final (name, saved) in [
    ('broken text', '{'),
    ('another shape', '[1]'),
    ('unknown values', '{"sort":"later","ids":[1,null,"b"]}'),
  ]) {
    test('$name falls back quietly', () async {
      SharedPreferences.setMockInitialValues({
        PlaylistOrderNotifier.prefsKey: saved,
      });
      final container = _container();
      container.read(playlistOrderProvider);
      await pumpEventQueue();
      expect(container.read(playlistSortProvider), PlaylistSort.nameAsc);
    });
  }

  test('a backup replaces the order', () async {
    final container = _container();
    final orders = container.read(playlistOrderProvider.notifier);
    await orders.setSort(PlaylistSort.latest);
    await orders.restoreFromBackup(
      jsonEncode({
        'sort': 'custom',
        'ids': ['c', 'b', 'a'],
      }),
    );
    expect(ids(container.read(desktopSidebarPlaylistsProvider)), [
      'c',
      'b',
      'a',
    ]);
  });
}
