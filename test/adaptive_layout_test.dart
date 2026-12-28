import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mornye/theme/app_theme.dart';
import 'package:mornye/theme/mornye_theme.dart';
import 'package:mornye/utils/adaptive_layout.dart';
import 'package:mornye/utils/desktop_platform.dart';
import 'package:mornye/widgets/desktop/desktop_window.dart';

void main() {
  group('adaptive navigation', () {
    test('keeps phone and tablet widths on reachable bottom navigation', () {
      expect(useNavigationRailForWidth(390), isFalse);
      expect(useNavigationRailForWidth(1032), isFalse);
      expect(useNavigationRailForWidth(1366), isFalse);
    });

    test('reserves the navigation rail for desktop-width windows', () {
      expect(useNavigationRailForWidth(navigationRailBreakpoint - 1), isFalse);
      expect(useNavigationRailForWidth(navigationRailBreakpoint), isTrue);
    });
  });

  group('adaptive navigation (Material)', () {
    test('switches to the rail at the expanded window class', () {
      expect(useMaterialNavigationRailForWidth(390), isFalse);
      expect(useMaterialNavigationRailForWidth(683), isFalse);
      expect(
        useMaterialNavigationRailForWidth(expandedLayoutBreakpoint),
        isTrue,
      );
    });
  });

  group('wide content', () {
    test('fills compact widths and centers at the reading width', () {
      expect(wideInsetForWidth(640), 0);
      expect(wideInsetForWidth(defaultWideContentMaxWidth), 0);
      expect(wideInsetForWidth(1040), 100);
    });

    test('caps content at the reading width', () {
      expect(adaptiveContentMaxWidth(600), 600);
      expect(adaptiveContentMaxWidth(1366), defaultWideContentMaxWidth);
    });

    testWidgets('pages fill a tablet and center only on a very wide one', (
      tester,
    ) async {
      addTearDown(tester.view.reset);
      tester.view.devicePixelRatio = 1;
      Future<double> insetAt(double width, {required bool mornye}) async {
        tester.view.physicalSize = Size(width, 1016);
        late double inset;
        await tester.pumpWidget(
          MaterialApp(
            theme: mornye
                ? MornyeTheme.build(Brightness.light)
                : AppTheme.light(),
            home: Builder(
              builder: (context) {
                inset = wideListInset(context);
                return const SizedBox();
              },
            ),
          ),
        );
        // MaterialApp animates a theme change; settle so the new theme applies.
        await tester.pumpAndSettle();
        return inset;
      }

      for (final mornye in [false, true]) {
        expect(await insetAt(1016, mornye: mornye), 0, reason: '$mornye');
        expect(await insetAt(1280, mornye: mornye), 0, reason: '$mornye');
      }
      expect(await insetAt(1524, mornye: true), 0);
      expect(
        await insetAt(1524, mornye: false),
        (1524 - desktopMaterialContentMaxWidth) / 2,
      );
    });

    testWidgets('a computer lets a page of columns or tables run wider', (
      tester,
    ) async {
      addTearDown(tester.view.reset);
      addTearDown(() => debugDesktopPlatformOverride = null);
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = const Size(2000, 1016);
      Future<double> insetOn({
        required bool desktop,
        required bool wide,
      }) async {
        debugDesktopPlatformOverride = desktop;
        late double inset;
        final probe = Builder(
          builder: (context) {
            inset = wideListInset(context);
            return const SizedBox();
          },
        );
        await tester.pumpWidget(
          MaterialApp(
            theme: AppTheme.light(),
            home: wide ? _WidePage(child: probe) : probe,
          ),
        );
        return inset;
      }

      // A page of columns or tables on a computer: centered past 1600.
      expect(
        await insetOn(desktop: true, wide: true),
        (2000 - desktopContentMaxWidth) / 2,
      );
      // Other computer pages, and every page on a tablet, keep 1280.
      for (final (desktop, wide) in [(true, false), (false, true)]) {
        expect(
          await insetOn(desktop: desktop, wide: wide),
          (2000 - desktopMaterialContentMaxWidth) / 2,
          reason: 'desktop: $desktop, wide: $wide',
        );
      }
    });
  });

  group('player panes', () {
    test('a large nearly square window holds two panes either way', () {
      expect(playerLandscape(const Size(852, 393)), isTrue);
      expect(playerLandscape(const Size(393, 852)), isFalse);
      expect(playerLandscape(const Size(673, 841)), isTrue);
      expect(playerLandscape(const Size(750, 832)), isTrue);
      expect(playerLandscape(const Size(832, 750)), isTrue);
      expect(playerLandscape(const Size(820, 1180)), isFalse);
      expect(playerLandscape(const Size(1032, 1376)), isFalse);
      expect(playerLandscape(const Size(500, 560)), isFalse);
    });
  });

  group('player cover', () {
    test('a tablet takes a larger cover than a phone', () {
      expect(playerCoverMaxSize(const Size(393, 852)), 360);
      expect(playerCoverMaxSize(const Size(852, 393)), 360);
      expect(playerCoverMaxSize(const Size(1016, 1524)), 520);
      expect(playerCoverMaxSize(const Size(1524, 1016)), 520);
    });

    test('the cover keeps its size on screen at another Interface size', () {
      // A 393 wide phone at 80% lays out 491 wide, at 130% 302 wide.
      expect(playerCoverMaxSize(const Size(491.25, 1065), userScale: 0.8), 450);
      expect(
        playerCoverMaxSize(const Size(302.3, 655.4), userScale: 1.3),
        closeTo(360 / 1.3, 0.001),
      );
      // A large phone made smaller is still a phone, a small tablet made
      // larger still a tablet.
      expect(playerCoverMaxSize(const Size(600, 1300), userScale: 0.8), 450);
      expect(playerCoverMaxSize(const Size(500, 800), userScale: 1.3), 400);
    });
  });

  group('adaptive UI scale', () {
    test('keeps phone density unchanged', () {
      expect(adaptiveUiScaleForSize(const Size(430, 932)), 1);
    });

    test('enlarges compact and large tablet touch surfaces', () {
      expect(adaptiveUiScaleForSize(const Size(700, 1000)), 1.1);
      expect(adaptiveUiScaleForSize(const Size(1024, 1366)), 1.2);
      expect(adaptiveUiScaleForSize(const Size(1366, 1024)), 1.2);
    });

    test('keeps the sizes of the Mornye style on every tablet', () {
      for (final size in const [Size(700, 1000), Size(1210, 834)]) {
        expect(adaptiveUiScaleForSize(size, mornye: true), 1);
      }
    });

    test('keeps desktop-width windows at native density', () {
      expect(adaptiveUiScaleForSize(const Size(1440, 900)), 1);
    });

    testWidgets('reflows the tablet viewport and preserves touch mapping', (
      tester,
    ) async {
      tester.view.physicalSize = const Size(2048, 2732);
      tester.view.devicePixelRatio = 2;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      Size? innerSize;
      var taps = 0;
      await tester.pumpWidget(
        MediaQuery(
          data: MediaQueryData.fromView(tester.view),
          child: Directionality(
            textDirection: TextDirection.ltr,
            child: AdaptiveUiScaler(
              child: Builder(
                builder: (context) {
                  innerSize = MediaQuery.sizeOf(context);
                  return Align(
                    alignment: Alignment.topLeft,
                    child: GestureDetector(
                      behavior: HitTestBehavior.opaque,
                      onTap: () => taps++,
                      child: const SizedBox.square(dimension: 100),
                    ),
                  );
                },
              ),
            ),
          ),
        ),
      );

      expect(innerSize!.width, closeTo(1024 / 1.2, 0.01));
      expect(innerSize!.height, closeTo(1366 / 1.2, 0.01));
      await tester.tapAt(const Offset(110, 110));
      await tester.pump();
      expect(taps, 1);
    });

    testWidgets('applies the Interface size on phones and keeps app state', (
      tester,
    ) async {
      tester.view.physicalSize = const Size(1080, 2340);
      tester.view.devicePixelRatio = 3;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      Size? innerSize;
      double? innerScale;
      double? innerUserScale;
      final counterKey = GlobalKey<_CounterState>();
      Widget app(double userScale) => MediaQuery(
        data: MediaQueryData.fromView(tester.view),
        child: Directionality(
          textDirection: TextDirection.ltr,
          child: AdaptiveUiScaler(
            userScale: userScale,
            child: Builder(
              builder: (context) {
                innerSize = MediaQuery.sizeOf(context);
                innerScale = AdaptiveUiScale.of(context);
                innerUserScale = AdaptiveUiScale.userOf(context);
                return _Counter(key: counterKey);
              },
            ),
          ),
        ),
      );

      await tester.pumpWidget(app(1));
      expect(innerSize, const Size(360, 780));
      expect(innerScale, 1);
      expect(find.byType(FittedBox), findsNothing);
      counterKey.currentState!.increment();

      await tester.pumpWidget(app(0.9));
      expect(innerSize!.width, closeTo(400, 0.01));
      expect(innerSize!.height, closeTo(780 / 0.9, 0.01));
      expect(innerScale, 0.9);
      expect(innerUserScale, 0.9);
      expect(counterKey.currentState!.count, 1);

      await tester.pumpWidget(app(1));
      expect(innerSize, const Size(360, 780));
      expect(counterKey.currentState!.count, 1);
    });

    testWidgets('keeps the macOS title bar row at its native size', (
      tester,
    ) async {
      late double height;
      late double controlsWidth;
      await tester.pumpWidget(
        AdaptiveUiScale(
          scale: 0.8,
          child: Builder(
            builder: (context) {
              height = desktopTitleBarHeightFor(context);
              controlsWidth = desktopWindowControlsWidthFor(context);
              return const SizedBox();
            },
          ),
        ),
      );
      expect(height * 0.8, closeTo(desktopTitleBarHeight, 0.001));
      expect(controlsWidth * 0.8, closeTo(desktopWindowControlsWidth, 0.001));
    });
  });
}

class _Counter extends StatefulWidget {
  const _Counter({super.key});

  @override
  State<_Counter> createState() => _CounterState();
}

class _CounterState extends State<_Counter> {
  int count = 0;

  void increment() => setState(() => count++);

  @override
  Widget build(BuildContext context) => Text('$count');
}

/// A page whose content sits in columns or tables.
class _WidePage extends StatelessWidget implements WideContentPage {
  const _WidePage({required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) => child;
}
