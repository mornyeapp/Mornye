import 'package:audio_service/audio_service.dart' show MediaItem;
import 'package:flutter/gestures.dart'
    show DeviceGestureSettings, PointerDeviceKind;
import 'package:flutter/semantics.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mornye/l10n/app_localizations.dart';
import 'package:mornye/models/home_layout.dart';
import 'package:mornye/models/library_database_models.dart';
import 'package:mornye/models/settings.dart';
import 'package:mornye/models/track.dart';
import 'package:mornye/models/unified_library_item.dart';
import 'package:mornye/providers/download_history_provider.dart';
import 'package:mornye/providers/explore_provider.dart';
import 'package:mornye/providers/extension_provider.dart';
import 'package:mornye/providers/home_recommendations_provider.dart';
import 'package:mornye/providers/home_top_picks_provider.dart';
import 'package:mornye/providers/library_collections_provider.dart';
import 'package:mornye/providers/library_mixes_provider.dart';
import 'package:mornye/providers/music_player_provider.dart';
import 'package:mornye/providers/recent_access_provider.dart';
import 'package:mornye/providers/settings_provider.dart';
import 'package:mornye/providers/weekly_releases_provider.dart';
import 'package:mornye/screens/home_tab.dart';
import 'package:mornye/services/weekly_releases.dart';
import 'package:mornye/theme/app_theme.dart';
import 'package:mornye/utils/desktop_platform.dart';
import 'package:mornye/widgets/app_switch.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'support/fixed_settings.dart';
import 'support/no_spoken_shelves.dart';

UnifiedLibraryItem _song(String name) => UnifiedLibraryItem.fromLocalLibrary(
  LocalLibraryItem(
    id: name,
    trackName: name,
    artistName: 'Artist of $name',
    albumName: 'Album of $name',
    filePath: '/music/$name.flac',
    scannedAt: DateTime.utc(2026, 10, 1),
  ),
);

const _list = ValueKey('home-edit-list');
const _done = ValueKey('home-edit-done');
const _reset = ValueKey('home-reset');

/// The Material Home with Quick play and Recently added on it.
Future<void> _open(
  WidgetTester tester, {
  bool desktop = false,
  bool still = false,
  Size size = const Size(400, 1600),
  HomeLayout layout = const HomeLayout(),
}) async {
  SharedPreferences.setMockInitialValues({});
  tester.view.physicalSize = size;
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  debugDesktopPlatformOverride = desktop;
  addTearDown(() => debugDesktopPlatformOverride = null);
  final settings = AppSettings(
    homeFeedProvider: AppSettings.homeFeedProviderOff,
    homeLayout: layout,
  );
  await tester.pumpWidget(
    ProviderScope(
      overrides: [
        homeRecommendationsProvider.overrideWith(
          (ref) async => const <Track>[],
        ),
        homeNewReleasesProvider.overrideWith(
          (ref) => Stream.value(const <WeeklyRelease>[]),
        ),
        settingsProvider.overrideWith(() => FixedSettingsNotifier(settings)),
        extensionProvider.overrideWith(_Extensions.new),
        exploreProvider.overrideWith(_Explore.new),
        downloadHistoryProvider.overrideWith(_History.new),
        recentAccessProvider.overrideWith(_Recent.new),
        libraryCollectionsProvider.overrideWith(_Collections.new),
        libraryMixesProvider.overrideWith((ref) async => const []),
        homeTopPicksProvider.overrideWith((ref) async => const <ExploreItem>[]),
        homeRecentlyAddedProvider.overrideWith(
          (ref) async => (items: [_song('Newest')], trackCount: 1),
        ),
        homeRecentlyPlayedProvider.overrideWith((ref) async => const []),
        homeOnRepeatProvider.overrideWith((ref) async => const []),
        homeQuickSongsProvider.overrideWith(
          (ref) async => [for (var i = 1; i <= 6; i++) _song('Quick $i')],
        ),
        homeLibraryAlbumsProvider.overrideWith((ref) async => const []),
        playerUiEnabledProvider.overrideWithValue(true),
        currentMediaItemProvider.overrideWithBuild(
          (ref, notifier) => Stream<MediaItem?>.value(null),
        ),
        playbackResumeProvider.overrideWith((ref) async => null),
        ...noSpokenShelves,
      ],
      child: MaterialApp(
        theme: AppTheme.dark(),
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        builder: (context, child) => MediaQuery(
          data: MediaQuery.of(context).copyWith(
            disableAnimations: still,
            // Lists on Android scroll after 8 rather than 18.
            gestureSettings: const DeviceGestureSettings(touchSlop: 8),
          ),
          child: child!,
        ),
        home: const HomeTab(mode: HomeTabMode.browse),
      ),
    ),
  );
  await _settle(tester);
}

