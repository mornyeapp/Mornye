import 'dart:async';
import 'dart:io';

import 'package:audio_service/audio_service.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mornye/controllers/player_metadata_controller.dart';
import 'package:mornye/l10n/l10n.dart';
import 'package:mornye/models/look_kind.dart';
import 'package:mornye/models/player_look.dart';
import 'package:mornye/providers/music_player_provider.dart';
import 'package:mornye/providers/settings_provider.dart';
import 'package:mornye/providers/system_volume_provider.dart';
import 'package:mornye/screens/player_look/look_edit_layer.dart';
import 'package:mornye/screens/player_look/look_options.dart';
import 'package:mornye/screens/player_look/player_looks_page.dart';
import 'package:mornye/services/look_pictures.dart';
import 'package:mornye/theme/app_theme.dart';
import 'package:mornye/utils/lyrics_parser.dart';
import 'package:mornye/utils/playback_seek_preview.dart';
import 'package:mornye/widgets/player_look/look_playback.dart';
import 'package:mornye/widgets/player_look/look_preview.dart';
import 'package:mornye/widgets/player_look/look_words.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../test/support/fixed_settings.dart';
import 'performance_probe.dart';

const _song = MediaItem(
  id: 'fixture',
  title: 'A song',
  artist: 'An artist',
  duration: Duration(minutes: 3),
);

const _moveParts = bool.fromEnvironment('MORNYE_MOTION_EDIT');
const _browsePictures = bool.fromEnvironment('MORNYE_MOTION_GALLERY');
const _queueSize = int.fromEnvironment('MORNYE_MOTION_LOOK_QUEUE');

