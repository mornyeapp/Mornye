import 'dart:async';

import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:mornye/l10n/l10n.dart';
import 'package:mornye/models/unified_library_item.dart';
import 'package:mornye/models/settings.dart';
import 'package:mornye/providers/settings_provider.dart';
import 'package:mornye/providers/extension_provider.dart';
import 'package:mornye/screens/track_metadata_edit_sheet.dart';
import 'package:mornye/screens/track_metadata_screen.dart';
import 'package:mornye/services/batch_metadata_re_enrich.dart';
import 'package:mornye/services/library_database.dart';
import 'package:mornye/services/link/client/link_client_controller.dart';
import 'package:mornye/services/link/desktop/link_library_jobs_host.dart';
import 'package:mornye/services/link/features/link_library_jobs_client.dart';
import 'package:mornye/services/link/features/link_library_reconcile.dart';
import 'package:mornye/services/link/features/link_phone_client.dart';
import 'package:mornye/services/link/features/link_track_refs.dart';
import 'package:mornye/services/link/link_client_api.dart';
import 'package:mornye/services/link/link_host_router.dart';
import 'package:mornye/services/link/link_library_jobs.dart';
import 'package:mornye/services/link/link_protocol.dart';
import 'package:mornye/theme/app_theme.dart';
import 'package:mornye/theme/mornye_theme.dart';
import 'package:mornye/widgets/animation_utils.dart' show ShimmerLoading;
import 'package:mornye/widgets/app_loading_indicator.dart';
import 'package:mornye/widgets/app_progress_indicator.dart';
import 'package:mornye/widgets/link/link_library_actions.dart';
import 'package:mornye/widgets/batch_convert_sheet.dart';
import 'package:mornye/widgets/batch_progress_dialog.dart';
import 'package:mornye/widgets/lyrics_finder/find_lyrics_batch.dart';
import 'package:mornye/widgets/settings_group.dart';
import 'package:mornye/utils/audio_conversion_utils.dart';

import 'support/fake_backend.dart';
import 'support/link_fakes.dart';
import 'support/fixed_settings.dart';
import 'support/pump_frames.dart';
import 'support/re_enrich_settings.dart';
import 'support/song_menu.dart';
import 'support/tooltip_finder.dart';

class _Extensions extends ExtensionNotifier {
  @override
  ExtensionState build() => const ExtensionState(isInitialized: true);
}

class _Computers extends LinkClientController {
  _Computers(this.owner, this.playing);
  final LinkClientApi owner;
  final LinkClientApi playing;

  @override
  LinkClientState build() => LinkClientState(
    loaded: true,
    servers: [playing.server, owner.server],
    activeServerId: playing.server.serverId,
  );

  @override
  LinkClientApi? clientFor(String serverId) =>
      serverId == owner.server.serverId ? owner : playing;
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  FlutterSecureStorage.setMockInitialValues({});
  final item = UnifiedLibraryItem.fromLocalLibrary(
    LocalLibraryItem(
      id: 'phone_index',
      trackName: 'Song',
      artistName: 'Artist',
      albumName: 'Album',
      filePath: linkDesktopSongSource(
        linkTestServer,
        'l:desktop_song',
        format: 'flac',
      ),
      format: 'flac',
      scannedAt: DateTime(2026),
    ),
  );

