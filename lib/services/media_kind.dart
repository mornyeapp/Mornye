import 'package:audio_service/audio_service.dart' show MediaItem;

/// What a queue item is. Only a [song] takes part in music features:
/// listening statistics, scrobbling, AutoMix, Autoplay and lyrics search.
enum MediaKind {
  song,

  /// An endless station stream: no duration and no seeking.
  radio,

  /// One podcast episode.
  episode,

  /// One file of an audiobook.
  book;

  bool get isSong => this == song;
  bool get isLive => this == radio;

  /// A long spoken item: it resumes where it stopped and skips by seconds.
  bool get isSpoken => this == episode || this == book;

  static MediaKind parse(Object? name) {
    for (final kind in values) {
      if (kind.name == name) return kind;
    }
    return song;
  }
}

/// The kind a system media [item] carries in its extras.
MediaKind mediaKindOf(MediaItem? item) =>
    MediaKind.parse(item?.extras?['kind']);

/// The station, show or book a system media [item] belongs to.
String? mediaCollectionOf(MediaItem? item) {
  final id = item?.extras?['collectionId'];
  return id is String && id.isNotEmpty ? id : null;
}
