import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:mornye/l10n/l10n.dart';
import 'package:mornye/models/download_item.dart';
import 'package:mornye/models/track.dart';
import 'package:mornye/providers/download_queue_provider.dart';
import 'package:mornye/providers/extension_provider.dart';
import 'package:mornye/screens/track_metadata_screen.dart';
import 'package:mornye/screens/track_metadata_edit_sheet.dart';
import 'package:mornye/services/link/desktop/link_desktop_backend.dart';
import 'package:mornye/services/link/desktop/link_desktop_host.dart';
import 'package:mornye/services/link/link_protocol.dart';
import 'package:mornye/theme/app_theme.dart';
import 'package:mornye/utils/desktop_platform.dart';

import 'support/app_icon_finder.dart';

class _Extensions extends ExtensionNotifier {
  @override
  ExtensionState build() => const ExtensionState(isInitialized: true);
}

class _Host extends LinkDesktopHost {
  @override
  LinkDesktopHostState build() => const LinkDesktopHostState(
    phase: LinkHostPhase.running,
    server: LinkHostServer(
      port: 47710,
      fingerprint: 'ab',
      serverId: 'desktop',
      name: 'Office',
    ),
    clients: [
      LinkClientInfo(deviceId: 'phone', name: 'Mobile', platform: 'android'),
    ],
  );
}

