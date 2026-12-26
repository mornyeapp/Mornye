import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mornye/l10n/app_localizations.dart';
import 'package:mornye/providers/local_library_provider.dart';
import 'package:mornye/services/library_database.dart';
import 'package:mornye/services/link/client/link_client_controller.dart';
import 'package:mornye/services/link/features/link_downloads.dart';
import 'package:mornye/services/link/link_client_api.dart';
import 'package:mornye/services/link/link_protocol.dart';
import 'package:mornye/services/shell_navigation_service.dart';
import 'package:mornye/theme/app_theme.dart';
import 'package:mornye/theme/mornye_theme.dart';
import 'package:mornye/widgets/in_library_badge.dart';
import 'package:mornye/widgets/link/server_downloads/link_server_download_job_page.dart';
import 'package:mornye/widgets/link/server_downloads/link_server_downloads_source.dart';
import 'package:mornye/widgets/link/server_downloads/link_server_downloads_view.dart';

import 'package:shared_preferences/shared_preferences.dart';

import 'support/link_fakes.dart';

const _nas = LinkServerRecord(
  serverId: 'nas',
  name: 'Home NAS',
  connectionId: 'conn-nas',
  address: 'https://192.0.2.20:8443',
  fingerprint: 'ef:01',
  features: [LinkHostFeatures.downloads, LinkHostFeatures.downloadsJobs],
);

const _mac = LinkServerRecord(
  serverId: 'mac',
  name: 'Studio Mac',
  connectionId: 'conn-mac',
  address: 'https://192.0.2.10:8443',
  fingerprint: 'ab:cd',
  features: [LinkHostFeatures.downloads],
);

/// A phone host: it keeps no download queue for others.
const _phone = LinkServerRecord(
  serverId: 'pixel',
  name: 'Pixel',
  connectionId: 'conn-pixel',
  address: 'https://192.0.2.30:8443',
  fingerprint: '23:45',
  platform: 'android',
);

class _Controller extends LinkClientController {
  _Controller(this.initial, this.clients);

  final LinkClientState initial;
  final Map<String, LinkClientApi> clients;

  @override
  LinkClientState build() => initial;

  @override
  LinkClientApi? clientFor(String serverId) => clients[serverId];
}

class _Actions implements LinkServerDownloadActions {
  _Actions({this.tracks = const {}});

  final Map<String, List<LinkDesktopDownload>> tracks;
  final calls = <String>[];

  @override
  Future<void> pause(String jobId) async => calls.add('pause $jobId');

  @override
  Future<void> resume(String jobId) async => calls.add('resume $jobId');

  @override
  Future<void> cancel(String jobId) async => calls.add('cancel $jobId');

  @override
  Future<void> retry(String jobId) async => calls.add('retry $jobId');

  @override
  Future<void> hide(Iterable<String> jobIds) async =>
      calls.add('hide ${jobIds.join(',')}');

  @override
  Future<List<LinkDesktopDownload>> tracksOf(String jobId) async =>
      tracks[jobId] ?? const [];
}

class _Library extends LocalLibraryNotifier {
  _Library(this.keys);

  final Set<String> keys;

  @override
  LocalLibraryState build() => LocalLibraryState(trackKeySet: keys);
}

const _running = LinkDownloadJob(
  id: 'j1',
  title: 'Road trip',
  kind: 'playlist',
  status: 'downloading',
  total: 12,
  completed: 5,
  skipped: 1,
  current: 'Song seven',
);

const _paused = LinkDownloadJob(
  id: 'j2',
  title: 'Blue Album',
  kind: 'album',
  status: 'paused',
  total: 10,
  completed: 2,
);

const _failed = LinkDownloadJob(
  id: 'j3',
  title: 'Broken link',
  status: 'failed',
  total: 3,
  failed: 3,
  error: 'Nothing found',
);

const _done = LinkDownloadJob(
  id: 'j4',
  title: 'Single',
  kind: 'track',
  status: 'completed',
  total: 1,
  completed: 1,
);

LinkDesktopDownload _item(String id, String title, String status) =>
    LinkDesktopDownload(id: id, title: title, artist: 'Band', status: status);

