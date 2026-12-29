import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mornye/l10n/l10n.dart';
import 'package:mornye/models/download_history.dart';
import 'package:mornye/models/library_database_models.dart';
import 'package:mornye/models/settings.dart';
import 'package:mornye/models/track.dart';
import 'package:mornye/models/unified_library_item.dart';
import 'package:mornye/theme/app_theme.dart';
import 'package:mornye/theme/mornye_theme.dart';
import 'package:mornye/utils/album_quality.dart';
import 'package:mornye/utils/desktop_platform.dart';
import 'package:mornye/widgets/album_detail_header.dart';
import 'package:mornye/widgets/album_related_shelves.dart';
import 'package:mornye/widgets/collection_suggestions_section.dart';
import 'package:mornye/widgets/late_part.dart';
import 'package:mornye/widgets/library_album_rows.dart';
import 'package:mornye/widgets/track_detail_actions.dart';

UnifiedLibraryItem _local(
  int? depth,
  int? rate, {
  int? bitrate,
  int? duration,
  String? genre,
  String? releaseDate,
  String format = 'flac',
}) => UnifiedLibraryItem.fromLocalLibrary(
  LocalLibraryItem(
    id: 'local',
    trackName: 'Song',
    artistName: 'Artist',
    albumName: 'Album',
    filePath: '/music/song.$format',
    bitDepth: depth,
    sampleRate: rate,
    bitrate: bitrate,
    duration: duration,
    genre: genre,
    releaseDate: releaseDate,
    scannedAt: DateTime(2026),
  ),
);

final _tracks = [
  _local(16, 44100),
  _local(24, 48000),
  _local(24, 192000),
  UnifiedLibraryItem.fromDownloadHistory(
    DownloadHistoryItem(
      id: 'download',
      trackName: 'Song',
      artistName: 'Artist',
      albumName: 'Album',
      service: 'example',
      filePath: 'content://library/1',
      safFileName: 'track.flac',
      bitDepth: 24,
      sampleRate: 192000,
      downloadedAt: DateTime(2026),
    ),
  ),
];

/// The slivers [footer] shows, out of the parts that open and close.
List<Widget> _footerSlivers(CollectionEndSliver footer, BuildContext context) =>
    [
      for (final part in footer.builder(context).cast<LateSliver>())
        ...switch (part.sliver) {
          null => const [],
          SliverMainAxisGroup(:final children) => children,
          final sliver => [sliver],
        },
    ];

