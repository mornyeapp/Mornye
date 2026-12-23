import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mornye/l10n/l10n.dart';
import 'package:mornye/models/settings.dart';
import 'package:mornye/models/unified_library_item.dart';
import 'package:mornye/providers/settings_provider.dart';
import 'package:mornye/services/device_folder.dart';
import 'package:mornye/services/library_database.dart';
import 'package:mornye/services/playable_media.dart';
import 'package:mornye/theme/app_theme.dart';
import 'package:mornye/theme/mornye_theme.dart';
import 'package:mornye/utils/desktop_platform.dart';
import 'package:mornye/widgets/app_action_button.dart';
import 'package:mornye/widgets/device_transfer_sheet.dart';
import 'package:shared_preferences/shared_preferences.dart';

class _Card extends DeviceFolder {
  const _Card() : super('content://example/tree/sd', 'SD card/Music');

  @override
  Future<int?> freeBytes() async => 1024 * 1024 * 1024;
}

Future<void> _open(
  WidgetTester tester, {
  bool desktop = false,
  int missing = 0,
  UnifiedLibraryItem? albumTrack,
}) async {
  SharedPreferences.setMockInitialValues({});
  debugDesktopPlatformOverride = desktop;
  addTearDown(() => debugDesktopPlatformOverride = null);
  tester.view.physicalSize = Size(desktop ? 1280 : 360, 720);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  await tester.pumpWidget(
    ProviderScope(
      overrides: [
        initialSettingsProvider.overrideWithValue(const AppSettings()),
      ],
      child: MaterialApp(
        theme: desktop ? MornyeTheme.build(Brightness.light) : AppTheme.light(),
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        home: const Scaffold(body: Text('Library')),
      ),
    ),
  );
  await tester.pumpAndSettle();
  if (albumTrack != null) {
    final action = deviceTransferAction(tester.element(find.text('Library')), [
      albumTrack,
    ], album: 'Mix');
    action!.onSelected!();
    await tester.pumpAndSettle();
    return;
  }
  showDeviceTransfer(
    tester.element(find.text('Library')),
    const [
      PlayableMedia(
        id: '1',
        source: 'content://example/song',
        title: 'Day',
        artist: 'Band',
        album: 'Album',
      ),
    ],
    playlist: (title: 'Mix', id: 'playlist:1'),
    missing: missing,
    pickFolder: (_) async => const _Card(),
  );
  await tester.pumpAndSettle();
}

void main() {
  testWidgets(
    'Android album action sends a song and playlist to the selected tree',
    (tester) async {
      final root = (await tester.runAsync(
        () => Directory.systemTemp.createTemp('transfer-ui-'),
      ))!;
      addTearDown(() => root.delete(recursive: true));
      final source = File('${root.path}/song.mp3');
      await tester.runAsync(() => source.writeAsString('song'));
      const channel = MethodChannel('com.zarz.mornye/backend');
      final messenger = tester.binding.defaultBinaryMessenger;
      final writes = <String>[];
      messenger.setMockMethodCallHandler(channel, (call) async {
        switch (call.method) {
          case 'pickSafTree':
            return '{"tree_uri":"content://example/tree/card","display_name":"SD Card"}';
          case 'safFreeBytes':
            return 12345678;
          case 'safTransferFile':
            final args = call.arguments as Map<Object?, Object?>;
            writes.add(
              "${args['tree_uri']}/${args['relative_dir']}/${args['file_name']}",
            );
            return 'copied';
        }
        return null;
      });
      addTearDown(() => messenger.setMockMethodCallHandler(channel, null));
      await _open(
        tester,
        albumTrack: UnifiedLibraryItem.fromLocalLibrary(
          LocalLibraryItem(
            id: '1',
            trackName: 'Day',
            artistName: 'Band',
            albumName: 'Album',
            filePath: source.path,
            scannedAt: DateTime(2026),
          ),
        ),
      );
      await tester.tap(find.text('Choose a folder on the player or SD card'));
      await tester.pumpAndSettle();
      expect(find.text('SD Card'), findsOneWidget);
      final start = find.text('Transfer');
      await tester.ensureVisible(start);
      await tester.pumpAndSettle();
      await tester.tap(start);
      for (
        var attempt = 0;
        attempt < 100 && find.textContaining('Copied 1').evaluate().isEmpty;
        attempt++
      ) {
        await tester.pump(const Duration(milliseconds: 50));
        await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 10)),
        );
      }
      expect(writes, [
        'content://example/tree/card/Music/Band/Album/Day.mp3',
        'content://example/tree/card/Music/Mix.m3u8',
      ]);
      expect(find.textContaining('Copied 1'), findsOneWidget);
      expect(await tester.runAsync(source.readAsString), 'song');
    },
  );

  for (final desktop in [false, true]) {
    testWidgets('configure a transfer on ${desktop ? 'desktop' : 'Android'}', (
      tester,
    ) async {
      await _open(tester, desktop: desktop);
      expect(deviceTransferSupported, isTrue);
      expect(find.text('Rockbox'), findsOneWidget);
      expect(find.text('Original files'), findsOneWidget);
      AppActionButton start() =>
          tester.widget(find.widgetWithText(AppActionButton, 'Transfer'));
      expect(start().onPressed, isNull);
      Future<void> choose(String text) async {
        final option = find.text(text);
        await tester.ensureVisible(option);
        await tester.pumpAndSettle();
        await tester.tap(option);
        await tester.pumpAndSettle();
      }

      await choose('Choose a folder on the player or SD card');
      expect(find.text('SD card/Music'), findsOneWidget);
      expect(find.textContaining('GB available'), findsOneWidget);
      expect(start().onPressed, isNotNull);
      await choose('Player');
      await choose('Sony Walkman NW-A306');
      expect(find.text('Save M3U playlist'), findsOneWidget);
      expect(find.text('Original files'), findsOneWidget);
      await choose('Player');
      await choose('FiiO X5 II');
      expect(find.text('Save M3U8 playlist'), findsOneWidget);
      expect(find.text('Original files'), findsOneWidget);
      await choose('Player');
      await choose('Other player');
      expect(find.text('Rockbox'), findsNothing);
      await choose('Audio format');
      await choose('MP3 · 320 kbps');
      expect(find.text('MP3 · 320 kbps'), findsOneWidget);
      expect(find.textContaining('Updates the playlist'), findsOneWidget);
      await choose('Save M3U8 playlist');
      expect(find.textContaining('Updates the playlist'), findsNothing);
      expect(tester.takeException(), isNull);
    });
  }

  testWidgets('a partial collection cannot overwrite a complete playlist', (
    tester,
  ) async {
    await _open(tester, missing: 2);
    expect(find.textContaining('2 unavailable or online only'), findsOneWidget);
    expect(find.text('Save M3U8 playlist'), findsNothing);
  });

  test('unsupported phones do not offer device transfer', () {
    debugDesktopPlatformOverride = false;
    debugDefaultTargetPlatformOverride = TargetPlatform.iOS;
    addTearDown(() {
      debugDefaultTargetPlatformOverride = null;
      debugDesktopPlatformOverride = null;
    });
    expect(deviceTransferSupported, isFalse);
  });
}
