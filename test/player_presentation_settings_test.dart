import 'dart:convert';
import 'dart:ui' as ui;

import 'package:audio_service/audio_service.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mornye/l10n/l10n.dart';
import 'package:mornye/models/settings.dart';
import 'package:mornye/providers/settings_provider.dart';
import 'package:mornye/screens/settings/playback_settings_page.dart';
import 'package:mornye/theme/app_theme.dart';
import 'package:mornye/theme/mornye_theme.dart';
import 'package:mornye/utils/desktop_platform.dart';
import 'package:mornye/utils/settings_search_catalog.dart';
import 'package:mornye/widgets/app_slider.dart';
import 'package:mornye/widgets/material_player_backdrop.dart';
import 'package:mornye/widgets/settings_group.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  test('cover style and music haptics keep their defaults', () {
    final restored = AppSettings.fromJson(const {});
    // Unchosen, Material shows the cover full screen and Mornye a card.
    expect(restored.playerCoverStyle, isEmpty);
    expect(restored.playerCoverStyleFor(mornye: false), 'fullscreen');
    expect(restored.playerCoverStyleFor(mornye: true), 'default');
    // A choice holds in both styles.
    final card = restored.copyWith(playerCoverStyle: 'default');
    expect(card.playerCoverStyleFor(mornye: false), 'default');
    final full = restored.copyWith(playerCoverStyle: 'fullscreen');
    expect(full.playerCoverStyleFor(mornye: true), 'fullscreen');
    expect(restored.musicHaptics, isFalse);
    expect(restored.landscapeLyricsArtwork, isFalse);
    expect(restored.autoHideLyricsControls, isTrue);
    expect(restored.autoHideLyricsControlsWithAccessibility, isFalse);
    expect(
      restored.shouldAutoHideLyricsControls(accessibleNavigation: true),
      isFalse,
    );
  });

  test('cover style and music haptics survive a round trip', () {
    final settings = const AppSettings().copyWith(
      playerCoverStyle: 'default',
      musicHaptics: true,
      landscapeLyricsArtwork: true,
      autoHideLyricsControls: false,
    );
    final restored = AppSettings.fromJson(settings.toJson());
    expect(restored.playerCoverStyle, 'default');
    expect(restored.musicHaptics, isTrue);
    expect(restored.landscapeLyricsArtwork, isTrue);
    expect(restored.autoHideLyricsControls, isFalse);
    expect(
      restored.copyWith(autoHideLyricsControls: true).autoHideLyricsControls,
      isTrue,
    );
    expect(
      restored.copyWith(landscapeLyricsArtwork: false).landscapeLyricsArtwork,
      isFalse,
    );
  });

  test('invalid cover styles preserve the rest of the saved settings', () {
    for (final value in [null, '', 'unknown', 42, <String, String>{}]) {
      final restored = AppSettings.fromJson({
        'playerCoverStyle': value,
        'musicHaptics': true,
      });
      expect(restored.playerCoverStyle, isEmpty);
      expect(restored.musicHaptics, isTrue);
    }
  });

  test('the volume row is off by default only on a Material phone', () {
    final unset = AppSettings.fromJson(const {});
    expect(unset.playerShowVolumeFor(mornye: false, phone: true), isFalse);
    expect(unset.playerShowVolumeFor(mornye: false), isTrue);
    expect(unset.playerShowVolumeFor(mornye: true, phone: true), isTrue);
    expect(unset.playerShowVolume, isTrue);
    // Every older save wrote true, so only false was ever a choice.
    final legacyOn = AppSettings.fromJson(const {'playerShowVolume': true});
    expect(legacyOn.playerShowVolumeFor(mornye: false, phone: true), isFalse);
    final legacyOff = AppSettings.fromJson(const {'playerShowVolume': false});
    expect(legacyOff.playerShowVolumeFor(mornye: true), isFalse);
    // A choice made here holds in every style and survives a round trip.
    for (final shown in [true, false]) {
      final chosen = AppSettings.fromJson(
        unset.copyWith(playerShowVolume: shown).toJson(),
      );
      expect(chosen.playerShowVolumeFor(mornye: false, phone: true), shown);
      expect(chosen.playerShowVolumeFor(mornye: true), shown);
    }
    expect(
      AppSettings.fromJson(const {'playerVolumeRow': 'loud'}).playerVolumeRow,
      isEmpty,
    );
  });

  test('cover fade is medium unless a known extent is saved', () {
    expect(AppSettings.fromJson(const {}).playerCoverFade, 'medium');
    for (final value in ['short', 'medium', 'long']) {
      final saved = const AppSettings().copyWith(playerCoverFade: value);
      expect(AppSettings.fromJson(saved.toJson()).playerCoverFade, value);
    }
    for (final Object? value in ['wide', '', 7, null]) {
      final restored = AppSettings.fromJson({
        'playerCoverFade': value,
        'musicHaptics': true,
      });
      expect(restored.playerCoverFade, 'medium');
      expect(restored.musicHaptics, isTrue);
    }
    // Medium keeps a cover's own start; the others scale the faded part.
    expect(playerCoverFadeStart(0.72, 'medium'), 0.72);
    expect(playerCoverFadeStart(0.72, 'short'), closeTo(0.818, 1e-9));
    expect(playerCoverFadeStart(0.72, 'long'), closeTo(0.608, 1e-9));
    expect(playerCoverFadeStart(0.58, 'long'), closeTo(0.412, 1e-9));
    expect(playerCoverFadeStart(0.58, 'wide'), 0.58);
  });

  for (final mornye in [false, true]) {
    testWidgets('cover fade is chosen, saved and searchable, mornye $mornye', (
      tester,
    ) async {
      SharedPreferences.setMockInitialValues({});
      tester.view.physicalSize = const Size(390, 844);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      final container = ProviderContainer(
        overrides: [
          initialSettingsProvider.overrideWithValue(
            const AppSettings(playerCoverStyle: 'fullscreen'),
          ),
        ],
      );
      addTearDown(container.dispose);
      await tester.pumpWidget(
        UncontrolledProviderScope(
          container: container,
          child: MaterialApp(
            theme: mornye
                ? MornyeTheme.build(Brightness.dark)
                : AppTheme.light(),
            localizationsDelegates: AppLocalizations.localizationsDelegates,
            supportedLocales: AppLocalizations.supportedLocales,
            home: const PlaybackSettingsPage(
              section: PlaybackSettingsSection.playerScreen,
            ),
          ),
        ),
      );
      final title = find.text('Cover fade');
      await tester.scrollUntilVisible(
        title,
        200,
        scrollable: find.byType(Scrollable).first,
      );
      // The connected choice lays a label out twice to size its buttons.
      await tester.ensureVisible(find.text('Long').first);
      await tester.pumpAndSettle();
      await tester.tap(find.text('Long').hitTestable().first);
      await tester.pumpAndSettle();
      expect(container.read(settingsProvider).playerCoverFade, 'long');
      final prefs = await SharedPreferences.getInstance();
      final restored = AppSettings.fromJson(
        jsonDecode(prefs.getString('app_settings')!) as Map<String, dynamic>,
      );
      expect(restored.playerCoverFade, 'long');
      final l10n = AppLocalizations.of(tester.element(title));
      expect(
        SettingsSearchCatalog(l10n).playback.where(
          (entry) =>
              entry.title == l10n.playerCoverFade &&
              entry.matches(SettingsSearchQuery('blur')),
        ),
        hasLength(1),
      );
      expect(tester.takeException(), isNull);
    });

    testWidgets('whole cover is off, then switched on, saved and searchable, '
        'mornye $mornye', (tester) async {
      SharedPreferences.setMockInitialValues({});
      tester.view.physicalSize = const Size(390, 844);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      expect(AppSettings.fromJson(const {}).playerCoverWhole, isFalse);
      final container = ProviderContainer(
        overrides: [
          initialSettingsProvider.overrideWithValue(
            const AppSettings(playerCoverStyle: 'fullscreen'),
          ),
        ],
      );
      addTearDown(container.dispose);
      await tester.pumpWidget(
        UncontrolledProviderScope(
          container: container,
          child: MaterialApp(
            theme: mornye
                ? MornyeTheme.build(Brightness.dark)
                : AppTheme.light(),
            localizationsDelegates: AppLocalizations.localizationsDelegates,
            supportedLocales: AppLocalizations.supportedLocales,
            home: const PlaybackSettingsPage(
              section: PlaybackSettingsSection.playerScreen,
            ),
          ),
        ),
      );
      final title = find.text('Whole cover');
      await tester.scrollUntilVisible(
        title,
        200,
        scrollable: find.byType(Scrollable).first,
      );
      await tester.ensureVisible(title);
      await tester.pumpAndSettle();
      await tester.tap(title);
      await tester.pumpAndSettle();
      expect(container.read(settingsProvider).playerCoverWhole, isTrue);
      final prefs = await SharedPreferences.getInstance();
      final restored = AppSettings.fromJson(
        jsonDecode(prefs.getString('app_settings')!) as Map<String, dynamic>,
      );
      expect(restored.playerCoverWhole, isTrue);
      final l10n = AppLocalizations.of(tester.element(title));
      expect(
        SettingsSearchCatalog(l10n).playback.where(
          (entry) =>
              entry.title == l10n.playerCoverWhole &&
              entry.matches(SettingsSearchQuery('crop')),
        ),
        hasLength(1),
      );
      expect(tester.takeException(), isNull);
    });

    testWidgets('moving background is a Mornye switch that is saved and '
        'searchable, mornye $mornye', (tester) async {
      SharedPreferences.setMockInitialValues({});
      tester.view.physicalSize = const Size(390, 844);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      final container = ProviderContainer();
      addTearDown(container.dispose);
      await tester.pumpWidget(
        UncontrolledProviderScope(
          container: container,
          child: MaterialApp(
            theme: mornye
                ? MornyeTheme.build(Brightness.dark)
                : AppTheme.light(),
            localizationsDelegates: AppLocalizations.localizationsDelegates,
            supportedLocales: AppLocalizations.supportedLocales,
            home: const PlaybackSettingsPage(
              section: PlaybackSettingsSection.playerScreen,
            ),
          ),
        ),
      );
      // Its neighbour in the cover group, which both styles show.
      await tester.scrollUntilVisible(
        find.text('Whole cover'),
        200,
        scrollable: find.byType(Scrollable).first,
      );
      final title = find.text('Moving background');
      if (!mornye) {
        expect(title, findsNothing);
        return;
      }
      await tester.ensureVisible(title);
      await tester.pumpAndSettle();
      await tester.tap(title);
      await tester.pumpAndSettle();
      expect(container.read(settingsProvider).playerMovingBackground, isTrue);
      final prefs = await SharedPreferences.getInstance();
      final restored = AppSettings.fromJson(
        jsonDecode(prefs.getString('app_settings')!) as Map<String, dynamic>,
      );
      expect(restored.playerMovingBackground, isTrue);
      final l10n = AppLocalizations.of(tester.element(title));
      expect(
        SettingsSearchCatalog(l10n).playback.where(
          (entry) =>
              entry.title == l10n.playerMovingBackground &&
              entry.matches(SettingsSearchQuery('fluid')),
        ),
        hasLength(1),
      );
      expect(tester.takeException(), isNull);
    });
  }

  test('Cover size is the whole card by default and stays in its range', () {
    expect(const AppSettings().playerCoverSize, 1);
    expect(AppSettings.fromJson(const {}).playerCoverSize, 1);
    expect(AppSettings.fromJson({'playerCoverSize': 0.1}).playerCoverSize, 0.5);
    expect(AppSettings.fromJson({'playerCoverSize': 4}).playerCoverSize, 1);
    expect(AppSettings.fromJson({'playerCoverSize': 'x'}).playerCoverSize, 1);
    final restored = AppSettings.fromJson(
      const AppSettings().copyWith(playerCoverSize: 0.7).toJson(),
    );
    expect(restored.playerCoverSize, 0.7);
    expect(restored.copyWith(locale: 'id').playerCoverSize, 0.7);
  });

  for (final (style, phone) in [
    ('default', true),
    ('fullscreen', true),
    ('fullscreen', false),
  ]) {
    testWidgets('the Cover size slider saves on release and is off for a '
        'full screen cover ($style, ${phone ? 'phone' : 'tablet'})', (
      tester,
    ) async {
      SharedPreferences.setMockInitialValues({});
      tester.view.physicalSize = phone
          ? const Size(390, 844)
          : const Size(1200, 1600);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      final container = ProviderContainer(
        overrides: [
          initialSettingsProvider.overrideWithValue(
            AppSettings(playerCoverStyle: style),
          ),
        ],
      );
      addTearDown(container.dispose);
      await tester.pumpWidget(
        UncontrolledProviderScope(
          container: container,
          child: MaterialApp(
            theme: AppTheme.light(),
            localizationsDelegates: AppLocalizations.localizationsDelegates,
            supportedLocales: AppLocalizations.supportedLocales,
            home: const PlaybackSettingsPage(
              section: PlaybackSettingsSection.playerScreen,
            ),
          ),
        ),
      );
      final slider = find.byKey(const ValueKey('player-cover-size-slider'));
      if (phone && style == 'fullscreen') {
        // A phone hides the size until the card cover is chosen.
        await tester.pumpAndSettle();
        expect(
          find.byKey(
            const ValueKey('player-cover-size-slider'),
            skipOffstage: false,
          ),
          findsNothing,
        );
        return;
      }
      await tester.scrollUntilVisible(
        slider,
        200,
        scrollable: find.byType(Scrollable).first,
      );
      await tester.ensureVisible(slider);
      await tester.pumpAndSettle();
      final row = tester.widget<AppSlider>(slider);
      expect(row.value, 1);
      if (style == 'default') {
        row.onChanged!(0.5);
        await tester.pump();
        expect(container.read(settingsProvider).playerCoverSize, 1);
        row.onChangeEnd!(0.5);
        await tester.pumpAndSettle();
        expect(container.read(settingsProvider).playerCoverSize, 0.5);
      } else {
        expect(row.onChanged, isNull);
        expect(row.onChangeEnd, isNull);
      }
      final l10n = AppLocalizations.of(tester.element(slider));
      expect(
        SettingsSearchCatalog(l10n).playback.where(
          (entry) =>
              entry.title == l10n.playerCoverSize &&
              entry.matches(SettingsSearchQuery('cover')),
        ),
        hasLength(1),
      );
      expect(tester.takeException(), isNull);
    });
  }

  test('fullscreen lyrics accessibility opt-in survives a round trip', () {
    final legacy = AppSettings.fromJson({'autoHideLyricsControls': true});
    expect(
      legacy.shouldAutoHideLyricsControls(accessibleNavigation: false),
      isTrue,
    );
    expect(
      legacy.shouldAutoHideLyricsControls(accessibleNavigation: true),
      isFalse,
    );
    final chosen = legacy.copyWith(
      autoHideLyricsControlsWithAccessibility: true,
    );
    final restored = AppSettings.fromJson(chosen.toJson());
    expect(
      restored.shouldAutoHideLyricsControls(accessibleNavigation: true),
      isTrue,
    );
    expect(
      restored
          .copyWith(autoHideLyricsControls: false)
          .shouldAutoHideLyricsControls(accessibleNavigation: true),
      isFalse,
    );
  });

  testWidgets('landscape artwork is selectable, saved and searchable', (
    tester,
  ) async {
    SharedPreferences.setMockInitialValues({});
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final container = ProviderContainer(
      overrides: [
        initialSettingsProvider.overrideWithValue(const AppSettings()),
      ],
    );
    addTearDown(container.dispose);
    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: MaterialApp(
          theme: AppTheme.light(),
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          home: const PlaybackSettingsPage(
            section: PlaybackSettingsSection.playerScreen,
          ),
        ),
      ),
    );
    final option = find.text('Album art beside lyrics');
    await tester.scrollUntilVisible(
      option,
      200,
      scrollable: find.byType(Scrollable).first,
    );
    await tester.pumpAndSettle();
    await tester.tap(option);
    await tester.pumpAndSettle();
    expect(container.read(settingsProvider).landscapeLyricsArtwork, isTrue);
    final prefs = await SharedPreferences.getInstance();
    final restored = AppSettings.fromJson(
      jsonDecode(prefs.getString('app_settings')!) as Map<String, dynamic>,
    );
    expect(restored.landscapeLyricsArtwork, isTrue);
    final l10n = AppLocalizations.of(tester.element(option));
    expect(
      SettingsSearchCatalog(l10n).playback.where(
        (entry) =>
            entry.title == l10n.landscapeLyricsArtwork &&
            entry.matches(SettingsSearchQuery('landscape lyrics')),
      ),
      hasLength(1),
    );
    expect(tester.takeException(), isNull);
  });

  for (final mornye in [false, true]) {
    testWidgets(
      'automatic fullscreen lyrics is saved and searchable (Mornye: $mornye)',
      (tester) async {
        SharedPreferences.setMockInitialValues({});
        debugDesktopPlatformOverride = false;
        addTearDown(() => debugDesktopPlatformOverride = null);
        tester.view.physicalSize = const Size(390, 844);
        tester.view.devicePixelRatio = 1;
        addTearDown(tester.view.reset);
        final container = ProviderContainer(
          overrides: [
            initialSettingsProvider.overrideWithValue(const AppSettings()),
          ],
        );
        addTearDown(container.dispose);
        await tester.pumpWidget(
          UncontrolledProviderScope(
            container: container,
            child: MaterialApp(
              theme: mornye
                  ? MornyeTheme.build(Brightness.dark)
                  : AppTheme.light(),
              localizationsDelegates: AppLocalizations.localizationsDelegates,
              supportedLocales: AppLocalizations.supportedLocales,
              home: const PlaybackSettingsPage(
                section: PlaybackSettingsSection.playerScreen,
              ),
            ),
          ),
        );
        final option = find.byKey(const ValueKey('auto-hide-lyrics-controls'));
        await tester.scrollUntilVisible(
          option,
          200,
          scrollable: find.byType(Scrollable).first,
        );
        await tester.pumpAndSettle();
        expect(container.read(settingsProvider).autoHideLyricsControls, isTrue);
        await tester.tap(option);
        await tester.pumpAndSettle();
        expect(
          container.read(settingsProvider).autoHideLyricsControls,
          isFalse,
        );
        final prefs = await SharedPreferences.getInstance();
        final restored = AppSettings.fromJson(
          jsonDecode(prefs.getString('app_settings')!) as Map<String, dynamic>,
        );
        expect(restored.autoHideLyricsControls, isFalse);
        // Enabling the option is an explicit choice even if the system only
        // reports accessible navigation later, on the player route.
        await tester.tap(option);
        await tester.pumpAndSettle();
        final chosen = AppSettings.fromJson(
          jsonDecode(prefs.getString('app_settings')!) as Map<String, dynamic>,
        );
        expect(
          chosen.shouldAutoHideLyricsControls(accessibleNavigation: true),
          isTrue,
        );
        final l10n = AppLocalizations.of(tester.element(option));
        expect(
          SettingsSearchCatalog(l10n).playback.where(
            (entry) =>
                entry.title == l10n.autoHideLyricsControls &&
                entry.matches(SettingsSearchQuery('fullscreen lyrics')),
          ),
          hasLength(1),
        );
        expect(tester.takeException(), isNull);
      },
    );
  }

  for (final mornye in [false, true]) {
    testWidgets('fullscreen lyrics switch reflects accessible navigation '
        '(Mornye: $mornye)', (tester) async {
      SharedPreferences.setMockInitialValues({});
      debugDesktopPlatformOverride = false;
      addTearDown(() => debugDesktopPlatformOverride = null);
      tester.view.physicalSize = const Size(390, 844);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      final container = ProviderContainer(
        overrides: [
          initialSettingsProvider.overrideWithValue(const AppSettings()),
        ],
      );
      addTearDown(container.dispose);
      await tester.pumpWidget(
        UncontrolledProviderScope(
          container: container,
          child: MaterialApp(
            theme: mornye
                ? MornyeTheme.build(Brightness.dark)
                : AppTheme.light(),
            localizationsDelegates: AppLocalizations.localizationsDelegates,
            supportedLocales: AppLocalizations.supportedLocales,
            builder: (context, child) => MediaQuery(
              data: MediaQuery.of(context).copyWith(accessibleNavigation: true),
              child: child!,
            ),
            home: const PlaybackSettingsPage(
              section: PlaybackSettingsSection.playerScreen,
            ),
          ),
        ),
      );
      final option = find.byKey(const ValueKey('auto-hide-lyrics-controls'));
      await tester.scrollUntilVisible(
        option,
        200,
        scrollable: find.byType(Scrollable).first,
      );
      await tester.pumpAndSettle();
      expect(tester.widget<SettingsSwitchItem>(option).value, isFalse);
      await tester.tap(option);
      await tester.pumpAndSettle();
      expect(tester.widget<SettingsSwitchItem>(option).value, isTrue);
      final prefs = await SharedPreferences.getInstance();
      AppSettings saved() => AppSettings.fromJson(
        jsonDecode(prefs.getString('app_settings')!) as Map<String, dynamic>,
      );
      expect(
        saved().shouldAutoHideLyricsControls(accessibleNavigation: true),
        isTrue,
      );
      await tester.tap(option);
      await tester.pumpAndSettle();
      expect(tester.widget<SettingsSwitchItem>(option).value, isFalse);
      expect(saved().autoHideLyricsControls, isFalse);
      expect(saved().autoHideLyricsControlsWithAccessibility, isFalse);
      expect(tester.takeException(), isNull);
    });
  }

  testWidgets('full-screen Material cover keeps the entire app bar readable', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1;
    tester.view.padding = const FakeViewPadding(top: 24);
    addTearDown(tester.view.reset);
    const key = ValueKey('backdrop');
    final colors = ColorScheme.fromSeed(
      seedColor: Colors.blue,
    ).copyWith(surface: Colors.white, surfaceContainerHighest: Colors.white);
    await tester.pumpWidget(
      MaterialApp(
        home: RepaintBoundary(
          key: key,
          child: MaterialPlayerBackdrop(
            mediaItem: const MediaItem(id: 'bright-cover', title: 'Track'),
            colorScheme: colors,
            showArtwork: true,
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    final boundary = tester.renderObject<RenderRepaintBoundary>(
      find.byKey(key),
    );
    await tester.runAsync(() async {
      final image = await boundary.toImage();
      try {
        final bytes = (await image.toByteData(
          format: ui.ImageByteFormat.rawRgba,
        ))!;
        double luminanceAt(int y) {
          final offset = (y * image.width + 20) * 4;
          return Color.fromARGB(
            bytes.getUint8(offset + 3),
            bytes.getUint8(offset),
            bytes.getUint8(offset + 1),
            bytes.getUint8(offset + 2),
          ).computeLuminance();
        }

        // The shade is darkest under the status bar, eases out across the
        // app bar, stays light enough not to hide the cover, and is gone
        // below the bar (24 inset + 56 toolbar + 32 fade).
        final top = luminanceAt(2);
        final bar = luminanceAt(52);
        final below = luminanceAt(130);
        expect(top, lessThan(bar));
        expect(bar, lessThan(below));
        expect(top, greaterThan(below * 0.5));
        expect(below, closeTo(luminanceAt(200), 0.01));
      } finally {
        image.dispose();
      }
    });
  });
}
