import 'dart:math' show max, min;

import 'package:cupertino_ui/cupertino_ui.dart' show CupertinoIcons;
import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mornye/l10n/l10n.dart';
import 'package:mornye/theme/app_theme.dart';
import 'package:mornye/theme/mornye_theme.dart';
import 'package:mornye/utils/adaptive_layout.dart';
import 'package:mornye/utils/desktop_platform.dart';
import 'package:mornye/widgets/app_alert_dialog.dart';
import 'package:mornye/widgets/app_bottom_sheet.dart';
import 'package:mornye/widgets/app_icon.dart';
import 'package:mornye/widgets/discard_changes_dialog.dart';
import 'package:mornye/widgets/mornye_chrome.dart';
import 'package:mornye/widgets/settings_group.dart';

// The legacy builders below are the hand-written dialogs and sheets the
// shared helpers replaced, kept here to prove the helpers build the same UI.

Future<bool?> _legacyDiscard(BuildContext context) => showAppDialog<bool>(
  context: context,
  builder: (context) => AppAlertDialog(
    title: Text(context.l10n.dialogDiscardChanges),
    content: Text(context.l10n.dialogUnsavedChanges),
    actions: [
      AppDialogAction(
        isDefault: true,
        onPressed: () => Navigator.pop(context, false),
        child: Text(context.l10n.dialogCancel),
      ),
      AppDialogAction(
        filled: true,
        isDestructive: true,
        onPressed: () => Navigator.pop(context, true),
        child: Text(context.l10n.dialogDiscard),
      ),
    ],
  ),
);

Future<bool?> _legacyOpenSettings(BuildContext context) => showAppDialog<bool>(
  context: context,
  builder: (context) => AppAlertDialog(
    title: Text(context.l10n.setupStorageAccessRequired),
    content: Text(context.l10n.allFilesAccessDeniedMessage),
    actions: [
      AppDialogAction(
        onPressed: () => Navigator.pop(context, false),
        child: Text(context.l10n.dialogCancel),
      ),
      AppDialogAction(
        filled: true,
        isDefault: true,
        onPressed: () => Navigator.pop(context, true),
        child: Text(context.l10n.setupOpenSettings),
      ),
    ],
  ),
);

ThemeData _theme(bool mornye) =>
    mornye ? MornyeTheme.build(Brightness.light) : AppTheme.light();

Future<void> _pumpLauncher(
  WidgetTester tester, {
  required bool mornye,
  required void Function(BuildContext context) onOpen,
}) async {
  await tester.pumpWidget(
    ProviderScope(
      child: MaterialApp(
        theme: _theme(mornye),
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        home: Builder(
          builder: (context) => Scaffold(
            body: Center(
              child: TextButton(
                onPressed: () => onOpen(context),
                child: const Text('Open'),
              ),
            ),
          ),
        ),
      ),
    ),
  );
}

/// What the dialog shows and how its actions are configured and laid out.
List<Object?> _dialogSnapshot(WidgetTester tester) {
  final dialog = tester.widget<AppAlertDialog>(find.byType(AppAlertDialog));
  final actions = find.byType(AppDialogAction);
  return [
    (dialog.title as Text?)?.data,
    (dialog.content as Text?)?.data,
    tester.getRect(find.byType(AppAlertDialog)),
    for (final (index, action)
        in tester.widgetList<AppDialogAction>(actions).indexed)
      (
        (action.child as Text).data,
        action.isDefault,
        action.filled,
        action.isDestructive,
        action.outlined,
        action.style,
        tester.getRect(actions.at(index)),
      ),
    FocusManager.instance.primaryFocus?.debugLabel,
  ];
}

Future<(List<Object?>, Object?)> _runDialog<T>(
  WidgetTester tester, {
  required bool mornye,
  required Future<T> Function(BuildContext context) open,
  required Future<void> Function() close,
}) async {
  Object? result = #pending;
  await _pumpLauncher(
    tester,
    mornye: mornye,
    onOpen: (context) async => result = await open(context),
  );
  await tester.tap(find.text('Open'));
  await tester.pumpAndSettle();
  final snapshot = _dialogSnapshot(tester);
  await close();
  await tester.pumpAndSettle();
  expect(find.byType(AppAlertDialog), findsNothing);
  return (snapshot, result);
}

