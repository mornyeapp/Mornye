import 'dart:async';

import 'package:audio_service/audio_service.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mornye/l10n/l10n.dart';
import 'package:mornye/models/settings.dart';
import 'package:mornye/providers/music_player_provider.dart';
import 'package:mornye/providers/settings_provider.dart';
import 'package:mornye/theme/app_theme.dart';
import 'package:mornye/theme/mornye_theme.dart';
import 'package:mornye/utils/desktop_platform.dart';
import 'package:mornye/widgets/app_menu_button.dart';
import 'package:mornye/widgets/cached_cover_image.dart';
import 'package:mornye/widgets/mornye_player_queue.dart';
import 'package:mornye/widgets/player_queue_sheet.dart';
import 'package:mornye/widgets/queue_menu.dart';

class _Song extends MediaItem {
  _Song(int index, Uri? cover, this.read)
    : super(id: 'song-$index', title: 'Song $index', artUri: cover);

  final VoidCallback read;

  @override
  Uri? get artUri {
    read();
    return super.artUri;
  }
}

final _songs = [
  for (final name in ['Played', 'Current', 'Next', 'Last'])
    MediaItem(id: name, title: name, artist: 'Artist'),
];

class _Player extends MusicPlayerController {
  final queue = StreamController<List<MediaItem>>.broadcast();
  bool found = true;
  int wentBack = 0;

  @override
  void Function()? clearUpcoming(List<MediaItem> shown) {
    queue.add([
      for (final item in _songs)
        if (!shown.contains(item)) item,
    ]);
    return () => queue.add(_songs);
  }

  @override
  Future<bool> previousQueue() async {
    wentBack++;
    return found;
  }
}

class _Settings extends SettingsNotifier {
  _Settings(this.locked);

  final bool locked;

  @override
  AppSettings build() => AppSettings(queueLocked: locked);

  @override
  void setQueueLocked(bool locked) =>
      state = state.copyWith(queueLocked: locked);

  @override
  void setAutoplay(bool enabled) => state = state.copyWith(autoplay: enabled);
}

enum _Place { materialPhone, materialPanel, mornyePhone, mornyePanel }

Future<_Player> _pump(
  WidgetTester tester,
  _Place place, {
  bool previous = true,
  bool locked = false,
}) async {
  final mornye = place == _Place.mornyePhone || place == _Place.mornyePanel;
  final panel = place == _Place.materialPanel || place == _Place.mornyePanel;
  debugDesktopPlatformOverride = panel;
  tester.view.physicalSize = panel
      ? const Size(360, 700)
      : const Size(390, 780);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  final player = _Player();
  final theme = mornye ? MornyeTheme.build(Brightness.dark) : AppTheme.light();
  await tester.pumpWidget(
    ProviderScope(
      overrides: [
        settingsProvider.overrideWith(() => _Settings(locked)),
        musicPlayerControllerProvider.overrideWithValue(player),
        previousQueueAvailableProvider.overrideWith(
          (ref) => Stream.value(previous),
        ),
        currentMediaItemProvider.overrideWithBuild(
          (ref, notifier) => Stream.value(_songs[1]),
        ),
        playQueueProvider.overrideWith((ref) async* {
          yield _songs;
          yield* player.queue.stream;
        }),
        playbackStateProvider.overrideWith(
          (ref) => Stream.value(PlaybackState(queueIndex: 1)),
        ),
      ],
      child: MaterialApp(
        debugShowCheckedModeBanner: false,
        theme: theme,
        locale: const Locale('en'),
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        home: Scaffold(
          body: mornye
              ? MornyePlayerQueue(
                  colorScheme: theme.colorScheme,
                  foreground: theme.colorScheme.onSurface,
                  panel: panel,
                )
              : PlayerQueueSheet(
                  colorScheme: theme.colorScheme,
                  scrollController: ScrollController(),
                  menuHeader: !panel,
                  embedded: panel,
                ),
        ),
      ),
    ),
  );
  await tester.pumpAndSettle();
  return player;
}

