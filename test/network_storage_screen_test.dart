import 'dart:async';
import 'dart:io';
import 'dart:math' show max, min;

import 'package:cupertino_ui/cupertino_ui.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter/gestures.dart' show PointerDeviceKind;
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/misc.dart' show Override;
import 'package:flutter_test/flutter_test.dart';
import 'package:mornye/l10n/l10n.dart';
import 'package:mornye/models/library_database_models.dart';
import 'package:mornye/models/settings.dart';
import 'package:mornye/providers/local_library_provider.dart';
import 'package:mornye/providers/music_player_provider.dart';
import 'package:mornye/providers/network_upload_provider.dart';
import 'package:mornye/providers/playback_provider.dart';
import 'package:mornye/providers/settings_provider.dart';
import 'package:mornye/screens/network_storage_screen.dart';
import 'package:mornye/services/link/features/link_save_offline.dart';
import 'package:mornye/services/link/link_source_names.dart';
import 'package:mornye/services/local_network_access.dart';
import 'package:mornye/services/network_certificate.dart';
import 'package:mornye/services/network_library_upload.dart';
import 'package:mornye/services/network_storage_service.dart';
import 'package:mornye/services/playable_media.dart';
import 'package:mornye/services/music_player_service.dart'
    show MusicPlayerHandler;
import 'package:mornye/theme/app_theme.dart';
import 'package:mornye/theme/mornye_theme.dart';
import 'package:mornye/utils/desktop_platform.dart';
import 'package:mornye/widgets/app_action_button.dart';
import 'package:mornye/widgets/app_icon_button.dart';
import 'package:mornye/widgets/app_loading_indicator.dart';
import 'package:mornye/widgets/control_surface.dart';
import 'package:mornye/widgets/desktop/desktop_info_section.dart';
import 'package:mornye/widgets/desktop/desktop_push_button.dart';
import 'package:mornye/widgets/desktop/network_desktop_list.dart';
import 'package:mornye/widgets/error_card.dart';
import 'package:mornye/widgets/settings_form_choice.dart';
import 'package:mornye/widgets/settings_group.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'support/fixed_settings.dart';
import 'support/library_playback_recorder.dart';
import 'support/tooltip_finder.dart';

/// Scrolls [finder] into view. The page header shrinks while scrolling, so
/// the first pass stops short; a second one, with the header collapsed,
/// lands on the widget.
Future<void> _reveal(WidgetTester tester, Finder finder) async {
  for (var pass = 0; pass < 2; pass++) {
    await tester.ensureVisible(finder);
    await tester.pumpAndSettle();
  }
}

