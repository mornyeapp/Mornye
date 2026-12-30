import 'dart:async';
import 'dart:collection';

import 'package:audio_service/audio_service.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mornye/controllers/player_metadata_controller.dart';
import 'package:mornye/l10n/l10n.dart';
import 'package:mornye/models/player_look.dart';
import 'package:mornye/models/player_look_ready.dart';
import 'package:mornye/providers/music_player_provider.dart';
import 'package:mornye/providers/settings_provider.dart';
import 'package:mornye/providers/system_volume_provider.dart';
import 'package:mornye/theme/app_theme.dart';
import 'package:mornye/utils/playback_seek_preview.dart';
import 'package:mornye/widgets/player_look/look_playback.dart';
import 'package:mornye/widgets/player_look/look_player.dart';
import 'package:mornye/widgets/player_look/look_queue.dart';

import 'support/fixed_settings.dart';

class _CountedSongs extends UnmodifiableListView<MediaItem> {
  _CountedSongs(int count)
    : super(
        List.generate(
          count,
          (i) => MediaItem(
            id: '$i',
            title: 'Song $i',
            artist: 'Artist $i',
            duration: const Duration(minutes: 3, milliseconds: 250),
          ),
        ),
      );

  int reads = 0;

  @override
  MediaItem operator [](int index) {
    reads++;
    return super[index];
  }
}

class _Queue {
  _Queue(this.tester, {this.count = 30});

  final WidgetTester tester;
  final int count;
  late final songs = _CountedSongs(count);
  final _song = StreamController<MediaItem>.broadcast(sync: true);
  final _queue = StreamController<List<MediaItem>>.broadcast(sync: true);
  final _index = ValueNotifier(0);
  final _metadata = PlayerMetadataController();
  final preview = PlaybackSeekPreview();
  final reduced = ValueNotifier(false);

