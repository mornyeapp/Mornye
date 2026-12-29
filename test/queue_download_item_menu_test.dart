import 'package:flutter/gestures.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mornye/controllers/completion_bridge_tracker.dart';
import 'package:mornye/l10n/l10n.dart';
import 'package:mornye/models/download_item.dart';
import 'package:mornye/models/settings.dart';
import 'package:mornye/models/track.dart';
import 'package:mornye/models/unified_library_item.dart';
import 'package:mornye/providers/download_queue_provider.dart';
import 'package:mornye/providers/network_upload_provider.dart';
import 'package:mornye/providers/settings_provider.dart';
import 'package:mornye/screens/queue_tab.dart';
import 'package:mornye/theme/app_theme.dart';
import 'package:mornye/theme/mornye_theme.dart';
import 'package:mornye/utils/desktop_platform.dart';
import 'package:mornye/widgets/app_alert_dialog.dart';
import 'package:mornye/widgets/app_icon_button.dart';
import 'package:mornye/widgets/app_progress_indicator.dart';
import 'package:mornye/widgets/desktop/context_menu.dart';
import 'package:mornye/widgets/desktop/desktop_download_row.dart';
import 'package:mornye/widgets/desktop/library_track_menu.dart';
import 'package:mornye/widgets/track_card.dart';

import 'support/fixed_settings.dart';

class _History extends DownloadHistoryNotifier {
  @override
  DownloadHistoryState build() => DownloadHistoryState();
}

class _CompletedSong extends DownloadHistoryItem {
  _CompletedSong(String id, String path)
    : super(
        id: id,
        trackName: id,
        artistName: 'Artist',
        albumName: 'Album',
        service: 'example',
        filePath: path,
        downloadedAt: DateTime.utc(2026),
      );

  int reads = 0;

  @override
  String get filePath {
    reads++;
    return super.filePath;
  }
}

class _ProgressLookup extends Fake implements DownloadQueueLookup {
  _ProgressLookup(this.lookup);
  final DownloadQueueLookup lookup;
  int reads = 0;

  @override
  List<String> get itemIds => lookup.itemIds;

  @override
  List<String> get notCompletedItemIds => lookup.notCompletedItemIds;

  @override
  Map<String, DownloadItem> get byItemId {
    reads++;
    return lookup.byItemId;
  }
}

class _Queue extends DownloadQueueNotifier {
  _Queue(this.items);

  final List<DownloadItem> items;
  final dismissed = <String>[];

  @override
  void dismissItem(String id) => dismissed.add(id);

  void replace(DownloadItem item) => state = state.copyWith(items: [item]);

  void reportChecks(Object? checks, {bool paused = false}) {
    state = state.copyWith(isPaused: paused).withSessionChecks(checks);
  }

  @override
  DownloadQueueState build() =>
      const DownloadQueueState().copyWith(items: items, isPaused: true);

  void become(DownloadStatus status, {double progress = 0, int index = 0}) =>
      state = state.copyWith(
        items: [...state.items]
          ..[index] = state.items[index].copyWith(
            status: status,
            progress: progress,
          ),
      );

  void advance(double progress, {double? speed}) {
    state = state.withItemReplacements({
      0: state.items.single.copyWith(progress: progress, speedMBps: speed),
    });
  }
}

DownloadItem _download(
  DownloadStatus status, {
  double progress = 0,
  String name = 'Song',
  String? operationSeed,
}) => DownloadItem(
  id: 'download-${status.name}-$name',
  operationSeed: operationSeed,
  track: Track(
    id: 'example:$name',
    name: name,
    artistName: 'Artist',
    albumName: 'Album',
    albumId: 'example-album',
    duration: 180,
    source: 'example',
  ),
  service: 'example',
  status: status,
  progress: progress,
  createdAt: DateTime.utc(2026),
  error: status == DownloadStatus.failed ? 'Connection refused' : null,
  errorType: status == DownloadStatus.failed ? DownloadErrorType.network : null,
);

