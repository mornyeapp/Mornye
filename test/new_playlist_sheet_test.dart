import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:intl/intl.dart' show DateFormat;
import 'package:material_ui/material_ui.dart';
import 'package:mornye/l10n/l10n.dart';
import 'package:mornye/providers/playlist_sources_provider.dart';
import 'package:mornye/providers/settings_provider.dart';
import 'package:mornye/theme/app_theme.dart';
import 'package:mornye/utils/desktop_platform.dart';
import 'package:mornye/widgets/create_playlist_sheet.dart';
import 'package:mornye/widgets/playlist_pocket/new_playlist_sheet.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'support/fixed_settings.dart';
import 'support/menu_flow.dart';
import 'support/pocket_playlists.dart';
import 'support/pump_frames.dart';

void main() {
  late PocketPlaylists playlists;
  late PocketSources sources;

  setUp(() {
    SharedPreferences.setMockInitialValues({});
    playlists = PocketPlaylists([pocketPlaylist('Car', const [])]);
    sources = PocketSources({
      '/music': [for (var i = 0; i < 30; i++) pocketSong(i)],
      '/music/Car': [for (var i = 0; i < 12; i++) pocketSong(i)],
      '/music/Vinyl': [for (var i = 12; i < 20; i++) pocketSong(i)],
    });
  });
  tearDown(() => debugDesktopPlatformOverride = null);

  Future<void> open(
    WidgetTester tester, {
    Size size = const Size(412, 892),
  }) async {
    tester.view
      ..physicalSize = size
      ..devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          settingsProvider.overrideWith(FixedSettingsNotifier.new),
          playlistSourcesProvider.overrideWithValue(sources),
          ...pocketOverrides(playlists),
        ],
        child: MaterialApp(
          theme: AppTheme.dark(),
          locale: const Locale('en'),
          localizationsDelegates: appLocalizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          home: Consumer(
            builder: (context, ref, _) => Scaffold(
              body: TextButton(
                onPressed: () => showCreatePlaylistSheet(context, ref),
                child: const Text('Open'),
              ),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('Open'));
    await pumpFrames(tester);
  }

  Finder part(String name) => find.byKey(ValueKey('new-playlist-$name'));

  /// The name in the field, or the one it offers while that is empty.
  String named(WidgetTester tester) {
    final field = tester.widget<TextField>(part('name'));
    final typed = field.controller!.text;
    return typed.isEmpty ? field.decoration!.hintText! : typed;
  }

  for (final (form, size) in const [
    ('phone', Size(412, 892)),
    ('tablet', Size(820, 1180)),
    ('computer', Size(1280, 800)),
  ]) {
    testWidgets('a folder gives its songs and its name on a $form', (
      tester,
    ) async {
      debugDesktopPlatformOverride = form == 'computer';
      await open(tester, size: size);
      expect(named(tester), DateFormat.yMMMM('en').format(DateTime.now()));
      expect(part('rules'), findsNothing);

      // The folder that holds everything is not offered. The first one's
      // name is taken.
      await tester.tap(part('folder'));
      await pumpFrames(tester);
      expect(find.text('music'), findsNothing);
      expect(named(tester), 'Car 2');
      await tester.tap(find.text('Vinyl'));
      await pumpFrames(tester);
      expect(named(tester), 'Vinyl');

      await tester.tap(part('create'));
      await pumpFrames(tester, 40);
      expect(find.byType(NewPlaylistSheet), findsNothing);
      expect(playlists.songsOf('Vinyl'), hasLength(8));
      expect(find.text('Created Vinyl with 8 songs'), findsOneWidget);
      expect(tester.takeException(), isNull);
      debugDesktopPlatformOverride = null;
    });
  }

  for (final form in MenuForm.values) {
    testWidgets('all folders are a page over the name (${form.name})', (
      tester,
    ) async {
      debugDesktopPlatformOverride = form == MenuForm.computer;
      await open(tester, size: form.size);
      await tester.tap(part('folder'));
      await pumpFrames(tester);
      await tester.enterText(part('name'), 'Late radio');
      await tester.pump();
      await tester.tap(find.text('More folders'));
      await pumpFrames(tester, 40);
      expect(find.text('Choose a folder'), findsOneWidget);
      expect(openSurfaces(), 1);

      // Back, and the page is as it was.
      await tester.tap(backButton());
      await pumpFrames(tester, 40);
      expect(find.text('Choose a folder'), findsNothing);
      expect(named(tester), 'Late radio');

      await tester.tap(find.text('More folders'));
      await pumpFrames(tester, 40);
      await tester.tap(find.text('Vinyl').hitTestable());
      await pumpFrames(tester, 40);
      expect(openSurfaces(), 1);
      await tester.tap(part('create'));
      await pumpFrames(tester, 40);
      expect(playlists.songsOf('Late radio'), hasLength(8));
      expect(openSurfaces(), 0);
      debugDesktopPlatformOverride = null;
    });
  }

  testWidgets('a file gives its songs, and none leaves the page as it was', (
    tester,
  ) async {
    await open(tester);
    await tester.tap(part('file'));
    await pumpFrames(tester);
    expect(named(tester), DateFormat.yMMMM('en').format(DateTime.now()));

    sources.file = (name: 'Nothing', songs: []);
    await tester.tap(part('file'));
    await pumpFrames(tester);
    expect(find.text('No songs found in this file'), findsOneWidget);

    sources.file = (name: 'Radio', songs: [pocketSong(1), pocketSong(2)]);
    await tester.tap(part('file'));
    await pumpFrames(tester);
    expect(find.text('No songs found in this file'), findsNothing);
    expect(named(tester), 'Radio');
    await tester.enterText(part('name'), 'Late radio');
    await tester.tap(part('create'));
    await pumpFrames(tester, 40);
    expect(playlists.songsOf('Late radio'), ['Song 1', 'Song 2']);
    expect(find.byType(NewPlaylistSheet), findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets('without a scanned folder the page says so', (tester) async {
    sources = PocketSources(const {});
    await open(tester);
    await tester.tap(part('folder'));
    await pumpFrames(tester);
    expect(find.textContaining('No scanned songs yet'), findsOneWidget);
    await tester.tap(part('create'), warnIfMissed: false);
    await pumpFrames(tester);
    expect(playlists.names, isEmpty);

    await tester.tap(part('empty'));
    await pumpFrames(tester);
    expect(find.textContaining('No scanned songs yet'), findsNothing);
    await tester.tap(part('create'));
    await pumpFrames(tester, 40);
    expect(playlists.names, hasLength(1));
    expect(find.byType(NewPlaylistSheet), findsNothing);
  });
}
