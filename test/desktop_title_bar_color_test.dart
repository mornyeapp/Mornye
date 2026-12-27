import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mornye/widgets/desktop/desktop_window.dart';

const _channel = MethodChannel('com.zarz.mornye/window');

void main() {
  final binding = TestWidgetsFlutterBinding.ensureInitialized();
  final messenger = binding.defaultBinaryMessenger;
  late List<Object?> sent;

  setUp(() {
    sent = [];
    debugDesktopNativeTitleBarColoredOverride = true;
    DesktopTitleBarColor.debugReset();
    messenger.setMockMethodCallHandler(_channel, (call) async {
      if (call.method == 'setTitleBarColor') sent.add(call.arguments);
      return null;
    });
  });

  tearDown(() {
    debugDesktopNativeTitleBarColoredOverride = null;
    messenger.setMockMethodCallHandler(_channel, null);
  });

  Widget bar(int color, {int layer = 0, Widget child = const SizedBox()}) =>
      DesktopTitleBarColor(color: Color(color), layer: layer, child: child);

  testWidgets('the title bar takes the color of the top layer', (tester) async {
    final shell = bar(0xff101418, child: bar(0xff282828, layer: 1));
    await tester.pumpWidget(shell);
    await tester.pump();
    expect(sent, [
      {'color': 0x282828, 'dark': true},
    ]);

    // A page over the shell takes the bar and gives it back when it leaves.
    await tester.pumpWidget(
      bar(
        0xff101418,
        child: bar(0xff282828, layer: 1, child: bar(0xffefeff3, layer: 2)),
      ),
    );
    await tester.pump();
    expect(sent.last, {'color': 0xefeff3, 'dark': false});

    await tester.pumpWidget(shell);
    await tester.pump();
    expect(sent.last, {'color': 0x282828, 'dark': true});
    expect(sent, hasLength(3));
  });

  testWidgets('a color is sent once, and again when it changes', (
    tester,
  ) async {
    await tester.pumpWidget(bar(0xff282828));
    await tester.pumpWidget(bar(0xff282828));
    await tester.pump();
    expect(sent, hasLength(1));

    await tester.pumpWidget(bar(0xff2c2530));
    await tester.pump();
    expect(sent, [
      {'color': 0x282828, 'dark': true},
      {'color': 0x2c2530, 'dark': true},
    ]);
  });

  testWidgets(
    'a Mac window learns whether the app is light or dark, once per change',
    (tester) async {
      final told = <Object?>[];
      messenger.setMockMethodCallHandler(_channel, (call) async {
        if (call.method == 'setDark') told.add(call.arguments);
        return null;
      });
      Widget page(Brightness brightness) => DesktopWindowBrightness(
        brightness: brightness,
        child: const SizedBox(),
      );
      await tester.pumpWidget(page(Brightness.light));
      await tester.pumpWidget(page(Brightness.light));
      await tester.pumpWidget(page(Brightness.dark));
      final mac = defaultTargetPlatform == TargetPlatform.macOS;
      expect(told, mac ? [false, true] : isEmpty);
    },
    variant: const TargetPlatformVariant({
      TargetPlatform.macOS,
      TargetPlatform.windows,
    }),
  );

  testWidgets('a window that draws its own title bar is left alone', (
    tester,
  ) async {
    debugDesktopNativeTitleBarColoredOverride = false;
    await tester.pumpWidget(bar(0xff282828, child: bar(0xffefeff3, layer: 1)));
    await tester.pump();
    expect(sent, isEmpty);
  });
}
