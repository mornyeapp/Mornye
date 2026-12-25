import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mornye/theme/app_theme.dart';
import 'package:mornye/theme/mornye_theme.dart';
import 'package:mornye/utils/adaptive_layout.dart' show AdaptiveUiScaler;
import 'package:mornye/utils/android_tv.dart';
import 'package:mornye/utils/desktop_platform.dart';
import 'package:mornye/widgets/app_snack_bar.dart';
import 'package:mornye/widgets/expressive_navigation_bar.dart'
    show ExpressiveNavigationRail, FloatingChrome, FloatingChromeFrame;
import 'package:mornye/widgets/mornye_chrome.dart' show MornyeGlassPanel;
import 'package:mornye/widgets/motion/eased_place.dart';

/// A shell whose bottom chrome takes its room at once, as the floating mini
/// player does when it comes and goes. A tablet's shell gives the chrome's
/// [frame].
Future<ValueNotifier<double>> _pumpShell(
  WidgetTester tester, {
  bool mornye = false,
  Size size = const Size(393, 851),
  bool reduceMotion = false,
  ({double start, double maxWidth})? frame,
  double frameEnd = 0,
  double? interfaceSize,
}) async {
  tester.view.physicalSize = size;
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  final chrome = ValueNotifier<double>(80);
  addTearDown(chrome.dispose);
  Widget messenger(BuildContext context, Widget child) => MediaQuery(
    data: MediaQuery.of(context).copyWith(disableAnimations: reduceMotion),
    child: AppScaffoldMessenger(
      child: FloatingChromeFrame(
        start: frame?.start ?? 0,
        end: frameEnd,
        maxWidth: frame?.maxWidth,
        child: child,
      ),
    ),
  );
  await tester.pumpWidget(
    ProviderScope(
      child: MaterialApp(
        theme: mornye ? MornyeTheme.build(Brightness.dark) : AppTheme.dark(),
        // With an [interfaceSize] the app is laid out in a scaled window.
        builder: (context, child) => interfaceSize == null
            ? messenger(context, child!)
            : AdaptiveUiScaler(
                userScale: interfaceSize,
                child: Builder(
                  builder: (context) => messenger(context, child!),
                ),
              ),
        home: Scaffold(
          extendBody: true,
          body: Builder(
            builder: (context) => Center(
              child: TextButton(
                onPressed: () =>
                    showAppSnackBar(context, content: const Text('Saved')),
                child: const Text('Show'),
              ),
            ),
          ),
          bottomNavigationBar: ValueListenableBuilder<double>(
            valueListenable: chrome,
            builder: (context, height, _) => SizedBox(height: height),
          ),
        ),
      ),
    ),
  );
  await tester.tap(find.text('Show'));
  await _frames(tester, 40);
  return chrome;
}

/// Pumps [count] frames of 16 ms, as a phone draws them.
Future<void> _frames(WidgetTester tester, int count) async {
  for (var frame = 0; frame < count; frame++) {
    await tester.pump(const Duration(milliseconds: 16));
  }
}

double _messageBottom(WidgetTester tester) =>
    tester.getRect(find.text('Saved')).bottom;