  Future<void> show(int index, {LookForm form = LookForm.phone}) async {
    final theme = AppTheme.dark();
    final look = readyPlayerLooks.firstWhere(
      (l) => l.layout == LookLayout.queue,
    );
    addTearDown(() async {
      await _song.close();
      await _queue.close();
      _index.dispose();
      _metadata.dispose();
      preview.dispose();
      reduced.dispose();
    });
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          settingsProvider.overrideWith(FixedSettingsNotifier.new),
          currentMediaItemProvider.overrideWithBuild(
            (ref, notifier) => _song.stream,
          ),
          playbackStateProvider.overrideWith((ref) => const Stream.empty()),
          playbackPlayingProvider.overrideWith((ref) => false),
          playQueueProvider.overrideWith((ref) => _queue.stream),
          systemVolumeProvider.overrideWith((ref) => Stream.value(.5)),
        ],
        child: MaterialApp(
          theme: theme,
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          home: Scaffold(
            body: Center(
              child: SizedBox(
                width: form.width,
                height: form.height,
                child: ValueListenableBuilder(
                  valueListenable: reduced,
                  builder: (context, off, child) => MediaQuery(
                    data: MediaQuery.of(
                      context,
                    ).copyWith(disableAnimations: off),
                    child: child!,
                  ),
                  child: ValueListenableBuilder(
                    valueListenable: _index,
                    builder: (context, at, child) => LookPlaybackScope(
                      next: const [],
                      index: at,
                      seekPreview: preview,
                      metadata: _metadata,
                      child: child!,
                    ),
                    child: LookQueue(
                      look: look,
                      form: form,
                      cover: theme.colorScheme,
                      header: const LookHeader(leading: SizedBox.shrink()),
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
    _queue.add(songs);
    await go(index);
    await tester.pumpAndSettle();
    expect(row(index), findsOneWidget);
  }

  Future<void> go(int index) async {
    _index.value = index;
    _song.add(songs[index]);
    await tester.pump();
    await tester.pump();
  }

  Finder row(int index) => find.byKey(ValueKey((index, '$index')));
  double height(int index) => tester.getSize(row(index)).height;
  ScrollPosition get scroll =>
      tester.state<ScrollableState>(find.byType(Scrollable).first).position;
}

void main() {
  testWidgets('a third song inherits both current row heights', (tester) async {
    final queue = _Queue(tester);
    await queue.show(4);
    final full = queue.height(4);
    final closed = queue.height(5);
    await queue.go(5);
    await tester.pump(const Duration(milliseconds: 120));
    final before = [for (var i = 4; i <= 6; i++) queue.height(i)];
    expect(before.first, inExclusiveRange(closed, full));
    await queue.go(6);
    for (var i = 4; i <= 6; i++) {
      expect(queue.height(i), closeTo(before[i - 4], .01));
    }
    await tester.pumpAndSettle();
    expect(queue.height(6), full);
    expect(queue.height(5), closed);
  });

  testWidgets('a queue change leaves nearby closed rows built', (tester) async {
    final queue = _Queue(tester);
    await queue.show(4);
    await queue.go(5);
    final previous = debugOnRebuildDirtyWidget;
    var builds = 0;
    debugOnRebuildDirtyWidget = (element, builtOnce) {
      previous?.call(element, builtOnce);
      if (element.widget.key == const ValueKey((6, '6'))) builds++;
    };
    addTearDown(() => debugOnRebuildDirtyWidget = previous);
    for (var i = 0; i < 12; i++) {
      await tester.pump(const Duration(microseconds: 8333));
    }
    expect(queue.row(6), findsOneWidget);
    expect(builds, 0);
  });

  testWidgets('the next song keeps its countdown until the fraction crosses', (
    tester,
  ) async {
    final queue = _Queue(tester);
    await queue.show(4);
    final token = queue.preview.begin(Duration.zero);
    await tester.pump();
    expect(find.text('in 3:00'), findsOneWidget);
    final previous = debugOnRebuildDirtyWidget;
    var builds = 0;
    debugOnRebuildDirtyWidget = (element, builtOnce) {
      previous?.call(element, builtOnce);
      final widget = element.widget;
      if (widget is Text && widget.data == 'in 3:00') builds++;
    };
    addTearDown(() => debugOnRebuildDirtyWidget = previous);
    for (var i = 1; i <= 12; i++) {
      queue.preview.update(token, Duration(milliseconds: i * 20));
      await tester.pump(const Duration(microseconds: 8333));
    }
    expect(builds, 0);
    queue.preview.update(token, const Duration(milliseconds: 251));
    await tester.pump();
    expect(find.text('in 2:59'), findsOneWidget);
    queue.preview.end(token);
    await tester.pump();
    expect(find.text('in 3:00'), findsOneWidget);
  });

  testWidgets('one skip leaves the rest of a long queue unread', (
    tester,
  ) async {
    final queue = _Queue(tester, count: 4000);
    await queue.show(10);
    queue.songs.reads = 0;
    await queue.go(11);
    await tester.pump(const Duration(milliseconds: 60));
    expect(queue.songs.reads, lessThan(120));
  });

  for (final form in LookForm.values) {
    testWidgets(
      'long ${form.name} queue keeps exact offsets around the open song',
      (tester) async {
        tester.view.devicePixelRatio = 1;
        tester.view.physicalSize = Size(form.width, form.height);
        addTearDown(tester.view.reset);
        const at = 9756;
        final queue = _Queue(tester, count: 12000);
        await queue.show(at, form: form);
        final full = queue.height(at);
        final closed = queue.height(at + 1);
        final step = closed + 3;
        final top = tester.getTopLeft(find.byType(CustomScrollView)).dy;
        expect(queue.scroll.pixels, closeTo((at - 2) * step, .01));
        for (final i in [0, at + 1, at - 2, 11980, at]) {
          queue.scroll.jumpTo(i * step + (i > at ? full - closed : 0));
          await tester.pump();
          expect(tester.getTopLeft(queue.row(i)).dy, closeTo(top, .01));
          expect(queue.height(i), i == at ? full : closed);
        }
        queue.scroll.jumpTo(queue.scroll.maxScrollExtent);
        await tester.pump();
        expect(queue.row(11999), findsOneWidget);
      },
    );
  }

  testWidgets('reversing and skipping share the same extra height', (
    tester,
  ) async {
    final queue = _Queue(tester);
    await queue.show(5);
    final total = queue.scroll.maxScrollExtent;
    final closed = queue.height(4);
    final full = queue.height(5);
    const active = [4, 5, 6, 7];
    for (final i in [4, 5, 6, 7, 5, 6, 4]) {
      final before = active.map(queue.height).toList();
      await queue.go(i);
      for (final index in active) {
        expect(queue.height(index), closeTo(before[index - 4], .01));
      }
      for (var frame = 0; frame < 9; frame++) {
        await tester.pump(const Duration(microseconds: 8333));
        final sum = active.map(queue.height).reduce((a, b) => a + b);
        expect(sum, closeTo(full + 3 * closed, .01));
        expect(queue.scroll.maxScrollExtent, closeTo(total, .01));
      }
    }
    await tester.pumpAndSettle();
    expect(queue.height(4), full);
    expect(queue.scroll.pixels, closeTo(2 * (closed + 3), .01));
  });

  testWidgets('a shortened queue does not keep a missing row open', (
    tester,
  ) async {
    final queue = _Queue(tester);
    await queue.show(5);
    final full = queue.height(5);
    await queue.go(4);
    await tester.pump(const Duration(milliseconds: 100));
    queue._queue.add(queue.songs.take(5).toList());
    await tester.pump();
    await tester.pumpAndSettle();
    expect(queue.row(5), findsNothing);
    expect(queue.height(4), full);
    queue._queue.add(const []);
    await tester.pumpAndSettle();
    expect(find.text('Song 4'), findsOneWidget);
  });

  testWidgets('reduced motion settles a change already on screen', (
    tester,
  ) async {
    final queue = _Queue(tester);
    await queue.show(4);
    final full = queue.height(4);
    await queue.go(5);
    await tester.pump(const Duration(milliseconds: 90));
    queue.reduced.value = true;
    await tester.pump();
    expect(queue.height(5), full);
  });
}
