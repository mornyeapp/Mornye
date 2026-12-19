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

UnifiedLibraryItem _local(String name, String path, {String? format}) =>
    UnifiedLibraryItem.fromLocalLibrary(
      LocalLibraryItem(
        id: 'local-$name',
        trackName: name,
        artistName: 'Artist',
        albumName: 'Album',
        filePath: path,
        scannedAt: DateTime(2026),
        format: format,
      ),
    );

void main() {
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
  });
}
