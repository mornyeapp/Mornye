import 'package:audio_service/audio_service.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mornye/l10n/l10n.dart';
import 'package:mornye/providers/download_history_provider.dart';
import 'package:mornye/providers/library_collections_provider.dart';
import 'package:mornye/providers/music_player_provider.dart';
import 'package:mornye/providers/runtime_profile_provider.dart';
import 'package:mornye/providers/settings_provider.dart';
import 'package:mornye/screens/now_playing_screen.dart';
import 'package:mornye/theme/app_theme.dart';
import 'package:mornye/theme/material_motion.dart';
import 'package:mornye/theme/page_transitions.dart';
import 'package:mornye/widgets/expressive_navigation_bar.dart';
import 'package:mornye/widgets/mini_player.dart';
import 'package:mornye/widgets/player_underlay.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../test/support/fixed_settings.dart';
import 'performance_probe.dart';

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

/// The production player over a short list. No files, playback or network.
Widget _app(GlobalKey<NavigatorState> navigator, MaterialMotionTier tier) =>
    ProviderScope(
      overrides: [
        currentMediaItemProvider.overrideWithBuild(
          (ref, notifier) => Stream.value(_item),
        ),
        playQueueProvider.overrideWith((ref) => Stream.value([_item])),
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

void main() {
  final binding = PerformanceTestBinding.ensureInitialized();
  const requested = String.fromEnvironment(
    'MORNYE_MOTION_TIERS',
    defaultValue: 'flagship',
  );
  for (final name in requested.split(',')) {
    final tier = MaterialMotionTier.values.byName(name);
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
      await tester.pumpWidget(_app(navigation, tier));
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
