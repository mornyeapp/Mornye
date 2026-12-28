import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_3_expressive/material_3_expressive.dart';
import 'package:mornye/l10n/app_localizations.dart';
import 'package:mornye/models/theme_settings.dart';
import 'package:mornye/providers/theme_provider.dart';
import 'package:mornye/theme/app_theme.dart';
import 'package:mornye/theme/dynamic_color_wrapper.dart';
import 'package:mornye/theme/mornye_theme.dart';
import 'package:mornye/utils/desktop_platform.dart';
import 'package:mornye/widgets/desktop/context_menu.dart';
import 'package:mornye/widgets/selection_action_button.dart';
import 'package:mornye/widgets/settings_group.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'support/app_icon_finder.dart';

double _contrast(Color first, Color second) {
  final a = first.computeLuminance();
  final b = second.computeLuminance();
  return a > b ? (a + 0.05) / (b + 0.05) : (b + 0.05) / (a + 0.05);
}

Widget _host(Widget child, {ThemeData? theme, bool reduceMotion = false}) {
  return MaterialApp(
    theme: theme ?? AppTheme.light(),
    localizationsDelegates: AppLocalizations.localizationsDelegates,
    supportedLocales: AppLocalizations.supportedLocales,
    builder: (context, child) => MediaQuery(
      data: MediaQuery.of(context).copyWith(disableAnimations: reduceMotion),
      child: child!,
    ),
    home: Scaffold(body: child),
  );
}

/// The group fill as a widget below [theme] sees it.
Future<Color> _groupColor(WidgetTester tester, ThemeData theme) async {
  late Color color;
  await tester.pumpWidget(
    _host(
      Builder(
        builder: (context) {
          color = settingsGroupColor(context);
          return const SizedBox();
        },
      ),
      theme: theme,
    ),
  );
  // MaterialApp animates between themes; read the settled one.
  await tester.pumpAndSettle();
  return color;
}

BorderRadius? _radiusOf(ShapeBorder? shape) =>
    shape is RoundedRectangleBorder ? shape.borderRadius as BorderRadius : null;

