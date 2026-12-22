import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mornye/l10n/app_localizations.dart';
import 'package:mornye/models/settings.dart';
import 'package:mornye/providers/settings_provider.dart';
import 'package:mornye/screens/settings/keyboard_shortcuts_page.dart';
import 'package:mornye/services/linux_global_shortcuts.dart';
import 'package:mornye/theme/app_theme.dart';
import 'package:mornye/theme/mornye_theme.dart';
import 'package:mornye/utils/desktop_platform.dart';
import 'package:mornye/widgets/desktop/desktop_commands.dart';
import 'package:mornye/widgets/settings_group.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'support/scroll_rebuilds.dart';

class _Settings extends SettingsNotifier {
  @override
  AppSettings build() => const AppSettings();
}

class _ExternalSettings extends SettingsNotifier {
  @override
  AppSettings build() => const AppSettings(playerMode: 'external');
}

void main() {
  test('Wayland suggestions use XDG modifiers and key names', () {
    expect(
      LinuxGlobalShortcuts.trigger(
        const SingleActivator(
          LogicalKeyboardKey.arrowLeft,
          control: true,
          alt: true,
        ),
      ),
      'CTRL+ALT+Left',
    );
    expect(
      LinuxGlobalShortcuts.trigger(
        const SingleActivator(LogicalKeyboardKey.keyL, shift: true, meta: true),
      ),
      'SHIFT+LOGO+l',
    );
  });

  testWidgets('shortcut controls stay built on scroll and follow pane width', (
    tester,
  ) async {
    debugDesktopPlatformOverride = true;
    addTearDown(() => debugDesktopPlatformOverride = null);
    tester.view.physicalSize = const Size(1600, 600);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      ProviderScope(
        overrides: [settingsProvider.overrideWith(_Settings.new)],
        child: MaterialApp(
          theme: AppTheme.light(),
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          home: const KeyboardShortcutsPage(platform: TargetPlatform.windows),
        ),
      ),
    );
    await tester.pumpAndSettle();
    final choice = find.byType(SettingsSegmentedChoice<bool>);
    await expectStableWidgetsWhileScrolling(tester, [choice]);

    final left = tester.getTopLeft(choice).dx;
    tester.view.physicalSize = const Size(800, 600);
    await tester.pump();
    expect(tester.getTopLeft(choice).dx, lessThan(left));
  });

  testWidgets('record, clear, restore and reset a local binding', (
    tester,
  ) async {
    SharedPreferences.setMockInitialValues({});
    final prefs = await SharedPreferences.getInstance();
    tester.view.physicalSize = const Size(1200, 2800);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    addTearDown(() async {
      await prefs.clear();
      desktopBindings.restore(prefs);
    });
    await tester.pumpWidget(
      ProviderScope(
        overrides: [settingsProvider.overrideWith(_Settings.new)],
        child: MaterialApp(
          theme: MornyeTheme.build(Brightness.light),
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          home: const KeyboardShortcutsPage(platform: TargetPlatform.windows),
        ),
      ),
    );
    await tester.pumpAndSettle();
    Future<void> tap(String text) async {
      await tester.tap(find.text(text));
      await tester.pumpAndSettle();
    }

    await tap('Play/Pause');
    await tester.sendKeyEvent(LogicalKeyboardKey.f7);
    await tester.pumpAndSettle();
    await tap('Save');
    const action = DesktopCommand.playPause;
    expect(desktopCommandShortcut(action)?.trigger, LogicalKeyboardKey.f7);
    expect(desktopBindings.recording, isFalse);
    await tap('Play/Pause');
    await tap('Clear');
    expect(desktopCommandShortcut(action), isNull);
    desktopBindings.restore(prefs);
    expect(desktopCommandShortcut(action), isNull);
    await tester.pumpAndSettle();
    await tap('Play/Pause');
    await tap('Reset');
    expect(desktopCommandShortcut(action)?.trigger, LogicalKeyboardKey.space);
    await tap('Global hotkeys');
    expect(
      find.text('Unassigned'),
      findsNWidgets(desktopPlayerCommands.length),
    );
    await tap('Play/Pause');
    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await tester.pumpAndSettle();
    expect(desktopBindings.recording, isFalse);
    expect(desktopBindings.globalKey(action), isNull);
  });

  for (final mornye in [false, true]) {
    testWidgets('Tab reaches the buttons of the recorder ($mornye)', (
      tester,
    ) async {
      debugDesktopPlatformOverride = true;
      addTearDown(() => debugDesktopPlatformOverride = null);
      SharedPreferences.setMockInitialValues({});
      final prefs = await SharedPreferences.getInstance();
      tester.view.physicalSize = const Size(1200, 2800);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      addTearDown(() async {
        await prefs.clear();
        desktopBindings.restore(prefs);
      });
      await tester.pumpWidget(
        ProviderScope(
          overrides: [settingsProvider.overrideWith(_Settings.new)],
          child: MaterialApp(
            theme: mornye
                ? MornyeTheme.build(Brightness.light)
                : AppTheme.light(),
            localizationsDelegates: AppLocalizations.localizationsDelegates,
            supportedLocales: AppLocalizations.supportedLocales,
            home: const KeyboardShortcutsPage(platform: TargetPlatform.windows),
          ),
        ),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.text('Play/Pause'));
      await tester.pumpAndSettle();
      bool onClear() {
        final focus = FocusManager.instance.primaryFocus?.context;
        if (focus == null) return false;
        final texts = find.descendant(
          of: find.byElementPredicate((e) => e == focus),
          matching: find.byType(Text),
        );
        return texts.evaluate().length == 1 &&
            tester.widget<Text>(texts).data == 'Clear';
      }

      for (var i = 0; i < 6 && !onClear(); i++) {
        await tester.sendKeyEvent(LogicalKeyboardKey.tab);
        await tester.pump();
      }
      expect(onClear(), isTrue);
      await tester.sendKeyEvent(LogicalKeyboardKey.space);
      await tester.pumpAndSettle();
      expect(find.text('Clear'), findsNothing);
      expect(desktopCommandShortcut(DesktopCommand.playPause), isNull);
    });
  }

  testWidgets('another app leaves out the keys of the player', (tester) async {
    tester.view.physicalSize = const Size(1200, 3000);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      ProviderScope(
        overrides: [settingsProvider.overrideWith(_ExternalSettings.new)],
        child: MaterialApp(
          theme: AppTheme.light(),
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          home: const KeyboardShortcutsPage(platform: TargetPlatform.macOS),
        ),
      ),
    );
    await tester.pumpAndSettle();
    final l10n = AppLocalizations.of(
      tester.element(find.byType(KeyboardShortcutsPage)),
    );

    expect(find.text(l10n.desktopMenuPlayPause), findsNothing);
    expect(find.text(l10n.desktopMenuControls), findsNothing);
    expect(find.text(l10n.nowPlayingUpNext), findsNothing);
    expect(find.text(l10n.desktopMenuMiniPlayer), findsNothing);
    expect(find.text(l10n.desktopShortcutToggleSidebar), findsOneWidget);
    expect(find.text(l10n.openAudioFiles), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  for (final mornye in [false, true]) {
    for (final platform in [TargetPlatform.macOS, TargetPlatform.windows]) {
      final style = mornye ? 'Mornye' : 'Material';
      testWidgets('$style lists every ${platform.name} shortcut', (
        tester,
      ) async {
        tester.view.physicalSize = const Size(1200, 3000);
        tester.view.devicePixelRatio = 1;
        addTearDown(tester.view.reset);
        await tester.pumpWidget(
          ProviderScope(
            overrides: [settingsProvider.overrideWith(_Settings.new)],
            child: MaterialApp(
              theme: mornye
                  ? MornyeTheme.build(Brightness.light)
                  : AppTheme.light(),
              localizationsDelegates: AppLocalizations.localizationsDelegates,
              supportedLocales: AppLocalizations.supportedLocales,
              home: KeyboardShortcutsPage(platform: platform),
            ),
          ),
        );
        await tester.pumpAndSettle();

        final shown = tester
            .widgetList<Text>(find.byType(Text))
            .map((text) => text.data ?? '')
            .join('\n');
        final destinations = desktopDestinationTabs(
          showStore: const AppSettings().showExtensionStore,
          showRadio: const AppSettings().showsRadioTab,
        ).length;
        // The Mornye sidebar always shows, so nothing toggles it.
        final sidebar = desktopCommandShortcut(
          DesktopCommand.toggleSidebar,
          platform,
        );
        expect(
          find.text('Show or hide sidebar'),
          mornye ? findsNothing : findsOneWidget,
        );
        final bound = desktopShortcutBindings(platform).keys;
        for (final activator in bound.cast<SingleActivator>()) {
          if (mornye && activator == sidebar) continue;
          // Unused destination numbers have no page to describe.
          final number = int.tryParse(activator.trigger.keyLabel);
          if (number != null && number > destinations) continue;
          expect(
            shown,
            contains(desktopShortcutLabel(activator, platform)),
            reason: '${activator.trigger.keyLabel} is not listed',
          );
        }
        expect(find.text('Play/Pause'), findsOneWidget);
        expect(
          find.text(
            desktopShortcutLabel(
              desktopCommandShortcut(DesktopCommand.settings, platform)!,
              platform,
            ),
          ),
          findsNothing,
          reason: 'Settings lists its command and destination in one row',
        );
        expect(tester.takeException(), isNull);
      });
    }
  }
}
