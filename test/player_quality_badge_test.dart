import 'dart:async';
import 'dart:ui' as ui;

import 'package:audio_service/audio_service.dart';
import 'package:flutter/services.dart' show rootBundle;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mornye/controllers/player_metadata_controller.dart';
import 'package:mornye/l10n/app_localizations.dart';
import 'package:mornye/models/settings.dart';
import 'package:mornye/providers/music_player_provider.dart';
import 'package:mornye/providers/settings_provider.dart';
import 'package:mornye/services/link/link_source_names.dart';
import 'package:mornye/theme/app_theme.dart';
import 'package:mornye/theme/mornye_theme.dart';
import 'package:mornye/utils/lyrics_parser.dart';
import 'package:mornye/utils/page_choices.dart';
import 'package:mornye/utils/playback_seek_preview.dart';
import 'package:mornye/widgets/app_bottom_sheet.dart';
import 'package:mornye/widgets/centered_between.dart';
import 'package:mornye/widgets/lossless_mark.dart';
import 'package:mornye/widgets/mornye_playback_time.dart';
import 'package:mornye/widgets/mornye_player_slider.dart';
import 'package:mornye/widgets/playback_seek_slider.dart';
import 'package:mornye/widgets/playback_time_builder.dart';
import 'package:mornye/widgets/player_playback_controls.dart';
import 'package:mornye/widgets/slider_hold.dart' show ScrubTime;
import 'package:shared_preferences/shared_preferences.dart';

import 'support/empty_lyrics_sidecar.dart';
import 'support/fixed_settings.dart';

