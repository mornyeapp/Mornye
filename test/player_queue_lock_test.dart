import 'package:audio_service/audio_service.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/gestures.dart' show kLongPressTimeout;
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mornye/l10n/l10n.dart';
import 'package:mornye/models/settings.dart';
import 'package:mornye/providers/music_player_provider.dart';
import 'package:mornye/providers/settings_provider.dart';
import 'package:mornye/theme/app_theme.dart';
import 'package:mornye/theme/mornye_theme.dart';
import 'package:mornye/widgets/expressive_icon_button.dart';
import 'package:mornye/widgets/mornye_player_queue.dart';
import 'package:mornye/widgets/player_queue_dismissible.dart';
import 'package:mornye/widgets/player_queue_sheet.dart';
import 'package:mornye/widgets/reorder_lift.dart';

import 'support/tooltip_finder.dart';

class _Player extends MusicPlayerController {
  final removed = <String>[];
  final moved = <(int, int)>[];
  int? jumpedTo;

  @override
  Future<void> jumpTo(int index) async => jumpedTo = index;

  @override
  void moveQueueItem(int oldIndex, int newIndex, {bool chosen = false}) =>
      moved.add((oldIndex, newIndex));
  @override
  void removeQueuedItem(MediaItem item) {
    removed.add(item.id);
    removedItems.add(item);
  }

  final removedItems = <MediaItem>[];
}

class _Settings extends SettingsNotifier {
  _Settings(this.initial);

  final AppSettings initial;

  @override
  AppSettings build() => initial;

  @override
  void setQueueLocked(bool locked) =>
      state = state.copyWith(queueLocked: locked);
}

final _queue = [
  for (final name in ['Current', 'Next', 'Last'])
    MediaItem(id: name, title: name, artist: 'Artist'),
];

Future<(_Player, ProviderContainer)> _pump(
  WidgetTester tester, {
  required bool mornye,
  bool locked = false,
  bool menuHeader = false,
  bool embedded = false,
  bool editable = true,
}) async {
  final player = _Player();
  final theme = mornye ? MornyeTheme.build(Brightness.dark) : AppTheme.light();
  final container = ProviderContainer(
    overrides: [
      settingsProvider.overrideWith(
        () => _Settings(AppSettings(queueLocked: locked)),
      ),
      queueEditableProvider.overrideWith((ref) => Stream.value(editable)),
      musicPlayerControllerProvider.overrideWithValue(player),
      currentMediaItemProvider.overrideWithBuild(
        (ref, notifier) => Stream.value(_queue.first),
      ),
      playQueueProvider.overrideWith((ref) => Stream.value(_queue)),
      playbackStateProvider.overrideWith(
        (ref) => Stream.value(PlaybackState(queueIndex: 0)),
      ),
    ],
  );
  addTearDown(container.dispose);
  await tester.pumpWidget(
    UncontrolledProviderScope(
      container: container,
      child: MaterialApp(
        theme: theme,
        locale: const Locale('en'),
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        home: Scaffold(
          body: mornye
              ? MornyePlayerQueue(colorScheme: theme.colorScheme)
              : PlayerQueueSheet(
                  colorScheme: theme.colorScheme,
                  scrollController: ScrollController(),
                  menuHeader: menuHeader,
                  embedded: embedded,
                ),
        ),
      ),
    ),
  );
  await tester.pumpAndSettle();
  return (player, container);
}

Future<void> _swipeAway(WidgetTester tester, String title) async {
  await tester.drag(find.text(title), const Offset(-600, 0));
  await tester.pumpAndSettle();
}