Future<void> _settleFileIo(WidgetTester tester) async {
  await tester.runAsync(() async {
    var idleFrames = 0;
    for (var i = 0; i < 200 && idleFrames < 3; i++) {
      await tester.pump(const Duration(milliseconds: 50));
      await Future<void>.delayed(const Duration(milliseconds: 25));
      idleFrames = tester.binding.hasScheduledFrame ? 0 : idleFrames + 1;
    }
    expect(idleFrames, 3);
  });
  await tester.pumpAndSettle();
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  const channel = MethodChannel('com.zarz.mornye/backend');
  final messenger =
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
  const ffmpegEvents = MethodChannel('flutter.arthenica.com/ffmpeg_kit_event');
  Completer<String>? pendingMetadata;
  var metadataReads = 0;

  setUp(() {
    SharedPreferences.setMockInitialValues({});
    FlutterSecureStorage.setMockInitialValues({});
    pendingMetadata = null;
    metadataReads = 0;
    messenger.setMockMethodCallHandler(ffmpegEvents, (_) async => null);
    messenger.setMockMethodCallHandler(channel, (call) async {
      if (call.method == 'readFileMetadata') {
        metadataReads++;
        return pendingMetadata?.future ?? jsonEncode({'audio_codec': 'flac'});
      }
      return switch (call.method) {
        'safStat' => jsonEncode({'exists': true, 'size': 100}),
        'readAudioMetadata' => '{}',
        'getLyricsLRCWithSource' => jsonEncode({'lyrics': ''}),
        'extractCoverToFile' => jsonEncode({'error': 'No cover'}),
        'getSafFileModTimes' => '{}',
        _ => null,
      };
    });
  });

  tearDown(() {
    debugDesktopPlatformOverride = null;
    messenger.setMockMethodCallHandler(ffmpegEvents, null);
    messenger.setMockMethodCallHandler(channel, null);
  });

  for (final afterSave in [false, true]) {
    testWidgets('closing metadata during an editor read is safe ($afterSave)', (
      tester,
    ) async {
      // Exercise the shared page lifecycle with the fake native channel.
      debugDesktopPlatformOverride = false;
      tester.view.physicalSize = const Size(1200, 800);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      await tester.pumpWidget(
        ProviderScope(
          overrides: [extensionProvider.overrideWith(_Extensions.new)],
          child: MaterialApp(
            theme: AppTheme.light(),
            localizationsDelegates: AppLocalizations.localizationsDelegates,
            supportedLocales: AppLocalizations.supportedLocales,
            home: TrackMetadataScreen(
              item: DownloadHistoryItem(
                id: 'local-song',
                trackName: 'Song',
                artistName: 'Artist',
                albumName: 'Album',
                filePath: 'content://library/document/song.flac',
                service: 'example-provider',
                downloadedAt: DateTime(2026),
                format: 'flac',
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      // Lyrics a file lacks are asked for once more after a moment.
      await tester.pump(const Duration(seconds: 6));
      await tester.pumpAndSettle();
      await tester.tap(findAppIcon(Icons.more_vert));
      await tester.pumpAndSettle();
      final gate = Completer<String>();
      if (!afterSave) pendingMetadata = gate;
      final reads = metadataReads;
      await tester.tap(find.text('Edit and convert'));
      await tester.pumpAndSettle();
      await tester.ensureVisible(find.text('Edit Metadata'));
      await tester.tap(find.text('Edit Metadata'));
      if (afterSave) {
        await _settleFileIo(tester);
      } else {
        // Its page says that the tags are read for as long as it takes.
        await tester.pump(const Duration(seconds: 1));
      }
      if (afterSave) {
        expect(find.byType(EditMetadataSheet), findsOneWidget);
        pendingMetadata = gate;
        Navigator.of(tester.element(find.byType(EditMetadataSheet))).pop(true);
        await tester.pumpAndSettle();
      }
      expect(metadataReads, greaterThan(reads));
      await tester.pumpWidget(const SizedBox.shrink());
      gate.complete(jsonEncode({'title': 'Saved song', 'audio_codec': 'flac'}));
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
      expect(find.byType(EditMetadataSheet), findsNothing);
    });
  }

  testWidgets('desktop song menu offers a connected phone the local file', (
    tester,
  ) async {
    debugDesktopPlatformOverride = true;
    tester.view.physicalSize = const Size(1200, 1000);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final directory = Directory.systemTemp.createTempSync('link-song-');
    addTearDown(() => directory.deleteSync(recursive: true));
    final file = File('${directory.path}/song.flac')..writeAsStringSync('mock');
    final container = ProviderContainer(
      overrides: [
        extensionProvider.overrideWith(_Extensions.new),
        linkDesktopHostProvider.overrideWith(_Host.new),
      ],
    );
    addTearDown(container.dispose);
    container.read(linkDesktopHostProvider);
    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: MaterialApp(
          theme: AppTheme.light(),
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          home: TrackMetadataScreen(
            item: DownloadHistoryItem(
              id: 'file',
              trackName: 'Song',
              artistName: 'Artist',
              albumName: 'Album',
              filePath: file.path,
              service: 'example',
              downloadedAt: DateTime(2026),
            ),
          ),
        ),
      ),
    );
    await _settleFileIo(tester);
    await tester.tap(findAppIcon(Icons.more_vert));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Send and share'));
    await tester.pumpAndSettle();
    expect(find.text('Send to Mobile'), findsOneWidget);
  });

  for (final desktop in [true, false]) {
    testWidgets(
      'Material song page More button opens a ${desktop ? 'menu' : 'card'}',
      (tester) async {
        debugDesktopPlatformOverride = desktop;
        tester.view.physicalSize = desktop
            ? const Size(1200, 800)
            : const Size(900, 1800);
        tester.view.devicePixelRatio = 1;
        addTearDown(tester.view.reset);
        await tester.pumpWidget(
          ProviderScope(
            overrides: [extensionProvider.overrideWith(_Extensions.new)],
            child: MaterialApp(
              theme: AppTheme.light(),
              localizationsDelegates: AppLocalizations.localizationsDelegates,
              supportedLocales: AppLocalizations.supportedLocales,
              home: TrackMetadataScreen(
                item: DownloadHistoryItem(
                  id: 'local-song',
                  trackName: 'Song',
                  artistName: 'Artist',
                  albumName: 'Album',
                  filePath: 'content://library/document/song.flac',
                  service: 'example-provider',
                  downloadedAt: DateTime(2026),
                  format: 'flac',
                ),
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();
        await tester.tap(findAppIcon(Icons.more_vert));
        await tester.pumpAndSettle();
        // Items that do not depend on the file being readable, since the
        // desktop backend library is absent under flutter test.
        // A content URI is not a place the file manager can show.
        expect(find.text('Show in File Manager'), findsNothing);
        // A tablet's tile says the name alone.
        if (desktop) expect(find.text('Go to Artist'), findsOneWidget);
        final menu = find.byKey(const ValueKey('song-menu'));
        expect(menu, findsOneWidget);
        expect(find.byType(BottomSheet), findsNothing);
        final button = tester.getRect(findAppIcon(Icons.more_vert));
        expect(
          tester.getRect(menu.first).top,
          desktop
              ? greaterThanOrEqualTo(button.bottom - 1)
              : greaterThanOrEqualTo(0),
        );
        await tester.tap(find.text('Edit and convert'));
        await tester.pumpAndSettle();
        expect(find.text('Re-download'), findsOneWidget);
        await tester.sendKeyEvent(LogicalKeyboardKey.escape);
        await tester.pumpAndSettle();
        await tester.tap(find.text('Copy'));
        await tester.pumpAndSettle();
        expect(find.text('Copy file path'), findsOneWidget);
        expect(find.text('Copy track and artist'), findsOneWidget);
        await tester.sendKeyEvent(LogicalKeyboardKey.escape);
        await tester.pumpAndSettle();
        await tester.sendKeyEvent(LogicalKeyboardKey.escape);
        await tester.pumpAndSettle();
        expect(menu, findsNothing);
      },
    );
  }

  testWidgets('a song waiting in the download queue offers no Re-download', (
    tester,
  ) async {
    debugDesktopPlatformOverride = false;
    tester.view.physicalSize = const Size(900, 1800);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    String? copied;
    messenger.setMockMethodCallHandler(SystemChannels.platform, (call) async {
      if (call.method == 'Clipboard.setData') {
        copied = (call.arguments as Map)['text'] as String?;
      }
      return null;
    });
    addTearDown(
      () => messenger.setMockMethodCallHandler(SystemChannels.platform, null),
    );
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          extensionProvider.overrideWith(_Extensions.new),
          downloadQueueProvider.overrideWith(_WaitingQueue.new),
        ],
        child: MaterialApp(
          theme: AppTheme.light(),
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          home: TrackMetadataScreen(
            item: DownloadHistoryItem(
              id: 'local-song',
              trackName: 'Song',
              artistName: 'Artist',
              albumName: 'Album',
              filePath: 'content://library/document/song.flac',
              service: 'example-provider',
              downloadedAt: DateTime(2026),
              format: 'flac',
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(findAppIcon(Icons.more_vert));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Edit and convert'));
    await tester.pumpAndSettle();
    expect(find.text('Edit Metadata'), findsOneWidget);
    expect(find.text('Re-download'), findsNothing);
    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Copy'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Copy track and artist'));
    await tester.pumpAndSettle();
    expect(copied, 'Song - Artist');
  });
}

class _WaitingQueue extends DownloadQueueNotifier {
  @override
  DownloadQueueState build() => DownloadQueueState(
    items: [
      DownloadItem(
        id: 'waiting',
        track: const Track(
          id: 'catalog:1',
          name: 'Song',
          artistName: 'Artist',
          albumName: 'Album',
          duration: 240,
        ),
        service: 'example-provider',
        createdAt: DateTime(2026),
      ),
    ],
  );
}
