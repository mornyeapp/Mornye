import 'dart:async';
import 'dart:io';

import 'package:audio_service/audio_service.dart';
import 'package:flutter/services.dart' show rootBundle;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mornye/controllers/player_metadata_controller.dart';
import 'package:mornye/l10n/l10n.dart';
import 'package:mornye/providers/download_history_provider.dart';
import 'package:mornye/providers/library_collections_provider.dart';
import 'package:mornye/providers/music_player_provider.dart';
import 'package:mornye/providers/runtime_profile_provider.dart';
import 'package:mornye/providers/settings_provider.dart';
import 'package:mornye/providers/system_volume_provider.dart';
import 'package:mornye/screens/now_playing_screen.dart';
import 'package:mornye/theme/app_theme.dart';
import 'package:mornye/theme/material_motion.dart';
import 'package:mornye/theme/page_transitions.dart';
import 'package:mornye/utils/lyrics_parser.dart';
import 'package:mornye/widgets/expressive_navigation_bar.dart';
import 'package:mornye/widgets/mini_player.dart';
import 'package:mornye/widgets/player_lyrics.dart';
import 'package:mornye/widgets/player_underlay.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../test/support/fixed_settings.dart';
import 'performance_probe.dart';

// Use a landscape tablet with --dart-define=MORNYE_MOTION_WIDE=true.
const _wide = bool.fromEnvironment('MORNYE_MOTION_WIDE');
typedef _NavKey = GlobalKey<NavigatorState>;

const _item = MediaItem(
  id: 'test-item',
  title: 'A long title in the expanded phone player',
  artist: 'Example',
  duration: Duration(minutes: 4),
);

class _History extends DownloadHistoryNotifier {
  @override
  DownloadHistoryState build() => DownloadHistoryState();
}

class _Collections extends LibraryCollectionsNotifier {
  @override
  LibraryCollectionsState build() => LibraryCollectionsState(isLoaded: true);
}

