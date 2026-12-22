import 'dart:async';

import 'package:audio_service/audio_service.dart';
import 'package:cupertino_ui/cupertino_ui.dart';
import 'package:flutter/gestures.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mornye/l10n/l10n.dart';
import 'package:mornye/providers/music_player_provider.dart';
import 'package:mornye/models/settings.dart';
import 'package:mornye/providers/settings_provider.dart';
import 'package:mornye/theme/mornye_theme.dart';
import 'package:mornye/utils/desktop_platform.dart';
import 'package:mornye/widgets/desktop/desktop_selection.dart'
    show DesktopDoubleClick;
import 'package:mornye/widgets/mornye_player_queue.dart';
import 'package:mornye/widgets/mornye_queue_panel_row.dart';
import 'package:mornye/widgets/player_queue_artwork.dart';

import 'support/tooltip_finder.dart';

class _Player extends MusicPlayerController {
  int? jumpedTo;
  (int, int)? moved;
  bool? shuffled;
  AudioServiceRepeatMode? repeat;
  final removed = <String>[];

  @override
  Future<void> jumpTo(int index) async => jumpedTo = index;
  @override
  void moveQueueItem(int oldIndex, int newIndex) =>
      moved = (oldIndex, newIndex);
  @override
  void removeQueuedItem(MediaItem item) => removed.add(item.title);
  @override
  void removeQueuedItems(List<MediaItem> items) =>
      removed.addAll(items.map((item) => item.title));
  @override
  Future<void> setShuffle(bool enabled) async => shuffled = enabled;
  @override
  Future<void> setRepeatMode(AudioServiceRepeatMode mode) async =>
      repeat = mode;
}

class _Settings extends SettingsNotifier {
  @override
  AppSettings build() => const AppSettings();

  @override
  void setAutoMix(bool enabled) => state = state.copyWith(autoMix: enabled);

  @override
  void setAutoplay(bool enabled) => state = state.copyWith(autoplay: enabled);

  @override
  void setQueueLocked(bool locked) =>
      state = state.copyWith(queueLocked: locked);
}