void main() {
  Future<void> pumpControls(
    WidgetTester tester, {
    required Map<String, dynamic> file,
    required String mode,
    required bool mornye,
    bool phoneLayout = false,
    MediaItem? playing,
    Stream<PlaybackState> states = const Stream.empty(),
  }) async {
    SharedPreferences.setMockInitialValues({});
    final metadata = PlayerMetadataController(
      sidecar: const EmptyLyricsSidecar(),
      lrcFile: const EmptyLyricsSidecar(),
      readMetadata: (_) async => file,
      parseLyrics: (raw) async => LyricsParser.parse(raw ?? ''),
    );
    addTearDown(metadata.dispose);
    await metadata.load(
      const MediaItem(
        id: 'song',
        title: 'Song',
        extras: {'source': '/music/song'},
      ),
    );
    final preview = PlaybackSeekPreview();
    addTearDown(preview.dispose);
    final theme = mornye ? MornyeTheme.build(Brightness.dark) : AppTheme.dark();
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          settingsProvider.overrideWith(
            () => FixedSettingsNotifier(
              AppSettings(libraryQualityLabelMode: mode),
            ),
          ),
          playbackStateProvider.overrideWith((ref) => states),
          if (playing != null) ...[
            currentMediaItemProvider.overrideWithBuild(
              (ref, notifier) => Stream.value(playing),
            ),
            linkSourceNamesProvider.overrideWithValue(const {
              'studio': 'Studio PC',
            }),
          ],
        ],
        child: MaterialApp(
          theme: theme,
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          home: Scaffold(
            body: PlayerPlaybackControls(
              mediaId: 'song',
              duration: const Duration(minutes: 3),
              seekPreview: preview,
              colorScheme: theme.colorScheme,
              metadata: metadata,
              phoneLayout: phoneLayout,
            ),
          ),
        ),
      ),
    );
    await tester.pump();
  }

  const opus = {'format': 'opus', 'sample_rate': 48000, 'bitrate': 375};
  const cd = {'format': 'flac', 'bit_depth': 16, 'sample_rate': 44100};
  const hiRes = {'format': 'flac', 'bit_depth': 24, 'sample_rate': 96000};

  testWidgets('position reports move the slider but keep unchanged times', (
    tester,
  ) async {
    final states = StreamController<PlaybackState>();
    addTearDown(states.close);
    await pumpControls(
      tester,
      file: cd,
      mode: AppSettings.libraryQualityLabelBitDepthOnly,
      mornye: false,
      phoneLayout: true,
      states: states.stream,
    );
    Future<void> report(int milliseconds) async {
      final position = Duration(milliseconds: milliseconds);
      states.add(
        PlaybackState(
          processingState: AudioProcessingState.ready,
          updatePosition: position,
        ),
      );
      await tester.pump();
      await tester.pump();
      final slider = tester.widget<PlaybackSeekSlider>(
        find.byType(PlaybackSeekSlider),
      );
      expect(slider.position, position);
    }

    await report(10000);
    final elapsed = find.byType(ScrubTime).first;
    final total = find.byType(ScrubTime).last;
    final elapsedWidgets = <Widget>{tester.widget(elapsed)};
    final totalWidgets = <Widget>{tester.widget(total)};
    final sliderTheme = find
        .ancestor(
          of: find.byType(PlaybackSeekSlider),
          matching: find.byType(SliderTheme),
        )
        .first;
    final themes = <Widget>{tester.widget(sliderTheme)};
    for (final ms in [10200, 10400, 10600, 10800]) {
      await report(ms);
      elapsedWidgets.add(tester.widget(elapsed));
      totalWidgets.add(tester.widget(total));
      themes.add(tester.widget(sliderTheme));
    }
    expect(themes, hasLength(1));
    expect(elapsedWidgets, hasLength(1));
    expect(totalWidgets, hasLength(1));
    await report(11000);
    expect(find.text('0:11'), findsOneWidget);
    expect(tester.widget(total), same(totalWidgets.single));

    // Beginning a drag changes both labels, even within the same second.
    final preview = tester
        .widget<PlayerPlaybackControls>(find.byType(PlayerPlaybackControls))
        .seekPreview;
    final slider = tester.widget(find.byType(PlaybackSeekSlider));
    final session = preview.begin(const Duration(milliseconds: 11100));
    await tester.pump();
    final held = tester.widget<ScrubTime>(elapsed);
    expect(held.scrubbing, isTrue);
    expect(tester.widget<ScrubTime>(total).scrubbing, isTrue);
    final clocks = find.byType(PlaybackTimeBuilder);
    final inputs = <Widget>{};
    for (var i = 0; i < 24; i++) {
      preview.update(session, Duration(milliseconds: 11125 + i * 32));
      await tester.pump(const Duration(microseconds: 8333));
      inputs.add(tester.widget(clocks));
    }
    expect(inputs, hasLength(1));
    expect(tester.widget(elapsed), same(held));
    expect(tester.widget(find.byType(PlaybackSeekSlider)), same(slider));
    preview.update(session, const Duration(milliseconds: 12000));
    await tester.pump();
    expect(find.text('0:12'), findsOneWidget);
    preview.update(session, const Duration(milliseconds: 10850));
    await tester.pump();
    expect(find.text('0:10'), findsOneWidget);
    preview.end(session);
    await tester.pump();
    expect(find.text('0:11'), findsOneWidget);
    expect(tester.widget<ScrubTime>(elapsed).scrubbing, isFalse);
    expect(tester.widget<ScrubTime>(total).scrubbing, isFalse);
  });

  testWidgets('Mornye names a lossless tier in a plate, whatever the label '
      'mode', (tester) async {
    for (final (file, label) in const [
      (cd, 'Lossless'),
      (hiRes, 'Hi-Res Lossless'),
    ]) {
      await pumpControls(
        tester,
        file: file,
        mode: AppSettings.libraryQualityLabelBitDepthOnly,
        mornye: true,
      );
      expect(find.text(label), findsOneWidget, reason: '$file');
      expect(find.textContaining('kHz'), findsNothing);
      final plate = tester.widget<Container>(
        find.ancestor(of: find.text(label), matching: find.byType(Container)),
      );
      final decoration = plate.decoration! as BoxDecoration;
      expect(decoration.color!.a, closeTo(0.10, 0.01));
      expect(decoration.borderRadius, BorderRadius.circular(6));
      // The tier carries the lossless mark, at the picture's own shape.
      final mark = tester.getSize(find.byType(LosslessMark));
      expect(mark.height, 11);
      expect(mark.width, closeTo(11 * 330 / 198, 0.01));
      final picture = tester.widget<Image>(
        find.descendant(
          of: find.byType(LosslessMark),
          matching: find.byType(Image),
        ),
      );
      final theme = Theme.of(tester.element(find.byType(LosslessMark)));
      expect(picture.color, theme.colorScheme.onSurfaceVariant);
      await tester.pumpWidget(const SizedBox());
    }
  });

  testWidgets('only a lossless tier in Mornye carries the mark', (
    tester,
  ) async {
    for (final (file, mornye) in const [(opus, true), (hiRes, false)]) {
      await pumpControls(
        tester,
        file: file,
        mode: AppSettings.libraryQualityLabelBitDepthOnly,
        mornye: mornye,
      );
      expect(find.byType(LosslessMark), findsNothing, reason: '$file');
      await tester.pumpWidget(const SizedBox());
    }
  });

  testWidgets('the mark\'s picture is in the app and has the shape the '
      'plate lays out', (tester) async {
    late ui.Image picture;
    await tester.runAsync(() async {
      final data = await rootBundle.load(LosslessMark.asset);
      final codec = await ui.instantiateImageCodec(data.buffer.asUint8List());
      picture = (await codec.getNextFrame()).image;
    });
    expect(picture.width / picture.height, closeTo(LosslessMark.aspect, 0.01));
    picture.dispose();
  });

  testWidgets('Mornye sets the times and the plate close under the track', (
    tester,
  ) async {
    await pumpControls(
      tester,
      file: cd,
      mode: AppSettings.libraryQualityLabelBitDepthOnly,
      mornye: true,
    );
    final track = tester.getRect(find.byType(MornyePlayerSlider)).center.dy;
    final plate = tester.getRect(
      find.ancestor(
        of: find.text('Lossless'),
        matching: find.byType(Container),
      ),
    );
    // About 21 points from the middle of the track to the middle of the line.
    expect(plate.center.dy - track, closeTo(21.5, 1));
    // The times stand on the plate's line.
    for (final time in tester.widgetList(find.byType(MornyePlaybackTime))) {
      expect(
        tester.getRect(find.byWidget(time)).center.dy,
        closeTo(plate.center.dy, 0.5),
      );
    }
    // The plate's touch target reaches down from it, never up over the track.
    final target = tester.getRect(
      find.ancestor(of: find.text('Lossless'), matching: find.byType(InkWell)),
    );
    expect(target.top, plate.top);
    expect(target.height, 44);
    expect(target.top - track, greaterThan(6));

    await tester.tapAt(plate.center);
    await tester.pumpAndSettle();
    expect(find.text('Audio info'), findsWidgets);
    expect(tester.takeException(), isNull);
  });

  testWidgets('Material centers its pill between the times', (tester) async {
    await pumpControls(
      tester,
      file: cd,
      mode: AppSettings.libraryQualityLabelBitDepthOnly,
      mornye: false,
    );
    final pill = find.ancestor(
      of: find.textContaining('FLAC'),
      matching: find.byType(InkWell),
    );
    final target = tester.getRect(pill);
    expect(target.height, 48);
    expect(
      tester.getRect(find.textContaining('FLAC')).center.dy,
      closeTo(target.center.dy, 0.5),
    );
    expect(tester.getRect(find.text('0:00')).center.dy, target.center.dy);
  });

  for (final mornye in [false, true]) {
    testWidgets('the pill stands in the middle of the line, whatever the '
        'clocks beside it take (Mornye: $mornye)', (tester) async {
      await pumpControls(
        tester,
        file: cd,
        mode: AppSettings.libraryQualityLabelBitDepthOnly,
        mornye: mornye,
        phoneLayout: !mornye,
      );
      final line = tester.getRect(find.byType(PlayerPlaybackControls));
      final pill = find.ancestor(
        of: find.textContaining(mornye ? 'Lossless' : 'FLAC'),
        matching: find.byType(InkWell),
      );
      expect(tester.getRect(pill).center.dx, closeTo(line.center.dx, 0.01));
      if (mornye) return;
      // Counting down adds a minus on one side only.
      await tester.tap(find.text('3:00'));
      await tester.pumpAndSettle();
      expect(find.text('\u22123:00'), findsOneWidget);
      expect(tester.getRect(pill).center.dx, closeTo(line.center.dx, 0.01));
      PageChoices.debugReset();
    });
  }

  testWidgets('a center too wide for the middle stays clear of the ends', (
    tester,
  ) async {
    Widget box(String key, double width, double height) =>
        SizedBox(key: ValueKey(key), width: width, height: height);
    Future<void> pump(double center) => tester.pumpWidget(
      Center(
        child: SizedBox(
          width: 300,
          child: CenteredBetween(
            left: box('left', 30, 10),
            center: box('center', center, 40),
            right: box('right', 90, 20),
          ),
        ),
      ),
    );
    Rect of(String key) => tester.getRect(find.byKey(ValueKey(key)));
    await pump(80);
    expect(of('center').center.dx, 400);
    expect(of('left').left, 250);
    expect(of('right').right, 550);
    expect(of('left').center.dy, of('center').center.dy);
    expect(of('right').center.dy, of('center').center.dy);
    await pump(160);
    expect(of('center').right, of('right').left);
    expect(of('center').width, 160);
    await pump(400);
    expect(of('center').left, of('left').right);
    expect(of('center').right, of('right').left);
  });

  testWidgets('a Material phone draws the pill as a quiet tint', (
    tester,
  ) async {
    Future<Color?> fill({required bool phone}) async {
      await pumpControls(
        tester,
        file: cd,
        mode: AppSettings.libraryQualityLabelBitDepthOnly,
        mornye: false,
        phoneLayout: phone,
      );
      final plate = tester.widget<DecoratedBox>(
        find
            .ancestor(
              of: find.textContaining('FLAC'),
              matching: find.byType(DecoratedBox),
            )
            .first,
      );
      return (plate.decoration as BoxDecoration).color;
    }

    final scheme = AppTheme.dark().colorScheme;
    expect(await fill(phone: false), scheme.surfaceContainerHigh);
    expect(await fill(phone: true), scheme.onSurface.withValues(alpha: 0.08));
    expect(find.textContaining('FLAC'), findsOneWidget);
  });

  testWidgets('a Material phone names a network song\'s source in the Audio '
      'info sheet', (tester) async {
    Future<String?> subtitle(MediaItem playing, {required bool phone}) async {
      await pumpControls(
        tester,
        file: cd,
        mode: AppSettings.libraryQualityLabelBitDepthOnly,
        mornye: false,
        phoneLayout: phone,
        playing: playing,
      );
      await tester.tap(find.textContaining('FLAC'));
      await tester.pumpAndSettle();
      final sheet = find.ancestor(
        of: find.text('Audio info'),
        matching: find.byType(AppBottomSheet),
      );
      final value = tester.widget<AppBottomSheet>(sheet).subtitle;
      await tester.pumpWidget(const SizedBox());
      return value;
    }

    const quality = 'FLAC  ·  16-bit  ·  44.1 kHz';
    const streamed = MediaItem(
      id: 'song',
      title: 'Song',
      extras: {'source': 'network://studio/song.flac'},
    );
    const offline = MediaItem(
      id: 'song',
      title: 'Song',
      extras: {
        'source': '/music/song.flac',
        'originSource': 'network://studio/song.flac',
      },
    );
    const local = MediaItem(
      id: 'song',
      title: 'Song',
      extras: {'source': '/music/song.flac'},
    );
    expect(
      await subtitle(streamed, phone: true),
      '$quality\nStreaming from Studio PC',
    );
    expect(
      await subtitle(offline, phone: true),
      '$quality\nPlaying from this device',
    );
    // Only for songs that have a source, and only where the face drops it.
    expect(await subtitle(local, phone: true), quality);
    expect(await subtitle(streamed, phone: false), quality);
  });

  testWidgets('Material keeps a lossless song\'s figures', (tester) async {
    await pumpControls(
      tester,
      file: hiRes,
      mode: AppSettings.libraryQualityLabelBitDepthOnly,
      mornye: false,
    );
    expect(find.text('FLAC  ·  24-bit  ·  96 kHz'), findsOneWidget);
  });

  for (final mornye in [false, true]) {
    testWidgets('the format line keeps its figures (Mornye: $mornye)', (
      tester,
    ) async {
      await pumpControls(
        tester,
        file: opus,
        mode: AppSettings.libraryQualityLabelBitDepthOnly,
        mornye: mornye,
      );
      expect(find.text('OPUS  ·  48 kHz  ·  375 kbps'), findsOneWidget);
    });

    testWidgets('the Simple label mode shortens it (Mornye: $mornye)', (
      tester,
    ) async {
      for (final (file, label) in [
        (opus, 'OPUS'),
        (cd, 'Lossless'),
        (hiRes, mornye ? 'Hi-Res Lossless' : 'Hi-Res'),
        ({'format': 'm4a', 'audio_codec': 'eac3', 'bitrate': 768}, 'Dolby'),
      ]) {
        await pumpControls(
          tester,
          file: file,
          mode: AppSettings.libraryQualityLabelSimple,
          mornye: mornye,
        );
        expect(find.text(label), findsOneWidget, reason: '$file');
        expect(find.textContaining('kHz'), findsNothing);
        expect(find.textContaining('kbps'), findsNothing);
        await tester.pumpWidget(const SizedBox());
      }
    });
  }
}
