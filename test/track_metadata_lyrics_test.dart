import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:mornye/l10n/l10n.dart';
import 'package:mornye/providers/download_history_provider.dart';
import 'package:mornye/screens/track_metadata_screen.dart';
import 'package:mornye/services/player_lyrics_persistence.dart';
import 'package:mornye/theme/mornye_theme.dart';
import 'package:mornye/widgets/lyrics_finder/lyrics_finder.dart';
import 'package:mornye/widgets/song_details/song_words.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  const channel = MethodChannel('com.zarz.mornye/backend');
  final messenger =
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;

  for (final (mornye, fallbackExplicit) in [
    (false, false),
    (false, true),
    (true, true),
  ]) {
    final look = mornye ? 'Fetch from Online' : 'Look online';
    final save = mornye ? 'Embed Lyrics' : 'Save to file';
    for (final fileExplicit in <bool?>[true, false, null]) {
      testWidgets(
        'lyrics embed preserves tags with fallback explicit=$fallbackExplicit '
        'and file explicit=$fileExplicit (Mornye=$mornye)',
        (tester) async {
          SharedPreferences.setMockInitialValues({});
          tester.view.physicalSize = const Size(1000, 2400);
          tester.view.devicePixelRatio = 1;
          addTearDown(tester.view.resetPhysicalSize);
          addTearDown(tester.view.resetDevicePixelRatio);
          const path = 'content://library/document/song.opus';
          final workingPath = '${Directory.systemTemp.path}/lyrics-test.opus';
          const lyrics = '[00:01.00]Fresh online lyrics';
          List<String>? embedArguments;
          var copies = 0;
          const ffmpeg = MethodChannel('flutter.arthenica.com/ffmpeg_kit');
          const events = MethodChannel(
            'flutter.arthenica.com/ffmpeg_kit_event',
          );
          const paths = MethodChannel('plugins.flutter.io/path_provider');
          messenger.setMockMethodCallHandler(paths, (_) async {
            return Directory.systemTemp.path;
          });
          messenger.setMockMethodCallHandler(events, (_) async => null);
          messenger.setMockMethodCallHandler(ffmpeg, (call) async {
            if (call.method == 'ffmpegSession') {
              embedArguments = List<String>.from(
                (call.arguments as Map)['arguments'] as List,
              );
              // Inspect the real embed command without writing an audio file.
              throw PlatformException(code: 'captured_embed');
            }
            return null;
          });
          messenger.setMockMethodCallHandler(channel, (call) async {
            switch (call.method) {
              case 'safStat':
                return jsonEncode({'exists': true, 'size': 100});
              case 'readAudioMetadata':
              case 'getSafFileModTimes':
                return '{}';
              case 'safCopyToTemp':
                return copies++ == 0 ? '' : workingPath;
              case 'extractCoverToFile':
                return jsonEncode({'error': 'No cover'});
              case 'getLyricsLRCWithSource':
                return jsonEncode({'lyrics': '', 'source': ''});
              case 'getEnabledLyricsProviders':
                return jsonEncode(['lrclib']);
              case 'getLyricsFromProvider':
                return jsonEncode({
                  'lyrics': lyrics,
                  'sync_type': 'LINE_SYNCED',
                });
              case 'readFileMetadata':
                if ((call.arguments as Map)['file_path'] != workingPath) {
                  return '{}';
                }
                return jsonEncode({
                  'title': ' File title ',
                  'artist': ' First Artist; Second Artist ',
                  'album': ' ',
                  'album_artist': ' Album Artist ',
                  'date': ' 2026-01-02 ',
                  'isrc': ' EXAMPLE12345 ',
                  'genre': ' Genre ',
                  'label': ' Label ',
                  'copyright': ' Copyright ',
                  'composer': ' Composer ',
                  'comment': ' Comment ',
                  'lyrics': 'Old embedded lyrics',
                  'track_number': 2,
                  'total_tracks': 12,
                  'disc_number': 1,
                  'total_discs': 3,
                  'explicit': fileExplicit,
                });
              default:
                return null;
            }
          });
          addTearDown(() {
            for (final mocked in [channel, ffmpeg, events, paths]) {
              messenger.setMockMethodCallHandler(mocked, null);
            }
          });
          await tester.pumpWidget(
            ProviderScope(
              child: MaterialApp(
                theme: mornye ? MornyeTheme.build(Brightness.dark) : null,
                localizationsDelegates: AppLocalizations.localizationsDelegates,
                supportedLocales: AppLocalizations.supportedLocales,
                home: TrackMetadataScreen(
                  item: DownloadHistoryItem(
                    id: 'lyrics-song',
                    trackName: 'Fallback title',
                    artistName: 'Fallback artist',
                    albumName: 'Fallback album',
                    filePath: path,
                    service: 'example-provider',
                    downloadedAt: DateTime(2026),
                    format: 'opus',
                    explicit: fallbackExplicit,
                  ),
                ),
              ),
            ),
          );
          await tester.pumpAndSettle();
          // Lyrics a file lacks are asked for once more after a moment.
          await tester.pump(const Duration(seconds: 6));
          await tester.pumpAndSettle();
          await tester.ensureVisible(find.text(look));
          await tester.tap(find.text(look));
          await tester.pumpAndSettle();
          expect(find.byType(LyricsFinder), findsOneWidget);
          expect(find.text('Synced · 1 line'), findsWidgets);
          expect(copies, 0);
          await tester.tap(find.text('Save lyrics'));
          await tester.pumpAndSettle();
          // The file could not be opened: its lyrics are kept for another try.
          expect(copies, 1);
          expect(find.byType(SnackBar), findsOneWidget);
          await tester.pump(const Duration(seconds: 10));
          await tester.pumpAndSettle();
          expect(find.byType(SnackBar), findsNothing);
          expect(find.text('Fresh online lyrics'), findsOneWidget);
          if (mornye) {
            // The box spans the group, not just the longest line, so its
            // scrollbar sits at the group's edge.
            final lyricsBox = find.ancestor(
              of: find.text('Fresh online lyrics'),
              matching: find.byType(Scrollbar),
            );
            final sourceRow = find
                .ancestor(
                  of: find.textContaining('LRCLIB'),
                  matching: find.byType(Row),
                )
                .first;
            expect(
              tester.getSize(lyricsBox).width,
              moreOrLessEquals(tester.getSize(sourceRow).width, epsilon: 1),
            );
          } else {
            await tester.tap(find.text('Fresh online lyrics'));
            await tester.pumpAndSettle();
          }
          await tester.ensureVisible(find.text(save));
          // Start the file work outside the fake clock so its cleanup can finish.
          await tester.runAsync(() async {
            await tester.tap(find.text(save));
            for (var i = 0; i < 100 && embedArguments == null; i++) {
              await Future<void>.delayed(const Duration(milliseconds: 10));
            }
            // A spinner turns until the working copy is gone again.
            for (var i = 0; i < 40; i++) {
              await tester.pump(const Duration(milliseconds: 50));
              await Future<void>.delayed(const Duration(milliseconds: 10));
              if (!tester.binding.hasScheduledFrame) break;
            }
          });
          await tester.pumpAndSettle();
          expect(embedArguments, isNotNull);
          expect(
            embedArguments,
            containsAllInOrder(['-map_metadata', '0:s:a:0']),
          );
          final tags = <String, String>{};
          for (var i = 0; i < embedArguments!.length - 1; i++) {
            if (embedArguments![i] != '-metadata') continue;
            final tag = embedArguments![i + 1];
            final separator = tag.indexOf('=');
            tags[tag.substring(0, separator)] = tag.substring(separator + 1);
          }
          expect(tags, {
            'TITLE': 'File title',
            'ARTIST': 'First Artist; Second Artist',
            'ALBUM': 'Fallback album',
            'ALBUMARTIST': 'Album Artist',
            'DATE': '2026-01-02',
            'YEAR': '2026',
            'ISRC': 'EXAMPLE12345',
            'GENRE': 'Genre',
            'ORGANIZATION': 'Label',
            'COPYRIGHT': 'Copyright',
            'COMPOSER': 'Composer',
            'COMMENT': 'Comment',
            'TRACKNUMBER': '2/12',
            'DISCNUMBER': '1/3',
            'LYRICS': lyrics,
            'UNSYNCEDLYRICS': lyrics,
            if (fallbackExplicit || fileExplicit == true) 'ITUNESADVISORY': '1',
          });
          expect(tester.takeException(), isNull);
        },
      );
    }
  }

  testWidgets('lyrics for the song that plays wait until it ends', (
    tester,
  ) async {
    SharedPreferences.setMockInitialValues({});
    tester.view.physicalSize = const Size(1000, 2400);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    const path = 'content://library/document/playing.flac';
    const lyrics = '[00:01.00]Fresh online lyrics';
    final calls = <String>[];
    messenger.setMockMethodCallHandler(channel, (call) async {
      calls.add(call.method);
      return switch (call.method) {
        'safStat' => jsonEncode({'exists': true, 'size': 100}),
        'getLyricsLRCWithSource' => jsonEncode({'lyrics': '', 'source': ''}),
        'getEnabledLyricsProviders' => jsonEncode(['lrclib']),
        'getLyricsFromProvider' => jsonEncode({
          'lyrics': lyrics,
          'sync_type': 'LINE_SYNCED',
        }),
        'editFileMetadata' => jsonEncode({'success': true, 'method': 'native'}),
        _ => '{}',
      };
    });
    addTearDown(() => messenger.setMockMethodCallHandler(channel, null));
    final player = Object();
    await safPlayerLyrics.hold(player, path);
    await tester.pumpWidget(
      ProviderScope(
        child: MaterialApp(
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          home: TrackMetadataScreen(
            item: DownloadHistoryItem(
              id: 'playing-song',
              trackName: 'Title',
              artistName: 'Artist',
              albumName: 'Album',
              filePath: path,
              service: 'example-provider',
              downloadedAt: DateTime(2026),
              format: 'flac',
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    await tester.pump(const Duration(seconds: 6));
    await tester.pumpAndSettle();
    await tester.ensureVisible(find.text('Look online'));
    await tester.tap(find.text('Look online'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Save lyrics'));
    await tester.pump();
    await tester.pump(const Duration(seconds: 1));
    expect(safPlayerLyrics.pendingLyrics(path), lyrics);
    expect(find.text('Fresh online lyrics'), findsWidgets);
    expect(calls, isNot(contains('safCopyToTemp')));
    expect(calls, isNot(contains('editFileMetadata')));

    safPlayerLyrics.release(player);
    await tester.pump(const Duration(seconds: 1));
    expect(calls, contains('editFileMetadata'));
    await tester.pumpWidget(const SizedBox());
    await tester.pump(const Duration(seconds: 10));
  });

  for (final scenario in [
    'fallback',
    'filename only',
    'local',
    'instrumental',
    'empty',
    'unavailable',
  ]) {
    testWidgets('metadata reads local lyrics: $scenario', (tester) async {
      SharedPreferences.setMockInitialValues({});
      const path = 'content://library/document/song.flac';
      const lyrics = '[00:01.00]A locally stored lyric line';
      var metadataReads = 0;
      messenger.setMockMethodCallHandler(channel, (call) async {
        switch (call.method) {
          case 'safStat':
            return jsonEncode({'exists': true, 'size': 100});
          case 'readAudioMetadata':
            return jsonEncode({
              'metadataFromFilename': scenario == 'filename only',
            });
          case 'getLyricsLRCWithSource':
            // Opening metadata must never trigger an online lyrics request.
            expect((call.arguments as Map)['file_path'], path);
            if (scenario == 'unavailable') {
              throw PlatformException(code: 'backend_unavailable');
            }
            return jsonEncode({
              'lyrics': scenario == 'instrumental'
                  ? '[instrumental:true]'
                  : scenario == 'local'
                  ? lyrics
                  : '',
              'source': scenario == 'local' ? 'Embedded' : '',
            });
          case 'readFileMetadata':
            expect((call.arguments as Map)['file_path'], path);
            metadataReads++;
            return jsonEncode({'lyrics': scenario == 'empty' ? '' : lyrics});
          case 'getSafFileModTimes':
            return '{}';
          default:
            return null;
        }
      });
      addTearDown(() => messenger.setMockMethodCallHandler(channel, null));
      final item = DownloadHistoryItem(
        id: 'local-song',
        trackName: 'Song',
        artistName: 'Artist',
        albumName: 'Album',
        filePath: path,
        service: 'example-provider',
        downloadedAt: DateTime(2026),
        format: 'flac',
      );
      await tester.pumpWidget(
        ProviderScope(
          child: MaterialApp(
            localizationsDelegates: AppLocalizations.localizationsDelegates,
            supportedLocales: AppLocalizations.supportedLocales,
            home: TrackMetadataScreen(item: item),
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(
        metadataReads,
        ['local', 'instrumental'].contains(scenario) ? 0 : 1,
      );
      expect(
        find.text('A locally stored lyric line'),
        ['empty', 'instrumental'].contains(scenario)
            ? findsNothing
            : findsOneWidget,
      );
      expect(
        find.text('Instrumental track'),
        scenario == 'instrumental' ? findsOneWidget : findsNothing,
      );
      expect(
        find.text('No lyrics found in this file'),
        scenario == 'empty' ? findsOneWidget : findsNothing,
      );
      expect(find.text('Embed Lyrics'), findsNothing);
      expect(tester.takeException(), isNull);
    });
  }

  for (final extension in ['flac', 'mp3', 'm4a', null]) {
    final embed = extension != null;
    final format = extension ?? 'flac';
    testWidgets(
      embed
          ? 'lyrics embedded before a swipe go back to their own song ($format)'
          : 'lyrics that are not saved leave the song as it was',
      (tester) async {
        SharedPreferences.setMockInitialValues({});
        tester.view.physicalSize = const Size(1000, 2400);
        tester.view.devicePixelRatio = 1;
        addTearDown(tester.view.reset);
        final pending = Completer<void>();
        var started = false;
        Future<void> waitForSwipe() {
          started = true;
          return pending.future;
        }

        final written = <String>[];
        messenger.setMockMethodCallHandler(channel, (call) async {
          final arguments = call.arguments is Map
              ? call.arguments as Map
              : null;
          switch (call.method) {
            case 'safStat':
              return jsonEncode({'exists': true, 'size': 100});
            case 'readAudioMetadata':
            case 'readFileMetadata':
            case 'getSafFileModTimes':
              return '{}';
            case 'getLyricsLRCWithSource':
              return jsonEncode({'lyrics': '', 'source': ''});
            case 'getEnabledLyricsProviders':
              return jsonEncode(['lrclib']);
            case 'getLyricsFromProvider':
              return jsonEncode({
                'lyrics': '[00:01.00]A line of the first song',
                'sync_type': 'LINE_SYNCED',
              });
            case 'safCopyToTemp':
              return '${Directory.systemTemp.path}/embed-swipe-test.$format';
            case 'editFileMetadata':
              expect(arguments!['file_path'], endsWith('.$format'));
              expect(jsonDecode(arguments['metadata_json'] as String), {
                'lyrics': '[00:01.00]A line of the first song',
                'artist_tag_mode': anything,
                'cover_path': '',
              });
              await waitForSwipe();
              return jsonEncode({'success': true, 'method': 'native'});
            case 'embedLyricsToFile':
              await waitForSwipe();
              return jsonEncode({'success': true});
            case 'writeTempToSaf':
              written.add(arguments!['saf_uri'] as String);
              return jsonEncode({'success': true});
            default:
              return null;
          }
        });
        addTearDown(() => messenger.setMockMethodCallHandler(channel, null));
        final items = [
          for (final name in ['First song', 'Second song'])
            DownloadHistoryItem(
              id: name,
              trackName: name,
              artistName: 'Artist',
              albumName: 'Album',
              filePath: 'content://library/document/$name.$format',
              service: 'example-provider',
              downloadedAt: DateTime(2026),
              format: format,
            ),
        ];
        await tester.pumpWidget(
          ProviderScope(
            child: MaterialApp(
              localizationsDelegates: AppLocalizations.localizationsDelegates,
              supportedLocales: AppLocalizations.supportedLocales,
              home: TrackMetadataScreen(
                item: items.first,
                historyNavigationItems: items,
                navigationIndex: 0,
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();
        // Lyrics a file lacks are asked for once more after a moment.
        await tester.pump(const Duration(seconds: 6));
        await tester.pumpAndSettle();
        await tester.ensureVisible(find.text('Look online'));
        await tester.tap(find.text('Look online'));
        await tester.pumpAndSettle();
        expect(find.byType(LyricsFinder), findsOneWidget);
        expect(started, isFalse);
        await tester.tap(find.text(embed ? 'Save lyrics' : 'Cancel'));
        await tester.pumpAndSettle();
        expect(find.byType(LyricsFinder), findsNothing);
        expect(started, embed);
        expect(
          find.text('A line of the first song'),
          embed ? findsOneWidget : findsNothing,
        );

        await tester.fling(
          find.byType(TrackMetadataScreen),
          const Offset(-400, 0),
          1500,
        );
        await tester.pumpAndSettle();
        await tester.pump(const Duration(seconds: 6));
        await tester.pumpAndSettle();
        expect(find.text('Second song'), findsWidgets);
        expect(find.text('No lyrics found in this file'), findsOneWidget);

        pending.complete();
        await tester.pumpAndSettle();
        expect(written, embed ? [items.first.filePath] : isEmpty);
        expect(find.text('A line of the first song'), findsNothing);
        expect(find.byType(SongWordsSheet), findsNothing);
        expect(find.text('No lyrics found in this file'), findsOneWidget);
        expect(tester.takeException(), isNull);
      },
    );
  }
}
