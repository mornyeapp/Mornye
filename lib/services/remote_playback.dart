import 'package:audio_service/audio_service.dart';
import 'package:mornye/services/playable_media.dart';

/// Another device playing in this one's place, such as a computer paired
/// through Mornye Link. While one is active, the player screens show what it
/// plays and their controls drive it; the local player stays paused.
///
/// Each stream starts with the current value, like the local player's
/// events, and the playback states keep coming while it plays so positions
/// move.
abstract interface class RemotePlayback {
  /// The device's name, shown as where the music plays.
  String get name;

  Stream<MediaItem?> get mediaItems;
  Stream<PlaybackState> get playbackStates;
  Stream<List<MediaItem>> get queues;

  /// Its volume, 0 to 1, which the player's volume slider sets.
  Stream<double> get volumes;
  Future<void> setVolume(double value);

  /// Songs on their way there before it can play them, or null while none
  /// travel.
  Stream<RemoteTransfer?> get transfers;

  Future<void> play();
  Future<void> pause();
  Future<void> seek(Duration position);
  Future<void> next();
  Future<void> previous();

  /// Plays entry [index] of the queue [queues] reports.
  Future<void> jumpTo(int index);

  /// Moves entry [from] of that queue to position [to].
  Future<void> moveQueueItem(int from, int to);

  /// Removes [item], an entry of that queue other than the current one.
  Future<void> removeQueueItem(MediaItem item);
  Future<void> setShuffle(bool enabled);
  Future<void> setRepeatMode(AudioServiceRepeatMode mode);

  /// Starts [items] there, from [initialIndex], as the local player would.
  Future<void> playAll(List<PlayableMedia> items, {int initialIndex = 0});

  /// Adds [items] there, after the current song when [playNext].
  Future<void> enqueue(List<PlayableMedia> items, {bool playNext = false});
}

/// A [RemotePlayback] whose queue edits can be refused or batched.
abstract interface class RemoteQueueEditing {
  /// Whether the device takes queue reorders and removals now, starting
  /// with the current answer.
  Stream<bool> get queueEditable;

  /// Removes [items], entries of the queue [RemotePlayback.queues] reports,
  /// in one change on the device.
  Future<void> removeQueueItems(List<MediaItem> items);

  /// Removes every entry after the current one, including those the queue
  /// shown here leaves out when the device takes that in one command.
  Future<void> clearUpcoming();
}

/// A song file being sent to a [RemotePlayback]: [sent] of [total] bytes.
class RemoteTransfer {
  const RemoteTransfer({required this.sent, required this.total});

  final int sent;
  final int total;

  /// The share sent, 0 to 1, or null while the size is unknown.
  double? get fraction => total > 0 ? (sent / total).clamp(0.0, 1.0) : null;
}
