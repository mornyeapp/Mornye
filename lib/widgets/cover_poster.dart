import 'dart:async';

import 'package:cached_network_image/cached_network_image.dart'
    show CachedNetworkImageProvider;
import 'package:flutter/scheduler.dart' show SchedulerBinding, SchedulerPhase;
import 'package:flutter/widgets.dart';
import 'package:mornye/services/cover_cache_manager.dart';
import 'package:mornye/widgets/cached_cover_image.dart';

enum _Frame { loading, memory, still, frozen }

/// One frame per cover file for a painter. The sharp artwork can keep
/// playing the same decode without waking a blur or a row in the queue.
class CoverPoster {
  CoverPoster(
    this.provider, {
    this.configuration = ImageConfiguration.empty,
    required this.onImage,
    required this.onError,
  });

  final ImageProvider<Object> provider;
  final ImageConfiguration configuration;

  /// The receiver owns the frame. Only the initial listen can be synchronous.
  final ImageListener onImage;

  /// A refresh failure leaves a good poster in place.
  final VoidCallback onError;

  ImageStream? _stream;
  StreamSubscription<String>? _changes;
  String? _pending;
  String? _remoteKey;
  int _startedAt = 0;
  _Frame _frame = _Frame.loading;
  bool _visible = false;

  bool get decoding => _stream != null;

  late final _listener = ImageStreamListener(
    _receive,
    // A refresh can fail after the painter detached with a usable frame.
    reportErrors: false,
    onError: (_, _) {
      if (!decoding) return;
      if (_frame == _Frame.loading) {
        _detach();
        onError();
      } else {
        _freeze();
      }
    },
  );

  void listen() {
    if (_visible) return;
    _visible = true;
    if (_pending case final path?) {
      _replace(path);
      return;
    }
    if (_frame == _Frame.frozen) return;
    final image = provider;
    final source = image is ResizeImage ? image.imageProvider : image;
    if (source is CachedNetworkImageProvider) {
      _remoteKey = source.cacheKey ?? source.url;
      _startedAt = CoverCacheManager.replacementRevision;
    }
    _attach(image);
  }

  void pause() {
    _visible = false;
    _detach();
  }

  void _attach(ImageProvider<Object> image) {
    // A cached frame can remove its listener synchronously.
    final stream = _stream = image.resolve(configuration);
    stream.addListener(_listener);
  }

  void _detach() {
    _stream?.removeListener(_listener);
    _stream = null;
  }

  void _freeze() {
    _detach();
    _pending = null;
    _frame = _Frame.frozen;
  }

  /// MultiImageStreamCompleter delivers still files when they decode,
  /// including a replacement for a stale copy. Only animations arrive in
  /// frame callbacks. Their first frame may already be in memory.
  void _receive(ImageInfo image, bool synchronous) {
    if (!decoding) {
      image.dispose();
      return;
    }
    final key = _remoteKey;
    if (key == null || _pending != null) {
      _freeze();
    } else if (synchronous) {
      _frame = _Frame.memory;
    } else if (SchedulerBinding.instance.schedulerPhase ==
        SchedulerPhase.transientCallbacks) {
      // A memory hit can predate our request. After a decoded still,
      // the first animated frame already belongs to the new file.
      final after = switch (_frame) {
        _Frame.memory => 0,
        _Frame.still => CoverCacheManager.replacementRevision,
        _ => _startedAt,
      };
      final shown = _frame == _Frame.memory;
      _freeze();
      _changes = CoverCacheManager.replacements(
        key,
        after: after,
      ).listen(_replace);
      if (shown) {
        image.dispose();
        return;
      }
    } else {
      _frame = _Frame.still;
    }
    onImage(image, synchronous && _changes == null);
  }

  /// Read a replacement directly. The shared decode can still be playing
  /// its old loop. While hidden only remember the newest file.
  void _replace(String path) {
    _detach();
    _pending = path;
    if (!_visible) return;
    try {
      final original = provider;
      final replacement = coverImageProvider(
        path,
        cacheWidth: original is ResizeImage ? original.width : null,
        cacheHeight: original is ResizeImage ? original.height : null,
      );
      if (replacement != null) {
        _attach(replacement);
        return;
      }
    } catch (_) {
      // The cache may have removed this file before it could be opened.
    }
    _freeze();
  }

  void dispose() {
    pause();
    unawaited(_changes?.cancel());
  }
}