void main() {
  testWidgets('a Material phone message eases up as the chrome grows', (
    tester,
  ) async {
    final chrome = await _pumpShell(tester);
    final before = _messageBottom(tester);
    chrome.value = 152;
    await tester.pump();
    // The chrome's fade now covers the old place, so the message starts
    // 16 dp under its new one and rises with the arriving card.
    expect(_messageBottom(tester), moreOrLessEquals(before - 56, epsilon: 0.5));
    await _frames(tester, 4);
    final midway = _messageBottom(tester);
    expect(midway, lessThan(before - 56 - 2));
    expect(midway, greaterThan(before - 72 + 2));
    await _frames(tester, 40);
    expect(_messageBottom(tester), moreOrLessEquals(before - 72));
    expect(tester.binding.hasScheduledFrame, isFalse);

    // Room given back: it eases all the way down instead of dropping.
    chrome.value = 80;
    await tester.pump();
    expect(_messageBottom(tester), moreOrLessEquals(before - 72, epsilon: 0.5));
    await _frames(tester, 4);
    final falling = _messageBottom(tester);
    expect(falling, greaterThan(before - 72 + 4));
    expect(falling, lessThan(before - 4));
    await _frames(tester, 40);
    expect(_messageBottom(tester), moreOrLessEquals(before));
  });

  testWidgets('a message taps where it is drawn while it moves', (
    tester,
  ) async {
    final chrome = await _pumpShell(tester);
    final board = find.byType(AppMessageRow);
    final rest = tester.getRect(board);
    chrome.value = 152;
    await tester.pump();
    await _frames(tester, 4);
    // The board's lowest line, found where it is painted mid-move, is still
    // under the place it moves to.
    final drawn = tester.getRect(board);
    expect(drawn.bottom, lessThan(rest.bottom - 4));
    expect(drawn.bottom - 1, greaterThan(rest.bottom - 72));
    await tester.tapAt(Offset(drawn.center.dx, drawn.bottom - 1));
    await _frames(tester, 40);
    expect(find.text('Saved'), findsNothing);
  });

  testWidgets('the keyboard moves a message with it at once', (tester) async {
    await _pumpShell(tester);
    final before = _messageBottom(tester);
    tester.view.viewInsets = const FakeViewPadding(bottom: 300);
    await tester.pump();
    final moved = _messageBottom(tester);
    expect(moved, lessThan(before - 100));
    await tester.pump(const Duration(milliseconds: 16));
    expect(_messageBottom(tester), moved);
  });

  testWidgets('reduced motion moves a message at once', (tester) async {
    final chrome = await _pumpShell(tester, reduceMotion: true);
    final before = _messageBottom(tester);
    chrome.value = 152;
    await tester.pump();
    expect(_messageBottom(tester), moreOrLessEquals(before - 72));
  });

  testWidgets('a Material tablet message eases as a phone one does', (
    tester,
  ) async {
    final chrome = await _pumpShell(tester, size: const Size(1000, 1300));
    final before = _messageBottom(tester);
    chrome.value = 152;
    await tester.pump();
    expect(_messageBottom(tester), moreOrLessEquals(before - 56));
    await _frames(tester, 40);
    expect(_messageBottom(tester), moreOrLessEquals(before - 72));
    expect(tester.binding.hasScheduledFrame, isFalse);
  });

  for (final (label, size, paneLeft, interfaceSize) in [
    ('portrait', const Size(800, 1280), 0.0, null),
    ('landscape', const Size(1280, 800), ExpressiveNavigationRail.width, null),
    ('scaled portrait', const Size(800, 1280), 0.0, 1.0),
    ('small landscape', const Size(1280, 800), 96.0, 0.8),
    ('large landscape', const Size(1280, 800), 96.0, 1.3),
  ]) {
    testWidgets('a $label tablet message takes the chrome\'s width over the '
        'pane', (tester) async {
      await _pumpShell(
        tester,
        size: size,
        frame: (start: paneLeft, maxWidth: 560 + 2 * FloatingChrome.sideMargin),
        interfaceSize: interfaceSize,
      );
      final message = tester.getRect(
        find
            .ancestor(of: find.text('Saved'), matching: find.byType(Material))
            .first,
      );
      // Laid out in the scaled window, measured here in window pixels.
      final window = MediaQuery.sizeOf(tester.element(find.text('Saved')));
      final scale = size.width / window.width;
      expect(message.width, moreOrLessEquals(560 * scale));
      final paneWidth = window.width - paneLeft;
      expect(
        message.center.dx,
        moreOrLessEquals((paneLeft + paneWidth / 2) * scale),
      );
    });
  }

  for (final (label, size, start, end) in [
    ('over its pane', const Size(1280, 820), 104.0, 360.0),
    ('in a window without a shell', const Size(1280, 820), 0.0, 0.0),
    ('in a narrow pane', const Size(560, 600), 104.0, 0.0),
  ]) {
    testWidgets('a computer message is as wide as the player $label', (
      tester,
    ) async {
      debugDesktopPlatformOverride = true;
      addTearDown(() => debugDesktopPlatformOverride = null);
      const widest = FloatingChrome.computerWidth;
      const margins = 2 * FloatingChrome.sideMargin;
      await _pumpShell(
        tester,
        size: size,
        frame: start == 0 ? null : (start: start, maxWidth: widest + margins),
        frameEnd: end,
      );
      final message = tester.getRect(
        find
            .ancestor(of: find.text('Saved'), matching: find.byType(Material))
            .first,
      );
      final pane = size.width - start - end;
      final expected = pane - margins < widest ? pane - margins : widest;
      expect(message.width, moreOrLessEquals(expected));
      expect(message.center.dx, moreOrLessEquals(start + pane / 2));
    });
  }

  testWidgets('a computer keeps the Mornye message over its pane', (
    tester,
  ) async {
    debugDesktopPlatformOverride = true;
    addTearDown(() => debugDesktopPlatformOverride = null);
    await _pumpShell(
      tester,
      mornye: true,
      size: const Size(1280, 820),
      frame: (start: 208, maxWidth: 700 + 2 * FloatingChrome.sideMargin),
    );
    final message = tester.getRect(
      find
          .ancestor(
            of: find.text('Saved'),
            matching: find.byType(MornyeGlassPanel),
          )
          .first,
    );
    expect(message.width, moreOrLessEquals(700));
    expect(message.center.dx, moreOrLessEquals(208 + (1280 - 208) / 2));
  });

  testWidgets('a phone message is as wide as the chrome', (tester) async {
    await _pumpShell(tester);
    final message = tester.getRect(
      find
          .ancestor(of: find.text('Saved'), matching: find.byType(Material))
          .first,
    );
    expect(message.left, moreOrLessEquals(FloatingChrome.sideMargin));
    expect(message.right, moreOrLessEquals(393 - FloatingChrome.sideMargin));
  });

  for (final (label, mornye, tv, size) in [
    ('Mornye phone', true, false, const Size(393, 851)),
    ('TV', false, true, const Size(960, 540)),
  ]) {
    testWidgets('a $label message keeps the plain message', (tester) async {
      debugAndroidTvOverride = tv;
      addTearDown(() => debugAndroidTvOverride = null);
      final chrome = await _pumpShell(tester, mornye: mornye, size: size);
      expect(find.byType(EasedPlace), findsNothing);
      final before = _messageBottom(tester);
      chrome.value = 152;
      await tester.pump();
      expect(_messageBottom(tester), moreOrLessEquals(before - 72));
    });
  }
}
