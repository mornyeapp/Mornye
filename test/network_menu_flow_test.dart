import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mornye/models/library_database_models.dart';
import 'package:mornye/models/settings.dart';
import 'package:mornye/models/unified_library_item.dart';
import 'package:mornye/providers/network_offline_provider.dart';
import 'package:mornye/providers/network_upload_provider.dart';
import 'package:mornye/providers/settings_provider.dart';
import 'package:mornye/services/link/features/link_save_offline.dart';
import 'package:mornye/services/network_library_upload.dart';
import 'package:mornye/services/network_storage_service.dart';
import 'package:mornye/widgets/desktop/context_menu.dart';
import 'package:mornye/widgets/network_offline_actions.dart';
import 'package:mornye/widgets/network_upload_actions.dart';

import 'support/fixed_settings.dart';
import 'support/menu_flow.dart';

const _nas = NetworkConnection(
  id: 'nas',
  name: 'NAS',
  protocol: NetworkProtocol.webdav,
  address: 'https://nas.example/music/',
);

const _progress = LinkOfflineProgress(done: 1, total: 3, title: 'Low Tide');

class _Folders extends NetworkStorageService {
  _Folders() : super(read: () async => null, write: (_) async {});

  @override
  Future<List<NetworkConnection>> connections() async => [_nas];

  @override
  Future<List<NetworkEntry>> list(
    NetworkConnection connection, [
    String path = '',
  ]) async => const [];
}

class _Upload extends NetworkUploadNotifier {
  final folders = <String>[];

  @override
  NetworkUploadStatus? build() => null;

  @override
  Future<NetworkUploadResult?> upload(
    List<UnifiedLibraryItem> items,
    String folder,
  ) async {
    folders.add(folder);
    state = const NetworkUploadStatus(_progress);
    return null;
  }

  void finish() => state = const NetworkUploadStatus(
    _progress,
    result: NetworkUploadResult(saved: 3, failed: 0, cancelled: false),
  );
}

class _Offline extends NetworkOfflineNotifier {
  @override
  LinkOfflineProgress? build() => null;

  @override
  Future<LinkOfflineResult?> save(List<UnifiedLibraryItem> items) async {
    state = _progress;
    return null;
  }

  void finish() => state = null;
}

UnifiedLibraryItem _song(String path) => UnifiedLibraryItem.fromLocalLibrary(
  LocalLibraryItem(
    id: path,
    trackName: 'Low Tide',
    artistName: 'Harbor',
    albumName: 'Tidewater',
    filePath: path,
    scannedAt: DateTime(2026),
  ),
);

void main() {
  const upload = 'Upload to network storage';
  const continues = 'The upload continues. Network storage shows its progress.';

  for (final form in MenuForm.values) {
    testWidgets('an upload goes from the menu to its progress in one sheet '
        '(${form.name})', (tester) async {
      final uploads = _Upload();
      await openMenuFlow(
        tester,
        form: form,
        overrides: [
          settingsProvider.overrideWith(
            () => FixedSettingsNotifier(
              const AppSettings(
                networkDownloadFolder: 'network://nas/Rock/',
                networkDownloadLabel: 'Rock',
              ),
            ),
          ),
          networkOfflineStorageProvider.overrideWithValue(_Folders()),
          networkUploadProvider.overrideWith(() => uploads),
        ],
        rows: (context, ref) => [
          ContextMenuAction(
            icon: Icons.cloud_upload_outlined,
            label: upload,
            kind: MenuKind.send,
            hosted: true,
            onSelected: () =>
                uploadToNetworkStorage(context, ref, [_song('/music/a.flac')]),
          ),
          ContextMenuAction(
            icon: Icons.info_outline,
            label: 'Details',
            onSelected: () {},
          ),
        ],
        choose: upload,
      );
      expect(find.text('NAS'), findsOneWidget);
      expect(openSurfaces(), 1);

      // Back is the menu again.
      await tester.tap(backButton());
      await tester.pumpAndSettle();
      expect(find.text('Details').hitTestable(), findsOneWidget);
      await tester.tap(find.text(upload).hitTestable());
      await tester.pumpAndSettle();

      // A server's folders are a page of their own; back from it is the list.
      await tester.tap(find.text('NAS').hitTestable());
      await tester.pumpAndSettle();
      expect(find.text('Upload to this folder'), findsOneWidget);
      await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();
      expect(find.text('NAS').hitTestable(), findsOneWidget);
      expect(uploads.folders, isEmpty);
      expect(openSurfaces(), 1);

      await tester.tap(find.text('Rock').hitTestable());
      await turnPage(tester);
      expect(uploads.folders, ['network://nas/Rock/']);
      expect(find.text('Low Tide').hitTestable(), findsOneWidget);
      expect(openSurfaces(), 1);
      expect(backButton(), findsNothing);

      uploads.finish();
      await turnPage(tester);
      expect(openSurfaces(), 0);
      expect(find.text(continues), findsNothing);
      expect(tester.takeException(), isNull);
    });
  }

  testWidgets('back closes the sheet and the upload goes on', (tester) async {
    final uploads = _Upload();
    await openMenuFlow(
      tester,
      menu: false,
      overrides: [
        settingsProvider.overrideWith(
          () => FixedSettingsNotifier(
            const AppSettings(
              networkDownloadFolder: 'network://nas/Rock/',
              networkDownloadLabel: 'Rock',
            ),
          ),
        ),
        networkOfflineStorageProvider.overrideWithValue(_Folders()),
        networkUploadProvider.overrideWith(() => uploads),
      ],
      rows: (context, ref) => [
        ContextMenuAction(
          icon: Icons.cloud_upload_outlined,
          label: upload,
          onSelected: () =>
              uploadToNetworkStorage(context, ref, [_song('/music/a.flac')]),
        ),
      ],
    );
    expect(backButton(), findsNothing);
    await tester.tap(find.text('Rock'));
    await turnPage(tester);
    expect(find.text('Low Tide'), findsOneWidget);
    expect(openSurfaces(), 1);
    await tester.binding.handlePopRoute();
    await turnPage(tester);
    expect(openSurfaces(), 0);
    expect(find.text(continues), findsOneWidget);
  });

  testWidgets('songs of a server are saved in the menu they are chosen in', (
    tester,
  ) async {
    final offline = _Offline();
    await openMenuFlow(
      tester,
      overrides: [
        settingsProvider.overrideWith(FixedSettingsNotifier.new),
        networkOfflineProvider.overrideWith(() => offline),
      ],
      rows: (context, ref) => [
        networkOfflineItemsAction(context, ref, [
          _song('network://nas/a.flac'),
        ])!,
      ],
      choose: 'Save offline',
    );
    expect(find.text('Low Tide'), findsOneWidget);
    expect(find.text('1 / 3'), findsOneWidget);
    expect(openSurfaces(), 1);
    offline.finish();
    await turnPage(tester);
    expect(openSurfaces(), 0);
  });
}
