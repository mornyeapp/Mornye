import 'dart:async';

import 'package:cupertino_ui/cupertino_ui.dart' show CupertinoIcons;
import 'package:flutter/gestures.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_3_expressive/material_3_expressive.dart'
    show M3ESliderThumb, M3ESliderValueIndicator;
import 'package:mornye/l10n/l10n.dart';
import 'package:mornye/models/settings.dart';
import 'package:mornye/providers/music_player_provider.dart';
import 'package:mornye/providers/settings_provider.dart';
import 'package:mornye/services/audio_route_info.dart';
import 'package:mornye/services/playback_deck.dart';
import 'package:mornye/services/playback_output_volume.dart';
import 'package:mornye/services/remote_playback.dart';
import 'package:mornye/services/system_volume_service.dart';
import 'package:mornye/theme/mornye_theme.dart';
import 'package:mornye/utils/desktop_platform.dart';
import 'package:mornye/widgets/app_slider.dart';
import 'package:mornye/widgets/motion/glyph_swap.dart';
import 'package:mornye/widgets/player_volume_control.dart';

/// Another device at 80% volume.
class _Remote extends Fake implements RemotePlayback {
  final writes = <double>[];

  @override
  Stream<double> get volumes => Stream.value(0.8);

  @override
  Future<void> setVolume(double value) async => writes.add(value);
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('Android sends the fraction to the active music route', () async {
    const channel = MethodChannel('com.zarz.mornye/audio_route');
    final calls = <MethodCall>[];
    final messenger =
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    messenger.setMockMethodCallHandler(
      channel,
      (call) async => calls.add(call),
    );
    addTearDown(() => messenger.setMockMethodCallHandler(channel, null));
    await setAndroidMusicVolume(0.375);
    expect(calls.single.method, 'setMusicVolume');
    expect(calls.single.arguments, {'fraction': 0.375});
  });

  test('In-app volume writes suppress the system volume panel', () async {
    const channel = MethodChannel('com.kurenai7968.volume_controller.method');
    final calls = <MethodCall>[];
    final messenger =
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    messenger.setMockMethodCallHandler(
      channel,
      (call) async => calls.add(call),
    );
    addTearDown(() => messenger.setMockMethodCallHandler(channel, null));
    final container = ProviderContainer();
    addTearDown(container.dispose);
    await container.read(systemVolumeWriterProvider)(0.7);
    expect(calls.single.method, 'setVolume');
    expect(calls.single.arguments, {'volume': 0.7, 'showSystemUI': false});
  });

  test('Desktop volume writes set the in-app gain, never the system', () async {
    const channel = MethodChannel('com.kurenai7968.volume_controller.method');
    final calls = <MethodCall>[];
    final messenger =
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    messenger.setMockMethodCallHandler(
      channel,
      (call) async => calls.add(call),
    );
    debugDesktopPlatformOverride = true;
    addTearDown(() {
      messenger.setMockMethodCallHandler(channel, null);
      debugDesktopPlatformOverride = null;
      playbackOutputVolume.value = 1;
    });
    final volume = SystemVolumeService();
    final values = <double>[];
    final subscription = volume.changes.listen(values.add);
    addTearDown(subscription.cancel);
    final container = ProviderContainer();
    addTearDown(container.dispose);
    await container.read(systemVolumeWriterProvider)(0.4);
    await Future<void>.delayed(Duration.zero);
    expect(playbackOutputVolume.value, 0.4);
    expect(values, [1, 0.4]);
    expect(calls, isEmpty);
  });

