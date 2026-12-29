import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mornye/l10n/l10n.dart';
import 'package:mornye/models/download_history.dart';
import 'package:mornye/models/unified_library_item.dart';
import 'package:mornye/providers/network_upload_provider.dart';
import 'package:mornye/providers/settings_provider.dart';
import 'package:mornye/services/library_database.dart';
import 'package:mornye/widgets/desktop/context_menu.dart';
import 'package:mornye/widgets/desktop/library_track_menu.dart';

import 'support/fixed_settings.dart';

UnifiedLibraryItem _local(
  String name,
  String path, {
  String? format,
  String? cover,
}) => UnifiedLibraryItem.fromLocalLibrary(
  LocalLibraryItem(
    id: 'local-$name',
    trackName: name,
    artistName: 'Artist',
    albumName: 'Album',
    filePath: path,
    coverPath: cover,
    scannedAt: DateTime(2026),
    format: format,
  ),
);

void main() {
  test('a menu stops at the third different cover of a large selection', () {
    var read = 0;
    Iterable<UnifiedLibraryItem> items() sync* {
      for (final cover in [null, 'a', 'a', '  ', 'b', 'c', 'd']) {
        read++;
        yield _local('Title', '/library/song.flac', cover: cover);
      }
    }

    expect(menuCoversOf(items()), ['a', 'b', 'c']);
    expect(read, 6);
  });

  test('track information uses translated fields and the saved file name', () {
    final item = UnifiedLibraryItem.fromDownloadHistory(
      DownloadHistoryItem(
        id: 'song',
        trackName: ' Title ',
        artistName: 'Artist',
        albumName: '  ',
        duration: 3723,
        filePath: 'content://example/document/audio%3A123',
        safFileName: 'Song.flac',
        service: 'example',
        downloadedAt: DateTime(2026),
      ),
    );
    expect(
      libraryTrackInfoText(lookupAppLocalizations(const Locale('id')), item),
      'Judul: Title\nArtis: Artist\nDurasi: 1:02:03\nBerkas: Song.flac',
    );
  });

  test('track information omits paths, private URLs and opaque IDs', () {
    final l10n = lookupAppLocalizations(const Locale('en'));
    const fields = 'Title: Song\nArtist: Artist\nAlbum: Album';
    for (final entry in <String, String?>{
      r'EXISTS:C:\Music\Album\Song.cue#track02': 'Song.cue',
      'file:///Music/Live%20Song.flac': 'Live Song.flac',
      'network://nas/Music/A%20B.flac?private=1': 'A B.flac',
      'content://example/document/primary%3AMusic%2FSong.mp3': 'Song.mp3',
      'content://example/document/audio%3A123': null,
      'network://link-phone-0123456789abcdef/opaque.mp3': null,
      'network://nas/path/%FF': null,
      'https://example.org/audio?id=123': null,
    }.entries) {
      expect(
        libraryTrackInfoText(l10n, _local('Song', entry.key)),
        entry.value == null ? fields : '$fields\nFile: ${entry.value}',
        reason: entry.key,
      );
    }
  });

  testWidgets('the desktop library menu offers Re-download and Queue FLAC', (
    tester,
  ) async {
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
    List<String> labels(List<UnifiedLibraryItem> items) => [
      for (final group in libraryTrackMenuGroups(
        menuContext,
        menuRef,
        items: items,
        onDone: () {},
      ))
        for (final ContextMenuAction action in group) action.label,
    ];

    final mp3 = _local('Lossy', '/music/lossy.mp3', format: 'mp3');
    final flac = _local('Lossless', '/music/lossless.flac', format: 'flac');
    final downloaded = UnifiedLibraryItem.fromDownloadHistory(
      DownloadHistoryItem(
        id: 'example-download',
        trackName: 'Downloaded',
        artistName: 'Artist',
        albumName: 'Album',
        filePath: '/music/downloaded.m4a',
        service: 'example',
        downloadedAt: DateTime(2026),
      ),
    );

    // One local song that is not FLAC yet gets both actions.
    expect(labels([mp3]), contains(l10n.trackRedownload));
    expect(labels([mp3]), contains('${l10n.queueFlacAction} (1)'));

    // A FLAC song can still be re-downloaded but is not queued as FLAC.
    expect(labels([flac]), contains(l10n.trackRedownload));
    expect(
      labels([flac]).where((label) => label.startsWith(l10n.queueFlacAction)),
      isEmpty,
    );

    // A downloaded song can be re-downloaded too.
    expect(labels([downloaded]), contains(l10n.trackRedownload));

    // A song on a network share is left to its song page.
    final shared = _local('Shared', 'network://nas/music/shared.mp3');
    expect(labels([shared]), isNot(contains(l10n.trackRedownload)));

    // A selection counts only its non-FLAC local songs, and Re-download stays
    // a one-song action.
    expect(labels([mp3, flac]), contains('${l10n.queueFlacAction} (1)'));
    expect(labels([mp3, flac]), isNot(contains(l10n.trackRedownload)));
    expect(labels([mp3, flac]), isNot(contains(l10n.trackOptionCopyTrackInfo)));
    expect(labels([mp3]), contains(l10n.trackOptionCopyTrackAndArtist));
    expect(labels([mp3]), contains(l10n.trackOptionCopyTrackInfo));

    String? copied;
    final messenger = tester.binding.defaultBinaryMessenger;
    messenger.setMockMethodCallHandler(SystemChannels.platform, (call) async {
      if (call.method == 'Clipboard.setData') {
        copied = (call.arguments as Map)['text'] as String;
      }
      return null;
    });
    addTearDown(
      () => messenger.setMockMethodCallHandler(SystemChannels.platform, null),
    );
    var closed = 0;
    final menu = libraryTrackMenuGroups(
      menuContext,
      menuRef,
      items: [mp3],
      onDone: () => closed++,
    );
    final copy = menu
        .expand((group) => group)
        .singleWhere((action) => action.label == l10n.trackOptionCopyTrackInfo);
    copy.onSelected!();
    await tester.pumpAndSettle();
    expect(closed, 1);
    expect(
      copied,
      'Title: Lossy\nArtist: Artist\nAlbum: Album\nFile: lossy.mp3',
    );
  });
}
