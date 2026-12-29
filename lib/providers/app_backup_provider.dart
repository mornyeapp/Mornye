import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/misc.dart' show ProviderListenable;
import 'package:shared_preferences/shared_preferences.dart';
import 'package:mornye/models/home_pin.dart';
import 'package:mornye/models/look_kind.dart';
import 'package:mornye/providers/album_track_sort_provider.dart';
import 'package:mornye/providers/audiobook_provider.dart';
import 'package:mornye/providers/collection_track_sort_provider.dart';
import 'package:mornye/providers/equalizer_provider.dart';
import 'package:mornye/providers/extension_provider.dart';
import 'package:mornye/providers/home_pins_provider.dart';
import 'package:mornye/providers/library_collections_provider.dart';
import 'package:mornye/providers/lyrics_output_offset_provider.dart';
import 'package:mornye/providers/player_look_provider.dart';
import 'package:mornye/providers/playlist_order_provider.dart';
import 'package:mornye/providers/podcast_episode_sort_provider.dart';
import 'package:mornye/providers/podcast_provider.dart';
import 'package:mornye/providers/radio_provider.dart';
import 'package:mornye/providers/settings_provider.dart';
import 'package:mornye/providers/song_lyrics_offset_provider.dart';
import 'package:mornye/providers/theme_provider.dart';
import 'package:mornye/providers/user_profile_provider.dart';
import 'package:mornye/services/auto_backup.dart';
import 'package:mornye/services/backup_service.dart';
import 'package:mornye/services/history_database.dart';
import 'package:mornye/services/learning_backup.dart';
import 'package:mornye/services/look_pictures.dart';
import 'package:mornye/services/song_bpm.dart' show SongBpmStore;
import 'package:mornye/services/song_gain_store.dart';
import 'package:mornye/services/song_tempo_store.dart';
import 'package:mornye/widgets/desktop/desktop_commands.dart'
    show DesktopBindings, desktopBindings;

/// Reads a provider, as `WidgetRef.read` and `ProviderContainer.read` do.
typedef BackupProviderReader = T Function<T>(ProviderListenable<T> provider);

/// The live radio lists, followed shows and audiobook folders for a backup,
/// each under its own key of the backup's data.
Future<
  ({
    Map<String, dynamic> radio,
    Map<String, dynamic> podcasts,
    Map<String, dynamic> audiobooks,
  })
>
exportListeningBackup(BackupProviderReader read) async {
  final books = jsonDecode(
    await read(audiobooksProvider.notifier).exportJson(),
  );
  return (
    radio: await read(radioProvider.notifier).exportJson(),
    podcasts: Map<String, dynamic>.from(
      await read(podcastsProvider.notifier).exportJson(),
    ),
    audiobooks: books is Map
        ? Map<String, dynamic>.from(books)
        : <String, dynamic>{},
  );
}

/// Puts back what [exportListeningBackup] saved; a backup without a part
/// leaves that part as it is. Returns whether anything was restored.
Future<bool> restoreListeningBackup(
  BackupProviderReader read,
  BackupBundle bundle,
) async {
  var restored = false;
  if (bundle.radio.isNotEmpty) {
    await read(radioProvider.notifier).restoreFromBackup(bundle.radio);
    restored = true;
  }
  if (bundle.podcasts.isNotEmpty) {
    await read(podcastsProvider.notifier).restoreFromBackup(bundle.podcasts);
    restored = true;
  }
  if (bundle.audiobooks.isNotEmpty) {
    await read(
      audiobooksProvider.notifier,
    ).restoreFromBackup(bundle.audiobooks);
    restored = true;
  }
  return restored;
}

/// The theme's entry among a backup's choices.
const themeBackupKey = 'theme_settings';

/// The theme, Home pins, computer shortcuts, equalizer, lyrics timing, song
/// speeds and gains (with [settings]), the song orders of albums and
/// playlists and the order of the playlists (with [collections]) and the
/// episode orders of shows (with [listening]), as they are stored.
Future<Map<String, dynamic>> exportChoicesBackup({
  required bool settings,
  required bool collections,
  required bool listening,
}) async {
  final prefs = await SharedPreferences.getInstance();
  return {
    if (settings) ...{
      themeBackupKey: ?ThemeNotifier.exportStored(prefs),
      SongTempoStore.backupKey: ?await SongTempoStore.instance.exportJson(),
      SongGainStore.backupKey: ?await SongGainStore.instance.exportJson(),
      SongBpmStore.backupKey: ?await SongBpmStore.instance.exportJson(),
    },
    for (final key in [
      if (settings) ...[
        HomePinsNotifier.prefsKey,
        DesktopBindings.prefsKey,
        EqualizerController.storageKey,
        EqualizerController.outputsStorageKey,
        EqualizerController.headphonesStorageKey,
        kSongLyricsOffsetsKey,
        kLyricsOutputOffsetsKey,
        for (final kind in LookKind.values) kind.prefsKey,
      ],
      if (collections) ...[
        AlbumTrackChoices.prefsKey,
        CollectionTrackSorts.prefsKey,
        PlaylistOrderNotifier.prefsKey,
      ],
      if (listening) PodcastEpisodeSorts.prefsKey,
    ])
      key: ?prefs.getString(key),
  };
}

