import 'package:flutter/foundation.dart';
import 'package:flutter/rendering.dart' show RenderParagraph, RenderSliver;
import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_3_expressive/material_3_expressive.dart';
import 'package:mornye/l10n/l10n.dart';
import 'package:mornye/theme/app_theme.dart';
import 'package:mornye/theme/mornye_theme.dart';
import 'package:mornye/widgets/app_alert_dialog.dart';
import 'package:mornye/widgets/app_checkbox.dart';
import 'package:mornye/widgets/app_choice_chip.dart';
import 'package:mornye/widgets/app_content_card.dart';
import 'package:mornye/widgets/app_menu_button.dart';
import 'package:mornye/widgets/app_text_field.dart';
import 'package:mornye/widgets/app_bottom_sheet.dart';
import 'package:mornye/widgets/desktop/context_menu.dart';
import 'package:mornye/widgets/settings_group.dart';

import 'support/painted_objects.dart';
import 'support/tooltip_finder.dart';

Widget _host(Widget child, {ThemeData? theme, bool reduceMotion = false}) =>
    ProviderScope(
      child: MaterialApp(
        theme: theme ?? AppTheme.light(),
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        builder: (context, child) => MediaQuery(
          data: MediaQuery.of(
            context,
          ).copyWith(disableAnimations: reduceMotion),
          child: child!,
        ),
        home: Scaffold(
          body: Center(child: SizedBox(width: 360, child: child)),
        ),
      ),
    );

void _usePhoneView(WidgetTester tester) {
  tester.view.physicalSize = const Size(400, 800);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
}

AppMenuButton<String> _menu({
  ValueChanged<String>? onSelected,
  bool fieldPicker = false,
}) => AppMenuButton(
  icon: const Icon(Icons.more_vert),
  tooltip: 'Options',
  fieldPicker: fieldPicker,
  items: const [AppMenuItem(value: 'choose', label: 'Choose item')],
  onSelected: onSelected ?? (_) {},
);