void main() {
  const detailed = AppSettings.libraryQualityLabelBitDepth;
  const depth = AppSettings.libraryQualityLabelBitDepthOnly;
  final en = lookupAppLocalizations(const Locale('en'));

  AlbumQualitySummary? qualityFor(
    List<UnifiedLibraryItem> tracks,
    String mode,
  ) => AlbumDetailsCache().read(tracks, mode).quality;

  test('album details visit each row once and reset on replacement', () {
    var reads = 0;
    final cache = AlbumDetailsCache();
    UnifiedLibraryItem count(UnifiedLibraryItem track) {
      reads++;
      return track;
    }

    final tracks = [
      _local(16, 44100, duration: 61),
      _local(16, 44100, duration: 29, genre: 'Jazz', releaseDate: '2025-07-03'),
      _local(16, 44100, duration: -60, genre: 'Other', releaseDate: '2026'),
    ].map(count);
    final details = cache.read(tracks, detailed);
    expect(details.minutes, 2);
    expect(details.genre, 'Jazz');
    expect(details.releaseDate, '2025-07-03');
    expect(details.quality!.label(en), '16-bit/44.1 kHz');
    for (var i = 0; i < 10; i++) {
      expect(cache.read(tracks, detailed), details);
    }
    expect(reads, 3);
    final replacement = cache.read([_local(null, null)].map(count), detailed);
    expect(replacement.minutes, 0);
    expect(replacement.genre, isNull);
    expect(replacement.releaseDate, isNull);
    expect(replacement.quality, isNull);
    expect(reads, 4);
  });

  test('desktop shares album conversions with its table, header and menus', () {
    debugDesktopPlatformOverride = true;
    addTearDown(() => debugDesktopPlatformOverride = null);
    var reads = 0;
    final album = LibraryAlbumActions(
      (album: 'Album', artist: 'Artist'),
      _tracks.map((item) {
        reads++;
        return item;
      }),
    );
    expect(reads, 0);
    expect(album.details(detailed).quality!.label(en), 'Up to 24-bit/192 kHz');
    expect(album.items, _tracks);
    expect(album.tracks, hasLength(_tracks.length));
    expect(album.details(depth).quality!.label(en), 'Up to 24-bit');
    expect(reads, _tracks.length);
  });

  testWidgets('album footer reuses seeds in source order until a reload', (
    tester,
  ) async {
    await tester.pumpWidget(
      MaterialApp(theme: AppTheme.light(), home: const Scaffold()),
    );
    final context = tester.element(find.byType(Scaffold));
    const key = (album: 'Album', artist: 'Artist');
    final local = LibraryAlbumActions(key, [_local(16, 44100, genre: 'Jazz')]);
    final localFooter = local.footer(
      LibraryItemSource.local,
      null,
      showRelated: true,
    );
    final slivers = _footerSlivers(localFooter, context);
    final seeds = slivers.whereType<CollectionSuggestionsSliver>().single;
    expect(seeds.collectionKey, 'local-album:Artist:Album');
    expect(seeds.tracks.single.id, 'local');
    expect(slivers.whereType<LibraryAlbumRelatedShelves>().single.genres, [
      'Jazz',
    ]);
    final hidden = local.footer(
      LibraryItemSource.local,
      null,
      showRelated: false,
    );
    expect(_footerSlivers(hidden, context), isEmpty);
    expect(
      _footerSlivers(
        localFooter,
        context,
      ).whereType<CollectionSuggestionsSliver>().single.tracks,
      same(seeds.tracks),
    );

    final song = _tracks.last.historyItem!;
    final downloaded = LibraryAlbumActions(key, [
      _tracks.last,
      UnifiedLibraryItem.fromDownloadHistory(
        song.copyWith(spotifyId: 'catalog'),
      ),
    ]);
    final footer = downloaded.footer(
      LibraryItemSource.downloaded,
      null,
      showRelated: true,
    );
    final replacement = _footerSlivers(
      footer,
      context,
    ).whereType<CollectionSuggestionsSliver>().single;
    expect(replacement.collectionKey, 'downloaded-album:Artist:Album');
    expect(replacement.tracks.map((track) => track.id), [
      'download',
      'catalog',
    ]);
  });

  test(
    'local and downloaded tracks share one breakdown and respect the mode',
    () {
      final cache = AlbumDetailsCache();
      final summary = cache.read(_tracks, detailed).quality!;
      expect(summary.label(en), 'Up to 24-bit/192 kHz');
      expect(summary.counts, {
        'FLAC 16-bit/44.1 kHz': 1,
        'FLAC 24-bit/48 kHz': 1,
        'FLAC 24-bit/192 kHz': 2,
      });
      expect(cache.read(_tracks, detailed).quality, same(summary));
      expect(cache.read(_tracks, depth).quality!.label(en), 'Up to 24-bit');
      expect(
        cache
            .read(_tracks, AppSettings.libraryQualityLabelFileFormat)
            .quality!
            .label(en),
        'FLAC',
      );
      expect(
        cache.read(_tracks.sublist(2), detailed).quality!.label(en),
        '24-bit/192 kHz',
      );
      expect(
        qualityFor([_local(24, 48000), _local(16, 96000)], detailed)!.label(en),
        'Up to 16-bit/96 kHz',
      );
      expect(
        qualityFor([_local(16, 48000), _local(24, 48000)], detailed)!.label(en),
        'Up to 24-bit/48 kHz',
      );
    },
  );

  test(
    'lossy, mixed and missing specifications do not invent a resolution',
    () {
      final mp3 = _local(16, 44100, format: 'mp3', bitrate: 320);
      final low = _local(null, null, format: 'mp3', bitrate: 128);
      final unknown = _local(null, null);
      expect(qualityFor([mp3, low], detailed)!.label(en), 'Up to 320 kbps');
      expect(
        qualityFor([mp3, _tracks.first], depth)!.label(en),
        'Mixed formats',
      );
      expect(qualityFor([unknown], detailed), isNull);
      expect(
        qualityFor([unknown, _tracks.first], detailed)!.label(en),
        'Mixed quality',
      );
      expect(qualityFor([], depth), isNull);
    },
  );

  test('a bitrate fallback is not the highest sample rate', () {
    final tracks = [
      _local(24, 48000, bitrate: 1200),
      _local(null, 192000, bitrate: 800),
    ];
    final summary = qualityFor(tracks, detailed)!;
    expect(summary.label(en), 'Mixed quality');
    expect(summary.counts, {'FLAC 24-bit/48 kHz': 1, 'FLAC 800 kbps': 1});
    expect(
      qualityFor(tracks, AppSettings.libraryQualityLabelBitrate)!.label(en),
      'Up to 1200 kbps',
    );
  });

  for (final mornye in [false, true]) {
    testWidgets('album footer keeps 51 tracks and 121 minutes ($mornye)', (
      tester,
    ) async {
      final tracks = [
        for (var i = 0; i < 51; i++)
          Track(
            id: '$i',
            name: 'Song $i',
            artistName: 'Artist',
            albumName: 'Score',
            duration: 142,
          ),
      ];
      await tester.pumpWidget(
        MaterialApp(
          locale: const Locale('ru'),
          theme: mornye ? MornyeTheme.build(Brightness.dark) : AppTheme.light(),
          localizationsDelegates: appLocalizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          home: Scaffold(
            body: Builder(
              builder: (context) => CustomScrollView(
                slivers: [
                  buildTrackListFooter(
                    context,
                    Theme.of(context).colorScheme,
                    tracks,
                  ),
                ],
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.textContaining('51 трек'), findsOneWidget);
      expect(find.textContaining('121 мин'), findsOneWidget);
    });

    testWidgets('mixed quality opens a track breakdown ($mornye)', (
      tester,
    ) async {
      final quality = qualityFor(_tracks, detailed)!;
      await tester.pumpWidget(
        ProviderScope(
          child: MaterialApp(
            theme: mornye
                ? MornyeTheme.build(Brightness.dark)
                : AppTheme.light(),
            localizationsDelegates: appLocalizationsDelegates,
            supportedLocales: AppLocalizations.supportedLocales,
            home: Scaffold(
              body: Center(
                child: SizedBox(
                  width: 320,
                  child: HeaderMetaRow(
                    items: [
                      const HeaderMetaItem('51 tracks'),
                      const HeaderMetaItem('121 min'),
                      AlbumQualityMeta(quality),
                    ],
                  ),
                ),
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.text('Up to 24-bit/192 kHz'));
      await tester.pumpAndSettle();
      expect(find.text('FLAC 24-bit/192 kHz'), findsOneWidget);
      expect(find.text('2 songs'), findsOneWidget);
      expect(find.text('1 song'), findsNWidgets(2));
    });
  }
}
