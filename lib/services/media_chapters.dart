import 'package:flutter/foundation.dart';
import 'package:mornye/services/media_kind.dart';
import 'package:mornye/services/playable_media.dart';

/// One chapter inside a queue item.
@immutable
class MediaChapter {
  const MediaChapter({
    required this.title,
    required this.start,
    this.end,
    this.artUri,
    this.link,
  });

  final String title;
  final Duration start;

  /// Where the chapter ends; null runs to the next chapter or the end.
  final Duration? end;
  final String? artUri;
  final String? link;
}

typedef MediaChapterLoader =
    Future<List<MediaChapter>> Function(PlayableMedia media);

/// The chapters of queue items. Each kind registers how its own are read.
class MediaChapters {
  MediaChapters();

  static final instance = MediaChapters();

  static const _kept = 8;
  final _loaders = <MediaKind, MediaChapterLoader>{};
  final _loaded = <String, Future<List<MediaChapter>>>{};

  void register(MediaKind kind, MediaChapterLoader loader) {
    _loaders[kind] = loader;
    _loaded.clear();
  }

  /// The chapters of [media] in order; empty when it has none.
  Future<List<MediaChapter>> of(PlayableMedia media) {
    final loader = _loaders[media.kind];
    if (loader == null) return Future.value(const []);
    final cached = _loaded.remove(media.id);
    final chapters = cached ?? _load(loader, media);
    _loaded[media.id] = chapters;
    while (_loaded.length > _kept) {
      _loaded.remove(_loaded.keys.first);
    }
    return chapters;
  }

  /// Forgets what was read for [mediaId], as after its file changed.
  void forget(String mediaId) => _loaded.remove(mediaId);

  Future<List<MediaChapter>> _load(
    MediaChapterLoader loader,
    PlayableMedia media,
  ) async {
    try {
      final chapters = [...await loader(media)]
        ..sort((a, b) => a.start.compareTo(b.start));
      return List.unmodifiable(chapters);
    } on Object {
      _loaded.remove(media.id);
      return const [];
    }
  }

  /// The chapter playing at [position], or -1 before the first.
  static int indexAt(List<MediaChapter> chapters, Duration position) {
    var index = -1;
    for (var i = 0; i < chapters.length; i++) {
      if (chapters[i].start > position) break;
      index = i;
    }
    return index;
  }

  /// Where the chapter at [index] ends: its own end, else the next start.
  static Duration? endOf(List<MediaChapter> chapters, int index) {
    if (index < 0 || index >= chapters.length) return null;
    return chapters[index].end ??
        (index + 1 < chapters.length ? chapters[index + 1].start : null);
  }
}
