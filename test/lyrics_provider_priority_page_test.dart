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
import 'package:mornye/utils/desktop_platform.dart';
import 'package:mornye/widgets/app_icon_button.dart';
import 'package:mornye/widgets/app_switch.dart';
import 'package:mornye/widgets/mornye_chrome.dart';
import 'package:mornye/widgets/reorderable_priority_item.dart';
import 'package:mornye/widgets/settings_form.dart';
import 'package:mornye/widgets/settings_group.dart';

class _Extensions extends ExtensionNotifier {
  @override
  ExtensionState build() => const ExtensionState();
}

class _OffExtension extends ExtensionNotifier {
  @override
  ExtensionState build() => const ExtensionState(
    extensions: [
      Extension(
        id: 'Example',
        name: 'example',
        displayName: 'Example Lyrics',
        version: '1.0.0',
        description: '',
        enabled: false,
        status: 'loaded',
        hasLyricsProvider: true,
      ),
    ],
  );
}

void main() {
  testWidgets('a switched-off extension keeps its name in the order', (
    tester,
  ) async {
    SharedPreferences.setMockInitialValues({});
    tester.view.physicalSize = const Size(430, 2600);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          initialSettingsProvider.overrideWithValue(
            const AppSettings(lyricsProviders: ['lrclib', 'extension:example']),
          ),
          extensionProvider.overrideWith(_OffExtension.new),
        ],
        child: MaterialApp(
          theme: AppTheme.light(),
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          home: const LyricsProviderPriorityPage(),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('Example Lyrics'), findsOneWidget);
    expect(find.text('extension:example'), findsNothing);
  });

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
      expect(find.text('Paxsenix'), findsOneWidget);
      expect(find.text(l10n.lyricsProviderPaxsenixDesc), findsOneWidget);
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
      // Material's note starts under the page title, Mornye's over the rows'
      // text.
      expect(
        tester
            .getTopLeft(
              find.text(AppLocalizations.of(page).lyricsProvidersDescription),
            )
            .dx,
        mornye ? 32 : 24,
      );
      expect(tester.takeException(), isNull);
    });
  }

  testWidgets('Mornye: a swipe over the order scrolls, a held row moves', (
    tester,
  ) async {
    SharedPreferences.setMockInitialValues({});
    tester.view.physicalSize = const Size(393, 600);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          initialSettingsProvider.overrideWithValue(
            const AppSettings(lyricsProviders: ['lrclib', 'genius', 'kugou']),
          ),
          extensionProvider.overrideWith(_Extensions.new),
        ],
        child: MaterialApp(
          theme: MornyeTheme.build(Brightness.light),
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          home: const LyricsProviderPriorityPage(),
        ),
      ),
    );
    await tester.pumpAndSettle();
    double top(String name) => tester.getTopLeft(find.text(name)).dy;
    // One group: no numbers, rows without a gap, a line between them.
    expect(find.text('1'), findsNothing);
    final rows = find.byType(PriorityGroupRow);
    expect(tester.getRect(rows.at(1)).top, tester.getRect(rows.first).bottom);
    final before = top('LRCLIB');
    await tester.drag(find.text('LRCLIB'), const Offset(0, -60));
    await tester.pumpAndSettle();
    expect(top('LRCLIB'), lessThan(before));
    expect(top('LRCLIB'), lessThan(top('Genius')));

    final hold = await tester.startGesture(
      tester.getCenter(find.text('LRCLIB')),
    );
    await tester.pump(const Duration(milliseconds: 700));
    for (var i = 0; i < 10; i++) {
      await hold.moveBy(const Offset(0, 10));
      await tester.pump(const Duration(milliseconds: 16));
    }
    // The held row stands off its group on a shadow, in the group's fill.
    final lift = find.byType(PriorityGroupLift);
    final held = tester
        .widgetList<DecoratedBox>(
          find.descendant(of: lift, matching: find.byType(DecoratedBox)),
        )
        .map((box) => box.decoration)
        .whereType<BoxDecoration>()
        .firstWhere((box) => box.boxShadow != null);
    expect(held.boxShadow!.single.color.a, greaterThan(0.1));
    expect(
      held.color!.withValues(alpha: 1),
      Theme.of(tester.element(rows.first)).colorScheme.surfaceContainer,
    );
    await hold.up();
    await tester.pumpAndSettle();
    expect(lift, findsNothing);
    expect(top('LRCLIB'), greaterThan(top('Genius')));
  });

  for (final desktop in [false, true]) {
    testWidgets('Material: a ${desktop ? 'computer' : 'tablet'} priority page '
        'looks like the other settings pages', (tester) async {
      SharedPreferences.setMockInitialValues({});
      debugDesktopPlatformOverride = desktop;
      addTearDown(() => debugDesktopPlatformOverride = null);
      tester.view.physicalSize = const Size(1280, 2600);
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
            theme: AppTheme.light(),
            locale: const Locale('en'),
            localizationsDelegates: AppLocalizations.localizationsDelegates,
            supportedLocales: AppLocalizations.supportedLocales,
            home: const LyricsProviderPriorityPage(),
          ),
        ),
      );
      await tester.pumpAndSettle();
      final page = tester.element(find.byType(LyricsProviderPriorityPage));
      final l10n = AppLocalizations.of(page);
      final back = tester.widget<AppIconButton>(
        find.byWidgetPredicate(
          (widget) =>
              widget is AppIconButton &&
              widget.tooltip ==
                  MaterialLocalizations.of(page).backButtonTooltip,
        ),
      );
      expect(
        back.style?.backgroundColor?.resolve({}),
        Theme.of(page).colorScheme.surfaceContainerHighest,
      );
      // Enabled and turned-off rows both take the settings group fill.
      final fills = {
        for (final name in ['LRCLIB', 'Paxsenix'])
          tester
              .widget<Material>(
                find
                    .ancestor(
                      of: find.text(name),
                      matching: find.byType(Material),
                    )
                    .first,
              )
              .color,
      };
      expect(fills, {settingsGroupColor(page)});
      // The note starts under the title, the info card on the rows' edge.
      final row = tester.getTopLeft(
        find
            .ancestor(of: find.text('LRCLIB'), matching: find.byType(Material))
            .first,
      );
      expect(
        tester.getTopLeft(find.text(l10n.lyricsProvidersDescription)).dx,
        row.dx + 8,
      );
      await tester.scrollUntilVisible(find.byType(SettingsInfoCard), 400);
      expect(
        tester
            .getTopLeft(
              find
                  .descendant(
                    of: find.byType(SettingsInfoCard),
                    matching: find.byType(DecoratedBox),
                  )
                  .first,
            )
            .dx,
        row.dx,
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