/// Lets the page fold or unfold; Home keeps an animation running.
Future<void> _settle(WidgetTester tester) async {
  for (var frame = 0; frame < 24; frame++) {
    await tester.pump(const Duration(milliseconds: 50));
  }
}

Future<void> _edit(WidgetTester tester) async {
  await tester.ensureVisible(find.text('Edit Home'));
  await _settle(tester);
  await tester.tap(find.text('Edit Home'));
  await _settle(tester);
  expect(find.byKey(_list), findsOneWidget);
}

HomeLayout _layout(WidgetTester tester) => ProviderScope.containerOf(
  tester.element(find.byType(HomeTab)),
).read(settingsProvider).homeLayout;

/// Where [section] stands in the order the Material Home shows.
int _at(WidgetTester tester, HomeSection section) =>
    _layout(tester).stageSections.indexOf(section);

Finder _grip(HomeSection section) =>
    find.byKey(ValueKey('home-edit-grip-${section.name}'));

/// The switch on [section]'s row.
Finder _switch(HomeSection section) => find.descendant(
  of: find.ancestor(of: _grip(section), matching: find.byType(Semantics)).first,
  matching: find.byType(AppSwitch),
);

double _top(WidgetTester tester, String text) =>
    tester.getTopLeft(find.text(text)).dy;

