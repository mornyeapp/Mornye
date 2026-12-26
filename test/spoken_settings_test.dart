import 'dart:async';

import 'package:flutter/foundation.dart'
    show debugDefaultTargetPlatformOverride;
import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:mornye/l10n/l10n.dart';
import 'package:mornye/models/settings.dart';
import 'package:mornye/providers/extension_provider.dart';
import 'package:mornye/providers/local_library_provider.dart';
import 'package:mornye/providers/podcast_provider.dart';
import 'package:mornye/providers/settings_provider.dart';
import 'package:mornye/screens/audiobooks/audiobooks_screen.dart';
import 'package:mornye/screens/podcasts/podcasts_screen.dart';
import 'package:mornye/screens/settings/playback_settings_page.dart';
import 'package:mornye/screens/radio_tab.dart';
import 'package:mornye/screens/settings/podcasts_settings_page.dart';
import 'package:mornye/services/shell_navigation_service.dart';
import 'package:mornye/theme/app_theme.dart';
import 'package:mornye/theme/mornye_theme.dart';
import 'package:mornye/utils/desktop_platform.dart';
import 'package:mornye/utils/settings_search_catalog.dart';
import 'package:mornye/widgets/settings_form.dart';
import 'package:mornye/widgets/settings_group.dart';

class _Library extends LocalLibraryNotifier {
  @override
  LocalLibraryState build() => LocalLibraryState();
}

class _Extensions extends ExtensionNotifier {
  @override
  ExtensionState build() => const ExtensionState();
}

Future<ProviderContainer> _pump(
  WidgetTester tester,
  Widget page, {
  bool mornye = false,
  Locale? locale,
  AppSettings settings = const AppSettings(),
  bool permission = true,
  int downloadsSize = 0,
  Future<int>? pendingSize,
  List<String>? asked,
  List<({String folder, String label})?>? folders,
  Size size = const Size(400, 900),
}) async {
  SharedPreferences.setMockInitialValues({});
  tester.view.physicalSize = size;
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  final container = ProviderContainer(
    overrides: [
      initialSettingsProvider.overrideWithValue(settings),
      localLibraryProvider.overrideWith(_Library.new),
      extensionProvider.overrideWith(_Extensions.new),
      podcastDownloadsSizeProvider.overrideWith(
        (ref) async => pendingSize ?? downloadsSize,
      ),
      notificationPermissionRequestProvider.overrideWithValue(() async {
        asked?.add('notification');
        return permission;
      }),
      podcastFolderPickerProvider.overrideWithValue(
        (title, current) async => folders?.removeAt(0),
      ),
    ],
  );
  addTearDown(container.dispose);
  await tester.pumpWidget(
    UncontrolledProviderScope(
      container: container,
      child: MaterialApp(
        locale: locale,
        theme: mornye ? MornyeTheme.build(Brightness.dark) : AppTheme.light(),
        localizationsDelegates: appLocalizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        home: page,
      ),
    ),
  );
  await tester.pumpAndSettle();
  return container;
}

Future<void> _tap(WidgetTester tester, String text) async {
  await tester.scrollUntilVisible(
    find.text(text),
    200,
    scrollable: find.byType(Scrollable).first,
  );
  await tester.ensureVisible(find.text(text));
  await tester.pumpAndSettle();
  await tester.tap(find.text(text));
  await tester.pumpAndSettle();
}

Future<AppLocalizations> _l10n(WidgetTester tester) async {
  await tester.pumpWidget(
    MaterialApp(
      localizationsDelegates: appLocalizationsDelegates,
      supportedLocales: AppLocalizations.supportedLocales,
      home: const Scaffold(),
    ),
  );
  return AppLocalizations.of(tester.element(find.byType(Scaffold)));
}

