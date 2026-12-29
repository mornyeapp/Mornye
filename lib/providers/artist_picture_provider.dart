import 'package:connectivity_plus/connectivity_plus.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:mornye/controllers/clickable_metadata.dart';
import 'package:mornye/providers/extension_provider.dart';
import 'package:mornye/providers/settings_provider.dart';
import 'package:mornye/services/artist_picture_finder.dart';
import 'package:mornye/services/artist_picture_store.dart';
import 'package:mornye/services/artist_snapshot_store.dart';
import 'package:mornye/services/connectivity_monitor.dart';
import 'package:mornye/services/platform_bridge.dart';
import 'package:mornye/utils/library_artist_name.dart';
import 'package:mornye/utils/logger.dart';

final _log = AppLogger('ArtistPictures');

/// An artist's picture as their page showed it when last opened, read from
/// the saved page; null when none was saved. It never asks a provider.
final savedArtistPictureProvider = FutureProvider.autoDispose
    .family<String?, String>((ref, artist) async {
      final saved = await ArtistSnapshotStore.instance.read(artist);
      final picture = saved?.coverUrl?.trim();
      return picture == null || picture.isEmpty ? null : picture;
    });

final artistPictureStoreProvider = Provider(
  (ref) => ArtistPictureStore.instance,
);

/// A Library artist's portrait: a file path or a link, and whether the
/// person chose it.
typedef ArtistPortrait = ({String uri, bool custom});

/// What a Library artist's portrait shows: the picture the person chose,
/// else the saved artist page's, else one found by name. Null leaves the
/// caller's own fallback (a cover of theirs) and asks for one by name.
final libraryArtistPictureProvider = FutureProvider.autoDispose
    .family<ArtistPortrait?, String>((ref, artist) async {
      // Everything is taken from the ref first: a row that scrolls away
      // disposes it while the files are still being read.
      final store = ref.watch(artistPictureStoreProvider);
      final savedPage = ref.watch(savedArtistPictureProvider(artist).future);
      final lookup = ref.read(artistPictureLookupProvider);
      final custom = await store.customPath(artist);
      if (custom != null) return (uri: custom, custom: true);
      final saved = await savedPage;
      final record = await store.read(artist);
      for (final uri in [saved, record?.found]) {
        if (uri == null || (record?.standIns.contains(uri) ?? false)) continue;
        if (uri != record?.checked && uri.startsWith('http')) {
          lookup.check(artist, uri);
        }
        return (uri: uri, custom: false);
      }
      lookup.request(artist);
      return null;
    });

/// The extensions a name is searched in, in the order the app looks
/// metadata up: the Metadata Priority first.
final artistPictureSourcesProvider = Provider<List<ArtistPictureSource>>((ref) {
  final extensions = ref.watch(extensionProvider);
  final order = metadataLookupOrder(
    extensionState: extensions,
    allMetadataProviders: ref
        .read(extensionProvider.notifier)
        .getAllMetadataProviders(),
    searchProvider: ref.watch(
      settingsProvider.select((settings) => settings.searchProvider),
    ),
  );
  final byId = {
    for (final extension in extensions.extensions) extension.id: extension,
  };
  return [
    for (final id in order)
      (
        id: id,
        filter: byId[id]?.searchBehavior?.filterIdForKind('artist') ?? 'artist',
      ),
  ];
});

final artistPictureSearchProvider = Provider<ArtistPictureSearch>(
  (ref) =>
      (source, query) => PlatformBridge.customSearchWithExtension(
        source.id,
        query,
        options: {'limit': 5, 'filter': ?source.filter},
      ),
);

/// Whether a link shows a service's stand-in; tests answer for the server.
final artistPictureStandInProvider = Provider<Future<bool?> Function(String)>(
  (ref) => isStandInPicture,
);

/// Whether the device has no network at all. Unknown counts as online.
final artistPictureOfflineProvider = Provider<Future<bool> Function()>(
  (ref) => () async {
    try {
      final results = await ConnectivityMonitor.instance.check();
      return results.isNotEmpty &&
          results.every((result) => result == ConnectivityResult.none);
    } on Object {
      return false;
    }
  },
);