void main() {
  testWidgets(
    'upcoming queue maps taps and reorders to the complete playback queue',
    (tester) async {
      final player = _Player();
      final queue = [
        for (final name in ['Previous', 'Current', 'Next', 'Last'])
          MediaItem(id: name, title: name, artist: 'Artist'),
      ];
      final theme = MornyeTheme.build(Brightness.dark);
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            settingsProvider.overrideWith(_Settings.new),
            musicPlayerControllerProvider.overrideWithValue(player),
            currentMediaItemProvider.overrideWithBuild(
              (ref, notifier) => Stream.value(queue[1]),
            ),
            playQueueProvider.overrideWith((ref) => Stream.value(queue)),
            playbackStateProvider.overrideWith(
              (ref) => Stream.value(PlaybackState(queueIndex: 1)),
            ),
          ],
          child: MaterialApp(
            theme: theme,
            localizationsDelegates: AppLocalizations.localizationsDelegates,
            supportedLocales: AppLocalizations.supportedLocales,
            home: Scaffold(
              body: MornyePlayerQueue(colorScheme: theme.colorScheme),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('Previous'), findsNothing);
      expect(find.text('Current'), findsNothing);
      await tester.tap(findByTooltip('Autoplay off'));
      await tester.pumpAndSettle();
      expect(findByTooltip('Autoplay on'), findsOneWidget);
      expect(find.text('Autoplay from your Library'), findsOneWidget);
      await tester.tap(findByTooltip('Autoplay on'));
      await tester.pumpAndSettle();
      expect(findByTooltip('Autoplay off'), findsOneWidget);
      await tester.tap(findByTooltip('AutoMix off'));
      await tester.pumpAndSettle();
      expect(findByTooltip('AutoMix on'), findsOneWidget);
      await tester.tap(findByTooltip('AutoMix on'));
      await tester.pumpAndSettle();
      expect(findByTooltip('AutoMix off'), findsOneWidget);
      await tester.tap(find.text('Last'));
      expect(player.jumpedTo, 3);
      final firstHandle = find.byType(ReorderableDragStartListener).first;
      final drag = await tester.startGesture(tester.getCenter(firstHandle));
      await tester.pump(const Duration(milliseconds: 100));
      await drag.moveBy(const Offset(0, 30));
      await tester.pump();
      await drag.moveBy(const Offset(0, 180));
      await tester.pump(const Duration(milliseconds: 300));
      await drag.up();
      await tester.pumpAndSettle();
      expect(player.moved, (2, 3));
      await tester.tap(find.byIcon(CupertinoIcons.shuffle));
      expect(player.shuffled, isTrue);
      await tester.tap(find.byIcon(CupertinoIcons.repeat));
      expect(player.repeat, AudioServiceRepeatMode.all);
      expect(find.byIcon(CupertinoIcons.ellipsis), findsNothing);
      final shuffleLibrary = AppLocalizations.of(
        tester.element(find.byType(MornyePlayerQueue)),
      ).nowPlayingShuffleLibrary;
      expect(find.text(shuffleLibrary), findsNothing);
      expect(find.text('Next'), findsOneWidget);
      expect(tester.takeException(), isNull);
    },
  );

  group('desktop panel', () {
    setUp(() => debugDesktopPlatformOverride = true);
    tearDown(() {
      debugDesktopPlatformOverride = null;
      TestWidgetsFlutterBinding.instance.handleAppLifecycleStateChanged(
        AppLifecycleState.resumed,
      );
    });

    testWidgets('rows are 48 pt, mark on a click, play on a double click '
        'and open their menu', (tester) async {
      final player = _Player();
      final queue = [
        for (final name in ['Previous', 'Current', 'Next', 'Last'])
          MediaItem(id: name, title: name, artist: 'Artist'),
      ];
      final theme = MornyeTheme.build(Brightness.dark);
      final scheme = theme.colorScheme;
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            settingsProvider.overrideWith(_Settings.new),
            musicPlayerControllerProvider.overrideWithValue(player),
            currentMediaItemProvider.overrideWithBuild(
              (ref, notifier) => Stream.value(queue[1]),
            ),
            playQueueProvider.overrideWith((ref) => Stream.value(queue)),
            playbackStateProvider.overrideWith(
              (ref) => Stream.value(PlaybackState(queueIndex: 1)),
            ),
          ],
          child: MaterialApp(
            theme: theme,
            locale: const Locale('en'),
            localizationsDelegates: AppLocalizations.localizationsDelegates,
            supportedLocales: AppLocalizations.supportedLocales,
            home: Scaffold(
              body: Align(
                alignment: Alignment.topLeft,
                child: SizedBox(
                  width: 257.5,
                  height: 600,
                  child: MornyePlayerQueue(
                    colorScheme: scheme,
                    foreground: scheme.onSurface,
                    panel: true,
                  ),
                ),
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      Finder row(String title) => find.ancestor(
        of: find.text(title),
        matching: find.byType(MornyeQueuePanelRow),
      );
      Color? fill(String title) {
        final box = tester.widget<DecoratedBox>(
          find.descendant(of: row(title), matching: find.byType(DecoratedBox)),
        );
        return (box.decoration as BoxDecoration).color;
      }

      Color? dots(String title) => tester
          .widget<IconButton>(
            find.descendant(of: row(title), matching: find.byType(IconButton)),
          )
          .style
          ?.foregroundColor
          ?.resolve({});

      // A 48 pt row: the cover 34 pt square 15.5 pt in, the title in 13 pt
      // and the artist in 11 pt 12 pt after it.
      expect(tester.getSize(row('Next')), const Size(257.5, 48));
      final cover = find.descendant(
        of: row('Next'),
        matching: find.byType(PlayerQueueArtwork),
      );
      expect(tester.getSize(cover), const Size.square(34));
      expect(tester.getTopLeft(cover).dx, 15.5);
      expect(tester.widget<Text>(find.text('Next')).style?.fontSize, 13);
      expect(tester.getTopLeft(find.text('Next')).dx, 15.5 + 34 + 12);
      final artist = find.descendant(
        of: row('Next'),
        matching: find.text('Artist'),
      );
      expect(tester.widget<Text>(artist).style?.fontSize, 11);

      // The pointer on a row turns its More dots to the accent.
      expect(dots('Next'), scheme.onSurfaceVariant);
      final mouse = await tester.createGesture(kind: PointerDeviceKind.mouse);
      addTearDown(mouse.removePointer);
      await mouse.addPointer(location: tester.getCenter(row('Next')));
      await tester.pump();
      expect(dots('Next'), scheme.primary);
      expect(dots('Last'), scheme.onSurfaceVariant);

      // A click marks the row without playing it; a second one plays it.
      await tester.tap(find.text('Last'));
      await tester.pump();
      expect(player.jumpedTo, isNull);
      expect(fill('Last'), queuePanelSelectionColor(scheme));
      expect(fill('Next'), isNull);
      expect(dots('Last'), Colors.white);
      // With another app in front the mark turns gray and the text keeps
      // its colors.
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
      await tester.pump();
      expect(fill('Last'), scheme.onSurface.withValues(alpha: 0.15));
      expect(
        tester.widget<Text>(find.text('Last')).style?.color,
        isNot(Colors.white),
      );
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      await tester.pump();
      expect(fill('Last'), queuePanelSelectionColor(scheme));
      DesktopDoubleClick.reset();
      await tester.tap(find.text('Last'));
      await tester.pump();
      await tester.tap(find.text('Last'));
      await tester.pump();
      expect(player.jumpedTo, 3);

      // A right click opens the menu that removes the song or plays it next.
      await tester.tap(find.text('Last'), buttons: kSecondaryButton);
      await tester.pumpAndSettle();
      expect(find.text('Remove from Queue'), findsOneWidget);
      await tester.tap(find.text('Play next'));
      await tester.pumpAndSettle();
      expect(player.moved, (3, 2));
      await tester.tap(
        find.descendant(of: row('Next'), matching: find.byType(IconButton)),
      );
      await tester.pumpAndSettle();
      // The first song after the playing one has nowhere sooner to go.
      expect(find.text('Play next'), findsNothing);
      await tester.tap(find.text('Remove from Queue'));
      await tester.pumpAndSettle();
      expect(player.removed, ['Next']);
      expect(tester.takeException(), isNull);
    });

    testWidgets('Play next follows a song change behind the open menu', (
      tester,
    ) async {
      final player = _Player();
      final queue = [
        for (final name in ['Current', 'Next', 'Later', 'Last'])
          MediaItem(id: name, title: name, artist: 'Artist'),
      ];
      final items = StreamController<MediaItem?>();
      final states = StreamController<PlaybackState>();
      addTearDown(items.close);
      addTearDown(states.close);
      final theme = MornyeTheme.build(Brightness.dark);
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            settingsProvider.overrideWith(_Settings.new),
            musicPlayerControllerProvider.overrideWithValue(player),
            currentMediaItemProvider.overrideWithBuild(
              (ref, notifier) => items.stream,
            ),
            playQueueProvider.overrideWith((ref) => Stream.value(queue)),
            playbackStateProvider.overrideWith((ref) => states.stream),
          ],
          child: MaterialApp(
            theme: theme,
            locale: const Locale('en'),
            localizationsDelegates: AppLocalizations.localizationsDelegates,
            supportedLocales: AppLocalizations.supportedLocales,
            home: Scaffold(
              body: SizedBox(
                width: 257.5,
                height: 600,
                child: MornyePlayerQueue(
                  colorScheme: theme.colorScheme,
                  foreground: theme.colorScheme.onSurface,
                  panel: true,
                ),
              ),
            ),
          ),
        ),
      );
      items.add(queue[0]);
      states.add(PlaybackState(queueIndex: 0));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Last'), buttons: kSecondaryButton);
      await tester.pumpAndSettle();
      items.add(queue[1]);
      states.add(PlaybackState(queueIndex: 1));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Play next'));
      await tester.pumpAndSettle();
      expect(player.moved, (3, 2));
    });

    testWidgets('Clear removes every song after the current one and hides '
        'while the queue is locked', (tester) async {
      final player = _Player();
      final queue = [
        for (final name in ['Previous', 'Current', 'Next', 'Last'])
          MediaItem(id: name, title: name, artist: 'Artist'),
      ];
      final theme = MornyeTheme.build(Brightness.dark);
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            settingsProvider.overrideWith(_Settings.new),
            musicPlayerControllerProvider.overrideWithValue(player),
            currentMediaItemProvider.overrideWithBuild(
              (ref, notifier) => Stream.value(queue[1]),
            ),
            playQueueProvider.overrideWith((ref) => Stream.value(queue)),
            playbackStateProvider.overrideWith(
              (ref) => Stream.value(PlaybackState(queueIndex: 1)),
            ),
          ],
          child: MaterialApp(
            theme: theme,
            locale: const Locale('en'),
            localizationsDelegates: AppLocalizations.localizationsDelegates,
            supportedLocales: AppLocalizations.supportedLocales,
            home: Scaffold(
              body: SizedBox(
                width: 257.5,
                height: 600,
                child: MornyePlayerQueue(
                  colorScheme: theme.colorScheme,
                  foreground: theme.colorScheme.onSurface,
                  panel: true,
                ),
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      final clear = find.byKey(const ValueKey('queue-panel-clear'));
      final label = tester.widget<Text>(
        find.descendant(of: clear, matching: find.byType(Text)),
      );
      expect(label.data, 'Clear');
      expect(label.style?.fontSize, 13);
      expect(
        label.style?.color,
        isSameColorAs(const Color.fromRGBO(255, 69, 58, 1)),
      );

      await tester.tap(clear);
      await tester.pump();
      expect(player.removed, ['Next', 'Last']);

      await tester.tap(findByTooltip('Lock queue'));
      await tester.pumpAndSettle();
      expect(clear, findsNothing);
      expect(tester.takeException(), isNull);
    });
  });

  for (final empty in [false, true]) {
    testWidgets('nothing after the playing song reads right (empty: $empty)', (
      tester,
    ) async {
      final song = MediaItem(id: 'Only', title: 'Only', artist: 'Artist');
      final theme = MornyeTheme.build(Brightness.dark);
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            settingsProvider.overrideWith(_Settings.new),
            musicPlayerControllerProvider.overrideWithValue(_Player()),
            currentMediaItemProvider.overrideWithBuild(
              (ref, notifier) => Stream.value(empty ? null : song),
            ),
            playQueueProvider.overrideWith(
              (ref) => Stream.value(empty ? const <MediaItem>[] : [song]),
            ),
            playbackStateProvider.overrideWith(
              (ref) => Stream.value(PlaybackState(queueIndex: empty ? -1 : 0)),
            ),
          ],
          child: MaterialApp(
            theme: theme,
            locale: const Locale('en'),
            localizationsDelegates: AppLocalizations.localizationsDelegates,
            supportedLocales: AppLocalizations.supportedLocales,
            home: Scaffold(
              body: MornyePlayerQueue(colorScheme: theme.colorScheme),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(
        find.text('Queue is empty'),
        empty ? findsOneWidget : findsNothing,
      );
      expect(
        find.text('Nothing queued after this song'),
        empty ? findsNothing : findsOneWidget,
      );
      expect(tester.takeException(), isNull);
    });
  }

  testWidgets('a list left far down opens there without building the rows '
      'above', (tester) async {
    final built = <int>{};
    final queue = [
      for (var index = 0; index < 300; index++) _CountedItem(index, built),
    ];
    final theme = MornyeTheme.build(Brightness.dark);
    final shown = ValueNotifier(true);
    addTearDown(shown.dispose);
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          settingsProvider.overrideWith(_Settings.new),
          musicPlayerControllerProvider.overrideWithValue(_Player()),
          currentMediaItemProvider.overrideWithBuild(
            (ref, notifier) => Stream.value(queue[0]),
          ),
          playQueueProvider.overrideWith((ref) => Stream.value(queue)),
          playbackStateProvider.overrideWith(
            (ref) => Stream.value(PlaybackState(queueIndex: 0)),
          ),
        ],
        child: MaterialApp(
          theme: theme,
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          home: Scaffold(
            body: ValueListenableBuilder(
              valueListenable: shown,
              builder: (context, shown, _) => shown
                  ? MornyePlayerQueue(colorScheme: theme.colorScheme)
                  : const SizedBox(),
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    ScrollPosition position() =>
        tester.state<ScrollableState>(find.byType(Scrollable).first).position;
    position().jumpTo(12000);
    await tester.pumpAndSettle();
    final offset = position().pixels;
    final visible = {
      for (final element in find.byType(ListTile).evaluate())
        (element.widget as ListTile).title,
    }.length;
    expect(visible, greaterThan(3));
    final firstShown = built.reduce((a, b) => a > b ? a : b) - 20;

    shown.value = false;
    await tester.pumpAndSettle();
    expect(find.byType(MornyePlayerQueue), findsNothing);
    built.clear();
    shown.value = true;
    await tester.pump();

    expect(position().pixels, offset);
    expect(built, isNotEmpty);
    expect(built.where((index) => index < firstShown), isEmpty);
    expect(find.byType(ListTile).evaluate().length, greaterThan(3));
    // The rows kept just above the screen are real ones a frame later, and
    // scrolling back up builds the rows passed.
    await tester.pumpAndSettle();
    position().jumpTo(offset - 2000);
    await tester.pumpAndSettle();
    expect(
      find.byType(SizedBox).evaluate().where((element) {
        final box = element.widget as SizedBox;
        return box.key is ObjectKey;
      }),
      isEmpty,
    );
    expect(built.where((index) => index < firstShown), isNotEmpty);
    expect(tester.takeException(), isNull);
  });
}

/// A queue entry that records when a row reads its title to draw it.
class _CountedItem extends MediaItem {
  _CountedItem(this.index, this.built)
    : super(id: 'song-$index', title: 'Song $index', artist: 'Artist');

  final int index;
  final Set<int> built;

  @override
  String get title {
    built.add(index);
    return super.title;
  }
}
