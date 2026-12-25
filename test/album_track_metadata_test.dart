import 'dart:async';
import 'dart:convert';

import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:mornye/controllers/clickable_metadata.dart';
import 'package:mornye/l10n/app_localizations.dart';
import 'package:mornye/models/track.dart';
import 'package:mornye/providers/recent_access_provider.dart';
import 'package:mornye/screens/album_screen.dart';
import 'package:mornye/screens/home_tab.dart';
import 'package:mornye/services/platform_bridge.dart';
import 'package:mornye/theme/app_theme.dart';
import 'package:mornye/theme/mornye_theme.dart';
import 'package:mornye/widgets/album_description.dart';
import 'package:mornye/widgets/album_detail_header.dart';
import 'package:mornye/widgets/app_sliver_header.dart';
import 'package:mornye/widgets/audio_quality_badges.dart';
import 'package:mornye/widgets/disc_separator_chip.dart';
import 'package:mornye/widgets/track_list_tile.dart';

import 'support/page_back.dart';
import 'support/tooltip_finder.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  const backendChannel = MethodChannel('com.zarz.mornye/backend');
  final backendMessenger =
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    backendMessenger.setMockMethodCallHandler(
      backendChannel,
      (_) async => null,
    );
    await PlatformBridge.clearTrackCache();
  });
  tearDown(() async {
    backendMessenger.setMockMethodCallHandler(
      backendChannel,
      (_) async => null,
    );
    await PlatformBridge.clearTrackCache();
    backendMessenger.setMockMethodCallHandler(backendChannel, null);
  });

  for (final (source, songOnly) in [
    ('example-metadata', false),
    ('example-metadata', true),
    (null, false),
  ]) {
    testWidgets('Go to Album waits for a missing title '
        '(source: $source, song only: $songOnly)', (tester) async {
      tester.view.physicalSize = const Size(390, 900);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      final metadata = Completer<String>();
      final lookup = source == null
          ? 'handleURLWithExtension'
          : 'getProviderMetadata';
      backendMessenger.setMockMethodCallHandler(
        backendChannel,
        (call) async => call.method == lookup ? metadata.future : null,
      );
      await tester.pumpWidget(
        ProviderScope(
          child: MaterialApp(
            localizationsDelegates: AppLocalizations.localizationsDelegates,
            supportedLocales: AppLocalizations.supportedLocales,
            home: const Scaffold(body: Text('Song')),
          ),
        ),
      );
      final id = 'record-$source-$songOnly';
      final container = ProviderScope.containerOf(
        tester.element(find.text('Song')),
      );
      final song = Track(
        id: 'song',
        name: 'Example Song',
        artistName: 'Example Artist',
        albumId: id,
        albumName: '',
        duration: 140,
        source: source,
      );
      await navigateToTrackAlbum(tester.element(find.text('Song')), song);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 500));
      final skeleton = find.byKey(const ValueKey('collection-title-skeleton'));
      expect(find.text('Album'), findsNothing);
      expect(skeleton, findsOneWidget);
      expect(container.read(recentAccessProvider).items, isEmpty);
      metadata.complete(
        jsonEncode({
          if (!songOnly)
            (source == null ? 'album' : 'album_info'): {
              'name': 'Resolved Title',
            },
          'tracks': [
            if (songOnly)
              {
                'id': 'other',
                'name': 'Bonus',
                'album_id': 'other',
                'album_name': 'Another edition',
              },
            {
              'id': 'song',
              'name': 'Example Song',
              'artists': 'Example Artist',
              if (songOnly) 'album_id': id,
              if (songOnly) 'album_name': 'Resolved Title',
            },
          ],
        }),
      );
      await tester.pumpAndSettle();
      expect(skeleton, findsNothing);
      expect(find.text('Resolved Title'), findsWidgets);
      expect(
        container.read(recentAccessProvider).items.single.name,
        'Resolved Title',
      );
      if (source == null) {
        // The catalog page keeps the resolved name with its cached songs.
        await pageBack(tester);
        await tester.pumpAndSettle();
        await navigateToTrackAlbum(tester.element(find.text('Song')), song);
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 16));
        expect(skeleton, findsNothing);
        expect(find.text('Resolved Title'), findsWidgets);
        await tester.pumpAndSettle();
      }
      expect(tester.takeException(), isNull);
    });
  }

  for (final nested in [true, false]) {
    for (final fetchedName in ['Actual Album Title', '  ']) {
      testWidgets(
        'extension album resolves its title (nested: $nested, name: "$fetchedName")',
        (tester) async {
          SharedPreferences.setMockInitialValues({});
          await tester.binding.setSurfaceSize(const Size(430, 1200));
          addTearDown(() => tester.binding.setSurfaceSize(null));
          const channel = MethodChannel('com.zarz.mornye/backend');
          final messenger = tester.binding.defaultBinaryMessenger;
          var requests = 0;
          messenger.setMockMethodCallHandler(channel, (call) async {
            if (call.method != 'getProviderMetadata') return null;
            requests++;
            final info = <String, dynamic>{
              'name': fetchedName,
              'artists': 'Example Artist',
              'total_tracks': 1,
              'cover_url': 'https://example.test/selected.jpg',
              'editorial_notes': {
                'standard': '<p>A <i>new direction</i> for the band.</p>',
                'short': 'A new direction.',
              },
            };
            final tracks = [
              {
                'id': 'example-song',
                'name': 'Example Song',
                'artists': 'Example Artist',
                'album_name': nested ? 'Other edition' : '',
                'album_id': 'other-album',
                if (nested) 'cover_url': 'https://example.test/other.jpg',
                'duration_ms': 180000,
              },
            ];
            return jsonEncode(
              nested
                  ? {'album_info': info, 'track_list': tracks}
                  : {...info, 'tracks': tracks},
            );
          });
          addTearDown(() => messenger.setMockMethodCallHandler(channel, null));
          await tester.pumpWidget(
            ProviderScope(
              child: MaterialApp(
                theme: MornyeTheme.build(Brightness.light),
                localizationsDelegates: AppLocalizations.localizationsDelegates,
                supportedLocales: AppLocalizations.supportedLocales,
                home: const ExtensionAlbumScreen(
                  extensionId: 'example-metadata',
                  albumId: 'example-album',
                  albumName: 'Album',
                ),
              ),
            ),
          );
          await tester.pumpAndSettle();
          final expected = fetchedName.trim().isEmpty ? 'Album' : fetchedName;
          final album = tester.widget<AlbumScreen>(find.byType(AlbumScreen));
          expect(album.albumName, expected);
          expect(
            album.description,
            '<p>A <i>new direction</i> for the band.</p>',
          );
          expect(album.tracks!.single.albumName, expected);
          expect(
            album.tracks!.single.coverUrl,
            'https://example.test/selected.jpg',
          );
          if (nested) expect(album.tracks!.single.albumId, 'example-album');
          expect(find.text(expected), findsWidgets);
          expect(requests, 1);
          expect(tester.takeException(), isNull);
          await tester.pumpWidget(const SizedBox());
          // The album cover's palette read has a five-second timeout.
          await tester.pump(const Duration(seconds: 6));
        },
      );
    }
  }

  testWidgets('extension album without songs offers Retry', (tester) async {
    SharedPreferences.setMockInitialValues({});
    await tester.binding.setSurfaceSize(const Size(430, 1200));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    const channel = MethodChannel('com.zarz.mornye/backend');
    final messenger = tester.binding.defaultBinaryMessenger;
    var requests = 0;
    messenger.setMockMethodCallHandler(channel, (call) async {
      if (call.method != 'getProviderMetadata') return null;
      requests++;
      return jsonEncode({
        'album_info': {'name': 'Example Album', 'artists': 'Example Artist'},
        'track_list': <Object>[],
      });
    });
    addTearDown(() => messenger.setMockMethodCallHandler(channel, null));
    await tester.pumpWidget(
      ProviderScope(
        child: MaterialApp(
          theme: MornyeTheme.build(Brightness.light),
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          home: const ExtensionAlbumScreen(
            extensionId: 'example-metadata',
            albumId: 'example-album',
            albumName: 'Album',
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.byType(AlbumScreen), findsNothing);
    expect(find.text('No songs found'), findsOneWidget);
    expect(find.text('Retry'), findsOneWidget);
    expect(requests, 1);
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(const SizedBox());
    // Lets the lookup cache write its pending save.
    await tester.pump(const Duration(seconds: 1));
  });

  testWidgets('a Material phone keeps the large title over the failure', (
    tester,
  ) async {
    SharedPreferences.setMockInitialValues({});
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    const channel = MethodChannel('com.zarz.mornye/backend');
    final messenger = tester.binding.defaultBinaryMessenger;
    messenger.setMockMethodCallHandler(channel, (call) async {
      if (call.method != 'getProviderMetadata') return null;
      return jsonEncode({
        'album_info': {'name': 'Example Album', 'artists': 'Example Artist'},
        'track_list': <Object>[],
      });
    });
    addTearDown(() => messenger.setMockMethodCallHandler(channel, null));
    await tester.pumpWidget(
      ProviderScope(
        child: MaterialApp(
          theme: AppTheme.light(),
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          home: const ExtensionAlbumScreen(
            extensionId: 'example-metadata',
            albumId: 'example-album-phone',
            albumName: 'Album',
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.byType(AppSliverHeader), findsOneWidget);
    expect(find.text('No songs found'), findsOneWidget);
    expect(find.text('Retry'), findsOneWidget);
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(const SizedBox());
    await tester.pump(const Duration(seconds: 1));
  });

  testWidgets('a Material phone leads a failed album with plain words', (
    tester,
  ) async {
    SharedPreferences.setMockInitialValues({});
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    const channel = MethodChannel('com.zarz.mornye/backend');
    final messenger = tester.binding.defaultBinaryMessenger;
    // No answer at all: the extension's own message must not come first.
    messenger.setMockMethodCallHandler(channel, (call) async => null);
    addTearDown(() => messenger.setMockMethodCallHandler(channel, null));
    await tester.pumpWidget(
      ProviderScope(
        child: MaterialApp(
          theme: AppTheme.light(),
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          home: const ExtensionAlbumScreen(
            extensionId: 'example-metadata',
            albumId: 'example-album-failed',
            albumName: 'Album',
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    // The shared notice leads with what failed and puts the advice under it.
    expect(find.text("Couldn't open this album"), findsOneWidget);
    expect(find.text('Check your connection and try again.'), findsOneWidget);
    expect(find.textContaining('getProviderMetadata'), findsNothing);
    expect(find.text('Retry'), findsOneWidget);
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(const SizedBox());
    await tester.pump(const Duration(seconds: 1));
  });

  for (final mornye in [false, true]) {
    for (final discs in [1, 2]) {
      testWidgets('online album disc groups (Mornye: $mornye, discs: $discs)', (
        tester,
      ) async {
        tester.view.physicalSize = const Size(430, 1200);
        tester.view.devicePixelRatio = 1;
        addTearDown(tester.view.reset);
        backendMessenger.setMockMethodCallHandler(backendChannel, (call) async {
          if (call.method != 'getProviderMetadata') return null;
          return jsonEncode({
            'album_info': {'name': 'Example Album', 'total_tracks': 2},
            'track_list': [
              for (var index = 0; index < 2; index++)
                {
                  'id': 'song-$index',
                  'name': 'Song $index',
                  'artists': 'Example Artist',
                  'disc_number': index == 0 ? 1 : discs,
                  'total_discs': discs,
                  'track_number': discs == 1 ? index + 1 : 1,
                },
            ],
          });
        });
        await tester.pumpWidget(
          ProviderScope(
            child: MaterialApp(
              theme: mornye ? MornyeTheme.build(Brightness.dark) : ThemeData(),
              localizationsDelegates: AppLocalizations.localizationsDelegates,
              supportedLocales: AppLocalizations.supportedLocales,
              home: ExtensionAlbumScreen(
                extensionId: 'example-metadata',
                albumId: 'disc-album-$mornye-$discs',
                albumName: 'Example Album',
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();
        final tiles = tester.widgetList<TrackListTile>(
          find.byType(TrackListTile),
        );
        expect(tiles.map((tile) => tile.track.discNumber), [1, discs]);
        expect(tiles.map((tile) => tile.track.totalDiscs), [discs, discs]);
        expect(
          tiles.map((tile) => tile.track.trackNumber),
          discs == 1 ? [1, 2] : [1, 1],
        );
        if (discs == 1) {
          expect(find.byType(DiscSeparatorChip), findsNothing);
        } else {
          final headers = tester.widgetList<DiscSeparatorChip>(
            find.byType(DiscSeparatorChip),
          );
          expect(headers.map((header) => header.discNumber), [1, 2]);
          expect(
            tester.getTopLeft(find.text('Disc 2')).dy,
            inExclusiveRange(
              tester.getBottomLeft(find.text('Song 0')).dy,
              tester.getTopLeft(find.text('Song 1')).dy,
            ),
          );
          await tester.longPress(find.text('Song 1'));
          await tester.pumpAndSettle();
          expect(
            tester
                .widgetList<TrackListTile>(find.byType(TrackListTile))
                .map((tile) => tile.isSelected),
            [false, true],
          );
        }
        expect(tester.takeException(), isNull);
        await tester.pumpWidget(const SizedBox());
        // Lets the lookup cache write its pending save.
        await tester.pump(const Duration(seconds: 1));
      });
    }
  }

  for (final scenario
      in <
        ({
          String name,
          List<(String?, bool?)> qualities,
          Set<int> badgedRows,
          String? headerQuality,
          bool headerAtmos,
          bool catalogAtmos,
        })
      >[
        (
          name: 'uniform',
          qualities: [('16-bit', true), ('16-bit', true), ('16-bit', true)],
          badgedRows: {},
          headerQuality: '16-bit',
          headerAtmos: true,
          catalogAtmos: false,
        ),
        (
          name: 'bit depth exception first',
          qualities: [('24-bit', true), ('16-bit', true), ('16 bit', true)],
          badgedRows: {0},
          headerQuality: '16-bit',
          headerAtmos: true,
          catalogAtmos: false,
        ),
        (
          name: 'Atmos exception',
          qualities: [('16-bit', false), ('16-bit', true), ('16-bit', false)],
          badgedRows: {1},
          headerQuality: '16-bit',
          headerAtmos: false,
          catalogAtmos: false,
        ),
        (
          name: 'mixed without a majority',
          qualities: [('16-bit', false), ('24-bit', true)],
          badgedRows: {0, 1},
          headerQuality: null,
          headerAtmos: false,
          catalogAtmos: false,
        ),
        (
          name: 'mostly unknown',
          qualities: [('16-bit', false), (null, false), (null, false)],
          badgedRows: {0},
          headerQuality: null,
          headerAtmos: false,
          catalogAtmos: false,
        ),
        (
          name: 'album Atmos with unknown track modes',
          qualities: [('16-bit', null), ('16-bit', null), ('16-bit', null)],
          badgedRows: {},
          headerQuality: '16-bit',
          headerAtmos: true,
          catalogAtmos: true,
        ),
      ]) {
    testWidgets('Material album quality badges: ${scenario.name}', (
      tester,
    ) async {
      tester.view.physicalSize = const Size(430, 1400);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      await tester.pumpWidget(
        ProviderScope(
          child: MaterialApp(
            theme: ThemeData(),
            localizationsDelegates: AppLocalizations.localizationsDelegates,
            supportedLocales: AppLocalizations.supportedLocales,
            home: AlbumScreen(
              albumId: 'quality-${scenario.name}',
              albumName: 'Example Album',
              extensionId: 'example-metadata',
              audioTraits: [
                'lossless',
                if (scenario.catalogAtmos) 'dolby_atmos',
              ],
              tracks: [
                for (var i = 0; i < scenario.qualities.length; i++)
                  Track(
                    id: 'song-$i',
                    name: 'Song $i',
                    artistName: 'Example Artist',
                    albumName: 'Example Album',
                    duration: 180000,
                    trackNumber: i + 1,
                    audioQuality: scenario.qualities[i].$1,
                    audioModes: switch (scenario.qualities[i].$2) {
                      true => 'DOLBY_ATMOS',
                      false => 'STEREO',
                      null => null,
                    },
                    explicit: i == 0,
                  ),
              ],
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      final rows = find.byType(TrackListTile);
      expect(rows, findsNWidgets(scenario.qualities.length));
      for (var i = 0; i < scenario.qualities.length; i++) {
        final badges = find.descendant(
          of: rows.at(i),
          matching: find.byWidgetPredicate(
            (widget) =>
                widget is AudioQualityBadge || widget is DolbyAtmosBadge,
          ),
        );
        expect(
          badges,
          scenario.badgedRows.contains(i) ? findsWidgets : findsNothing,
          reason: 'Song $i in ${scenario.name}',
        );
      }
      final header = find.byType(HeaderMetaRow);
      if (scenario.headerQuality != null) {
        expect(
          find.descendant(
            of: header,
            matching: find.text(scenario.headerQuality!),
          ),
          findsOneWidget,
        );
      } else {
        expect(
          find.descendant(of: header, matching: find.text('16-bit')),
          findsNothing,
        );
      }
      expect(
        find.descendant(of: header, matching: find.byType(DolbyAtmosLogo)),
        scenario.headerAtmos ? findsOneWidget : findsNothing,
      );
      expect(find.byType(ExplicitBadge), findsOneWidget);
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox());
      await tester.pumpAndSettle();
    });
  }

  testWidgets('album tracks retain the extended tags supplied in search', (
    tester,
  ) async {
    SharedPreferences.setMockInitialValues({});
    await tester.binding.setSurfaceSize(const Size(430, 1200));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    const channel = MethodChannel('com.zarz.mornye/backend');
    const payload = <String, dynamic>{
      'id': 'song-1',
      'spotify_id': 'song-1',
      'name': 'Example Song',
      'artists': 'Example Artist',
      'album_name': 'Example Album',
      'external_urls': 'https://music.example.org/tracks/song-1',
      'duration_ms': 180000,
      'track_number': 1,
      'genre': 'Example Genre',
      'label': 'Example Label',
      'copyright': 'Example Copyright',
      'comment': 'Example Comment',
      'upc': '0123456789012',
      'audio_quality': '16-bit',
      'audio_modes': 'DOLBY_ATMOS',
      'explicit': true,
    };
    var albumRequests = 0;
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(channel, (call) async {
          if (call.method == 'getProviderMetadata') {
            expect(call.arguments, {
              'provider_id': 'example-metadata',
              'resource_type': 'album',
              'resource_id': 'metadata-album',
            });
            albumRequests++;
            return jsonEncode({
              'track_list': [payload],
              'album_info': {
                'name': 'Example Album',
                'total_tracks': 1,
                'album_type': 'album',
                'audio_traits': ['lossless', 'dolby_atmos'],
                'editorial_notes': {'standard': '<p>A new direction.</p>'},
              },
            });
          }
          return null;
        });
    addTearDown(() {
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(channel, null);
    });

    final searchTrack = Track.fromBackendMap(payload);
    expect(searchTrack.genre, 'Example Genre');
    expect(searchTrack.label, 'Example Label');
    expect(searchTrack.copyright, 'Example Copyright');

    final page = ProviderScope(
      child: MaterialApp(
        theme: MornyeTheme.build(Brightness.light),
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        home: const AlbumScreen(
          albumId: 'metadata-album',
          albumName: 'Example Album',
          extensionId: 'example-metadata',
        ),
      ),
    );
    await tester.pumpWidget(page);
    await tester.pumpAndSettle();
    expect(albumRequests, 1);
    expect(find.byType(AlbumDescription), findsOneWidget);
    final albumTrack = tester
        .widget<TrackListTile>(find.byType(TrackListTile).first)
        .track;
    expect(albumTrack.id, searchTrack.id);
    expect(albumTrack.externalUrl, 'https://music.example.org/tracks/song-1');
    expect(albumTrack.externalUrl, searchTrack.externalUrl);
    expect(albumTrack.name, searchTrack.name);
    expect(albumTrack.genre, searchTrack.genre);
    expect(albumTrack.label, searchTrack.label);
    expect(albumTrack.copyright, searchTrack.copyright);
    expect(albumTrack.comment, searchTrack.comment);
    expect(albumTrack.upc, searchTrack.upc);
    expect(albumTrack.albumId, 'metadata-album');
    expect(albumTrack.albumType, 'album');
    expect(albumTrack.totalTracks, 1);
    expect(albumTrack.audioQuality, '16-bit');
    expect(find.text('Lossless'), findsOneWidget);
    expect(find.text('Dolby Atmos'), findsNothing);
    expect(findByTooltip('Dolby Atmos'), findsOneWidget);
    expect(find.byType(AudioQualityBadge), findsNothing);
    expect(find.byType(DolbyAtmosBadge), findsNothing);
    expect(find.byType(ExplicitBadge), findsOneWidget);
    await tester.pumpWidget(const SizedBox());
    await tester.pumpAndSettle();
    await tester.pumpWidget(page);
    await tester.pumpAndSettle();
    expect(albumRequests, 1);
    expect(
      tester
          .widget<AlbumDescription>(find.byType(AlbumDescription))
          .description,
      '<p>A new direction.</p>',
    );
    await tester.pumpWidget(const SizedBox());
    await tester.pumpAndSettle();
  });
}
