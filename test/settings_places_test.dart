import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mornye/l10n/l10n.dart';
import 'package:mornye/models/settings.dart';
import 'package:mornye/providers/settings_provider.dart';
import 'package:mornye/providers/theme_provider.dart';
import 'package:mornye/screens/settings/appearance_settings_page.dart';
import 'package:mornye/screens/settings/places/pictures/picture_facts.dart';
import 'package:mornye/screens/settings/places/pictures/picture_facts_provider.dart';
import 'package:mornye/screens/settings/places/pictures/small_app.dart';
import 'package:mornye/screens/settings/places/place_parts.dart';
import 'package:mornye/screens/settings/places/place_tabs.dart';
import 'package:mornye/screens/settings/places/place_tile.dart';
import 'package:mornye/screens/settings/places/settings_place.dart';
import 'package:mornye/screens/settings/places/settings_place_page.dart';
import 'package:mornye/screens/settings/places/settings_place_search.dart';
import 'package:mornye/screens/settings/settings_tab.dart';
import 'package:mornye/services/shell_navigation_service.dart';
import 'package:mornye/theme/app_theme.dart';
import 'package:mornye/theme/mornye_theme.dart';
import 'package:mornye/utils/desktop_platform.dart';
import 'package:mornye/utils/settings_search_catalog.dart';
import 'package:mornye/widgets/settings_group.dart';
import 'package:mornye/widgets/settings_part_scope.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'support/page_back.dart';
import 'support/tooltip_finder.dart';

const _phone = Size(412, 915);
const _tablet = Size(1280, 800);
const _computer = Size(1160, 760);

final _l10n = lookupAppLocalizations(const Locale('en'));

Future<ProviderContainer> _pump(
  WidgetTester tester, {
  Size size = _phone,
  AppSettings settings = const AppSettings(),
  bool mornye = false,
  ValueNotifier<bool>? style,
  bool computer = false,
  bool still = true,
  double text = 1,
}) async {
  SharedPreferences.setMockInitialValues({});
  tester.view.physicalSize = size;
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  final platform = tester.platformDispatcher
    ..textScaleFactorTestValue = text
    ..accessibilityFeaturesTestValue = FakeAccessibilityFeatures(
      disableAnimations: still,
    );
  addTearDown(platform.clearAllTestValues);
  if (computer) {
    debugDesktopPlatformOverride = true;
    addTearDown(() => debugDesktopPlatformOverride = null);
  }
  final container = ProviderContainer(
    overrides: [
      initialSettingsProvider.overrideWithValue(settings),
      settingsLinkInUseProvider.overrideWithValue(false),
      pictureSongsProvider.overrideWith((ref) => const []),
      pictureFilesProvider.overrideWith((ref) => const PictureFiles()),
    ],
  );
  addTearDown(container.dispose);
  style ??= ValueNotifier(mornye);
  await tester.pumpWidget(
    UncontrolledProviderScope(
      container: container,
      child: ValueListenableBuilder(
        valueListenable: style,
        builder: (context, mornye, _) => MaterialApp(
          theme: mornye ? MornyeTheme.build(Brightness.dark) : AppTheme.light(),
          locale: const Locale('en'),
          localizationsDelegates: appLocalizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          home: const Scaffold(body: SettingsTab()),
        ),
      ),
    ),
  );
  await _settle(tester);
  return container;
}

/// Past every route and entrance; the pictures of a phone never stop.
Future<void> _settle(WidgetTester tester) async {
  for (var i = 0; i < 24; i++) {
    await tester.pump(const Duration(milliseconds: 50));
  }
}

Finder _tile(SettingsPlace place) => find.byWidgetPredicate(
  (widget) =>
      widget is Semantics &&
      // Storage has no line of its own before it is measured.
      widget.properties.label?.split(', ').first == place.title(_l10n),
);

Finder _tab(SettingsPart part) => find.descendant(
  of: find.byType(PlaceTabs),
  matching: find.text(part.title(_l10n)),
);

Future<void> _tap(WidgetTester tester, Finder finder) async {
  await tester.tap(finder);
  await _settle(tester);
}

Future<void> _open(WidgetTester tester, SettingsPlace place) async {
  await tester.ensureVisible(_tile(place));
  await tester.pump();
  await _tap(tester, _tile(place));
}

Future<void> _searchFor(WidgetTester tester, String words) async {
  await tester.enterText(find.byType(TextField), words);
  await _settle(tester);
}

