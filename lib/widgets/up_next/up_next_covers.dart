import 'dart:async';
import 'dart:io';
import 'dart:ui' as ui;

import 'package:audio_service/audio_service.dart' show MediaItem;
import 'package:flutter/scheduler.dart' show SchedulerBinding;
import 'package:flutter/widgets.dart';
import 'package:mornye/services/cover_store.dart';
import 'package:mornye/services/downloaded_embedded_cover_resolver.dart';
import 'package:mornye/services/media_kind.dart';
import 'package:mornye/services/track_artwork_folder.dart';
import 'package:mornye/widgets/cached_cover_image.dart';
import 'package:mornye/widgets/cover_poster.dart';

/// A cover to draw, and how much of it a painter shows: one that comes
/// after its row fades in over the note there.
typedef UpNextPicture = ({ui.Image image, double shown});

/// The covers of the queue as pictures a painter can draw, found the way the
/// queue's rows find them. Only those drawn lately are kept.
class UpNextCovers {
  UpNextCovers(this.changed) {
    TrackArtworkFolder.instance.addListener(_forget);
    DownloadedEmbeddedCoverResolver.previewsCleared.addListener(_forget);
  }

  /// Runs when a picture that was asked for can be drawn.
  final VoidCallback changed;

  /// A covered queue and reduced motion both finish any pending fade.
  bool _still = false;
  bool get still => _still;

  set still(bool value) {
    _still = value;
    if (!value || _fading.isEmpty) return;
    for (final cover in _fading) {
      cover.shown = 1;
    }
    _fading.clear();
    _stop();
  }

  static const _most = 40;
  static const _fade = Duration(milliseconds: 160);

  final _covers = <(String, int), _Cover>{};
  final _fetched = <String>{};
  final _fading = <_Cover>[];
  int? _frame;
  bool _disposed = false;

  static (String, int) _keyOf(MediaItem item, int width) =>
      ('${item.id}\n${item.artUri}', width);

  /// [item]'s cover at [width] pixels; null while it loads or without one.
  UpNextPicture? of(MediaItem item, int width) {
    final key = _keyOf(item, width);
    final cover = _covers.remove(key) ?? _Cover(key.$1, changed, _arrived);
    _covers[key] = cover;
    _look(cover, item, width);
    while (_covers.length > _most) {
      final oldest = _covers.remove(_covers.keys.first)!;
      if (_fading.remove(oldest) && _fading.isEmpty) _stop();
      oldest.dispose();
    }
    return cover.picture;
  }

  /// As [of], but never asks for a cover that nobody asked for yet.
  UpNextPicture? known(MediaItem item, int width) =>
      _covers[_keyOf(item, width)]?.picture;

  void _arrived(_Cover cover) {
    if (!still) {
      // The player's and row's sizes show the same picture. A sharper
      // decode takes over the existing fade instead of revealing the note.
      cover.shown = 0;
      for (final other in _covers.values) {
        if (identical(other, cover) ||
            other.source != cover.source ||
            other._info == null) {
          continue;
        }
        cover.shown = other.shown;
        cover.since = other.since;
        break;
      }
      if (cover.shown < 1) {
        _fading.add(cover);
        if (_fading.length == 1) _step();
      }
    }
    changed();
  }

  void _stop() {
    if (_frame case final id?) {
      SchedulerBinding.instance.cancelFrameCallbackWithId(id);
    }
    _frame = null;
  }

  void _step() {
    _frame = SchedulerBinding.instance.scheduleFrameCallback((now) {
      _frame = null;
      if (_disposed) return;
      _fading.removeWhere((cover) {
        final since = cover.since ??= now;
        cover.shown = ((now - since).inMicroseconds / _fade.inMicroseconds)
            .clamp(0.0, 1.0);
        return cover.shown == 1;
      });
      changed();
      if (_fading.isNotEmpty) _step();
    });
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
        width: width,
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
    _stop();
    _fading.clear();
    TrackArtworkFolder.instance.removeListener(_forget);
    DownloadedEmbeddedCoverResolver.previewsCleared.removeListener(_forget);
    for (final cover in _covers.values) {
      cover.dispose();
    }
    _covers.clear();
  }
}

class _Cover {
  _Cover(this.source, this._changed, this._arrived);

  final String source;
  final VoidCallback _changed;
  final void Function(_Cover) _arrived;
  CoverPoster? _poster;
  ImageInfo? _info;

  /// Whether nothing more is to be looked up for it.
  bool settled = false;
  bool asked = false;

  /// The stored cover could not be read: the song's own artwork is next.
  bool failed = false;

  /// How far a cover that came late has faded in, and since when.
  double shown = 1;
  Duration? since;

  UpNextPicture? get picture => switch (_info?.image) {
    final image? => (image: image, shown: shown),
    null => null,
  };

  void show(ImageProvider provider) {
    settled = true;
    if (provider == _poster?.provider) return;
    _poster?.dispose();
    final poster = _poster = CoverPoster(
      provider,
      onImage: (info, atOnce) {
        final first = _info == null;
        _info?.dispose();
        _info = info;
        // A memory hit is drawn by the painter that asks for it.
        if (atOnce) return;
        first ? _arrived(this) : _changed();
      },
      onError: () {
        if (failed) return;
        failed = true;
        settled = false;
        _changed();
      },
    );
    poster.listen();
  }

  void dispose() {
    _poster?.dispose();
    _info?.dispose();
    _info = null;
  }
}