/// The production player over a short list. No playback or network.
Widget _app(_NavKey navigator, MaterialMotionTier tier, MediaItem item) =>
    ProviderScope(
      overrides: [
        currentMediaItemProvider.overrideWithBuild(
          (ref, notifier) => Stream.value(item),
        ),
        playQueueProvider.overrideWith((ref) => Stream.value([item])),
        if (_wide) systemVolumeProvider.overrideWith((ref) => Stream.value(.5)),
        currentQueueIndexProvider.overrideWith((ref) => 0),
        playbackStateProvider.overrideWith((ref) => const Stream.empty()),
        playbackPlayingProvider.overrideWithValue(false),
        playbackLoadingProvider.overrideWithValue(false),
        playbackPositionProvider.overrideWithValue(const Duration(seconds: 42)),
        activeRemotePlaybackProvider.overrideWithValue(null),
        musicPlayerControllerProvider.overrideWithValue(
          MusicPlayerController(),
        ),
        mornyeLiquidGlassProvider.overrideWithValue(false),
        backdropBlurEnabledProvider.overrideWithValue(false),
        downloadHistoryProvider.overrideWith(_History.new),
        libraryCollectionsProvider.overrideWith(_Collections.new),
        settingsProvider.overrideWith(FixedSettingsNotifier.new),
      ],
      child: MaterialApp(
        navigatorKey: navigator,
        theme: AppTheme.dark(),
        locale: const Locale('en'),
        localizationsDelegates: appLocalizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        builder: (_, child) => MaterialMotionScope(
          tier: tier,
          child: PageScalePolicy(
            lowEnd: tier == MaterialMotionTier.low,
            child: child!,
          ),
        ),
        home: Builder(
          builder: (context) => PlayerUnderlay(
            enabled: false,
            motionFilterQuality: PageScalePolicy.filterFor(context),
            child: Scaffold(
              body: Stack(
                children: [
                  ListView(
                    children: [
                      for (var i = 0; i < 24; i++)
                        ListTile(
                          leading: const Icon(Icons.music_note),
                          title: Text('Track number $i'),
                          subtitle: const Text('Example album'),
                        ),
                    ],
                  ),
                  const Align(
                    alignment: Alignment.bottomCenter,
                    child: FloatingChrome(
                      child: MiniPlayer(
                        floating: true,
                        bottomPadding: FloatingChrome.gap,
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );

Future<void> _measureTablet(
  PerformanceTestBinding binding,
  WidgetTester tester,
  MaterialMotionTier tier,
) async {
  SharedPreferences.setMockInitialValues({});
  final probe = PerformanceProbe(
    binding,
    tester,
    suite: 'wide_player_${tier.name}',
  );
  final folder = await Directory.systemTemp.createTemp('wide-player-');
  addTearDown(() => folder.delete(recursive: true));
  final bytes = await rootBundle.load('assets/images/logo.png');
  final cover = await File('${folder.path}/cover.png').writeAsBytes(
    bytes.buffer.asUint8List(bytes.offsetInBytes, bytes.lengthInBytes),
  );
  final item = _item.copyWith(
    artUri: cover.uri,
    extras: {
      'displayMetadata': {
        'lyrics': [
          for (var i = 0; i < 120; i++)
            '[0${i ~/ 30}:${(2 * i % 60).toString().padLeft(2, '0')}.00]Line number $i',
        ].join('\n'),
      },
    },
  );
  final navigation = GlobalKey<NavigatorState>();
  await tester.pumpWidget(_app(navigation, tier, item));
  await probe.wait(const Duration(milliseconds: 800));
  unawaited(
    navigation.currentState!.push<void>(
      MaterialPageRoute(
        builder: (context) => NowPlayingScreen(
          metadataControllerFactory: () => PlayerMetadataController(
            parseLyrics: (raw) async => LyricsParser.parse(raw),
          ),
        ),
      ),
    ),
  );
  await probe.wait(const Duration(milliseconds: 1200));
  final toggle = find.byKey(const ValueKey('material-lyrics-toggle'));
  final picture = find.byKey(const ValueKey('material-player-cover'));
  final position = tester.getCenter(toggle);
  final closed = tester.getRect(picture);
  final movements = <List<List<num>>>[];
  Future<void> turn({required bool reverse}) async {
    final frames = <List<num>>[];
    final box = tester.renderObject<RenderBox>(picture);
    var active = true;
    void sample(Duration _) {
      if (!active || !box.attached) return;
      final origin = box.localToGlobal(Offset.zero);
      frames.add([
        binding.currentSystemFrameTimeStamp.inMicroseconds,
        origin.dx,
        origin.dy,
        box.size.width,
      ]);
      binding.addPostFrameCallback(sample);
    }

    // Record the actual bounds after layout, even on a late frame.
    binding.addPostFrameCallback(sample);
    await tester.tapAt(position);
    await probe.wait(Duration(milliseconds: reverse ? 125 : 850));
    if (!reverse) {
      expect(find.byType(SyncedLyricsView), findsOneWidget);
      expect(tester.getRect(picture).left, greaterThan(closed.right));
    }
    await tester.tapAt(position);
    await probe.wait(const Duration(milliseconds: 850));
    active = false;
    expect(tester.getRect(picture), rectMoreOrLessEquals(closed));
    expect(find.byType(SyncedLyricsView), findsNothing);
    movements.add(frames);
  }

  for (final reverse in [false, true]) {
    await probe.measure(
      reverse ? 'interrupted' : 'open_close',
      () => turn(reverse: reverse),
      warmup: () async {},
    );
  }
  await tester.pumpWidget(const SizedBox.shrink());
  await probe.finish(
    metadata: {
      'cover_columns': ['vsync_us', 'left', 'top', 'side'],
      'cover_runs': movements,
      'scope':
          'Landscape tablet. First round cold, then two more. Same for reversal.',
    },
  );
}

void main() {
  final binding = PerformanceTestBinding.ensureInitialized();
  const requested = String.fromEnvironment(
    'MORNYE_MOTION_TIERS',
    defaultValue: 'flagship',
  );
  for (final name in requested.split(',')) {
    final tier = MaterialMotionTier.values.byName(name);
    if (_wide) {
      testWidgets(
        'Material tablet lyrics and cover ($name)',
        (tester) => _measureTablet(binding, tester, tier),
      );
      continue;
    }
    testWidgets('Material phone player from the mini player ($name)', (
      tester,
    ) async {
      SharedPreferences.setMockInitialValues({});
      final probe = PerformanceProbe(
        binding,
        tester,
        suite: 'material_player_$name',
      );
      final navigation = GlobalKey<NavigatorState>();
      await tester.pumpWidget(_app(navigation, tier, _item));
      await probe.wait(const Duration(milliseconds: 1200));
      final player = find.byType(NowPlayingScreen);
      final mini = find.byType(MiniPlayer);
      final state = tester.state(mini);
      for (final drag in [false, true]) {
        await probe.measure(
          drag ? 'drag_and_close' : 'tap_and_close',
          () async {
            final bar = tester.getRect(
              find.byType(FloatingChromeSurface).first,
            );
            final start = Offset(bar.left + 120, bar.center.dy);
            if (drag) {
              final finger = await tester.startGesture(start);
              for (var i = 0; i < 12; i++) {
                await finger.moveBy(const Offset(0, -20));
                await probe.wait(const Duration(milliseconds: 16));
              }
              await finger.up();
            } else {
              await tester.tapAt(start);
            }
            await probe.wait(const Duration(milliseconds: 1100));
            expect(player, findsOneWidget);
            navigation.currentState!.pop();
            await probe.wait(const Duration(milliseconds: 1100));
            expect(player, findsNothing);
            expect(tester.state(mini), same(state));
          },
        );
      }
      await tester.pumpWidget(const SizedBox.shrink());
      await probe.finish(
        metadata: {
          'tier': name,
          'scope':
              'Portrait phone with a fixed queue, 24 rows and no playback.',
        },
      );
    });
  }
}