  for (final (mornye, anotherPlays) in const [
    (false, false),
    (false, true),
    (true, false),
    (true, true),
  ]) {
    testWidgets(
      'remote conversion sends chosen settings to the owner only after confirmation ($mornye, another plays: $anotherPlays)',
      (tester) async {
        final client = FakeLinkClient(
          onGet: (_, _) => {
            'actions': ['convert'],
            'jobs': <Object?>[],
          },
          onPost: (_, body) => LinkLibraryJob(
            id: body['id'] as String,
            action: LinkLibraryAction.convert,
            status: LinkLibraryJobStatus.completed,
            total: 1,
            finished: 1,
            succeeded: 1,
          ).toJson(),
        );
        final other = FakeLinkClient(
          server: const LinkServerRecord(
            serverId: 'server-2',
            connectionId: 'conn-2',
            name: 'Office PC',
            address: 'https://192.0.2.11:8443',
            fingerprint: '12:34',
          ),
        );
        final container = ProviderContainer(
          overrides: [
            if (anotherPlays)
              linkClientControllerProvider.overrideWith(
                () => _Computers(client, other),
              ),
            linkPhoneClientProvider.overrideWithValue(
              anotherPlays ? other : client,
            ),
            linkLibraryReconcileProvider.overrideWithValue((_, _) async {}),
          ],
        );
        addTearDown(() async {
          container.dispose();
          await client.close();
          await other.close();
        });
        expect(hasLinkLibrarySongs(container, [item]), isTrue);
        var accepted = 0;
        await tester.pumpWidget(
          UncontrolledProviderScope(
            container: container,
            child: MaterialApp(
              theme: mornye
                  ? MornyeTheme.build(Brightness.light)
                  : AppTheme.light(),
              localizationsDelegates: AppLocalizations.localizationsDelegates,
              supportedLocales: AppLocalizations.supportedLocales,
              home: Scaffold(
                body: Builder(
                  builder: (context) => TextButton(
                    onPressed: () => unawaited(
                      runLinkLibraryAction(
                        context,
                        container,
                        [item],
                        LinkLibraryAction.convert,
                        onAccepted: () {
                          accepted++;
                        },
                      ),
                    ),
                    child: const Text('Remote convert'),
                  ),
                ),
              ),
            ),
          ),
        );
        await tester.tap(find.text('Remote convert'));
        await tester.pumpAndSettle();
        tester
            .widget<BatchConvertSheet>(find.byType(BatchConvertSheet))
            .onConvert(
              'FLAC',
              '320k',
              const LosslessConversionQuality(
                maxBitDepth: 16,
                maxSampleRate: 44100,
              ),
              const LosslessConversionProcessing(
                dither: 'triangular',
                resampler: 'soxr',
                resamplerQuality: 'very_high',
              ),
              true,
            );
        await tester.pumpAndSettle();
        expect(
          find.text('Convert Format on Studio PC').hitTestable(),
          findsOneWidget,
        );
        expect(client.posts, isEmpty);
        expect(accepted, 0);
        await tester.tap(find.text('Convert Format'));
        await tester.pumpAndSettle();
        expect(client.posts.single.body['options'], {
          'format': 'FLAC',
          'bitrate': '320k',
          'keepOriginal': true,
          'maxBitDepth': 16,
          'maxSampleRate': 44100,
          'dither': 'triangular',
          'resampler': 'soxr',
          'resamplerQuality': 'very_high',
          'ditherHighPass': false,
        });
        expect(accepted, 1);
        expect(other.posts, isEmpty);
        expect(
          container.read(linkPhoneClientProvider),
          same(anotherPlays ? other : client),
        );
        // Ends like a conversion on this phone: progress, then the result.
        expect(find.byType(BatchProgressDialog), findsNothing);
        expect(find.text('Converted 1 of 1 song to FLAC'), findsOneWidget);
        await tester.pumpWidget(const SizedBox.shrink());
      },
    );
  }

