import 'dart:math' as math;

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:mornye/providers/audiobook_provider.dart';
import 'package:mornye/providers/music_player_provider.dart';
import 'package:mornye/providers/podcast_provider.dart';
import 'package:mornye/providers/settings_provider.dart';
import 'package:mornye/services/media_chapters.dart';
import 'package:mornye/widgets/player_kinds/player_kind_state.dart';

/// The speed a show or book keeps for itself, or null for the app's.
final _keptSpeedProvider = FutureProvider.autoDispose.family<double?, String>((
  ref,
  collectionId,
) async {
  final store = ref.watch(
    collectionId.startsWith('book:')
        ? audiobookProgressStoreProvider
        : podcastProgressStoreProvider,
  );
  void changed() {
    final change = store.lastChange;
    if (change == null || !change.speedChanged) return;
    final other = change.collectionId;
    if (other == null || other == collectionId) ref.invalidateSelf();
  }

  store.revision.addListener(changed);
  ref.onDispose(() => store.revision.removeListener(changed));
  try {
    return await store.speedFor(collectionId);
  } catch (_) {
    // The app's speed will do.
    return null;
  }
});

/// The speed show or book [collectionId] plays at, whether or not it plays.
final spokenSpeedProvider = Provider.autoDispose.family<double, String>((
  ref,
  collectionId,
) {
  final app = ref.watch(settingsProvider.select((s) => s.playbackSpeed));
  final speed = ref.watch(_keptSpeedProvider(collectionId)).value ?? app;
  return speed > 0 ? speed : 1;
});

/// Keeps [speed] for show or book [collectionId], or the app's when null.
Future<void> setSpokenSpeed(
  WidgetRef ref,
  String collectionId,
  double? speed,
) async {
  final now = ref.read(currentMediaItemProvider).value;
  if (now != null &&
      mediaKindOf(now).isSpoken &&
      mediaCollectionOf(now) == collectionId) {
    await ref.read(musicPlayerControllerProvider).setCollectionSpeed(speed);
    return;
  }
  await ref
      .read(
        collectionId.startsWith('book:')
            ? audiobookProgressStoreProvider
            : podcastProgressStoreProvider,
      )
      .setSpeed(collectionId, speed);
}

/// What the player in a row counts: the chapter of a book's file that has
/// them, else the whole episode or file.
typedef SpokenWindow = ({Duration from, Duration to, int chapter});

final spokenWindowProvider = Provider.autoDispose<SpokenWindow?>((ref) {
  final (kind, length) = ref.watch(
    currentMediaItemProvider.select(
      (item) => (mediaKindOf(item.value), item.value?.duration),
    ),
  );
  if (!kind.isSpoken) return null;
  final end = length ?? Duration.zero;
  if (kind == MediaKind.book) {
    final index = ref.watch(playerChapterIndexProvider);
    if (index >= 0) {
      final chapters = ref.watch(playerChaptersProvider);
      final from = chapters[index].start;
      final to = MediaChapters.endOf(chapters, index) ?? end;
      if (to > from) return (from: from, to: to, chapter: index);
    }
  }
  return end > Duration.zero
      ? (from: Duration.zero, to: end, chapter: -1)
      : null;
});

/// How long [spokenWindowProvider] still takes at the speed it plays, in
/// whole minutes; null without a length.
final spokenLeftProvider = Provider.autoDispose<Duration?>((ref) {
  final window = ref.watch(spokenWindowProvider);
  if (window == null) return null;
  final position = ref.watch(
    playbackPositionProvider.select((position) => position.inSeconds),
  );
  return spokenMinutes(
    window.to - Duration(seconds: position),
    ref.watch(playerSpokenSpeedProvider),
  );
});

/// How long [left] takes at [speed], in whole minutes and at least one.
Duration spokenMinutes(Duration left, double speed) => Duration(
  minutes: math.max(1, (left.inSeconds / (speed > 0 ? speed : 1) / 60).round()),
);
