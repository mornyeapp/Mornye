import 'dart:convert';

import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mornye/models/settings.dart';
import 'package:mornye/providers/album_gap_fill_provider.dart';
import 'package:mornye/providers/extension_provider.dart';
import 'package:mornye/providers/settings_provider.dart';
import 'package:mornye/services/album_gap_fill.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'support/fixed_settings.dart';

class _Catalog extends ExtensionNotifier {
  _Catalog(this.filter);

  final String? filter;

  @override
  ExtensionState build() => ExtensionState(
    extensions: [
      Extension.fromJson({
        'id': 'catalog-$filter',
        'name': 'Catalog',
        'enabled': true,
        'has_metadata_provider': true,
        'search_behavior': {
          'enabled': true,
          if (filter != null)
            'filters': [
              {'id': filter, 'label': 'Albums'},
            ],
        },
      }),
    ],
  );
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUp(() => SharedPreferences.setMockInitialValues({}));

  const gap = AlbumGap(
    name: 'My Album',
    artist: 'Artist',
    expected: 13,
    slots: {(1, 7), (1, 10)},
  );

  for (final filter in ['albums', 'releases', 'album', null]) {
    test('finds the 11 missing songs using the catalog filter $filter', () async {
      final container = ProviderContainer.test(
        overrides: [
          settingsProvider.overrideWith(
            () => FixedSettingsNotifier(const AppSettings()),
          ),
          extensionProvider.overrideWith(() => _Catalog(filter)),
        ],
      );
      const backend = MethodChannel('com.zarz.mornye/backend');
      final messenger =
          TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
      final filters = <String>[];
      final releases = <String>[];
      messenger.setMockMethodCallHandler(backend, (call) async {
        final args = call.arguments as Map<Object?, Object?>;
        switch (call.method) {
          case 'customSearchWithExtension':
            final options =
                jsonDecode(args['options'] as String) as Map<String, dynamic>;
            filters.add(options['filter'] as String);
            return jsonEncode([
              if (filters.last == (filter ?? 'album'))
                {
                  'item_type': 'album',
                  'id': 'release:edition',
                  'name': gap.name,
                  'artists': gap.artist,
                  'total_tracks': 13,
                },
            ]);
          case 'getProviderMetadata':
            releases.add(
              '${args['provider_id']}:${args['resource_type']}:${args['resource_id']}',
            );
            return jsonEncode({
              'track_list': [
                for (var i = 1; i <= 13; i++)
                  {
                    'id': 'song-$i',
                    'spotify_id': '',
                    'album_id': '',
                    'name': 'Song $i',
                    'artists': gap.artist,
                    'track_number': i,
                  },
              ],
            });
          default:
            return null;
        }
      });
      addTearDown(() => messenger.setMockMethodCallHandler(backend, null));
      final result = await container.read(oneAlbumGapFinderProvider(gap))(
        cancelled: () => false,
        onProgress: (_, _) {},
      );
      expect(gap.missing, 11);
      expect(filters, [filter ?? 'album']);
      expect(releases, ['catalog-$filter:album:release:edition']);
      expect(result?.unmatched, 0);
      expect(result?.tracks.first.id, 'song-1');
      expect(result?.tracks.first.albumId, 'release:edition');
      expect(result?.tracks.first.source, 'catalog-$filter');
      expect(result?.tracks.map((song) => song.trackNumber), [
        1,
        2,
        3,
        4,
        5,
        6,
        8,
        9,
        11,
        12,
        13,
      ]);
    });
  }
}
