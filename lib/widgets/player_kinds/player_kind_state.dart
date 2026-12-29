import 'dart:async' show Timer;

import 'package:audio_service/audio_service.dart' show MediaItem;
import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart' show BuildContext;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:mornye/l10n/l10n.dart';
import 'package:mornye/providers/music_player_provider.dart';
import 'package:mornye/providers/radio_provider.dart';
import 'package:mornye/services/radio/radio_genres.dart';
import 'package:mornye/providers/settings_provider.dart';
import 'package:mornye/services/media_chapters.dart';
import 'package:mornye/services/media_kind.dart';
import 'package:mornye/services/music_player_service.dart';

export 'package:mornye/services/media_chapters.dart' show MediaChapter;
export 'package:mornye/services/media_kind.dart';
export 'package:mornye/services/music_player_service.dart'
    show SleepTimerMode, SongTempo;

/// The kind of the item the player screens show.
final playerMediaKindProvider = Provider<MediaKind>(
  (ref) => ref.watch(
    currentMediaItemProvider.select((state) => mediaKindOf(state.value)),
  ),
);

/// [select]'s value on this device's player, followed while it changes.
/// Another device playing in this one's place reports none of these.
T _handlerValue<T>(
  Ref ref,
  ValueListenable<T> Function(MusicPlayerHandler handler) select,
  T fallback,
) {
  if (ref.watch(activeRemotePlaybackProvider) != null) return fallback;
  // The handler exists once an item is current; it starts no stream of its
  // own for these values.
  ref.watch(currentMediaItemProvider.select((state) => state.value?.id));
  final handler = ref.watch(musicPlayerRuntimeProvider).handler;
  if (handler == null) return fallback;
  final listenable = select(handler);
  void changed() => ref.invalidateSelf();
  listenable.addListener(changed);
  ref.onDispose(() => listenable.removeListener(changed));
  return listenable.value;
}

/// The chapters of the playing episode or audiobook file; empty without.
final playerChaptersProvider = Provider<List<MediaChapter>>(
  (ref) => _handlerValue(
    ref,
    (handler) => handler.currentChapters,
    const <MediaChapter>[],
  ),
);

/// The index of the chapter playing now, or -1 without chapters or before
/// the first. Position ticks rebuild only what watches this when it moves.
final playerChapterIndexProvider = Provider<int>((ref) {
  final chapters = ref.watch(playerChaptersProvider);
  if (chapters.isEmpty) return -1;
  return MediaChapters.indexAt(chapters, ref.watch(playbackPositionProvider));
});

/// The speed kept for the playing show or book, or null when it plays at
/// the app's speed.
final playerCollectionSpeedProvider = Provider<double?>(
  (ref) => _handlerValue(ref, (handler) => handler.collectionSpeed, null),
);

/// The speed and pitch kept for the playing song, or null when it plays at
/// the app's.
final playerSongTempoProvider = Provider<SongTempo?>(
  (ref) => _handlerValue(ref, (handler) => handler.songTempo, null),
);

/// The speed, Keep pitch and pitch the playing song plays at: its own, else
/// the app's settings.
final playerSongEffectiveTempoProvider = Provider<SongTempo>(
  (ref) =>
      ref.watch(playerSongTempoProvider) ??
      ref.watch(settingsProvider.select(SongTempo.of)),
);

/// The gain in dB kept for the playing song, show or book, or null when it
/// plays at the app's.
final playerOwnGainProvider = Provider<double?>(
  (ref) => _handlerValue(ref, (handler) => handler.ownGain, null),
);

/// The speed a spoken item plays at: its show's or book's, else the app's.
final playerSpokenSpeedProvider = Provider<double>(
  (ref) =>
      ref.watch(playerCollectionSpeedProvider) ??
      ref.watch(settingsProvider.select((s) => s.playbackSpeed)),
);

/// How the sleep timer will stop playback.
final playerSleepModeProvider = Provider<SleepTimerMode>(
  (ref) => _handlerValue(
    ref,
    (handler) => handler.sleepTimerMode,
    SleepTimerMode.off,
  ),
);

/// When a timed sleep timer pauses playback; null without one.
final playerSleepEndProvider = Provider<DateTime?>(
  (ref) => _handlerValue(ref, (handler) => handler.sleepTimerEnd, null),
);

/// What is left until [end], counted up to whole minutes and, in the last
/// one, to whole seconds.
Duration sleepTimerLeft(DateTime end) {
  final left = end.difference(DateTime.now());
  if (left <= Duration.zero) return Duration.zero;
  final unit = _sleepUnit(left);
  return unit * (left.inMicroseconds / unit.inMicroseconds).ceil();
}

Duration _sleepUnit(Duration left) => left > const Duration(minutes: 1)
    ? const Duration(minutes: 1)
    : const Duration(seconds: 1);

/// [sleepTimerLeft] of a timed sleep timer; null without one. Wakes only
/// when that changes: once a minute, then every second of the last one.
final playerSleepLeftProvider = Provider.autoDispose<Duration?>((ref) {
  final end = ref.watch(playerSleepEndProvider);
  if (end == null) return null;
  final shown = sleepTimerLeft(end);
  if (shown > Duration.zero) {
    final next = shown - _sleepUnit(shown);
    final timer = Timer(
      end.difference(DateTime.now()) - next + const Duration(milliseconds: 5),
      ref.invalidateSelf,
    );
    ref.onDispose(timer.cancel);
  }
  return shown;
});

