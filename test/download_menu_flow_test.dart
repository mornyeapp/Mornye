import 'package:flutter/services.dart';
import 'package:flutter_riverpod/misc.dart' show Override;
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mornye/models/settings.dart';
import 'package:mornye/models/track.dart';
import 'package:mornye/providers/album_gap_fill_provider.dart';
import 'package:mornye/providers/download_queue_provider.dart';
import 'package:mornye/providers/extension_provider.dart';
import 'package:mornye/providers/repo_provider.dart';
import 'package:mornye/providers/settings_provider.dart';
import 'package:mornye/services/album_gap_fill.dart';
import 'package:mornye/widgets/album_gap_fill_sheet.dart';
import 'package:mornye/widgets/desktop/context_menu.dart';
import 'package:mornye/widgets/song_share_sheet.dart';
import 'package:mornye/widgets/track_detail_actions.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'support/fixed_settings.dart';
import 'support/menu_flow.dart';
import 'support/shelf_fixture.dart';

class _Queue extends DownloadQueueNotifier {
  final added = <(String, String, String?)>[];

  @override
  DownloadQueueState build() => const DownloadQueueState();

  @override
  String addToQueue(
    Track track,
    String service, {
    String? qualityOverride,
    String? playlistName,
    int? playlistPosition,
    bool keepBoth = false,
  }) {
    added.add((track.name, service, qualityOverride));
    return track.id;
  }

  @override
  void addMultipleToQueue(
    List<Track> tracks,
    String service, {
    String? qualityOverride,
    String? playlistName,
    List<int?>? playlistPositions,
  }) => added.add((
    tracks.map((track) => track.name).join(', '),
    service,
    qualityOverride,
  ));
}

Track _track(String name) => Track(
  id: name,
  name: name,
  artistName: 'Harbor',
  albumName: 'Tidewater',
  duration: 200000,
);

Extension _source(String name) =>
    shelfCopy(
      shelfOffer(name, ['download'], installed: '1.4.0'),
      download: true,
    ).copyWith(
      qualityOptions: const [
        QualityOption(id: 'full', label: 'Full'),
        QualityOption(id: 'small', label: 'Small'),
      ],
    );

