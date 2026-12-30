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

typedef _CoverSource = ({String id, String? artwork, String? file});

class _CoverLayer extends ChangeNotifier {
  final visible = <_Cover>{};

  void refresh() => notifyListeners();

  @override
  void dispose() {
    visible.clear();
    super.dispose();
  }
}

/// The covers of the queue as pictures a painter can draw, found the way the
/// queue's rows find them. Only those drawn lately are kept.
class UpNextCovers {
  UpNextCovers() {
    TrackArtworkFolder.instance.addListener(_forget);
    DownloadedEmbeddedCoverResolver.previewsCleared.addListener(_forget);
  }

  // Either painter can run without the other. Keep the covers from the
  // other layer's last paint, including a song crossing between the two.
  final _back = _CoverLayer();
  final _front = _CoverLayer();
  late _CoverLayer _drawing = _back;

  Listenable get back => _back;
  Listenable get front => _front;

  void beginPaint({required bool front}) {
    _drawing = front ? _front : _back;
    _drawing.visible.clear();
  }

  void _changed(_Cover cover) {
    if (_disposed) return;
    if (_back.visible.contains(cover)) _back.refresh();
    if (_front.visible.contains(cover)) _front.refresh();
  }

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

  final _covers = <(_CoverSource, int), _Cover>{};
  final _fading = <_Cover>[];
  int? _frame;
  bool _disposed = false;

  // Queue updates can add a cover to the same song without an artUri.
  // Each width of a picture shares its fade with that picture alone.
  static (_CoverSource, int) _keyOf(MediaItem item, int width) {
    final artwork =
        item.artUri?.toString() ?? item.extras?['artworkRef']?.toString();
    return (
      (
        id: item.id,
        artwork: artwork,
        file: artwork != null ? null : item.extras?['source']?.toString(),
      ),
      width,
    );
  }

  /// [item]'s cover at [width] pixels; null while it loads or without one.
  UpNextPicture? of(MediaItem item, int width) {
    final key = _keyOf(item, width);
    final cover = _covers.remove(key) ?? _Cover(key.$1, _changed, _arrived);
    _covers[key] = cover;
    _drawing.visible.add(cover);
    _look(cover, item, width);
    while (_covers.length > _most) {
      final oldest = _covers.remove(_covers.keys.first)!;
      _back.visible.remove(oldest);
      _front.visible.remove(oldest);
      if (_fading.remove(oldest) && _fading.isEmpty) _stop();
      oldest.dispose();
    }
    return cover.picture;
  }

  /// As [of], but never asks for a cover that nobody asked for yet.
  UpNextPicture? known(MediaItem item, int width) {
    final cover = _covers[_keyOf(item, width)];
    if (cover == null) return null;
    _drawing.visible.add(cover);
    return cover.picture;
  }

  void _arrived(_Cover cover) {
    if (!still &&
        (_back.visible.contains(cover) || _front.visible.contains(cover))) {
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
        // Until the first non-zero tick the note looks exactly the same.
        if (cover.shown == 0) return;
      }
    }
    _changed(cover);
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
      var back = false;
      var front = false;
      _fading.removeWhere((cover) {
        final behind = _back.visible.contains(cover);
        final above = _front.visible.contains(cover);
        if (!behind && !above) {
          cover.shown = 1;
          return true;
        }
        final previous = cover.shown;
        final since = cover.since ??= now;
        cover.shown = ((now - since).inMicroseconds / _fade.inMicroseconds)
            .clamp(0.0, 1.0);
        if (previous != cover.shown) {
          back |= behind;
          front |= above;
        }
        return cover.shown == 1;
      });
      if (back) _back.refresh();
      if (front) _front.refresh();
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
              ?.then((own) => own == null ? null : cover.again()),
        );
      }
    }
    final artwork = cover.failed ? null : cover.source.artwork;
    if (coverImageProvider(artwork, cacheWidth: width) case final image?) {
      return image;
    }
    if (artwork != null && CoverStore.fetches(artwork)) {
      // CoverStore shares the fetch. Each width must hear about the result,
      // even when only the other layer requested it first.
      if (!cover.requested) {
        cover.requested = true;
        unawaited(
          CoverStore.instance.file(artwork).then((path) {
            if (path != null) cover.again();
          }),
        );
      }
      return null;
    }
    final file = _localSource(item);
    if (file == null) {
      // There is no embedded image to try on the next paint. A folder
      // match or a changed reference will wake the row when one arrives.
      cover.settled = true;
      return null;
    }
    return coverImageProvider(
      DownloadedEmbeddedCoverResolver.resolve(
        file,
        onChanged: cover.again,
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

  void _forget() {
    if (_disposed) return;
    for (final cover in _covers.values) {
      cover
        ..settled = false
        ..asked = false
        ..requested = false
        ..failed = false;
    }
    if (_back.visible.isNotEmpty) _back.refresh();
    if (_front.visible.isNotEmpty) _front.refresh();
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
    _back.dispose();
    _front.dispose();
  }
}

class _Cover {
  _Cover(this.source, this._changed, this._arrived);

  final _CoverSource source;
  final void Function(_Cover) _changed;
  final void Function(_Cover) _arrived;
  CoverPoster? _poster;
  ImageInfo? _info;

  /// Whether nothing more is to be looked up for it.
  bool settled = false;
  bool asked = false;
  bool requested = false;

  // A method tear-off lets the embedded resolver coalesce callbacks for
  // the same pending extraction while rows are in motion.
  void again() {
    settled = false;
    _changed(this);
  }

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
        first ? _arrived(this) : _changed(this);
      },
      onError: () {
        if (failed) return;
        failed = true;
        settled = false;
        _changed(this);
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
