import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mornye/l10n/l10n.dart';
import 'package:mornye/models/download_item.dart';
import 'package:mornye/models/track.dart';
import 'package:mornye/providers/download_queue_provider.dart';
import 'package:mornye/theme/mornye_theme.dart';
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

void main() {
  for (final mornye in [false, true]) {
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