SettingsSearchCatalog _catalog({bool computer = false}) =>
    SettingsSearchCatalog(
      _l10n,
      androidAudio: !computer,
      builtInPlayer: true,
      showsRadioTab: true,
      holidaySeason: true,
      mornye: false,
    );

void main() {
  testWidgets('places say how they are set and open at their first part', (
    tester,
  ) async {
    await _pump(tester);
    for (final place in SettingsPlace.values) {
      expect(_tile(place), findsOneWidget, reason: place.name);
      // Each part belongs to one place alone.
      for (final part in place.parts) {
        expect(part.place, place, reason: part.name);
      }
    }
    expect(find.text(_l10n.settingsFactNoSongs), findsOneWidget);
    expect(find.text(_l10n.settingsFactThemeSystem), findsOneWidget);

    await _open(tester, SettingsPlace.appearance);
    expect(find.byType(SettingsPlacePage), findsOneWidget);
    expect(find.text(_l10n.appearanceDynamicColor), findsOneWidget);
    expect(find.text(_l10n.appearanceCustomFont), findsNothing);

    // One part at a time, under the same picture.
    await _tap(tester, _tab(SettingsPart.text));
    expect(find.text(_l10n.appearanceCustomFont), findsOneWidget);
    expect(find.text(_l10n.appearanceDynamicColor), findsNothing);

    await pageBack(tester);
    await _settle(tester);
    expect(find.byType(SettingsPlacePage), findsNothing);
    expect(_tile(SettingsPlace.general), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('a place of one part has no tabs and says its name once', (
    tester,
  ) async {
    await _pump(tester);
    await _open(tester, SettingsPlace.layout);
    expect(find.byType(PlaceTabs), findsNothing);
    expect(find.text(_l10n.appearanceInterfaceSize), findsOneWidget);
    expect(
      find.descendant(
        of: find.byType(SettingsPlacePage),
        matching: find.text(SettingsPlace.layout.title(_l10n)),
      ),
      findsOneWidget,
    );
    expect(tester.takeException(), isNull);
  });

  for (final (name, size, computer) in [
    ('phone', _phone, false),
    ('tablet', _tablet, false),
    ('computer', _computer, true),
  ]) {
    testWidgets('the other style takes over an open place on a $name', (
      tester,
    ) async {
      final style = ValueNotifier(false);
      addTearDown(style.dispose);
      await _pump(tester, size: size, computer: computer, style: style);
      await _open(tester, SettingsPlace.appearance);
      style.value = true;
      await _settle(tester);
      expect(find.byType(SettingsPlacePage), findsNothing);
      expect(find.byType(AppearanceSettingsPage), findsOneWidget);
      expect(tester.takeException(), isNull);
      if (!computer) await pageBack(tester);
      await _settle(tester);
      // The categories of that style are below it, or beside it.
      expect(find.text(_l10n.settingsAppearance), findsWidgets);
      expect(find.text(_l10n.libraryPlayback), findsOneWidget);

      style.value = false;
      await _settle(tester);
      expect(_tile(SettingsPlace.appearance), findsOneWidget);
      expect(tester.takeException(), isNull);

      // A search closes, as that style has its own.
      await _tap(
        tester,
        find.byType(computer ? SettingsSearchField : SettingsSearchButton),
      );
      style.value = true;
      await _settle(tester);
      expect(find.text(_l10n.libraryPlayback), findsOneWidget);
      expect(tester.takeException(), isNull);
    });
  }

  testWidgets('a page goes back into its tile, however far down it is', (
    tester,
  ) async {
    await _pump(tester, size: _computer, computer: true);
    // Its tile is above the edge once another place took the turn.
    await _open(tester, SettingsPlace.about);
    await tester.sendKeyEvent(LogicalKeyboardKey.digit6);
    await _settle(tester);
    await tester.sendKeyEvent(LogicalKeyboardKey.digit1);
    await _settle(tester);
    expect(find.text(_l10n.appearanceDynamicColor), findsOneWidget);
    await tester.binding.handlePopRoute();
    await _settle(tester);
    final tile = tester.getRect(_tile(SettingsPlace.appearance));
    expect(tile.top, greaterThanOrEqualTo(0));
    expect(tile.bottom, lessThanOrEqualTo(_computer.height));
    expect(tester.takeException(), isNull);
  });

  testWidgets('tiles in view have their pictures after a search led away', (
    tester,
  ) async {
    await _pump(tester);
    List<SettingsPlace> resting() => [
      for (final box in find.byType(PlaceTileBox).evaluate())
        if (tester
            .getRect(find.byWidget(box.widget))
            .overlaps(Offset.zero & _phone))
          if (!(box.widget as PlaceTileBox).seen)
            (box.widget as PlaceTileBox).place,
    ];
    await tester.ensureVisible(_tile(SettingsPlace.about));
    await _settle(tester);
    expect(resting(), isEmpty);
    // The list jumps up to Playback while its page covers it.
    await _tap(tester, find.byType(SettingsSearchButton));
    await _searchFor(tester, 'gapless');
    await _tap(tester, find.text(_l10n.gaplessPlayback));
    await tester.binding.handlePopRoute();
    await _settle(tester);
    if (find.byType(TextField).evaluate().isNotEmpty) {
      await tester.binding.handlePopRoute();
      await _settle(tester);
    }
    final tile = tester.getRect(_tile(SettingsPlace.playback));
    expect(tile.overlaps(Offset.zero & _phone), isTrue);
    expect(resting(), isEmpty);
    expect(tester.takeException(), isNull);
  });

  for (final (name, size, computer) in [
    ('phone', _phone, false),
    ('tablet', _tablet, false),
    ('computer', _computer, true),
  ]) {
    testWidgets('the words of Appearance end before its picture on a $name', (
      tester,
    ) async {
      await _pump(tester, size: size, computer: computer, text: 1.35);
      final tile = tester.getRect(
        find.byWidgetPredicate(
          (widget) =>
              widget is PlaceTileBox &&
              widget.place == SettingsPlace.appearance,
        ),
      );
      final picture =
          tile.left + SmallApp.before(tile.size, computer: computer);
      for (final words in [
        _l10n.settingsAppearance,
        _l10n.settingsFactThemeSystem,
      ]) {
        final text = find.text(words);
        expect(tester.getRect(text).right, lessThan(picture), reason: words);
      }
    });
  }

  testWidgets('system back leaves a place, whichever part is open', (
    tester,
  ) async {
    await _pump(tester);
    await _open(tester, SettingsPlace.lyrics);
    await _tap(tester, _tab(SettingsPart.language));
    await tester.binding.handlePopRoute();
    await _settle(tester);
    expect(find.byType(SettingsPlacePage), findsNothing);
  });

  testWidgets('the round button turns day to night and back', (tester) async {
    final container = await _pump(tester);
    await _tap(tester, findByTooltip(_l10n.settingsUseDark));
    expect(container.read(themeProvider).themeMode, ThemeMode.dark);
    // It never opens the place it lies on.
    expect(find.byType(SettingsPlacePage), findsNothing);
  });

  testWidgets('a wide page has every part of its place in one list', (
    tester,
  ) async {
    await _pump(tester, size: _tablet);
    await _open(tester, SettingsPlace.lyrics);
    final list = find.descendant(
      of: find.byType(SettingsPlacePage),
      matching: find.byType(CustomScrollView),
    );
    expect(list, findsOneWidget);
    expect(find.text(_l10n.lyricsKeepScreenOn), findsOneWidget);
    // The tabs lead to a part further down the same list.
    await _tap(tester, _tab(SettingsPart.sources));
    expect(find.text(_l10n.lyricsPreferBestTiming), findsOneWidget);
    expect(find.byType(SettingsPlacePage), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('a computer opens places by 1 to 9, one in the turn of another', (
    tester,
  ) async {
    await _pump(tester, size: _computer, computer: true);
    await tester.sendKeyEvent(LogicalKeyboardKey.digit6);
    await _settle(tester);
    expect(find.text(_l10n.lyricsKeepScreenOn), findsOneWidget);
    // Another number takes the turn of the open place.
    await tester.sendKeyEvent(LogicalKeyboardKey.digit1);
    await _settle(tester);
    expect(find.byType(SettingsPlacePage), findsOneWidget);
    expect(find.text(_l10n.appearanceDynamicColor), findsOneWidget);
    await tester.binding.handlePopRoute();
    await _settle(tester);
    expect(find.byType(SettingsPlacePage), findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets('a phone keeps the number keys to itself', (tester) async {
    await _pump(tester);
    await tester.sendKeyEvent(LogicalKeyboardKey.digit3);
    await _settle(tester);
    expect(find.byType(SettingsPlacePage), findsNothing);
  });

  testWidgets('a search shows the switch itself and leads to its part', (
    tester,
  ) async {
    final container = await _pump(tester);
    await _tap(tester, find.byType(SettingsSearchButton));
    expect(find.text(_l10n.settingsSearchMostChanged), findsOneWidget);
    // Sound has a part of the same name, which is said once.
    expect(find.text(SettingsPlace.sound.title(_l10n)), findsOneWidget);
    expect(find.textContaining('Sound · '), findsNothing);
    await _searchFor(tester, 'gapless');
    final row = find.ancestor(
      of: find.text(_l10n.gaplessPlayback),
      matching: find.byType(SettingsSwitchItem),
    );
    expect(row, findsOneWidget);

    final before = container.read(settingsProvider).gaplessPlayback;
    final toggle = find.descendant(of: row, matching: find.byType(Switch));
    // Apart from the words, the switch says its name itself.
    expect(tester.getSemantics(toggle).label, _l10n.gaplessPlayback);
    await _tap(tester, toggle);
    expect(container.read(settingsProvider).gaplessPlayback, !before);
    expect(find.byType(SettingsPlacePage), findsNothing);

    // The row's own words lead to it, marked.
    await _tap(tester, find.text(_l10n.gaplessPlayback));
    expect(find.byType(SettingsPlacePage), findsOneWidget);
    expect(find.text(_l10n.queueAutoMix), findsOneWidget);
    expect(container.read(settingsProvider).gaplessPlayback, !before);
    expect(
      find.byKey(ValueKey('settings-highlight:${_l10n.gaplessPlayback}')),
      findsOneWidget,
    );
  });

  testWidgets('a search says when nothing matches and closes with Back', (
    tester,
  ) async {
    await _pump(tester);
    await _tap(tester, find.byType(SettingsSearchButton));
    await _searchFor(tester, 'zzz');
    expect(find.text(_l10n.settingsSearchNoResults('zzz')), findsOneWidget);
    await tester.binding.handlePopRoute();
    await _settle(tester);
    expect(find.byType(TextField), findsNothing);
    expect(_tile(SettingsPlace.appearance), findsOneWidget);
  });

  testWidgets('the search command of the app opens the search of Settings', (
    tester,
  ) async {
    await _pump(tester, size: _computer, computer: true);
    expect(ShellNavigationService.openPageSearch(), isTrue);
    await _settle(tester);
    expect(find.byType(TextField), findsOneWidget);
  });

  testWidgets('a part past the edge has its tab in view when it opens', (
    tester,
  ) async {
    await _pump(tester, size: const Size(320, 700));
    await _tap(tester, find.byType(SettingsSearchButton));
    await _searchFor(tester, _l10n.lyricsPreferBestTiming);
    await _tap(
      tester,
      find.text('Lyrics · ${SettingsPart.sources.title(_l10n)}'),
    );
    final tab = tester.getRect(_tab(SettingsPart.sources));
    expect(tab.right, lessThanOrEqualTo(320));
    // Only the strip moved, not the page it sits on.
    final list = tester.state<ScrollableState>(
      find
          .descendant(
            of: find.byType(SettingsPlacePage),
            matching: find.byWidgetPredicate(
              (widget) => widget is Scrollable && widget.axis == Axis.vertical,
            ),
          )
          .first,
    );
    expect(list.position.pixels, 0);
  });

  testWidgets('an outside player leaves out what shapes the own one', (
    tester,
  ) async {
    const outside = AppSettings(playerMode: 'external');
    final container = await _pump(tester, settings: outside);
    expect(find.text(_l10n.libraryExternalPlayer), findsOneWidget);
    // Nothing of the sound can be set for another app.
    expect(_tile(SettingsPlace.sound), findsNothing);
    expect(_tile(SettingsPlace.lyrics), findsOneWidget);
    await _open(tester, SettingsPlace.playback);
    expect(_tab(SettingsPart.upNext), findsNothing);
    // The way back to the own player stays.
    await _tap(tester, find.text(_l10n.libraryBuiltInPreviewPlayer).first);
    expect(container.read(settingsProvider).usesBuiltInPlayer, isTrue);
    expect(tester.takeException(), isNull);
  });

  for (final computer in [false, true]) {
    test('every searched setting has a part (computer: $computer)', () {
      debugDesktopPlatformOverride = computer;
      addTearDown(() => debugDesktopPlatformOverride = null);
      final catalog = _catalog(computer: computer);
      final parts = settingsPartEntries(_l10n, catalog);
      final placed = {
        for (final entries in parts.values)
          for (final entry in entries) entry.title,
      };
      for (final entries in [
        catalog.appearance,
        catalog.playback,
        catalog.lyrics,
        catalog.library,
        catalog.spoken,
        catalog.download,
        catalog.extensions,
        catalog.files,
        catalog.metadata,
        catalog.cache,
        catalog.app,
        catalog.backup,
        catalog.about,
        catalog.logs,
      ]) {
        expect(placed, containsAll([for (final e in entries) e.title]));
      }
    });
  }

  testWidgets('rows with a control of their own are found on their pages', (
    tester,
  ) async {
    SharedPreferences.setMockInitialValues({});
    tester.view.physicalSize = const Size(412, 4000);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    for (final (part, labels) in [
      (SettingsPart.theme, [_l10n.sectionTheme, _l10n.appearanceLanguage]),
      (
        SettingsPart.layout,
        [_l10n.appearanceInterfaceSize, _l10n.appearanceHistoryView],
      ),
      (
        SettingsPart.text,
        [_l10n.appearanceCustomFont, _l10n.appearanceAnimationSpeed],
      ),
      (SettingsPart.player, [_l10n.playerCoverSize, _l10n.playerCoverFade]),
      (SettingsPart.upNext, [_l10n.autoplayRandomness]),
      (SettingsPart.reading, [_l10n.lyricsTextSize]),
      (SettingsPart.sources, [_l10n.downloadNeteaseIncludeTranslation]),
      (SettingsPart.folders, [_l10n.librarySongTap]),
      (SettingsPart.general, [_l10n.optionsUpdateChannel]),
    ]) {
      final found = SettingsFoundRows();
      addTearDown(found.dispose);
      await tester.pumpWidget(
        ProviderScope(
          key: ValueKey(part),
          child: MaterialApp(
            theme: AppTheme.light(),
            localizationsDelegates: appLocalizationsDelegates,
            supportedLocales: AppLocalizations.supportedLocales,
            home: Scaffold(
              body: CustomScrollView(
                slivers: [
                  SettingsPartScope(
                    only: labels.toSet(),
                    found: found,
                    child: MornyeSettingsTheme(child: settingsPartSliver(part)),
                  ),
                ],
              ),
            ),
          ),
        ),
      );
      await _settle(tester);
      for (final label in labels) {
        expect(found.contains(label), isTrue, reason: '${part.name}: $label');
      }
      // Nothing else of the page comes along.
      expect(find.byType(SettingsSectionHeader), findsNothing);
    }
  });

  testWidgets('a narrow phone with large text fits every place', (
    tester,
  ) async {
    await _pump(tester, size: const Size(320, 640), text: 1.6);
    expect(tester.takeException(), isNull);
    for (final place in [
      SettingsPlace.appearance,
      SettingsPlace.layout,
      SettingsPlace.lyrics,
      SettingsPlace.about,
    ]) {
      await _open(tester, place);
      for (final part in place.parts) {
        if (_tab(part).evaluate().isEmpty) continue;
        await tester.ensureVisible(_tab(part));
        await _tap(tester, _tab(part));
        expect(tester.takeException(), isNull, reason: part.name);
      }
      await pageBack(tester);
      await _settle(tester);
    }
  });

  testWidgets('a tile grows into the picture of its page', (tester) async {
    await _pump(tester, still: false);
    final from = tester.getRect(_tile(SettingsPlace.lyrics));
    await tester.tap(_tile(SettingsPlace.lyrics));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 60));
    final picture = find.descendant(
      of: find.byType(SettingsPlacePage),
      matching: find.byType(PlaceTileBox),
    );
    final growing = tester.getRect(picture);
    await _settle(tester);
    final open = tester.getRect(picture);
    expect(growing.width, inExclusiveRange(from.width, open.width));
    expect(open.width, greaterThan(from.width));
    expect(tester.takeException(), isNull);
  });

  for (final size in [_phone, _tablet]) {
    testWidgets('Mornye keeps its own list at ${size.width.round()}', (
      tester,
    ) async {
      await _pump(tester, size: size, mornye: true);
      expect(find.byType(PlaceTileBox), findsNothing);
      expect(find.text(_l10n.libraryPlayback), findsWidgets);
      expect(find.byType(TextField), findsOneWidget);
    });
  }
}
