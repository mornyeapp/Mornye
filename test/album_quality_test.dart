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
import 'package:mornye/widgets/album_detail_header.dart';
import 'package:mornye/widgets/track_detail_actions.dart';

UnifiedLibraryItem _local(
  int? depth,
  int? rate, {
  int? bitrate,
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

void main() {
  const detailed = AppSettings.libraryQualityLabelBitDepth;
  const depth = AppSettings.libraryQualityLabelBitDepthOnly;
  final en = lookupAppLocalizations(const Locale('en'));

  test(
    'local and downloaded tracks share one breakdown and respect the mode',
    () {
      final cache = AlbumQualityCache<UnifiedLibraryItem>((track) => track);
      final summary = cache.read(_tracks, detailed)!;
      expect(summary.label(en), 'Up to 24-bit/192kHz');
      expect(summary.counts, {
        'FLAC 16-bit/44.1kHz': 1,
        'FLAC 24-bit/48kHz': 1,
        'FLAC 24-bit/192kHz': 2,
      });
      expect(cache.read(_tracks, detailed), same(summary));
      expect(cache.read(_tracks, depth)!.label(en), 'Up to 24-bit');
      expect(
        cache
            .read(_tracks, AppSettings.libraryQualityLabelFileFormat)!
            .label(en),
        'FLAC',
      );
      expect(
        cache.read(_tracks.sublist(2), detailed)!.label(en),
        '24-bit/192kHz',
      );
      expect(
        cache.read([_local(24, 48000), _local(16, 96000)], detailed)!.label(en),
        'Up to 16-bit/96kHz',
      );
      expect(
        cache.read([_local(16, 48000), _local(24, 48000)], detailed)!.label(en),
        'Up to 24-bit/48kHz',
      );
    },
  );

  test(
    'lossy, mixed and missing specifications do not invent a resolution',
    () {
      final mp3 = _local(16, 44100, format: 'mp3', bitrate: 320);
      final low = _local(null, null, format: 'mp3', bitrate: 128);
      final unknown = _local(null, null);
      expect(
        AlbumQualitySummary.fromTracks([mp3, low], detailed)!.label(en),
        'Up to 320kbps',
      );
      expect(
        AlbumQualitySummary.fromTracks([mp3, _tracks.first], depth)!.label(en),
        'Mixed formats',
      );
      expect(AlbumQualitySummary.fromTracks([unknown], detailed), isNull);
      expect(
        AlbumQualitySummary.fromTracks([
          unknown,
          _tracks.first,
        ], detailed)!.label(en),
        'Mixed quality',
      );
      expect(AlbumQualitySummary.fromTracks([], depth), isNull);
    },
  );

  test('a bitrate fallback is not the highest sample rate', () {
    final tracks = [
      _local(24, 48000, bitrate: 1200),
      _local(null, 192000, bitrate: 800),
    ];
    final summary = AlbumQualitySummary.fromTracks(tracks, detailed)!;
    expect(summary.label(en), 'Mixed quality');
    expect(summary.counts, {'FLAC 24-bit/48kHz': 1, 'FLAC 800kbps': 1});
    expect(
      AlbumQualitySummary.fromTracks(
        tracks,
        AppSettings.libraryQualityLabelBitrate,
      )!.label(en),
      'Up to 1200kbps',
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
      final quality = AlbumQualitySummary.fromTracks(_tracks, detailed)!;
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
      await tester.tap(find.text('Up to 24-bit/192kHz'));
      await tester.pumpAndSettle();
      expect(find.text('FLAC 24-bit/192kHz'), findsOneWidget);
      expect(find.text('2 tracks'), findsOneWidget);
      expect(find.text('1 track'), findsNWidgets(2));
    });
  }
}
