import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mornye/l10n/l10n.dart';
import 'package:mornye/models/download_item.dart';
import 'package:mornye/models/track.dart';
import 'package:mornye/providers/download_queue_provider.dart';
import 'package:mornye/providers/extension_provider.dart';
import 'package:mornye/providers/settings_provider.dart';
import 'package:mornye/screens/queue_tab.dart';
import 'package:mornye/theme/app_theme.dart';

import 'support/fixed_settings.dart';

class _History extends DownloadHistoryNotifier {
  @override
  DownloadHistoryState build() => DownloadHistoryState();
}

class _Extensions extends ExtensionNotifier {
  @override
  ExtensionState build() => const ExtensionState();
}

class _Queue extends DownloadQueueNotifier {
  _Queue(this.statuses, {required this.paused});

  final List<DownloadStatus> statuses;
  final bool paused;

  @override
  DownloadQueueState build() => const DownloadQueueState().copyWith(
    isPaused: paused,
    items: [
      for (final (index, status) in statuses.indexed)
        DownloadItem(
          id: 'download-$index',
          track: Track(
            id: 'example:song-$index',
            name: 'Song $index',
            artistName: 'Artist',
            albumName: 'Album',
            duration: 180,
          ),
          service: 'example-provider',
          status: status,
          createdAt: DateTime.utc(2026),
        ),
    ],
  );
}

Future<void> _pumpQueue(
  WidgetTester tester,
  List<DownloadStatus> statuses, {
  bool paused = false,
}) async {
  tester.view.physicalSize = const Size(430, 1000);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  await tester.pumpWidget(
    ProviderScope(
      overrides: [
        settingsProvider.overrideWith(FixedSettingsNotifier.new),
        downloadHistoryProvider.overrideWith(_History.new),
        downloadQueueProvider.overrideWith(
          () => _Queue(statuses, paused: paused),
        ),
        extensionProvider.overrideWith(_Extensions.new),
      ],
      child: MaterialApp(
        theme: AppTheme.dark(),
        localizationsDelegates: appLocalizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        home: const Scaffold(body: QueueTab(librarySection: 'downloads')),
      ),
    ),
  );
  await tester.pump();
}

void main() {
  for (final (statuses, paused, label) in [
    ([DownloadStatus.downloading], false, 'Downloading (1)'),
    ([DownloadStatus.downloading, DownloadStatus.queued], true, 'Paused (2)'),
    ([DownloadStatus.failed, DownloadStatus.failed], false, '2 failed'),
    ([DownloadStatus.failed], true, '1 failed'),
    ([DownloadStatus.failed, DownloadStatus.skipped], false, 'Stopped (2)'),
  ]) {
    testWidgets('the queue header reads "$label"', (tester) async {
      await _pumpQueue(tester, statuses, paused: paused);
      expect(find.text(label), findsOneWidget);
      await tester.pumpWidget(const SizedBox.shrink());
    });
  }
}
