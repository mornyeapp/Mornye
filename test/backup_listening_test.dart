import 'dart:convert';
import 'dart:io';

import 'package:archive/archive_io.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mornye/providers/audiobook_provider.dart';
import 'package:mornye/providers/podcast_provider.dart';
import 'package:mornye/providers/radio_provider.dart';
import 'package:mornye/screens/settings/backup_restore_page.dart';
import 'package:mornye/services/backup_service.dart';

const _radio = {
  'version': 1,
  'favorites': [
    {'id': 'radio:custom:1', 'name': 'Example station'},
    {'id': 'radio:custom:2', 'name': 'Second station'},
  ],
  'recents': <Object?>[],
};

const _podcasts = {
  'version': 1,
  'shows': [
    {'id': 'show-1', 'feedUrl': 'https://example.com/feed.xml'},
  ],
};

const _audiobooks = {
  'version': 1,
  'folders': [
    {'id': 'folder-1', 'source': '/books'},
    {'id': 'folder-2', 'source': '/more-books'},
    {'id': 'folder-3', 'source': '/old-books'},
  ],
};

/// What the fakes were asked to restore, by kind.
final _restored = <String, Object?>{};

class _Radio extends RadioNotifier {
  @override
  RadioState build() => RadioState(isLoaded: true);

  @override
  Future<Map<String, dynamic>> exportJson() async =>
      Map<String, dynamic>.from(_radio);

  @override
  Future<void> restoreFromBackup(Map<String, dynamic> json) async =>
      _restored['radio'] = json;
}

class _Podcasts extends PodcastsNotifier {
  @override
  PodcastsState build() => const PodcastsState(isLoaded: true);

  @override
  Future<Map<String, Object?>> exportJson() async =>
      Map<String, Object?>.from(_podcasts);

  @override
  Future<int> restoreFromBackup(Object? json) async {
    _restored['podcasts'] = json;
    return 1;
  }
}

class _Audiobooks extends AudiobooksNotifier {
  @override
  AudiobooksState build() => AudiobooksState(isLoaded: true);

  // The audiobooks export is text, as the notifier writes it.
  @override
  Future<String> exportJson() async => jsonEncode(_audiobooks);

  @override
  Future<void> restoreFromBackup(Object json) async =>
      _restored['audiobooks'] = json;
}

ProviderContainer _container() {
  final container = ProviderContainer(
    overrides: [
      radioProvider.overrideWith(_Radio.new),
      podcastsProvider.overrideWith(_Podcasts.new),
      audiobooksProvider.overrideWith(_Audiobooks.new),
    ],
  );
  addTearDown(container.dispose);
  return container;
}

Future<File> _write(
  Directory root, {
  Map<String, dynamic> radio = const {},
  Map<String, dynamic> podcasts = const {},
  Map<String, dynamic> audiobooks = const {},
}) => BackupService.writeBackupArchive(
  settings: const {'theme': 'dark'},
  includeHistory: false,
  loadHistoryPage: (_, _) async => const [],
  collections: const {},
  playlistCoverFiles: const {},
  extensions: const {},
  radio: radio,
  podcasts: podcasts,
  audiobooks: audiobooks,
  outputDirectory: root,
  temporaryDirectory: root,
);

Map<String, dynamic> _dataOf(File file) {
  final archive = ZipDecoder().decodeBytes(file.readAsBytesSync());
  final metadata =
      jsonDecode(utf8.decode(archive.find('metadata.json')!.content))
          as Map<String, dynamic>;
  return metadata['data'] as Map<String, dynamic>;
}

void main() {
  setUp(_restored.clear);

  test('the three kinds round trip through a backup archive', () async {
    final root = await Directory.systemTemp.createTemp('listening-backup-');
    addTearDown(() => root.delete(recursive: true));
    final container = _container();

    final listening = await exportListeningBackup(container.read);
    final file = await _write(
      root,
      radio: listening.radio,
      podcasts: listening.podcasts,
      audiobooks: listening.audiobooks,
    );
    final data = _dataOf(file);
    expect(data['radio'], _radio);
    expect(data['podcasts'], _podcasts);
    expect(data['audiobooks'], _audiobooks);

    final bundle = (await BackupService.parseFile(
      file.path,
      temporaryDirectory: root,
    ))!;
    addTearDown(bundle.cleanup);
    expect(bundle.hasListening, isTrue);
    expect(bundle.favoriteStationCount, 2);
    expect(bundle.followedShowCount, 1);
    expect(bundle.audiobookFolderCount, 3);

    expect(await restoreListeningBackup(container.read, bundle), isTrue);
    expect(_restored['radio'], _radio);
    expect(_restored['podcasts'], _podcasts);
    expect(_restored['audiobooks'], _audiobooks);
  });

  test('a backup without them leaves them as they are', () async {
    final root = await Directory.systemTemp.createTemp('listening-backup-');
    addTearDown(() => root.delete(recursive: true));
    final file = await _write(root);
    final data = _dataOf(file);
    expect(data.keys, isNot(contains('radio')));
    expect(data.keys, isNot(contains('podcasts')));
    expect(data.keys, isNot(contains('audiobooks')));

    final bundle = (await BackupService.parseFile(
      file.path,
      temporaryDirectory: root,
    ))!;
    addTearDown(bundle.cleanup);
    expect(bundle.hasSettings, isTrue);
    expect(bundle.hasListening, isFalse);
    expect(bundle.favoriteStationCount, 0);
    expect(bundle.followedShowCount, 0);
    expect(bundle.audiobookFolderCount, 0);

    expect(await restoreListeningBackup(_container().read, bundle), isFalse);
    expect(_restored, isEmpty);
  });

  test('a part of them restores alone, and damaged parts read as none', () {
    final bundle = BackupService.parse(
      jsonEncode({
        'magic': BackupService.magic,
        'format_version': 3,
        'data': {
          'podcasts': _podcasts,
          'radio': 'damaged',
          'audiobooks': [1, 2],
        },
      }),
    )!;
    expect(bundle.followedShowCount, 1);
    expect(bundle.radio, isEmpty);
    expect(bundle.audiobooks, isEmpty);
    expect(bundle.hasListening, isTrue);
  });

  test('only podcasts are restored when only they are in it', () async {
    final bundle = BackupService.parse(
      jsonEncode({
        'magic': BackupService.magic,
        'format_version': 3,
        'data': {'podcasts': _podcasts},
      }),
    )!;
    expect(await restoreListeningBackup(_container().read, bundle), isTrue);
    expect(_restored.keys, ['podcasts']);
  });
}
