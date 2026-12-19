import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:mornye/controllers/clickable_metadata.dart';
import 'package:mornye/providers/extension_provider.dart';
import 'package:mornye/providers/library_collections_provider.dart';
import 'package:mornye/providers/settings_provider.dart';
import 'package:mornye/services/platform_bridge.dart';
import 'package:mornye/services/weekly_releases.dart';
import 'package:mornye/utils/provider_resource_ids.dart';

const homeReleaseDays = 30;
const _homeReleaseLimit = 20;

/// The Home shelf: saved results at once, then what the check finds, since
/// checking every favorite artist can take minutes on a slow connection.
final homeNewReleasesProvider = StreamProvider.autoDispose<List<WeeklyRelease>>(
  (ref) async* {
    final favorites = ref.watch(
      libraryCollectionsProvider.select(
        (s) => s.isLoaded ? s.favoriteArtists : null,
      ),
    );
    if (favorites == null || favorites.isEmpty) {
      yield const [];
      return;
    }
    // Before extensions start, the feed is empty rather than checked.
    final ready = ref.watch(extensionProvider.select((s) => s.isInitialized));
    final checked = ready
        ? ref.watch(weeklyReleasesProvider(false).future)
        : null;
    List<WeeklyRelease> recent(WeeklyReleaseFeed feed) => feed
        .inPeriod(DateTime.now(), homeReleaseDays)
        .take(_homeReleaseLimit)
        .toList(growable: false);
    final prefs = await SharedPreferences.getInstance();
    yield recent(await WeeklyReleaseService.savedAsync(prefs, favorites));
    if (checked != null) yield recent(await checked);
  },
);

final weeklyReleasesProvider = FutureProvider.autoDispose
    .family<WeeklyReleaseFeed, bool>((ref, refresh) async {
      final collections = ref.watch(
        libraryCollectionsProvider.select(
          (s) => (isLoaded: s.isLoaded, favoriteArtists: s.favoriteArtists),
        ),
      );
      final extensions = ref.watch(
        extensionProvider.select(
          (s) => (
            isInitialized: s.isInitialized,
            extensions: s.extensions,
            priority: s.metadataProviderPriority,
          ),
        ),
      );
      if (!collections.isLoaded || !extensions.isInitialized) {
        return const WeeklyReleaseFeed([]);
      }
      final state = ref.read(extensionProvider);
      final providers = {
        for (final provider in state.metadataProviders()) provider.id: provider,
      };
      final candidates = metadataLookupOrder(
        extensionState: state,
        allMetadataProviders: providers.keys.toList(),
        searchProvider: ref.watch(
          settingsProvider.select((s) => s.searchProvider),
        ),
      ).where(providers.containsKey);
      var cancelled = false;
      ref.onDispose(() => cancelled = true);
      final service = WeeklyReleaseService(
        preferences: SharedPreferences.getInstance(),
        loadArtist: (artist) async {
          if (cancelled) throw StateError('Weekly releases request cancelled');
          final directProvider = artist.providerId;
          if (directProvider != null && providers.containsKey(directProvider)) {
            try {
              final metadata = await PlatformBridge.getProviderMetadata(
                directProvider,
                'artist',
                stripPrefixedResourceId(artist.artistId),
              );
              if (metadata.isNotEmpty) {
                return (providerId: directProvider, metadata: metadata);
              }
            } catch (_) {
              // Only the original catalog can interpret this artist ID.
            }
          }
          // Older favorites may not have a provider ID. Resolve them by an
          // exact artist name in a search-capable metadata extension.
          for (final providerId in candidates) {
            if (providerId == directProvider) continue;
            if (cancelled) {
              throw StateError('Weekly releases request cancelled');
            }
            try {
              final matches = await PlatformBridge.customSearchWithExtension(
                providerId,
                artist.name,
                options: {
                  'filter':
                      providers[providerId]?.searchBehavior?.filterIdForKind(
                        'artist',
                      ) ??
                      'artist',
                  'limit': 10,
                },
              );
              if (cancelled) {
                throw StateError('Weekly releases request cancelled');
              }
              for (final match in matches) {
                if (match['name']?.toString().trim().toLowerCase() !=
                    artist.name.trim().toLowerCase()) {
                  continue;
                }
                final id = match['id']?.toString() ?? '';
                if (id.isEmpty) continue;
                final metadata = await PlatformBridge.getProviderMetadata(
                  providerId,
                  'artist',
                  stripPrefixedResourceId(id),
                );
                if (metadata.isNotEmpty) {
                  return (providerId: providerId, metadata: metadata);
                }
              }
            } catch (_) {
              // Try the next installed metadata provider.
            }
          }
          throw StateError('No installed provider can resolve this artist');
        },
      );
      return service.load(
        collections.favoriteArtists,
        refresh: refresh,
        isCancelled: () => cancelled,
      );
    });