final artistPictureLookupProvider = Provider(ArtistPictureLookup.new);

/// Looks Library artists' pictures up by name, one at a time, as their rows
/// show. The name asked for last goes first, and names that scrolled far
/// away are dropped: they ask again when they show again.
class ArtistPictureLookup {
  ArtistPictureLookup(
    this._ref, {
    this.pause = const Duration(milliseconds: 300),
  });

  /// Names kept waiting at most.
  static const kept = 40;

  /// Between two lookups, so a long list is not a burst of requests.
  final Duration pause;

  final Ref _ref;
  final _waiting = <String>[];

  /// The link to check of a name in [_waiting] that has a picture.
  final _unchecked = <String, String>{};

  /// What each link's server said in this run; null when it did not.
  final _standIns = <String, bool?>{};
  Future<void>? _busy;

  /// Completes once no name waits.
  Future<void> get idle => _busy ?? Future<void>.value();

  bool get _enabled => _ref.read(settingsProvider).libraryArtistPictures;

  void request(String artist) {
    if (_enabled) _wait(libraryArtistName(artist));
  }

  /// Follows the link of a picture [artist] already shows, once: it may
  /// have been kept before links were checked, or come with a saved page.
  void check(String artist, String url) {
    if (_standIns.containsKey(url) && _standIns[url] == null) return;
    _wait(libraryArtistName(artist), check: url);
  }

  void _wait(String name, {String? check}) {
    if (name.isEmpty) return;
    _waiting
      ..remove(name)
      ..add(name);
    if (check == null) {
      _unchecked.remove(name);
    } else {
      _unchecked[name] = check;
    }
    if (_waiting.length > kept) _unchecked.remove(_waiting.removeAt(0));
    _busy ??= _run().whenComplete(() => _busy = null);
  }

  Future<bool?> _isStandIn(String url) async =>
      _standIns[url] ??= await _ref.read(artistPictureStandInProvider)(url);

  Future<void> _run() async {
    while (_waiting.isNotEmpty) {
      final asked = await _lookUp(_waiting.removeLast());
      if (asked == null) {
        // Nothing can be asked now; rows ask again when they next show.
        _waiting.clear();
        _unchecked.clear();
      } else if (asked) {
        await Future<void>.delayed(pause);
      }
    }
  }

  /// Whether a request was made for [artist]; null when none can be made
  /// now (turned off, no extension to ask, offline, or all of them failed).
  Future<bool?> _lookUp(String artist) async {
    final store = _ref.read(artistPictureStoreProvider);
    if (_unchecked.remove(artist) case final shown?) {
      if (await _ref.read(artistPictureOfflineProvider)()) return null;
      try {
        final standIn = await _isStandIn(shown);
        if (standIn != null) {
          await store.saveCheck(artist, shown, standIn: standIn);
        }
        if (standIn == true) {
          _ref.invalidate(libraryArtistPictureProvider(artist));
        }
      } catch (error) {
        _log.w('Artist picture check not kept: ${error.runtimeType}');
      }
      return true;
    }
    if (!_enabled) return null;
    final record = await store.read(artist);
    if (record != null && !record.lookupDue(DateTime.now())) return false;
    final sources = _ref.read(artistPictureSourcesProvider);
    if (sources.isEmpty) return null;
    if (await _ref.read(artistPictureOfflineProvider)()) return null;
    try {
      final picture = await ArtistPictureFinder(
        sources: sources,
        search: _ref.read(artistPictureSearchProvider),
        isStandIn: _isStandIn,
      ).find(artist);
      await store.saveLookup(artist, picture);
      if (picture != null && _standIns[picture] == false) {
        await store.saveCheck(artist, picture, standIn: false);
      }
      if (picture != null) {
        _ref.invalidate(libraryArtistPictureProvider(artist));
      }
      return true;
    } catch (error) {
      _log.w('Artist picture lookup failed: ${error.runtimeType}');
      return null;
    }
  }
}