  for (final mornye in [false, true]) {
    testWidgets('desktop song menu offers remote file actions ($mornye)', (
      tester,
    ) async {
      final client = FakeLinkClient();
      addTearDown(client.close);
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            linkPhoneClientProvider.overrideWithValue(client),
            settingsProvider.overrideWith(
              () => FixedSettingsNotifier(const AppSettings()),
            ),
            extensionProvider.overrideWith(_Extensions.new),
          ],
          child: MaterialApp(
            theme: mornye
                ? MornyeTheme.build(Brightness.light)
                : AppTheme.light(),
            localizationsDelegates: AppLocalizations.localizationsDelegates,
            supportedLocales: AppLocalizations.supportedLocales,
            home: TrackMetadataScreen(localItem: item.localItem),
          ),
        ),
      );
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 500));
      await openSongTools(tester, settle: pumpFrames);
      for (final label in [
        'Edit Metadata',
        'Re-enrich',
        'Convert Format',
        'Rescan ReplayGain',
        'Remove ReplayGain',
        'Save Cover Art',
        'Save Lyrics (.lrc)',
        if (mornye) 'Delete',
      ]) {
        // The same words as the actions on this phone's songs.
        expect(find.text(label), findsOneWidget, reason: label);
      }
      // A download would land on this phone, not beside the computer's file.
      expect(find.text('Re-download'), findsNothing);
      expect(find.textContaining('on Studio PC'), findsNothing);
      expect(client.posts, isEmpty);
      await tester.pumpWidget(const SizedBox.shrink());
    });
    testWidgets(
      'remote deletion names target and only runs after confirmation ($mornye)',
      (tester) async {
        late FakeLinkClient client;
        final executed = <String>[];
        final host = LinkLibraryJobsHost(
          isPaired: (_) async => true,
          execute: (work, id) async {
            executed.add(id);
            return {};
          },
          notify: (_, job) =>
              client.push({'type': 'library.job', 'job': job.toJson()}),
          onChanged: () async {},
        );
        client = FakeLinkClient(
          onGet: (op, _) => host.handle(
            LinkRequest(
              requestId: 'get',
              op: op,
              deviceId: 'phone',
              args: const {'_method': 'GET'},
            ),
          ),
          onPost: (op, body) => host.handle(
            LinkRequest(
              requestId: 'post',
              op: op,
              deviceId: 'phone',
              args: body,
            ),
          ),
        );
        final container = ProviderContainer(
          overrides: [
            linkPhoneClientProvider.overrideWithValue(client),
            linkLibraryReconcileProvider.overrideWithValue((_, _) async {}),
          ],
        );
        // The app keeps the selected computer's jobs alive after the dialog.
        container.listen(linkLibraryJobsProvider, (_, _) {});
        addTearDown(() async {
          host.close();
          container.dispose();
          await client.close();
        });
        await tester.pumpWidget(
          UncontrolledProviderScope(
            container: container,
            child: MaterialApp(
              theme: mornye
                  ? MornyeTheme.build(Brightness.light)
                  : AppTheme.light(),
              localizationsDelegates: AppLocalizations.localizationsDelegates,
              supportedLocales: AppLocalizations.supportedLocales,
              home: Scaffold(
                body: Builder(
                  builder: (context) => TextButton(
                    onPressed: () => unawaited(
                      runLinkLibraryAction(context, container, [
                        item,
                      ], LinkLibraryAction.delete),
                    ),
                    child: const Text('Remote delete'),
                  ),
                ),
              ),
            ),
          ),
        );
        await tester.tap(find.text('Remote delete'));
        await tester.pumpAndSettle();
        expect(find.text('Delete on Studio PC'), findsOneWidget);
        expect(find.textContaining("computer's storage"), findsOneWidget);
        expect(client.posts, isEmpty);
        await tester.tap(find.text('Cancel'));
        await tester.pumpAndSettle();
        expect(executed, isEmpty);
        await tester.tap(find.text('Remote delete'));
        await tester.pumpAndSettle();
        await tester.tap(find.text('Delete'));
        await tester.pumpAndSettle();
        expect(executed, ['l:desktop_song']);
        expect(client.posts.single.op, LinkOps.libraryJobs);
        expect(client.posts.single.body['songIds'], ['l:desktop_song']);
        expect(find.text('Deleted 1 song'), findsOneWidget);
        expect(
          container.read(linkLibraryJobsProvider).jobs.single.active,
          isFalse,
        );
        await tester.pumpWidget(const SizedBox.shrink());
      },
    );
  }

  testWidgets('a remote re-enrich goes on in one sheet', (tester) async {
    final client = FakeLinkClient(
      onGet: (_, _) => {
        'actions': ['reEnrich', 'reEnrichPreview'],
        'jobs': <Object?>[],
      },
      onPost: (_, body) => LinkLibraryJob(
        id: body['id'] as String,
        action: LinkLibraryAction.values.byName(body['action'] as String),
        status: LinkLibraryJobStatus.completed,
        total: 1,
        finished: 1,
        succeeded: 1,
        results: [
          {
            'songId': 'l:desktop_song',
            'title': 'Song',
            'changes': [
              {'field': 'genre', 'oldValue': '', 'newValue': 'Ambient'},
            ],
          },
        ],
      ).toJson(),
    );
    final container = ProviderContainer(
      overrides: [
        linkPhoneClientProvider.overrideWithValue(client),
        linkLibraryReconcileProvider.overrideWithValue((_, _) async {}),
      ],
    );
    addTearDown(() async {
      container.dispose();
      await client.close();
    });
    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: MaterialApp(
          theme: AppTheme.light(),
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          home: Scaffold(
            body: Builder(
              builder: (context) => TextButton(
                onPressed: () => unawaited(
                  runLinkLibraryAction(context, container, [
                    item,
                  ], LinkLibraryAction.reEnrich),
                ),
                child: const Text('Remote re-enrich'),
              ),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('Remote re-enrich'));
    await tester.pumpAndSettle();
    final sheet = tester.element(find.byType(BottomSheet));
    final review = find.text('Review changes').hitTestable();
    await tester.tap(review);
    await tester.pumpAndSettle();
    expect(find.textContaining('Ambient').hitTestable(), findsOneWidget);
    // Back leads to the fields, and the same sheet goes on from there.
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    await tester.tap(review);
    await tester.pumpAndSettle();
    expect(tester.element(find.byType(BottomSheet)), same(sheet));
    await tester.tap(find.text('Apply changes').hitTestable());
    await tester.pumpAndSettle();
    expect(find.byType(BottomSheet), findsNothing);
    expect(
      [for (final post in client.posts) post.body['action']],
      ['reEnrichPreview', 'reEnrichPreview', 'reEnrich'],
    );
    await tester.pumpWidget(const SizedBox.shrink());
  });

  for (final agrees in [true, false]) {
    testWidgets(
      agrees
          ? 'lyrics for remote songs are saved once they were looked at'
          : 'lyrics for remote songs that are not agreed to stay here',
      (tester) async {
        answerBackend(
          tester,
          (method, arguments) async => switch (method) {
            'getEnabledLyricsProviders' => ['lrclib'],
            'getLyricsFromProvider' => {
              'lyrics': '[00:01.00]Words of ${arguments['track_name']}',
              'sync_type': 'LINE_SYNCED',
            },
            'getLyricsLRCWithSource' =>
              arguments['track_name'] == 'Unknown'
                  ? {'lyrics': ''}
                  : {
                      'lyrics': '[00:01.00]Words of ${arguments['track_name']}',
                      'source': 'Example Lyrics',
                    },
            _ => null,
          },
        );
        // The third has lyrics on the computer already.
        final titles = ['Song', 'Unknown', 'Has lyrics', 'Other'];
        final items = [
          for (final title in titles)
            UnifiedLibraryItem.fromLocalLibrary(
              LocalLibraryItem(
                id: title,
                trackName: title,
                artistName: 'Artist',
                albumName: 'Album',
                filePath: linkDesktopSongSource(
                  linkTestServer,
                  'l:$title',
                  format: 'flac',
                ),
                format: 'flac',
                scannedAt: DateTime(2026),
              ),
            ),
        ];
        final client = FakeLinkClient(
          onGet: (_, _) => {
            'actions': ['reEnrich', 'reEnrichPreview', 'editMetadata'],
            'jobs': <Object?>[],
          },
          onPost: (_, body) {
            final songs = body['songIds'] as List;
            return LinkLibraryJob(
              id: body['id'] as String,
              action: LinkLibraryAction.values.byName(body['action'] as String),
              status: LinkLibraryJobStatus.completed,
              total: songs.length,
              finished: songs.length,
              succeeded: songs.length,
              results: [
                for (final id in songs)
                  {
                    'songId': id,
                    'changes': [
                      {
                        'field': 'lyrics',
                        'oldValue': id == 'l:Has lyrics'
                            ? reEnrichHasLyricsValue
                            : '',
                        'newValue': 'Online lyrics',
                      },
                    ],
                  },
              ],
            ).toJson();
          },
        );
        final container = ProviderContainer(
          overrides: [
            linkPhoneClientProvider.overrideWithValue(client),
            linkLibraryReconcileProvider.overrideWithValue((_, _) async {}),
            settingsProvider.overrideWith(ReEnrichTestSettings.new),
            extensionProvider.overrideWith(_Extensions.new),
          ],
        );
        addTearDown(() async {
          container.dispose();
          await client.close();
        });
        var accepted = 0;
        await tester.pumpWidget(
          UncontrolledProviderScope(
            container: container,
            child: MaterialApp(
              theme: AppTheme.light(),
              localizationsDelegates: AppLocalizations.localizationsDelegates,
              supportedLocales: AppLocalizations.supportedLocales,
              home: Scaffold(
                body: Builder(
                  builder: (context) => TextButton(
                    onPressed: () => unawaited(
                      runLinkLibraryAction(
                        context,
                        container,
                        items,
                        LinkLibraryAction.reEnrich,
                        task: ReEnrichTask.findLyrics,
                        onAccepted: () => accepted++,
                      ),
                    ),
                    child: const Text('Remote lyrics'),
                  ),
                ),
              ),
            ),
          ),
        );
        await tester.tap(find.text('Remote lyrics'));
        await tester.pumpAndSettle();
        expect(find.byType(LyricsReview), findsOneWidget);
        expect(find.textContaining('Words of'), findsNWidgets(2));
        expect(
          [for (final post in client.posts) post.body['action']],
          ['reEnrichPreview'],
        );
        await tester.tap(find.text(agrees ? 'Save lyrics (2)' : 'Cancel'));
        await tester.pumpAndSettle();
        expect(find.byType(BottomSheet), findsNothing);
        expect(accepted, agrees ? 1 : 0);
        expect(
          [
            for (final post in client.posts.skip(1))
              [post.body['action'], post.body['songIds'], post.body['options']],
          ],
          agrees
              ? [
                  for (final title in ['Song', 'Other'])
                    [
                      'editMetadata',
                      ['l:$title'],
                      {
                        'metadata': {'lyrics': '[00:01.00]Words of $title'},
                      },
                    ],
                ]
              : isEmpty,
        );
        expect(
          find.text(
            'Lyrics added to 2 songs.\nNo lyrics found for 1 song.\n'
            '1 song already has lyrics and is skipped.',
          ),
          agrees ? findsOneWidget : findsNothing,
        );
        await tester.pumpWidget(const SizedBox.shrink());
      },
    );
  }

  testWidgets('remote tags open for editing in the sheet that read them', (
    tester,
  ) async {
    final client = FakeLinkClient(
      onGet: (_, _) => {
        'actions': ['readMetadata', 'editMetadata'],
        'jobs': <Object?>[],
      },
      onPost: (_, body) => LinkLibraryJob(
        id: body['id'] as String,
        action: LinkLibraryAction.values.byName(body['action'] as String),
        status: LinkLibraryJobStatus.completed,
        total: 1,
        finished: 1,
        succeeded: 1,
        results: const [
          {
            'songId': 'l:desktop_song',
            'metadata': {'title': 'Tide Tables'},
          },
        ],
      ).toJson(),
    );
    final read = client.holdPost = Completer<void>();
    final container = ProviderContainer(
      overrides: [
        linkPhoneClientProvider.overrideWithValue(client),
        linkLibraryReconcileProvider.overrideWithValue((_, _) async {}),
      ],
    );
    addTearDown(() async {
      container.dispose();
      await client.close();
    });
    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: MaterialApp(
          theme: AppTheme.light(),
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          home: Scaffold(
            body: Builder(
              builder: (context) => TextButton(
                onPressed: () => unawaited(
                  runLinkLibraryAction(context, container, [
                    item,
                  ], LinkLibraryAction.editMetadata),
                ),
                child: const Text('Remote edit'),
              ),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('Remote edit'));
    await pumpFrames(tester);
    final sheet = tester.element(find.byType(BottomSheet));
    expect(find.byType(EditMetadataSheet), findsNothing);
    read.complete();
    await pumpFrames(tester);
    expect(find.byType(EditMetadataSheet), findsOneWidget);
    expect(find.text('Tide Tables').hitTestable(), findsOneWidget);
    expect(tester.element(find.byType(BottomSheet)), same(sheet));
    await tester.binding.handlePopRoute();
    await pumpFrames(tester);
    expect(find.byType(BottomSheet), findsNothing);
    expect(client.posts, hasLength(1));
    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('a host that changes no files says so and is asked nothing', (
    tester,
  ) async {
    final client = FakeLinkClient(
      server: linkTestServer.copyWith(
        platform: 'android',
        features: const <String>[],
      ),
    );
    final container = ProviderContainer(
      overrides: [linkPhoneClientProvider.overrideWithValue(client)],
    );
    addTearDown(() async {
      container.dispose();
      await client.close();
    });
    // Its songs still count as the linked device's, so this phone's own
    // file actions never run on them.
    expect(hasLinkLibrarySongs(container, [item]), isTrue);

    var selectionEnded = 0;
    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: MaterialApp(
          theme: AppTheme.light(),
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          home: Scaffold(
            body: Builder(
              builder: (context) => TextButton(
                onPressed: () => unawaited(
                  runLinkLibraryAction(
                    context,
                    container,
                    [item],
                    LinkLibraryAction.delete,
                    onAccepted: () => selectionEnded++,
                  ),
                ),
                child: const Text('Remote delete'),
              ),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('Remote delete'));
    await tester.pump();

    expect(
      find.text('Songs on Studio PC cannot be changed from this phone.'),
      findsOneWidget,
    );
    // The selection sheet would cover the message.
    expect(selectionEnded, 1);
    expect(client.posts, isEmpty);
    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('songs no format can take say so instead of a failure', (
    tester,
  ) async {
    final client = FakeLinkClient();
    final container = ProviderContainer(
      overrides: [linkPhoneClientProvider.overrideWithValue(client)],
    );
    addTearDown(() async {
      container.dispose();
      await client.close();
    });
    final odd = UnifiedLibraryItem.fromLocalLibrary(
      LocalLibraryItem(
        id: 'phone_odd',
        trackName: 'Odd',
        artistName: 'Artist',
        albumName: 'Album',
        filePath: linkDesktopSongSource(
          linkTestServer,
          'l:odd_song',
          format: 'xyz',
        ),
        format: 'xyz',
        scannedAt: DateTime(2026),
      ),
    );
    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: MaterialApp(
          theme: AppTheme.light(),
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          home: Scaffold(
            body: Builder(
              builder: (context) => TextButton(
                onPressed: () => unawaited(
                  runLinkLibraryAction(context, container, [
                    odd,
                  ], LinkLibraryAction.convert),
                ),
                child: const Text('Remote convert'),
              ),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('Remote convert'));
    await tester.pump();

    final l10n = lookupAppLocalizations(const Locale('en'));
    expect(find.text(l10n.selectionConvertNoConvertible), findsOneWidget);
    expect(find.text(l10n.trackConvertFailed), findsNothing);
    expect(find.byType(BatchConvertSheet), findsNothing);
    expect(client.posts, isEmpty);
    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('mixed-device batch never sends an operation', (tester) async {
    final client = FakeLinkClient();
    final container = ProviderContainer(
      overrides: [linkPhoneClientProvider.overrideWithValue(client)],
    );
    addTearDown(() async {
      container.dispose();
      await client.close();
    });
    final local = UnifiedLibraryItem.fromLocalLibrary(
      LocalLibraryItem(
        id: 'local',
        trackName: 'Local',
        artistName: 'Artist',
        albumName: 'Album',
        filePath: '/music/local.flac',
        scannedAt: DateTime(2026),
      ),
    );
    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: MaterialApp(
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          home: Scaffold(
            body: Builder(
              builder: (context) => TextButton(
                onPressed: () => unawaited(
                  runLinkLibraryAction(context, container, [
                    item,
                    local,
                  ], LinkLibraryAction.replayGain),
                ),
                child: const Text('Mixed batch'),
              ),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('Mixed batch'));
    await tester.pumpAndSettle();
    expect(find.textContaining('one linked computer'), findsOneWidget);
    expect(client.posts, isEmpty);
    await tester.pumpWidget(const SizedBox.shrink());
  });

  Future<FakeLinkClient> pumpJobs(
    WidgetTester tester,
    List<LinkLibraryJob> jobs, {
    bool mornye = false,
    bool hold = false,
    bool refuseStop = false,
  }) async {
    final client = FakeLinkClient(
      onGet: (_, _) => hold
          ? Completer<Object?>().future
          : {
              'actions': ['convert'],
              'jobs': [for (final job in jobs) job.toJson()],
            },
      // A stop the computer takes after the current song.
      onPost: (_, _) =>
          refuseStop ? throw StateError('offline') : jobs.last.toJson(),
    );
    addTearDown(client.close);
    await tester.pumpWidget(
      ProviderScope(
        overrides: [linkPhoneClientProvider.overrideWithValue(client)],
        child: MaterialApp(
          theme: mornye
              ? MornyeTheme.build(Brightness.light)
              : AppTheme.light(),
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          home: const Scaffold(body: LinkLibraryJobsView()),
        ),
      ),
    );
    // A running job's progress bar never settles; pump past the fade from
    // the loading rows.
    await tester.pump();
    for (var i = 0; i < 30; i++) {
      await tester.pump(const Duration(milliseconds: 16));
    }
    return client;
  }

  Future<void> frames(WidgetTester tester, int count) async {
    for (var i = 0; i < count; i++) {
      await tester.pump(const Duration(milliseconds: 16));
    }
  }

  const running = LinkLibraryJob(
    id: 'gain',
    action: LinkLibraryAction.replayGain,
    status: LinkLibraryJobStatus.running,
    total: 3,
    finished: 1,
    currentTitle: 'Next Song',
  );
  final stopButton = findByTooltip('Stop after the current song');

  for (final mornye in [false, true]) {
    final style = mornye ? 'Mornye' : 'Material';

    testWidgets('$style: file changes hold their rows while they load', (
      tester,
    ) async {
      await pumpJobs(tester, const [], mornye: mornye, hold: true);
      expect(find.byType(ShimmerLoading), mornye ? findsNothing : findsWidgets);
      expect(
        find.byType(AppLoadingIndicator),
        mornye ? findsOneWidget : findsNothing,
      );
      await tester.pumpWidget(const SizedBox.shrink());
    });

    testWidgets('$style: a stop that does not arrive says so', (tester) async {
      final client = await pumpJobs(
        tester,
        const [running],
        mornye: mornye,
        refuseStop: true,
      );
      await tester.tap(stopButton);
      await frames(tester, 30);
      expect(
        find.text('Could not reach ${client.server.name}'),
        findsOneWidget,
      );
      expect(
        find.descendant(
          of: find.byType(SettingsItem),
          matching: find.byType(AppLoadingIndicator),
        ),
        findsNothing,
      );
      await tester.pumpWidget(const SizedBox.shrink());
    });

    testWidgets('$style: a stopped job shows the stop was taken', (
      tester,
    ) async {
      await pumpJobs(tester, const [running], mornye: mornye);
      Finder spinner() => find.descendant(
        of: find.byType(SettingsItem),
        matching: find.byType(AppLoadingIndicator),
      );
      expect(spinner(), findsNothing);
      await tester.tap(stopButton);
      await tester.pump();
      // The computer finishes the current song first; Material says it
      // heard the stop, Mornye keeps its button.
      expect(spinner(), mornye ? findsNothing : findsOneWidget);
      await frames(tester, 30);
      expect(spinner(), mornye ? findsNothing : findsOneWidget);
      await tester.pumpWidget(const SizedBox.shrink());
    });
  }

  testWidgets('Material: a job that ends eases to its result', (tester) async {
    final client = await pumpJobs(tester, const [running]);
    client.push({
      'type': 'library.job',
      'job': const LinkLibraryJob(
        id: 'gain',
        action: LinkLibraryAction.replayGain,
        status: LinkLibraryJobStatus.completed,
        total: 3,
        finished: 3,
        succeeded: 2,
        results: [
          {'songId': 'c', 'title': 'Broken', 'error': 'conversion_failed'},
        ],
      ).toJson(),
    });
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 16));
    // A frame in, the stop button and the bar fade under their results.
    expect(stopButton, findsOneWidget);
    expect(find.text('Finished'), findsOneWidget);
    expect(find.byType(AppProgressIndicator), findsOneWidget);
    expect(find.text('Broken: Conversion failed'), findsOneWidget);
    await frames(tester, 40);
    expect(stopButton, findsNothing);
    expect(find.byType(AppProgressIndicator), findsNothing);
    expect(find.text('Finished'), findsOneWidget);
    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('Material: the note sits inside the box edge', (tester) async {
    await pumpJobs(tester, const [running]);
    final note = tester.getTopLeft(find.textContaining('Changes apply'));
    // A row spans its box.
    final box = tester.getTopLeft(find.byType(SettingsItem).first);
    expect(note.dx - box.dx, 8);
    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('file changes list jobs in one group with their failures', (
    tester,
  ) async {
    await pumpJobs(tester, const [
      LinkLibraryJob(
        id: 'read',
        action: LinkLibraryAction.readMetadata,
        status: LinkLibraryJobStatus.completed,
        total: 1,
        finished: 1,
        succeeded: 1,
      ),
      LinkLibraryJob(
        id: 'convert',
        action: LinkLibraryAction.convert,
        status: LinkLibraryJobStatus.completed,
        total: 2,
        finished: 2,
        succeeded: 1,
        results: [
          {'songId': 'a', 'title': 'Good'},
          {'songId': 'b', 'title': 'Broken', 'error': 'conversion_failed'},
        ],
      ),
      LinkLibraryJob(
        id: 'gain',
        action: LinkLibraryAction.replayGain,
        status: LinkLibraryJobStatus.running,
        total: 3,
        finished: 1,
        currentTitle: 'Next Song',
      ),
    ]);
    expect(find.byType(SettingsGroup), findsOneWidget);
    expect(find.text('Convert Format'), findsOneWidget);
    expect(find.text('2 of 2 songs · 1 failed'), findsOneWidget);
    expect(find.text('Broken: Conversion failed'), findsOneWidget);
    expect(find.text('Next Song · 1 of 3 songs'), findsOneWidget);
    expect(findByTooltip('Stop after the current song'), findsOneWidget);
    // Reading tags is a step of an edit, not a change of its own.
    expect(find.text('Show details'), findsNothing);
    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('file changes without any job show the empty state', (
    tester,
  ) async {
    await pumpJobs(tester, const []);
    expect(find.text('No file changes yet'), findsOneWidget);
    expect(find.byType(SettingsGroup), findsNothing);
    await tester.pumpWidget(const SizedBox.shrink());
  });
}