void main() {
  test('both Material themes opt into the official Expressive controls', () {
    for (final theme in [AppTheme.light(), AppTheme.dark(isAmoled: true)]) {
      expect([
        theme.filledButtonTheme.variant,
        theme.outlinedButtonTheme.variant,
        theme.elevatedButtonTheme.variant,
        theme.textButtonTheme.variant,
        theme.iconButtonTheme.variant,
        theme.floatingActionButtonTheme.variant,
      ], everyElement(StyleVariant.material3Expressive));
    }
  });

  group('settingsGroupColor', () {
    testWidgets('Material groups keep the 5.2.1 neutral fill', (tester) async {
      for (final theme in [AppTheme.light(), AppTheme.dark()]) {
        final scheme = theme.colorScheme;
        final color = await _groupColor(tester, theme);
        final expected = Color.alphaBlend(
          scheme.brightness == Brightness.dark
              ? Colors.white.withValues(alpha: 0.08)
              : Colors.black.withValues(alpha: 0.04),
          scheme.surface,
        );
        expect(color, expected, reason: '${scheme.brightness}');
        expect(color, isNot(scheme.surface));
      }
    });

    testWidgets('Mornye keeps its grouped surface', (tester) async {
      final theme = MornyeTheme.build(Brightness.light);
      expect(
        await _groupColor(tester, theme),
        theme.colorScheme.surfaceContainer,
      );
    });

    testWidgets('AMOLED groups and menus stay apart from the black page', (
      tester,
    ) async {
      const settings = ThemeSettings(
        themeMode: ThemeMode.dark,
        useDynamicColor: false,
        useAmoled: true,
        style: AppThemeStyle.material,
      );
      SharedPreferences.setMockInitialValues({
        kThemeModeKey: 'dark',
        kUseDynamicColorKey: false,
        kUseAmoledKey: true,
        kThemeStyleKey: 'material',
      });
      late ThemeData theme;
      late Color group;
      await tester.pumpWidget(
        ProviderScope(
          overrides: [initialThemeSettingsProvider.overrideWithValue(settings)],
          child: DynamicColorWrapper(
            builder: (light, dark, mode) => MaterialApp(
              theme: light,
              darkTheme: dark,
              themeMode: mode,
              home: Builder(
                builder: (context) {
                  theme = Theme.of(context);
                  group = settingsGroupColor(context);
                  return const SizedBox();
                },
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      final scheme = theme.colorScheme;
      expect(scheme.brightness, Brightness.dark);
      expect(scheme.surface, Colors.black);
      expect(theme.scaffoldBackgroundColor, Colors.black);
      expect(
        group,
        Color.alphaBlend(Colors.white.withValues(alpha: 0.08), Colors.black),
      );
      // At least as far from black as the old blended group fill (#141414).
      expect(
        _contrast(group, Colors.black),
        greaterThanOrEqualTo(_contrast(const Color(0xFF141414), Colors.black)),
      );
      // Package menus sit on the low tier, and shadows do not show on black.
      expect(
        _contrast(scheme.surfaceContainerLow, Colors.black),
        greaterThan(1.1),
      );
      final ladder = [
        scheme.surfaceContainerLowest,
        scheme.surfaceContainerLow,
        scheme.surfaceContainer,
        scheme.surfaceContainerHigh,
        scheme.surfaceContainerHighest,
      ];
      expect(ladder.first, Colors.black);
      for (var i = 1; i < ladder.length; i++) {
        expect(
          _contrast(ladder[i], ladder[i - 1]),
          greaterThan(1.03),
          reason: 'tier $i must stay above tier ${i - 1}',
        );
        expect(
          ladder[i].computeLuminance(),
          greaterThan(ladder[i - 1].computeLuminance()),
        );
      }
      expect(theme.popupMenuTheme.color, scheme.surfaceContainerHigh);
      expect(theme.navigationBarTheme.backgroundColor, scheme.surfaceContainer);
    });

    testWidgets('a reduced motion Material card keeps the 5.2.1 outline', (
      tester,
    ) async {
      await tester.pumpWidget(
        _host(
          SettingsGroup(
            children: [
              SettingsItem(title: 'Field', onTap: () {}),
              const SizedBox(height: 12),
            ],
          ),
          reduceMotion: true,
        ),
      );
      final scheme = AppTheme.light().colorScheme;
      final card = tester.widget<Container>(
        find
            .descendant(
              of: find.byType(SettingsGroup),
              matching: find.byWidgetPredicate(
                (widget) =>
                    widget is Container && widget.decoration is BoxDecoration,
              ),
            )
            .first,
      );
      final decoration = card.decoration! as BoxDecoration;
      expect(
        decoration.color,
        Color.alphaBlend(Colors.black.withValues(alpha: 0.04), scheme.surface),
      );
      expect(
        decoration.border,
        Border.all(color: scheme.outlineVariant.withValues(alpha: 0.5)),
      );
    });
  });

  group('menus', () {
    test('theme menus take the M3 Expressive menu shape on the high tier', () {
      const expressive = M3EMenuTheme.defaults;
      for (final theme in [AppTheme.light(), AppTheme.dark()]) {
        final scheme = theme.colorScheme;
        final container = BorderRadius.circular(expressive.containerRadius);

        expect(theme.popupMenuTheme.color, scheme.surfaceContainerHigh);
        expect(_radiusOf(theme.popupMenuTheme.shape), container);

        final style = theme.menuTheme.style!;
        expect(style.backgroundColor!.resolve({}), scheme.surfaceContainerHigh);
        expect(style.elevation!.resolve({}), theme.popupMenuTheme.elevation);
        expect(_radiusOf(style.shape!.resolve({})), container);
        expect(
          style.padding!.resolve({}),
          EdgeInsets.all(expressive.stateLayerInset),
        );

        final item = theme.menuButtonTheme.style!.shape!.resolve({});
        expect(_radiusOf(item), BorderRadius.circular(expressive.itemRadius));
      }
    });

    // A phone opens these rows as a sheet, so only a tablet has this menu.
    testWidgets('the instant context menu wears the skin and selected fill '
        'on a tablet', (tester) async {
      addTearDown(tester.view.reset);
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = const Size(1280, 800);
      await tester.pumpWidget(
        _host(
          Builder(
            builder: (context) => TextButton(
              onPressed: () => showContextMenu(
                context,
                position: const Offset(100, 100),
                groups: [
                  [
                    ContextMenuAction(
                      icon: Icons.favorite_border,
                      label: 'Favorite',
                      checked: true,
                      onSelected: () {},
                    ),
                    ContextMenuAction(
                      icon: Icons.queue_music,
                      label: 'Add to queue',
                      onSelected: () {},
                    ),
                  ],
                  [
                    ContextMenuAction(
                      icon: Icons.delete_outline,
                      label: 'Delete',
                      destructive: true,
                      onSelected: () {},
                    ),
                  ],
                ],
              ),
              child: const Text('Open'),
            ),
          ),
          // Reduced motion keeps the MenuAnchor menu; otherwise right-click
          // opens the M3E popup, whose rows and panel are not Material fills.
          reduceMotion: true,
        ),
      );
      await tester.tap(find.text('Open'));
      await tester.pumpAndSettle();

      final scheme = AppTheme.light().colorScheme;
      List<Material> materialsAbove(String label) => tester
          .widgetList<Material>(
            find.ancestor(
              of: find.text(label),
              matching: find.byType(Material),
            ),
          )
          .toList();

      // A tablet or a computer takes the tonal selected container and an
      // edge around the panel.
      final selected = scheme.secondaryContainer;
      final onSelected = scheme.onSecondaryContainer;
      final checked = materialsAbove('Favorite');
      expect(checked.first.color, selected);
      expect(
        DefaultTextStyle.of(tester.element(find.text('Favorite'))).style.color,
        onSelected,
      );
      expect(findAppIcon(Icons.check), findsOneWidget);

      final plain = materialsAbove('Add to queue');
      expect(plain.first.color, isNot(selected));
      expect(_radiusOf(plain.first.shape), BorderRadius.circular(12));
      expect(_radiusOf(checked.first.shape), BorderRadius.circular(12));
      final panel = plain.firstWhere(
        (material) => material.color == scheme.surfaceContainerHigh,
      );
      expect(_radiusOf(panel.shape), BorderRadius.circular(16));
      expect(
        (panel.shape! as RoundedRectangleBorder).side,
        BorderSide(color: scheme.outlineVariant),
      );

      expect(
        tester.widget<Text>(find.text('Delete')).style?.color,
        scheme.error,
      );
      expect(
        tester.getTopLeft(find.text('Delete')).dy,
        greaterThan(tester.getTopLeft(find.text('Add to queue')).dy),
      );
      expect(find.byType(Divider), findsOneWidget);
    });

    testWidgets('a menu keeps its groups on one surface, with a divider', (
      tester,
    ) async {
      ContextMenuAction action(String label) => ContextMenuAction(
        icon: Icons.queue_music,
        label: label,
        onSelected: () {},
      );
      await tester.pumpWidget(
        _host(
          Builder(
            builder: (context) => TextButton(
              onPressed: () => showContextMenu(
                context,
                position: const Offset(100, 100),
                groups: [
                  [action('Save offline'), action('Export')],
                  [action('Edit order')],
                ],
              ),
              child: const Text('Open'),
            ),
          ),
        ),
      );
      await tester.tap(find.text('Open'));
      await tester.pumpAndSettle();

      // The package draws a divider only inside a surface, between its rows.
      final divider = tester.getCenter(find.byType(M3EMenuDividerWidget)).dy;
      expect(divider, greaterThan(tester.getCenter(find.text('Export')).dy));
      expect(divider, lessThan(tester.getCenter(find.text('Edit order')).dy));
    });
  });

  group('chips', () {
    test('are quiet pills that take the selected container when chosen', () {
      const selected = {WidgetState.selected};
      for (final theme in [AppTheme.light(), AppTheme.dark()]) {
        final scheme = theme.colorScheme;
        final chips = theme.chipTheme;
        expect(chips.shape, isA<StadiumBorder>());
        expect(chips.side, BorderSide.none);
        expect(chips.showCheckmark, isFalse);
        expect(chips.color!.resolve({}), scheme.surfaceContainerLow);
        expect(chips.color!.resolve(selected), scheme.secondaryContainer);
        final label = chips.labelStyle!.color!;
        expect(
          WidgetStateProperty.resolveAs<Color>(label, {}),
          scheme.onSurfaceVariant,
        );
        expect(
          WidgetStateProperty.resolveAs<Color>(label, selected),
          scheme.onSecondaryContainer,
        );
        expect(chips.labelStyle!.fontFamily, AppTheme.bundledFontFamily);
      }
    });

    testWidgets('a chip is about 36dp tall inside a 48dp target', (
      tester,
    ) async {
      await tester.pumpWidget(
        _host(
          ChoiceChip(
            label: const Text('Albums'),
            selected: true,
            onSelected: (_) {},
          ),
          theme: AppTheme.dark().copyWith(
            materialTapTargetSize: MaterialTapTargetSize.shrinkWrap,
          ),
        ),
      );
      final height = tester.getSize(find.byType(ChoiceChip)).height;
      expect(height, inInclusiveRange(34, 38));
    });
  });

  group('settings fills', () {
    Widget fills() => Column(
      children: [
        for (final tone in SettingsInfoTone.values)
          SettingsInfoCard(key: ValueKey(tone), tone: tone, message: tone.name),
        SettingsChoiceChip(label: 'Off', isSelected: false, onTap: () {}),
      ],
    );

    Color? cardFill(WidgetTester tester, SettingsInfoTone tone) {
      final box = tester.widget<DecoratedBox>(
        find
            .descendant(
              of: find.byKey(ValueKey(tone)),
              matching: find.byType(DecoratedBox),
            )
            .first,
      );
      return (box.decoration as BoxDecoration).color;
    }

    testWidgets('Material info cards and chips use solid container tiers', (
      tester,
    ) async {
      for (final theme in [AppTheme.light(), AppTheme.dark()]) {
        final scheme = theme.colorScheme;
        await tester.pumpWidget(_host(fills(), theme: theme));
        await tester.pumpAndSettle();

        expect(
          cardFill(tester, SettingsInfoTone.neutral),
          scheme.surfaceContainerHigh,
        );
        expect(
          cardFill(tester, SettingsInfoTone.warning),
          scheme.tertiaryContainer,
        );
        expect(cardFill(tester, SettingsInfoTone.error), scheme.errorContainer);

        // The chip's own fill sits inside the surface its press gives on.
        final chip = tester.widget<Material>(
          find
              .descendant(
                of: find.byType(SettingsChoiceChip),
                matching: find.byType(Material),
              )
              .last,
        );
        expect(chip.color, scheme.surfaceContainerHigh);
      }
    });

    testWidgets('a phone note takes the fill of the groups around it', (
      tester,
    ) async {
      addTearDown(tester.view.reset);
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = const Size(400, 800);
      for (final theme in [AppTheme.light(), AppTheme.dark()]) {
        final group = await _groupColor(tester, theme);
        await tester.pumpWidget(_host(fills(), theme: theme));
        await tester.pumpAndSettle();
        expect(cardFill(tester, SettingsInfoTone.neutral), group);
        // A warning or an error keeps its own container.
        expect(
          cardFill(tester, SettingsInfoTone.warning),
          theme.colorScheme.tertiaryContainer,
        );
      }
    });

    testWidgets('a chosen settings chip takes the primary container on a '
        'phone and on a tablet', (tester) async {
      addTearDown(tester.view.reset);
      tester.view.devicePixelRatio = 1;
      for (final size in [const Size(400, 800), const Size(900, 1200)]) {
        tester.view.physicalSize = size;
        final theme = AppTheme.dark();
        final scheme = theme.colorScheme;
        await tester.pumpWidget(
          _host(
            SettingsChoiceChip(
              label: 'Auto',
              icon: Icons.auto_awesome,
              isSelected: true,
              onTap: () {},
            ),
            theme: theme,
          ),
        );
        await tester.pumpAndSettle();
        // The press helper's ink surface is see-through; the fill is the
        // chip's own Material.
        final chip = tester
            .widgetList<Material>(
              find.descendant(
                of: find.byType(SettingsChoiceChip),
                matching: find.byType(Material),
              ),
            )
            .singleWhere(
              (material) => material.type != MaterialType.transparency,
            );
        final label = tester.widget<Text>(find.text('Auto')).style;
        expect(chip.color, scheme.primaryContainer, reason: '$size');
        expect(label?.color, scheme.onPrimaryContainer, reason: '$size');
        expect(
          _contrast(chip.color!, label!.color!),
          greaterThanOrEqualTo(4.5),
        );
      }
    });

    testWidgets('Mornye info cards keep their soft fills on a computer', (
      tester,
    ) async {
      debugDesktopPlatformOverride = true;
      addTearDown(() => debugDesktopPlatformOverride = null);
      final theme = MornyeTheme.build(Brightness.light);
      final scheme = theme.colorScheme;
      await tester.pumpWidget(_host(fills(), theme: theme));

      expect(
        cardFill(tester, SettingsInfoTone.error),
        scheme.errorContainer.withValues(alpha: 0.6),
      );
      expect(
        cardFill(tester, SettingsInfoTone.neutral),
        scheme.surfaceContainerHighest.withValues(alpha: 0.5),
      );
    });

    testWidgets('a Mornye phone writes notes plainly and warnings as a row', (
      tester,
    ) async {
      final theme = MornyeTheme.build(Brightness.light);
      await tester.pumpWidget(_host(fills(), theme: theme));
      Finder group(SettingsInfoTone tone) => find.descendant(
        of: find.byWidgetPredicate(
          (widget) => widget is SettingsInfoCard && widget.tone == tone,
        ),
        matching: find.byType(SettingsGroup),
      );

      expect(group(SettingsInfoTone.neutral), findsNothing);
      expect(group(SettingsInfoTone.warning), findsOneWidget);
      expect(group(SettingsInfoTone.error), findsOneWidget);
      expect(
        cardFill(tester, SettingsInfoTone.error),
        settingsGroupColor(tester.element(group(SettingsInfoTone.error))),
      );
    });
  });

  group('component text styles', () {
    // A component given its own style takes nothing from the text theme.
    List<TextStyle?> styles(ThemeData theme) => [
      theme.appBarTheme.titleTextStyle,
      theme.snackBarTheme.contentTextStyle,
      theme.tabBarTheme.labelStyle,
    ];

    test('name the bundled, an imported or no family', () {
      for (final theme in [AppTheme.light(), AppTheme.dark()]) {
        for (final style in styles(theme)) {
          expect(style?.fontFamily, AppTheme.bundledFontFamily);
        }
        // Title roles carry the brand roundness, as in the text theme.
        expect(theme.appBarTheme.titleTextStyle?.fontVariations, [
          const FontVariation('ROND', AppTheme.brandRoundness),
        ]);
        expect(theme.snackBarTheme.contentTextStyle?.fontVariations, isNull);
      }
      for (final style in styles(AppTheme.dark(fontFamily: 'Imported'))) {
        expect(style?.fontFamily, 'Imported');
        expect(style?.fontVariations, isNull);
      }
      for (final style in styles(AppTheme.light(useSystemFont: true))) {
        expect(style?.fontFamily, isNull);
      }
    });

    testWidgets('an app bar title and a selection action show the app font', (
      tester,
    ) async {
      final theme = AppTheme.dark();
      await tester.pumpWidget(
        MaterialApp(
          theme: theme,
          home: Scaffold(
            appBar: AppBar(title: const Text('Title')),
            body: SelectionActionButton(
              icon: Icons.add,
              label: 'Action',
              onPressed: () {},
              colorScheme: theme.colorScheme,
            ),
          ),
        ),
      );

      String? family(String text) => tester
          .widget<RichText>(
            find.descendant(
              of: find.text(text),
              matching: find.byType(RichText),
            ),
          )
          .text
          .style
          ?.fontFamily;
      expect(family('Title'), AppTheme.bundledFontFamily);
      expect(family('Action'), AppTheme.bundledFontFamily);
    });
  });
}
