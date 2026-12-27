import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mornye/l10n/app_localizations.dart';
import 'package:mornye/models/settings.dart';
import 'package:mornye/models/track.dart';
import 'package:mornye/providers/download_queue_provider.dart';
import 'package:mornye/providers/settings_provider.dart';
import 'package:mornye/screens/settings/files_settings_page.dart';
import 'package:mornye/screens/settings/places/settings_place.dart';
import 'package:mornye/theme/app_theme.dart';
import 'package:mornye/theme/mornye_theme.dart';
import 'package:mornye/utils/android_tv.dart';
import 'package:mornye/utils/settings_search_catalog.dart';
import 'package:mornye/widgets/settings_group.dart';
import 'package:mornye/widgets/settings_previews.dart';
import 'package:mornye/widgets/settings_previews_files.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'support/fixed_settings.dart';
import 'support/menu_flow.dart';
import 'support/settings_part_page.dart';

const _phone = Size(390, 844);
const _files = SettingsPartPage(SettingsPart.files);

Future<ProviderContainer> _pump(
  WidgetTester tester,
  Widget page, {
  bool mornye = false,
  AppSettings settings = const AppSettings(),
  Size size = _phone,
}) async {
  SharedPreferences.setMockInitialValues({});
  tester.view.physicalSize = size;
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  final container = ProviderContainer(
    overrides: [
      settingsProvider.overrideWith(() => FixedSettingsNotifier(settings)),
    ],
  );
  addTearDown(container.dispose);
  await tester.pumpWidget(
    UncontrolledProviderScope(
      container: container,
      child: MaterialApp(
        theme: mornye ? MornyeTheme.build(Brightness.light) : AppTheme.light(),
        locale: const Locale('en'),
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        home: page,
      ),
    ),
  );
  await tester.pumpAndSettle();
  return container;
}

const _tracks = [
  Track(
    id: 'album',
    name: 'Song',
    artistName: 'Lead feat. Guest',
    albumArtist: 'Album Artist, Partner',
    albumName: 'Album',
    duration: 180,
    releaseDate: '2024-03-01',
    albumType: 'album',
    totalTracks: 12,
  ),
  Track(
    id: 'single',
    name: 'Song',
    artistName: 'Solo x Friend',
    albumName: 'Song',
    duration: 180,
    releaseDate: '2025',
    albumType: 'single',
  ),
  Track(
    id: 'bare',
    name: 'Song',
    artistName: 'Bare Artist',
    albumArtist: ' ',
    albumName: 'Singles',
    duration: 180,
    totalTracks: 2,
  ),
  Track(
    id: 'one',
    name: 'Song',
    artistName: 'Lead with Other',
    albumName: 'Collection',
    duration: 180,
    totalTracks: 1,
  ),
];

