import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:intl/intl.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mornye/l10n/l10n.dart';
import 'package:mornye/models/settings.dart';
import 'package:mornye/providers/download_queue_provider.dart';
import 'package:mornye/providers/settings_provider.dart';
import 'package:mornye/screens/queue_tab.dart';
import 'package:mornye/theme/app_theme.dart';
import 'package:mornye/utils/desktop_platform.dart';

import 'support/library_widget.dart';

class _Settings extends SettingsNotifier {
  @override
  AppSettings build() => const AppSettings(
    defaultLibraryView: 'all',
    historyViewMode: 'list',
    listeningStatisticsEnabled: false,
  );
}

class _History extends DownloadHistoryNotifier {
  _History(this.dates);

  final List<DateTime> dates;

  @override
  DownloadHistoryState build() => DownloadHistoryState(
    items: [
      for (final (index, date) in dates.indexed)
        DownloadHistoryItem(
          id: 'song-$index',
          trackName: 'Song $index',
          artistName: 'Artist',
          albumName: 'Album $index',
          filePath: '/music/song-$index.flac',
          service: 'example-provider',
          downloadedAt: date,
        ),
    ],
    totalCount: dates.length,
  );
}

void main() {
  setUpLibraryWidget();

  for (final (device, size) in const [
    ('phone', Size(412, 1400)),
    ('tablet', Size(1280, 1400)),
  ]) {
    testWidgets('a $device groups its latest songs by day, then by month', (
      tester,
    ) async {
      debugDesktopPlatformOverride = false;
      tester.view.physicalSize = size;
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      final now = DateTime.now();
      DateTime ago(int days) => DateTime(now.year, now.month, now.day - days);
      final dates = [ago(0), ago(0), ago(1), ago(3), DateTime(2020, 3, 5)];
      final queue = [completedLibraryDownload()];
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            settingsProvider.overrideWith(_Settings.new),
            downloadHistoryProvider.overrideWith(() => _History(dates)),
            ...librarySources(),
            downloadQueueLookupProvider.overrideWith(
              (ref) => DownloadQueueLookup.fromItems(queue),
            ),
          ],
          child: MaterialApp(
            theme: AppTheme.light(),
            localizationsDelegates: AppLocalizations.localizationsDelegates,
            supportedLocales: AppLocalizations.supportedLocales,
            home: const Scaffold(body: QueueTab()),
          ),
        ),
      );
      for (var i = 0; i < 20; i++) {
        await tester.pump(const Duration(milliseconds: 50));
      }

      final headers = [
        'Today',
        'Yesterday',
        DateFormat('EEEE').format(ago(3)),
        'March 2020',
      ];
      var last = 0.0;
      for (final header in headers) {
        expect(find.text(header), findsOneWidget);
        final top = tester.getTopLeft(find.text(header)).dy;
        expect(top, greaterThan(last));
        last = top;
      }
      expect(
        tester.getTopLeft(find.text('Song 1')).dy,
        lessThan(tester.getTopLeft(find.text('Yesterday')).dy),
      );
    });
  }
}
