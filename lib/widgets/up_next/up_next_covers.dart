import 'dart:async';
import 'dart:io';
import 'dart:ui' as ui;

import 'package:audio_service/audio_service.dart' show MediaItem;
import 'package:flutter/widgets.dart';
import 'package:mornye/services/cover_store.dart';
import 'package:mornye/services/downloaded_embedded_cover_resolver.dart';
import 'package:mornye/services/media_kind.dart';
import 'package:mornye/services/track_artwork_folder.dart';
import 'package:mornye/widgets/cached_cover_image.dart';

/// The covers of the queue as pictures a painter can draw, found the way the
/// queue's rows find them. Only those drawn lately are kept.
class UpNextCovers {
  UpNextCovers(this.changed) {
    TrackArtworkFolder.instance.addListener(_forget);
    DownloadedEmbeddedCoverResolver.previewsCleared.addListener(_forget);
  }

  /// Runs when a picture that was asked for can be drawn.
  final VoidCallback changed;

  static const _most = 40;

  final _covers = <(String, int), _Cover>{};
  final _fetched = <String>{};
  bool _disposed = false;

  /// [item]'s cover at [width] pixels; null while it loads or without one.
  ui.Image? of(MediaItem item, int width) {
    final key = ('${item.id}\n${item.artUri}', width);
    final cover = _covers.remove(key) ?? _Cover(changed);
    _covers[key] = cover;
    _look(cover, item, width);
    while (_covers.length > _most) {
      _covers.remove(_covers.keys.first)!.dispose();
    }
    return cover.picture;
  }

  void _look(_Cover cover, MediaItem item, int width) {
    if (cover.settled) return;
    final provider = _provider(cover, item, width);
    if (provider != null) cover.show(provider);
  }

  ImageProvider? _provider(_Cover cover, MediaItem item, int width) {
    final extras = item.extras;
    final file = _localSource(item);
    if (mediaKindOf(item).isSong) {
      final source = (extras?['originSource'] ?? extras?['source'] ?? item.id)
          .toString();
      final (title, artist, album) = (
        item.title,
        item.artist ?? '',
        item.album ?? '',
      );
      final folder = TrackArtworkFolder.instance;
      if (folder.ready(source, title, artist, album) case final own?) {
        return ResizeImage.resizeIfNeeded(
          width,
          null,
          FileImage(File(own.poster)),
        );
      }
      if (!cover.asked) {
        cover.asked = true;
        unawaited(
          folder
              .resolve(source, title, artist, album)
              ?.then((own) => own == null ? null : _again(cover)),
        );
      }
    }
    final artwork = cover.failed
        ? null
        : item.artUri?.toString() ?? extras?['artworkRef']?.toString();
    if (coverImageProvider(artwork, cacheWidth: width) case final image?) {
      return image;
    }
    if (artwork != null && CoverStore.fetches(artwork)) {
      if (_fetched.add(artwork)) {
        unawaited(
          CoverStore.instance.file(artwork).then((path) {
            if (path != null) _again(cover);
          }),
        );
      }
      return null;
    }
    if (file == null) return null;
    return coverImageProvider(
      DownloadedEmbeddedCoverResolver.resolve(
        file,
        onChanged: () => _again(cover),
      ),
      cacheWidth: width,
    );
  }

  static String? _localSource(MediaItem item) {
    var source = item.extras?['source']?.toString() ?? item.id;
    if (source.startsWith('file://')) {
      try {
        source = Uri.parse(source).toFilePath();
      } on FormatException {
        return null;
      } on UnsupportedError {
        return null;
      }
    }
    return DownloadedEmbeddedCoverResolver.isLocalSource(source)
        ? source
        : null;
  }

  void _again(_Cover cover) {
    if (_disposed) return;
    cover.settled = false;
    changed();
  }

  void _forget() {
    if (_disposed) return;
    for (final cover in _covers.values) {
      cover
        ..settled = false
        ..asked = false
        ..failed = false;
    }
    changed();
  }

  void dispose() {
    _disposed = true;
    TrackArtworkFolder.instance.removeListener(_forget);
    DownloadedEmbeddedCoverResolver.previewsCleared.removeListener(_forget);
    for (final cover in _covers.values) {
      cover.dispose();
    }
    _covers.clear();
  }
}

class _Cover {
  _Cover(this._changed);

  final VoidCallback _changed;
  ImageProvider? _provider;
  ImageStream? _stream;
  ImageInfo? _info;
  bool _disposed = false;

  /// Whether nothing more is to be looked up for it.
  bool settled = false;
  bool asked = false;

  /// The stored cover could not be read: the song's own artwork is next.
  bool failed = false;

  ui.Image? get picture => _info?.image;

  late final _listener = ImageStreamListener(
    (info, atOnce) {
      _info?.dispose();
      _info = info;
      // One already decoded is drawn by the painter that asks for it.
      if (!_disposed && !atOnce) _changed();
    },
    onError: (_, _) {
      if (_disposed || failed) return;
      failed = true;
      settled = false;
      _changed();
    },
  );

  void show(ImageProvider provider) {
    settled = true;
    if (provider == _provider) return;
    _provider = provider;
    _stream?.removeListener(_listener);
    _stream = provider.resolve(ImageConfiguration.empty)
      ..addListener(_listener);
  }

  void dispose() {
    _disposed = true;
    _stream?.removeListener(_listener);
    _info?.dispose();
    _info = null;
  }
}
