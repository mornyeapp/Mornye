part of 'music_player_service.dart';

/// Temporary FLAC copies for songs the local player cannot open. AVPlayer
/// also gets a copy up front for formats it never opens and can skip up to
/// [_skipLimit] unplayable songs in one pass over the queue.
class _MusicFormats {
  _MusicFormats(this.handler);

  static const _skipLimit = 10;

  final MusicPlayerHandler handler;
  late final _windows =
      playbackEngine == PlaybackEngine.mediaKit &&
      defaultTargetPlatform == TargetPlatform.windows;
  final _recovered = <String, FileStat>{};
  AudioAnalysisJobs<bool>? _decoder;
  int? _decoding;
  late final _copies = AvPlayerCopies(
    run: _windows ? _decodeFile : handler._dependencies.convertAudio,
    localFilesOnly: _windows,
    isDisposed: () => handler._disposed,
    directory: handler._dependencies.playbackCopies,
    isPinned: (path) =>
        path == handler._activeResolvedPath ||
        handler._autoMix.pinnedPaths.contains(path) ||
        handler._gapless.pinnedPaths.contains(path),
  );

  Future<bool> _decodeFile(List<String> arguments) async {
    // Preparing the cache directory can outlast a tap on Next.
    if (_decoding != handler._playRequestGeneration || handler._disposed) {
      return false;
    }
    final decoder = _decoder ??= handler._dependencies.createFileDecoder();
    try {
      return await decoder.run(arguments);
    } on AudioAnalysisCancelled {
      return false;
    }
  }

  void cancelPreparation() {
    if (_decoding == null) return;
    _decoding = null;
    _decoder?.invalidate();
  }

  bool owns(String? path) => path != null && _copies.ownsPath(path);

  /// AVPlayer plays the main and prepared decks: not a cast device, nor
  /// macOS exclusive output, which libmpv plays.
  bool get _avPlayer =>
      (handler._dependencies.isIOS || handler._dependencies.isMacOS) &&
      playbackEngine == PlaybackEngine.audioplayers &&
      !handler._cast.active &&
      !playbackExclusiveOutput.value;

  static AvPlayerFormat? _format(PlayableMedia media) =>
      avPlayerFormat(name: media.source, codec: media.format) ??
      (MusicPlayerHandler._requiresDsd(media)
          ? avPlayerFormat(codec: 'dsd')
          : null);

  static bool _isUrl(String path) =>
      const {'http', 'https'}.contains(Uri.tryParse(path)?.scheme);

  /// Only the original song on disk, never a stream, network share,
  /// transfer in progress, decoder output or cast receiver.
  bool canRecoverFile(PlayableMedia media, String? path) =>
      _windows &&
      !handler._cast.active &&
      media.kind.isSong &&
      path == media.source &&
      !media.isNetwork &&
      !media.isContentUri &&
      File(media.source).isAbsolute &&
      windowsPathIdentity(media.source)?.startsWith('//') != true;

  /// What plays for [media]: a FLAC copy of a format AVPlayer never opens,
  /// or of a song it failed to open before, else its resolved source.
  Future<String?> resolve(PlayableMedia media) async {
    final path = await handler._resolveSource(media);
    if (path == null) return null;
    // Reuse a recovered song for replays and prepared transitions, but
    // check for a new copy from the phone at the same location first.
    final before = _recovered[path];
    if (before != null && canRecoverFile(media, path)) {
      final now = await FileStat.stat(path);
      if (now.size == before.size && now.modified == before.modified) {
        return await _copy(media, path, _format(media)) ?? path;
      }
      await invalidate(path);
    }
    if (!_avPlayer) return path;
    final format = _format(media);
    if (!(format?.never ?? false) && !_copies.has(media.source)) return path;
    return await _copy(media, path, format) ?? path;
  }

  /// A FLAC copy to try after the engine could not open [path] for [media].
  Future<String?> afterFailure(
    PlayableMedia media,
    String path,
    Object error,
    int generation,
  ) async {
    // A station's stream never ends, so it has no whole copy to make.
    if (media.kind.isLive) return null;
    if (owns(path)) {
      if (_windows && error is MediaKitFileException) {
        await invalidate(media.source);
      }
      return null;
    }
    if (error is MediaKitFileException && canRecoverFile(media, path)) {
      final stat = await FileStat.stat(path);
      if (stat.type != FileSystemEntityType.file ||
          stat.size <= 0 ||
          generation != handler._playRequestGeneration ||
          handler._disposed) {
        return null;
      }
      _decoding = generation;
      try {
        final copy = await _copy(media, path, _format(media));
        if (copy != null) {
          _recovered.removeWhere((source, _) => !_copies.has(source));
          _recovered[path] = stat;
        }
        return copy;
      } finally {
        _decoding = null;
      }
    }
    if (!_avPlayer) return null;
    final format = _format(media);
    // A format AVPlayer never opens already had its copy attempt.
    if (format != null && format.never) return null;
    if (_isUrl(path) ? format == null : !await fileExists(path)) return null;
    return _copy(media, path, format);
  }

  Future<String?> _copy(
    PlayableMedia media,
    String path,
    AvPlayerFormat? format,
  ) async {
    final copy = await _copies.resolve(
      media.source,
      path,
      format: format,
      sampleRate: media.sampleRate,
      dsd: MusicPlayerHandler._requiresDsd(media),
    );
    if (copy != null) {
      _log.i('Playing ${format?.label ?? 'a song'} from a FLAC copy');
    }
    return copy;
  }

  Future<void> invalidate(String source) {
    _recovered.remove(source);
    return _copies.invalidate(source);
  }

  /// Reports that AVPlayer could not play the current [media], resolved to
  /// [path], by its format, and plays the next song in its place unless it
  /// is the last, repeats alone, starts paused or ends a run of failures.
  /// False leaves the failure to the caller to report.
  Future<bool> skipUnplayable(
    PlayableMedia media,
    String? path,
    int generation, {
    required bool startPaused,
  }) async {
    if (!_avPlayer || path == null || media.kind.isLive) return false;
    final format = _format(media);
    // A missing file, or a stream of a format AVPlayer opens, failed for
    // another reason.
    if (_isUrl(path) ? format == null : !await fileExists(path)) return false;
    if (!handler._isCurrentPlayRequest(generation, media)) return true;
    final extension = fileExtension(media.source).toUpperCase();
    final codec = media.format?.trim().toUpperCase() ?? '';
    final label =
        format?.label ??
        (codec.isNotEmpty ? codec : (extension.isNotEmpty ? extension : null));
    if (label == null) return false;
    final skip = handler._failures.canSkip(
      generation,
      startPaused: startPaused,
      limit: _skipLimit,
    );
    handler._runtime.notifyUnplayableSong(label, skipped: skip);
    _log.w('AVPlayer cannot play ${media.title} ($label)');
    if (!skip) return false;
    handler._failures.playNext();
    return true;
  }

  Future<void> dispose() {
    _decoder?.dispose();
    return _copies.dispose();
  }
}