/// Check each preference before replacing the local copy. An empty list or
/// map is intentional, while a damaged entry leaves that preference alone.
bool _validChoice(String key, String saved) {
  final Object? value;
  try {
    value = jsonDecode(saved);
  } on FormatException {
    return false;
  }
  switch (key) {
    case HomePinsNotifier.prefsKey:
      return value is List &&
          value.every((entry) => HomePin.fromJson(entry) != null);
    case AlbumTrackChoices.prefsKey:
      final sorts = AlbumTrackSort.values.asNameMap();
      return value is Map &&
          value.values.every((entry) {
            if (entry is! Map || !sorts.containsKey(entry['sort'])) {
              return false;
            }
            final custom = entry['custom'];
            return custom == null ||
                (custom is List && custom.every((song) => song is String));
          });
    case CollectionTrackSorts.prefsKey:
      final sorts = CollectionTrackSort.values.asNameMap();
      return value is Map && value.values.every(sorts.containsKey);
    case PlaylistOrderNotifier.prefsKey:
      if (value is! Map) return false;
      final sort = value['sort'];
      final ids = value['ids'];
      return (sort == null ||
              PlaylistSort.values.asNameMap().containsKey(sort)) &&
          ids is List &&
          ids.every((id) => id is String);
    default:
      return false;
  }
}

/// Puts back what [exportChoicesBackup] saved, for the running app too. A
/// choice the backup does not hold stays as it is.
Future<void> restoreChoicesBackup(
  BackupProviderReader read,
  BackupBundle bundle,
) async {
  Future<void> restore(
    String key,
    Future<void> Function(String saved) apply,
  ) async {
    final saved = bundle.choices[key];
    if (saved is String && _validChoice(key, saved)) await apply(saved);
  }

  await restore(
    HomePinsNotifier.prefsKey,
    read(homePinsProvider.notifier).restoreFromBackup,
  );
  // A player finds its pictures as soon as it is there.
  await LookPictures.instance.restore(bundle.playerPictures);
  // These read their own format and leave a damaged entry out.
  final ownFormats = <String, Future<void> Function(String saved)>{
    DesktopBindings.prefsKey: desktopBindings.restoreFromBackup,
    themeBackupKey: (saved) =>
        read(themeProvider.notifier).restoreFromBackup(saved),
    EqualizerController.storageKey: (saved) =>
        read(equalizerProvider.notifier).restoreFromBackup(saved),
    EqualizerController.outputsStorageKey: (saved) =>
        read(equalizerProvider.notifier).restoreOutputsFromBackup(saved),
    EqualizerController.headphonesStorageKey: (saved) =>
        read(equalizerProvider.notifier).restoreHeadphonesFromBackup(saved),
    kSongLyricsOffsetsKey: (saved) => read(
      songLyricsOffsetsProvider.notifier,
    ).applySynced(decodeSongLyricsOffsets(saved)),
    kLyricsOutputOffsetsKey: (saved) =>
        read(lyricsOutputOffsetsProvider.notifier).restoreFromBackup(saved),
    SongTempoStore.backupKey: SongTempoStore.instance.restoreFromBackup,
    SongGainStore.backupKey: SongGainStore.instance.restoreFromBackup,
    SongBpmStore.backupKey: SongBpmStore.instance.restoreFromBackup,
    PodcastEpisodeSorts.prefsKey: (saved) =>
        read(podcastEpisodeSortsProvider.notifier).restoreFromBackup(saved),
    for (final kind in LookKind.values)
      kind.prefsKey: (saved) =>
          read(looksProviderOf(kind).notifier).restoreFromBackup(saved),
  };
  for (final MapEntry(:key, value: apply) in ownFormats.entries) {
    if (bundle.choices[key] case final String saved) await apply(saved);
  }
  await restore(
    AlbumTrackChoices.prefsKey,
    read(albumTrackChoicesProvider.notifier).restoreFromBackup,
  );
  await restore(
    CollectionTrackSorts.prefsKey,
    read(collectionTrackSortsProvider.notifier).restoreFromBackup,
  );
  await restore(
    PlaylistOrderNotifier.prefsKey,
    read(playlistOrderProvider.notifier).restoreFromBackup,
  );
}

/// The categories a backup holds. The defaults are the manual backup's
/// starting choice, which automatic backups also use.
class BackupSelection {
  const BackupSelection({
    this.settings = true,
    this.history = true,
    this.collections = true,
    this.extensions = true,
    this.secrets = false,
    this.listening = true,
    this.learning = true,
  });

