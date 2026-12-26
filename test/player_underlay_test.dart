import 'package:flutter/rendering.dart' show RenderTransform;
import 'package:flutter_test/flutter_test.dart';
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mornye/routes/now_playing_route.dart';
import 'package:mornye/theme/material_motion.dart';
import 'package:mornye/utils/raster_snapshots.dart';
import 'package:mornye/widgets/motion_header_banner.dart';
import 'package:mornye/widgets/player_underlay.dart';

void main() {
  tearDown(() {
    NowPlayingRoute.moving.value = false;
    NowPlayingRoute.growth.value = 0;
    NowPlayingRoute.coverLanding.value = false;
    MotionHeaderBanner.activeVideoCount.value = 0;
  });

  SnapshotController picture(WidgetTester tester) =>
      tester.widget<SnapshotWidget>(find.byType(SnapshotWidget)).controller;

  testWidgets('the live page follows player growth only when allowed', (
    tester,
  ) async {
    const content = ColoredBox(color: Colors.blue);
    Future<void> show(MaterialMotionTier tier, {bool reduced = false}) =>
        tester.pumpWidget(
          MediaQuery(
            data: MediaQueryData(disableAnimations: reduced),
            child: MaterialMotionScope(
              tier: tier,
              child: const PlayerUnderlay(
                enabled: false,
                motionFilterQuality: FilterQuality.low,
                child: content,
              ),
            ),
          ),
        );

    await show(MaterialMotionTier.low);
    final page = tester.renderObject<RenderTransform>(
      find.byType(PlayerUnderlay),
    );
    final width = tester.getSize(find.byWidget(content)).width;
    void check(double scale) {
      expect(
        tester.getRect(find.byWidget(content)).width,
        closeTo(width * scale, 1e-6),
      );
      expect(page.filterQuality, scale == 1 ? null : FilterQuality.low);
    }

    NowPlayingRoute.growth.value = 0.5;
    await tester.pump();
    check(1);
    await show(MaterialMotionTier.mid);
    check(1);
    await show(MaterialMotionTier.high);
    check(0.97);
    await show(MaterialMotionTier.high, reduced: true);
    check(1);
    NowPlayingRoute.growth.value = 0.75;
    await tester.pump();
    check(1);
    await show(MaterialMotionTier.flagship);
    check(0.955);
    NowPlayingRoute.growth.value = 0;
    await tester.pump();
    check(1);
    expect(tester.renderObject(find.byType(PlayerUnderlay)), same(page));
  });

  testWidgets('the page is a picture only while the player moves', (
    tester,
  ) async {
    await tester.pumpWidget(
      const PlayerUnderlay(child: ColoredBox(color: Colors.blue)),
    );
    expect(picture(tester).allowSnapshotting, isFalse);

    NowPlayingRoute.moving.value = true;
    await tester.pump();
    expect(picture(tester).allowSnapshotting, isTrue);

    NowPlayingRoute.moving.value = false;
    await tester.pump();
    expect(picture(tester).allowSnapshotting, isFalse);
    expect(tester.takeException(), isNull);
  });

  testWidgets(
    'a player picture follows the surface and releases on memory pressure',
    (tester) async {
      const surface = MethodChannel('com.zarz.mornye/surface');
      final messenger = tester.binding.defaultBinaryMessenger;
      messenger.setMockMethodCallHandler(surface, (_) async => true);
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      addTearDown(() {
        messenger.setMockMethodCallHandler(surface, null);
        RasterSnapshots.debugReset();
      });
      await RasterSnapshots.start();
      await tester.pumpWidget(
        const PlayerUnderlay(child: ColoredBox(color: Colors.blue)),
      );
      NowPlayingRoute.moving.value = true;
      await tester.pump();
      final controller = picture(tester);
      expect(controller.allowSnapshotting, isTrue);
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.hidden);
      expect(controller.allowSnapshotting, isFalse);
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      expect(controller.allowSnapshotting, isTrue);
      tester.binding.handleMemoryPressure();
      expect(controller.allowSnapshotting, isFalse);
      MotionHeaderBanner.activeVideoCount.value = 1;
      MotionHeaderBanner.activeVideoCount.value = 0;
      expect(controller.allowSnapshotting, isFalse);
      NowPlayingRoute.moving.value = false;
      NowPlayingRoute.moving.value = true;
      expect(controller.allowSnapshotting, isTrue);
      await tester.pumpWidget(const SizedBox());
      tester.binding.handleMemoryPressure();
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets('a cover that starts or ends its landing takes a new picture', (
    tester,
  ) async {
    await tester.pumpWidget(
      const PlayerUnderlay(child: ColoredBox(color: Colors.blue)),
    );
    NowPlayingRoute.moving.value = true;
    await tester.pump();
    var retaken = 0;
    void count() => retaken++;
    final controller = picture(tester)..addListener(count);

    NowPlayingRoute.coverLanding.value = true;
    expect(retaken, 1);
    await tester.pump();
    NowPlayingRoute.coverLanding.value = false;
    expect(retaken, 2);
    await tester.pump();
    controller.removeListener(count);
    expect(tester.takeException(), isNull);
  });

  testWidgets('a page whose mini player dips is live for the rest of the '
      'move', (tester) async {
    addTearDown(() => NowPlayingRoute.landingDip.value = 0);
    await tester.pumpWidget(
      const PlayerUnderlay(child: ColoredBox(color: Colors.blue)),
    );
    NowPlayingRoute.moving.value = true;
    await tester.pump();
    expect(picture(tester).allowSnapshotting, isTrue);

    NowPlayingRoute.landingDip.value = 4;
    expect(picture(tester).allowSnapshotting, isFalse);
    NowPlayingRoute.landingDip.value = 0;
    await tester.pump();
    expect(picture(tester).allowSnapshotting, isFalse);

    NowPlayingRoute.moving.value = false;
    NowPlayingRoute.moving.value = true;
    expect(picture(tester).allowSnapshotting, isTrue);
    expect(tester.takeException(), isNull);
  });

  testWidgets('a touched page is live for the rest of the move', (
    tester,
  ) async {
    await tester.pumpWidget(
      const Directionality(
        textDirection: TextDirection.ltr,
        child: PlayerUnderlay(child: ColoredBox(color: Colors.blue)),
      ),
    );
    NowPlayingRoute.moving.value = true;
    await tester.pump();
    expect(picture(tester).allowSnapshotting, isTrue);

    final touch = await tester.startGesture(const Offset(100, 100));
    await tester.pump();
    expect(picture(tester).allowSnapshotting, isFalse);
    await touch.up();
    await tester.pump();
    expect(picture(tester).allowSnapshotting, isFalse);

    // The next move takes a picture again.
    NowPlayingRoute.moving.value = false;
    await tester.pump();
    NowPlayingRoute.moving.value = true;
    await tester.pump();
    expect(picture(tester).allowSnapshotting, isTrue);
    expect(tester.takeException(), isNull);
  });

  testWidgets('a touch on a resting page changes nothing', (tester) async {
    await tester.pumpWidget(
      const Directionality(
        textDirection: TextDirection.ltr,
        child: PlayerUnderlay(child: ColoredBox(color: Colors.blue)),
      ),
    );
    await tester.tapAt(const Offset(100, 100));
    await tester.pump();
    NowPlayingRoute.moving.value = true;
    await tester.pump();
    expect(picture(tester).allowSnapshotting, isTrue);
    expect(tester.takeException(), isNull);
  });

  testWidgets('the live filter follows player growth and keeps taps', (
    tester,
  ) async {
    var taps = 0;
    final label = ValueNotifier('First');
    addTearDown(label.dispose);
    Widget shell(FilterQuality? quality) => Directionality(
      textDirection: TextDirection.ltr,
      child: PlayerUnderlay(
        enabled: false,
        motionFilterQuality: quality,
        child: GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTap: () => taps++,
          child: ValueListenableBuilder(
            valueListenable: label,
            builder: (_, text, _) => Center(child: Text(text)),
          ),
        ),
      ),
    );

    await tester.pumpWidget(shell(FilterQuality.low));
    final transform = tester.renderObject<RenderTransform>(
      find.byType(PlayerUnderlay),
    );
    expect(transform.filterQuality, isNull);
    final release = PlayerUnderlay.beginOverlayMotion();
    addTearDown(release);
    await tester.pump();
    expect(transform.filterQuality, isNull);
    release();

    NowPlayingRoute.moving.value = true;
    NowPlayingRoute.growth.value = 0.5;
    await tester.pump();
    expect(transform.filterQuality, FilterQuality.low);
    expect(picture(tester).allowSnapshotting, isFalse);
    label.value = 'Second';
    await tester.pump();
    await tester.tap(find.text('Second'));
    expect(taps, 1);
    expect(picture(tester).allowSnapshotting, isFalse);

    // A shell without a filter still recedes but draws directly.
    final width = tester.getRect(find.byType(GestureDetector).first).width;
    await tester.pumpWidget(shell(null));
    expect(transform.filterQuality, isNull);
    expect(tester.getRect(find.byType(GestureDetector).first).width, width);
    await tester.pumpWidget(shell(FilterQuality.low));
    expect(transform.filterQuality, FilterQuality.low);

    NowPlayingRoute.growth.value = 0;
    await tester.pump();
    expect(transform.filterQuality, isNull);
    expect(tester.takeException(), isNull);
  });

  testWidgets('a disabled underlay always paints the live page', (
    tester,
  ) async {
    await tester.pumpWidget(
      const PlayerUnderlay(
        enabled: false,
        child: ColoredBox(color: Colors.blue),
      ),
    );
    NowPlayingRoute.moving.value = true;
    await tester.pump();
    expect(picture(tester).allowSnapshotting, isFalse);

    await tester.pumpWidget(
      const PlayerUnderlay(child: ColoredBox(color: Colors.blue)),
    );
    expect(picture(tester).allowSnapshotting, isTrue);
    expect(tester.takeException(), isNull);
  });

  testWidgets('a page pictured only for the player scales without a filter', (
    tester,
  ) async {
    Widget shell({required bool pictures}) => MaterialMotionScope(
      tier: MaterialMotionTier.flagship,
      child: PlayerUnderlay(
        enabled: false,
        picturesPlayer: pictures,
        motionFilterQuality: FilterQuality.low,
        child: const ColoredBox(color: Colors.blue),
      ),
    );
    await tester.pumpWidget(shell(pictures: true));
    final page = tester.renderObject<RenderTransform>(
      find.byType(PlayerUnderlay),
    );

    // A sheet leaves the page live.
    final release = PlayerUnderlay.beginOverlayMotion();
    await tester.pump();
    expect(picture(tester).allowSnapshotting, isFalse);
    release();

    NowPlayingRoute.moving.value = true;
    NowPlayingRoute.growth.value = 0.5;
    await tester.pump();
    expect(picture(tester).allowSnapshotting, isTrue);
    expect(page.filterQuality, isNull);

    // Touched, it is live again and moves as before.
    final touch = await tester.startGesture(const Offset(100, 100));
    await tester.pump();
    expect(picture(tester).allowSnapshotting, isFalse);
    expect(page.filterQuality, FilterQuality.low);
    await touch.up();

    NowPlayingRoute.moving.value = false;
    NowPlayingRoute.moving.value = true;
    await tester.pump();
    expect(picture(tester).allowSnapshotting, isTrue);
    await tester.pumpWidget(shell(pictures: false));
    expect(picture(tester).allowSnapshotting, isFalse);
    expect(tester.takeException(), isNull);
  });

  testWidgets('overlapping overlay motions keep the underlay snapshotted until '
      'every overlay settles', (tester) async {
    await tester.pumpWidget(
      const PlayerUnderlay(child: ColoredBox(color: Colors.blue)),
    );
    expect(picture(tester).allowSnapshotting, isFalse);

    final releaseFirst = PlayerUnderlay.beginOverlayMotion();
    final releaseSecond = PlayerUnderlay.beginOverlayMotion();
    await tester.pump();
    expect(picture(tester).allowSnapshotting, isTrue);

    // Idempotent duplicate release must not underflow the ref count.
    releaseFirst();
    releaseFirst();
    await tester.pump();
    expect(picture(tester).allowSnapshotting, isTrue);

    releaseSecond();
    await tester.pump();
    expect(picture(tester).allowSnapshotting, isFalse);
  });

  testWidgets('an active motion video banner keeps the underlay live', (
    tester,
  ) async {
    await tester.pumpWidget(
      const PlayerUnderlay(child: ColoredBox(color: Colors.blue)),
    );
    final release = PlayerUnderlay.beginOverlayMotion();
    addTearDown(release);
    await tester.pump();
    expect(picture(tester).allowSnapshotting, isTrue);

    MotionHeaderBanner.activeVideoCount.value = 1;
    await tester.pump();
    expect(picture(tester).allowSnapshotting, isFalse);

    MotionHeaderBanner.activeVideoCount.value = 0;
    await tester.pump();
    expect(picture(tester).allowSnapshotting, isTrue);
  });
}