Future<AppLocalizations> _pumpQueue(
  WidgetTester tester,
  DownloadItem item, {
  required bool mornye,
  bool settle = true,
  bool grid = false,
  bool inline = false,
  List<DownloadItem> others = const [],
}) async {
  tester.view.physicalSize = const Size(430, 1000);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  await tester.pumpWidget(
    ProviderScope(
      overrides: [
        settingsProvider.overrideWith(
          grid || inline
              ? () => FixedSettingsNotifier(
                  AppSettings(
                    defaultLibraryView: 'all',
                    historyViewMode: grid ? 'grid' : 'list',
                    listeningStatisticsEnabled: false,
                  ),
                )
              : FixedSettingsNotifier.new,
        ),
        downloadHistoryProvider.overrideWith(_History.new),
        downloadQueueProvider.overrideWith(() => _Queue([item, ...others])),
      ],
      child: MaterialApp(
        theme: mornye ? MornyeTheme.build(Brightness.dark) : AppTheme.dark(),
        localizationsDelegates: appLocalizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        home: Scaffold(
          body: QueueTab(librarySection: grid || inline ? null : 'downloads'),
        ),
      ),
    ),
  );
  if (settle) {
    await tester.pumpAndSettle();
  } else {
    await tester.pump();
  }
  return tester.element(find.byType(QueueTab)).l10n;
}

/// Row buttons named [label], in either style.
Finder _rowButton(String label) => find.byWidgetPredicate(
  (widget) => widget is AppIconButton && widget.tooltip == label,
);

/// Records what the app puts on the clipboard.
List<String> _mockClipboard(WidgetTester tester) {
  final copied = <String>[];
  final messenger = tester.binding.defaultBinaryMessenger;
  messenger.setMockMethodCallHandler(SystemChannels.platform, (call) async {
    if (call.method == 'Clipboard.setData') {
      copied.add((call.arguments as Map)['text'] as String);
    }
    return null;
  });
  addTearDown(
    () => messenger.setMockMethodCallHandler(SystemChannels.platform, null),
  );
  return copied;
}

/// The opacity [finder] is painted at through its nearest fade, 1 without.
double _paintedOpacity(WidgetTester tester, Finder finder) {
  final fade = find.ancestor(
    of: finder,
    matching: find.byWidgetPredicate(
      (widget) => widget is Opacity || widget is FadeTransition,
    ),
  );
  if (fade.evaluate().isEmpty) return 1;
  return switch (tester.widget(fade.first)) {
    Opacity(:final opacity) => opacity,
    FadeTransition(:final opacity) => opacity.value,
    _ => 1,
  };
}

final _scrim = find.byWidgetPredicate(
  (widget) =>
      widget is ColoredBox &&
      widget.color == Colors.black.withValues(alpha: 0.45),
);