void main() {
  final l10n = lookupAppLocalizations(const Locale('en'));
  tearDown(() => debugFilesAndroidSdkOverride = null);

  test('the drawn folders follow the download rules', () {
    final queue = DownloadQueueNotifier();
    var compared = 0;
    for (final track in _tracks) {
      for (final organization in [
        'none',
        'artist',
        'album',
        'artist_album',
        'playlist',
      ]) {
        for (final separate in [false, true]) {
          for (final structure in [
            'artist_album',
            'album_only',
            'artist_year_album',
            'year_album',
            'artist_album_singles',
            'artist_album_flat',
          ]) {
            for (final playlist in [null, 'Mix']) {
              for (final flags in List.generate(16, (i) => i)) {
                final settings = AppSettings(
                  folderOrganization: organization,
                  separateSingles: separate,
                  albumFolderStructure: structure,
                  createPlaylistFolder: flags & 1 != 0,
                  useAlbumArtistForFolders: flags & 2 != 0,
                  usePrimaryArtistOnly: flags & 4 != 0,
                  filterContributingArtistsInAlbumArtist: flags & 8 != 0,
                );
                expect(
                  filesPreviewFolders(
                    track,
                    settings,
                    playlistName: playlist,
                  ).join('/'),
                  queue.relativeOutputDirFor(
                    track,
                    settings,
                    playlistName: playlist,
                  ),
                  reason:
                      '${track.id} $organization $separate $structure '
                      '$playlist $flags',
                );
                compared++;
              }
            }
          }
        }
      }
    }
    expect(compared, greaterThan(3000));
  });

  testWidgets('where files go comes first, then names and existing files', (
    tester,
  ) async {
    await _pump(
      tester,
      _files,
      settings: const AppSettings(
        downloadDirectory: 'Download/Music',
        networkDownloadFolder: 'smb://server/share',
        networkDownloadLabel: 'Shared music',
      ),
    );
    for (final title in [
      l10n.downloadDirectory,
      l10n.networkDownloadDestination,
      l10n.networkUseLocalDownloads,
      l10n.filesNamesTitle,
      l10n.downloadFilenameFormat,
      l10n.downloadSingleFilenameFormat,
      l10n.downloadSeparateSinglesFolder,
      l10n.downloadArtistNameFilters,
      l10n.reorganizeLibraryTitle,
      l10n.removeEmptyFoldersTitle,
    ]) {
      await tester.scrollUntilVisible(
        find.text(title),
        200,
        scrollable: find.byType(Scrollable).first,
      );
      expect(find.text(title), findsOneWidget, reason: title);
      if (title != l10n.networkUseLocalDownloads) continue;
      expect(find.text('Download/Music'), findsOneWidget);
      expect(find.text('Shared music'), findsOneWidget);
    }
    // All files access exists only on Android 13 and later.
    expect(find.text(l10n.allFilesAccess, skipOffstage: false), findsNothing);
    expect(
      find.text(l10n.sectionStorageAccess, skipOffstage: false),
      findsNothing,
    );
  });

  testWidgets('Android 13 shows All files access last, under Storage Access', (
    tester,
  ) async {
    debugFilesAndroidSdkOverride = 33;
    await _pump(tester, _files);
    final row = find.text(l10n.allFilesAccess);
    await tester.scrollUntilVisible(
      row,
      200,
      scrollable: find.byType(Scrollable).first,
    );
    expect(row, findsOneWidget);
    expect(find.textContaining(l10n.allFilesAccessDescription), findsOneWidget);
    final header = find.text(l10n.sectionStorageAccess);
    expect(header, findsOneWidget);
    // Below the header and after every other group of the page.
    expect(
      tester.getTopLeft(row).dy,
      greaterThan(tester.getTopLeft(header).dy),
    );
    expect(
      tester.getTopLeft(header).dy,
      greaterThan(
        tester.getTopLeft(find.text(l10n.removeEmptyFoldersTitle)).dy,
      ),
    );
  });

  testWidgets('Android 13 search for All files access lands on it', (
    tester,
  ) async {
    debugFilesAndroidSdkOverride = 33;
    await _pump(
      tester,
      SettingsPartPage(SettingsPart.files, target: l10n.allFilesAccess),
    );
    final rect = tester.getRect(find.text(l10n.allFilesAccess));
    expect(rect.top, greaterThanOrEqualTo(0));
    expect(rect.bottom, lessThanOrEqualTo(_phone.height));
  });

  for (final (name, size) in [
    ('phone', _phone),
    ('tablet', const Size(1200, 1600)),
  ]) {
    testWidgets('every option shows by scrolling alone on a $name', (
      tester,
    ) async {
      debugFilesAndroidSdkOverride = 33;
      await _pump(tester, _files, size: size);
      for (final title in [
        l10n.downloadDirectory,
        l10n.networkDownloadDestination,
        l10n.downloadFilenameFormat,
        l10n.downloadSingleFilenameFormat,
        l10n.downloadSeparateSinglesFolder,
        l10n.downloadFolderOrganization,
        l10n.downloadFolderTemplate,
        l10n.downloadCreatePlaylistSourceFolder,
        l10n.downloadSaveFolderCover,
        l10n.downloadSaveMotionArtwork,
        l10n.downloadUseAlbumArtistForFolders,
        l10n.downloadUsePrimaryArtistOnly,
        l10n.downloadFilterContributing,
        l10n.reorganizeLibraryTitle,
        l10n.removeEmptyFoldersTitle,
        l10n.allFilesAccess,
      ]) {
        // A row, not the group's title of the same name.
        final row = find.descendant(
          of: find.byType(SettingsGroup),
          matching: find.text(title),
        );
        await tester.scrollUntilVisible(
          row,
          200,
          scrollable: find.byType(Scrollable).first,
        );
        expect(row, findsOneWidget, reason: title);
      }
      expect(tester.takeException(), isNull);
    });
  }

  testWidgets('Android 12 has no All files access row', (tester) async {
    debugFilesAndroidSdkOverride = 32;
    await _pump(tester, _files, size: const Size(390, 4000));
    expect(find.text(l10n.allFilesAccess, skipOffstage: false), findsNothing);
  });

  testWidgets('the folder rows follow the folder and cover choices', (
    tester,
  ) async {
    final container = await _pump(tester, _files, size: const Size(390, 4000));
    final notifier = container.read(settingsProvider.notifier);
    expect(find.text(l10n.downloadFolderCoverSize), findsNothing);
    notifier.setSaveFolderCover(true);
    await tester.pumpAndSettle();
    expect(find.text(l10n.downloadFolderCoverSize), findsOneWidget);

    // Separate singles swaps the organization row for the album layout.
    final organizationRow = find.widgetWithText(
      SettingsItem,
      l10n.downloadFolderOrganization,
    );
    expect(find.text(l10n.downloadAlbumFolderStructure), findsNothing);
    expect(organizationRow, findsOneWidget);
    notifier.setSeparateSingles(true);
    await tester.pumpAndSettle();
    expect(find.text(l10n.downloadAlbumFolderStructure), findsOneWidget);
    expect(organizationRow, findsNothing);

    notifier.setSaveFolderCover(false);
    await tester.pumpAndSettle();
    expect(find.text(l10n.downloadFolderCoverSize), findsNothing);
  });

  testWidgets('the own folder template goes on in the sheet of the choices', (
    tester,
  ) async {
    final container = await _pump(tester, _files, size: const Size(390, 4000));
    await tester.tap(
      find.widgetWithText(SettingsItem, l10n.downloadFolderOrganization),
    );
    await tester.pumpAndSettle();
    final custom = find.text(l10n.folderOrganizationCustom).hitTestable();
    await tester.tap(custom);
    await tester.pumpAndSettle();
    expect(custom, findsNothing);
    expect(openSurfaces(), 1);
    await tester.tap(backButton());
    await tester.pumpAndSettle();
    expect(openSurfaces(), 1);
    expect(container.read(settingsProvider).folderOrganization, 'none');

    await tester.tap(custom);
    await tester.pumpAndSettle();
    await tester.tap(
      find.widgetWithText(FilledButton, l10n.dialogSave).hitTestable(),
    );
    await tester.pumpAndSettle();
    expect(openSurfaces(), 0);
    expect(container.read(settingsProvider).folderOrganization, 'custom');
    expect(tester.takeException(), isNull);
  });

  testWidgets('the artist filters are kept', (tester) async {
    final container = await _pump(tester, _files, size: const Size(390, 4000));
    AppSettings settings() => container.read(settingsProvider);
    final before = settings();
    await tester.tap(find.text(l10n.downloadUsePrimaryArtistOnly));
    await tester.tap(find.text(l10n.downloadFilterContributing));
    await tester.pumpAndSettle();
    expect(settings().usePrimaryArtistOnly, !before.usePrimaryArtistOnly);
    expect(
      settings().filterContributingArtistsInAlbumArtist,
      !before.filterContributingArtistsInAlbumArtist,
    );
  });

  final labels = {
    for (final entry in SettingsSearchCatalog(l10n).files) entry.targetLabel,
  }.difference({l10n.allFilesAccess});
  for (final label in labels) {
    testWidgets('a search for "$label" lands on it on a phone', (tester) async {
      await _pump(tester, SettingsPartPage(SettingsPart.files, target: label));
      final found = find.text(label);
      expect(found, findsWidgets, reason: label);
      final rect = tester.getRect(found.last);
      expect(rect.top, greaterThanOrEqualTo(0), reason: label);
      expect(rect.bottom, lessThanOrEqualTo(_phone.height), reason: label);
    });
  }

  testWidgets('the search catalog finds the network folder and cover size', (
    tester,
  ) async {
    final titles = {
      for (final entry in SettingsSearchCatalog(l10n).files) entry.title,
    };
    expect(titles, contains(l10n.networkDownloadDestination));
    expect(titles, contains(l10n.downloadFolderCoverSize));
  });

  testWidgets('Mornye keeps the whole page in one list', (tester) async {
    await _pump(tester, const FilesSettingsPage(), mornye: true);
    expect(find.byType(SettingsPreviewRow), findsNothing);
    expect(find.text(l10n.downloadFilenameFormat), findsOneWidget);
    expect(find.text(l10n.filesNamesTitle), findsNothing);
  });

  testWidgets('a TV keeps the whole page in one list', (tester) async {
    debugAndroidTvOverride = true;
    addTearDown(() => debugAndroidTvOverride = null);
    await _pump(tester, const FilesSettingsPage(), size: const Size(960, 540));
    expect(find.byType(SettingsPreviewRow), findsNothing);
    expect(find.text(l10n.downloadFilenameFormat), findsOneWidget);
  });
}