void main() {
  for (final mornye in [false, true]) {
    testWidgets('the header lock blocks dragging and swiping ($mornye)', (
      tester,
    ) async {
      final (player, container) = await _pump(tester, mornye: mornye);
      expect(find.byType(ReorderableDragStartListener), findsWidgets);

      await tester.tap(findByTooltip('Lock queue'));
      await tester.pumpAndSettle();
      expect(container.read(settingsProvider).queueLocked, isTrue);
      expect(findByTooltip('Unlock queue'), findsOneWidget);
      expect(find.byType(ReorderableDragStartListener), findsNothing);
      for (final row in tester.widgetList<PlayerQueueDismissible>(
        find.byType(PlayerQueueDismissible),
      )) {
        expect(row.enabled, isFalse);
      }
      await _swipeAway(tester, 'Next');
      expect(player.removed, isEmpty);
      // Tapping a song still plays it.
      await tester.tap(find.text('Last'));
      expect(player.jumpedTo, 2);

      await tester.tap(findByTooltip('Unlock queue'));
      await tester.pumpAndSettle();
      expect(container.read(settingsProvider).queueLocked, isFalse);
      expect(find.byType(ReorderableDragStartListener), findsWidgets);
      await _swipeAway(tester, 'Next');
      expect(player.removed, ['Next']);
      expect(tester.takeException(), isNull);
    });

    testWidgets('a device that takes no queue edits shows none ($mornye)', (
      tester,
    ) async {
      final (player, _) = await _pump(tester, mornye: mornye, editable: false);
      expect(find.byType(ReorderableDragStartListener), findsNothing);
      for (final row in tester.widgetList<PlayerQueueDismissible>(
        find.byType(PlayerQueueDismissible),
      )) {
        expect(row.enabled, isFalse);
      }
      await _swipeAway(tester, 'Next');
      expect(player.removed, isEmpty);
      await tester.tap(find.text('Last'));
      expect(player.jumpedTo, 2);
      expect(tester.takeException(), isNull);
    });
  }

  for (final (name, locked, editable) in [
    ('an editable queue lifts the row', false, true),
    ('a locked queue never lifts a row', true, true),
    ('a queue that takes no edits never lifts a row', false, false),
  ]) {
    testWidgets('$name held and dragged on a phone', (tester) async {
      final played = <Object?>[];
      tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
        SystemChannels.platform,
        (call) async {
          if (call.method == 'HapticFeedback.vibrate') {
            played.add(call.arguments);
          }
          return null;
        },
      );
      addTearDown(
        () => tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
          SystemChannels.platform,
          null,
        ),
      );
      final (player, _) = await _pump(
        tester,
        mornye: false,
        locked: locked,
        editable: editable,
      );
      final fixed = locked || !editable;
      final gesture = await tester.startGesture(
        tester.getCenter(find.text('Next')),
      );
      await tester.pump(kLongPressTimeout + const Duration(milliseconds: 50));
      for (var i = 0; i < 6; i++) {
        await gesture.moveBy(const Offset(0, 12));
        await tester.pump(const Duration(milliseconds: 16));
      }
      expect(find.byType(ReorderLift), fixed ? findsNothing : findsOneWidget);
      expect(played, fixed ? isEmpty : ['HapticFeedbackType.selectionClick']);
      await gesture.up();
      await tester.pumpAndSettle();
      expect(find.byType(ReorderLift), findsNothing);
      if (fixed) expect(player.moved, isEmpty);
      expect(tester.takeException(), isNull);
    });
  }

  for (final locked in [false, true]) {
    testWidgets('a computer draws one drag handle per row '
        '${locked ? 'and none when locked' : 'and drags from it'}', (
      tester,
    ) async {
      debugDefaultTargetPlatformOverride = TargetPlatform.macOS;
      try {
        final (player, _) = await _pump(tester, mornye: false, locked: locked);
        final rows = find.byType(ListTile).evaluate().length;
        expect(rows, _queue.length);
        // The list paints no handle of its own over the row's.
        expect(find.byIcon(Icons.drag_handle), findsNothing);
        expect(
          find.byType(ReorderableDragStartListener),
          locked ? findsNothing : findsNWidgets(rows),
        );
        if (!locked) {
          // A mouse drags the row from its handle at once.
          final handle = find.descendant(
            of: find.widgetWithText(ListTile, 'Next'),
            matching: find.byType(ReorderableDragStartListener),
          );
          await tester.drag(handle, const Offset(0, 200));
          await tester.pumpAndSettle();
          expect(player.moved, isNotEmpty);
        }
        expect(tester.takeException(), isNull);
      } finally {
        debugDefaultTargetPlatformOverride = null;
      }
    });
  }

  for (final embedded in [false, true]) {
    testWidgets('a short header keeps one More button that locks the queue '
        '(embedded: $embedded)', (tester) async {
      final (_, container) = await _pump(
        tester,
        mornye: false,
        menuHeader: true,
        embedded: embedded,
      );
      final more = find.byKey(const ValueKey('queue-more'));
      expect(more, findsOneWidget);
      expect(find.byType(ExpressiveIconButton), findsNothing);
      expect(findByTooltip('Lock queue'), findsNothing);
      // The wide button waits for an empty queue.
      expect(find.text('Shuffle library'), findsNothing);

      await tester.tap(more);
      await tester.pumpAndSettle();
      for (final label in [
        'Save queue as playlist',
        'Lock queue',
        'Autoplay',
        'Shuffle library',
      ]) {
        expect(find.text(label), findsOneWidget);
      }
      await tester.tap(find.text('Lock queue'));
      await tester.pumpAndSettle();
      expect(container.read(settingsProvider).queueLocked, isTrue);
      expect(find.byType(ReorderableDragStartListener), findsNothing);
      expect(tester.takeException(), isNull);
    });
  }

  testWidgets('only the playing copy of a song queued twice is current', (
    tester,
  ) async {
    final current = MediaItem(id: 'Song', title: 'Song', artist: 'Artist');
    final copy = MediaItem(id: 'Song', title: 'Song', artist: 'Artist');
    final queue = [
      current,
      MediaItem(id: 'Next', title: 'Next', artist: 'Artist'),
      copy,
    ];
    final player = _Player();
    final container = ProviderContainer(
      overrides: [
        settingsProvider.overrideWith(() => _Settings(const AppSettings())),
        musicPlayerControllerProvider.overrideWithValue(player),
        currentMediaItemProvider.overrideWithBuild(
          (ref, notifier) => Stream.value(current),
        ),
        playQueueProvider.overrideWith((ref) => Stream.value(queue)),
        playbackStateProvider.overrideWith(
          (ref) => Stream.value(PlaybackState(queueIndex: 0)),
        ),
      ],
    );
    addTearDown(container.dispose);
    final theme = AppTheme.light();
    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: MaterialApp(
          theme: theme,
          locale: const Locale('en'),
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          home: Scaffold(
            body: PlayerQueueSheet(
              colorScheme: theme.colorScheme,
              scrollController: ScrollController(),
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    final rows = tester
        .widgetList<PlayerQueueDismissible>(find.byType(PlayerQueueDismissible))
        .toList();
    expect(rows.map((row) => row.enabled), [false, true, true]);
    expect(
      tester.widgetList<ListTile>(find.byType(ListTile)).map((t) => t.selected),
      [true, false, false],
    );
    await tester.drag(find.text('Song').last, const Offset(-600, 0));
    await tester.pumpAndSettle();
    expect(player.removedItems.single, same(copy));
    expect(tester.takeException(), isNull);
  });

  testWidgets('a saved lock applies when the queue opens', (tester) async {
    await _pump(tester, mornye: false, locked: true);
    expect(findByTooltip('Unlock queue'), findsOneWidget);
    expect(find.byType(ReorderableDragStartListener), findsNothing);
  });

  test('the lock defaults to off and round-trips through JSON', () {
    expect(const AppSettings().queueLocked, isFalse);
    expect(AppSettings.fromJson(const {}).queueLocked, isFalse);
    final on = const AppSettings().copyWith(queueLocked: true);
    expect(on.toJson()['queueLocked'], isTrue);
    expect(AppSettings.fromJson(on.toJson()).queueLocked, isTrue);
  });
}