void main() {
  late _Queue queue;

  List<Override> overrides({
    bool asks = true,
    List<String> sources = const ['First', 'Second'],
    Map<String, ExtensionHealthStatus> health = const {},
  }) => [
    settingsProvider.overrideWith(
      () => FixedSettingsNotifier(
        AppSettings(
          askQualityBeforeDownload: asks,
          deduplicateDownloads: false,
          localLibraryEnabled: false,
        ),
      ),
    ),
    downloadQueueProvider.overrideWith(() => queue),
    repoProvider.overrideWith(
      () => ShelfRepo(const RepoState(isInitialized: true)),
    ),
    extensionProvider.overrideWith(
      () => ShelfInstalled(
        ExtensionState(
          isInitialized: true,
          extensions: [for (final name in sources) _source(name)],
          healthStatuses: health,
        ),
      ),
    ),
    albumGapFinderProvider.overrideWithValue(
      ({required onProgress, required cancelled}) async =>
          AlbumGapFill(tracks: [_track('Low Tide'), _track('Ebb')], albums: 1),
    ),
  ];

  ContextMenuAction details() => ContextMenuAction(
    icon: Icons.info_outline,
    label: 'Details',
    onSelected: () {},
  );

  setUp(() {
    queue = _Queue();
    SharedPreferences.setMockInitialValues({});
  });

  Finder line(String id) =>
      find.byKey(ValueKey('download-from-$id')).hitTestable();

  for (final form in MenuForm.values) {
    testWidgets('a song asks where from on a page of its menu (${form.name})', (
      tester,
    ) async {
      await openMenuFlow(
        tester,
        form: form,
        overrides: overrides(),
        rows: (context, ref) => [
          ContextMenuAction(
            icon: Icons.download_outlined,
            label: 'Get it',
            hosted: true,
            onSelected: () =>
                downloadSingleTrack(context, ref, _track('Low Tide')),
          ),
          details(),
        ],
        choose: 'Get it',
      );
      expect(find.text('Download From'), findsOneWidget);
      expect(openSurfaces(), 1);

      await tester.tap(backButton());
      await tester.pumpAndSettle();
      expect(find.text('Details').hitTestable(), findsOneWidget);
      expect(queue.added, isEmpty);

      await tester.tap(find.text('Get it').hitTestable());
      await tester.pumpAndSettle();
      await tester.tap(find.text('Second').hitTestable());
      await tester.pumpAndSettle();
      await tester.tap(line('small'));
      await tester.pumpAndSettle();
      expect(openSurfaces(), 0);
      expect(queue.added, [('Low Tide', 'second', 'small')]);
      expect(tester.takeException(), isNull);
    });

    testWidgets('a service that is down is named there too (${form.name})', (
      tester,
    ) async {
      await openMenuFlow(
        tester,
        form: form,
        overrides: overrides(
          health: const {'second': ExtensionHealthStatus(status: 'offline')},
        ),
        rows: (context, ref) => [
          ContextMenuAction(
            icon: Icons.download_outlined,
            label: 'Get it',
            hosted: true,
            onSelected: () =>
                downloadSingleTrack(context, ref, _track('Low Tide')),
          ),
          details(),
        ],
        choose: 'Get it',
      );
      final note = find.text('Second is not answering');
      expect(note, findsNothing);
      await tester.tap(find.text('Second').hitTestable());
      await tester.pumpAndSettle();
      expect(note, findsOneWidget);
      await tester.tap(find.text('First').hitTestable());
      await tester.pumpAndSettle();
      expect(note, findsNothing);
    });

    testWidgets('missing songs are found, then asked about, in one sheet '
        '(${form.name})', (tester) async {
      await openMenuFlow(
        tester,
        form: form,
        overrides: overrides(),
        rows: (context, ref) => [
          ContextMenuAction(
            icon: Icons.library_add_outlined,
            label: 'Fill gaps',
            hosted: true,
            onSelected: () => showAlbumGapFill(context, ref),
          ),
          details(),
        ],
        choose: 'Fill gaps',
      );
      final get = find.text('Download 2 songs').hitTestable();
      await tester.tap(get);
      await tester.pumpAndSettle();
      expect(find.text('Download From'), findsOneWidget);
      expect(openSurfaces(), 1);

      // Back is what was found, and Back again is the menu.
      await tester.tap(backButton());
      await tester.pumpAndSettle();
      expect(get, findsOneWidget);
      await tester.tap(backButton());
      await tester.pumpAndSettle();
      expect(find.text('Details').hitTestable(), findsOneWidget);
      expect(openSurfaces(), 1);

      await tester.tap(find.text('Fill gaps').hitTestable());
      await tester.pumpAndSettle();
      await tester.tap(get);
      await tester.pumpAndSettle();
      await tester.tap(line('full'));
      await tester.pumpAndSettle();
      expect(openSurfaces(), 0);
      expect(queue.added, [('Low Tide, Ebb', 'first', 'full')]);
      expect(tester.takeException(), isNull);
    });
  }

  testWidgets('one extension names itself over its qualities', (tester) async {
    await openMenuFlow(
      tester,
      overrides: overrides(sources: ['First']),
      rows: (context, ref) => [
        ContextMenuAction(
          icon: Icons.download_outlined,
          label: 'Get it',
          hosted: true,
          onSelected: () =>
              downloadSingleTrack(context, ref, _track('Low Tide')),
        ),
      ],
      choose: 'Get it',
    );
    expect(find.text('Download from First'), findsOneWidget);
  });

  testWidgets('without a question the menu closes and the song is queued', (
    tester,
  ) async {
    await openMenuFlow(
      tester,
      overrides: overrides(asks: false),
      rows: (context, ref) => [
        ContextMenuAction(
          icon: Icons.download_outlined,
          label: 'Get it',
          hosted: true,
          onSelected: () =>
              downloadSingleTrack(context, ref, _track('Low Tide')),
        ),
      ],
      choose: 'Get it',
    );
    expect(openSurfaces(), 0);
    expect(queue.added, [('Low Tide', 'first', null)]);
  });

  for (final form in MenuForm.values) {
    testWidgets('Back from the links leads to the ways to share '
        '(${form.name})', (tester) async {
      const backend = MethodChannel('com.zarz.mornye/backend');
      final messenger = tester.binding.defaultBinaryMessenger
        ..setMockMethodCallHandler(backend, (_) async => '[]');
      addTearDown(() => messenger.setMockMethodCallHandler(backend, null));
      await openMenuFlow(
        tester,
        form: form,
        overrides: [
          settingsProvider.overrideWith(FixedSettingsNotifier.new),
          extensionProvider.overrideWith(
            () => ShelfInstalled(
              ExtensionState(
                isInitialized: true,
                extensions: [
                  shelfCopy(
                    shelfOffer('First', ['metadata'], installed: '1.4.0'),
                    metadata: true,
                  ),
                ],
              ),
            ),
          ),
        ],
        rows: (context, ref) => [
          ContextMenuAction(
            icon: Icons.ios_share,
            label: 'Share',
            hosted: true,
            onSelected: () =>
                showSongShare(context, title: 'Low Tide', artist: 'Harbor'),
          ),
          details(),
        ],
        choose: 'Share',
      );
      await tester.tap(find.text('Share link').hitTestable());
      await tester.pumpAndSettle();
      expect(find.text('Share name').hitTestable(), findsNothing);
      expect(openSurfaces(), 1);
      await tester.tap(backButton());
      await tester.pumpAndSettle();
      expect(find.text('Share name').hitTestable(), findsOneWidget);
      await tester.tap(backButton());
      await tester.pumpAndSettle();
      expect(find.text('Details').hitTestable(), findsOneWidget);
      expect(openSurfaces(), 1);
      expect(tester.takeException(), isNull);
    });
  }
}
