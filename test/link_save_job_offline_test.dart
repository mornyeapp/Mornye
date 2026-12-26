import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mornye/l10n/l10n.dart';
import 'package:mornye/models/library_database_models.dart';
import 'package:mornye/providers/local_library_provider.dart';
import 'package:mornye/services/link/features/link_download_completion.dart';
import 'package:mornye/services/link/features/link_download_host.dart';
import 'package:mornye/services/link/features/link_downloads.dart';
import 'package:mornye/services/link/features/link_save_offline.dart';
import 'package:mornye/services/link/features/link_track_refs.dart';
import 'package:mornye/services/link/link_client_api.dart';
import 'package:mornye/services/link/link_protocol.dart';
import 'package:mornye/services/link/link_transfers.dart';
import 'package:mornye/theme/app_theme.dart';
import 'package:mornye/widgets/link/server_downloads/link_server_download_job_page.dart';
import 'package:mornye/widgets/link/server_downloads/link_server_downloads_source.dart';

import 'support/link_fakes.dart';

const _nas = LinkServerRecord(
  serverId: 'nas',
  name: 'Home NAS',
  connectionId: 'conn-nas',
  address: 'https://192.0.2.20:8443',
  fingerprint: 'ef:01',
  platform: 'linux',
  features: [LinkHostFeatures.downloads, LinkHostFeatures.downloadsJobs],
);

const _tracks = [
  LinkDesktopDownload(
    id: 'j1:0',
    title: 'One',
    artist: 'Artist',
    status: 'completed',
  ),
  LinkDesktopDownload(
    id: 'j1:1',
    title: 'Two',
    artist: 'Artist',
    status: 'failed',
  ),
];

class _Actions implements LinkServerDownloadActions {
  @override
  Future<void> pause(String jobId) async {}

  @override
  Future<void> resume(String jobId) async {}

  @override
  Future<void> cancel(String jobId) async {}

  @override
  Future<void> retry(String jobId) async {}

  @override
  Future<void> hide(Iterable<String> jobIds) async {}

  @override
  Future<List<LinkDesktopDownload>> tracksOf(String jobId) async => _tracks;
}

class _Library extends LocalLibraryNotifier {
  @override
  LocalLibraryState build() => LocalLibraryState();
}

LinkDownloadJob _job({
  String status = 'completed',
  int completed = 1,
  int failed = 1,
}) => LinkDownloadJob(
  id: 'j1',
  title: 'Road trip',
  kind: 'playlist',
  status: status,
  total: 2,
  completed: completed,
  failed: failed,
);

void main() {
  late FakeLinkClient nas;
  late List<String> lookups;
  late List<List<String>> queued;

  setUp(() {
    nas = FakeLinkClient(server: _nas);
    lookups = [];
    queued = [];
  });

  Widget page(LinkDownloadJob job, {bool inLibrary = true}) => ProviderScope(
    overrides: [
      linkServerDownloadActionsProvider.overrideWith((ref, _) => _Actions()),
      localLibraryProvider.overrideWith(_Library.new),
      linkDownloadClientProvider('nas').overrideWithValue(nas),
      linkDownloadJobOfflineSaverProvider.overrideWithValue(
        LinkDownloadJobOfflineSaver(
          client: (serverId) => serverId == 'nas' ? nas : null,
          findSongs: (title, artist) async {
            lookups.add(title);
            if (!inLibrary) return const [];
            return [
              LocalLibraryItem(
                id: 'row-$title',
                trackName: title,
                artistName: artist,
                albumName: 'Album',
                filePath: linkDesktopSongSource(_nas, title, format: 'flac'),
                scannedAt: DateTime(2026),
                format: 'flac',
              ),
            ];
          },
          queue: (client, List<LinkOfflineSong> songs) {
            queued.add([for (final song in songs) song.songId]);
            return LinkTransfer(
              direction: LinkTransferDirection.incoming,
              peerId: client.server.serverId,
              peerName: client.server.name,
              entries: const [
                LinkTransferEntry(title: 'One', artist: 'Artist'),
              ],
              status: const LinkTransferStatus(
                transferId: 't1',
                state: LinkTransferState.queued,
                total: 1,
              ),
              startedAt: DateTime(2026),
            );
          },
        ),
      ),
    ],
    child: MaterialApp(
      theme: AppTheme.light(),
      localizationsDelegates: AppLocalizations.localizationsDelegates,
      supportedLocales: AppLocalizations.supportedLocales,
      home: LinkServerDownloadJobPage(serverId: 'nas', job: job),
    ),
  );

  Future<void> settle(WidgetTester tester) async {
    await tester.pump();
    await tester.pump(const Duration(seconds: 1));
  }

  final button = find.byKey(const ValueKey('server-download-save-offline'));

  testWidgets('a finished job with songs saves them offline', (tester) async {
    await tester.pumpWidget(page(_job()));
    await settle(tester);

    expect(button, findsOneWidget);
    expect(find.text('Save offline'), findsOneWidget);
    await tester.tap(button);
    await settle(tester);

    // The page's tracks, without the failed one and without asking the
    // host again.
    expect(lookups, ['One']);
    expect(nas.gets, isEmpty);
    expect(queued, [
      ['One'],
    ]);
    expect(find.textContaining('Home NAS'), findsOneWidget);
  });

  testWidgets('no Save offline without songs or before the end', (
    tester,
  ) async {
    await tester.pumpWidget(
      page(_job(status: 'failed', completed: 0, failed: 2)),
    );
    await settle(tester);
    expect(button, findsNothing);

    await tester.pumpWidget(page(_job(status: 'downloading', failed: 0)));
    await settle(tester);
    expect(button, findsNothing);
  });

  testWidgets('says when the songs are not in Library yet', (tester) async {
    await tester.pumpWidget(page(_job(), inLibrary: false));
    await settle(tester);
    await tester.tap(button);
    await settle(tester);
    expect(queued, isEmpty);
    expect(
      find.text("These songs are not in Home NAS's library on this phone yet"),
      findsOneWidget,
    );
  });
}