void main() {
  testWidgets('a row opens and closes the room of its footer', (tester) async {
    _usePhoneView(tester);
    double height() => tester.getSize(find.byType(SettingsItem)).height;
    Future<void> show({required bool footer, ThemeData? theme}) =>
        tester.pumpWidget(
          _host(
            SettingsItem(
              title: 'Scan',
              showChevron: false,
              footer: footer ? const SizedBox(height: 4) : null,
            ),
            theme: theme,
          ),
        );
    await show(footer: false);
    final plain = height();
    for (final footer in [true, false, true]) {
      await show(footer: footer);
      final from = height();
      expect(from, footer ? plain : plain + 12);
      final seen = <double>[];
      for (var i = 0; i < 12; i++) {
        await tester.pump(const Duration(milliseconds: 16));
        seen.add(height());
      }
      expect(seen.any((at) => at > plain && at < plain + 12), isTrue);
      await tester.pumpAndSettle();
      expect(height(), footer ? plain + 12 : plain);
    }
  });

  testWidgets('a hosted row of a menu button asks in the menu itself', (
    tester,
  ) async {
    _usePhoneView(tester);
    final done = <String>[];
    await tester.pumpWidget(
      _host(
        Builder(
          builder: (context) => AppMenuButton<String>(
            icon: const Icon(Icons.more_vert),
            tooltip: 'Options',
            items: const [
              AppMenuItem(value: 'clear', label: 'Clear', kind: MenuKind.asks),
              AppMenuItem(value: 'share', label: 'Share'),
            ],
            onSelected: (value) async {
              if (value == 'clear' &&
                  !await showAppConfirmDialog(
                    context,
                    title: 'Clear it all?',
                    confirmLabel: 'Clear now',
                  )) {
                return;
              }
              done.add(value);
            },
          ),
        ),
      ),
    );
    final sheets = find.byType(BottomSheet, skipOffstage: false);
    await tester.tap(findByTooltip('Options'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Clear'));
    await tester.pumpAndSettle();
    expect(find.text('Clear it all?'), findsOneWidget);
    expect(sheets, findsOneWidget);

    // Cancel leads to the rows, where another one closes the menu and runs.
    await tester.tap(find.text('Cancel'));
    await tester.pumpAndSettle();
    expect(find.text('Clear it all?'), findsNothing);
    expect(done, isEmpty);
    await tester.tap(find.text('Share'));
    await tester.pumpAndSettle();
    expect(sheets, findsNothing);
    expect(done, ['share']);

    await tester.tap(findByTooltip('Options'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Clear'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Clear now'));
    await tester.pumpAndSettle();
    expect(sheets, findsNothing);
    expect(done, ['share', 'clear']);
  });

  testWidgets('a scrolled Mornye settings group keeps its rows painted', (
    tester,
  ) async {
    _usePhoneView(tester);
    await tester.pumpWidget(
      _host(
        CustomScrollView(
          slivers: [
            for (var group = 0; group < 6; group++)
              SliverToBoxAdapter(
                child: SettingsGroup(
                  children: [
                    for (var row = 0; row < 4; row++)
                      SettingsItem(title: 'Row $group $row', onTap: () {}),
                  ],
                ),
              ),
          ],
        ),
        theme: MornyeTheme.build(Brightness.light),
      ),
    );
    final page = tester.state<ScrollableState>(find.byType(Scrollable));
    // A short step, so no further group comes into view.
    page.position.jumpTo(10);
    await tester.pump();
    final painted = await paintedObjects(() async {
      page.position.jumpTo(11);
      await tester.pump();
    });
    expect(painted.whereType<RenderSliver>(), isNotEmpty);
    expect(painted.whereType<RenderParagraph>(), isEmpty);
  });

  testWidgets('provider menu anchors fit their icon and dropdown arrow', (
    tester,
  ) async {
    await tester.pumpWidget(
      _host(
        AppMenuButton<String>(
          icon: const Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(Icons.search, size: 20),
              SizedBox(width: 2),
              Icon(Icons.arrow_drop_down, size: 16),
            ],
          ),
          tooltip: 'Provider',
          items: const [AppMenuItem(value: 'one', label: 'Provider one')],
          onSelected: (_) {},
        ),
      ),
    );
    expect(tester.takeException(), isNull);
    await tester.tap(findByTooltip('Provider'));
    await tester.pumpAndSettle();
    expect(find.text('Provider one', findRichText: true), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('popup retains the anchor theme above a nested navigator', (
    tester,
  ) async {
    final localTheme = AppTheme.dark().copyWith(
      colorScheme: AppTheme.dark().colorScheme.copyWith(
        primary: const Color(0xff95ed72),
      ),
    );
    await tester.pumpWidget(
      _host(
        Theme(
          data: localTheme,
          child: Navigator(
            onGenerateRoute: (_) => MaterialPageRoute<void>(
              builder: (_) => Scaffold(body: Center(child: _menu())),
            ),
          ),
        ),
      ),
    );
    await tester.tap(findByTooltip('Options'));
    await tester.pumpAndSettle();
    final popup = find.byWidgetPredicate(
      (widget) => widget is M3EMenuPopup<Object>,
    );
    expect(popup, findsOneWidget);
    final colors = M3ETheme.of(tester.element(popup)).colorScheme;
    expect(colors.brightness, Brightness.dark);
    expect(colors.primary, localTheme.colorScheme.primary);
    expect(tester.takeException(), isNull);
  });

  testWidgets('a long popup shows one scrollbar on a computer', (tester) async {
    debugDefaultTargetPlatformOverride = TargetPlatform.macOS;
    addTearDown(() => debugDefaultTargetPlatformOverride = null);
    await tester.pumpWidget(
      _host(
        AppMenuButton<String>(
          icon: const Icon(Icons.search),
          tooltip: 'Provider',
          items: [
            for (var i = 0; i < 12; i++)
              AppMenuItem(value: '$i', label: 'Provider $i'),
          ],
          onSelected: (_) {},
        ),
      ),
    );
    await tester.tap(findByTooltip('Provider'));
    await tester.pumpAndSettle();
    final popup = find.byWidgetPredicate(
      (widget) => widget is M3EMenuPopup<Object>,
    );
    // The popup draws none itself; the app's is the only one, and it
    // stays shown so a cut-off menu reads as longer.
    final bar = find.descendant(of: popup, matching: find.byType(Scrollbar));
    expect(bar, findsOneWidget);
    expect(
      find.descendant(of: popup, matching: find.byType(RawScrollbar)),
      findsNothing,
    );
    final theme = ScrollbarTheme.of(tester.element(bar));
    expect(theme.thumbVisibility?.resolve({}), isTrue);
    // Inside the card: past the shadow room the popup pads its list by,
    // and between the card's corners.
    final metrics = M3ETheme.of(
      tester.element(popup),
    ).menuTheme.metricsFor(M3EMenuVariant.vertical);
    final shadow = metrics.elevation * 2;
    expect(theme.crossAxisMargin, greaterThan(shadow));
    expect(theme.mainAxisMargin, shadow + metrics.containerRadius);
    // Thinner than a page's, a little wider under the pointer.
    expect(theme.thickness?.resolve({}), 6);
    expect(theme.thickness?.resolve({WidgetState.hovered}), 8);
    debugDefaultTargetPlatformOverride = null;
    expect(tester.takeException(), isNull);
  });

  testWidgets('a long right-click menu shows a scrollbar on a computer', (
    tester,
  ) async {
    debugDefaultTargetPlatformOverride = TargetPlatform.macOS;
    addTearDown(() => debugDefaultTargetPlatformOverride = null);
    await tester.pumpWidget(
      _host(
        Builder(
          builder: (context) => TextButton(
            onPressed: () => showContextMenu(
              context,
              position: const Offset(200, 100),
              groups: [
                [
                  for (var i = 0; i < 30; i++)
                    ContextMenuAction(
                      icon: Icons.translate,
                      label: 'Action $i',
                      onSelected: () {},
                    ),
                ],
              ],
            ),
            child: const Text('Open'),
          ),
        ),
      ),
    );
    await tester.tap(find.text('Open'));
    await tester.pumpAndSettle();

    final popup = find.byWidgetPredicate(
      (widget) => widget is M3EMenuPopup<Object>,
    );
    final bar = find.descendant(of: popup, matching: find.byType(Scrollbar));
    expect(bar, findsOneWidget);
    expect(
      ScrollbarTheme.of(tester.element(bar)).thumbVisibility?.resolve({}),
      isTrue,
    );
    debugDefaultTargetPlatformOverride = null;
    expect(tester.takeException(), isNull);
  });

  testWidgets('a menu button widens its menu to a long label', (tester) async {
    const long = 'Save this queue as new playlist';
    await tester.pumpWidget(
      _host(
        Align(
          alignment: Alignment.centerRight,
          child: AppMenuButton<String>(
            icon: const Icon(Icons.more_vert),
            tooltip: 'Queue',
            items: const [
              AppMenuItem(
                value: 'save',
                label: long,
                leading: Icon(Icons.playlist_add),
              ),
              AppMenuItem(
                value: 'lock',
                label: 'Lock the queue',
                leading: Icon(Icons.lock_open),
                selected: false,
              ),
            ],
            onSelected: (_) {},
          ),
        ),
      ),
    );
    await tester.tap(findByTooltip('Queue'));
    await tester.pumpAndSettle();

    final label = tester.renderObject<RenderParagraph>(find.text(long));
    expect(label.didExceedMaxLines, isFalse);
    expect(tester.takeException(), isNull);
  });

  testWidgets('removing an anchor also removes its open popup', (tester) async {
    final visible = ValueNotifier(true);
    addTearDown(visible.dispose);
    await tester.pumpWidget(
      _host(
        ValueListenableBuilder<bool>(
          valueListenable: visible,
          builder: (_, show, _) => show ? _menu() : const SizedBox.shrink(),
        ),
      ),
    );
    await tester.tap(findByTooltip('Options'));
    await tester.pumpAndSettle();
    visible.value = false;
    await tester.pumpAndSettle();
    expect(
      find.byWidgetPredicate((widget) => widget is M3EMenuPopup<Object>),
      findsNothing,
    );
    expect(tester.takeException(), isNull);
  });

  testWidgets('popup selects once and can reopen after dismissal', (
    tester,
  ) async {
    final selected = <String>[];
    await tester.pumpWidget(_host(_menu(onSelected: selected.add)));
    await tester.tap(findByTooltip('Options'));
    await tester.tap(findByTooltip('Options'), warnIfMissed: false);
    await tester.pumpAndSettle();
    expect(
      find.byWidgetPredicate((widget) => widget is M3EMenuPopup<Object>),
      findsOneWidget,
    );
    await tester.tap(find.text('Choose item', findRichText: true));
    await tester.pumpAndSettle();
    expect(selected, ['choose']);
    await tester.tap(findByTooltip('Options'));
    await tester.pumpAndSettle();
    await tester.tapAt(const Offset(10, 10));
    await tester.pumpAndSettle();
    expect(selected, ['choose']);
    expect(tester.takeException(), isNull);
  });

  testWidgets('text fields adopt a replacement controller and validate it', (
    tester,
  ) async {
    final first = TextEditingController();
    final second = TextEditingController(text: 'New playlist');
    addTearDown(first.dispose);
    addTearDown(second.dispose);
    final form = GlobalKey<FormState>();
    Widget content(TextEditingController controller) => _host(
      Form(
        key: form,
        child: AppTextField(
          controller: controller,
          validator: (value) => value!.isEmpty ? 'Required' : null,
        ),
      ),
    );
    await tester.pumpWidget(content(first));
    expect(form.currentState!.validate(), isFalse);
    await tester.pumpAndSettle();
    await tester.pumpWidget(content(second));
    await tester.pumpAndSettle();
    expect(
      tester.widget<EditableText>(find.byType(EditableText)).controller,
      same(second),
    );
    expect(form.currentState!.validate(), isTrue);
    second.clear();
    await tester.pumpAndSettle();
    expect(form.currentState!.validate(), isFalse);
    expect(tester.takeException(), isNull);
  });

  testWidgets('a rejected value keeps the cursor in its field', (tester) async {
    final form = GlobalKey<FormState>();
    await tester.pumpWidget(
      _host(
        Form(
          key: form,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              AppTextField(
                autofocus: true,
                validator: (value) => value!.isEmpty ? 'Required' : null,
              ),
              // The dialog button takes focus when it is pressed.
              AppDialogAction(
                filled: true,
                onPressed: () => form.currentState!.validate(),
                child: const Text('Create'),
              ),
            ],
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    bool focused() => tester
        .widget<EditableText>(find.byType(EditableText))
        .focusNode
        .hasFocus;
    expect(focused(), isTrue);

    // The submit button sits outside the field.
    await tester.tap(find.text('Create'));
    await tester.pumpAndSettle();
    expect(find.text('Required'), findsOneWidget);
    expect(focused(), isTrue);
  });

  for (final mornye in [false, true]) {
    testWidgets('an error shown follows the typing (mornye=$mornye)', (
      tester,
    ) async {
      final form = GlobalKey<FormState>();
      await tester.pumpWidget(
        _host(
          theme: mornye ? MornyeTheme.build(Brightness.dark) : null,
          Form(
            key: form,
            child: AppTextField(
              validator: (value) => value!.isEmpty ? 'Required' : null,
            ),
          ),
        ),
      );
      // Nothing is checked before the first submit.
      await tester.enterText(find.byType(EditableText), 'A');
      await tester.enterText(find.byType(EditableText), '');
      await tester.pumpAndSettle();
      expect(find.text('Required'), findsNothing);

      expect(form.currentState!.validate(), isFalse);
      await tester.pumpAndSettle();
      expect(find.text('Required'), findsOneWidget);

      await tester.enterText(find.byType(EditableText), 'Night');
      await tester.pumpAndSettle();
      expect(find.text('Required'), findsNothing);
      expect(tester.takeException(), isNull);
    });
  }

  for (final externalController in [false, true]) {
    testWidgets(
      'form reset restores visible text (external=$externalController)',
      (tester) async {
        final controller = externalController
            ? TextEditingController(text: 'Initial')
            : null;
        addTearDown(() => controller?.dispose());
        final form = GlobalKey<FormState>();
        await tester.pumpWidget(
          _host(
            Form(
              key: form,
              child: AppTextField(
                controller: controller,
                validator: (value) => value!.isEmpty ? 'Required' : null,
              ),
            ),
          ),
        );
        await tester.enterText(find.byType(EditableText), 'Changed');
        await tester.pumpAndSettle();
        form.currentState!.reset();
        await tester.pumpAndSettle();
        expect(
          tester
              .widget<EditableText>(find.byType(EditableText))
              .controller
              .text,
          externalController ? 'Initial' : '',
        );
        expect(tester.takeException(), isNull);
      },
    );
  }

  testWidgets('URL input preserves autocorrect and keyboard reveal options', (
    tester,
  ) async {
    await tester.pumpWidget(
      _host(
        const AppTextField(
          autocorrect: false,
          keyboardType: TextInputType.url,
          scrollPadding: EdgeInsets.only(bottom: 120),
        ),
      ),
    );
    final editable = tester.widget<EditableText>(find.byType(EditableText));
    expect(editable.autocorrect, isFalse);
    expect(editable.scrollPadding, const EdgeInsets.only(bottom: 120));
  });

  for (final variant in ['expressive', 'reduced', 'mornye']) {
    testWidgets(
      'playlist dialog validates and submits with the keyboard ($variant)',
      (tester) async {
        final controller = TextEditingController();
        addTearDown(controller.dispose);
        final form = GlobalKey<FormState>();
        String? result;
        await tester.pumpWidget(
          _host(
            Builder(
              builder: (context) => TextButton(
                onPressed: () async {
                  result = await showAppDialog<String>(
                    context: context,
                    builder: (context) {
                      void submit() {
                        if (form.currentState!.validate()) {
                          Navigator.pop(context, controller.text.trim());
                        }
                      }

                      return AppAlertDialog(
                        title: const Text('Playlist name'),
                        content: Form(
                          key: form,
                          child: AppTextField(
                            controller: controller,
                            autofocus: true,
                            textInputAction: TextInputAction.done,
                            validator: (value) =>
                                value!.trim().isEmpty ? 'Required' : null,
                            onSubmitted: (_) => submit(),
                          ),
                        ),
                        actions: [
                          AppDialogAction(
                            onPressed: submit,
                            child: const Text('Create'),
                          ),
                        ],
                      );
                    },
                  );
                },
                child: const Text('Open playlist'),
              ),
            ),
            theme: variant == 'mornye'
                ? MornyeTheme.build(Brightness.dark)
                : null,
            reduceMotion: variant == 'reduced',
          ),
        );
        await tester.tap(find.text('Open playlist'));
        await tester.pumpAndSettle();
        await tester.tap(find.text('Create'));
        await tester.pumpAndSettle();
        expect(find.text('Required', findRichText: true), findsOneWidget);
        await tester.enterText(find.byType(EditableText), ' My playlist ');
        await tester.testTextInput.receiveAction(TextInputAction.done);
        await tester.pumpAndSettle();
        expect(result, 'My playlist');
        expect(find.byType(AppAlertDialog), findsNothing);
        expect(tester.takeException(), isNull);
      },
    );
  }

  testWidgets('a list row fades its fill from the first change on', (
    tester,
  ) async {
    Widget row(Color color) => _host(
      AppContentCard(
        color: color,
        mornyeSurface: false,
        expressiveSurface: false,
        child: const SizedBox(height: 60, child: Text('Song')),
      ),
    );
    Color? fill() => tester
        .widgetList<DecoratedBox>(
          find.ancestor(
            of: find.text('Song'),
            matching: find.byType(DecoratedBox),
          ),
        )
        .map((box) => (box.decoration as BoxDecoration).color)
        .nonNulls
        .first;
    const before = Color(0xFF000000);
    const after = Color(0xFFFFFFFF);
    await tester.pumpWidget(row(before));
    expect(fill(), before);
    await tester.pumpWidget(row(after));
    await tester.pump(const Duration(milliseconds: 40));
    expect(fill()!.r, inExclusiveRange(0, 1));
    await tester.pumpAndSettle();
    expect(fill(), after);
  });

  testWidgets('Mornye cards honor explicit margins and press callbacks', (
    tester,
  ) async {
    var taps = 0;
    var longPresses = 0;
    await tester.pumpWidget(
      _host(
        AppContentCard(
          margin: const EdgeInsets.all(12),
          onTap: () => taps++,
          onLongPress: () => longPresses++,
          child: const SizedBox(height: 60, child: Text('Press card')),
        ),
        theme: MornyeTheme.build(Brightness.dark),
      ),
    );
    expect(tester.getSize(find.byType(AppContentCard)).height, 84);
    await tester.tap(find.text('Press card'));
    await tester.longPress(find.text('Press card'));
    expect(taps, 1);
    expect(longPresses, 1);
  });

  for (final reduced in [false, true]) {
    testWidgets('checkbox row and control toggle once (reduced=$reduced)', (
      tester,
    ) async {
      var value = false;
      var changes = 0;
      await tester.pumpWidget(
        _host(
          StatefulBuilder(
            builder: (context, setState) => AppCheckboxListTile(
              value: value,
              title: const Text('Select field'),
              onChanged: (next) => setState(() {
                value = next!;
                changes++;
              }),
            ),
          ),
          reduceMotion: reduced,
        ),
      );
      await tester.tap(find.text('Select field'));
      await tester.pumpAndSettle();
      expect(value, isTrue);
      final control = reduced
          ? find.byType(Checkbox)
          : find.byType(M3ECheckbox);
      await tester.tap(control);
      await tester.pumpAndSettle();
      expect(value, isFalse);
      expect(changes, 2);
      expect(tester.takeException(), isNull);
    });
  }

  testWidgets('an expressive chip selects with the selected container', (
    tester,
  ) async {
    _usePhoneView(tester);
    await tester.pumpWidget(
      _host(
        Row(
          children: [
            AppChoiceChip(
              key: const ValueKey('on'),
              label: const Text('On'),
              selected: true,
              onSelected: (_) {},
            ),
            AppChoiceChip(
              key: const ValueKey('off'),
              label: const Text('Off'),
              selected: false,
              onSelected: (_) {},
            ),
          ],
        ),
        theme: AppTheme.dark(),
      ),
    );
    final scheme = Theme.of(tester.element(find.byType(Scaffold))).colorScheme;
    Color? fill(String key) => tester
        .widget<Material>(
          find
              .descendant(
                of: find.byKey(ValueKey(key)),
                matching: find.byType(Material),
              )
              .first,
        )
        .color;
    Color? ink(String text) =>
        tester.renderObject<RenderParagraph>(find.text(text)).text.style?.color;
    expect(find.byType(M3EChip), findsNWidgets(2));
    expect(fill('on'), scheme.secondaryContainer);
    expect(ink('On'), scheme.onSecondaryContainer);
    expect(fill('off'), scheme.surfaceContainerLow);
    expect(ink('Off'), scheme.onSurfaceVariant);
  });

  for (final reduced in [false, true]) {
    testWidgets('a quiet chip straight on a phone sheet takes the group step, '
        'in a group or on a page it keeps its fill (reduced=$reduced)', (
      tester,
    ) async {
      _usePhoneView(tester);
      Widget chip(String key) => AppChoiceChip(
        key: ValueKey(key),
        label: Text(key),
        selected: false,
        onSelected: (_) {},
      );
      await tester.pumpWidget(
        _host(
          Builder(
            builder: (context) => Column(
              children: [
                chip('page'),
                TextButton(
                  onPressed: () => showAppBottomSheet<void>(
                    context: context,
                    builder: (_) => Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        chip('sheet'),
                        SettingsGroup(connected: true, children: [chip('box')]),
                      ],
                    ),
                  ),
                  child: const Text('Open'),
                ),
              ],
            ),
          ),
          theme: AppTheme.dark(),
          reduceMotion: reduced,
        ),
      );
      await tester.tap(find.text('Open'));
      await tester.pumpAndSettle();
      final scheme = Theme.of(
        tester.element(find.byType(Scaffold)),
      ).colorScheme;
      Color? fill(String key) {
        if (reduced) {
          final chip = tester.widget<FilterChip>(
            find.descendant(
              of: find.byKey(ValueKey(key)),
              matching: find.byType(FilterChip),
            ),
          );
          return (chip.color ??
                  ChipTheme.of(tester.element(find.byKey(ValueKey(key)))).color)
              ?.resolve({});
        }
        return tester
            .widget<Material>(
              find
                  .descendant(
                    of: find.byKey(ValueKey(key)),
                    matching: find.byType(Material),
                  )
                  .first,
            )
            .color;
      }

      expect(fill('page'), scheme.surfaceContainerLow);
      expect(fill('sheet'), scheme.surfaceContainerHigh);
      expect(fill('box'), scheme.surfaceContainerLow);
      expect(tester.takeException(), isNull);
    });
  }

  // A phone's only menu at its control is a picker inside a field.
  testWidgets('the expressive menu sits on the raised neutral tier', (
    tester,
  ) async {
    _usePhoneView(tester);
    await tester.pumpWidget(
      _host(_menu(fieldPicker: true), theme: AppTheme.dark()),
    );
    await tester.tap(findByTooltip('Options'));
    await tester.pumpAndSettle();
    final popup = tester.widget<M3EMenuPopup<Object>>(
      find.byWidgetPredicate((widget) => widget is M3EMenuPopup<Object>),
    );
    final scheme = Theme.of(tester.element(find.byType(Scaffold))).colorScheme;
    expect(popup.themeOverride?.backgroundColor, scheme.surfaceContainerHigh);
    expect(tester.takeException(), isNull);
  });

  testWidgets('a wide screen takes the wide menu and the phone pill chip', (
    tester,
  ) async {
    await tester.pumpWidget(
      _host(
        Column(
          children: [
            _menu(),
            AppChoiceChip(
              label: const Text('Off'),
              selected: false,
              onSelected: (_) {},
            ),
          ],
        ),
        theme: AppTheme.dark(),
      ),
    );
    // An unselected chip takes the quiet fill, not the outline.
    expect(tester.widget<M3EChip>(find.byType(M3EChip)).elevated, isTrue);
    await tester.tap(findByTooltip('Options'));
    await tester.pumpAndSettle();
    final popup = tester.widget<M3EMenuPopup<Object>>(
      find.byWidgetPredicate((widget) => widget is M3EMenuPopup<Object>),
    );
    // One family with the right-click menu: it opens at once and grows out
    // of its anchor through the wide transition.
    expect(popup.themeOverride?.openInstantly, isTrue);
    expect(find.byType(WideMenuTransition), findsOneWidget);
  });

  testWidgets('a wide menu fades out before it goes, and a pick lands', (
    tester,
  ) async {
    final picked = <String>[];
    for (final popup in [false, true]) {
      await tester.pumpWidget(
        _host(
          popup
              ? Builder(
                  builder: (context) => TextButton(
                    onPressed: () async {
                      final value = await showAppMenuPopup<String>(
                        context: context,
                        items: const [
                          AppMenuItem(value: 'choose', label: 'Choose item'),
                        ],
                      );
                      if (value != null) picked.add(value);
                    },
                    child: const Text('Options'),
                  ),
                )
              : _menu(onSelected: picked.add),
          theme: AppTheme.dark(),
        ),
      );
      await tester.tap(popup ? find.text('Options') : findByTooltip('Options'));
      await tester.pumpAndSettle();
      expect(find.byType(WideMenuTransition), findsOneWidget);
      await tester.tap(find.text('Choose item'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 16));
      // Still there, fading and letting clicks through.
      expect(find.byType(WideMenuTransition), findsOneWidget, reason: '$popup');
      await tester.pumpAndSettle();
      expect(find.byType(WideMenuTransition), findsNothing, reason: '$popup');
      expect(picked, ['choose'], reason: '$popup');
      picked.clear();
    }
  });
}