class _ChoiceCase {
  const _ChoiceCase(this.name, this.alignStart, this.bottomSpacing);

  final String name;
  final bool alignStart;
  final double bottomSpacing;
}

const _choices = [
  AppChoice('a', Icons.audiotrack, 'Alpha', subtitle: 'First'),
  AppChoice('b', Icons.graphic_eq, 'Beta'),
  AppChoice('c', Icons.album_outlined, 'Gamma', subtitle: 'Third'),
];

/// The per-site sheet the helper replaced, with that site's alignment and
/// trailing gap.
void _legacySheet(
  BuildContext context,
  _ChoiceCase shape,
  String selected,
  ValueChanged<String> onSelected,
) {
  showAppScrollableBottomSheet<void>(
    context: context,
    title: 'Pick',
    subtitle: 'One of three',
    builder: (sheetContext, controller) => SingleChildScrollView(
      controller: controller,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: shape.alignStart
            ? CrossAxisAlignment.start
            : CrossAxisAlignment.center,
        children: [
          AppSheetOptions(
            children: [
              for (final choice in _choices)
                AppSheetOption.choice(
                  leading: AppIcon(choice.icon),
                  title: Text(choice.title),
                  subtitle: choice.subtitle == null
                      ? null
                      : Text(choice.subtitle!),
                  selected: selected == choice.value,
                  onTap: () {
                    onSelected(choice.value);
                    Navigator.pop(sheetContext);
                  },
                ),
            ],
          ),
          if (shape.bottomSpacing > 0) SizedBox(height: shape.bottomSpacing),
        ],
      ),
    ),
  );
}

List<Object?> _sheetSnapshot(WidgetTester tester) {
  final options = find.byType(AppSheetOption);
  return [
    tester.getRect(find.byType(AppScrollableSheet)),
    tester.getRect(find.byType(SingleChildScrollView)),
    for (final (index, option)
        in tester.widgetList<AppSheetOption>(options).indexed)
      (
        (option.title as Text).data,
        (option.subtitle as Text?)?.data,
        (option.leading! as AppIcon).icon,
        option.selected,
        tester.getRect(options.at(index)),
      ),
  ];
}

