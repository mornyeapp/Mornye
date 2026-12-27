import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:mornye/providers/music_player_provider.dart';
import 'package:mornye/services/playable_media.dart';
import 'package:mornye/services/song_bpm.dart';
import 'package:mornye/services/song_tempo_store.dart';

final songBpmStoreProvider = Provider<SongBpmStore>(
  (ref) => SongBpmStore.instance,
);

final songBpmMeterProvider = Provider<SongBpmMeter>((ref) {
  final meter = SongBpmMeter();
  ref.onDispose(meter.dispose);
  return meter;
});

/// The song playing on this device; null for anything else.
final _playingSongProvider = Provider.autoDispose<PlayableMedia?>((ref) {
  if (ref.watch(activeRemotePlaybackProvider) != null) return null;
  ref.watch(currentMediaItemProvider.select((state) => state.value?.id));
  final media = ref.watch(musicPlayerRuntimeProvider).handler?.currentMedia;
  return media != null && media.kind.isSong ? media : null;
});

/// The key the playing song's tapped tempo is kept under.
final playingSongBpmKeyProvider = Provider.autoDispose<String?>(
  (ref) => switch (ref.watch(_playingSongProvider)) {
    final song? => SongTempoStore.keyFor(song),
    null => null,
  },
);

/// The playing song's tempo from its tags or its sound, in whole beats a
/// minute. Null for a stream, a CUE track and a song without a steady beat.
final measuredSongBpmProvider = FutureProvider.autoDispose<int?>((ref) async {
  final song = ref.watch(_playingSongProvider);
  if (song == null) return null;
  final path = measurableSongPath(
    song.source,
    // Where the player opened it, such as a copy of a song from a server.
    opened: ref.watch(
      currentMediaItemProvider.select(
        (state) => state.value?.extras?['resolvedSource']?.toString().trim(),
      ),
    ),
  );
  if (path == null) return null;
  return ref
      .watch(songBpmMeterProvider)
      .bpmOf(
        path,
        duration: ref.read(currentMediaItemProvider).value?.duration,
      );
});

/// The playing song's tempo in whole beats a minute: the one the listener
/// tapped, else [measuredSongBpmProvider].
final playingSongBpmProvider = FutureProvider.autoDispose<int?>((ref) async {
  final key = ref.watch(playingSongBpmKeyProvider);
  if (key == null) return null;
  final measured = ref.watch(measuredSongBpmProvider.future);
  final store = ref.watch(songBpmStoreProvider);
  await store.load();
  if (!ref.mounted) return null;
  void changed() => ref.invalidateSelf();
  store.addListener(changed);
  ref.onDispose(() => store.removeListener(changed));
  return store.valueFor(key) ?? await measured;
});