void main() {
  testWidgets(
    'Ukrainian podcast settings use the localized heading and controls',
    (tester) async {
      const locale = Locale('uk');
      await _pump(tester, const PodcastsSettingsPage(), locale: locale);
      final uk = lookupAppLocalizations(locale);
      expect(find.text(uk.settingsSpokenSection), findsWidgets);
      expect(find.text(uk.settingsRadioTab), findsOneWidget);
      expect(find.text(uk.settingsPodcastAutoRefresh), findsOneWidget);
      expect(tester.takeException(), isNull);
    },
  );

  for (final mornye in [false, true]) {
    final style = mornye ? 'Mornye' : 'Material';

    testWidgets('the podcast switches write their settings ($style)', (
      tester,
    ) async {
      final container = await _pump(
        tester,
        const PodcastsSettingsPage(),
        mornye: mornye,
      );
      AppSettings settings() => container.read(settingsProvider);
      expect(settings().podcastAutoRefresh, isTrue);
      expect(settings().podcastAutoDownload, isFalse);
      expect(settings().podcastRemovePlayedDownloads, isTrue);

      await _tap(tester, 'Check for new episodes');
      await _tap(tester, 'Download new episodes');
      await _tap(tester, 'Remove downloads after listening');
      expect(settings().podcastAutoRefresh, isFalse);
      expect(settings().podcastAutoDownload, isTrue);
      expect(settings().podcastRemovePlayedDownloads, isFalse);
      expect(find.text('No episodes downloaded'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });

    testWidgets('the episode folder keeps out of the library ($style)', (
      tester,
    ) async {
      debugDesktopPlatformOverride = true;
      addTearDown(() => debugDesktopPlatformOverride = null);
      final container = await _pump(
        tester,
        const PodcastsSettingsPage(),
        mornye: mornye,
        settings: const AppSettings(localLibraryPath: '/music'),
        folders: [
          (folder: '/music/shows', label: '/music/shows'),
          (folder: '/files/podcasts', label: 'Podcasts'),
        ],
      );
      AppSettings settings() => container.read(settingsProvider);
      expect(
        find.text('Inside the app, where only Mornye plays them'),
        findsOne,
      );

      await _tap(tester, 'Episode folder');
      expect(find.textContaining('part of your library'), findsOneWidget);
      expect(settings().podcastFolder, isEmpty);

      await _tap(tester, 'Episode folder');
      expect(settings().podcastFolder, '/files/podcasts');
      expect(settings().podcastFolderLabel, 'Podcasts');
      // The section above the row has the same name.
      expect(find.widgetWithText(SettingsItem, 'Podcasts'), findsOneWidget);

      await _tap(tester, 'Keep new episodes in the app');
      expect(settings().podcastFolder, isEmpty);
      expect(settings().podcastFolderLabel, isEmpty);
      expect(find.text('Keep new episodes in the app'), findsNothing);
      expect(tester.takeException(), isNull);
    });

    testWidgets(
      'a tablet says where Settings goes for the Radio tab ($style)',
      (tester) async {
        debugDesktopPlatformOverride = false;
        addTearDown(() => debugDesktopPlatformOverride = null);
        await _pump(
          tester,
          const PodcastsSettingsPage(),
          mornye: mornye,
          size: const Size(900, 1200),
        );
        // Only Material gives the tab Settings' place in the bar.
        expect(
          find.textContaining('profile button'),
          mornye ? findsNothing : findsOneWidget,
        );
        expect(tester.takeException(), isNull);
      },
    );

    testWidgets('the Radio tab is on until switched off ($style)', (
      tester,
    ) async {
      debugDesktopPlatformOverride = false;
      addTearDown(() => debugDesktopPlatformOverride = null);
      final container = await _pump(
        tester,
        const PodcastsSettingsPage(),
        mornye: mornye,
      );
      AppSettings settings() => container.read(settingsProvider);
      expect(settings().showsRadioTab, isTrue);
      // Mornye never lists Settings in the bar, so the tab moves nothing.
      expect(
        find.textContaining('profile button'),
        mornye ? findsNothing : findsOneWidget,
      );

      await _tap(tester, 'Radio tab');
      expect(settings().showsRadioTab, isFalse);
      await _tap(tester, 'Radio tab');
      expect(settings().showsRadioTab, isTrue);
      // Another app playing the music leaves nothing for the tab to play.
      expect(
        settings().copyWith(playerMode: 'external').showsRadioTab,
        isFalse,
      );
      expect(tester.takeException(), isNull);
    });

    testWidgets('notices ask for the permission first ($style)', (
      tester,
    ) async {
      final asked = <String>[];
      final container = await _pump(
        tester,
        const PodcastsSettingsPage(),
        mornye: mornye,
        permission: false,
        asked: asked,
      );
      await _tap(tester, 'Notify about new episodes');
      expect(asked, ['notification']);
      expect(container.read(settingsProvider).podcastNewEpisodeNotice, isFalse);
      expect(find.textContaining('Notifications are off'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });
  }

  testWidgets('notices turn on once allowed, and off without asking', (
    tester,
  ) async {
    final asked = <String>[];
    final container = await _pump(
      tester,
      const PodcastsSettingsPage(),
      asked: asked,
    );
    await _tap(tester, 'Notify about new episodes');
    expect(container.read(settingsProvider).podcastNewEpisodeNotice, isTrue);
    await _tap(tester, 'Notify about new episodes');
    expect(container.read(settingsProvider).podcastNewEpisodeNotice, isFalse);
    expect(asked, ['notification']);
  });

  testWidgets('the downloads row shows the space and opens Podcasts', (
    tester,
  ) async {
    await _pump(
      tester,
      const PodcastsSettingsPage(),
      downloadsSize: 3 * 1024 * 1024,
    );
    expect(find.textContaining('used'), findsOneWidget);
    await _tap(tester, 'Episode downloads');
    expect(find.byType(PodcastsScreen), findsOneWidget);
  });

  for (final mornye in [false, true]) {
    testWidgets('the download size has its room before it is read ($mornye)', (
      tester,
    ) async {
      final size = Completer<int>();
      await _pump(
        tester,
        const PodcastsSettingsPage(),
        mornye: mornye,
        size: const Size(400, 2000),
        pendingSize: size.future,
      );
      double below() => tester.getTopLeft(find.text('Audiobook folders')).dy;
      final before = below();
      size.complete(3 * 1024 * 1024);
      await tester.pumpAndSettle();
      expect(find.textContaining('used'), findsOneWidget);
      expect(below(), before);
    });
  }

  testWidgets('Audiobook folders opens Audiobooks', (tester) async {
    await _pump(tester, const PodcastsSettingsPage());
    await _tap(tester, 'Audiobook folders');
    expect(find.byType(AudiobooksScreen), findsOneWidget);
  });

  for (final (row, page) in [
    ('Episode downloads', RadioTabPage.podcasts),
    ('Audiobook folders', RadioTabPage.audiobooks),
  ]) {
    testWidgets('the desktop form opens $row in Radio', (tester) async {
      final owner = Object();
      final tabs = <ShellTab>[];
      ShellNavigationService.registerTabSelectionHandler(
        owner: owner,
        handler: tabs.add,
      );
      addTearDown(() {
        ShellNavigationService.unregisterTabSelectionHandler(owner);
        radioTabPage.value = RadioTabPage.stations;
      });
      await _pump(
        tester,
        const Scaffold(body: MornyeSettingsForm(child: PodcastsSettingsPage())),
        mornye: true,
        settings: const AppSettings(showRadioTab: true),
      );
      await _tap(tester, row);
      expect(tabs, [ShellTab.radio]);
      expect(radioTabPage.value, page);
      expect(find.byType(PodcastsScreen), findsNothing);
      expect(find.byType(AudiobooksScreen), findsNothing);
      expect(tester.takeException(), isNull);
    });
  }

  for (final mornye in [false, true]) {
    testWidgets('Playback sets the skips and the resume rewind '
        '(${mornye ? 'Mornye' : 'Material'})', (tester) async {
      final container = await _pump(
        tester,
        const PlaybackSettingsPage(section: PlaybackSettingsSection.controls),
        mornye: mornye,
      );
      AppSettings settings() => container.read(settingsProvider);
      expect(settings().skipBackSeconds, 15);

      await _tap(tester, 'Skip back');
      await tester.tap(find.text('5 seconds').last);
      await tester.pumpAndSettle();
      expect(settings().skipBackSeconds, 5);

      await _tap(tester, 'Skip forward');
      await tester.tap(find.text('60 seconds').last);
      await tester.pumpAndSettle();
      expect(settings().skipForwardSeconds, 60);

      expect(settings().resumeRewind, isTrue);
      await _tap(tester, 'Rewind a little when resuming');
      expect(settings().resumeRewind, isFalse);
      expect(tester.takeException(), isNull);
    });
  }

  testWidgets('an iPhone has no episode folder row', (tester) async {
    debugDesktopPlatformOverride = false;
    addTearDown(() => debugDesktopPlatformOverride = null);
    debugDefaultTargetPlatformOverride = TargetPlatform.iOS;
    try {
      await _pump(tester, const PodcastsSettingsPage());
      expect(find.text('Episode folder'), findsNothing);
      final catalog = SettingsSearchCatalog(await _l10n(tester));
      expect([
        for (final entry in catalog.spoken) entry.title,
      ], isNot(contains('Episode folder')));
    } finally {
      debugDefaultTargetPlatformOverride = null;
    }
  });

  testWidgets('every new row is in the settings search', (tester) async {
    debugDesktopPlatformOverride = true;
    addTearDown(() => debugDesktopPlatformOverride = null);
    final l10n = await _l10n(tester);
    final catalog = SettingsSearchCatalog(l10n);
    Map<String, String> targets(List<SettingsSearchEntry> entries) => {
      for (final entry in entries) entry.title: entry.targetLabel,
    };
    final spoken = targets(catalog.spoken);
    for (final title in [
      'Check for new episodes',
      'Notify about new episodes',
      'Download new episodes',
      'Remove downloads after listening',
      'Episode folder',
      'Episode downloads',
      'Audiobook folders',
    ]) {
      expect(spoken[title], title);
    }
    final playback = targets(catalog.playback);
    for (final title in [
      'Skip back',
      'Skip forward',
      'Rewind a little when resuming',
    ]) {
      expect(playback[title], title);
    }
    final external = SettingsSearchCatalog(l10n, builtInPlayer: false);
    expect(targets(external.playback), isNot(contains('Skip back')));
    expect(
      find.byType(SettingsItem),
      findsNothing,
      reason: 'the catalog is data only',
    );
  });
}
