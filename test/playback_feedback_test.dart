import 'dart:async';

import 'package:audio_service/audio_service.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mornye/l10n/l10n.dart';
import 'package:mornye/providers/music_player_provider.dart';
import 'package:mornye/services/music_playback_deck.dart'
    show UsbDsdUnavailable, UsbOutputUnavailable;
import 'package:mornye/services/music_player_runtime.dart';
import 'package:mornye/theme/mornye_theme.dart';
import 'package:mornye/utils/user_facing_error.dart';
import 'package:mornye/widgets/app_snack_bar.dart';
import 'package:mornye/widgets/mornye_chrome.dart';
import 'package:mornye/widgets/playback_feedback.dart';

void main() {
  test('an incomplete file gives localized advice to copy it again', () async {
    final id = await AppLocalizations.delegate.load(const Locale('id'));
    final en = await AppLocalizations.delegate.load(const Locale('en'));
    expect(id.errorMessage(noPlayableAudioMessage), contains('salin ulang'));
    expect(en.errorMessage(noPlayableAudioMessage), en.errorNoPlayableAudio);
  });

  for (final mornye in [false, true]) {
    testWidgets('playback errors show themed feedback (Mornye: $mornye)', (
      tester,
    ) async {
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      final runtime = MusicPlayerRuntime();
      addTearDown(runtime.dispose);
      final states = StreamController<PlaybackState>();
      addTearDown(states.close);
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            musicPlayerRuntimeProvider.overrideWithValue(runtime),
            playbackStateProvider.overrideWith((_) => states.stream),
          ],
          child: MaterialApp(
            localizationsDelegates: appLocalizationsDelegates,
            supportedLocales: AppLocalizations.supportedLocales,
            theme: mornye ? MornyeTheme.build(Brightness.dark) : ThemeData(),
            builder: (_, child) =>
                AppScaffoldMessenger(child: PlaybackFeedback(child: child!)),
            home: const Scaffold(body: SizedBox.expand()),
          ),
        ),
      );
      await tester.pumpAndSettle();
      final failed = PlaybackState(
        processingState: AudioProcessingState.error,
        errorCode: 1,
        errorMessage: 'Audio output failed',
      );
      states.add(failed);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 350));
      await tester.pumpAndSettle();
      expect(
        find.text('Cannot open file: Audio output failed'),
        findsOneWidget,
      );
      expect(
        find.byType(MornyeGlassPanel),
        mornye ? findsOneWidget : findsNothing,
      );
      await tester.pump(const Duration(seconds: 4));
      await tester.pumpAndSettle();
      states.add(failed.copyWith(updatePosition: const Duration(seconds: 1)));
      await tester.pumpAndSettle();
      expect(find.text('Cannot open file: Audio output failed'), findsNothing);
      expect(tester.takeException(), isNull);
    });

    testWidgets(
      'superseded errors do not linger after playback recovers ($mornye)',
      (tester) async {
        tester.binding.handleAppLifecycleStateChanged(
          AppLifecycleState.resumed,
        );
        final runtime = MusicPlayerRuntime();
        addTearDown(runtime.dispose);
        final states = StreamController<PlaybackState>();
        addTearDown(states.close);
        await tester.pumpWidget(
          ProviderScope(
            overrides: [
              musicPlayerRuntimeProvider.overrideWithValue(runtime),
              playbackStateProvider.overrideWith((_) => states.stream),
            ],
            child: MaterialApp(
              localizationsDelegates: appLocalizationsDelegates,
              supportedLocales: AppLocalizations.supportedLocales,
              theme: mornye ? MornyeTheme.build(Brightness.dark) : ThemeData(),
              builder: (_, child) =>
                  AppScaffoldMessenger(child: PlaybackFeedback(child: child!)),
              home: const Scaffold(body: SizedBox.expand()),
            ),
          ),
        );
        await tester.pumpAndSettle();
        final failed = PlaybackState(
          processingState: AudioProcessingState.error,
          errorCode: 1,
          errorMessage: 'Cancelled source',
        );
        final ready = PlaybackState(
          processingState: AudioProcessingState.ready,
          playing: true,
        );
        states.add(failed);
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 100));
        states.add(ready);
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 400));
        expect(find.text('Cannot open file: Cancelled source'), findsNothing);

        // A lasting failure is still visible, then clears when playback works.
        states.add(failed);
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 350));
        await tester.pumpAndSettle();
        expect(find.text('Cannot open file: Cancelled source'), findsOneWidget);
        states.add(ready);
        await tester.pumpAndSettle();
        expect(find.text('Cannot open file: Cancelled source'), findsNothing);
        expect(tester.takeException(), isNull);
      },
    );

    testWidgets('muted feedback is transient and themed (Mornye: $mornye)', (
      tester,
    ) async {
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      addTearDown(
        () => tester.binding.handleAppLifecycleStateChanged(
          AppLifecycleState.resumed,
        ),
      );
      final runtime = MusicPlayerRuntime();
      addTearDown(runtime.dispose);
      // Notices emitted before the shell mounts must not be replayed.
      runtime.notifyMutedPlayback();
      final message = mornye
          ? 'Volume media nol. Lagu dijeda. Tekan play lagi untuk tetap memutar.'
          : 'Media volume is zero. Playback paused. Press play again to continue.';
      await tester.pumpWidget(
        ProviderScope(
          overrides: [musicPlayerRuntimeProvider.overrideWithValue(runtime)],
          child: MaterialApp(
            locale: Locale(mornye ? 'id' : 'en'),
            localizationsDelegates: appLocalizationsDelegates,
            supportedLocales: AppLocalizations.supportedLocales,
            theme: mornye ? MornyeTheme.build(Brightness.dark) : ThemeData(),
            builder: (_, child) =>
                AppScaffoldMessenger(child: PlaybackFeedback(child: child!)),
            home: const Scaffold(body: SizedBox.expand()),
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text(message), findsNothing);
      runtime.notifyMutedPlayback();
      await tester.pumpAndSettle();
      expect(find.text(message), findsOneWidget);
      expect(
        find.byType(MornyeGlassPanel),
        mornye ? findsOneWidget : findsNothing,
      );
      await tester.pump(const Duration(seconds: 4));
      await tester.pumpAndSettle();
      expect(find.text(message), findsNothing);

      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
      runtime.notifyMutedPlayback();
      await tester.pumpAndSettle();
      expect(find.text(message), findsNothing);
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      await tester.pumpAndSettle();
      expect(find.text(message), findsNothing);
      // A later mute episode may emit the exact same warning again.
      runtime.notifyMutedPlayback();
      await tester.pumpAndSettle();
      expect(find.text(message), findsOneWidget);
      expect(tester.takeException(), isNull);
    });
  }

  testWidgets('an unplayable format is named instead of the raw error', (
    tester,
  ) async {
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    final runtime = MusicPlayerRuntime();
    addTearDown(runtime.dispose);
    final states = StreamController<PlaybackState>();
    addTearDown(states.close);
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          musicPlayerRuntimeProvider.overrideWithValue(runtime),
          playbackStateProvider.overrideWith((_) => states.stream),
        ],
        child: MaterialApp(
          localizationsDelegates: appLocalizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          builder: (_, child) =>
              AppScaffoldMessenger(child: PlaybackFeedback(child: child!)),
          home: const Scaffold(body: SizedBox.expand()),
        ),
      ),
    );
    await tester.pumpAndSettle();
    const skipped =
        "This format can't be played on this device: APE. "
        'Playing the next song.';
    runtime.notifyUnplayableSong('APE', skipped: true);
    await tester.pumpAndSettle();
    expect(find.text(skipped), findsOneWidget);
    await tester.pump(const Duration(seconds: 4));
    await tester.pumpAndSettle();
    expect(find.text(skipped), findsNothing);

    // Playback stops on the last song; its error needs no second notice.
    runtime.notifyUnplayableSong('WavPack', skipped: false);
    states.add(
      PlaybackState(
        processingState: AudioProcessingState.error,
        errorCode: 1,
        errorMessage: 'Cannot Open',
      ),
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 350));
    await tester.pumpAndSettle();
    expect(
      find.text("This format can't be played on this device: WavPack"),
      findsOneWidget,
    );
    expect(find.text('Cannot open file: Cannot Open'), findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets('a song whose file is gone is named when it leaves the queue', (
    tester,
  ) async {
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    final runtime = MusicPlayerRuntime();
    addTearDown(runtime.dispose);
    await tester.pumpWidget(
      ProviderScope(
        overrides: [musicPlayerRuntimeProvider.overrideWithValue(runtime)],
        child: MaterialApp(
          locale: const Locale('en'),
          localizationsDelegates: appLocalizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          builder: (_, child) =>
              AppScaffoldMessenger(child: PlaybackFeedback(child: child!)),
          home: const Scaffold(body: SizedBox.expand()),
        ),
      ),
    );
    await tester.pumpAndSettle();
    runtime.notifyMissingSong('Gone Song');
    await tester.pumpAndSettle();
    expect(
      find.text(
        'The file of Gone Song is gone, so it was taken out of the queue',
      ),
      findsOneWidget,
    );
    await tester.pump(const Duration(seconds: 4));
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
  });

  testWidgets('a Material phone names a failed song and a missing output', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    final runtime = MusicPlayerRuntime();
    addTearDown(runtime.dispose);
    final states = StreamController<PlaybackState>();
    addTearDown(states.close);
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          musicPlayerRuntimeProvider.overrideWithValue(runtime),
          playbackStateProvider.overrideWith((_) => states.stream),
        ],
        child: MaterialApp(
          locale: const Locale('en'),
          localizationsDelegates: appLocalizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          builder: (_, child) =>
              AppScaffoldMessenger(child: PlaybackFeedback(child: child!)),
          home: const Scaffold(body: SizedBox.expand()),
        ),
      ),
    );
    await tester.pumpAndSettle();

    Future<void> fail(String message) async {
      states.add(
        PlaybackState(
          processingState: AudioProcessingState.error,
          errorCode: 1,
          errorMessage: message,
        ),
      );
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 350));
      await tester.pumpAndSettle();
    }

    await fail('Audio output failed');
    expect(
      find.text("Couldn't play this song. Audio output failed"),
      findsOneWidget,
    );
    expect(find.textContaining('Cannot open file'), findsNothing);

    // The deck's own words for a DSD song without a direct USB output.
    await fail(UsbDsdUnavailable().toString());
    expect(
      find.text(
        'This DSD format or connected DAC is not supported. Playback stopped.',
      ),
      findsOneWidget,
    );
    expect(find.textContaining('direct USB output'), findsNothing);
    final l10n = lookupAppLocalizations(const Locale('en'));
    for (final (code, label) in [
      ('software_volume_failed', l10n.usbSoftwareVolumeFailed),
      ('software_volume_dsd', l10n.usbSoftwareVolumeDsd),
    ]) {
      await fail(UsbOutputUnavailable(code).toString());
      expect(find.text(label), findsOneWidget);
      expect(find.textContaining(code), findsNothing);
    }
    await tester.pump(const Duration(seconds: 4));
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
  });
}
