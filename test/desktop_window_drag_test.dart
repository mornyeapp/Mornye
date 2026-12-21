import 'package:flutter/gestures.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mornye/theme/mornye_theme.dart';
import 'package:mornye/utils/adaptive_layout.dart';
import 'package:mornye/utils/desktop_platform.dart';
import 'package:mornye/widgets/app_search_field.dart';
import 'package:mornye/widgets/desktop/desktop_window.dart';

const _channel = MethodChannel('com.zarz.mornye/window');

void main() {
  final calls = <String>[];
  final dragsEnabled = <Object?>[];

  setUp(() {
    debugDesktopPlatformOverride = true;
    debugDesktopTitleBarInContentOverride = true;
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(_channel, (call) async {
          calls.add(call.method);
          if (call.method == 'setWindowDragsEnabled') {
            dragsEnabled.add(call.arguments);
          }
          return null;
        });
  });

  tearDown(() {
    debugDesktopPlatformOverride = null;
    debugDesktopTitleBarInContentOverride = null;
    calls.clear();
    dragsEnabled.clear();
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(_channel, null);
  });

  Future<TextEditingController> pumpTitleRow(
    WidgetTester tester, {
    VoidCallback? onFilters,
  }) async {
    final controller = TextEditingController();
    addTearDown(controller.dispose);
    await tester.pumpWidget(
      MaterialApp(
        theme: MornyeTheme.build(Brightness.dark),
        home: Scaffold(
          body: Stack(
            fit: StackFit.expand,
            children: [
              Align(
                alignment: Alignment.topRight,
                child: Padding(
                  padding: const EdgeInsets.all(8),
                  child: SizedBox(
                    width: 220,
                    child: AppSearchField(
                      controller: controller,
                      compact: true,
                      hintText: 'Search',
                      clearTooltip: 'Clear',
                      onClear: () {},
                    ),
                  ),
                ),
              ),
              // Its 48 pt target fits in the 52 pt row, as the shell's do.
              Positioned(
                top: 2,
                left: 300,
                child: IconButton(
                  tooltip: 'Filters',
                  icon: const Icon(Icons.filter_list),
                  onPressed: onFilters ?? () {},
                ),
              ),
              // The shell lays a drag area over the pane's title bar row.
              const Positioned(
                top: 0,
                left: 0,
                right: 0,
                height: 52,
                child: DesktopWindowDragArea(),
              ),
            ],
          ),
        ),
      ),
    );
    return controller;
  }

  testWidgets('a drag on a toolbar field selects text, not the window', (
    tester,
  ) async {
    final controller = await pumpTitleRow(tester);
    const query = 'two words';
    await tester.enterText(find.byType(EditableText), query);
    await tester.pump();
    final start =
        tester.getRect(find.byType(EditableText)).centerLeft +
        const Offset(6, 0);
    await tester.dragFrom(
      start,
      const Offset(32, 0),
      kind: PointerDeviceKind.mouse,
    );
    await tester.pump();
    expect(calls, isNot(contains('startDrag')));
    expect(
      controller.selection.textInside(query).length,
      inInclusiveRange(1, query.length - 1),
    );
  });

  testWidgets('a drag on the rest of the title bar row moves the window', (
    tester,
  ) async {
    await pumpTitleRow(tester);
    await tester.dragFrom(
      const Offset(100, 26),
      const Offset(40, 0),
      kind: PointerDeviceKind.mouse,
    );
    expect(calls, contains('startDrag'));
  });

  testWidgets('macOS stops its own title bar drags while a field is hovered', (
    tester,
  ) async {
    await pumpTitleRow(tester);
    final mouse = await tester.createGesture(kind: PointerDeviceKind.mouse);
    addTearDown(mouse.removePointer);
    await mouse.addPointer(location: const Offset(100, 26));
    await tester.pump();
    expect(dragsEnabled, isEmpty);

    await mouse.moveTo(tester.getCenter(find.byType(EditableText)));
    await tester.pump();
    expect(dragsEnabled, [false]);

    await mouse.moveTo(const Offset(100, 26));
    await tester.pump();
    expect(dragsEnabled, [false, true]);
  }, variant: TargetPlatformVariant.only(TargetPlatform.macOS));

  testWidgets('a drag that starts on a toolbar button stays with it', (
    tester,
  ) async {
    var pressed = 0;
    await pumpTitleRow(tester, onFilters: () => pressed++);
    final button = tester.getCenter(find.byTooltip('Filters'));
    // Dragged off and let go, the press is cancelled and the window stays.
    await tester.dragFrom(
      button,
      const Offset(0, 120),
      kind: PointerDeviceKind.mouse,
    );
    await tester.pump();
    expect(calls, isNot(contains('startDrag')));
    expect(pressed, 0);
  });

  for (final size in [0.8, 1.3]) {
    testWidgets('a button at the row\'s far end keeps its drag at Interface '
        'size $size', (tester) async {
      var pressed = 0;
      await tester.pumpWidget(
        MaterialApp(
          theme: MornyeTheme.build(Brightness.dark),
          builder: (context, child) =>
              AdaptiveUiScaler(userScale: size, child: child!),
          home: Scaffold(
            body: Stack(
              fit: StackFit.expand,
              children: [
                Positioned(
                  top: 2,
                  right: 8,
                  child: IconButton(
                    tooltip: 'Filters',
                    icon: const Icon(Icons.filter_list),
                    onPressed: () => pressed++,
                  ),
                ),
                const Positioned(
                  top: 0,
                  left: 0,
                  right: 0,
                  height: 52,
                  child: DesktopWindowDragArea(),
                ),
              ],
            ),
          ),
        ),
      );
      await tester.dragFrom(
        tester.getCenter(find.byTooltip('Filters')),
        const Offset(0, 120),
        kind: PointerDeviceKind.mouse,
      );
      await tester.pump();
      expect(calls, isNot(contains('startDrag')));
      expect(pressed, 0);
    });
  }

  testWidgets('macOS stops its own title bar drags over a toolbar button', (
    tester,
  ) async {
    await pumpTitleRow(tester);
    final mouse = await tester.createGesture(kind: PointerDeviceKind.mouse);
    addTearDown(mouse.removePointer);
    await mouse.addPointer(location: const Offset(100, 26));
    await tester.pump();
    expect(dragsEnabled, isEmpty);

    await mouse.moveTo(tester.getCenter(find.byTooltip('Filters')));
    await tester.pump();
    expect(dragsEnabled, [false]);

    await mouse.moveTo(const Offset(100, 26));
    await tester.pump();
    expect(dragsEnabled, [false, true]);
  }, variant: TargetPlatformVariant.only(TargetPlatform.macOS));

  testWidgets('a press that opens a menu keeps macOS title bar drags off', (
    tester,
  ) async {
    final covered = ValueNotifier(false);
    addTearDown(covered.dispose);
    await tester.pumpWidget(
      MaterialApp(
        theme: MornyeTheme.build(Brightness.dark),
        home: Scaffold(
          body: Stack(
            fit: StackFit.expand,
            children: [
              Positioned(
                top: 2,
                left: 300,
                child: IconButton(
                  tooltip: 'More',
                  icon: const Icon(Icons.more_horiz),
                  onPressed: () {},
                ),
              ),
              const Positioned(
                top: 0,
                left: 0,
                right: 0,
                height: 52,
                child: DesktopWindowDragArea(),
              ),
              // A menu's barrier covers the row as the press opens it.
              ValueListenableBuilder<bool>(
                valueListenable: covered,
                builder: (context, value, _) => value
                    ? const ModalBarrier(dismissible: false)
                    : const SizedBox.shrink(),
              ),
            ],
          ),
        ),
      ),
    );
    final button = tester.getCenter(find.byTooltip('More'));
    final mouse = await tester.createGesture(kind: PointerDeviceKind.mouse);
    addTearDown(mouse.removePointer);
    await mouse.addPointer(location: const Offset(100, 26));
    await tester.pump();
    await mouse.moveTo(button);
    await tester.pump();
    expect(dragsEnabled, [false]);

    await mouse.down(button);
    covered.value = true;
    await tester.pump();
    await mouse.moveTo(const Offset(100, 40));
    await tester.pump();
    expect(dragsEnabled, [false]);

    await mouse.up();
    await tester.pump();
    expect(dragsEnabled, [false, true]);
  }, variant: TargetPlatformVariant.only(TargetPlatform.macOS));
}