  /// Settings and the profile.
  final bool settings;
  final bool history;
  final bool collections;
  final bool extensions;

  /// Extension credentials; only with [extensions].
  final bool secrets;
  final bool listening;
  final bool learning;
}

/// The files of the pictures on people's own players and lock screens, by
/// their ids. The ones in use come first, in case not all of them fit.
Future<Map<String, String>> exportPlayerPictures(BackupProviderReader read) =>
    LookPictures.instance.files(
      first: {
        for (final kind in LookKind.values)
          for (final look in read(looksProviderOf(kind)).all) ...look.pictures,
      },
    );

/// Writes a backup of [selection] to [outputDirectory] (the app's backups
/// folder when null) and returns the file.
Future<File> writeAppBackup(
  BackupProviderReader read,
  BackupSelection selection, {
  Directory? outputDirectory,
}) async {
  final settings = selection.settings ? read(settingsProvider).toJson() : null;
  String? collectionsJson;
  var covers = <String, Map<String, String>>{};
  if (selection.collections) {
    final notifier = read(libraryCollectionsProvider.notifier);
    collectionsJson = await notifier.exportCollectionsJson();
    covers = await notifier.exportPlaylistCoverFiles();
  }
  final extensions = selection.extensions
      ? await read(
          extensionProvider.notifier,
        ).exportBackup(includeSecrets: selection.secrets)
      : <String, dynamic>{};
  final listening = selection.listening
      ? await exportListeningBackup(read)
      : null;

  return BackupService.writeBackupArchive(
    settings: settings,
    profile: selection.settings ? await read(userProfileProvider.future) : null,
    includeHistory: selection.history,
    loadHistoryPage: (limit, offset) =>
        HistoryDatabase.instance.getAll(limit: limit, offset: offset),
    collections: const {},
    collectionsJson: collectionsJson,
    playlistCoverFiles: covers,
    extensions: extensions,
    radio: listening?.radio ?? const {},
    podcasts: listening?.podcasts ?? const {},
    audiobooks: listening?.audiobooks ?? const {},
    choices: await exportChoicesBackup(
      settings: selection.settings,
      collections: selection.collections,
      listening: selection.listening,
    ),
    playerPictures: selection.settings
        ? await exportPlayerPictures(read)
        : const {},
    writeLearning: selection.learning ? writeLearningBackup : null,
    outputDirectory: outputDirectory,
  );
}

const _lastSuccessKey = 'auto_backup_last_success';
const _lastAttemptKey = 'auto_backup_last_attempt';
const _errorKey = 'auto_backup_last_error';

/// The last automatic backup's time or error, kept on this device only.
class AutoBackupStatusNotifier extends Notifier<AutoBackupStatus> {
  @override
  AutoBackupStatus build() {
    unawaited(load().then((_) {}, onError: (Object _) {}));
    return const AutoBackupStatus();
  }

  /// Reads the stored status; a run in progress stays marked.
  Future<AutoBackupStatus> load() async {
    final prefs = await SharedPreferences.getInstance();
    DateTime? time(String key) => DateTime.tryParse(prefs.getString(key) ?? '');
    final loaded = AutoBackupStatus(
      lastSuccess: time(_lastSuccessKey),
      lastAttempt: time(_lastAttemptKey),
      error: prefs.getString(_errorKey),
      running: state.running,
    );
    state = loaded;
    return loaded;
  }

  Future<void> save(AutoBackupStatus status) async {
    state = status;
    final prefs = await SharedPreferences.getInstance();
    Future<void> put(String key, String? value) =>
        value == null ? prefs.remove(key) : prefs.setString(key, value);
    await put(_lastSuccessKey, status.lastSuccess?.toIso8601String());
    await put(_lastAttemptKey, status.lastAttempt?.toIso8601String());
    await put(_errorKey, status.error);
  }
}

final autoBackupStatusProvider =
    NotifierProvider<AutoBackupStatusNotifier, AutoBackupStatus>(
      AutoBackupStatusNotifier.new,
    );

/// Saves automatic backups when due. The shell calls `check()` after
/// startup and on returning to the foreground.
final autoBackupRunnerProvider = Provider<AutoBackupRunner>((ref) {
  final status = ref.read(autoBackupStatusProvider.notifier);
  return AutoBackupRunner(
    settings: () {
      final settings = ref.read(settingsProvider);
      return (
        enabled: settings.autoBackupEnabled,
        frequency: settings.autoBackupFrequency,
        folder: settings.autoBackupFolder,
        bookmark: settings.autoBackupFolderBookmark,
      );
    },
    writeBackup: (output) async {
      // Before startup finishes, an unready store would list no extensions.
      try {
        await ref.read(extensionProvider.notifier).ensureInitialized();
      } catch (_) {}
      return writeAppBackup(
        ref.read,
        const BackupSelection(),
        outputDirectory: output,
      );
    },
    loadStatus: status.load,
    saveStatus: status.save,
  );
});