void main() {
  tearDown(() => debugDesktopPlatformOverride = null);

  _Queue queueOf(WidgetTester tester) =>
      ProviderScope.containerOf(
            tester.element(find.byType(QueueTab)),
            listen: false,
          ).read(downloadQueueProvider.notifier)
          as _Queue;

  for (final mornye in [false, true]) {
    testWidgets(
      'desktop Delete and Backspace confirm only the focused download '
      '(Mornye: $mornye)',
      (tester) async {
        debugDesktopPlatformOverride = true;
        final first = _download(DownloadStatus.downloading, progress: 0.5);
        final second = _download(DownloadStatus.queued, name: 'Next');
        final l10n = await _pumpQueue(
          tester,
          first,
          mornye: mornye,
          others: [second],
          settle: false,
        );
        final queue = queueOf(tester);
        Future<void> settleDialog() async {
          await tester.pump();
          await tester.pump(const Duration(milliseconds: 500));
        }

        await tester.tap(
          find.text(first.track.name),
          kind: PointerDeviceKind.mouse,
        );
        await tester.pump();
        await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
        await tester.sendKeyEvent(LogicalKeyboardKey.delete);
        await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
        await settleDialog();
        expect(find.text(l10n.cancelDownloadTitle), findsNothing);
        await tester.sendKeyEvent(LogicalKeyboardKey.delete);
        await settleDialog();
        expect(
          find.text(l10n.cancelDownloadContent(first.track.name)),
          findsOneWidget,
        );
        await tester.tap(find.text(l10n.cancelDownloadKeep));
        await settleDialog();
        expect(queue.dismissed, isEmpty);
        await tester.tap(
          find.text(second.track.name),
          kind: PointerDeviceKind.mouse,
        );
        await tester.pump();
        await tester.sendKeyEvent(LogicalKeyboardKey.backspace);
        await settleDialog();
        expect(
          find.text(l10n.cancelDownloadContent(second.track.name)),
          findsOneWidget,
        );
        await tester.tap(find.text(l10n.dialogCancel));
        await settleDialog();
        expect(queue.dismissed, [second.id]);
      },
    );
  }

  testWidgets('desktop Delete dismisses a failed download only once', (
    tester,
  ) async {
    debugDesktopPlatformOverride = true;
    final item = _download(DownloadStatus.failed);
    final l10n = await _pumpQueue(tester, item, mornye: true);
    final queue = queueOf(tester);
    await tester.tap(find.text(item.track.name), kind: PointerDeviceKind.mouse);
    await tester.pumpAndSettle();
    await tester.tap(find.text(l10n.dialogCancel));
    await tester.pumpAndSettle();
    await tester.sendKeyDownEvent(LogicalKeyboardKey.delete);
    await tester.sendKeyRepeatEvent(LogicalKeyboardKey.delete);
    await tester.sendKeyUpEvent(LogicalKeyboardKey.delete);
    await tester.pumpAndSettle();
    expect(find.text(l10n.cancelDownloadTitle), findsNothing);
    expect(queue.dismissed, [item.id]);
  });

  for (final change in ['finished', 'replaced']) {
    testWidgets('confirming a desktop dismissal ignores a $change download', (
      tester,
    ) async {
      debugDesktopPlatformOverride = true;
      final item = _download(DownloadStatus.finalizing);
      final l10n = await _pumpQueue(tester, item, mornye: false, settle: false);
      final queue = queueOf(tester);
      await tester.tap(
        find.text(item.track.name),
        kind: PointerDeviceKind.mouse,
      );
      await tester.pump();
      await tester.sendKeyEvent(LogicalKeyboardKey.delete);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 500));
      if (change == 'finished') {
        queue.become(DownloadStatus.completed);
      } else {
        queue.replace(_download(item.status, operationSeed: 'next'));
      }
      await tester.pump();
      await tester.tap(find.text(l10n.dialogCancel));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 500));
      expect(queue.dismissed, isEmpty);
    });
  }

  test('progress skips completed downloads but removals clear them', () {
    final tracker = CompletionBridgeTracker();
    final active = _download(DownloadStatus.downloading);
    final initial = const DownloadQueueState().copyWith(
      items: [
        active,
        for (var i = 0; i < 100; i++)
          _download(DownloadStatus.downloading, name: 'Song $i'),
      ],
    );
    final refreshes = <Set<String>>[];
    void update(DownloadQueueLookup from, DownloadQueueLookup to) {
      tracker.onQueueLookupChanged(
        from,
        to,
        setState: (change) => change(),
        refreshPaths: refreshes.add,
      );
    }

    final batch = initial.withItemReplacements({
      for (var i = 1; i < initial.items.length; i++)
        i: initial.items[i].copyWith(
          status: DownloadStatus.completed,
          filePath: ' /music/${i % 10}.flac ',
        ),
    });
    update(initial.lookup, batch.lookup);
    expect(tracker.items, hasLength(100));
    expect(refreshes.single, {for (var i = 0; i < 10; i++) '/music/$i.flac'});
    final tick = batch.withItemReplacements({
      0: active.copyWith(progress: 0.5),
    });
    final progress = _ProgressLookup(tick.lookup);
    update(batch.lookup, progress);
    expect(progress.reads, 0);
    final removed = tick.withoutItem(tick.items.last.id);
    update(tick.lookup, removed.lookup);
    expect(tracker.items, hasLength(99));
    expect(refreshes, hasLength(1));
  });

  test('completed files refresh once per path without scanning each song', () {
    final tracker = CompletionBridgeTracker();
    final rows = List.generate(
      200,
      (i) => _CompletedSong('$i', '/music/$i.flac'),
    );
    for (var i = 100; i < 200; i++) {
      final item = _download(
        DownloadStatus.completed,
        name: '$i',
      ).copyWith(filePath: '/music/$i.flac');
      tracker.items[item.id] = item;
    }
    final history = DownloadHistoryState(items: rows);
    final checks = tracker.pathsToRefresh(history);
    final reads = rows.fold<int>(0, (total, row) => total + row.reads);
    expect(reads, lessThanOrEqualTo(rows.length + tracker.items.length));
    expect(checks, {for (var i = 100; i < 200; i++) '/music/$i.flac'});
  });

  test(
    'a moved completion checks both files without probing a format alias',
    () {
      final item = _download(
        DownloadStatus.completed,
      ).copyWith(filePath: ' /music/Song.flac ');
      final moved = _CompletedSong(item.id, '/music/new.flac');
      final edition = _CompletedSong('other', '/music/Song.mp3');
      final history = DownloadHistoryState(items: [edition, moved]);
      final tracker = CompletionBridgeTracker()..items[item.id] = item;
      // Cards accept converted formats. File probes only match exact paths.
      expect(history.completedDownload(item), same(edition));
      expect(tracker.pathsToRefresh(history), {
        '/music/Song.flac',
        '/music/new.flac',
      });
      final recent = history.copyWith(lookupItems: []);
      expect(recent.completedDownload(item), same(moved));
      expect(tracker.pathsToRefresh(recent), tracker.pathsToRefresh(history));
    },
  );

  for (final grid in [false, true]) {
    testWidgets(
      'inline downloads show newest first and pin completions (grid: $grid)',
      (tester) async {
        debugDesktopPlatformOverride = false;
        await _pumpQueue(
          tester,
          _download(DownloadStatus.queued, name: 'Earlier'),
          others: [_download(DownloadStatus.downloading, name: 'Later')],
          mornye: false,
          inline: true,
          grid: grid,
          settle: false,
        );
        await tester.pump(const Duration(milliseconds: 600));
        final cards = find.byType(grid ? TrackGridCard : TrackCard);
        List<String> titles() => [
          for (final card in tester.widgetList<Widget>(cards))
            if (card is TrackGridCard)
              card.title
            else
              (card as TrackCard).title,
        ];
        expect(titles(), ['Later', 'Earlier']);
        final queue =
            ProviderScope.containerOf(
                  tester.element(cards.first),
                  listen: false,
                ).read(downloadQueueProvider.notifier)
                as _Queue;
        queue.become(DownloadStatus.completed, index: 1);
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 600));
        expect(titles(), ['Earlier', 'Later']);
      },
    );
  }

  for (final (type, mornye, desktop) in [
    (TrackCard, false, false),
    (TrackCard, true, false),
    (TrackGridCard, false, false),
    (DesktopDownloadRow, true, true),
  ]) {
    testWidgets('progress keeps the $type in place (Mornye: $mornye)', (
      tester,
    ) async {
      debugDesktopPlatformOverride = desktop;
      final grid = type == TrackGridCard;
      await _pumpQueue(
        tester,
        _download(DownloadStatus.downloading, progress: 0.2),
        mornye: mornye,
        grid: grid,
        settle: false,
      );
      await tester.pump(const Duration(milliseconds: 600));
      final row = find.byType(type);
      final queue =
          ProviderScope.containerOf(
                tester.element(row),
                listen: false,
              ).read(downloadQueueProvider.notifier)
              as _Queue;
      var replaced = 0;
      for (var i = 1; i <= 5; i++) {
        final before = tester.widget(row);
        queue.advance(0.2 + i / 10, speed: i.toDouble());
        await tester.pump();
        if (!identical(tester.widget(row), before)) replaced++;
      }
      await tester.pump(const Duration(seconds: 1));
      expect(find.text(grid ? '70%' : '70% • 5.0 MB/s'), findsOneWidget);
      expect(replaced, 0);
    });
  }

  for (final (look, mornye, grid) in [
    ('a Material row', false, false),
    ('a Material grid cell', false, true),
    ('a Mornye row', true, false),
  ]) {
    testWidgets('$look shows only its own slow session check', (tester) async {
      debugDesktopPlatformOverride = false;
      final l10n = await _pumpQueue(
        tester,
        _download(DownloadStatus.downloading, progress: 0.42),
        mornye: mornye,
        grid: grid,
        settle: false,
        others: [
          _download(
            DownloadStatus.downloading,
            name: 'Other',
          ).copyWith(service: 'legacy'),
        ],
      );
      final container = ProviderScope.containerOf(
        tester.element(find.byType(QueueTab)),
        listen: false,
      );
      final queue = container.read(downloadQueueProvider.notifier) as _Queue;
      final bar = find.byWidgetPredicate(
        (widget) =>
            widget is AppProgressIndicator &&
            widget.semanticsLabel == l10n.queueCheckingDownloadSession,
      );
      expect(bar, findsNothing);
      queue.reportChecks({'other': 1});
      await tester.pump();
      expect(bar, findsNothing);
      queue.reportChecks({'example': 1});
      await tester.pump();
      expect(bar, findsOneWidget);
      expect(container.read(downloadQueueProvider).items.first.progress, 0.42);
      queue.reportChecks(null);
      await tester.pump();
      expect(bar, findsNothing);
      queue.reportChecks({'example': 1}, paused: true);
      await tester.pump();
      expect(bar, findsNothing);
      expect(tester.takeException(), isNull);
    });

    testWidgets('$look ${mornye ? 'swaps' : 'fades'} its cover scrim and '
        'ring as a download starts and fails', (tester) async {
      debugDesktopPlatformOverride = false;
      await _pumpQueue(
        tester,
        _download(grid ? DownloadStatus.downloading : DownloadStatus.queued),
        mornye: mornye,
        grid: grid,
        settle: false,
      );
      await tester.pump(const Duration(milliseconds: 600));
      final queue =
          ProviderScope.containerOf(
                tester.element(find.byType(QueueTab)),
                listen: false,
              ).read(downloadQueueProvider.notifier)
              as _Queue;
      final ring = find.byType(AppProgressIndicator).first;
      if (!grid) {
        expect(_scrim, findsNothing);
        queue.become(DownloadStatus.downloading, progress: 0.3);
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 32));
        if (mornye) {
          expect(_paintedOpacity(tester, _scrim), 1);
        } else {
          expect(_paintedOpacity(tester, _scrim), inExclusiveRange(0, 1));
          expect(_paintedOpacity(tester, ring), inExclusiveRange(0, 1));
        }
        await tester.pump(const Duration(milliseconds: 600));
        expect(_paintedOpacity(tester, _scrim), 1);
      }

      queue.become(DownloadStatus.failed);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 32));
      if (mornye) {
        expect(_scrim, findsNothing);
      } else {
        // On their way out with the row's control, not cut.
        expect(_paintedOpacity(tester, _scrim), inExclusiveRange(0, 1));
        expect(_paintedOpacity(tester, ring), inExclusiveRange(0, 1));
      }
      await tester.pump(const Duration(milliseconds: 600));
      expect(_scrim, findsNothing);
      // The failed download stays, so only the overlay left.
      expect(find.text('Song'), findsWidgets);
      expect(tester.takeException(), isNull);
    });
  }

  testWidgets('a downloading grid cell keeps the percentage below the ring', (
    tester,
  ) async {
    debugDesktopPlatformOverride = false;
    await _pumpQueue(
      tester,
      _download(DownloadStatus.downloading, progress: 0.42),
      mornye: false,
      grid: true,
      settle: false,
    );
    await tester.pump(const Duration(milliseconds: 100));
    final ring = find.byType(AppProgressIndicator);
    expect(find.text('42%'), findsOneWidget);
    expect(
      tester.getTopLeft(find.text('42%')).dy,
      greaterThan(tester.getBottomLeft(ring).dy),
    );
    expect(tester.takeException(), isNull);
  });

  for (final mornye in [false, true]) {
    testWidgets('a downloading row only updates changed text '
        '(Mornye: $mornye)', (tester) async {
      debugDesktopPlatformOverride = false;
      await _pumpQueue(
        tester,
        _download(
          DownloadStatus.downloading,
          progress: 0.5,
        ).copyWith(speedMBps: 1, bytesTotal: 10 * 1024 * 1024),
        mornye: mornye,
        settle: false,
      );
      final queue =
          ProviderScope.containerOf(
                tester.element(find.byType(QueueTab)),
                listen: false,
              ).read(downloadQueueProvider.notifier)
              as _Queue;
      queue.advance(0.51);
      await tester.pump();
      await tester.pump();
      final label = tester.widget<Text>(find.text('50'));
      final status = find.text('5.0 MB / 10.0 MB • 50% • 1.0 MB/s • ~5s');
      final line = tester.widget<Text>(status);
      await tester.pump(const Duration(milliseconds: 200));
      final ring = tester.widget<AppProgressIndicator>(
        find.byType(AppProgressIndicator),
      );
      expect(
        ring.valueListenable!.value,
        allOf(greaterThan(0.5), lessThan(0.505)),
      );
      expect(tester.widget<Text>(find.text('50')), same(label));
      expect(tester.widget<Text>(status), same(line));
      await tester.pump(const Duration(milliseconds: 400));
      expect(find.text('51'), findsOneWidget);
      expect(
        find.text('5.1 MB / 10.0 MB • 51% • 1.0 MB/s • ~5s'),
        findsOneWidget,
      );
      queue.advance(0.51, speed: 2);
      await tester.pump();
      expect(
        find.text('5.1 MB / 10.0 MB • 51% • 2.0 MB/s • ~2s'),
        findsOneWidget,
      );
      expect(tester.takeException(), isNull);
    });

    testWidgets('a queued row adds album and copy to its menu '
        '(Mornye: $mornye)', (tester) async {
      debugDesktopPlatformOverride = false;
      final copied = _mockClipboard(tester);
      final l10n = await _pumpQueue(
        tester,
        _download(DownloadStatus.queued),
        mornye: mornye,
      );

      // The only waiting download is next and has nowhere to move.
      expect(_rowButton(l10n.queueDownloadNext), findsNothing);
      await tester.longPress(find.text('Song'));
      await tester.pumpAndSettle();
      for (final label in [
        l10n.homeGoToAlbum,
        l10n.trackOptionCopyTrackAndArtist,
      ]) {
        expect(find.text(label), findsOneWidget, reason: label);
      }
      for (final label in [
        l10n.queueDownloadNext,
        l10n.queueMoveUp,
        l10n.queueMoveDown,
      ]) {
        expect(find.text(label), findsNothing, reason: label);
      }

      await tester.tap(find.text(l10n.trackOptionCopyTrackAndArtist));
      await tester.pumpAndSettle();
      expect(copied, ['Song - Artist']);
      expect(find.text(l10n.trackCopiedToClipboard), findsOneWidget);
      expect(find.text(l10n.queueMoveUp), findsNothing);
      expect(tester.takeException(), isNull);
    });

    testWidgets('only the download next in line drops Download next '
        '(Mornye: $mornye)', (tester) async {
      debugDesktopPlatformOverride = false;
      final l10n = await _pumpQueue(
        tester,
        _download(DownloadStatus.queued),
        others: [
          _download(DownloadStatus.queued, name: 'Later'),
          _download(DownloadStatus.queued, name: 'Last'),
        ],
        mornye: mornye,
      );

      expect(_rowButton(l10n.queueDownloadNext), findsNWidgets(2));
      await tester.longPress(find.text('Song'));
      await tester.pumpAndSettle();
      expect(find.text(l10n.queueDownloadNext), findsNothing);
      expect(find.text(l10n.queueMoveUp), findsOneWidget);
      expect(find.text(l10n.queueMoveDown), findsOneWidget);
      await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();

      await tester.longPress(find.text('Last'));
      await tester.pumpAndSettle();
      expect(find.text(l10n.queueDownloadNext), findsOneWidget);
      expect(tester.takeException(), isNull);
    });

    testWidgets('a failed row gets album and copy and keeps its dialog '
        '(Mornye: $mornye)', (tester) async {
      debugDesktopPlatformOverride = false;
      final copied = _mockClipboard(tester);
      final l10n = await _pumpQueue(
        tester,
        _download(DownloadStatus.failed),
        mornye: mornye,
      );

      await tester.tap(find.text('Song'));
      await tester.pumpAndSettle();
      final dialog = find.byType(AppAlertDialog);
      expect(dialog, findsOneWidget);
      expect(
        find.descendant(of: dialog, matching: find.text(l10n.dialogRetry)),
        findsOneWidget,
      );
      await tester.tap(
        find.descendant(of: dialog, matching: find.text(l10n.dialogCancel)),
      );
      await tester.pumpAndSettle();
      expect(dialog, findsNothing);

      await tester.longPress(find.text('Song'));
      await tester.pumpAndSettle();
      expect(find.text(l10n.homeGoToAlbum), findsOneWidget);
      expect(find.text(l10n.trackOptionCopyTrackAndArtist), findsOneWidget);
      expect(find.text(l10n.queueMoveUp), findsNothing);
      expect(find.text(l10n.queueDownloadNext), findsNothing);

      await tester.tap(find.text(l10n.trackOptionCopyTrackAndArtist));
      await tester.pumpAndSettle();
      expect(copied, ['Song - Artist']);
      expect(tester.takeException(), isNull);
    });

    testWidgets('a downloading row opens album and copy on right-click '
        '(Mornye: $mornye)', (tester) async {
      debugDesktopPlatformOverride = true;
      final l10n = await _pumpQueue(
        tester,
        _download(DownloadStatus.downloading, progress: 0.5),
        mornye: mornye,
        settle: false,
      );

      final gesture = await tester.startGesture(
        tester.getCenter(find.text('Song')),
        kind: PointerDeviceKind.mouse,
        buttons: kSecondaryButton,
      );
      await gesture.up();
      // The row's progress keeps animating, so the menu gets fixed frames.
      for (var i = 0; i < 10; i++) {
        await tester.pump(const Duration(milliseconds: 100));
      }
      expect(find.text(l10n.homeGoToAlbum), findsOneWidget);
      expect(find.text(l10n.trackOptionCopyTrackAndArtist), findsOneWidget);
      expect(find.text(l10n.queueMoveUp), findsNothing);
      expect(find.text(l10n.dialogCancel), findsNothing);
      expect(tester.takeException(), isNull);
    });
  }

  testWidgets('the desktop library menu adds album and copy to one song row', (
    tester,
  ) async {
    final copied = _mockClipboard(tester);
    final song = UnifiedLibraryItem.fromDownloadHistory(
      DownloadHistoryItem(
        id: 'example-download',
        trackName: 'Song',
        artistName: 'Artist',
        albumName: 'Album',
        filePath: '/music/song.flac',
        service: 'example',
        downloadedAt: DateTime(2026),
      ),
    );
    final other = UnifiedLibraryItem.fromDownloadHistory(
      DownloadHistoryItem(
        id: 'example-download-2',
        trackName: 'Other',
        artistName: 'Artist',
        albumName: 'Album',
        filePath: '/music/other.flac',
        service: 'example',
        downloadedAt: DateTime(2026),
      ),
    );
    late BuildContext menuContext;
    late WidgetRef menuRef;
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          settingsProvider.overrideWith(FixedSettingsNotifier.new),
          networkUploadConnectionsProvider.overrideWith((ref) async => []),
        ],
        child: MaterialApp(
          localizationsDelegates: appLocalizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          home: Scaffold(
            body: Consumer(
              builder: (context, ref, _) {
                menuContext = context;
                menuRef = ref;
                return const SizedBox();
              },
            ),
          ),
        ),
      ),
    );
    final l10n = menuContext.l10n;
    var done = 0;
    List<String> labels(List<List<ContextMenuAction>> groups) => [
      for (final group in groups)
        for (final action in group) action.label,
    ];

    final row = libraryTrackMenuGroups(
      menuContext,
      menuRef,
      items: [song],
      onDone: () => done++,
    );
    expect(
      labels(row),
      containsAll([
        l10n.homeGoToAlbum,
        l10n.trackOptionCopyTrackAndArtist,
        l10n.trackMetadataShare,
        l10n.trackOptionAddToLoved,
      ]),
    );
    // A collection header (no onDone) and a multiple selection have none.
    for (final groups in [
      libraryTrackMenuGroups(menuContext, menuRef, items: [song]),
      libraryTrackMenuGroups(
        menuContext,
        menuRef,
        items: [song, other],
        onDone: () {},
      ),
    ]) {
      expect(labels(groups), isNot(contains(l10n.homeGoToAlbum)));
      expect(
        labels(groups),
        isNot(contains(l10n.trackOptionCopyTrackAndArtist)),
      );
      expect(labels(groups), isNot(contains(l10n.trackOptionAddToLoved)));
    }

    row
        .expand((group) => group)
        .firstWhere(
          (action) => action.label == l10n.trackOptionCopyTrackAndArtist,
        )
        .onSelected!();
    await tester.pump();
    expect(copied, ['Song - Artist']);
    expect(done, 1);
    expect(find.text(l10n.trackCopiedToClipboard), findsOneWidget);
  });
}