void main() {
  setUp(() => SharedPreferences.setMockInitialValues({}));

  Widget host({
    required ThemeData theme,
    List<LinkServerRecord> servers = const [_nas],
    Map<String, LinkConnectionState> connections = const {
      'nas': LinkConnectionState.connected,
      'mac': LinkConnectionState.connected,
    },
    Map<String, LinkServerDownloads> downloads = const {},
    _Actions? actions,
    Map<String, LinkClientApi> clients = const {},
    Set<String> library = const {},
  }) {
    final fake = actions ?? _Actions();
    return ProviderScope(
      overrides: [
        linkClientControllerProvider.overrideWith(
          () => _Controller(
            LinkClientState(
              loaded: true,
              servers: servers,
              activeServerId: servers.firstOrNull?.serverId,
              connections: connections,
            ),
            clients,
          ),
        ),
        linkServerDownloadsProvider.overrideWith(
          (ref, serverId) =>
              downloads[serverId] ??
              LinkServerDownloads(
                connection:
                    connections[serverId] ?? LinkConnectionState.disconnected,
                supportsJobs: true,
              ),
        ),
        linkServerDownloadActionsProvider.overrideWith((ref, _) => fake),
        localLibraryProvider.overrideWith(() => _Library(library)),
      ],
      child: MaterialApp(
        theme: theme,
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        home: const Scaffold(
          body: CustomScrollView(
            slivers: [
              SliverToBoxAdapter(child: LinkDownloadsSegment()),
              LinkServerDownloadsSection(),
            ],
          ),
        ),
      ),
    );
  }

  ProviderContainer container(WidgetTester tester) =>
      ProviderScope.containerOf(tester.element(find.byType(Scaffold).first));

  Finder key(String value) => find.byKey(ValueKey(value));

  // Material's progress bar moves forever, so the tests never settle.
  Future<void> settle(WidgetTester tester) async {
    await tester.pump();
    // A sheet eases in over its first frames, so one long pump leaves it low.
    for (var i = 0; i < 12; i++) {
      await tester.pump(const Duration(milliseconds: 100));
    }
  }

  for (final style in ['material', 'mornye']) {
    final theme = style == 'mornye'
        ? MornyeTheme.build(Brightness.light)
        : AppTheme.light();

    group('$style Server downloads', () {
      testWidgets('without a download host offers to pair one', (tester) async {
        await tester.pumpWidget(host(theme: theme, servers: const [_phone]));
        await settle(tester);

        expect(key('server-downloads-no-host'), findsOneWidget);
        expect(find.text('No download server'), findsOneWidget);
        expect(key('server-downloads-pair'), findsOneWidget);
        expect(key('server-downloads-host'), findsNothing);
        expect(
          container(tester).read(linkServerDownloadsAvailableProvider),
          isFalse,
        );
      });

      testWidgets('one host shows its state and its jobs', (tester) async {
        await tester.pumpWidget(
          host(
            theme: theme,
            downloads: const {
              'nas': LinkServerDownloads(
                connection: LinkConnectionState.connected,
                supportsJobs: true,
                jobs: [_running],
              ),
            },
          ),
        );
        await settle(tester);

        expect(find.text('Home NAS'), findsOneWidget);
        expect(find.text('Connected'), findsOneWidget);
        expect(key('server-downloads-dot-connected'), findsOneWidget);
        expect(key('server-downloads-change-host'), findsNothing);
        expect(find.text('Road trip'), findsOneWidget);
        expect(find.textContaining('6 of 12 tracks'), findsOneWidget);
        expect(find.text('Now: Song seven'), findsOneWidget);
        expect(key('server-downloads-paste'), findsOneWidget);
        expect(key('server-downloads-search'), findsOneWidget);
        expect(key('server-downloads-old-host'), findsNothing);
        expect(
          container(tester).read(linkServerDownloadsAvailableProvider),
          isTrue,
        );
      });

      testWidgets('with two hosts the person picks the one that downloads', (
        tester,
      ) async {
        await tester.pumpWidget(
          host(
            theme: theme,
            servers: const [_nas, _mac],
            downloads: const {
              'nas': LinkServerDownloads(
                connection: LinkConnectionState.connected,
                supportsJobs: true,
                jobs: [_running],
              ),
              'mac': LinkServerDownloads(
                connection: LinkConnectionState.connected,
                supportsJobs: true,
                jobs: [_paused],
              ),
            },
          ),
        );
        await settle(tester);
        expect(find.text('Road trip'), findsOneWidget);

        await tester.tap(key('server-downloads-change-host'));
        await settle(tester);
        await tester.tap(key('server-downloads-host-mac'));
        await settle(tester);

        expect(container(tester).read(linkServerDownloadHostProvider), 'mac');
        expect(find.text('Studio Mac'), findsOneWidget);
        expect(find.text('Blue Album'), findsOneWidget);
        expect(find.text('Road trip'), findsNothing);
      });

      testWidgets('offline shows the host as offline without actions', (
        tester,
      ) async {
        await tester.pumpWidget(
          host(
            theme: theme,
            connections: const {'nas': LinkConnectionState.disconnected},
            downloads: const {
              'nas': LinkServerDownloads(supportsJobs: true, jobs: [_running]),
            },
          ),
        );
        await settle(tester);

        expect(find.text('Offline'), findsOneWidget);
        expect(key('server-downloads-dot-disconnected'), findsOneWidget);
        expect(key('server-download-pause-j1'), findsNothing);
        expect(key('server-download-cancel-j1'), findsNothing);
        final paste = tester.widget<ButtonStyleButton>(
          key('server-downloads-paste'),
        );
        expect(paste.onPressed, isNull);
      });

      testWidgets('reconnecting says so', (tester) async {
        await tester.pumpWidget(
          host(
            theme: theme,
            connections: const {'nas': LinkConnectionState.connecting},
          ),
        );
        await settle(tester);

        expect(find.text('Reconnecting'), findsOneWidget);
        expect(key('server-downloads-dot-connecting'), findsOneWidget);
      });

      testWidgets('each job offers only the actions its state allows', (
        tester,
      ) async {
        final actions = _Actions();
        await tester.pumpWidget(
          host(
            theme: theme,
            actions: actions,
            downloads: const {
              'nas': LinkServerDownloads(
                connection: LinkConnectionState.connected,
                supportsJobs: true,
                jobs: [_running, _paused, _failed, _done],
              ),
            },
          ),
        );
        await settle(tester);

        expect(key('server-download-pause-j1'), findsOneWidget);
        expect(key('server-download-cancel-j1'), findsOneWidget);
        expect(key('server-download-resume-j1'), findsNothing);
        expect(key('server-download-retry-j1'), findsNothing);

        expect(key('server-download-resume-j2'), findsOneWidget);
        expect(key('server-download-cancel-j2'), findsOneWidget);
        expect(key('server-download-pause-j2'), findsNothing);

        expect(key('server-download-retry-j3'), findsOneWidget);
        expect(key('server-download-cancel-j3'), findsNothing);
        expect(key('server-download-error-j3'), findsOneWidget);

        for (final name in ['pause', 'resume', 'retry', 'cancel']) {
          expect(key('server-download-$name-j4'), findsNothing);
        }

        await tester.tap(key('server-download-pause-j1'));
        await tester.tap(key('server-download-resume-j2'));
        await tester.tap(key('server-download-retry-j3'));
        await tester.tap(key('server-download-cancel-j2'));
        await tester.pump();
        expect(actions.calls, [
          'pause j1',
          'resume j2',
          'retry j3',
          'cancel j2',
        ]);

        await tester.ensureVisible(key('server-downloads-remove-completed'));
        await tester.tap(key('server-downloads-remove-completed'));
        await tester.pump();
        expect(actions.calls.last, 'hide j3,j4');
      });

      testWidgets('an old host groups its flat list, with no actions', (
        tester,
      ) async {
        final items = [
          _item('a:0', 'Old One', 'completed'),
          _item('a:1', 'Old Two', 'skipped'),
          _item('b:0', 'New One', 'downloading'),
        ];
        final actions = _Actions(tracks: {'a': items.sublist(0, 2)});
        await tester.pumpWidget(
          host(
            theme: theme,
            actions: actions,
            library: {LibraryDatabase.matchKeyFor('Old One', 'Band')},
            downloads: {
              'nas': LinkServerDownloads(
                connection: LinkConnectionState.connected,
                jobs: linkGroupDownloads(items),
              ),
            },
          ),
        );
        await settle(tester);

        expect(key('server-downloads-old-host'), findsOneWidget);
        expect(key('server-download-job-b'), findsOneWidget);
        expect(key('server-download-job-a'), findsOneWidget);
        expect(key('server-download-pause-b'), findsNothing);
        expect(key('server-download-cancel-b'), findsNothing);
        expect(find.textContaining('2 of 2 tracks'), findsOneWidget);

        await tester.tap(find.text('Old One + 1'));
        await settle(tester);

        expect(key('server-download-track-a:0'), findsOneWidget);
        expect(key('server-download-track-a:1'), findsOneWidget);
        expect(find.textContaining('Already there'), findsOneWidget);
        expect(
          find.descendant(
            of: key('server-download-track-a:0'),
            matching: find.byType(InLibraryBadge),
          ),
          findsOneWidget,
        );
        expect(
          find.descendant(
            of: key('server-download-track-a:1'),
            matching: find.byType(InLibraryBadge),
          ),
          findsNothing,
        );
      });

      testWidgets('a pasted link goes to the download host', (tester) async {
        final client = FakeLinkClient(
          server: _nas,
          onPost: (op, body) => {'queued': 4, 'job': 'j9'},
        );
        await tester.pumpWidget(host(theme: theme, clients: {'nas': client}));
        await settle(tester);

        await tester.tap(key('server-downloads-paste'));
        await settle(tester);
        await tester.enterText(
          find.byType(EditableText),
          '  https://example.com/album/1 ',
        );
        await tester.pump();
        await tester.tap(find.text('Download').last);
        await settle(tester);

        expect(client.posts.single.op, LinkOps.downloads);
        expect(client.posts.single.body, {
          'url': 'https://example.com/album/1',
        });
        expect(find.text('Queued 4 tracks on Home NAS'), findsOneWidget);
      });

      testWidgets('the segment switches between this device and the server', (
        tester,
      ) async {
        await tester.pumpWidget(host(theme: theme));
        await settle(tester);
        bool showServer() =>
            container(tester).read(linkDownloadsShowServerProvider);
        expect(showServer(), isFalse);

        await tester.tap(find.text('Server'));
        await settle(tester);
        expect(showServer(), isTrue);

        await tester.tap(find.text('This device'));
        await settle(tester);
        expect(showServer(), isFalse);
      });
    });
  }

  testWidgets('a finished job offers the extra actions it is given', (
    tester,
  ) async {
    final seen = <String>[];
    Widget page(LinkDownloadJob job) => ProviderScope(
      overrides: [
        linkServerDownloadActionsProvider.overrideWith(
          (ref, _) => _Actions(
            tracks: {
              job.id: [_item('${job.id}:0', 'Song', 'completed')],
            },
          ),
        ),
        linkServerDownloadJobExtraActionsProvider.overrideWithValue(
          (context, serverId, job, tracks) => [
            TextButton(
              key: const ValueKey('save-offline'),
              onPressed: () => seen.add('$serverId ${job.id} ${tracks.length}'),
              child: const Text('Save offline'),
            ),
          ],
        ),
        localLibraryProvider.overrideWith(() => _Library(const {})),
      ],
      child: MaterialApp(
        theme: AppTheme.light(),
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        home: LinkServerDownloadJobPage(serverId: 'nas', job: job),
      ),
    );

    await tester.pumpWidget(page(_running));
    await settle(tester);
    expect(key('save-offline'), findsNothing);

    await tester.pumpWidget(page(_done));
    await settle(tester);
    await tester.tap(key('save-offline'));
    expect(seen, ['nas j4 1']);
  });

  testWidgets('openServerDownloadsSection opens Downloads on Server', (
    tester,
  ) async {
    final links = <String>[];
    final owner = Object();
    ShellNavigationService.registerTabSelectionHandler(
      owner: owner,
      handler: (_) {},
      libraryLinkHandler: (id) {
        links.add(id);
        return true;
      },
    );
    addTearDown(
      () => ShellNavigationService.unregisterTabSelectionHandler(owner),
    );
    await tester.pumpWidget(host(theme: AppTheme.light()));
    await settle(tester);
    expect(container(tester).read(linkDownloadsShowServerProvider), isFalse);

    openServerDownloadsSection(tester.element(find.byType(Scaffold).first));
    expect(links, ['downloads']);
    expect(container(tester).read(linkDownloadsShowServerProvider), isTrue);
  });
}