/// The time left of what an end-of-item or end-of-chapter sleep timer waits
/// for, and its whole length; null for any other timer. It follows whole
/// seconds of the position.
final playerSleepRestProvider =
    Provider.autoDispose<({Duration left, Duration total})?>((ref) {
      final mode = ref.watch(playerSleepModeProvider);
      if (mode == SleepTimerMode.off || mode == SleepTimerMode.timed) {
        return null;
      }
      final length = ref.watch(
        currentMediaItemProvider.select((state) => state.value?.duration),
      );
      var from = Duration.zero;
      var to = length ?? Duration.zero;
      if (mode == SleepTimerMode.endOfChapter) {
        final chapters = ref.watch(playerChaptersProvider);
        final index = ref.watch(playerChapterIndexProvider);
        if (index >= 0) {
          from = chapters[index].start;
          to = MediaChapters.endOf(chapters, index) ?? to;
        }
      }
      if (to <= from) return null;
      final position = Duration(
        seconds: ref.watch(
          playbackPositionProvider.select((position) => position.inSeconds),
        ),
      );
      final left = to - position;
      final total = to - from;
      return (
        left: left < Duration.zero
            ? Duration.zero
            : left > total
            ? total
            : left,
        total: total,
      );
    });

/// Whether the sleep timer is what paused playback, until it plays again.
final playerPausedBySleepProvider = Provider<bool>(
  (ref) => _handlerValue(ref, (handler) => handler.pausedBySleepTimer, false),
);

/// A saved or recently played station, by its id.
final playerStationProvider = Provider.family<RadioStation?, String>(
  (ref, id) => ref.watch(radioProvider.select((s) => s.stationById(id))),
);

/// Whether the station [id] is one of the listener's stations.
final playerStationFavoriteProvider = Provider.family<bool, String>(
  (ref, id) => ref.watch(radioProvider.select((s) => s.isFavorite(id))),
);

/// Which file of the book plays, when the queue is that one book's files.
final playerBookPartProvider = Provider<({int part, int count})?>((ref) {
  final item = ref.watch(
    currentMediaItemProvider.select(
      (state) => (
        kind: mediaKindOf(state.value),
        book: mediaCollectionOf(state.value),
      ),
    ),
  );
  if (item.kind != MediaKind.book || item.book == null) return null;
  final queue = ref.watch(playQueueProvider).value ?? const <MediaItem>[];
  final index = ref.watch(currentQueueIndexProvider);
  if (queue.length < 2 || index < 0 || index >= queue.length) return null;
  for (final entry in queue) {
    if (mediaKindOf(entry) != MediaKind.book ||
        mediaCollectionOf(entry) != item.book) {
      return null;
    }
  }
  return (part: index + 1, count: queue.length);
});

/// The second line of [item]'s row in Up Next: a song's artist; a
/// station's description (what is on air changes too often for a list);
/// an episode's show or a book part's author, with its length.
String playerQueueSubtitle(
  AppLocalizations l10n,
  WidgetRef ref,
  MediaItem item,
) {
  final kind = mediaKindOf(item);
  if (kind.isSong) return item.artist ?? '';
  if (kind.isLive) {
    final station = ref.read(
      playerStationProvider(mediaCollectionOf(item) ?? item.id),
    );
    final description = station == null ? '' : stationDescription(station);
    return description.isNotEmpty ? description : l10n.playerLiveRadio;
  }
  final length = item.duration;
  return [
    item.artist ?? '',
    if (length != null && length > Duration.zero)
      formatPlayerClock(length.inSeconds),
  ].where((part) => part.trim().isNotEmpty).join(' · ');
}

/// "m:ss", or "h:mm:ss" from an hour, as long episodes and books run.
String formatPlayerClock(num seconds) {
  final total = seconds.round().clamp(0, 1 << 31);
  final hours = total ~/ 3600;
  final minutes = total ~/ 60 % 60;
  final secs = (total % 60).toString().padLeft(2, '0');
  if (hours == 0) return '${total ~/ 60}:$secs';
  return '$hours:${minutes.toString().padLeft(2, '0')}:$secs';
}

/// A station's own description: its first genres and its country.
String stationDescription(RadioStation station) {
  String capital(String tag) =>
      tag.isEmpty ? tag : tag[0].toUpperCase() + tag.substring(1);
  final genres = radioStationGenres(station).take(2).map(capital).join(', ');
  return [
    genres,
    station.country,
  ].where((part) => part.trim().isNotEmpty).join(' · ');
}

/// What is on air on station [item], from the live title the player reads
/// from the stream; null when nothing is announced.
String? stationOnAir(MediaItem item) {
  final live = item.extras?['liveTitle'];
  if (live is String && live.trim().isNotEmpty) return live.trim();
  final artist = item.artist?.trim() ?? '';
  return artist.isEmpty ? null : artist;
}

/// The line under [item]'s title: a song's or episode's artist, a book's
/// author, or for a station what is on air, else its description. Outside a
/// build, [listen] false reads the station once.
String playerSubtitle(
  BuildContext context,
  WidgetRef ref,
  MediaItem item, {
  bool listen = true,
}) {
  if (!mediaKindOf(item).isLive) return item.artist ?? '';
  final onAir = stationOnAir(item);
  if (onAir != null) return onAir;
  final id = mediaCollectionOf(item) ?? item.id;
  final station = listen
      ? ref.watch(playerStationProvider(id))
      : ref.read(playerStationProvider(id));
  final description = station == null ? '' : stationDescription(station);
  return description.isNotEmpty ? description : context.l10n.playerLiveRadio;
}