final _more = find.byKey(const ValueKey('queue-more'));

void main() {
  tearDown(() => debugDesktopPlatformOverride = null);

  testWidgets('Material reads up to three distinct covers once per menu', (
    tester,
  ) async {
    final player = _Player();
    var reads = 0;
    Uri cover(int index) => Uri.file('/queue-test/$index.png');
    final upcoming = List<MediaItem>.generate(
      4000,
      (i) => _Song(i, i == 0 ? null : cover(i == 2 ? 1 : i), () => reads++),
    );
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          settingsProvider.overrideWith(() => _Settings(false)),
          musicPlayerControllerProvider.overrideWithValue(player),
        ],
        child: MaterialApp(
          theme: AppTheme.light(),
          localizationsDelegates: appLocalizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          home: Scaffold(
            body: Center(
              child: QueueMenuButton(
                color: Colors.black,
                upcoming: upcoming,
                items: const [
                  AppMenuItem(value: QueueAction.lock, label: 'Lock queue'),
                  AppMenuItem(value: QueueAction.autoplay, label: 'Autoplay'),
                ],
              ),
            ),
          ),
        ),
      ),
    );
    expect(reads, 0);
    await tester.tap(_more);
    await tester.pumpAndSettle();
    final opened = reads;
    final images = tester.widgetList<LocalOrNetworkCoverImage>(
      find.byType(LocalOrNetworkCoverImage),
    );
    expect(images.map((image) => image.url), [
      for (final id in [4, 3, 1]) cover(id).toString(),
    ]);
    for (final label in ['Lock queue', 'Autoplay']) {
      await tester.tap(find.text(label));
      await tester.pumpAndSettle();
    }
    expect([opened, reads], [5, 5]);
  });

  for (final place in _Place.values) {
    testWidgets('Clear empties what is next and Undo brings it back '
        '(${place.name})', (tester) async {
      await _pump(tester, place);
      if (place == _Place.mornyePanel) {
        await tester.tap(find.byKey(const ValueKey('queue-panel-clear')));
      } else {
        await tester.tap(_more);
        await tester.pumpAndSettle();
        await tester.tap(find.text("Clear what's next"));
      }
      await tester.pumpAndSettle();
      expect(find.text('Next'), findsNothing);
      expect(find.text('Last'), findsNothing);
      expect(find.text('Nothing is up next now'), findsOneWidget);

      await tester.tap(find.text('Undo'));
      await tester.pumpAndSettle();
      expect(find.text('Next'), findsOneWidget);
      expect(find.text('Last'), findsOneWidget);
      expect(tester.takeException(), isNull);
      debugDesktopPlatformOverride = null;
    });

    testWidgets('the menu goes back to the previous queue (${place.name})', (
      tester,
    ) async {
      final player = await _pump(tester, place);
      await tester.tap(_more);
      await tester.pumpAndSettle();
      await tester.tap(find.text('Previous queue'));
      await tester.pumpAndSettle();
      expect(player.wentBack, 1);
      expect(find.byType(SnackBar), findsNothing);

      player.found = false;
      await tester.tap(_more);
      await tester.pumpAndSettle();
      await tester.tap(find.text('Previous queue'));
      await tester.pumpAndSettle();
      expect(
        find.text("The songs of the previous queue can't be found"),
        findsOneWidget,
      );
      debugDesktopPlatformOverride = null;
    });

    testWidgets('a locked queue is not cleared and none before is not offered '
        '(${place.name})', (tester) async {
      await _pump(tester, place, previous: false, locked: true);
      expect(find.byKey(const ValueKey('queue-panel-clear')), findsNothing);
      await tester.tap(_more);
      await tester.pumpAndSettle();
      expect(find.text('Save queue as playlist'), findsOneWidget);
      expect(find.text("Clear what's next"), findsNothing);
      expect(find.text('Previous queue'), findsNothing);
      debugDesktopPlatformOverride = null;
    });
  }
}
