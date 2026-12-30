import 'dart:async';
import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mornye/l10n/l10n.dart';
import 'package:mornye/providers/download_history_provider.dart';
import 'package:mornye/providers/settings_provider.dart';
import 'package:mornye/routes/mornye_zoom_route.dart';
import 'package:mornye/screens/settings/places/pictures/picture_facts.dart';
import 'package:mornye/screens/settings/places/place_parts.dart';
import 'package:mornye/screens/settings/places/place_tile.dart';
import 'package:mornye/screens/settings/places/settings_place.dart';
import 'package:mornye/screens/settings/settings_tab.dart';
import 'package:mornye/services/cache_overview.dart';
import 'package:mornye/theme/app_motion.dart';
import 'package:mornye/theme/app_theme.dart';
import 'package:mornye/theme/material_motion.dart';
import 'package:mornye/theme/page_transitions.dart';
import 'package:mornye/utils/image_cache_utils.dart';
import 'package:mornye/widgets/album_detail_header.dart';
import 'package:mornye/widgets/app_bottom_sheet.dart';
import 'package:mornye/widgets/cached_cover_image.dart';
import 'package:mornye/widgets/collection_hero/collection_hero.dart';
import 'package:mornye/widgets/collection_scaffold.dart';
import 'package:mornye/widgets/expressive_pressable.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../test/support/fixed_motion_profile.dart';
import '../test/support/fixed_settings.dart';
import 'performance_probe.dart';

class _Cache extends CacheOverviewNotifier {
  @override
  Future<void> ensure() async {}
}

class _History extends DownloadHistoryNotifier {
  @override
  DownloadHistoryState build() => DownloadHistoryState();
}

/// A new local picture on each launch. Only the row's thumbnail is visible
/// before the tap. The album opens with the production cover and palette jobs.
Future<File> _artwork(Directory directory) async {
  final recorder = ui.PictureRecorder();
  final canvas = Canvas(recorder);
  const bounds = Rect.fromLTWH(0, 0, 2400, 2400);
  final shader = const LinearGradient(
    colors: [Colors.teal, Colors.amber, Colors.indigo],
    begin: Alignment.topLeft,
    end: Alignment.bottomRight,
  ).createShader(bounds);
  canvas.drawRect(bounds, Paint()..shader = shader);
  final picture = recorder.endRecording();
  final image = await picture.toImage(2400, 2400);
  final bytes = await image.toByteData(format: ui.ImageByteFormat.png);
  image.dispose();
  picture.dispose();
  shader.dispose();
  return File(
    '${directory.path}/cover.png',
  ).writeAsBytes(bytes!.buffer.asUint8List());
}

class _Push extends NavigatorObserver {
  TransitionRoute<dynamic>? route;

  @override
  void didPush(Route<dynamic> route, Route<dynamic>? previousRoute) {
    if (previousRoute != null && route is TransitionRoute<dynamic>) {
      this.route = route;
    }
  }
}

Widget _album(File cover, GlobalKey anchor) => CollectionTint(
  source: cover.path,
  child: Scaffold(
    key: anchor,
    body: CustomScrollView(
      slivers: [
        AlbumDetailHeader(
          title: 'Collection',
          paletteSource: cover.path,
          hero: HeroPictureKind.cover,
          expandedHeight: 500,
          showTitleInAppBar: false,
          background: const SizedBox.shrink(),
          coverBuilder: (context, side) => Image.file(
            cover,
            cacheWidth: detailHeaderCoverCacheWidth(context),
            fit: BoxFit.cover,
          ),
        ),
        SliverList.builder(
          itemCount: 60,
          itemBuilder: (_, i) => ListTile(title: Text('Track $i')),
        ),
      ],
    ),
  ),
);

Widget _home(BuildContext context, File cover, GlobalKey anchor) => Scaffold(
  body: SafeArea(
    child: ListView(
      children: [
        MornyeZoomSource(
          radius: 16,
          child: ExpressivePressable(
            onTap: () =>
                pushCardPage<void>(context, (_) => _album(cover, anchor)),
            child: AlbumCoverPress(
              source: cover.path,
              child: ListTile(
                leading: Image.file(cover, cacheWidth: 128),
                title: const Text('Album'),
              ),
            ),
          ),
        ),
        ExpressivePressable(
          onTap: () => Navigator.of(context).push(
            SteadyPageRoute<void>(
              builder: (_) =>
                  Scaffold(key: anchor, body: const SettingsTab(asPage: true)),
            ),
          ),
          child: const ListTile(title: Text('Settings')),
        ),
        ExpressivePressable(
          onTap: () => showAppModalBottomSheet<void>(
            context: context,
            showDragHandle: true,
            builder: (_) => Column(
              key: anchor,
              mainAxisSize: MainAxisSize.min,
              children: [
                for (var i = 0; i < 5; i++)
                  ListTile(
                    leading: const Icon(Icons.music_note),
                    title: Text('Option $i'),
                  ),
              ],
            ),
          ),
          child: const ListTile(title: Text('Menu')),
        ),
      ],
    ),
  ),
);

