import 'dart:convert';

import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mornye/l10n/app_localizations.dart';
import 'package:mornye/models/settings.dart';
import 'package:mornye/models/track.dart';
import 'package:mornye/providers/download_queue_provider.dart';
import 'package:mornye/providers/settings_provider.dart';
import 'package:mornye/screens/settings/files_settings_page.dart';
import 'package:mornye/theme/app_theme.dart';
import 'package:mornye/theme/mornye_theme.dart';
import 'package:mornye/utils/android_tv.dart';
import 'package:mornye/utils/settings_search_catalog.dart';
import 'package:mornye/widgets/settings_category_row.dart';
import 'package:mornye/widgets/settings_group.dart';
import 'package:mornye/widgets/settings_previews_files.dart';
import 'package:mornye/widgets/settings_reveal_group.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'support/fixed_settings.dart';
import 'support/page_back.dart';

const _phone = Size(390, 844);

// Fills each {tag} of the format from the sample's tags, as the native
// formatter does for these plain tags.
Object? _backend(MethodCall call) {
  final args = call.arguments as Map;
  return switch (call.method) {
    'buildFilename' => (args['template'] as String).replaceAllMapped(
      RegExp(r'\{(\w+)\}'),
      (m) => '${(jsonDecode(args['metadata'] as String) as Map)[m[1]] ?? ''}',
    ),
    'sanitizeFilename' => args['filename'],
    _ => null,
  };
}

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
  const channel = MethodChannel('com.zarz.mornye/backend');
  final messenger = tester.binding.defaultBinaryMessenger;
  messenger.setMockMethodCallHandler(channel, (call) async => _backend(call));
  addTearDown(() => messenger.setMockMethodCallHandler(channel, null));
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