/// Use the real chooser, textured previews and editor with temporary preferences.
void main() {
  final binding = PerformanceTestBinding.ensureInitialized();
  if (_queueSize > 0 || const bool.fromEnvironment('MORNYE_MOTION_TRACKS')) {
    testWidgets(
      'Change tracks in motion',
      (tester) => _changeSongs(tester, binding),
    );
    return;
  }
  for (final kind in LookKind.values) {
    if (_browsePictures && kind != LookKind.player) continue;
    testWidgets('Swipe and edit ${kind.name} previews', (tester) async {
      SharedPreferences.setMockInitialValues({});
      if (_browsePictures) await _seedPictures();
      final probe = PerformanceProbe(
        binding,
        tester,
        suite: '${kind.name}_looks',
      );
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            settingsProvider.overrideWith(FixedSettingsNotifier.new),
            currentMediaItemProvider.overrideWithBuild(
              (ref, notifier) => Stream.value(_song),
            ),
            playQueueProvider.overrideWith((ref) => Stream.value([_song])),
            playbackStateProvider.overrideWith((ref) => const Stream.empty()),
            systemVolumeProvider.overrideWith((ref) => Stream.value(.5)),
          ],
          child: MaterialApp(
            theme: AppTheme.dark(),
            localizationsDelegates: AppLocalizations.localizationsDelegates,
            supportedLocales: AppLocalizations.supportedLocales,
            home: PlayerLooksPage(kind: kind),
          ),
        ),
      );
      await probe.wait(const Duration(milliseconds: 900));
      if (_browsePictures) {
        await _gallery(tester, binding, probe);
        return;
      }
      if (_moveParts) {
        await _move(tester, binding, probe, kind);
        return;
      }
      RenderBox card(int index) => tester.renderObject<RenderBox>(
        find.byWidgetPredicate(
          (widget) =>
              widget is LookPreview && widget.look.id == kind.ready[index].id,
        ),
      );
      Offset middle(RenderBox box) =>
          box.localToGlobal(box.size.center(Offset.zero));
      final center = middle(card(0));
      final step = middle(card(1)).dx - center.dx;
      expect(step, greaterThan(0));
      final samples = <List<double>>[];
      var index = 0;
      await probe.measure(
        'swipe',
        () async {
          final sign = index == 0 ? 1.0 : -1.0;
          final start = center + Offset(sign * step / 2, 0);
          final moving = card(index);
          final offsets = <double>[];
          final finger = await tester.startGesture(start);
          // Cross the slop in one move. Sample the card after layout and
          // reverse direction midway, before finishing the swipe.
          for (var i = 0; i <= 60; i++) {
            final n = i <= 24
                ? i
                : i <= 33
                ? 48 - i
                : i - 18;
            final dx = 44 + (step - 44) * n / 42;
            await finger.moveTo(start - Offset(sign * dx, 0));
            await binding.endOfFrame.timeout(const Duration(seconds: 5));
            offsets.add((center.dx - middle(moving).dx) * sign);
          }
          await finger.up();
          samples.add(offsets);
          index = 1 - index;
        },
        afterRun: () async {
          await probe.wait(const Duration(milliseconds: 850));
          expect(middle(card(index)).dx, closeTo(center.dx, 1));
        },
        continuous: true,
      );
      await probe.measure(
        'customize',
        () async {
          await tester.tap(find.text('Customize'));
          await probe.wait(const Duration(milliseconds: 620));
        },
        afterRun: () async {
          // Done selects the look and closes the whole page.
          await tester.tap(find.byTooltip('Close').hitTestable());
          await probe.wait(const Duration(milliseconds: 1050));
          expect(middle(card(index)).dx, closeTo(center.dx, 1));
        },
        continuous: true,
      );
      await tester.pumpWidget(const SizedBox.shrink());
      await probe.finish(metadata: {'step': step, 'dx_with_warmup': samples});
    });
  }

  if (_moveParts || _browsePictures) return;
  testWidgets('Seek through lyrics in a custom player', (tester) async {
    final probe = PerformanceProbe(binding, tester, suite: 'look_lyrics');
    final preview = PlaybackSeekPreview();
    final metadata = PlayerMetadataController();
    addTearDown(preview.dispose);
    addTearDown(metadata.dispose);
    final lines = [
      for (var i = 0; i < 400; i++)
        LyricLine(
          time: Duration(milliseconds: 400 * i),
          text: i % 3 == 0
              ? 'A longer line that wraps in the box $i'
              : 'Line $i',
        ),
    ];
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          settingsProvider.overrideWith(FixedSettingsNotifier.new),
          currentMediaItemProvider.overrideWithBuild(
            (ref, notifier) => Stream.value(_song),
          ),
          playbackStateProvider.overrideWith((ref) => const Stream.empty()),
        ],
        child: MaterialApp(
          theme: AppTheme.dark(),
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          home: Scaffold(
            body: Center(
              child: LookPlaybackScope(
                metadata: metadata,
                seekPreview: preview,
                lines: lines,
                next: const [],
                child: const LookLyricBox(size: Size(310, 238)),
              ),
            ),
          ),
        ),
      ),
    );
    await probe.wait(const Duration(milliseconds: 650));
    final session = preview.begin(Duration.zero);
    await probe.measure(
      'scrub',
      () async {
        for (var i = 1; i <= 48; i++) {
          preview.update(session, lines[i].time);
          await probe.wait(const Duration(milliseconds: 24));
        }
      },
      beforeRun: () async {
        preview.update(session, Duration.zero);
        await probe.wait(const Duration(milliseconds: 700));
      },
      afterRun: () async {
        await probe.wait(const Duration(milliseconds: 700));
        expect(find.text(lines[48].text).hitTestable(), findsOneWidget);
      },
      continuous: true,
    );
    preview.end(session);
    await tester.pumpWidget(const SizedBox.shrink());
    await probe.finish(metadata: {'line_count': lines.length});
  });
}

