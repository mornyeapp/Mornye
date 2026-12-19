import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:mornye/l10n/l10n.dart';
import 'package:mornye/models/settings.dart';
import 'package:mornye/providers/extension_provider.dart';
import 'package:mornye/providers/settings_provider.dart';
import 'package:mornye/screens/settings/lyrics_provider_priority_page.dart';
import 'package:mornye/theme/app_theme.dart';
import 'package:mornye/theme/mornye_theme.dart';
import 'package:mornye/widgets/app_icon_button.dart';
import 'package:mornye/widgets/app_switch.dart';
import 'package:mornye/widgets/mornye_chrome.dart';
import 'package:mornye/widgets/settings_form.dart';

class _Extensions extends ExtensionNotifier {
  @override
  ExtensionState build() => const ExtensionState();
}

void main() {
  for (final mornye in [false, true]) {
    testWidgets('built-in lyrics sources are not called extension providers '
        '(Mornye: $mornye)', (tester) async {
      SharedPreferences.setMockInitialValues({});
      tester.view.physicalSize = const Size(430, 2600);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            initialSettingsProvider.overrideWithValue(const AppSettings()),
            extensionProvider.overrideWith(_Extensions.new),
          ],
          child: MaterialApp(
            theme: mornye
                ? MornyeTheme.build(Brightness.dark)
                : AppTheme.light(),
            locale: const Locale('en'),
            localizationsDelegates: AppLocalizations.localizationsDelegates,
            supportedLocales: AppLocalizations.supportedLocales,
            home: const LyricsProviderPriorityPage(),
          ),
        ),
      );
      await tester.pumpAndSettle();
      final l10n = AppLocalizations.of(
        tester.element(find.byType(LyricsProviderPriorityPage)),
      );

      expect(find.text(l10n.lyricsProviderExtensionDesc), findsNothing);
      expect(
        find.text(l10n.lyricsProviderLineSyncedDirectDesc),
        findsOneWidget,
      );
      expect(find.text(l10n.lyricsProviderPlainDirectDesc), findsOneWidget);
      expect(find.text(l10n.lyricsProviderBuiltInProxyDesc), findsNWidgets(3));
      expect(tester.takeException(), isNull);
    });

    testWidgets('the last source stays on with the style\'s message '
        '(Mornye: $mornye)', (tester) async {
      SharedPreferences.setMockInitialValues({});
      tester.view.physicalSize = const Size(430, 2600);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            initialSettingsProvider.overrideWithValue(
              const AppSettings(lyricsProviders: ['lrclib']),
            ),
            extensionProvider.overrideWith(_Extensions.new),
          ],
          child: MaterialApp(
            theme: mornye
                ? MornyeTheme.build(Brightness.dark)
                : AppTheme.light(),
            locale: const Locale('en'),
            localizationsDelegates: AppLocalizations.localizationsDelegates,
            supportedLocales: AppLocalizations.supportedLocales,
            home: const LyricsProviderPriorityPage(),
          ),
        ),
      );
      await tester.pumpAndSettle();
      final l10n = AppLocalizations.of(
        tester.element(find.byType(LyricsProviderPriorityPage)),
      );

      await tester.tap(find.byType(AppSwitch).first);
      await tester.pump();
      expect(find.text(l10n.lyricsProvidersAtLeastOne), findsOneWidget);
      // Mornye shows its glass message, not a Material snack bar.
      expect(
        find.ancestor(
          of: find.text(l10n.lyricsProvidersAtLeastOne),
          matching: find.byType(MornyeGlassPanel),
        ),
        mornye ? findsOneWidget : findsNothing,
      );
      expect(tester.takeException(), isNull);
    });
  }

  for (final mornye in [false, true]) {
    testWidgets('a phone priority page shows its style\'s back button and '
        'note edge (Mornye: $mornye)', (tester) async {
      SharedPreferences.setMockInitialValues({});
      tester.view.physicalSize = const Size(430, 2600);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            initialSettingsProvider.overrideWithValue(const AppSettings()),
            extensionProvider.overrideWith(_Extensions.new),
          ],
          child: MaterialApp(
            theme: mornye
                ? MornyeTheme.build(Brightness.dark)
                : AppTheme.light(),
            locale: const Locale('en'),
            localizationsDelegates: AppLocalizations.localizationsDelegates,
            supportedLocales: AppLocalizations.supportedLocales,
            home: const LyricsProviderPriorityPage(),
          ),
        ),
      );
      await tester.pumpAndSettle();
      final page = tester.element(find.byType(LyricsProviderPriorityPage));
      final back = tester.widget<AppIconButton>(
        find.byWidgetPredicate(
          (widget) =>
              widget is AppIconButton &&
              widget.tooltip ==
                  MaterialLocalizations.of(page).backButtonTooltip,
        ),
      );
      // Material's round tonal button, as on the other settings pages.
      expect(
        back.style?.backgroundColor?.resolve({}),
        mornye ? isNull : Theme.of(page).colorScheme.surfaceContainerHighest,
      );
      // Material's note starts under the page title.
      expect(
        tester
            .getTopLeft(
              find.text(AppLocalizations.of(page).lyricsProvidersDescription),
            )
            .dx,
        mornye ? 16 : 24,
      );
      expect(tester.takeException(), isNull);
    });
  }

  testWidgets('the desktop form lists sources as numbered checkboxes', (
    tester,
  ) async {
    SharedPreferences.setMockInitialValues({});
    tester.view.physicalSize = const Size(1100, 2000);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          initialSettingsProvider.overrideWithValue(
            const AppSettings(lyricsProviders: ['lrclib', 'genius']),
          ),
          extensionProvider.overrideWith(_Extensions.new),
        ],
        child: MaterialApp(
          theme: MornyeTheme.build(Brightness.dark),
          locale: const Locale('en'),
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          home: const MornyeSettingsForm(child: LyricsProviderPriorityPage()),
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.byType(AppSwitch), findsNothing);
    expect(find.byType(SettingsFormCheckRow), findsWidgets);
    // The enabled sources are numbered in their order.
    expect(
      tester.getCenter(find.text('1')).dy,
      lessThan(tester.getCenter(find.text('2')).dy),
    );
    expect(find.byType(SettingsFormPushButton), findsNothing);

    await tester.tap(find.text('Kugou'));
    await tester.pumpAndSettle();
    expect(find.text('3'), findsOneWidget);
    await tester.tap(find.widgetWithText(SettingsFormPushButton, 'Save'));
    await tester.pumpAndSettle();
    final container = ProviderScope.containerOf(
      tester.element(find.byType(LyricsProviderPriorityPage)),
    );
    expect(container.read(settingsProvider).lyricsProviders, [
      'lrclib',
      'genius',
      'kugou',
    ]);
  });
}
