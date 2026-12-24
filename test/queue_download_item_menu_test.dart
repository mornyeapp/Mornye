import 'package:flutter/gestures.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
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
import 'package:mornye/widgets/desktop/library_track_menu.dart';

import 'support/fixed_settings.dart';

class _History extends DownloadHistoryNotifier {
  @override
  DownloadHistoryState build() => DownloadHistoryState();
}

class _Queue extends DownloadQueueNotifier {
  _Queue(this.items);

  final List<DownloadItem> items;

  void reportChecks(Object? checks, {bool paused = false}) {
    state = state.copyWith(isPaused: paused).withSessionChecks(checks);
  }

  @override
  DownloadQueueState build() =>
      const DownloadQueueState().copyWith(items: items, isPaused: true);

  void become(DownloadStatus status, {double progress = 0}) =>
      state = state.copyWith(
        items: [
          state.items.single.copyWith(status: status, progress: progress),
        ],
      );

  void advance(double progress, {double? speed}) {
    state = state.copyWith(
      items: [
        state.items.single.copyWith(progress: progress, speedMBps: speed),
      ],
    );
  }
}

DownloadItem _download(
  DownloadStatus status, {
  double progress = 0,
  String name = 'Song',
}) => DownloadItem(
  id: 'download-${status.name}-$name',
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
  List<DownloadItem> others = const [],
}) async {
  tester.view.physicalSize = const Size(430, 1000);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  await tester.pumpWidget(
    ProviderScope(
      overrides: [
        settingsProvider.overrideWith(
          grid
              ? () => FixedSettingsNotifier(
                  const AppSettings(
                    defaultLibraryView: 'all',
                    historyViewMode: 'grid',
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
          body: QueueTab(librarySection: grid ? null : 'downloads'),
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