/// Change the song again while the disc, sleeve or cassette is between
/// tracks. All artwork is local and the player reports synthetic positions.
Future<void> _changeSongs(
  WidgetTester tester,
  PerformanceTestBinding binding,
) async {
  SharedPreferences.setMockInitialValues({});
  final probe = PerformanceProbe(binding, tester, suite: 'look_tracks');
  final folder = await Directory.systemTemp.createTemp('look_tracks');
  final metadata = PlayerMetadataController();
  final songs = StreamController<MediaItem>.broadcast(sync: true);
  final selected = ValueNotifier(0);
  final position = PlaybackSeekPreview();
  addTearDown(() async {
    await songs.close();
    selected.dispose();
    position.dispose();
    metadata.dispose();
    await folder.delete(recursive: true);
  });
  final samples = <MediaItem>[];
  for (final name in ['dawn', 'train', 'rain', 'snow']) {
    final data = await rootBundle.load('assets/player/$name.webp');
    final image = await File(
      '${folder.path}/$name.webp',
    ).writeAsBytes(Uint8List.sublistView(data));
    samples.add(
      MediaItem(
        id: name,
        title: 'Song $name',
        artist: 'An artist',
        artUri: image.uri,
        duration: _song.duration,
      ),
    );
  }
  // The queue player starts well into a long list. Consecutive songs use
  // the same four pictures as the single-cover players.
  const queue = _queueSize > 0;
  if (queue) expect(_queueSize, greaterThanOrEqualTo(16));
  final items = queue
      ? List.generate(
          _queueSize,
          (i) =>
              samples[i % samples.length].copyWith(id: '$i', title: 'Song $i'),
        )
      : samples;
  final start = queue ? items.length * 3 ~/ 4 : 0;
  const designs = queue ? ['queue'] : ['ring', 'record', 'mixtape'];
  final theme = AppTheme.dark();
  final view = ValueNotifier(designs.first);
  addTearDown(view.dispose);
  await tester.pumpWidget(
    ProviderScope(
      overrides: [
        settingsProvider.overrideWith(FixedSettingsNotifier.new),
        currentMediaItemProvider.overrideWithBuild(
          (ref, notifier) => songs.stream,
        ),
        playbackStateProvider.overrideWith((ref) => const Stream.empty()),
        playbackPlayingProvider.overrideWith((ref) => true),
        playQueueProvider.overrideWith((ref) => Stream.value(items)),
        systemVolumeProvider.overrideWith((ref) => Stream.value(.5)),
      ],
      child: MaterialApp(
        theme: theme,
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        home: Scaffold(
          body: ValueListenableBuilder(
            valueListenable: selected,
            builder: (_, index, child) => LookPlaybackScope(
              metadata: metadata,
              seekPreview: position,
              next: const [],
              index: index,
              child: child!,
            ),
            child: ValueListenableBuilder(
              valueListenable: view,
              builder: (_, id, _) => Center(
                child: AspectRatio(
                  aspectRatio: LookPreview.aspectOf(LookForm.phone),
                  child: LookPreview(
                    look: LookKind.player.ready.firstWhere(
                      (look) => look.id == id,
                    ),
                    form: LookForm.phone,
                    app: theme.colorScheme,
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    ),
  );
  final token = position.begin(Duration.zero);
  void change(int index) {
    selected.value = index;
    songs.add(items[index]);
  }

  change(start);
  for (final id in designs) {
    view.value = id;
    await probe.wait(const Duration(milliseconds: 1100));
    await probe.measure(
      id,
      () async {
        const sequence = [1, 2, 1, 3, 0];
        for (var i = 0; i < 50; i++) {
          if (i % 10 == 0) change(start + sequence[i ~/ 10]);
          position.update(token, Duration(milliseconds: 24000 + 16 * i));
          await probe.wait(const Duration(milliseconds: 16));
        }
        await probe.wait(const Duration(milliseconds: 260));
      },
      afterRun: () async {
        await probe.wait(const Duration(milliseconds: 600));
        expect(find.text(items[start].title), findsOneWidget);
      },
      continuous: true,
    );
  }
  position.end(token);
  await tester.pumpWidget(const SizedBox.shrink());
  await probe.finish(
    metadata: {
      'changes': 5,
      'positions': 50,
      if (queue) 'songs': items.length,
      if (queue) 'initial_index': start,
    },
  );
}

const _count = 28;

/// Use the app's bundled pictures as separate files, never the user's.
Future<void> _seedPictures() async {
  final folder = await Directory.systemTemp.createTemp('look_probe');
  final before = LookPictures.instance;
  final store = LookPictures.instance = LookPictures(
    directory: () async => folder,
  );
  addTearDown(() async {
    LookPictures.instance = before;
    store.dispose();
    await folder.delete(recursive: true);
  });
  for (var i = 0; i < _count; i++) {
    final name = const ['dawn', 'train', 'rain', 'snow'][i % 4];
    final data = await rootBundle.load('assets/player/$name.webp');
    await File(
      '${folder.path}/p${100 + i}',
    ).writeAsBytes(Uint8List.sublistView(data));
  }
}

Future<void> _gallery(
  WidgetTester tester,
  PerformanceTestBinding binding,
  PerformanceProbe probe,
) async {
  await tester.tap(find.text('Customize'));
  await probe.wait(const Duration(milliseconds: 900));
  final tab = find.text('Pictures').last;
  await tester.ensureVisible(tab);
  await tester.tap(tab);
  await probe.wait(const Duration(milliseconds: 800));
  final strip = find.descendant(
    of: find.byType(LookOptions),
    matching: find.byWidgetPredicate(
      (w) => w is ListView && w.scrollDirection == Axis.horizontal,
    ),
  );
  final position = tester
      .state<ScrollableState>(
        find.descendant(of: strip, matching: find.byType(Scrollable)),
      )
      .position;
  expect(position.maxScrollExtent, greaterThan(1600));
  final store = LookPictures.instance;
  final ids = await store.added();
  expect(ids, hasLength(_count));
  final retained = <int>[];
  await probe.measure(
    'picture_strip',
    () async {
      final span = position.maxScrollExtent;
      for (var i = 1; i <= 192; i++) {
        final fraction = (i <= 96 ? i : 192 - i) / 96;
        position.jumpTo(span * fraction);
        await binding.endOfFrame;
      }
    },
    // Keep the first full trip as well as a return through the cache.
    warmup: () async {},
    continuous: true,
    repetitions: 2,
    afterRun: () async {
      retained.add(
        ids.fold<int>(0, (sum, id) {
          final image = store.peek(id)?.image;
          return sum + (image == null ? 0 : image.width * image.height);
        }),
      );
    },
  );
  await tester.tap(find.byKey(ValueKey(ids.first)).hitTestable());
  await probe.wait(const Duration(milliseconds: 750));
  final selected = store.peek(ids.first)?.image;
  expect(selected, isNotNull);
  expect(selected!.width, greaterThan(1000));
  await tester.pumpWidget(const SizedBox.shrink());
  await probe.finish(
    metadata: {
      'photo_count': ids.length,
      'full_size_pixels': retained,
      'selection_width': selected.width,
    },
  );
}

/// Sample the actual layout after each move, including the first one over
/// the drag threshold. Keep the warmup as the first visit to a ready design.
Future<void> _move(
  WidgetTester tester,
  PerformanceTestBinding binding,
  PerformanceProbe probe,
  LookKind kind,
) async {
  await tester.tap(find.text('Customize'));
  await probe.wait(const Duration(milliseconds: 900));
  final arrange = find.byTooltip('Move parts').hitTestable();
  if (arrange.evaluate().isNotEmpty) {
    await tester.tap(arrange);
    await probe.wait(const Duration(milliseconds: 800));
  }
  final layer = find.byType(LookEditLayer);
  final editor = tester.widget<LookEditLayer>(layer).editor;
  final slot = kind == LookKind.lock ? LookSlot.clock : LookSlot.cover;
  final samples = <List<double>>[];
  late Offset start;
  late double scale;
  late double initial;
  await probe.measure(
    'move_part',
    () async {
      final offsets = <double>[];
      final finger = await tester.startGesture(start);
      for (var i = 0; i <= 54; i++) {
        final dy = 44.0 + (i <= 30 ? i : 60 - i) * 3;
        await finger.moveTo(start + Offset(0, dy));
        await binding.endOfFrame.timeout(const Duration(seconds: 5));
        offsets.add((editor.items[slot]!.cy - initial) * scale);
      }
      await finger.up();
      samples.add(offsets);
    },
    beforeRun: () async {
      final view = tester.widget<LookEditLayer>(layer);
      final frame = view.frame;
      final part = frame.items[slot]!;
      final box = tester.renderObject<RenderBox>(layer);
      start = box.localToGlobal(frame.shift + Offset(part.cx, part.cy));
      scale = view.scale;
      initial = part.cy;
    },
    afterRun: () async {
      expect(editor.selected, slot);
      expect(editor.canUndo, isTrue);
      editor.undo();
      await probe.wait(const Duration(milliseconds: 750));
    },
    continuous: true,
  );
  await tester.pumpWidget(const SizedBox.shrink());
  await probe.finish(metadata: {'dy_with_warmup': samples});
}
