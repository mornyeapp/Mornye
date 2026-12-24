import 'package:flutter/rendering.dart' show RenderRepaintBoundary;
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mornye/theme/app_theme.dart';
import 'package:mornye/theme/mornye_theme.dart';
import 'package:mornye/utils/android_tv.dart' show debugAndroidTvOverride;
import 'package:mornye/widgets/app_icon_button.dart';
import 'package:mornye/widgets/app_search_field.dart';

const _scale = 3.0;
const _app = Key('app');

class _Frame {
  _Frame(this.bytes, this.width);

  final ByteData bytes;
  final int width;

  Color at(double x, double y) {
    final i = ((y * _scale).round() * width + (x * _scale).round()) * 4;
    return Color.fromARGB(
      bytes.getUint8(i + 3),
      bytes.getUint8(i),
      bytes.getUint8(i + 1),
      bytes.getUint8(i + 2),
    );
  }

  /// How many pixels in [box] stand out from its corner's colour.
  int ink(Rect box) {
    final ground = at(box.left, box.top);
    var count = 0;
    for (var y = box.top; y < box.bottom; y += 1 / _scale) {
      for (var x = box.left; x < box.right; x += 1 / _scale) {
        final c = at(x, y);
        final d =
            ((c.r - ground.r).abs() +
                (c.g - ground.g).abs() +
                (c.b - ground.b).abs()) *
            255;
        if (d > 90) count++;
      }
    }
    return count;
  }
}

Future<_Frame> _frame(WidgetTester tester) async {
  final boundary = tester.renderObject<RenderRepaintBoundary>(find.byKey(_app));
  return (await tester.runAsync(() async {
    final image = await boundary.toImage(pixelRatio: _scale);
    final data = await image.toByteData();
    final frame = _Frame(data!, image.width);
    image.dispose();
    return frame;
  }))!;
}

Future<TextEditingController> _host(
  WidgetTester tester, {
  bool mornye = false,
  bool reducedMotion = false,
  String text = '',
  FocusNode? focus,
  ValueChanged<String>? onChanged,
  ValueChanged<String>? onSubmitted,
  VoidCallback? onClear,
  Widget? suffix,
}) async {
  final controller = TextEditingController(text: text);
  addTearDown(controller.dispose);
  await tester.pumpWidget(
    ProviderScope(
      child: RepaintBoundary(
        key: _app,
        child: MaterialApp(
          theme: mornye
              ? MornyeTheme.build(Brightness.light)
              : AppTheme.light(),
          builder: (context, child) => MediaQuery(
            data: MediaQuery.of(
              context,
            ).copyWith(disableAnimations: reducedMotion),
            child: child!,
          ),
          home: Scaffold(
            body: Padding(
              padding: const EdgeInsets.all(16),
              child: AppSearchField(
                controller: controller,
                hintText: 'Search',
                clearTooltip: 'Clear',
                focusNode: focus,
                onChanged: onChanged,
                onSubmitted: onSubmitted,
                onClear: onClear ?? () {},
                suffixIcon: suffix,
              ),
            ),
          ),
        ),
      ),
    ),
  );
  await tester.pumpAndSettle();
  return controller;
}

/// The clear button's glyph as painted, in ink pixels, on each of the
/// first frames after a letter is typed, then once settled.
Future<(List<int>, int)> _typeAndWatch(
  WidgetTester tester,
  TextEditingController controller,
) async {
  await tester.showKeyboard(find.byType(EditableText));
  await tester.pumpAndSettle();
  controller.text = 'a';
  await tester.pump();
  final box = tester.getRect(find.byType(AppIconButton)).deflate(8);
  final frames = <int>[];
  for (var i = 0; i < 6; i++) {
    await tester.pump(const Duration(milliseconds: 16));
    frames.add((await _frame(tester)).ink(box));
  }
  await tester.pumpAndSettle();
  return (frames, (await _frame(tester)).ink(box));
}