void main() {
  for (final mornye in [false, true]) {
    final style = mornye ? 'Mornye' : 'Material';

    group('showAppConfirmDialog ($style)', () {
      for (final (name, legacy, helper) in [
        (
          'discard changes',
          _legacyDiscard,
          (BuildContext context) => showDiscardChangesDialog(context),
        ),
        (
          'open settings',
          _legacyOpenSettings,
          (BuildContext context) => showAppConfirmDialog(
            context,
            title: context.l10n.setupStorageAccessRequired,
            message: context.l10n.allFilesAccessDeniedMessage,
            confirmLabel: context.l10n.setupOpenSettings,
            confirmIsDefault: true,
          ),
        ),
      ]) {
        testWidgets('$name matches the hand-written dialog', (tester) async {
          // Mornye lists the filled confirm action first.
          Finder action({required bool filled}) => find.byWidgetPredicate(
            (widget) => widget is AppDialogAction && widget.filled == filled,
          );
          final closes = <String, Future<void> Function()>{
            'confirm': () => tester.tap(action(filled: true)),
            'cancel': () => tester.tap(action(filled: false)),
            'barrier': () => tester.tapAt(const Offset(4, 4)),
          };
          for (final MapEntry(key: how, value: close) in closes.entries) {
            final (before, legacyResult) = await _runDialog(
              tester,
              mornye: mornye,
              open: legacy,
              close: close,
            );
            final (after, helperResult) = await _runDialog(
              tester,
              mornye: mornye,
              open: helper,
              close: close,
            );
            expect(after, before, reason: how);
            // Callers only acted on true; the helper reports null as false.
            expect(helperResult, legacyResult == true, reason: how);
          }
          expect(tester.takeException(), isNull);
        });
      }

      for (final flags in [
        (destructive: true, filled: true, cancel: true, confirm: false),
        (destructive: false, filled: true, cancel: false, confirm: true),
        (destructive: false, filled: false, cancel: false, confirm: false),
        (destructive: true, filled: false, cancel: false, confirm: true),
      ]) {
        testWidgets('maps $flags onto the two actions', (tester) async {
          final errorStyle = FilledButton.styleFrom(
            backgroundColor: Colors.red,
          );
          await _pumpLauncher(
            tester,
            mornye: mornye,
            onOpen: (context) => showAppConfirmDialog(
              context,
              title: 'Title',
              content: const Text('Body'),
              confirmLabel: 'Go',
              cancelLabel: 'Back',
              destructive: flags.destructive,
              filled: flags.filled,
              cancelIsDefault: flags.cancel,
              confirmIsDefault: flags.confirm,
              confirmStyle: errorStyle,
            ),
          );
          await tester.tap(find.text('Open'));
          await tester.pumpAndSettle();
          final actions = {
            for (final action in tester.widgetList<AppDialogAction>(
              find.byType(AppDialogAction),
            ))
              (action.child as Text).data: action,
          };
          expect(actions.keys.toSet(), {'Back', 'Go'});
          final cancel = actions['Back']!;
          final confirm = actions['Go']!;
          expect(
            (cancel.isDefault, cancel.filled, cancel.isDestructive),
            (flags.cancel, false, false),
          );
          expect(cancel.style, isNull);
          expect(
            (confirm.isDefault, confirm.filled, confirm.isDestructive),
            (flags.confirm, flags.filled, flags.destructive),
          );
          expect(confirm.style, errorStyle);
          expect(find.text('Body'), findsOneWidget);
        });
      }

      for (final filled in [true, false]) {
        testWidgets('errorConfirm follows the dialog theme (filled=$filled)', (
          tester,
        ) async {
          final base = _theme(mornye);
          final theme = ValueNotifier(base);
          addTearDown(theme.dispose);
          await tester.pumpWidget(
            ProviderScope(
              child: ValueListenableBuilder(
                valueListenable: theme,
                builder: (context, data, _) => MaterialApp(
                  theme: data,
                  localizationsDelegates:
                      AppLocalizations.localizationsDelegates,
                  supportedLocales: AppLocalizations.supportedLocales,
                  home: Builder(
                    builder: (context) => Scaffold(
                      body: TextButton(
                        onPressed: () => showAppConfirmDialog(
                          context,
                          title: 'Title',
                          confirmLabel: 'Go',
                          filled: filled,
                          errorConfirm: true,
                        ),
                        child: const Text('Open'),
                      ),
                    ),
                  ),
                ),
              ),
            ),
          );
          await tester.tap(find.text('Open'));
          await tester.pumpAndSettle();
          Color? errorColor() {
            final style = tester
                .widget<AppDialogAction>(
                  find.widgetWithText(AppDialogAction, 'Go'),
                )
                .style!;
            return (filled ? style.backgroundColor : style.foregroundColor)
                ?.resolve(const {});
          }

          expect(errorColor(), base.colorScheme.error);
          const changed = Color(0xFF00AA00);
          theme.value = base.copyWith(
            colorScheme: base.colorScheme.copyWith(error: changed),
          );
          await tester.pumpAndSettle();
          expect(errorColor(), changed);
        });
      }

      testWidgets('barrierDismissible false keeps the dialog open', (
        tester,
      ) async {
        bool? result;
        await _pumpLauncher(
          tester,
          mornye: mornye,
          onOpen: (context) async => result = await showAppConfirmDialog(
            context,
            title: 'Title',
            confirmLabel: 'Go',
            barrierDismissible: false,
          ),
        );
        await tester.tap(find.text('Open'));
        await tester.pumpAndSettle();
        await tester.tapAt(const Offset(4, 4));
        await tester.pumpAndSettle();
        expect(find.byType(AppAlertDialog), findsOneWidget);
        await tester.tap(find.text('Go'));
        await tester.pumpAndSettle();
        expect(result, isTrue);
      });
    });

    group('showAppChoiceSheet ($style)', () {
      for (final shape in const [
        _ChoiceCase('centered rows, 8 gap', false, 8),
        _ChoiceCase('start rows, 16 gap', true, 16),
        _ChoiceCase('start rows, no gap', true, 0),
      ]) {
        testWidgets('${shape.name} matches the hand-written sheet', (
          tester,
        ) async {
          Future<(List<Object?>, String?)> run(bool useHelper) async {
            String? picked;
            await _pumpLauncher(
              tester,
              mornye: mornye,
              onOpen: (context) => useHelper
                  ? showAppChoiceSheet(
                      context: context,
                      title: 'Pick',
                      subtitle: 'One of three',
                      selected: 'b',
                      choices: _choices,
                      bottomSpacing: shape.bottomSpacing,
                      onSelected: (value) => picked = value,
                    )
                  : _legacySheet(
                      context,
                      shape,
                      'b',
                      (value) => picked = value,
                    ),
            );
            await tester.tap(find.text('Open'));
            await tester.pumpAndSettle();
            final snapshot = _sheetSnapshot(tester);
            await tester.tap(find.text('Gamma'));
            await tester.pumpAndSettle();
            expect(find.byType(AppSheetOption), findsNothing);
            return (snapshot, picked);
          }

          final legacy = await run(false);
          final helper = await run(true);
          expect(helper.$1, legacy.$1);
          expect(helper.$2, 'c');
          expect(legacy.$2, 'c');
          expect(tester.takeException(), isNull);
        });
      }
    });

    testWidgets('settings groups keep their insets ($style)', (tester) async {
      for (final width in [390.0, 1400.0]) {
        tester.view.physicalSize = Size(width, 900);
        tester.view.devicePixelRatio = 1;
        addTearDown(tester.view.reset);
        for (final reduceMotion in [false, true]) {
          for (final glass in [false, true]) {
            for (final rows in <List<Widget>>[
              [const SettingsItem(title: 'Row')],
              [const SizedBox(width: double.infinity, height: 40)],
            ]) {
              for (final margin in [null, const EdgeInsets.all(10)]) {
                await tester.pumpWidget(
                  ProviderScope(
                    child: MaterialApp(
                      theme: _theme(mornye),
                      home: MediaQuery(
                        data: MediaQueryData(
                          size: Size(width, 900),
                          disableAnimations: reduceMotion,
                        ),
                        child: Scaffold(
                          body: Align(
                            alignment: Alignment.topLeft,
                            child: SettingsGroup(
                              key: const ValueKey('group'),
                              glass: glass,
                              margin: margin,
                              children: rows,
                            ),
                          ),
                        ),
                      ),
                    ),
                  ),
                );
                final outer = tester.getRect(
                  find.byKey(const ValueKey('group')),
                );
                final inset =
                    margin ??
                    EdgeInsets.symmetric(
                      horizontal: settingsHorizontalInset(
                        tester.element(find.byKey(const ValueKey('group'))),
                        width,
                      ),
                      vertical: 4,
                    );
                final surface = find
                    .descendant(
                      of: find.byKey(const ValueKey('group')),
                      matching: find.byWidgetPredicate(
                        (widget) =>
                            widget is Padding && widget.padding == inset,
                      ),
                    )
                    .first;
                expect(tester.getRect(surface), outer);
                expect(outer.width, width);
              }
            }
          }
        }
      }
      expect(tester.takeException(), isNull);
    });

    testWidgets('desktop groups line up with page-wide cards ($style)', (
      tester,
    ) async {
      debugDesktopPlatformOverride = true;
      addTearDown(() => debugDesktopPlatformOverride = null);
      // A laptop's full screen, and a window past the desktop reading width.
      for (final (width, edge) in [
        (1100.0, 16.0),
        (2400.0, mornye ? 416.0 : 576.0),
      ]) {
        tester.view.physicalSize = Size(width, 900);
        tester.view.devicePixelRatio = 1;
        addTearDown(tester.view.reset);
        await tester.pumpWidget(
          ProviderScope(
            child: MaterialApp(
              theme: _theme(mornye),
              home: Scaffold(
                body: Builder(
                  builder: (context) => Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Padding(
                        padding: EdgeInsets.symmetric(
                          horizontal: 16 + wideListInset(context),
                        ),
                        child: const SizedBox(
                          key: ValueKey('card'),
                          width: double.infinity,
                          height: 40,
                        ),
                      ),
                      const SettingsGroup(
                        key: ValueKey('group'),
                        children: [SettingsItem(title: 'Page')],
                      ),
                      // A sheet-sized box keeps the plain edge.
                      const SizedBox(
                        width: 560,
                        child: SettingsGroup(
                          children: [SettingsItem(title: 'Sheet')],
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
        );
        final card = tester.getRect(find.byKey(const ValueKey('card')));
        Rect row(String title) => tester.getRect(
          find.ancestor(
            of: find.text(title),
            matching: find.byType(SettingsItem),
          ),
        );
        expect(card.left, edge);
        expect(row('Page').left, card.left);
        expect(row('Page').right, card.right);
        expect(row('Sheet').left, 16);
      }
      expect(tester.takeException(), isNull);
    });
  }

  testWidgets('Mornye glass groups skip the backdrop pass', (tester) async {
    await tester.pumpWidget(
      ProviderScope(
        child: MaterialApp(
          theme: MornyeTheme.build(Brightness.dark),
          home: const Scaffold(
            body: Column(
              children: [
                MornyeGlassPanel(
                  key: ValueKey('panel'),
                  child: SizedBox(width: 200, height: 40),
                ),
                SettingsGroup(
                  glass: true,
                  children: [SettingsItem(title: 'Row')],
                ),
              ],
            ),
          ),
        ),
      ),
    );
    await tester.pump();
    Color? fillOf(Finder glass) => tester
        .widgetList<DecoratedBox>(
          find.descendant(of: glass, matching: find.byType(DecoratedBox)),
        )
        .map((box) => box.decoration)
        .whereType<BoxDecoration>()
        .firstWhere((decoration) => decoration.color != null)
        .color;

    final group = find.descendant(
      of: find.byType(SettingsGroup),
      matching: find.byType(MornyeGlass),
    );
    final glass = tester.widget<MornyeGlass>(group);
    expect(glass.samplesBackdrop, isFalse);
    expect(
      find.descendant(
        of: find.byType(SettingsGroup),
        matching: find.byType(BackdropFilter),
      ),
      findsNothing,
    );
    expect(find.text('Row'), findsOneWidget);
    // Same tint as the default panel, without filtering the flat page.
    final panelGlass = find.descendant(
      of: find.byKey(const ValueKey('panel')),
      matching: find.byType(MornyeGlass),
    );
    expect(fillOf(group), isNotNull);
    expect(fillOf(group)!.a, lessThan(1));
    final panel = tester.widget<MornyeGlass>(panelGlass);
    expect(
      (glass.radius, glass.strongTint, glass.tintOpacity, glass.tintColor),
      (panel.radius, panel.strongTint, panel.tintOpacity, panel.tintColor),
    );
    expect(tester.takeException(), isNull);
  });

  test('settingsSectionSlivers pairs a header with its group', () {
    final rows = <Widget>[const SettingsItem(title: 'Row')];
    final slivers = settingsSectionSlivers(
      title: 'Section',
      connected: true,
      glass: true,
      children: rows,
    );
    expect(slivers, hasLength(2));
    final header = (slivers[0] as SliverToBoxAdapter).child!;
    final group = (slivers[1] as SliverToBoxAdapter).child! as SettingsGroup;
    expect((header as SettingsSectionHeader).title, 'Section');
    expect((group.connected, group.glass, group.margin), (true, true, null));
    expect(group.children, same(rows));
    final plain = settingsSectionSlivers(title: 'Section', children: const []);
    final plainGroup = (plain[1] as SliverToBoxAdapter).child! as SettingsGroup;
    expect((plainGroup.connected, plainGroup.glass), (null, false));
  });

  for (final mornye in [false, true]) {
    testWidgets('an action row has no page arrow, a page row keeps one '
        '(Mornye: $mornye)', (tester) async {
      await tester.pumpWidget(
        MaterialApp(
          theme: mornye ? MornyeTheme.build(Brightness.dark) : AppTheme.dark(),
          home: Scaffold(
            body: SettingsGroup(
              children: [
                SettingsItem(
                  key: const ValueKey('page'),
                  icon: Icons.tune,
                  title: 'Opens a page',
                  onTap: () {},
                ),
                SettingsItem(
                  key: const ValueKey('action'),
                  icon: Icons.copy,
                  title: 'Acts at once',
                  showChevron: false,
                  onTap: () {},
                ),
              ],
            ),
          ),
        ),
      );
      Finder arrow(String key) => find.descendant(
        of: find.byKey(ValueKey(key)),
        matching: find.byWidgetPredicate(
          (widget) =>
              widget is AppIcon &&
              (widget.icon == Icons.chevron_right ||
                  widget.icon == CupertinoIcons.forward),
        ),
      );
      expect(arrow('page'), findsOneWidget);
      expect(arrow('action'), findsNothing);
    });
  }

  testWidgets('Material section labels take the accent on a phone and stay '
      'neutral on a computer', (tester) async {
    for (final desktop in [false, true]) {
      debugDesktopPlatformOverride = desktop;
      addTearDown(() => debugDesktopPlatformOverride = null);
      await tester.pumpWidget(
        MaterialApp(
          key: ValueKey(desktop),
          theme: AppTheme.dark(),
          home: const Scaffold(body: SettingsSectionHeader(title: 'Section')),
        ),
      );
      final scheme = Theme.of(tester.element(find.text('Section'))).colorScheme;
      final style = tester.widget<Text>(find.text('Section')).style!;
      expect(
        style.color,
        desktop ? scheme.onSurfaceVariant : scheme.primary,
        reason: 'desktop: $desktop',
      );
      expect(style.fontWeight, FontWeight.w700);
    }
  });

  testWidgets('a phone keeps a segmented row note small, as a row note', (
    tester,
  ) async {
    Future<TextStyle?> note(Size size) async {
      tester.view.physicalSize = size;
      tester.view.devicePixelRatio = 1;
      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.dark(),
          home: Scaffold(
            body: SettingsSegmentedRow(
              icon: Icons.tab,
              title: 'Startup tab',
              description: 'Opens first',
              labels: const {'home': 'Home', 'library': 'Library'},
              selected: 'home',
              onChanged: (_) {},
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      return tester.widget<Text>(find.text('Opens first')).style;
    }

    addTearDown(tester.view.reset);
    final phone = await note(const Size(400, 800));
    final textTheme = Theme.of(
      tester.element(find.text('Opens first')),
    ).textTheme;
    expect(phone?.fontSize, textTheme.bodySmall?.fontSize);
    final wide = await note(const Size(1000, 800));
    expect(wide?.fontSize, textTheme.bodyMedium?.fontSize);
  });

  testWidgets('a section label can leave its side inset to the caller', (
    tester,
  ) async {
    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.dark(),
        home: const Scaffold(
          body: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              SettingsSectionHeader(title: 'Inset'),
              SettingsSectionHeader(title: 'Flush', horizontalInset: false),
            ],
          ),
        ),
      ),
    );
    // A page's label starts on the row text; the flush one at the edge,
    // with the same space above and below.
    expect(tester.getTopLeft(find.text('Inset')).dx, 32);
    expect(tester.getTopLeft(find.text('Flush')).dx, 0);
    expect(
      tester.getSize(find.byType(SettingsSectionHeader).last).height,
      tester.getSize(find.byType(SettingsSectionHeader).first).height,
    );
  });

  testWidgets('a dark phone page group sits one quiet step above the page, '
      'a sheet group one step above the sheet', (tester) async {
    tester.view.physicalSize = const Size(400, 800);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    late Color page;
    late Color sheet;
    late ColorScheme scheme;
    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.dark(),
        home: Builder(
          builder: (context) {
            scheme = Theme.of(context).colorScheme;
            page = settingsGroupColor(context);
            return SettingsGroupOnSheet(
              child: Builder(
                builder: (context) {
                  sheet = settingsGroupColor(context);
                  return const SizedBox();
                },
              ),
            );
          },
        ),
      ),
    );
    expect(
      page,
      Color.alphaBlend(Colors.white.withValues(alpha: 0.05), scheme.surface),
    );
    // The sheet is surfaceContainerLow, so its groups take the tier above.
    expect(sheet, scheme.surfaceContainerHigh);
  });

  testWidgets('a phone sheet group stands one step off the sheet whatever '
      'colour the caller passes and whatever scheme is in scope', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(400, 800);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    ColorScheme cover(Brightness brightness, {bool amoled = false}) {
      final scheme = ColorScheme.fromSeed(
        seedColor: const Color(0xFF808080),
        brightness: brightness,
        dynamicSchemeVariant: DynamicSchemeVariant.monochrome,
      );
      return amoled
          ? scheme.copyWith(
              surface: Colors.black,
              surfaceContainerLowest: Colors.black,
            )
          : scheme;
    }

    final cases = <String, (ThemeData, ColorScheme?)>{
      'app dark': (AppTheme.dark(), null),
      'app light': (AppTheme.light(), null),
      'gray cover dark': (AppTheme.dark(), cover(Brightness.dark)),
      'gray cover light': (AppTheme.light(), cover(Brightness.light)),
      'gray cover amoled': (
        AppTheme.dark(),
        cover(Brightness.dark, amoled: true),
      ),
    };
    for (final MapEntry(key: name, value: (theme, scheme)) in cases.entries) {
      await tester.pumpWidget(
        MaterialApp(
          theme: theme,
          home: Builder(
            builder: (context) => Theme(
              data: scheme == null
                  ? Theme.of(context)
                  : Theme.of(context).copyWith(colorScheme: scheme),
              child: Builder(
                builder: (context) => Scaffold(
                  body: TextButton(
                    // The player passes its own tier, as here.
                    onPressed: () => showAppBottomSheet<void>(
                      context: context,
                      backgroundColor: Theme.of(
                        context,
                      ).colorScheme.surfaceContainerHigh,
                      builder: (_) => const SettingsGroup(
                        children: [
                          SettingsItem(title: 'First'),
                          SettingsItem(title: 'Second'),
                        ],
                      ),
                    ),
                    child: const Text('Open'),
                  ),
                ),
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.text('Open'));
      await tester.pumpAndSettle();

      final sheet = tester.widget<BottomSheet>(find.byType(BottomSheet));
      final group = tester
          .widgetList<Material>(
            find.descendant(
              of: find.byType(SettingsGroup),
              matching: find.byType(Material),
            ),
          )
          .map((material) => material.color)
          .firstWhere((color) => color != null && color.a > 0)!;
      final sheetColor = sheet.backgroundColor!;
      final dark = theme.brightness == Brightness.dark;
      expect(group, isNot(sheetColor), reason: name);
      // The group sits away from the page in the same direction every time:
      // lighter on a dark sheet, darker on a light one, by a visible step.
      final lighter = group.computeLuminance() > sheetColor.computeLuminance();
      expect(lighter, dark, reason: name);
      final high = max(group.computeLuminance(), sheetColor.computeLuminance());
      final low = min(group.computeLuminance(), sheetColor.computeLuminance());
      expect((high + 0.05) / (low + 0.05), greaterThan(1.08), reason: name);
      // A fresh app for the next case, without this one's open sheet.
      await tester.pumpWidget(const SizedBox());
    }
  });
}