/// Measure the very first visit separately. A warmup would hide a wait for
/// the cover or the first layout. Sample the real route after each framework
/// frame, never asking for extra frames or timing a Hero's offstage value.
void main() {
  final binding = PerformanceTestBinding.ensureInitialized();
  // Run the card round trips separately so they cannot warm the main probe.
  const pictures = bool.fromEnvironment('MORNYE_MOTION_PICTURES');
  const roundTrips = bool.fromEnvironment('MORNYE_MOTION_ROUND_TRIPS');
  const generalFirst = bool.fromEnvironment('MORNYE_MOTION_GENERAL_FIRST');
  // A different first route helps separate the first layout and shader
  // work from the cost of decoding the album cover.
  const first = String.fromEnvironment(
    'MORNYE_MOTION_FIRST_TARGET',
    defaultValue: 'Album',
  );
  const targets = ['Album', 'Settings', 'Menu'];
  // Vary only the idle time on the landing page to separate engine
  // startup work from the cost of opening the first card.
  const initialWaitMs = int.fromEnvironment(
    'MORNYE_MOTION_FIRST_WAIT_MS',
    defaultValue: 800,
  );
  const requested = String.fromEnvironment(
    'MORNYE_MOTION_TIERS',
    defaultValue: 'mid',
  );
  for (final name in requested.split(',')) {
    testWidgets('Material first and repeated taps ($name)', (tester) async {
      final tier = MaterialMotionTier.values.byName(name);
      final probe = PerformanceProbe(binding, tester, suite: 'first_tap_$name');
      SharedPreferences.setMockInitialValues({});
      final directory = await Directory.systemTemp.createTemp('first_tap');
      addTearDown(() => directory.delete(recursive: true));
      final cover = pictures ? null : await _artwork(directory);
      final observer = _Push();
      final anchor = GlobalKey();
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            ...fixedMotionProfile,
            if (pictures) downloadHistoryProvider.overrideWith(_History.new),
            settingsProvider.overrideWith(FixedSettingsNotifier.new),
            settingsLinkInUseProvider.overrideWithValue(false),
            pictureFactsProvider.overrideWithValue(const PictureFacts()),
            cacheOverviewProvider.overrideWith(_Cache.new),
          ],
          child: MaterialApp(
            navigatorObservers: [observer],
            theme: AppTheme.dark(),
            locale: const Locale('en'),
            localizationsDelegates: appLocalizationsDelegates,
            supportedLocales: AppLocalizations.supportedLocales,
            builder: (_, child) =>
                MaterialMotionScope(tier: tier, child: child!),
            home: cover == null
                ? const Scaffold(body: SettingsTab(asPage: true))
                : Builder(builder: (context) => _home(context, cover, anchor)),
          ),
        ),
      );
      // A cold engine can still be creating its first surface when the
      // delay ends. Wait for the home frame only, without visiting a target.
      await Future.wait([
        probe.wait(const Duration(milliseconds: initialWaitMs)),
        binding.waitUntilFirstFrameRasterized.timeout(
          const Duration(seconds: 10),
        ),
      ]);
      final results = <Map<String, Object>>[];
      final timings = <ui.FrameTiming>[];
      void record(List<ui.FrameTiming> batch) => timings.addAll(batch);
      Future<void> measure(
        String target,
        int visit,
        TestGesture? finger,
      ) async {
        final closing = finger == null;
        final trackBounds = !pictures && !target.startsWith('Appearance');
        // The route's first offstage build can precede the first position
        // sample. Keep the last vsync before release to find it in frames.
        final previous = binding.currentSystemFrameTimeStamp;
        final clock = Stopwatch()..start();
        final positions = <List<num>>[];
        final rates = <List<num>>[];
        final bounds = <List<num>>[];
        final settled = Completer<void>();
        void sample(Duration _) {
          if (!clock.isRunning) return;
          final route = observer.route;
          final animation = route is SteadyStartRoute
              ? route.entranceAnimation
              : route?.animation;
          // The rate published after a visit can be the idle rate. Keep
          // changes alongside the actual vsync intervals during motion.
          final rate = tester.view.display.refreshRate;
          if (rates.isEmpty || rates.last.last != rate) {
            rates.add([positions.length, rate]);
          }
          positions.add([
            clock.elapsedMicroseconds,
            binding.currentSystemFrameTimeStamp.inMicroseconds,
            closing ? 1 - (animation?.value ?? 0) : animation?.value ?? 0,
          ]);
          // Position after easing, including the sheet's own curve. The
          // nested Appearance route grows inside an already open Scaffold.
          if (trackBounds && route is ModalRoute<dynamic> && !route.offstage) {
            final box = anchor.currentContext?.findRenderObject();
            if (box is RenderBox && box.attached && box.hasSize) {
              final rect = MatrixUtils.transformRect(
                box.getTransformTo(null),
                Offset.zero & box.size,
              );
              if (rect.isFinite) {
                bounds.add([
                  positions.length - 1,
                  rect.left,
                  rect.top,
                  rect.width,
                  rect.height,
                ]);
              }
            }
          }
          if (closing
              ? animation == null || animation.isDismissed
              : animation?.isCompleted == true) {
            settled.complete();
          } else {
            binding.addPostFrameCallback(sample);
          }
        }

        binding.addPostFrameCallback(sample);
        try {
          if (finger == null) {
            observer.navigator!.pop();
          } else {
            await finger.up();
          }
          await probe.wait(const Duration(milliseconds: 1000));
          // A busy emulator can take longer than a second to finish the
          // first route. Include all its frames before measuring the next.
          await settled.future.timeout(const Duration(seconds: 5));
        } finally {
          clock.stop();
        }
        if (!closing) expect(observer.route?.isCurrent, isTrue);
        expect(positions.last.last, 1);
        if (trackBounds) expect(bounds, isNotEmpty);
        final first = positions.firstWhere((p) => p.last > 0).first;
        final half = positions.firstWhere((p) => p.last >= 0.5).first;
        debugPrint(
          'TAP $name $target $visit $first $half ${positions.last.first}',
        );
        results.add({
          'target': target,
          'visit': visit,
          'previous_vsync_us': previous.inMicroseconds,
          'first_motion_us': first,
          'half_motion_us': half,
          'positions': positions,
          'display_rates': rates,
          'bounds': bounds,
        });
      }

      Future<void> tap(Finder control, String target, int visit) async {
        observer.route = null;
        final finger = await tester.startGesture(tester.getCenter(control));
        await probe.wait(const Duration(milliseconds: 65));
        await measure(target, visit, finger);
        final pushed = observer.route!;
        final closed = pushed.completed;
        if (target == 'Settings') {
          final tile = find.byWidgetPredicate(
            (widget) =>
                widget is PlaceTileBox &&
                widget.place == SettingsPlace.appearance,
          );
          await tap(tile, 'Appearance', visit);
          // The nested push replaced the observer's route. Sample the
          // original Settings page when its own return starts.
          observer.route = pushed;
        }
        if (pictures || roundTrips) {
          await measure('$target back', visit, null);
        } else {
          observer.navigator!.pop();
          await probe.wait(const Duration(milliseconds: 720));
        }
        await closed.timeout(const Duration(seconds: 5));
      }

      binding.addTimingsCallback(record);
      try {
        if (pictures) {
          const places = [SettingsPlace.lyrics, SettingsPlace.general];
          for (final place in generalFirst ? places.reversed : places) {
            final tile = find.byWidgetPredicate(
              (widget) => widget is PlaceTileBox && widget.place == place,
            );
            await tester.ensureVisible(tile);
            await probe.wait(const Duration(milliseconds: 350));
            for (var visit = 1; visit <= 3; visit++) {
              expect(tile.hitTestable(), findsOneWidget);
              await tap(tile, place.name, visit);
              expect(observer.navigator!.canPop(), isFalse);
            }
          }
        } else {
          expect(targets, contains(first));
          for (final target in [first, ...targets.where((t) => t != first)]) {
            for (var visit = 1; visit <= 3; visit++) {
              await tap(find.text(target), target, visit);
              expect(observer.navigator!.canPop(), isFalse);
            }
          }
        }
        await probe.wait(const Duration(milliseconds: 1100));
      } finally {
        binding.removeTimingsCallback(record);
      }
      expect(timings, isNotEmpty);
      await tester.pumpWidget(const SizedBox.shrink());
      await probe.finish(
        metadata: {
          'initial_wait_ms': initialWaitMs,
          'scope': pictures
              ? 'Settings cards from finger up or pop to route progress after paint.'
              : roundTrips
              ? 'Push and pop progress after paint, including the return from Settings.'
              : 'Pointer release to route progress after layout and paint. No display latency.',
          'position_columns': ['elapsed_us', 'vsync_us', 'route_progress'],
          'display_rate_columns': ['sample', 'reported_hz'],
          'bounds_columns': [
            'sample',
            'left_dp',
            'top_dp',
            'width_dp',
            'height_dp',
          ],
          'visits': results,
          'frame_columns': ['vsync_us', 'build_us', 'raster_us'],
          'frames': [
            for (final frame in timings)
              [
                frame.timestampInMicroseconds(ui.FramePhase.vsyncStart),
                frame.buildDuration.inMicroseconds,
                frame.rasterDuration.inMicroseconds,
              ],
          ],
        },
      );
    });
  }
}
