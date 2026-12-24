import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mornye/theme/app_theme.dart';
import 'package:mornye/widgets/settings_group.dart';
import 'package:mornye/widgets/settings_previews.dart';
import 'package:mornye/widgets/settings_previews_files.dart';

import 'support/preview_ink.dart';

const _song = FolderTreeFile(id: 'song', name: 'Track - Artist Name.flac');
const _single = FolderTreeFile(
  id: 'single',
  name: 'Single Name - Artist Name.flac',
);

List<FolderTreeFile> _tree(List<String> album, {bool covers = false}) => [
  if (covers) ...[
    FolderTreeFile(
      id: 'cover',
      name: 'folder.jpg',
      folders: ['Music', ...album],
      kind: FolderTreeKind.image,
    ),
    FolderTreeFile(
      id: 'motion',
      name: 'cover.mp4',
      folders: ['Music', ...album],
      kind: FolderTreeKind.video,
    ),
  ],
  FolderTreeFile(id: 'song', name: _song.name, folders: ['Music', ...album]),
  FolderTreeFile(id: 'single', name: _single.name, folders: const ['Music']),
];

BackupContentsPreview _contents({
  bool on = true,
  bool extensions = true,
  bool secrets = true,
  bool installed = true,
}) => BackupContentsPreview(
  settings: true,
  history: on,
  collections: on,
  listening: on,
  learning: on,
  extensions: on && extensions,
  secrets: secrets,
  secretsShown: installed,
);

LinkDevicesPreview _link({
  bool paired = true,
  bool connected = true,
  bool phone = false,
  bool gets = true,
  bool shares = true,
}) => LinkDevicesPreview(
  paired: paired,
  connected: connected,
  otherIsPhone: phone,
  phoneGets: gets,
  otherGets: shares,
);

/// Every drawing of the Files, Backup and Devices pages in each state it
/// rests in, as its page places it.
final _drawings = <String, Widget>{
  'file names': const FolderTreePreview(files: [_song, _single]),
  'tree, no folders': FolderTreePreview(files: _tree(const [])),
  'tree, artist and album': FolderTreePreview(
    files: _tree(const ['Artist Name', 'Album Name'], covers: true),
  ),
  'tree, separate singles': FolderTreePreview(
    files: _tree(const [
      'Playlist',
      'Albums',
      'Artist Name',
      '[2026] Album Name',
    ], covers: true),
  ),
  for (final folder in ['Artist Name, Guest Artist', 'Artist Name'])
    'artist folder $folder': SettingsPreviewRow(
      height: ArtistFolderPreview.height,
      child: ArtistFolderPreview(
        tag: 'Artist Name, Guest Artist',
        folder: folder,
      ),
    ),
  for (final (name, drawing) in [
    ('everything', _contents()),
    ('no extensions installed', _contents(installed: false)),
    ('credentials left out', _contents(secrets: false)),
    ('settings only', _contents(on: false)),
  ])
    'backup $name': SettingsPreviewRow(
      height: BackupContentsPreview.height,
      child: drawing,
    ),
  for (final (name, on, weekly) in [
    ('off', false, false),
    ('daily', true, false),
    ('weekly', true, true),
  ])
    'automatic backup $name': SettingsPreviewRow(
      height: BackupRhythmPreview.height,
      child: BackupRhythmPreview(on: on, weekly: weekly),
    ),
  for (final (name, drawing) in [
    ('not paired', _link(paired: false, connected: false)),
    ('paired', _link(connected: false)),
    ('connected', _link()),
    ('connected, nothing shared', _link(gets: false, shares: false)),
    ('connected to a phone', _link(phone: true)),
  ])
    'devices $name': SettingsPreviewRow(
      height: LinkDevicesPreview.height,
      child: drawing,
    ),
};

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  // The drawings' text and icons in the app's own fonts, as a phone shows.
  setUpAll(() async {
    for (final (family, asset) in [
      ('MaterialIcons', 'fonts/MaterialIcons-Regular.otf'),
      ('Google Sans Flex', 'assets/fonts/GoogleSansFlex.ttf'),
    ]) {
      await (FontLoader(family)..addFont(rootBundle.load(asset))).load();
    }
  });

  for (final width in [360.0, 412.0]) {
    for (final MapEntry(key: name, value: drawing) in _drawings.entries) {
      testWidgets('$name fits its box at $width dp', (tester) async {
        tester.view.physicalSize = Size(width, 800);
        tester.view.devicePixelRatio = 1;
        addTearDown(tester.view.reset);
        await tester.pumpWidget(
          MaterialApp(
            theme: AppTheme.light(),
            home: Scaffold(
              body: ListView(
                children: [
                  SettingsGroup(children: [drawing]),
                ],
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();
        final ink = await previewInk(tester, find.byType(SettingsPreviewRow));
        expectPreviewFits(ink, reason: name);
      });
    }
  }
}
