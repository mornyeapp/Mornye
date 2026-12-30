import 'package:audio_service/audio_service.dart';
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
import 'package:mornye/screens/player_look/player_looks_page.dart';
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

/// Use the real chooser, textured previews and editor with temporary preferences.
void main() {
  final binding = PerformanceTestBinding.ensureInitialized();
  for (final kind in LookKind.values) {
    testWidgets('Swipe and edit ${kind.name} previews', (tester) async {
      SharedPreferences.setMockInitialValues({});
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
      if (_moveParts) {
        await _move(tester, binding, probe, kind);
        return;
      }
      Rect card(int index) => tester.getRect(
        find.byWidgetPredicate(
          (widget) =>
              widget is LookPreview && widget.look.id == kind.ready[index].id,
        ),
      );
      final center = card(0).center;
      final step = card(1).center.dx - center.dx;
      expect(step, greaterThan(0));
      var index = 0;
      await probe.measure(
        'swipe',
        () async {
          final sign = index == 0 ? 1.0 : -1.0;
          final start = center + Offset(sign * step / 2, 0);
          final finger = await tester.startGesture(start);
          for (var i = 1; i <= 60; i++) {
            await finger.moveTo(start - Offset(sign * step * i / 60, 0));
            await probe.wait(const Duration(milliseconds: 12));
          }
          await finger.up();
          index = 1 - index;
        },
        afterRun: () async {
          await probe.wait(const Duration(milliseconds: 850));
          expect(card(index).center.dx, closeTo(center.dx, 1));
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
          expect(card(index).center.dx, closeTo(center.dx, 1));
        },
        continuous: true,
      );
      await tester.pumpWidget(const SizedBox.shrink());
      await probe.finish();
    });
  }

  if (_moveParts) return;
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