void main() {
  const quick = HomeSection.quickPlay;
  const added = HomeSection.recentlyAdded;

  for (final (way, leave) in <(String, Future<void> Function(WidgetTester))>[
    ('Done', (tester) => tester.tap(find.byKey(_done))),
    ('Back', (tester) async => tester.binding.handlePopRoute()),
  ]) {
    testWidgets('$way unfolds Home where it was', (tester) async {
      await _open(tester);
      final before = _top(tester, 'Quick play');
      await _edit(tester);
      await leave(tester);
      await _settle(tester);
      expect(tester.takeException(), isNull);
      expect(find.byKey(_list), findsNothing);
      expect(find.byType(HomeTab), findsOneWidget);
      expect(_top(tester, 'Quick play'), before);
      expect(_layout(tester), const HomeLayout());
    });
  }

  testWidgets('a row dragged by its handle moves its section', (tester) async {
    // The height of a phone, on which the list scrolls.
    await _open(tester, size: const Size(400, 800));
    expect(
      _top(tester, 'Quick play'),
      lessThan(_top(tester, 'Recently added')),
    );
    await _edit(tester);
    final from = tester.getCenter(_grip(added));
    final to = tester.getCenter(_grip(quick)) - const Offset(0, 30);
    final finger = await tester.startGesture(from);
    // Slowly, so that the list around it could scroll first.
    for (var step = 1; step <= 60; step++) {
      await finger.moveTo(Offset.lerp(from, to, step / 60)!);
      await tester.pump(const Duration(milliseconds: 16));
    }
    await finger.up();
    await _settle(tester);
    expect(_at(tester, added), lessThan(_at(tester, quick)));

    await tester.tap(find.byKey(_done));
    await _settle(tester);
    expect(tester.takeException(), isNull);
    expect(
      _top(tester, 'Recently added'),
      lessThan(_top(tester, 'Quick play')),
    );
  });

  testWidgets('a heading held and dragged moves its section, and Home opens '
      'again by itself', (tester) async {
    await _open(tester);
    final from = tester.getCenter(find.text('Recently added'));
    final finger = await tester.startGesture(from);
    await tester.pump(const Duration(milliseconds: 400));
    for (var frame = 0; frame < 12; frame++) {
      await tester.pump(const Duration(milliseconds: 50));
    }
    expect(find.byKey(_list), findsOneWidget);
    final to = tester.getCenter(_grip(quick)) - const Offset(0, 30);
    for (var step = 1; step <= 12; step++) {
      await finger.moveTo(Offset.lerp(from, to, step / 12)!);
      await tester.pump(const Duration(milliseconds: 16));
    }
    await finger.up();
    await _settle(tester);
    await _settle(tester);
    expect(tester.takeException(), isNull);
    expect(find.byKey(_list), findsNothing);
    expect(_at(tester, added), lessThan(_at(tester, quick)));
    expect(
      _top(tester, 'Recently added'),
      lessThan(_top(tester, 'Quick play')),
    );
  });

  testWidgets('a heading that is only held leaves the list open', (
    tester,
  ) async {
    await _open(tester);
    final finger = await tester.startGesture(
      tester.getCenter(find.text('Quick play')),
    );
    await tester.pump(const Duration(milliseconds: 400));
    await _settle(tester);
    // No finger holds quite still.
    await finger.moveBy(const Offset(2, 5));
    await _settle(tester);
    await finger.up();
    await _settle(tester);
    expect(tester.takeException(), isNull);
    expect(find.byKey(_list), findsOneWidget);
    expect(_layout(tester).isDefault, isTrue);
  });

  testWidgets('a switch hides its section, and Reset Home shows once '
      'something changed', (tester) async {
    await _open(tester);
    await _edit(tester);
    expect(find.byKey(_reset), findsNothing);
    await tester.tap(_switch(quick));
    await _settle(tester);
    expect(_layout(tester).shows(quick), isFalse);
    expect(find.byKey(_reset), findsOneWidget);

    await tester.tap(find.byKey(_done));
    await _settle(tester);
    expect(tester.takeException(), isNull);
    expect(find.text('Quick play'), findsNothing);
    expect(find.text('Recently added'), findsOneWidget);
  });

  testWidgets('a screen reader moves a section up and down', (tester) async {
    final semantics = tester.ensureSemantics();
    await _open(tester);
    await _edit(tester);
    final before = _at(tester, added);
    final row = tester.getSemantics(
      find.bySemanticsLabel('Recently added').last,
    );
    final up = CustomSemanticsAction.getIdentifier(
      const CustomSemanticsAction(label: 'Move up'),
    );
    expect(row.getSemanticsData().customSemanticsActionIds, contains(up));
    row.owner!.performAction(row.id, SemanticsAction.customAction, up);
    await _settle(tester);
    expect(_at(tester, added), lessThan(before));
    expect(tester.takeException(), isNull);
    semantics.dispose();
  });

  testWidgets('without animations the list is there at once', (tester) async {
    await _open(tester, still: true);
    await tester.ensureVisible(find.text('Edit Home'));
    await tester.pump();
    await tester.tap(find.text('Edit Home'));
    await tester.pump();
    await tester.pump();
    await tester.tap(_switch(quick));
    await tester.pump();
    expect(_layout(tester).shows(quick), isFalse);
    await tester.tap(find.byKey(_done));
    for (var frame = 0; frame < 4; frame++) {
      await tester.pump();
    }
    expect(find.byKey(_list), findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets('a computer drags a heading with the mouse and keeps the '
      'Shortcuts apart', (tester) async {
    await _open(tester, desktop: true, size: const Size(1280, 1200));
    await _edit(tester);
    // They sit beside the greeting, so they are only shown or hidden.
    expect(_grip(HomeSection.shortcuts), findsNothing);
    expect(
      find.descendant(of: find.byKey(_list), matching: find.text('Shortcuts')),
      findsOneWidget,
    );
    await tester.tap(find.byKey(_done));
    await _settle(tester);
    expect(find.byKey(_list), findsNothing);

    final from = tester.getCenter(find.text('Recently added'));
    final mouse = await tester.startGesture(
      from,
      kind: PointerDeviceKind.mouse,
    );
    await mouse.moveBy(const Offset(0, -24));
    for (var frame = 0; frame < 12; frame++) {
      await tester.pump(const Duration(milliseconds: 50));
    }
    expect(find.byKey(_list), findsOneWidget);
    // Up to the first row.
    await mouse.moveTo(tester.getCenter(_grip(HomeSection.mixes)));
    await _settle(tester);
    await mouse.up();
    await _settle(tester);
    await _settle(tester);
    expect(tester.takeException(), isNull);
    expect(find.byKey(_list), findsNothing);
    expect(_at(tester, added), lessThan(_at(tester, quick)));
  });
}

class _Extensions extends ExtensionNotifier {
  @override
  ExtensionState build() => const ExtensionState();
}

class _Explore extends ExploreNotifier {
  @override
  ExploreState build() => const ExploreState();

  @override
  Future<void> fetchHomeFeed({bool forceRefresh = false}) async {}
}

class _History extends DownloadHistoryNotifier {
  @override
  DownloadHistoryState build() => DownloadHistoryState();
}

class _Recent extends RecentAccessNotifier {
  @override
  RecentAccessState build() => const RecentAccessState(isLoaded: true);
}

class _Collections extends LibraryCollectionsNotifier {
  @override
  LibraryCollectionsState build() => LibraryCollectionsState(isLoaded: true);
}