void main() {
  tearDown(() => debugAndroidTvOverride = null);

  for (final mornye in [false, true]) {
    testWidgets(
      '${mornye ? 'Mornye' : 'Material'} keeps Clear while typing and selecting',
      (tester) async {
        final controller = await _host(tester, mornye: mornye, text: 'a');
        await tester.showKeyboard(find.byType(EditableText));
        await tester.pumpAndSettle();
        final field = tester.widget<TextField>(find.byType(TextField));
        final previous = debugOnRebuildDirtyWidget;
        var builds = 0;
        debugOnRebuildDirtyWidget = (element, builtOnce) {
          previous?.call(element, builtOnce);
          if (element.widget is AppIconButton) builds++;
        };
        addTearDown(() => debugOnRebuildDirtyWidget = previous);
        for (final text in ['ab', 'abc', 'abcd']) {
          await tester.enterText(find.byType(EditableText), text);
          await tester.pump();
        }
        controller.selection = const TextSelection.collapsed(offset: 1);
        await tester.pump();
        expect(controller.text, 'abcd');
        expect(builds, 0);
        expect(tester.widget<TextField>(find.byType(TextField)), same(field));
        await tester.tap(find.byType(AppIconButton));
        await tester.pump();
        expect(controller.text, isEmpty);
        expect(find.byType(AppIconButton), findsNothing);
      },
    );
  }

  testWidgets('a focused search follows a replacement controller and actions', (
    tester,
  ) async {
    final focus = FocusNode();
    addTearDown(focus.dispose);
    final original = await _host(
      tester,
      focus: focus,
      suffix: const Icon(Icons.mic),
    );
    await tester.enterText(find.byType(EditableText), 'first');
    await tester.pumpAndSettle();
    expect(find.byIcon(Icons.mic), findsOneWidget);
    expect(find.byType(AppIconButton), findsNothing);

    final actions = <String>[];
    final replacement = await _host(
      tester,
      focus: focus,
      onChanged: actions.add,
      onSubmitted: (value) => actions.add('submitted $value'),
      onClear: () => actions.add('cleared'),
    );
    expect(focus.hasFocus, isTrue);
    expect(find.byIcon(Icons.mic), findsNothing);
    await tester.enterText(find.byType(EditableText), 'next');
    await tester.pumpAndSettle();
    await tester.testTextInput.receiveAction(TextInputAction.search);
    await tester.pumpAndSettle();
    await tester.tap(find.byType(AppIconButton));
    await tester.pumpAndSettle();
    expect(actions, ['next', 'submitted next', 'cleared']);
    expect(replacement.text, isEmpty);
    expect(original.text, 'first');
  });

  testWidgets('the clear button pops in as the first letter is typed', (
    tester,
  ) async {
    final controller = await _host(tester);
    final (frames, settled) = await _typeAndWatch(tester, controller);
    expect(settled, greaterThan(20));
    // It grows in over the first frames, not all at once.
    expect(frames.first, lessThan(settled * 0.8));
    expect(frames.last, greaterThan(frames.first));
    // Typing on keeps it as it is.
    controller.text = 'ab';
    await tester.pump(const Duration(milliseconds: 16));
    final box = tester.getRect(find.byType(AppIconButton)).deflate(8);
    expect((await _frame(tester)).ink(box), settled);
  });

  testWidgets('a field given its text shows the clear button at once', (
    tester,
  ) async {
    await _host(tester, text: 'restored');
    final box = tester.getRect(find.byType(AppIconButton)).deflate(8);
    final first = (await _frame(tester)).ink(box);
    await tester.pumpAndSettle();
    expect(first, greaterThan(20));
    expect((await _frame(tester)).ink(box), first);
  });

  for (final (name, mornye, tv, still) in [
    ('Mornye', true, false, false),
    ('TV', false, true, false),
    ('reduced motion', false, false, true),
  ]) {
    testWidgets('$name shows the clear button at once', (tester) async {
      debugAndroidTvOverride = tv;
      final controller = await _host(
        tester,
        mornye: mornye,
        reducedMotion: still,
      );
      final (frames, settled) = await _typeAndWatch(tester, controller);
      expect(settled, greaterThan(20));
      for (final ink in frames) {
        expect(ink, settled);
      }
    });
  }
}