void main() {
  group('Mornye on a computer', () {
    setUp(() => debugDesktopPlatformOverride = true);
    tearDown(() => debugDesktopPlatformOverride = null);

    Future<void> pumpFolder(WidgetTester tester, ThemeData theme) async {
      tester.view.physicalSize = const Size(1200, 800);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      await tester.pumpWidget(
        ProviderScope(
          child: MaterialApp(
            theme: theme,
            localizationsDelegates: AppLocalizations.localizationsDelegates,
            supportedLocales: AppLocalizations.supportedLocales,
            home: NetworkStorageScreen(service: _NetworkFixture()),
          ),
        ),
      );
      await tester.pumpAndSettle();
    }

    testWidgets('a folder lists compact rows on the window background', (
      tester,
    ) async {
      final service = _NetworkFixture();
      await service.save(
        const NetworkConnection(
          id: 'nas',
          name: 'My NAS',
          protocol: NetworkProtocol.webdav,
          address: 'https://nas.test/music/',
        ),
      );
      tester.view.physicalSize = const Size(1200, 800);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      await tester.pumpWidget(
        ProviderScope(
          child: MaterialApp(
            theme: MornyeTheme.build(Brightness.dark),
            localizationsDelegates: AppLocalizations.localizationsDelegates,
            supportedLocales: AppLocalizations.supportedLocales,
            home: NetworkStorageScreen(service: service),
          ),
        ),
      );
      await tester.pumpAndSettle();
      // The connections are rows, not a group card.
      expect(find.byType(SettingsGroup), findsNothing);
      final connection = find.ancestor(
        of: find.text('My NAS'),
        matching: find.byType(NetworkDesktopRow),
      );
      expect(tester.getSize(connection).height, NetworkDesktopRow.height);
      expect(find.text('WebDAV'), findsOneWidget);
      expect(find.text('nas.test'), findsOneWidget);
      expect(findByTooltip('Edit connection'), findsOneWidget);
      // The toolbar names the page, so the content does not repeat it.
      expect(find.text('Network storage'), findsOneWidget);
      expect(
        find.descendant(
          of: find.byType(NetworkDesktopHeader),
          matching: find.text('Network storage'),
        ),
        findsNothing,
      );

      await tester.tap(find.text('My NAS'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Album'));
      await tester.pumpAndSettle();
      final song = find.ancestor(
        of: find.text('Song.flac'),
        matching: find.byType(NetworkDesktopRow),
      );
      expect(tester.getSize(song).height, NetworkDesktopRow.height);
      // No filled card behind the rows.
      expect(
        find.ancestor(of: song, matching: find.byType(Material)).evaluate().any(
          (element) {
            final material = element.widget as Material;
            return material.color != null &&
                material.color != Colors.transparent &&
                material.type != MaterialType.canvas;
          },
        ),
        isFalse,
      );
      // The capsules keep both folder actions.
      expect(
        find.widgetWithText(NetworkDesktopCapsule, 'Add folder to Library'),
        findsOneWidget,
      );
      expect(
        find.widgetWithText(NetworkDesktopCapsule, 'Download to this folder'),
        findsOneWidget,
      );
      // Play shows while the pointer is on the row.
      final play = find.descendant(
        of: song,
        matching: find.byType(NetworkDesktopGlyphButton),
      );
      bool shown() => tester
          .widget<Visibility>(
            find.ancestor(of: play, matching: find.byType(Visibility)),
          )
          .visible;
      expect(shown(), isFalse);
      final mouse = await tester.createGesture(kind: PointerDeviceKind.mouse);
      await mouse.addPointer(location: Offset.zero);
      await tester.pump();
      await mouse.moveTo(tester.getCenter(song));
      await tester.pump();
      expect(shown(), isTrue);
      await mouse.removePointer();
      expect(tester.takeException(), isNull);
    });

    testWidgets('a failed folder is a gray line with Retry', (tester) async {
      tester.view.physicalSize = const Size(1200, 800);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      final service = _NetworkFixture()..fail = true;
      await tester.pumpWidget(
        ProviderScope(
          child: MaterialApp(
            theme: MornyeTheme.build(Brightness.light),
            localizationsDelegates: AppLocalizations.localizationsDelegates,
            supportedLocales: AppLocalizations.supportedLocales,
            home: NetworkStorageScreen(
              service: service,
              connection: const NetworkConnection(
                id: 'nas',
                name: 'NAS',
                protocol: NetworkProtocol.webdav,
                address: 'https://nas.test/music/',
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.byType(NetworkDesktopNote), findsOneWidget);
      service.fail = false;
      await tester.tap(find.widgetWithText(NetworkDesktopCapsule, 'Retry'));
      await tester.pumpAndSettle();
      expect(find.text('Album'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });

    testWidgets('the connection form is a labeled form with push buttons', (
      tester,
    ) async {
      await pumpFolder(tester, MornyeTheme.build(Brightness.dark));
      await tester.tap(
        find.widgetWithText(NetworkDesktopCapsule, 'Add connection'),
      );
      await tester.pumpAndSettle();
      // Plain groups on the window: no cards, chips or full-width button.
      expect(find.byType(SettingsGroup), findsNothing);
      expect(find.byType(AppActionButton), findsNothing);
      expect(find.byType(DesktopInfoSection), findsNWidgets(2));
      final name = find.byKey(const ValueKey('Name'));
      expect(tester.getSize(name).height, lessThan(30));
      final label = find.text('Name');
      expect(tester.widget<Text>(label).style?.fontSize, 12);
      expect(tester.widget<Text>(label).textAlign, TextAlign.end);
      expect(
        tester.getTopRight(label).dx,
        lessThan(tester.getTopLeft(name).dx),
      );
      final save = find.widgetWithText(DesktopPushButton, 'Connect and save');
      final cancel = find.widgetWithText(DesktopPushButton, 'Cancel');
      expect(tester.widget<DesktopPushButton>(save).accent, isTrue);
      expect(tester.getCenter(cancel).dx, lessThan(tester.getCenter(save).dx));
      expect(find.text('Encrypt connection (SMB3)'), findsOneWidget);

      // The protocol pop-up switches the fields as the chips did.
      await tester.tap(find.byType(SettingsFormPopUp));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Subsonic').last);
      await tester.pumpAndSettle();
      expect(find.text('Encrypt connection (SMB3)'), findsNothing);
      // Protocol, sign-in, and the Wi-Fi and mobile data stream qualities.
      expect(find.byType(SettingsFormPopUp), findsNWidgets(4));
      expect(find.text('On mobile data'), findsOneWidget);

      // Required fields still validate, and Cancel leaves without edits.
      await tester.tap(save);
      await tester.pumpAndSettle();
      expect(find.text('Enter a value.'), findsWidgets);
      await tester.enterText(name, 'NAS');
      await tester.pumpAndSettle();
      await tester.tap(cancel);
      await tester.pumpAndSettle();
      expect(find.textContaining('Discard'), findsWidgets);
    });

    testWidgets('Material on a computer keeps its group', (tester) async {
      await pumpFolder(tester, ThemeData(useMaterial3: true));
      expect(find.byType(NetworkDesktopHeader), findsNothing);
      expect(find.byType(NetworkDesktopRow), findsNothing);
      expect(find.byType(AppActionButton), findsOneWidget);
    });
  });

  testWidgets('a Mornye phone keeps the settings rows', (tester) async {
    final service = _NetworkFixture();
    await service.save(
      const NetworkConnection(
        id: 'nas',
        name: 'My NAS',
        protocol: NetworkProtocol.webdav,
        address: 'https://nas.test/music/',
      ),
    );
    await tester.pumpWidget(
      ProviderScope(
        child: MaterialApp(
          theme: MornyeTheme.build(Brightness.dark),
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          home: NetworkStorageScreen(service: service),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.byType(NetworkDesktopRow), findsNothing);
    expect(find.byType(NetworkDesktopHeader), findsNothing);
    expect(find.byType(SettingsGroup), findsWidgets);
  });

  testWidgets('a Material phone lists the folder actions as rows', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(393, 851);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          localLibraryProvider.overrideWith(
            () => _Library(LocalLibraryState(isScanning: true)),
          ),
        ],
        child: MaterialApp(
          theme: ThemeData(useMaterial3: true),
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          home: NetworkStorageScreen(
            service: _CoverFolder(),
            path: 'Album',
            connection: const NetworkConnection(
              id: 'nas',
              name: 'NAS',
              protocol: NetworkProtocol.webdav,
              address: 'https://nas.test/music/',
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    // Both actions are rows of one group, their notes kept as subtitles.
    expect(find.byType(AppActionButton), findsNothing);
    final add = tester.widget<SettingsItem>(
      find.widgetWithText(SettingsItem, 'Add folder to Library'),
    );
    expect(add.subtitle, contains('Scan this folder'));
    final download = find.widgetWithText(
      SettingsItem,
      'Download to this folder',
    );
    expect(
      tester.widget<SettingsItem>(download).subtitle,
      contains('Keep the app open'),
    );
    expect(
      find.ancestor(
        of: find.text('Add folder to Library'),
        matching: find.ancestor(
          of: download,
          matching: find.byType(SettingsGroup),
        ),
      ),
      findsOneWidget,
    );
    // The folder's songs are a connected run of boxed rows.
    expect(find.byType(ConnectedGroupRow), findsWidgets);

    await tester.tap(find.text('Add folder to Library'));
    await tester.pump();
    expect(
      find.textContaining('Try again when the scan finishes'),
      findsOneWidget,
    );
    await tester.pumpAndSettle(const Duration(seconds: 5));
    expect(tester.takeException(), isNull);
  });

  testWidgets('a Material phone says why a folder failed, then retries', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(393, 851);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final service = _NetworkFixture()
      ..error = const HttpException('server returned 401');
    await tester.pumpWidget(
      ProviderScope(
        child: MaterialApp(
          theme: ThemeData(useMaterial3: true),
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          home: NetworkStorageScreen(
            service: service,
            connection: const NetworkConnection(
              id: 'nas',
              name: 'NAS',
              protocol: NetworkProtocol.webdav,
              address: 'https://nas.test/music/',
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    // What failed, why, and one way out, where the rows would be.
    expect(find.byType(EmptyState), findsOneWidget);
    expect(find.text('This folder could not be opened'), findsOneWidget);
    expect(
      find.textContaining('The server rejected the sign-in'),
      findsOneWidget,
    );
    service.error = null;
    await tester.tap(find.text('Retry'));
    await tester.pumpAndSettle();
    expect(find.text('This folder could not be opened'), findsNothing);
    expect(find.text('Album'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  for (final (label, size, computer) in [
    ('tablet', const Size(1000, 900), false),
    ('computer', const Size(1200, 900), true),
  ]) {
    testWidgets('a wide Material $label splits the connections in two and '
        'keeps the folder actions as rows at a reading width', (tester) async {
      debugDesktopPlatformOverride = computer ? true : null;
      tester.view.physicalSize = size;
      tester.view.devicePixelRatio = 1;
      addTearDown(() {
        debugDesktopPlatformOverride = null;
        tester.view.reset();
      });
      final service = _NetworkFixture();
      for (final name in ['One', 'Two', 'Three', 'Four']) {
        await service.save(
          NetworkConnection(
            id: name.toLowerCase(),
            name: name,
            protocol: NetworkProtocol.webdav,
            address: 'https://${name.toLowerCase()}.test/music/',
          ),
        );
      }
      await tester.pumpWidget(
        ProviderScope(
          child: MaterialApp(
            theme: ThemeData(useMaterial3: true),
            localizationsDelegates: AppLocalizations.localizationsDelegates,
            supportedLocales: AppLocalizations.supportedLocales,
            home: NetworkStorageScreen(service: service),
          ),
        ),
      );
      await tester.pumpAndSettle();
      // The intro keeps the first column; the connections read down two.
      final half = size.width / 2;
      final add = find.widgetWithText(AppActionButton, 'Add connection');
      expect(tester.getRect(add).right, lessThan(half));
      final one = tester.getTopLeft(find.text('One'));
      final two = tester.getTopLeft(find.text('Two'));
      final three = tester.getTopLeft(find.text('Three'));
      expect(two.dx, one.dx);
      expect(two.dy, greaterThan(one.dy));
      expect(three.dy, one.dy);
      expect(three.dx, greaterThan(half));

      await tester.tap(find.text('One'));
      await tester.pumpAndSettle();
      // The folder takes the phone's rows; their notes stay at a reading
      // width while the folder's rows run across the pane.
      expect(find.byType(AppActionButton), findsNothing);
      final actions = find.ancestor(
        of: find.text('Add folder to Library'),
        matching: find.byType(SettingsGroup),
      );
      expect(tester.getRect(actions).right, lessThan(half + 16));
      final folder = find.ancestor(
        of: find.text('Album'),
        matching: find.byType(ConnectedGroupRow),
      );
      expect(tester.getSize(folder).width, greaterThan(half + 16));
      expect(tester.takeException(), isNull);
    });
  }

  group('a 1440 dp Material computer pads the page by the wide inset once', () {
    Future<void> pump(WidgetTester tester) async {
      debugDesktopPlatformOverride = true;
      tester.view.physicalSize = const Size(1440, 900);
      tester.view.devicePixelRatio = 1;
      addTearDown(() {
        debugDesktopPlatformOverride = null;
        tester.view.reset();
      });
      final service = _NetworkFixture();
      for (final (id, name) in [('nas', 'NAS'), ('home', 'Home')]) {
        await service.save(
          NetworkConnection(
            id: id,
            name: name,
            protocol: NetworkProtocol.webdav,
            address: 'https://$id.test/music/',
          ),
        );
      }
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            linkSourceNamesProvider.overrideWithValue(const {'nas': 'NAS'}),
          ],
          child: MaterialApp(
            theme: ThemeData(useMaterial3: true),
            localizationsDelegates: AppLocalizations.localizationsDelegates,
            supportedLocales: AppLocalizations.supportedLocales,
            home: NetworkStorageScreen(service: service),
          ),
        ),
      );
      await tester.pumpAndSettle();
    }

    Rect surface(WidgetTester tester, Finder of) => tester.getRect(
      find.ancestor(of: of, matching: find.byType(Material)).first,
    );
    double label(WidgetTester tester, String title) =>
        tester.getTopLeft(find.text(title)).dx;

    // 80 dp of wide inset on each side, then the cards' own 16.
    testWidgets('the connections start with the intro card', (tester) async {
      await pump(tester);
      final intro = surface(
        tester,
        find.widgetWithText(AppActionButton, 'Add connection'),
      );
      final row = surface(tester, find.text('Home'));
      expect((intro.left, row.left, row.right), (96, 96, 1344));
      expect(label(tester, 'Saved connections'), row.left + 16);
    });

    testWidgets('the form groups span the protocol chips', (tester) async {
      await pump(tester);
      await tester.tap(find.widgetWithText(AppActionButton, 'Add connection'));
      await tester.pumpAndSettle();
      final chips = tester.getRect(find.byType(SettingsChoiceGrid).first);
      final server = surface(tester, find.byKey(const ValueKey('Name')));
      expect((chips.left, chips.right), (96, 1344));
      expect((server.left, server.right), (chips.left, chips.right));
      expect(label(tester, 'Server'), chips.left + 16);
    });

    testWidgets('the quality headings start at the chips', (tester) async {
      await pump(tester);
      await tester.tap(findByTooltip('Streaming quality'));
      await tester.pumpAndSettle();
      final chips = tester.getRect(find.byType(SettingsChoiceGrid).first);
      expect((chips.left, chips.right), (96, 1344));
      expect(label(tester, 'On Wi-Fi'), chips.left + 16);
    });
  });

  testWidgets('a Mornye Link computer has its streaming quality edited', (
    tester,
  ) async {
    final service = _NetworkFixture();
    await service.save(
      const NetworkConnection(
        id: 'nas',
        name: 'NAS',
        protocol: NetworkProtocol.subsonic,
        address: 'https://nas.test:8443',
        streamWifiKbps: 320,
      ),
    );
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          linkSourceNamesProvider.overrideWithValue(const {'nas': 'NAS'}),
        ],
        child: MaterialApp(
          theme: MornyeTheme.build(Brightness.dark),
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          home: NetworkStorageScreen(service: service),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('Mornye Link · nas.test'), findsOneWidget);

    // The pencil opens the quality alone: Link manages the address.
    await tester.tap(find.byIcon(CupertinoIcons.pencil));
    await tester.pumpAndSettle();
    expect(find.text('Streaming quality'), findsOneWidget);
    expect(find.text('On mobile data'), findsOneWidget);
    expect(find.byType(TextFormField), findsNothing);

    // Each choice is saved at once; the other one is kept.
    await _reveal(tester, find.text('128 kbps').last);
    await tester.tap(find.text('128 kbps').last);
    await tester.pumpAndSettle();
    final saved = await service.connection('nas');
    expect(saved.streamMobileKbps, 128);
    expect(saved.streamWifiKbps, 320);
    expect(saved.address, 'https://nas.test:8443');

    // A choice that could not be saved says so.
    service.saveError = StateError('Storage unavailable');
    await tester.tap(find.text('96 kbps').last);
    await tester.pumpAndSettle();
    expect(find.textContaining('could not save'), findsOneWidget);
    expect((await service.connection('nas')).streamMobileKbps, 128);
    await tester.pumpAndSettle(const Duration(seconds: 5));
  });

  Future<void> openAlbum(
    WidgetTester tester,
    NetworkStorageService service,
    List<Override> overrides,
  ) async {
    await tester.pumpWidget(
      ProviderScope(
        overrides: overrides,
        child: MaterialApp(
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          home: NetworkStorageScreen(
            service: service,
            path: 'Album',
            connection: const NetworkConnection(
              id: 'nas',
              name: 'NAS',
              protocol: NetworkProtocol.webdav,
              address: 'https://nas.test/music/',
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
  }

  testWidgets('network browser honors external player mode', (tester) async {
    final opened = <String>[];
    final played = <PlayableMedia>[];
    final other = _CountedEntry(1);
    await openAlbum(tester, _CoverFolder([other]), [
      settingsProvider.overrideWith(
        () => FixedSettingsNotifier(const AppSettings(playerMode: 'external')),
      ),
      musicPlayerControllerProvider.overrideWithValue(
        _PlayedController(played),
      ),
      playbackProvider.overrideWith(
        () => PlaybackController(
          openExternal: (source) async => opened.add(source),
        ),
      ),
    ]);
    final reads = other.paths;
    await tester.tap(find.text('Song.flac'));
    expect(other.paths, reads);
    await tester.pumpAndSettle();
    expect(opened, ['network://nas/Album/Song.flac']);
    expect(played, isEmpty);
    expect(tester.takeException(), isNull);
  });

  testWidgets('playing a folder passes its cover image as a reference', (
    tester,
  ) async {
    final tagged = SubsonicSong({
      'id': 'song',
      'title': 'Tagged',
      'album': 'Original',
      'artist': 'Artist',
      'coverArt': 'own',
      'duration': 123,
      'bitDepth': 24,
      'samplingRate': 96000,
      'bitRate': 1000,
      'suffix': 'flac',
      'explicitStatus': 'explicit',
    });
    final service = _CoverFolder([tagged.entry]);
    final played = <PlayableMedia>[];
    await openAlbum(tester, service, [
      musicPlayerControllerProvider.overrideWithValue(
        _PlayedController(played),
      ),
    ]);
    await tester.tap(find.text('Song.flac'));
    await tester.pumpAndSettle();
    // The cover store keeps the cover by its reference; a loopback URL
    // would name it for this run only.
    expect(service.resolved, isEmpty);
    expect(played, hasLength(2));
    expect(played.first.artUri, isNull);
    expect((played.first.title, played.first.album), ('Song', 'Album'));
    expect(
      played.first.networkArtworkSource,
      NetworkStorageService.source('nas', 'Album/cover.jpg'),
    );
    final song = played.last;
    expect(
      song.networkArtworkSource,
      NetworkStorageService.source('nas', tagged.coverPath!),
    );
    expect(
      (song.title, song.artist, song.album),
      ('Tagged', 'Artist', 'Original'),
    );
    expect((song.bitDepth, song.sampleRate, song.bitrate), (24, 96000, 1000));
    expect(song.duration, const Duration(seconds: 123));
    expect(song.explicit, isTrue);
    expect(tester.takeException(), isNull);
  });

  testWidgets('a large network folder classifies once and defers the queue', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(750, 1420);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final entries = List.generate(1200, _CountedEntry.new);
    final player = LibraryPlaybackRecorder();
    await openAlbum(tester, _CoverFolder(entries), [
      settingsProvider.overrideWith(FixedSettingsNotifier.new),
      playbackProvider.overrideWith(() => player),
    ]);
    final last = entries.last;
    expect(last.paths, 0);
    await tester.tap(find.text('1.flac'));
    expect(last.paths, 0);
    await tester.pumpAndSettle();
    expect(player.deferredStarts, ['network://nas/Album/1.flac']);
    expect(player.starts.single, 2);
    expect(player.queues.single, hasLength(1201));
    expect(player.queues.single.last, 'network://nas/Album/1199.flac');
    expect(last.paths, 1);
    expect(entries.every((entry) => entry.checks == 1), isTrue);
  });

  for (final mornye in [false, true]) {
    testWidgets('a refresh and a song keep the rows (Mornye: $mornye)', (
      tester,
    ) async {
      final service = _DelayedListings();
      final starting = Completer<MusicPlayerHandler?>();
      final played = <PlayableMedia>[];
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            settingsProvider.overrideWith(FixedSettingsNotifier.new),
            musicPlayerControllerProvider.overrideWithValue(
              _PlayedController(played, starting.future),
            ),
          ],
          child: MaterialApp(
            theme: mornye
                ? MornyeTheme.build(Brightness.dark)
                : AppTheme.dark(),
            localizationsDelegates: AppLocalizations.localizationsDelegates,
            supportedLocales: AppLocalizations.supportedLocales,
            home: NetworkStorageScreen(
              service: service,
              connection: const NetworkConnection(
                id: 'nas',
                name: 'NAS',
                protocol: NetworkProtocol.http,
                address: 'https://nas.example.com/music/',
              ),
            ),
          ),
        ),
      );
      const folder = NetworkEntry('Album/', 'Album', directory: true);
      const song = NetworkEntry('Song.flac', 'Song.flac');
      service.requests.single.complete([folder, song]);
      await tester.pumpAndSettle();
      double top() => tester.getTopLeft(find.text('Song.flac')).dy;
      final row = top();

      Future<void> stands() async {
        for (var i = 0; i < 4; i++) {
          await tester.pump(const Duration(milliseconds: 60));
          expect(top(), closeTo(row, 2));
          expect(find.byType(AppLoadingIndicator), findsWidgets);
        }
      }

      await tester.tap(findByTooltip('Refresh'));
      await stands();
      service.requests.last.complete([folder, song]);
      await tester.pumpAndSettle();
      expect(top(), row);

      await tester.tap(find.text('Song.flac'));
      await stands();
      // A folder does not open while the song is about to play.
      await tester.tap(find.text('Album'));
      await stands();
      expect(service.requests, hasLength(2));
      starting.complete(_ReadyHandler());
      await tester.pumpAndSettle();
      expect(top(), row);
    });
  }

  testWidgets('the saved connections are there on the first frame', (
    tester,
  ) async {
    const connection = NetworkConnection(
      id: 'nas',
      name: 'NAS',
      protocol: NetworkProtocol.webdav,
      address: 'https://nas.example.com/music/',
    );
    final service = _NetworkFixture();
    await service.save(connection);
    await tester.pumpWidget(
      ProviderScope(
        child: MaterialApp(
          theme: AppTheme.dark(),
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          home: NetworkStorageScreen(service: service),
        ),
      ),
    );
    expect(find.text(connection.name), findsOneWidget);
    expect(find.byType(AppLoadingIndicator), findsNothing);
  });

  for (final (name, theme) in [
    ('light', AppTheme.light()),
    ('dark', AppTheme.dark()),
    (
      'black',
      AppTheme.dark(
        dynamicScheme: AppTheme.dark().colorScheme.copyWith(
          surface: Colors.black,
          surfaceContainerLow: const Color(0xFF111111),
          surfaceContainerHigh: const Color(0xFF1F1F1F),
          surfaceContainerHighest: const Color(0xFF2A2A2A),
        ),
        isAmoled: true,
      ),
    ),
  ]) {
    for (final width in [412.0, 1000.0]) {
      testWidgets('the form fields show on their group, $name $width', (
        tester,
      ) async {
        tester.view.physicalSize = Size(width, 1400);
        tester.view.devicePixelRatio = 1;
        addTearDown(tester.view.reset);
        await tester.pumpWidget(
          ProviderScope(
            child: MaterialApp(
              theme: theme,
              localizationsDelegates: AppLocalizations.localizationsDelegates,
              supportedLocales: AppLocalizations.supportedLocales,
              home: NetworkStorageScreen(service: _NetworkFixture()),
            ),
          ),
        );
        await tester.pumpAndSettle();
        await tester.tap(find.text('Add connection'));
        await tester.pumpAndSettle();
        final field = find.byKey(const ValueKey('Name'));
        final fill = tester
            .widget<InputDecorator>(
              find.descendant(of: field, matching: find.byType(InputDecorator)),
            )
            .decoration
            .fillColor!;
        final group = ControlSurface.maybeOf(tester.element(field))!.color;
        final a = fill.computeLuminance(), b = group.computeLuminance();
        expect((max(a, b) + .05) / (min(a, b) + .05), greaterThan(1.06));
      });
    }
  }

  testWidgets('another protocol moves the form to its new length', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(412, 2600);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      ProviderScope(
        child: MaterialApp(
          theme: AppTheme.dark(),
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          home: NetworkStorageScreen(service: _NetworkFixture()),
        ),
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text('Add connection'));
    await tester.pumpAndSettle();
    double end() => tester.getTopLeft(find.text('Connect and save')).dy;
    for (final protocol in ['Subsonic', 'WebDAV']) {
      final from = end();
      await tester.tap(find.text(protocol));
      var last = from;
      var step = 0.0;
      for (var i = 0; i < 60; i++) {
        await tester.pump(const Duration(milliseconds: 16));
        step = max(step, (end() - last).abs());
        last = end();
      }
      await tester.pumpAndSettle();
      expect((end() - from).abs(), greaterThan(100));
      expect(step, lessThan((end() - from).abs() * .5));
    }
    // What was folded away is not offered.
    expect(find.text('On mobile data').hitTestable(), findsNothing);
    expect(tester.takeException(), isNull);
  });

  for (final olderFails in [false, true]) {
    testWidgets('latest folder refresh wins (older fails: $olderFails)', (
      tester,
    ) async {
      final service = _DelayedListings();
      await tester.pumpWidget(
        ProviderScope(
          child: MaterialApp(
            localizationsDelegates: AppLocalizations.localizationsDelegates,
            supportedLocales: AppLocalizations.supportedLocales,
            home: NetworkStorageScreen(
              service: service,
              connection: const NetworkConnection(
                id: 'nas',
                name: 'NAS',
                protocol: NetworkProtocol.webdav,
                address: 'https://nas.test/music/',
              ),
            ),
          ),
        ),
      );
      service.requests.single.complete([
        const NetworkEntry('Initial.flac', 'Initial.flac'),
      ]);
      await tester.pumpAndSettle();
      final refresh = findByTooltip('Refresh');
      // Two taps before the disabled state is painted can overlap requests.
      await tester.tap(refresh);
      await tester.tap(refresh);
      expect(service.requests, hasLength(3));
      service.requests.last.complete([
        const NetworkEntry('Latest.flac', 'Latest.flac'),
      ]);
      await tester.pumpAndSettle();
      if (olderFails) {
        service.requests[1].completeError(const SocketException('offline'));
      } else {
        service.requests[1].complete([
          const NetworkEntry('Stale.flac', 'Stale.flac'),
        ]);
      }
      await tester.pumpAndSettle();
      expect(find.text('Latest.flac'), findsOneWidget);
      expect(find.text('Stale.flac'), findsNothing);
      expect(
        find.textContaining('The server could not be reached.'),
        findsNothing,
      );
      expect(tester.takeException(), isNull);
    });
  }

  testWidgets('failed sign-in stays on the form with a specific error', (
    tester,
  ) async {
    final service = _NetworkFixture()
      ..error = const SocketException('private-host');
    await tester.pumpWidget(
      ProviderScope(
        child: MaterialApp(
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          home: NetworkStorageScreen(service: service),
        ),
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(findByTooltip('Add connection'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byKey(const ValueKey('Name')), 'NAS');
    await tester.enterText(
      find.byKey(const ValueKey('Server or audio URL')),
      'smb://server/share',
    );
    final save = find.widgetWithText(AppActionButton, 'Connect and save');
    await _reveal(tester, save);
    await tester.pumpAndSettle();
    await tester.tap(save);
    await tester.pumpAndSettle();
    expect(
      find.textContaining('The server could not be reached.'),
      findsOneWidget,
    );
    expect(find.textContaining('private-host'), findsNothing);
    expect(await service.connections(), isEmpty);
  });
  for (final mornye in [false, true]) {
    for (final failure in ['listing', 'save']) {
      testWidgets(
        'HTTP reports $failure failure separately (Mornye: $mornye)',
        (tester) async {
          final service = _NetworkFixture();
          if (failure == 'listing') {
            service.error = const NetworkListingException();
          } else {
            service.saveError = PlatformException(code: 'keystore_unavailable');
          }
          await tester.pumpWidget(
            ProviderScope(
              child: MaterialApp(
                theme: mornye
                    ? MornyeTheme.build(Brightness.dark)
                    : ThemeData(useMaterial3: true),
                localizationsDelegates: AppLocalizations.localizationsDelegates,
                supportedLocales: AppLocalizations.supportedLocales,
                home: NetworkStorageScreen(service: service),
              ),
            ),
          );
          await tester.pumpAndSettle();
          await tester.tap(findByTooltip('Add connection'));
          await tester.pumpAndSettle();
          await tester.tap(find.text('HTTP(S)').hitTestable());
          await tester.pumpAndSettle();
          await tester.enterText(find.byKey(const ValueKey('Name')), 'NAS');
          await tester.enterText(
            find.byKey(const ValueKey('Server or audio URL')),
            'http://nas.test:8080/music/',
          );
          final save = find.widgetWithText(AppActionButton, 'Connect and save');
          await _reveal(tester, save);
          await tester.pumpAndSettle();
          await tester.tap(save);
          await tester.pumpAndSettle();
          expect(
            find.textContaining(
              failure == 'listing'
                  ? 'folder listing could not be read'
                  : 'device could not save the connection',
            ),
            findsOneWidget,
          );
          expect(
            find.textContaining('Could not access the network source.'),
            findsNothing,
          );
          expect(await service.connections(), isEmpty);
          expect(tester.takeException(), isNull);
          await tester.pumpWidget(const SizedBox.shrink());
        },
      );
    }
    for (final protocol in [NetworkProtocol.smb, NetworkProtocol.webdav]) {
      testWidgets('sign-in error names a domain only for SMB '
          '(${protocol.name}, Mornye: $mornye)', (tester) async {
        final service = _NetworkFixture()..error = 'server returned 401';
        await tester.pumpWidget(
          ProviderScope(
            child: MaterialApp(
              theme: mornye
                  ? MornyeTheme.build(Brightness.dark)
                  : ThemeData(useMaterial3: true),
              localizationsDelegates: AppLocalizations.localizationsDelegates,
              supportedLocales: AppLocalizations.supportedLocales,
              home: NetworkStorageScreen(
                service: service,
                connection: NetworkConnection(
                  id: 'nas',
                  name: 'NAS',
                  protocol: protocol,
                  address: protocol == NetworkProtocol.smb
                      ? 'smb://nas.test/music/'
                      : 'https://nas.test/music/',
                ),
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();
        expect(
          find.textContaining('The server rejected the sign-in'),
          findsOneWidget,
        );
        expect(
          find.textContaining('domain'),
          protocol == NetworkProtocol.smb ? findsOneWidget : findsNothing,
        );
        expect(tester.takeException(), isNull);
      });
    }
    testWidgets(
      'a folder already in Library reads as added (Mornye: $mornye)',
      (tester) async {
        await tester.pumpWidget(
          ProviderScope(
            overrides: [
              localLibraryProvider.overrideWith(
                () => _Library(
                  LocalLibraryState(
                    sources: [
                      LocalLibrarySource(
                        id: 'source',
                        path: NetworkStorageService.source('nas', 'Album'),
                        displayName: 'NAS / Album',
                      ),
                    ],
                  ),
                ),
              ),
            ],
            child: MaterialApp(
              theme: mornye
                  ? MornyeTheme.build(Brightness.dark)
                  : ThemeData(useMaterial3: true),
              localizationsDelegates: AppLocalizations.localizationsDelegates,
              supportedLocales: AppLocalizations.supportedLocales,
              home: NetworkStorageScreen(
                service: _CoverFolder(),
                path: 'Album',
                connection: const NetworkConnection(
                  id: 'nas',
                  name: 'NAS',
                  protocol: NetworkProtocol.webdav,
                  address: 'https://nas.test/music/',
                ),
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();
        // A button on Mornye, a row of the actions' group on Material.
        if (mornye) {
          final added = find.widgetWithText(
            AppActionButton,
            'Folder added to Library',
          );
          expect(added, findsOneWidget);
          expect(tester.widget<AppActionButton>(added).onPressed, isNull);
        } else {
          final added = find.widgetWithText(
            SettingsItem,
            'Folder added to Library',
          );
          expect(added, findsOneWidget);
          expect(tester.widget<SettingsItem>(added).onTap, isNull);
        }
        expect(find.text('Add folder to Library'), findsNothing);
        expect(tester.takeException(), isNull);
      },
    );
    testWidgets('adding during a Library scan says to wait (Mornye: $mornye)', (
      tester,
    ) async {
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            localLibraryProvider.overrideWith(
              () => _Library(LocalLibraryState(isScanning: true)),
            ),
          ],
          child: MaterialApp(
            theme: mornye
                ? MornyeTheme.build(Brightness.dark)
                : ThemeData(useMaterial3: true),
            localizationsDelegates: AppLocalizations.localizationsDelegates,
            supportedLocales: AppLocalizations.supportedLocales,
            home: NetworkStorageScreen(
              service: _CoverFolder(),
              path: 'Album',
              connection: const NetworkConnection(
                id: 'nas',
                name: 'NAS',
                protocol: NetworkProtocol.webdav,
                address: 'https://nas.test/music/',
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.text('Add folder to Library'));
      await tester.pump();
      expect(
        find.textContaining('Try again when the scan finishes'),
        findsOneWidget,
      );
      expect(find.text('Add folder to Library'), findsOneWidget);
      await tester.pumpAndSettle(const Duration(seconds: 5));
      expect(tester.takeException(), isNull);
    });
    testWidgets('a folder without folders says so while picking an upload '
        'folder (Mornye: $mornye)', (tester) async {
      await tester.pumpWidget(
        ProviderScope(
          child: MaterialApp(
            theme: mornye
                ? MornyeTheme.build(Brightness.dark)
                : ThemeData(useMaterial3: true),
            localizationsDelegates: AppLocalizations.localizationsDelegates,
            supportedLocales: AppLocalizations.supportedLocales,
            home: NetworkStorageScreen(
              service: _CoverFolder(),
              path: 'Album',
              pickUploadFolder: true,
              connection: const NetworkConnection(
                id: 'nas',
                name: 'NAS',
                protocol: NetworkProtocol.webdav,
                address: 'https://nas.test/music/',
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.textContaining('No folders inside this one'), findsOneWidget);
      expect(find.textContaining('No supported music files'), findsNothing);
      expect(find.text('Upload to this folder'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });
    testWidgets(
      'back asks before losing a typed connection (Mornye: $mornye)',
      (tester) async {
        final service = _NetworkFixture();
        await tester.pumpWidget(
          ProviderScope(
            child: MaterialApp(
              theme: mornye
                  ? MornyeTheme.build(Brightness.dark)
                  : ThemeData(useMaterial3: true),
              localizationsDelegates: AppLocalizations.localizationsDelegates,
              supportedLocales: AppLocalizations.supportedLocales,
              home: NetworkStorageScreen(service: service),
            ),
          ),
        );
        await tester.pumpAndSettle();
        // An untouched form closes at once.
        await tester.tap(findByTooltip('Add connection'));
        await tester.pumpAndSettle();
        await tester.binding.handlePopRoute();
        await tester.pumpAndSettle();
        expect(find.text('Discard Changes?'), findsNothing);
        expect(find.byKey(const ValueKey('Name')), findsNothing);

        await tester.tap(findByTooltip('Add connection'));
        await tester.pumpAndSettle();
        await tester.enterText(
          find.descendant(
            of: find.byKey(const ValueKey('Name')),
            matching: find.byType(EditableText),
          ),
          'Home music',
        );
        await tester.pumpAndSettle();
        await tester.binding.handlePopRoute();
        await tester.pumpAndSettle();
        expect(find.text('Discard Changes?'), findsOneWidget);
        await tester.tap(find.text('Cancel'));
        await tester.pumpAndSettle();
        expect(find.text('Home music'), findsOneWidget);

        // The header arrow asks too.
        await tester.tap(findByTooltip('Back').last);
        await tester.pumpAndSettle();
        expect(find.text('Discard Changes?'), findsOneWidget);
        await tester.tap(find.text('Cancel'));
        await tester.pumpAndSettle();
        expect(find.text('Home music'), findsOneWidget);

        await tester.binding.handlePopRoute();
        await tester.pumpAndSettle();
        await tester.tap(find.text('Discard'));
        await tester.pumpAndSettle();
        expect(find.byKey(const ValueKey('Name')), findsNothing);
        expect(await service.connections(), isEmpty);
        expect(tester.takeException(), isNull);
      },
    );
    testWidgets('local permission denial can be retried (Mornye: $mornye)', (
      tester,
    ) async {
      final service = _NetworkFixture()
        ..error = const LocalNetworkPermissionException();
      await tester.pumpWidget(
        ProviderScope(
          child: MaterialApp(
            theme: mornye
                ? MornyeTheme.build(Brightness.dark)
                : ThemeData(useMaterial3: true),
            localizationsDelegates: AppLocalizations.localizationsDelegates,
            supportedLocales: AppLocalizations.supportedLocales,
            home: NetworkStorageScreen(
              service: service,
              connection: const NetworkConnection(
                id: 'nas',
                name: 'NAS',
                protocol: NetworkProtocol.smb,
                address: 'smb://nas.local/music/',
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.textContaining('Allow Nearby devices'), findsOneWidget);
      expect(
        find.textContaining('The server rejected the sign-in'),
        findsNothing,
      );
      service.error = null;
      await tester.tap(find.text('Retry'));
      await tester.pumpAndSettle();
      expect(find.textContaining('Allow Nearby devices'), findsNothing);
      expect(tester.takeException(), isNull);
    });

    testWidgets(
      'certificate trust requires a tap and stays on its server (Mornye: $mornye)',
      (tester) async {
        const certificate = NetworkCertificateException(
          origin: 'https://nas.test:6008',
          fingerprint: 'fixture-fingerprint',
        );
        final service = _NetworkFixture()..error = certificate;
        await tester.pumpWidget(
          ProviderScope(
            child: MaterialApp(
              theme: mornye
                  ? MornyeTheme.build(Brightness.dark)
                  : ThemeData(useMaterial3: true),
              localizationsDelegates: AppLocalizations.localizationsDelegates,
              supportedLocales: AppLocalizations.supportedLocales,
              home: NetworkStorageScreen(service: service),
            ),
          ),
        );
        await tester.pumpAndSettle();
        await tester.tap(findByTooltip('Add connection'));
        await tester.pumpAndSettle();
        // The connected button group also lays out an offstage copy of each
        // label to measure it; tap the visible one.
        await tester.tap(find.text('WebDAV').hitTestable());
        await tester.pumpAndSettle();
        await tester.enterText(find.byKey(const ValueKey('Name')), 'NAS');
        final address = find.byKey(const ValueKey('Server or audio URL'));
        await tester.enterText(address, 'https://nas.test:6008/music');
        await tester.pumpAndSettle();
        final save = find.widgetWithText(AppActionButton, 'Connect and save');
        await _reveal(tester, save);
        await tester.pumpAndSettle();
        await tester.tap(save);
        await tester.pumpAndSettle();
        expect(await service.connections(), isEmpty);
        expect(find.textContaining(certificate.fingerprint), findsOneWidget);
        final trust = find.widgetWithText(
          AppActionButton,
          'Trust certificate and retry',
        );
        // Editing the server after an error must not transfer the approval.
        await tester.ensureVisible(address);
        await tester.enterText(address, 'https://other.test:6008/music');
        await tester.pumpAndSettle();
        await tester.ensureVisible(trust);
        await tester.pumpAndSettle();
        await tester.tap(trust);
        await tester.pumpAndSettle();
        expect(service.lastAttempt!.trustedCertificateSha256, isNull);
        expect(await service.connections(), isEmpty);
        await tester.ensureVisible(address);
        await tester.enterText(address, 'https://nas.test:6008/music');
        await tester.pumpAndSettle();
        await tester.ensureVisible(trust);
        await tester.pumpAndSettle();
        await tester.tap(trust);
        await tester.pumpAndSettle();
        expect(
          (await service.connections()).single.trustedCertificateSha256,
          certificate.fingerprint,
        );
        expect(tester.takeException(), isNull);
      },
    );
    testWidgets(
      'saved networks open their own browser and retry (Mornye: $mornye)',
      (tester) async {
        final service = _NetworkFixture();
        await service.save(
          const NetworkConnection(
            id: 'nas',
            name: 'My NAS',
            protocol: NetworkProtocol.webdav,
            address: 'https://nas.test/music/',
          ),
        );
        await tester.pumpWidget(
          ProviderScope(
            child: MaterialApp(
              theme: mornye
                  ? MornyeTheme.build(Brightness.dark)
                  : ThemeData(useMaterial3: true),
              localizationsDelegates: AppLocalizations.localizationsDelegates,
              supportedLocales: AppLocalizations.supportedLocales,
              home: NetworkStorageScreen(service: service),
            ),
          ),
        );
        await tester.pumpAndSettle();
        expect(find.text('My NAS'), findsOneWidget);
        await tester.tap(find.text('My NAS'));
        await tester.pumpAndSettle();
        expect(find.text('Album'), findsOneWidget);
        await tester.tap(find.text('Album'));
        await tester.pumpAndSettle();
        expect(find.text('Song.flac'), findsOneWidget);
        expect(service.paths, ['', 'Album/']);
        service.fail = true;
        await tester.tap(findByTooltip('Refresh').last);
        await tester.pumpAndSettle();
        expect(
          find.textContaining('Could not access the network source.'),
          findsOneWidget,
        );
        service.fail = false;
        await tester.tap(find.widgetWithText(AppActionButton, 'Retry'));
        await tester.pumpAndSettle();
        expect(find.text('Song.flac'), findsOneWidget);
        expect(tester.takeException(), isNull);
      },
    );
    testWidgets('downloads follow a renamed or removed connection '
        '(Mornye: $mornye)', (tester) async {
      SharedPreferences.setMockInitialValues({});
      final service = _NetworkFixture();
      await service.save(
        const NetworkConnection(
          id: 'nas',
          name: 'My NAS',
          protocol: NetworkProtocol.webdav,
          address: 'https://nas.test/music/',
        ),
      );
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            settingsProvider.overrideWith(
              () => FixedSettingsNotifier(
                const AppSettings(
                  networkDownloadFolder: 'network://nas/Album',
                  networkDownloadLabel: 'My NAS / Album',
                ),
              ),
            ),
          ],
          child: MaterialApp(
            theme: mornye
                ? MornyeTheme.build(Brightness.dark)
                : ThemeData(useMaterial3: true),
            localizationsDelegates: AppLocalizations.localizationsDelegates,
            supportedLocales: AppLocalizations.supportedLocales,
            home: NetworkStorageScreen(service: service),
          ),
        ),
      );
      await tester.pumpAndSettle();
      final container = ProviderScope.containerOf(
        tester.element(find.byType(NetworkStorageScreen)),
      );
      await tester.tap(findByTooltip('Edit connection'));
      await tester.pumpAndSettle();
      await tester.enterText(
        find.byWidgetPredicate(
          (widget) =>
              widget is EditableText && widget.controller.text == 'My NAS',
        ),
        'Studio NAS',
      );
      final save = find.text('Connect and save');
      await _reveal(tester, save);
      await tester.tap(save);
      await tester.pumpAndSettle();
      var settings = container.read(settingsProvider);
      expect(settings.networkDownloadFolder, 'network://nas/Album');
      expect(settings.networkDownloadLabel, 'Studio NAS / Album');

      await tester.tap(findByTooltip('Edit connection'));
      await tester.pumpAndSettle();
      final remove = find.text('Remove connection');
      await _reveal(tester, remove);
      await tester.tap(remove);
      await tester.pumpAndSettle();
      await tester.tap(find.text('Remove'));
      await tester.pump();
      await tester.pump(const Duration(seconds: 1));
      settings = container.read(settingsProvider);
      expect(settings.networkDownloadFolder, isEmpty);
      expect(settings.networkDownloadLabel, isEmpty);
      expect(
        find.text('Downloads are saved on this device again.'),
        findsOneWidget,
      );
      await tester.pumpAndSettle();
    });

    testWidgets('removing a connection asks first (Mornye: $mornye)', (
      tester,
    ) async {
      final service = _NetworkFixture();
      await service.save(
        const NetworkConnection(
          id: 'nas',
          name: 'My NAS',
          protocol: NetworkProtocol.webdav,
          address: 'https://nas.test/music/',
        ),
      );
      await tester.pumpWidget(
        ProviderScope(
          child: MaterialApp(
            theme: mornye
                ? MornyeTheme.build(Brightness.dark)
                : ThemeData(useMaterial3: true),
            localizationsDelegates: AppLocalizations.localizationsDelegates,
            supportedLocales: AppLocalizations.supportedLocales,
            home: NetworkStorageScreen(service: service),
          ),
        ),
      );
      await tester.pumpAndSettle();
      await tester.tap(findByTooltip('Edit connection'));
      await tester.pumpAndSettle();
      final remove = find.text('Remove connection');
      await _reveal(tester, remove);
      await tester.tap(remove);
      await tester.pumpAndSettle();
      expect(find.textContaining('go offline in your Library'), findsOneWidget);
      await tester.tap(find.text('Cancel'));
      await tester.pumpAndSettle();
      expect(await service.connections(), hasLength(1));

      await tester.tap(remove);
      await tester.pumpAndSettle();
      await tester.tap(find.text('Remove'));
      await tester.pumpAndSettle();
      expect(await service.connections(), isEmpty);
      expect(tester.takeException(), isNull);
    });
    testWidgets('the upload stays reachable here (Mornye: $mornye)', (
      tester,
    ) async {
      final upload = _Uploading(
        const NetworkUploadStatus(
          LinkOfflineProgress(done: 1, total: 3, title: 'Second song'),
        ),
      );
      await tester.pumpWidget(
        ProviderScope(
          overrides: [networkUploadProvider.overrideWith(() => upload)],
          child: MaterialApp(
            theme: mornye
                ? MornyeTheme.build(Brightness.dark)
                : ThemeData(useMaterial3: true),
            localizationsDelegates: AppLocalizations.localizationsDelegates,
            supportedLocales: AppLocalizations.supportedLocales,
            home: NetworkStorageScreen(service: _NetworkFixture()),
          ),
        ),
      );
      // The Material progress bar waves without end; pump, never settle.
      Future<void> settle() async {
        for (var frame = 0; frame < 10; frame++) {
          await tester.pump(const Duration(milliseconds: 100));
        }
      }

      await settle();
      expect(find.text('Uploading to network storage'), findsOneWidget);
      await tester.tap(find.text('1 / 3 · Second song'));
      await settle();
      // The progress sheet again, with the button that ends the upload.
      final cancel = mornye ? 'Cancel' : 'Stop';
      expect(find.text(mornye ? '1 / 3' : '1 of 3'), findsOneWidget);
      expect(find.text(cancel), findsOneWidget);

      upload.finish(
        const NetworkUploadResult(
          saved: 2,
          skipped: 1,
          failed: 0,
          cancelled: false,
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text(cancel), findsNothing);
      expect(find.text('Last upload'), findsOneWidget);
      expect(
        find.text('Uploaded 2, already there 1, failed 0'),
        findsOneWidget,
      );
      await tester.tap(findByTooltip('Clear'));
      await tester.pumpAndSettle();
      expect(find.text('Last upload'), findsNothing);
      expect(tester.takeException(), isNull);
    });
    testWidgets('a paired computer shows as Mornye Link (Mornye: $mornye)', (
      tester,
    ) async {
      final service = _NetworkFixture();
      await service.save(
        const NetworkConnection(
          id: 'desk',
          name: 'Studio Mac',
          protocol: NetworkProtocol.subsonic,
          address: 'https://192.168.1.20:4533/',
        ),
      );
      await service.save(
        const NetworkConnection(
          id: 'nas',
          name: 'My NAS',
          protocol: NetworkProtocol.subsonic,
          address: 'https://nas.test/',
        ),
      );
      await service.save(
        const NetworkConnection(
          id: 'pocket',
          name: 'My phone',
          protocol: NetworkProtocol.subsonic,
          address: 'https://192.168.1.30:4533/',
        ),
      );
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            linkSourceNamesProvider.overrideWithValue(const {
              'desk': 'Studio Mac',
              'pocket': 'My phone',
            }),
            linkPhoneSourcesProvider.overrideWithValue(const {'pocket'}),
          ],
          child: MaterialApp(
            theme: mornye
                ? MornyeTheme.build(Brightness.dark)
                : ThemeData(useMaterial3: true),
            localizationsDelegates: AppLocalizations.localizationsDelegates,
            supportedLocales: AppLocalizations.supportedLocales,
            home: NetworkStorageScreen(service: service),
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('Mornye Link · 192.168.1.20'), findsOneWidget);
      expect(find.text('Subsonic · nas.test'), findsOneWidget);
      // The connections are rows of one group, not a card each.
      final group = find.ancestor(
        of: find.text('My NAS'),
        matching: find.byType(SettingsGroup),
      );
      expect(tester.widget<SettingsGroup>(group).children, hasLength(3));
      // A paired phone is drawn as a phone.
      IconData? icon(String id) => tester
          .widget<SettingsItem>(find.byKey(ValueKey('network-connection:$id')))
          .icon;
      expect(
        [icon('desk'), icon('pocket')],
        mornye
            ? [
                CupertinoIcons.desktopcomputer,
                CupertinoIcons.device_phone_portrait,
              ]
            : [Icons.computer, Icons.phone_android],
      );
      if (!mornye) {
        // The bar's buttons wear the back button's circle.
        for (final tooltip in ['Add connection', 'Refresh']) {
          final button = tester.widget<Material>(
            find
                .descendant(
                  of: find.ancestor(
                    of: findByTooltip(tooltip),
                    matching: find.byType(AppIconButton),
                  ),
                  matching: find.byType(Material),
                )
                .first,
          );
          expect(
            button.color,
            Theme.of(
              tester.element(find.text('My NAS')),
            ).colorScheme.surfaceContainerHighest,
          );
        }
      }
      // Link manages its devices, so only the NAS can be edited here.
      expect(findByTooltip('Edit connection'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });
    testWidgets(
      'connection form saves in the selected theme (Mornye: $mornye)',
      (tester) async {
        tester.view.physicalSize = const Size(390, 844);
        tester.view.devicePixelRatio = 1;
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.view.resetDevicePixelRatio);
        final service = _NetworkFixture();
        await tester.pumpWidget(
          ProviderScope(
            child: MaterialApp(
              theme: mornye
                  ? MornyeTheme.build(Brightness.light)
                  : ThemeData(useMaterial3: true),
              localizationsDelegates: AppLocalizations.localizationsDelegates,
              supportedLocales: AppLocalizations.supportedLocales,
              home: NetworkStorageScreen(service: service),
            ),
          ),
        );
        await tester.pumpAndSettle();
        await tester.tap(findByTooltip('Add connection'));
        await tester.pumpAndSettle();
        expect(
          find.byType(CupertinoTextFormFieldRow),
          mornye ? findsWidgets : findsNothing,
        );
        expect(
          find.byType(TextFormField),
          mornye ? findsNothing : findsWidgets,
        );
        await tester.enterText(
          find.descendant(
            of: find.byKey(const ValueKey('Name')),
            matching: find.byType(EditableText),
          ),
          'Home music',
        );
        await tester.enterText(
          find.descendant(
            of: find.byKey(const ValueKey('Server or audio URL')),
            matching: find.byType(EditableText),
          ),
          'smb://nas.test/Music/',
        );
        final save = find.widgetWithText(AppActionButton, 'Connect and save');
        await _reveal(tester, save);
        await tester.pumpAndSettle();
        await tester.tap(save);
        await tester.pumpAndSettle();
        expect((await service.connections()).single.name, 'Home music');
        expect(find.text('Home music'), findsOneWidget);
        expect(tester.takeException(), isNull);
      },
    );
  }
}

class _CountedEntry extends NetworkEntry {
  _CountedEntry(int index) : super('Album/$index.flac', '$index.flac');
  int checks = 0;
  int paths = 0;

  @override
  bool get audio {
    checks++;
    return super.audio;
  }

  @override
  String get path {
    paths++;
    return super.path;
  }
}

class _CoverFolder extends NetworkStorageService {
  _CoverFolder([this.more = const []])
    : super(read: () async => null, write: (_) async {});
  final List<NetworkEntry> more;
  final resolved = <String>[];

  @override
  Future<List<NetworkEntry>> list(
    NetworkConnection connection, [
    String path = '',
  ]) async => [
    const NetworkEntry('Album/Song.flac', 'Song.flac'),
    const NetworkEntry('Album/cover.jpg', 'cover.jpg'),
    ...more,
  ];

  @override
  Future<String> resolve(String source, {bool playback = false}) async {
    resolved.add(source);
    return 'http://127.0.0.1:1/${resolved.length}';
  }
}

class _Library extends LocalLibraryNotifier {
  _Library(this.initial);
  final LocalLibraryState initial;

  @override
  LocalLibraryState build() => initial;
}

class _ReadyHandler extends Fake implements MusicPlayerHandler {}

class _PlayedController extends MusicPlayerController {
  _PlayedController(this.played, [this.ready]);

  final List<PlayableMedia> played;

  /// Until the player has started, when a test holds it back.
  final Future<MusicPlayerHandler?>? ready;

  @override
  Future<MusicPlayerHandler?> ensureInitialized() async =>
      ready ?? _ReadyHandler();

  @override
  Future<void> playAll(
    List<PlayableMedia> items, {
    int initialIndex = 0,
    Duration? initialPosition,
  }) async => played.addAll(items);
}

class _Uploading extends NetworkUploadNotifier {
  _Uploading(this.initial);
  final NetworkUploadStatus initial;

  @override
  NetworkUploadStatus? build() => initial;

  void finish(NetworkUploadResult result) =>
      state = NetworkUploadStatus(state!.progress, result: result);
}

class _NetworkFixture extends NetworkStorageService {
  _NetworkFixture() : super(read: () async => null, write: (_) async {});
  final paths = <String>[];
  bool fail = false;
  Object? error;
  Object? saveError;
  @override
  Future<void> save(NetworkConnection connection) async {
    if (saveError != null) throw saveError!;
    await super.save(connection);
  }

  NetworkConnection? lastAttempt;
  @override
  Future<List<NetworkEntry>> list(
    NetworkConnection c, [
    String path = '',
  ]) async {
    paths.add(path);
    lastAttempt = c;
    if (error case final NetworkCertificateException certificate) {
      if (c.trustedCertificateSha256 != certificate.fingerprint ||
          c.root.origin != certificate.origin) {
        throw certificate;
      }
    } else if (error != null) {
      throw error!;
    }
    if (fail) throw StateError('Offline');
    return path.isEmpty
        ? [const NetworkEntry('Album/', 'Album', directory: true)]
        : [const NetworkEntry('Album/Song.flac', 'Song.flac')];
  }
}

class _DelayedListings extends NetworkStorageService {
  _DelayedListings() : super(read: () async => null, write: (_) async {});
  final requests = <Completer<List<NetworkEntry>>>[];

  @override
  Future<List<NetworkEntry>> list(
    NetworkConnection connection, [
    String path = '',
  ]) {
    final request = Completer<List<NetworkEntry>>();
    requests.add(request);
    return request.future;
  }
}
