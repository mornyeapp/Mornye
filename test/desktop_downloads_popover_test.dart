import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mornye/l10n/l10n.dart';
import 'package:mornye/models/download_item.dart';
import 'package:mornye/models/track.dart';
import 'package:mornye/providers/download_queue_provider.dart';
import 'package:mornye/theme/mornye_theme.dart';
import 'package:mornye/widgets/app_progress_indicator.dart';
import 'package:mornye/widgets/desktop/desktop_downloads_button.dart';

DownloadItem _item(String id, DownloadStatus status) => DownloadItem(
  id: id,
  track: Track(
    id: id,
    name: 'Song $id',
    artistName: 'Artist',
    albumName: 'Album',
    duration: 180,
  ),
  service: 'example-provider',
  status: status,
  createdAt: DateTime.utc(2026),
);

class _WaitingItem extends DownloadItem {
  _WaitingItem(String id, this.onStatusRead)
    : super(
        id: id,
        track: _item(id, DownloadStatus.queued).track,
        service: 'example-provider',
        createdAt: DateTime.utc(2026),
      );

  final void Function() onStatusRead;

  @override
  DownloadStatus get status {
    onStatusRead();
    return super.status;
  }
}

void main() {
  for (final mornye in [false, true]) {
    testWidgets('the ring counts waiting rows without reading them ($mornye)', (
      tester,
    ) async {
      var reads = 0;
      var queue = const DownloadQueueState().copyWith(
        items: [
          _WaitingItem('first', () => reads++),
          _item('download', DownloadStatus.downloading).copyWith(progress: .4),
          _WaitingItem('second', () => reads++),
          _item('finalize', DownloadStatus.finalizing),
          _item('completed', DownloadStatus.completed),
        ],
      );
      Future<void> pump() => tester.pumpWidget(
        ProviderScope(
          overrides: [
            downloadQueueLookupProvider.overrideWithValue(queue.lookup),
          ],
          child: MaterialApp(
            theme: mornye ? MornyeTheme.build(Brightness.dark) : ThemeData(),
            localizationsDelegates: AppLocalizations.localizationsDelegates,
            supportedLocales: AppLocalizations.supportedLocales,
            home: const Scaffold(body: Center(child: DesktopDownloadsButton())),
          ),
        ),
      );

      const ringKey = ValueKey('desktop-downloads-progress');
      reads = 0;
      await pump();
      expect(
        tester.widget<AppProgressIndicator>(find.byKey(ringKey)).value,
        .35,
      );
      expect(reads, 0);

      queue = queue.withItemReplacements({
        1: queue.items[1].copyWith(progress: .8),
      });
      reads = 0;
      await pump();
      expect(
        tester.widget<AppProgressIndicator>(find.byKey(ringKey)).value,
        .45,
      );
      expect(reads, 0);
    });

    testWidgets('the ring fades in and out with the queue ($mornye)', (
      tester,
    ) async {
      final ring = find.byKey(const ValueKey('desktop-downloads-progress'));
      Future<void> pump(List<DownloadItem> items) => tester.pumpWidget(
        ProviderScope(
          overrides: [
            downloadQueueLookupProvider.overrideWithValue(
              DownloadQueueLookup.fromItems(items),
            ),
          ],
          child: MaterialApp(
            theme: mornye ? MornyeTheme.build(Brightness.dark) : ThemeData(),
            localizationsDelegates: AppLocalizations.localizationsDelegates,
            supportedLocales: AppLocalizations.supportedLocales,
            home: const Scaffold(body: Center(child: DesktopDownloadsButton())),
          ),
        ),
      );
      double seen() => tester
          .widget<FadeTransition>(
            find
                .ancestor(of: ring, matching: find.byType(FadeTransition))
                .first,
          )
          .opacity
          .value;
      await pump([]);
      await pump([_item('a', DownloadStatus.downloading)]);
      expect(seen(), lessThan(0.1));
      await tester.pumpAndSettle();
      expect(seen(), 1);
      await pump([]);
      expect(seen(), greaterThan(0.9));
      await tester.pumpAndSettle();
      expect(ring, findsNothing);
    });

    testWidgets('the popover counts failed downloads ($mornye)', (
      tester,
    ) async {
      Future<void> pump(List<DownloadItem> items) => tester.pumpWidget(
        ProviderScope(
          overrides: [
            downloadQueueLookupProvider.overrideWithValue(
              DownloadQueueLookup.fromItems(items),
            ),
          ],
          child: MaterialApp(
            theme: mornye ? MornyeTheme.build(Brightness.dark) : ThemeData(),
            localizationsDelegates: AppLocalizations.localizationsDelegates,
            supportedLocales: AppLocalizations.supportedLocales,
            home: Scaffold(body: DesktopDownloadsPopover(onShowAll: () {})),
          ),
        ),
      );

      await pump([_item('done', DownloadStatus.completed)]);
      expect(find.text('No active downloads'), findsOneWidget);
      expect(
        find.byKey(const ValueKey('desktop-downloads-failed')),
        findsNothing,
      );

      await pump([
        _item('a', DownloadStatus.failed),
        _item('b', DownloadStatus.failed),
      ]);
      expect(find.text('No active downloads'), findsOneWidget);
      expect(find.text('2 failed'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });
  }
}
