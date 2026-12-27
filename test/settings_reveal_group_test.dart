import 'package:flutter/gestures.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mornye/l10n/l10n.dart';
import 'package:mornye/theme/app_theme.dart';
import 'package:mornye/widgets/settings_category_row.dart';
import 'package:mornye/widgets/settings_group.dart';
import 'package:mornye/widgets/settings_previews.dart';
import 'package:mornye/widgets/settings_reveal_group.dart';

Future<void> _pump(
  WidgetTester tester,
  Widget child, {
  bool reduceMotion = false,
  double? slop,
}) async {
  tester.view.physicalSize = const Size(400, 900);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  await tester.pumpWidget(
    MaterialApp(
      theme: AppTheme.light(),
      locale: const Locale('en'),
      localizationsDelegates: AppLocalizations.localizationsDelegates,
      supportedLocales: AppLocalizations.supportedLocales,
      builder: (context, child) => MediaQuery(
        data: MediaQuery.of(context).copyWith(
          disableAnimations: reduceMotion,
          gestureSettings: slop == null
              ? null
              : DeviceGestureSettings(touchSlop: slop),
        ),
        child: child!,
      ),
      home: Scaffold(body: SingleChildScrollView(child: child)),
    ),
  );
  await tester.pumpAndSettle();
}

Finder _slot(String title) =>
    find.ancestor(of: find.text(title), matching: find.byType(Align));

/// A switch with one dependent row, then an ordinary row.
class _Group extends StatefulWidget {
  const _Group();

  @override
  State<_Group> createState() => _GroupState();
}

class _GroupState extends State<_Group> {
  bool _on = false;

  @override
  Widget build(BuildContext context) => SettingsRevealGroup(
    children: [
      SettingsSwitchItem(
        title: 'Parent',
        value: _on,
        onChanged: (value) => setState(() => _on = value),
      ),
      SettingsReveal(
        visible: _on,
        child: const SettingsItem(title: 'Dependent'),
      ),
      const SettingsItem(title: 'Last'),
    ],
  );
}