/// The lines the tree drawing shows now, top to bottom.
List<String> _treeNames(WidgetTester tester) {
  final texts = find.descendant(
    of: find.byType(FolderTreePreview, skipOffstage: false),
    matching: find.byType(Text, skipOffstage: false),
  );
  final lines = [
    for (var i = 0; i < texts.evaluate().length; i++)
      (
        top: tester.getTopLeft(texts.at(i)).dy,
        text: tester.widget<Text>(texts.at(i)).data!,
      ),
  ]..sort((a, b) => a.top.compareTo(b.top));
  return [for (final line in lines) line.text];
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

  testWidgets('a phone opens on where files go, two parts and existing files', (
    tester,
  ) async {
    await _pump(
      tester,
      const FilesSettingsPage(),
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
      l10n.downloadFolderOrganization,
      l10n.reorganizeLibraryTitle,
      l10n.removeEmptyFoldersTitle,
    ]) {
      await tester.scrollUntilVisible(
        find.text(title),
        200,
        scrollable: find.byType(Scrollable).first,
      );
      expect(find.text(title), findsOneWidget, reason: title);
    }
    expect(find.text('Download/Music'), findsOneWidget);
    expect(find.text('Shared music'), findsOneWidget);
    // The folder rows moved into their part; the formats stay here.
    expect(
      find.byType(SettingsCategoryRow, skipOffstage: false),
      findsOneWidget,
    );
    expect(
      find.text(l10n.downloadSeparateSinglesFolder, skipOffstage: false),
      findsNothing,
    );
    // All files access exists only on Android 13 and later.
    expect(find.text(l10n.settingsAdvanced, skipOffstage: false), findsNothing);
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
    await _pump(tester, const FilesSettingsPage());
    final row = find.text(l10n.allFilesAccess);
    await tester.scrollUntilVisible(
      row,
      200,
      scrollable: find.byType(Scrollable).first,
    );
    expect(row, findsOneWidget);
    expect(find.textContaining(l10n.allFilesAccessDescription), findsOneWidget);
    expect(find.text(l10n.settingsAdvanced), findsNothing);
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
      SettingsSearchHighlightScope(
        targetLabel: l10n.allFilesAccess,
        child: const FilesSettingsPage(),
      ),
    );
    expect(filesSectionFor(l10n, l10n.allFilesAccess), isNull);
    final rect = tester.getRect(find.text(l10n.allFilesAccess));
    expect(rect.top, greaterThanOrEqualTo(0));
    expect(rect.bottom, lessThanOrEqualTo(_phone.height));
  });

  testWidgets('every option shows without opening anything but a part', (
    tester,
  ) async {
    debugFilesAndroidSdkOverride = 33;
    await _pump(tester, const FilesSettingsPage());
    Future<void> expectAll(List<String> titles) async {
      for (final title in titles) {
        // A row, not the part's title of the same name.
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
      expect(find.text(l10n.settingsAdvanced), findsNothing);
      for (final group in tester.widgetList<SettingsRevealGroup>(
        find.byType(SettingsRevealGroup, skipOffstage: false),
      )) {
        expect(group.advanced, isEmpty);
      }
    }

    await expectAll([
      l10n.downloadDirectory,
      l10n.networkDownloadDestination,
      l10n.downloadFilenameFormat,
      l10n.downloadSingleFilenameFormat,
      l10n.reorganizeLibraryTitle,
      l10n.removeEmptyFoldersTitle,
      l10n.allFilesAccess,
    ]);
    final part = find.widgetWithText(
      SettingsCategoryRow,
      l10n.downloadFolderOrganization,
    );
    await tester.scrollUntilVisible(
      part,
      -200,
      scrollable: find.byType(Scrollable).first,
    );
    await tester.tap(part);
    await tester.pumpAndSettle();
    await expectAll([
      l10n.downloadSeparateSinglesFolder,
      l10n.downloadFolderOrganization,
      l10n.downloadFolderTemplate,
      l10n.downloadCreatePlaylistSourceFolder,
      l10n.downloadSaveFolderCover,
      l10n.downloadSaveMotionArtwork,
      l10n.downloadUseAlbumArtistForFolders,
      l10n.downloadUsePrimaryArtistOnly,
      l10n.downloadFilterContributing,
    ]);
  });

  testWidgets('Android 12 has no All files access row', (tester) async {
    debugFilesAndroidSdkOverride = 32;
    await _pump(tester, const FilesSettingsPage());
    expect(find.text(l10n.settingsAdvanced, skipOffstage: false), findsNothing);
    expect(find.text(l10n.allFilesAccess, skipOffstage: false), findsNothing);
  });

  testWidgets('Folder Organization opens from the landing and comes back', (
    tester,
  ) async {
    await _pump(tester, const FilesSettingsPage());
    final row = find.widgetWithText(
      SettingsCategoryRow,
      l10n.downloadFolderOrganization,
    );
    final page = find.byWidgetPredicate(
      (widget) =>
          widget is FilesSettingsPage &&
          widget.section == FilesSettingsSection.folders,
      skipOffstage: false,
    );
    await tester.tap(row);
    await tester.pumpAndSettle();
    expect(page, findsOneWidget);
    await pageBack(tester);
    await tester.pumpAndSettle();
    expect(page, findsNothing);
  });

  testWidgets('the names group follows Download Location on the landing', (
    tester,
  ) async {
    await _pump(tester, const FilesSettingsPage());
    double top(String text) =>
        tester.getRect(find.text(text, skipOffstage: false)).top;
    expect(
      top(l10n.filesNamesTitle),
      greaterThan(top(l10n.networkDownloadDestination)),
    );
    expect(
      top(l10n.downloadFilenameFormat),
      greaterThan(top(l10n.filesNamesTitle)),
    );
    final organization = find.widgetWithText(
      SettingsCategoryRow,
      l10n.downloadFolderOrganization,
      skipOffstage: false,
    );
    expect(
      tester.getRect(organization).top,
      greaterThan(top(l10n.downloadSingleFilenameFormat)),
    );
    expect(filesSectionFor(l10n, l10n.downloadFilenameFormat), isNull);
    expect(filesSectionFor(l10n, l10n.downloadSingleFilenameFormat), isNull);
  });

  testWidgets('the names drawing shows the names the formats make', (
    tester,
  ) async {
    final container = await _pump(tester, const FilesSettingsPage());
    expect(_treeNames(tester), [
      'Track - Artist Name.flac',
      'Single Name - Artist Name.flac',
    ]);
    container
        .read(settingsProvider.notifier)
        .setFilenameFormat('{artist} - {album} - {title}');
    await tester.pumpAndSettle();
    expect(_treeNames(tester), [
      'Artist Name - Album Name - Track.flac',
      'Single Name - Artist Name.flac',
    ]);
  });

  testWidgets('the folder drawing follows the folder and cover choices', (
    tester,
  ) async {
    final container = await _pump(
      tester,
      const FilesSettingsPage(section: FilesSettingsSection.folders),
      settings: const AppSettings(downloadDirectory: 'Download/Music'),
    );
    final notifier = container.read(settingsProvider.notifier);
    // Rows below the screen are built but count as offstage.
    Finder row(String title) => find.text(title, skipOffstage: false);
    expect(_treeNames(tester), [
      'Music',
      'Track - Artist Name.flac',
      'Single Name - Artist Name.flac',
    ]);
    expect(row(l10n.downloadFolderCoverSize), findsNothing);

    // Covers go only into a folder of the album alone.
    notifier.setSaveFolderCover(true);
    await tester.pumpAndSettle();
    expect(row(l10n.downloadFolderCoverSize), findsOneWidget);
    expect(_treeNames(tester), isNot(contains('folder.jpg')));

    notifier.setFolderOrganization('artist_album');
    await tester.pumpAndSettle();
    expect(_treeNames(tester), [
      'Music',
      'Artist Name',
      'Album Name',
      'folder.jpg',
      'Track - Artist Name.flac',
      'Single Name',
      'Single Name - Artist Name.flac',
    ]);

    // Separate singles swaps the organization row for the album layout.
    final organizationRow = find.widgetWithText(
      SettingsItem,
      l10n.downloadFolderOrganization,
      skipOffstage: false,
    );
    expect(row(l10n.downloadAlbumFolderStructure), findsNothing);
    expect(organizationRow, findsOneWidget);
    notifier.setSeparateSingles(true);
    await tester.pumpAndSettle();
    expect(row(l10n.downloadAlbumFolderStructure), findsOneWidget);
    expect(organizationRow, findsNothing);
    expect(_treeNames(tester), containsAllInOrder(['Albums', 'Singles']));

    notifier.setSaveFolderCover(false);
    await tester.pumpAndSettle();
    expect(row(l10n.downloadFolderCoverSize), findsNothing);
    expect(_treeNames(tester), isNot(contains('folder.jpg')));
  });

  testWidgets('the artist drawing drops a guest with the filters', (
    tester,
  ) async {
    final container = await _pump(
      tester,
      const FilesSettingsPage(section: FilesSettingsSection.folders),
    );
    ArtistFolderPreview drawing() =>
        tester.widget(find.byType(ArtistFolderPreview, skipOffstage: false));
    expect(drawing().tag, 'Artist Name, Guest Artist');
    expect(drawing().folder, 'Artist Name, Guest Artist');
    container.read(settingsProvider.notifier).setUsePrimaryArtistOnly(true);
    await tester.pumpAndSettle();
    expect(drawing().folder, 'Artist Name');
  });

  final labels = {
    for (final entry in SettingsSearchCatalog(l10n).files) entry.targetLabel,
  }.difference({l10n.allFilesAccess});
  for (final label in labels) {
    testWidgets('a search for "$label" lands on it on a phone', (tester) async {
      await _pump(
        tester,
        SettingsSearchHighlightScope(
          targetLabel: label,
          child: const FilesSettingsPage(),
        ),
      );
      final section = filesSectionFor(l10n, label);
      expect(
        find.byType(SettingsCategoryRow),
        section == null ? findsWidgets : findsNothing,
        reason: label,
      );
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
    expect(find.byType(SettingsCategoryRow), findsNothing);
    expect(find.byType(FolderTreePreview), findsNothing);
    expect(find.text(l10n.downloadFilenameFormat), findsOneWidget);
    expect(find.text(l10n.filesNamesTitle), findsNothing);
  });

  testWidgets('a TV keeps the whole page in one list', (tester) async {
    debugAndroidTvOverride = true;
    addTearDown(() => debugAndroidTvOverride = null);
    await _pump(tester, const FilesSettingsPage(), size: const Size(960, 540));
    expect(find.byType(SettingsCategoryRow), findsNothing);
    expect(find.byType(FolderTreePreview), findsNothing);
    expect(find.text(l10n.downloadFilenameFormat), findsOneWidget);
  });

  testWidgets('a tablet opens Folder Organization as a phone does, with '
      'each drawing beside its rows', (tester) async {
    debugFilesAndroidSdkOverride = 33;
    await _pump(
      tester,
      const FilesSettingsPage(),
      size: const Size(1200, 1600),
    );
    expect(find.text(l10n.sectionStorageAccess), findsOneWidget);
    expect(find.text(l10n.settingsAdvanced), findsNothing);
    void beside(Type drawing, String row) => expect(
      tester.getTopLeft(find.byType(drawing).first).dx,
      greaterThan(tester.getTopRight(find.text(row)).dx),
      reason: '$drawing',
    );
    beside(FolderTreePreview, l10n.downloadFilenameFormat);
    await tester.tap(
      find.widgetWithText(SettingsCategoryRow, l10n.downloadFolderOrganization),
    );
    await tester.pumpAndSettle();
    beside(FolderTreePreview, l10n.downloadSeparateSinglesFolder);
    beside(ArtistFolderPreview, l10n.downloadUseAlbumArtistForFolders);
    await pageBack(tester);
    await tester.pumpAndSettle();
    expect(find.byType(SettingsCategoryRow), findsOneWidget);
  });
}
