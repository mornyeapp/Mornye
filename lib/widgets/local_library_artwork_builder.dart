import 'dart:collection';
import 'dart:io';

import 'package:flutter/widgets.dart';
import 'package:mornye/services/downloaded_embedded_cover_resolver.dart';
import 'package:mornye/widgets/cached_cover_image.dart';

/// Keeps a scanned thumbnail when available, recovering missing artwork from
/// the audio through the same bounded extraction cache used by the player.
class LocalLibraryArtworkBuilder extends StatefulWidget {
  const LocalLibraryArtworkBuilder({
    super.key,
    required this.coverPath,
    required this.filePath,
    required this.builder,
    this.original = false,
  });

  final String? coverPath;
  final String? filePath;

  /// Whether the audio's artwork is shown larger than [listCoverSize] pixels,
  /// as in a page's header, and so not from the copy lists share.
  final bool original;
  final Widget Function(BuildContext context, String? coverPath) builder;

  @override
  State<LocalLibraryArtworkBuilder> createState() =>
      _LocalLibraryArtworkBuilderState();
}

class _LocalLibraryArtworkBuilderState
    extends State<LocalLibraryArtworkBuilder> {
  static const int _maxVerifiedCacheEntries = 2000;
  static const Duration _verifiedTtl = Duration(seconds: 30);
  static final LinkedHashMap<String, DateTime> _verifiedPaths =
      LinkedHashMap<String, DateTime>();
  static final _pendingChecks = <String, Future<bool>>{};
  static bool _clearListenerAttached = false;

  String? _coverPath;
  int _generation = 0;

  static void _ensureClearListener() {
    if (_clearListenerAttached) return;
    _clearListenerAttached = true;
    DownloadedEmbeddedCoverResolver.previewsCleared.addListener(() {
      _verifiedPaths.clear();
      _pendingChecks.clear();
    });
  }

  static bool _isRecentlyVerified(String path) {
    final verifiedAt = _verifiedPaths[path];
    if (verifiedAt == null) return false;
    if (DateTime.now().difference(verifiedAt) >= _verifiedTtl) {
      _verifiedPaths.remove(path);
      return false;
    }
    _verifiedPaths.remove(path);
    _verifiedPaths[path] = verifiedAt;
    return true;
  }

  static void _markVerified(String path) {
    _verifiedPaths.remove(path);
    _verifiedPaths[path] = DateTime.now();
    while (_verifiedPaths.length > _maxVerifiedCacheEntries) {
      _verifiedPaths.remove(_verifiedPaths.keys.first);
    }
  }

  @override
  void initState() {
    super.initState();
    _ensureClearListener();
    _checkCover();
    DownloadedEmbeddedCoverResolver.previewsCleared.addListener(
      _onPreviewsCleared,
    );
  }

  @override
  void dispose() {
    DownloadedEmbeddedCoverResolver.previewsCleared.removeListener(
      _onPreviewsCleared,
    );
    super.dispose();
  }

  @override
  void didUpdateWidget(covariant LocalLibraryArtworkBuilder oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.coverPath != widget.coverPath ||
        oldWidget.filePath != widget.filePath) {
      _checkCover();
    }
  }

  Future<void> _checkCover() async {
    final generation = ++_generation;
    final candidate = widget.coverPath?.trim();
    _coverPath = candidate == null || candidate.isEmpty
        ? null
        : coverFilePath(candidate) ?? candidate;
    final path = _coverPath;
    if (path == null || _isRecentlyVerified(path)) return;
    // Album rows often mount together. Share just the scan check so each
    // song still resolves its own embedded artwork when the thumbnail is gone.
    final check = _pendingChecks.putIfAbsent(path, () => _available(path));
    final available = await check;
    // Only the first waiter updates the cache. A clear may already have
    // started a new check for this path.
    if (identical(_pendingChecks[path], check)) {
      _pendingChecks.remove(path);
      if (available) _markVerified(path);
    }
    if (available || !mounted || generation != _generation) return;
    setState(() => _coverPath = null);
  }

  static Future<bool> _available(String path) async {
    try {
      final stat = await File(path).stat();
      return stat.type == FileSystemEntityType.file && stat.size > 0;
    } catch (_) {
      // An expired scan path must not hide recoverable embedded artwork.
      return false;
    }
  }

  void _onPreviewsCleared() {
    if (!mounted) return;
    if (_coverPath != null) _checkCover();
    setState(() {});
  }

  void _onCoverChanged() {
    if (mounted) setState(() {});
  }

  @override
  Widget build(BuildContext context) {
    final cover =
        _coverPath ??
        DownloadedEmbeddedCoverResolver.resolve(
          widget.filePath,
          onChanged: _onCoverChanged,
          width: widget.original ? null : listCoverSize,
        );
    return widget.builder(context, cover);
  }
}