void main() {
  testWidgets('a row closing under a scroll leaves a short drag alone', (
    tester,
  ) async {
    final show = ValueNotifier(true);
    addTearDown(show.dispose);
    await _pump(
      tester,
      Column(
        children: [
          const SizedBox(height: 260),
          ValueListenableBuilder(
            valueListenable: show,
            builder: (context, visible, child) =>
                SettingsReveal(visible: visible, child: child!),
            child: TextButton(onPressed: () {}, child: const Text('Option')),
          ),
          const SizedBox(height: 1400),
        ],
      ),
      slop: 4,
    );
    final point = tester.getCenter(find.text('Option'));
    final scroll = tester.state<ScrollableState>(find.byType(Scrollable));
    final drag = await tester.startGesture(point);
    await drag.moveBy(const Offset(0, -10));
    await tester.pump();
    show.value = false;
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 16));
    final before = scroll.position.pixels;
    await drag.moveBy(const Offset(0, -70));
    await tester.pump();
    expect(scroll.position.pixels - before, closeTo(70, 1));
    await drag.up();
    await tester.pumpAndSettle();
  });

  testWidgets('a form with dividers never schedules hidden row motion', (
    tester,
  ) async {
    final show = ValueNotifier(true);
    addTearDown(show.dispose);
    await _pump(
      tester,
      ValueListenableBuilder(
        valueListenable: show,
        builder: (context, visible, _) => SettingsMovingRows(
          rows: [
            const Text('First'),
            const Divider(),
            if (visible) const Text('Option'),
          ],
          builder: (_, rows) => Column(children: rows),
        ),
      ),
    );
    for (final next in [false, true, false]) {
      show.value = next;
      await tester.pump();
      expect(find.text('Option'), next ? findsOneWidget : findsNothing);
      expect(tester.hasRunningAnimations, isFalse);
    }
  });

  testWidgets('fixed rows need no reveal controllers', (tester) async {
    final rows = [for (var i = 0; i < 12; i++) SettingsItem(title: 'Row $i')];
    await _pump(tester, SettingsRevealGroup(children: rows));
    expect(
      find.byWidgetPredicate(
        (widget) => switch (widget) {
          AnimatedBuilder(animation: AnimationController(), :final child) =>
            rows.contains(child),
          FadeTransition(opacity: AnimationController(), :final child) =>
            rows.contains(child),
          _ => false,
        },
      ),
      findsNothing,
    );
    expect(
      tester.getTopLeft(find.text('Row 0')).dx,
      tester.getTopLeft(find.text('Row 11')).dx,
    );
  });

  testWidgets('removing a moving option releases its controller', (
    tester,
  ) async {
    final option = ValueNotifier<bool?>(true);
    addTearDown(option.dispose);
    await _pump(
      tester,
      ValueListenableBuilder(
        valueListenable: option,
        builder: (context, visible, child) => SettingsRevealGroup(
          children: [
            if (visible != null)
              SettingsReveal(
                key: const ValueKey('option'),
                visible: visible,
                child: child!,
              ),
          ],
        ),
        child: const SettingsItem(title: 'Option'),
      ),
    );
    final full = tester.getSize(_slot('Option'));
    option.value = false;
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 64));
    expect(tester.hasRunningAnimations, isTrue);
    option.value = null;
    await tester.pump();
    expect(tester.hasRunningAnimations, isFalse);
    option.value = true;
    await tester.pump();
    expect(tester.getSize(_slot('Option')), full);
  });

  for (final kind in ['dependent', 'section', 'moving']) {
    Widget reveal(bool show, Widget row) => switch (kind) {
      'dependent' => SettingsRevealGroup(
        children: [SettingsReveal(visible: show, child: row)],
      ),
      'section' => SettingsRevealSlot(child: show ? row : null),
      _ => SettingsMovingGroup(children: [if (show) row]),
    };

    testWidgets('a closing $kind row retires its controls immediately', (
      tester,
    ) async {
      final visible = ValueNotifier(true);
      final focus = FocusNode();
      addTearDown(visible.dispose);
      addTearDown(focus.dispose);
      var taps = 0;
      await _pump(
        tester,
        ValueListenableBuilder(
          valueListenable: visible,
          builder: (context, show, child) => reveal(show, child!),
          child: TextButton(
            focusNode: focus,
            onPressed: () => taps++,
            child: const Text('Option'),
          ),
        ),
      );
      final option = find.text('Option');
      final label = find.semantics.byLabel('Option');
      expect(label, findsOne);
      await tester.tap(option);
      expect(taps, 1);
      visible.value = false;
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 16));
      // Still present for the fade, with the control already disabled.
      expect(option, findsOneWidget);
      await tester.tapAt(tester.getCenter(option));
      expect(taps, 1);
      expect(label, findsNothing);
      expect(focus.canRequestFocus, isFalse);
      visible.value = true;
      await tester.pumpAndSettle();
      expect(focus.canRequestFocus, isTrue);
      expect(label, findsOne);
      await tester.tap(option);
      expect(taps, 2);
    });

    testWidgets('a held tap is cancelled when a $kind row closes', (
      tester,
    ) async {
      final visible = ValueNotifier(true);
      addTearDown(visible.dispose);
      var taps = 0;
      await _pump(
        tester,
        ValueListenableBuilder(
          valueListenable: visible,
          builder: (context, show, child) => reveal(show, child!),
          child: TextButton(
            onPressed: () => taps++,
            child: const Text('Option'),
          ),
        ),
      );
      final option = find.text('Option');
      for (final pointer in [
        PointerDeviceKind.touch,
        PointerDeviceKind.mouse,
      ]) {
        final held = await tester.startGesture(
          tester.getCenter(option),
          kind: pointer,
        );
        if (pointer == PointerDeviceKind.mouse) {
          await held.moveBy(const Offset(2, 0));
        }
        visible.value = false;
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 16));
        expect(option, findsOneWidget);
        await held.up();
        await tester.pump();
        expect(taps, 0, reason: pointer.name);
        visible.value = true;
        await tester.pumpAndSettle();
      }
      await tester.tap(option);
      expect(taps, 1);
    });

    testWidgets('Reduce Motion finishes a live $kind reveal', (tester) async {
      final state = ValueNotifier((show: true, still: false));
      addTearDown(state.dispose);
      const key = ValueKey('room');
      double height() => tester.getSize(find.byKey(key)).height;
      await _pump(
        tester,
        ValueListenableBuilder(
          valueListenable: state,
          builder: (context, value, child) => MediaQuery(
            data: MediaQuery.of(
              context,
            ).copyWith(disableAnimations: value.still),
            child: KeyedSubtree(key: key, child: reveal(value.show, child!)),
          ),
          child: const SettingsItem(title: 'Option'),
        ),
      );
      final option = find.text('Option');
      final full = height();
      state.value = (show: false, still: false);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 40));
      expect(option, findsOneWidget);
      state.value = (show: false, still: true);
      await tester.pump();
      expect(option, findsNothing);
      state.value = (show: true, still: false);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 40));
      expect(height(), inExclusiveRange(0, full));
      state.value = (show: true, still: true);
      await tester.pump();
      expect(height(), full);
      await tester.pumpAndSettle();
      expect(height(), full);
    });
  }

  testWidgets('a dependent row follows its parent switch', (tester) async {
    await _pump(tester, const _Group());
    expect(find.byType(SettingsSearchTarget), findsNothing);
    expect(find.text('Dependent'), findsNothing);

    await tester.tap(find.text('Parent'));
    await tester.pump();
    // It grows in rather than appearing at full height.
    await tester.pump(const Duration(milliseconds: 40));
    final growing = tester.getSize(_slot('Dependent'));
    await tester.pumpAndSettle();
    final grown = tester.getSize(_slot('Dependent'));
    expect(growing.height, lessThan(grown.height));

    await tester.tap(find.text('Parent'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 40));
    // It leaves with motion too, and the row after it stays.
    expect(
      tester.getSize(_slot('Dependent')).height,
      inExclusiveRange(0, grown.height),
    );
    await tester.pumpAndSettle();
    expect(find.text('Dependent'), findsNothing);
    expect(find.text('Last'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('reduced motion shows a dependent row at once', (tester) async {
    await _pump(tester, const _Group(), reduceMotion: true);
    await tester.tap(find.text('Parent'));
    await tester.pump();
    final align = tester.widget<Align>(_slot('Dependent'));
    expect(align.heightFactor, 1);
  });

  testWidgets('a search result on a hidden row shows it', (tester) async {
    await _pump(
      tester,
      const SettingsSearchHighlightScope(
        targetLabel: 'Dependent',
        child: _Group(),
      ),
    );
    expect(find.text('Dependent'), findsOneWidget);
  });

  testWidgets('a search result elsewhere leaves hidden rows hidden', (
    tester,
  ) async {
    await _pump(
      tester,
      const SettingsSearchHighlightScope(
        targetLabel: 'Parent',
        child: _Group(),
      ),
    );
    expect(
      find.byKey(const ValueKey('settings-highlight:Parent')),
      findsOneWidget,
    );
    expect(find.text('Dependent'), findsNothing);
  });

  testWidgets('a group whose every row is hidden draws nothing', (
    tester,
  ) async {
    await _pump(
      tester,
      const SettingsRevealGroup(
        children: [
          SettingsReveal(visible: false, child: SettingsItem(title: 'Hidden')),
        ],
      ),
    );
    expect(find.byType(SettingsGroup), findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets('a category row is one labelled button of 48 dp or more', (
    tester,
  ) async {
    final semantics = tester.ensureSemantics();
    var taps = 0;
    await _pump(
      tester,
      SettingsGroup(
        children: [
          SettingsCategoryRow(
            icon: Icons.tune,
            title: 'Sound',
            description: 'How music sounds',
            onTap: () => taps++,
          ),
          SettingsCategoryRow(
            icon: Icons.tune,
            title: 'Look',
            description: 'How it looks',
            onTap: () {},
          ),
        ],
      ),
    );
    final row = find.byType(SettingsCategoryRow).first;
    expect(tester.getSize(row).height, greaterThanOrEqualTo(48));
    expect(
      tester.getSemantics(find.text('Sound')),
      isSemantics(label: 'Sound\nHow music sounds', hasTapAction: true),
    );
    await tester.tap(row);
    expect(taps, 1);
    semantics.dispose();
  });

  testWidgets('previews are left out of semantics', (tester) async {
    final semantics = tester.ensureSemantics();
    await _pump(
      tester,
      const Column(
        children: [SettingsPreviewRow(height: 112, child: Text('Drawn'))],
      ),
    );
    for (final preview in find.byType(SettingsPreviewRow).evaluate()) {
      final node = tester.getSemantics(find.byWidget(preview.widget));
      expect(node.label, isEmpty);
    }
    expect(tester.takeException(), isNull);
    semantics.dispose();
  });
}