  testWidgets('the compact Mornye capsule fits 35 pt and draws a knob', (
    tester,
  ) async {
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          systemVolumeProvider.overrideWith((ref) => Stream.value(1.0)),
        ],
        child: MaterialApp(
          theme: MornyeTheme.build(Brightness.dark),
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          home: const Scaffold(
            body: Center(
              child: SizedBox(
                width: 174,
                child: PlayerVolumeControl(compact: true),
              ),
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    final slider = find.byType(Slider);
    expect(tester.getSize(slider), const Size(114.5, 35));
    final theme = SliderTheme.of(tester.element(slider));
    expect(theme.thumbShape?.getPreferredSize(true, false), const Size(24, 13));
    expect(theme.trackHeight, 6);
    // At full volume the knob's end meets the track's end.
    final track = theme.trackShape!.getPreferredRect(
      parentBox: tester.renderObject<RenderBox>(slider),
      sliderTheme: theme,
    );
    expect(track.left, 12);
    expect(track.right, 114.5 - 12);
    expect(
      tester.renderObject(slider),
      paints
        ..rrect()
        ..rrect(
          rrect: RRect.fromLTRBR(
            0,
            14.5,
            102.5,
            20.5,
            const Radius.circular(3),
          ),
        )
        ..rrect(color: const Color(0x33000000))
        ..rrect(color: Colors.white),
    );
    expect(tester.takeException(), isNull);
  });

  testWidgets('Slow volume writes coalesce and cannot reset an active drag', (
    tester,
  ) async {
    final writes = <double>[];
    final completions = <Completer<void>>[];
    final volumes = StreamController<double>();
    addTearDown(volumes.close);
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          // The drag crosses the loud volume level, which asks by default.
          initialSettingsProvider.overrideWithValue(
            const AppSettings(confirmLoudVolume: false),
          ),
          systemVolumeProvider.overrideWith((ref) => volumes.stream),
          systemVolumeWriterProvider.overrideWith(
            (ref) => (value) {
              writes.add(value);
              final completion = Completer<void>();
              completions.add(completion);
              return completion.future;
            },
          ),
        ],
        child: MaterialApp(
          // The Mornye glass slider, which reports drag start itself.
          theme: MornyeTheme.build(Brightness.dark),
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          home: const Scaffold(body: PlayerVolumeControl()),
        ),
      ),
    );
    volumes.add(0.5);
    await tester.pumpAndSettle();
    Slider slider() => tester.widget(find.byType(Slider));

    slider().onChangeStart!(0.5);
    slider().onChanged!(0.6);
    slider().onChanged!(0.7);
    slider().onChanged!(0.8);
    await tester.pump();
    expect(writes, [0.6]);
    expect(slider().value, 0.8);

    completions.first.complete();
    await tester.pump();
    expect(writes, [0.6, 0.8]);
    volumes.add(0.6);
    completions.last.complete();
    await tester.pump();
    expect(slider().value, 0.8);

    slider().onChangeEnd!(0.8);
    slider().onChangeStart!(0.8);
    slider().onChanged!(0.9);
    completions.last.complete();
    await tester.pump();
    expect(writes.last, 0.9);
    completions.last.complete();
    await tester.pump();
    expect(slider().value, 0.9);

    slider().onChangeEnd!(0.9);
    volumes.add(0.9);
    completions.last.complete();
    await tester.pump();
    volumes.add(0.3);
    await tester.pumpAndSettle();
    expect(slider().value, 0.3);
    expect(tester.takeException(), isNull);
  });

  for (final mornye in [false, true]) {
    testWidgets(
      'Desktop wheel adjusts volume without scrolling the page ($mornye)',
      (tester) async {
        PlaybackOutputVolumeStore.debugReset();
        debugDesktopPlatformOverride = true;
        playbackOutputVolume.value = 0.5;
        addTearDown(() {
          PlaybackOutputVolumeStore.debugReset();
          debugDesktopPlatformOverride = null;
          playbackOutputVolume.value = 1;
        });
        final scroll = ScrollController();
        addTearDown(scroll.dispose);
        await tester.pumpWidget(
          ProviderScope(
            overrides: [
              systemVolumeProvider.overrideWith(
                (ref) => playbackOutputVolumeChanges(),
              ),
            ],
            child: MaterialApp(
              theme: mornye ? MornyeTheme.build(Brightness.dark) : ThemeData(),
              localizationsDelegates: AppLocalizations.localizationsDelegates,
              supportedLocales: AppLocalizations.supportedLocales,
              home: Scaffold(
                body: ListView(
                  controller: scroll,
                  children: const [
                    PlayerVolumeControl(),
                    SizedBox(height: 2000),
                  ],
                ),
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();
        final icon = find.byIcon(
          mornye ? CupertinoIcons.speaker_3_fill : Icons.volume_up_rounded,
        );
        final position = tester.getCenter(icon);
        void wheel(Offset delta) => tester.binding.handlePointerEvent(
          PointerScrollEvent(position: position, scrollDelta: delta),
        );

        // Repeated events before a rebuild still use the latest app gain.
        for (var i = 0; i < 3; i++) {
          wheel(const Offset(0, -20));
        }
        expect(playbackOutputVolume.value, closeTo(0.65, 0.000001));
        wheel(const Offset(0, 20));
        expect(playbackOutputVolume.value, closeTo(0.6, 0.000001));
        wheel(const Offset(20, 0));
        expect(playbackOutputVolume.value, closeTo(0.6, 0.000001));
        await tester.pumpAndSettle();
        expect(scroll.offset, 0);

        for (var i = 0; i < 30; i++) {
          wheel(const Offset(0, 20));
        }
        expect(playbackOutputVolume.value, 0);
        for (var i = 0; i < 30; i++) {
          wheel(const Offset(0, -20));
        }
        expect(playbackOutputVolume.value, 1);
        await tester.pumpAndSettle();
        expect(scroll.offset, 0);
        expect(tester.takeException(), isNull);
      },
    );
  }

  for (final beside in [false, true]) {
    testWidgets('with another device shown, the slider sets '
        '${beside ? 'this device while it sounds too' : 'that device'}', (
      tester,
    ) async {
      final remote = _Remote();
      final systemWrites = <double>[];
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            activeRemotePlaybackProvider.overrideWithValue(remote),
            soundsBesideRemoteProvider.overrideWithValue(beside),
            systemVolumeProvider.overrideWith((ref) => Stream.value(0.3)),
            systemVolumeWriterProvider.overrideWith(
              (ref) =>
                  (value) async => systemWrites.add(value),
            ),
          ],
          child: MaterialApp(
            localizationsDelegates: AppLocalizations.localizationsDelegates,
            supportedLocales: AppLocalizations.supportedLocales,
            home: const Scaffold(body: PlayerVolumeControl()),
          ),
        ),
      );
      await tester.pumpAndSettle();
      AppSlider slider() => tester.widget(find.byType(AppSlider));
      expect(slider().value, beside ? 0.3 : 0.8);

      final finger = await tester.startGesture(
        tester.getCenter(find.byType(AppSlider)),
      );
      await finger.moveBy(const Offset(20, 0));
      await tester.pump();
      await finger.moveBy(const Offset(-120, 0));
      await tester.pump();
      await finger.up();
      await tester.pumpAndSettle();
      expect(beside ? systemWrites : remote.writes, isNotEmpty);
      expect(beside ? remote.writes : systemWrites, isEmpty);
      expect(tester.takeException(), isNull);
    });
  }

  for (final reducedMotion in [false, true]) {
    testWidgets(
      'Material holds dragged volume (reduced motion: $reducedMotion)',
      (tester) async {
        final writes = <double>[];
        final volumes = StreamController<double>();
        addTearDown(volumes.close);
        await tester.pumpWidget(
          ProviderScope(
            overrides: [
              systemVolumeProvider.overrideWith((ref) => volumes.stream),
              systemVolumeWriterProvider.overrideWith(
                (ref) =>
                    (value) async => writes.add(value),
              ),
            ],
            child: MaterialApp(
              localizationsDelegates: AppLocalizations.localizationsDelegates,
              supportedLocales: AppLocalizations.supportedLocales,
              home: MediaQuery(
                data: MediaQueryData(disableAnimations: reducedMotion),
                child: const Scaffold(body: PlayerVolumeControl()),
              ),
            ),
          ),
        );
        volumes.add(0.5);
        await tester.pumpAndSettle();
        AppSlider slider() => tester.widget(find.byType(AppSlider));
        expect(slider().value, 0.5);

        // A finger on the track: the write finishes and the system echoes an
        // older level, but the thumb stays where the user put it.
        final finger = await tester.startGesture(
          tester.getCenter(find.byType(AppSlider)),
        );
        await finger.moveBy(const Offset(20, 0));
        await tester.pump();
        await finger.moveBy(const Offset(100, 0));
        await tester.pump();
        final draggedVolume = slider().value;
        expect(draggedVolume, greaterThan(0.5));
        expect(writes.last, draggedVolume);
        volumes.add(0.6);
        await tester.pump();
        expect(slider().value, draggedVolume);

        // Once the finger lifts the slider follows the system again.
        await finger.up();
        expect(writes.last, draggedVolume);
        volumes.add(draggedVolume);
        await tester.pumpAndSettle();
        expect(slider().value, draggedVolume);
        volumes.add(0.2);
        await tester.pumpAndSettle();
        expect(slider().value, 0.2);
        expect(tester.takeException(), isNull);
      },
    );
  }

  testWidgets('Material shows the held level as a percentage, above or below', (
    tester,
  ) async {
    /// The gap between the handle and the level's bubble while held.
    Future<double> heldGap({required bool below}) async {
      await tester.pumpWidget(
        ProviderScope(
          key: UniqueKey(),
          overrides: [
            systemVolumeProvider.overrideWith((ref) => Stream.value(0.5)),
            systemVolumeWriterProvider.overrideWith((ref) => (value) async {}),
          ],
          child: MaterialApp(
            localizationsDelegates: AppLocalizations.localizationsDelegates,
            supportedLocales: AppLocalizations.supportedLocales,
            home: Scaffold(
              body: Center(child: PlayerVolumeControl(levelBelow: below)),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      final slider = find.byType(AppSlider);
      final finger = await tester.startGesture(tester.getCenter(slider));
      await finger.moveBy(const Offset(20, 0));
      await tester.pump();
      final value = tester.widget<AppSlider>(slider).value;
      final bubble = find.byType(M3ESliderValueIndicator);
      final level = find.descendant(
        of: bubble,
        matching: find.text('${(value * 100).round()}%'),
      );
      expect(level, findsOneWidget);
      final handle = tester.getRect(find.byType(M3ESliderThumb));
      final shown = tester.getRect(bubble);
      await finger.up();
      await tester.pumpAndSettle();
      expect(level, findsNothing);
      expect(tester.takeException(), isNull);
      return below ? shown.top - handle.bottom : handle.top - shown.bottom;
    }

    final above = await heldGap(below: false);
    expect(above, greaterThan(0));
    // Below, the bubble keeps the same gap off the handle.
    expect(await heldGap(below: true), moreOrLessEquals(above));
  });

  testWidgets('Material swaps the speaker glyph to muted on a spring', (
    tester,
  ) async {
    final volumes = StreamController<double>();
    addTearDown(volumes.close);
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          systemVolumeProvider.overrideWith((ref) => volumes.stream),
          systemVolumeWriterProvider.overrideWith((ref) => (value) async {}),
        ],
        child: MaterialApp(
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          home: const Scaffold(body: Center(child: PlayerVolumeControl())),
        ),
      ),
    );
    volumes.add(0.5);
    await tester.pumpAndSettle();
    Finder speaker(bool muted) => find.byWidgetPredicate(
      (widget) => widget is GlyphSwap && widget.value == muted,
    );
    expect(speaker(false), findsOneWidget);
    volumes.add(0);
    await tester.pumpAndSettle();
    expect(speaker(true), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
}
