part of 'track_metadata_screen.dart';

/// The formats one song can be converted to. Its own format is offered only
/// when a lower bit depth or sample rate exists, else it would copy the song.
@visibleForTesting
List<String> trackConversionTargetFormats({
  required String sourceFormat,
  int? sourceBitDepth,
  int? sourceSampleRate,
}) {
  final canReduce =
      availableLosslessBitDepthOptions(sourceBitDepth).isNotEmpty ||
      availableLosslessSampleRateOptions(sourceSampleRate).isNotEmpty;
  final source = sourceFormat.trim().toUpperCase();
  return audioConversionTargetFormats
      .where(
        (target) =>
            canConvertAudioFormat(
              sourceFormat: sourceFormat,
              targetFormat: target,
            ) &&
            (canReduce || target.toUpperCase() != source),
      )
      .toList(growable: false);
}

extension _TrackMetadataConvertAndCueSplit on _TrackMetadataScreenState {
  bool get _isConvertibleFormat {
    final lower = cleanFilePath.toLowerCase();
    return lower.endsWith('.flac') ||
        lower.endsWith('.m4a') ||
        lower.endsWith('.aac') ||
        lower.endsWith('.wav') ||
        lower.endsWith('.aiff') ||
        lower.endsWith('.aif') ||
        lower.endsWith('.mp3') ||
        lower.endsWith('.opus') ||
        lower.endsWith('.ogg');
  }

  bool get _isCueFile {
    if (isCueVirtualPath(rawFilePath)) return true;
    final lower = cleanFilePath.toLowerCase();
    if (lower.endsWith('.cue')) return true;
    if (_isLocalItem && _localLibraryItem != null) {
      final format = _localLibraryItem!.format ?? '';
      if (format.startsWith('cue+')) return true;
    }
    return false;
  }

  String get _currentFileFormat {
    // For CUE tracks, use the format from the library item (e.g. "cue+flac")
    if (_isCueFile && _isLocalItem && _localLibraryItem != null) {
      final format = _localLibraryItem!.format ?? '';
      if (format.startsWith('cue+')) {
        final audioFmt = format.substring(4).toUpperCase();
        return 'CUE+$audioFmt';
      }
    }
    if (_isLocalItem && _localLibraryItem != null) {
      final format = normalizeOptionalString(
        _localLibraryItem!.format,
      )?.toLowerCase().replaceAll('-', '_');
      switch (format) {
        case 'flac':
          return 'FLAC';
        case 'alac':
          return 'ALAC';
        case 'm4a':
          return 'M4A';
        case 'aac':
        case 'mp4a':
          return 'AAC';
        case 'mp3':
          return 'MP3';
        case 'opus':
        case 'ogg':
          return 'Opus';
        case 'wav':
        case 'wave':
          return 'WAV';
        case 'aiff':
        case 'aif':
        case 'aifc':
          return 'AIFF';
      }
    }
    final lower = cleanFilePath.toLowerCase();
    if (lower.endsWith('.flac')) return 'FLAC';
    if (lower.endsWith('.m4a')) return 'M4A';
    if (lower.endsWith('.aac')) return 'AAC';
    if (lower.endsWith('.wav')) return 'WAV';
    if (lower.endsWith('.aiff') || lower.endsWith('.aif')) return 'AIFF';
    if (lower.endsWith('.mp3')) return 'MP3';
    if (lower.endsWith('.opus') || lower.endsWith('.ogg')) return 'Opus';
    if (lower.endsWith('.cue')) return 'CUE';
    return 'Unknown';
  }

  Map<String, String> _buildFallbackMetadata() {
    String formatIndexTag(int number, int? total) {
      if (total != null && total > 0) {
        return '$number/$total';
      }
      return number.toString();
    }

    return {
      'TITLE': trackName,
      'ARTIST': artistName,
      'ALBUM': albumName,
      if (albumArtist != null && albumArtist!.isNotEmpty)
        'ALBUMARTIST': albumArtist!,
      if (trackNumber != null)
        'TRACKNUMBER': formatIndexTag(trackNumber!, totalTracks),
      if (discNumber != null)
        'DISCNUMBER': formatIndexTag(discNumber!, totalDiscs),
      if (releaseDate != null && releaseDate!.isNotEmpty) 'DATE': releaseDate!,
      if (isrc != null && isrc!.isNotEmpty) 'ISRC': isrc!,
      if (genre != null && genre!.isNotEmpty) 'GENRE': genre!,
      if (label != null && label!.isNotEmpty) 'LABEL': label!,
      if (copyright != null && copyright!.isNotEmpty) 'COPYRIGHT': copyright!,
      if (composer != null && composer!.isNotEmpty) 'COMPOSER': composer!,
      if (isExplicit) 'ITUNESADVISORY': '1',
    };
  }

  String? _extractLossyBitrateLabel(String? quality) {
    if (quality == null || quality.isEmpty) return null;
    final match = RegExp(
      r'(\d+)\s*k(?:bps)?',
      caseSensitive: false,
    ).firstMatch(quality);
    if (match == null) return null;
    return '${match.group(1)}kbps';
  }

  String _extractFileNameFromPathOrUri(String pathOrUri) {
    if (pathOrUri.isEmpty) return '';
    try {
      if (pathOrUri.startsWith('content://')) {
        final uri = Uri.parse(pathOrUri);
        if (uri.pathSegments.isNotEmpty) {
          var last = uri.pathSegments.last;
          if (last.contains('/')) {
            last = last.split('/').last;
          }
          if (last.contains(':')) {
            last = last.split(':').last;
          }
          if (last.isNotEmpty) return last;
        }
      }
    } catch (_) {}

    final normalized = pathOrUri.replaceAll('\\', '/');
    if (normalized.contains('/')) {
      return normalized.split('/').last;
    }
    return normalized;
  }

  Future<void> _removeReplayGain() async {
    if (!_fileExists) return;
    final sourcePath = cleanFilePath;
    final confirmed = await showAppConfirmDialog(
      context,
      title: context.l10n.trackRemoveReplayGain,
      message: context.l10n.replayGainRemoveConfirmMessage(1),
      confirmLabel: context.l10n.trackRemoveReplayGain,
    );
    if (!confirmed || !mounted || sourcePath != cleanFilePath) return;
    await _updateReplayGain(remove: true);
  }

  Future<void> _updateReplayGain({bool remove = false}) async {
    if (!_fileExists) return;
    final sourcePath = cleanFilePath;
    final generation = _metadataLoadGeneration;
    final messenger = ScaffoldMessenger.of(context);
    messenger.clearSnackBars();
    messenger.showSnackBar(
      SnackBar(
        content: Text(
          remove
              ? context.l10n.replayGainRemoving
              : context.l10n.trackReplayGainScanning,
        ),
        duration: const Duration(seconds: 30),
      ),
    );
    bool ok = false;
    try {
      ok = remove
          ? await ReplayGainService.removeFromFile(sourcePath)
          : await ReplayGainService.applyToFile(sourcePath);
    } catch (e) {
      _log.w('ReplayGain update failed: $e');
    }
    if (!mounted) return;
    if (ok &&
        generation == _metadataLoadGeneration &&
        sourcePath == cleanFilePath) {
      _hasLoadedResolvedAudioMetadata = false;
      await _refreshResolvedAudioMetadataFromFile();
    }
    if (!mounted) return;
    messenger.hideCurrentSnackBar();
    messenger.showSnackBar(
      SnackBar(
        content: Text(
          remove
              ? (ok
                    ? context.l10n.trackRemoveReplayGainSuccess
                    : context.l10n.trackRemoveReplayGainFailed)
              : (ok
                    ? context.l10n.trackReplayGainSuccess
                    : context.l10n.trackReplayGainFailed),
        ),
      ),
    );
  }

  Future<void> _showConvertSheet(BuildContext context) {
    final currentFormat = _currentFileFormat;
    final isLosslessSource = isLosslessConversionSource(currentFormat);

    final formats = trackConversionTargetFormats(
      sourceFormat: currentFormat,
      sourceBitDepth: bitDepth,
      sourceSampleRate: sampleRate,
    );

    final labels = context.l10n.losslessConversionLabels;

    return showAppModalBottomSheet<void>(
      context: context,
      useRootNavigator: true,
      isScrollControlled: true,
      // The sheet draws its own glass.
      mornyeGlass: false,
      builder: (sheetContext) => BatchConvertSheet(
        formats: formats,
        title: context.l10n.trackConvertTitle,
        subtitle: currentFormat,
        sourceIsLossless: isLosslessSource,
        sourceBitDepth: bitDepth,
        sourceSampleRate: sampleRate,
        sources: switch ((_fileSize, duration)) {
          (final size?, final seconds?) when size > 0 && seconds > 0 => [
            ConversionSource(
              format: currentFormat,
              bytes: size,
              seconds: seconds,
              bitDepth: bitDepth,
              sampleRate: sampleRate,
            ),
          ],
          _ => null,
        },
        confirmLabelBuilder:
            (format, bitrate, isLosslessTarget, losslessQuality) {
              return isLosslessTarget
                  ? context.l10n.trackConvertActionLabelLossless(
                      currentFormat,
                      format,
                      losslessQualityLabel(
                        losslessQuality,
                        originalLabel: labels.original,
                        originalQualityLabel: labels.originalQuality,
                      ),
                    )
                  : context.l10n.trackConvertActionLabelLossy(
                      currentFormat,
                      format,
                      bitrate,
                    );
            },
        onConvert:
            (
              format,
              bitrate,
              losslessQuality,
              losslessProcessing,
              keepOriginal,
            ) {
              Navigator.pop(sheetContext);
              _confirmAndConvert(
                context: this.context,
                sourceFormat: currentFormat,
                targetFormat: format,
                bitrate: bitrate,
                losslessQuality: losslessQuality,
                losslessProcessing: losslessProcessing,
                keepOriginal: keepOriginal,
              );
            },
      ),
    );
  }

  void _showCueSplitSheet(BuildContext context) async {
    var cuePath = cleanFilePath;
    final unknownAlbum = context.l10n.unknownAlbum;
    final unknownArtist = context.l10n.unknownArtist;
    final trackSuffix = RegExp(r'#track\d+$');
    if (trackSuffix.hasMatch(cuePath)) {
      cuePath = cuePath.replaceFirst(trackSuffix, '');
    }

    showAppSnackBar(
      context,
      content: Text(context.l10n.snackbarLoadingCueSheet),
    );

    try {
      final cueInfo = await PlatformBridge.parseCueSheet(cuePath);

      if (!mounted) return;
      ScaffoldMessenger.of(this.context).hideCurrentSnackBar();

      if (cueInfo.containsKey('error')) {
        _showSnackBarMessage(this.context.l10n.cueSplitNoAudioFile);
        return;
      }

      final album = cueInfo['album'] as String? ?? unknownAlbum;
      final artist = cueInfo['artist'] as String? ?? unknownArtist;
      final audioPath = cueInfo['audio_path'] as String? ?? '';
      final genre = cueInfo['genre'] as String? ?? '';
      final date = cueInfo['date'] as String? ?? '';
      final tracksRaw = cueInfo['tracks'] as List<dynamic>? ?? [];

      if (audioPath.isEmpty) {
        _showSnackBarMessage(this.context.l10n.cueSplitNoAudioFile);
        return;
      }

      final tracks = tracksRaw
          .map((t) => CueSplitTrackInfo.fromJson(t as Map<String, dynamic>))
          .toList();

      if (tracks.isEmpty) {
        _showSnackBarMessage(this.context.l10n.cueSplitFailed);
        return;
      }

      if (!mounted) return;

      showAppModalBottomSheet<void>(
        context: this.context,
        useRootNavigator: true,
        isScrollControlled: true,
        builder: (sheetContext) => CueSplitSheet(
          album: album,
          artist: artist,
          tracks: tracks,
          onSplit: () {
            Navigator.pop(sheetContext);
            _confirmAndSplitCue(
              context: this.context,
              cuePath: cuePath,
              audioPath: audioPath,
              album: album,
              artist: artist,
              genre: genre,
              date: date,
              tracks: tracks,
            );
          },
        ),
      );
    } catch (e) {
      if (!mounted) return;
      _showSnackBarMessage(this.context.l10n.cueSplitFailed);
      _log.e('Failed to parse CUE sheet: $e');
    }
  }

  void _confirmAndSplitCue({
    required BuildContext context,
    required String cuePath,
    required String audioPath,
    required String album,
    required String artist,
    required String genre,
    required String date,
    required List<CueSplitTrackInfo> tracks,
  }) {
    showAppDialog<void>(
      context: context,
      builder: (dialogContext) {
        return AppAlertDialog(
          title: Text(dialogContext.l10n.cueSplitConfirmTitle),
          content: Text(
            dialogContext.l10n.cueSplitConfirmMessage(album, tracks.length),
          ),
          actions: [
            AppDialogAction(
              onPressed: () => Navigator.pop(dialogContext),
              child: Text(dialogContext.l10n.dialogCancel),
            ),
            AppDialogAction(
              filled: true,
              onPressed: () {
                Navigator.pop(dialogContext);
                _performCueSplit(
                  cuePath: cuePath,
                  audioPath: audioPath,
                  album: album,
                  artist: artist,
                  genre: genre,
                  date: date,
                  tracks: tracks,
                );
              },
              child: Text(dialogContext.l10n.cueSplitButton),
            ),
          ],
        );
      },
    );
  }

  Future<Directory> _resolvePersistentCueSplitOutputDir() async {
    final settings = ref.read(settingsProvider);
    final queueState = ref.read(downloadQueueProvider);
    final configuredOutputDir = queueState.outputDir.trim();
    if (settings.storageMode != 'saf' &&
        configuredOutputDir.isNotEmpty &&
        !isContentUri(configuredOutputDir)) {
      final dir = Directory(configuredOutputDir);
      await dir.create(recursive: true);
      return dir;
    }

    if (Platform.isAndroid) {
      final externalDir = await getExternalStorageDirectory();
      if (externalDir != null) {
        final musicDir = Directory(
          '${externalDir.parent.parent.parent.parent.path}'
          '${Platform.pathSeparator}Music'
          '${Platform.pathSeparator}Mornye',
        );
        await musicDir.create(recursive: true);
        return musicDir;
      }
    }

    final docsDir = await getApplicationDocumentsDirectory();
    final fallbackDir = Directory(
      '${docsDir.path}${Platform.pathSeparator}Mornye',
    );
    await fallbackDir.create(recursive: true);
    return fallbackDir;
  }

  Future<List<String>?> _exportCueSplitOutputsToSaf({
    required List<String> outputPaths,
    required String treeUri,
    required String relativeDir,
  }) async {
    final exportedUris = <String>[];
    for (final path in outputPaths) {
      final fileName = path.split(Platform.pathSeparator).last;
      final safUri = await PlatformBridge.createSafFileFromPath(
        treeUri: treeUri,
        relativeDir: relativeDir,
        fileName: fileName,
        mimeType: audioMimeTypeForPath(path),
        srcPath: path,
      );
      if (safUri != null && safUri.isNotEmpty) {
        exportedUris.add(safUri);
      }
    }
    return exportedUris.isEmpty ? null : exportedUris;
  }

  Future<void> _performCueSplit({
    required String cuePath,
    required String audioPath,
    required String album,
    required String artist,
    required String genre,
    required String date,
    required List<CueSplitTrackInfo> tracks,
  }) async {
    if (_isConverting) return;
    _setState(() => _isConverting = true);

    String? safTempAudioPath;
    Directory? tempSplitDir;
    try {
      // For SAF content:// audio paths, copy to temp for FFmpeg processing
      String workingAudioPath = audioPath;
      final isSafSource = isContentUri(audioPath);
      if (isSafSource) {
        final tempPath = await PlatformBridge.copyContentUriToTemp(audioPath);
        if (tempPath == null || tempPath.isEmpty) {
          throw Exception('Failed to copy SAF audio file to temp');
        }
        safTempAudioPath = tempPath;
        workingAudioPath = tempPath;
      }

      final String outputDir;
      final treeUri = !_isLocalItem
          ? (_downloadItem?.downloadTreeUri ?? '')
          : '';
      final relativeDir = !_isLocalItem
          ? (_downloadItem?.safRelativeDir ?? '')
          : '';
      final writeBackToSaf = isSafSource && treeUri.isNotEmpty;
      if (writeBackToSaf) {
        final tempDir = await getTemporaryDirectory();
        tempSplitDir = Directory(
          '${tempDir.path}${Platform.pathSeparator}'
          'cue_split_${DateTime.now().millisecondsSinceEpoch}',
        );
        await tempSplitDir.create(recursive: true);
        outputDir = tempSplitDir.path;
      } else if (isSafSource) {
        final persistentDir = await _resolvePersistentCueSplitOutputDir();
        outputDir = persistentDir.path;
      } else {
        outputDir = File(audioPath).parent.path;
      }

      if (!mounted) return;
      _showLongSnackBarMessage(
        context.l10n.cueSplitSplitting(1, tracks.length),
      );

      String? coverPath;
      try {
        final tempDir = await getTemporaryDirectory();
        final coverOutput =
            '${tempDir.path}${Platform.pathSeparator}cue_cover_${DateTime.now().millisecondsSinceEpoch}.jpg';
        final coverResult = await PlatformBridge.extractCoverToFile(
          workingAudioPath,
          coverOutput,
        );
        if (coverResult['error'] == null) {
          coverPath = coverOutput;
        }
      } catch (_) {}

      final albumMetadata = <String, String>{
        'artist': artist,
        'album': album,
        'genre': genre,
        'date': date,
      };

      final outputPaths = await FFmpegConversion.splitCueToTracks(
        audioPath: workingAudioPath,
        outputDir: outputDir,
        tracks: tracks,
        albumMetadata: albumMetadata,
        coverPath: coverPath,
        onProgress: (current, total) {
          if (mounted) {
            _showLongSnackBarMessage(
              context.l10n.cueSplitSplitting(current, total),
            );
          }
        },
      );

      var finalOutputPaths = outputPaths;

      if (coverPath != null && finalOutputPaths != null) {
        for (final path in finalOutputPaths) {
          if (path.toLowerCase().endsWith('.flac')) {
            try {
              // Only send the cover_path field — EditFlacFields uses
              // field-presence semantics, so omitting artist/album_artist
              // means those keys won't be rewritten.  This preserves any
              // existing split artist Vorbis Comments.
              await PlatformBridge.editFileMetadata(path, {
                'cover_path': coverPath,
              });
            } catch (e) {
              _log.w('Failed to embed cover to split track: $e');
            }
          }
        }
      }

      if (writeBackToSaf && finalOutputPaths != null) {
        final exportedUris = await _exportCueSplitOutputsToSaf(
          outputPaths: finalOutputPaths,
          treeUri: treeUri,
          relativeDir: relativeDir,
        );
        finalOutputPaths = exportedUris;
      }

      if (coverPath != null) {
        try {
          await File(coverPath).delete();
        } catch (_) {}
      }

      final complete =
          finalOutputPaths != null && finalOutputPaths.length == tracks.length;
      if (complete) {
        await CueSplitLibraryService().publish(
          cuePath: cuePath,
          audioPath: audioPath,
          tracks: tracks,
          outputPaths: finalOutputPaths,
          sourceId: _isLocalItem && (!isSafSource || writeBackToSaf)
              ? _localLibraryItem?.sourceId ?? LocalLibraryItem.legacySourceId
              : LocalLibraryItem.legacySourceId,
          sourceItemId: _isLocalItem && (!isSafSource || writeBackToSaf)
              ? _localLibraryItem?.id
              : null,
        );
        if (mounted) {
          await ref.read(localLibraryProvider.notifier).reloadFromStorage();
        }
      }

      if (mounted) {
        if (complete) {
          _showSnackBarMessage(
            context.l10n.cueSplitSuccess(finalOutputPaths.length),
          );
        } else {
          _showSnackBarMessage(context.l10n.cueSplitFailed);
        }
      }
    } catch (e) {
      _log.e('CUE split failed: $e');
      if (mounted) {
        _showSnackBarMessage(context.l10n.cueSplitFailed);
      }
    } finally {
      if (safTempAudioPath != null) {
        try {
          await File(safTempAudioPath).delete();
        } catch (_) {}
      }
      if (tempSplitDir != null) {
        try {
          await tempSplitDir.delete(recursive: true);
        } catch (_) {}
      }
      if (mounted) {
        _setState(() => _isConverting = false);
      }
    }
  }

  void _confirmAndConvert({
    required BuildContext context,
    required String sourceFormat,
    required String targetFormat,
    required String bitrate,
    LosslessConversionQuality losslessQuality =
        const LosslessConversionQuality(),
    LosslessConversionProcessing losslessProcessing =
        const LosslessConversionProcessing(),
    bool keepOriginal = false,
  }) {
    final isLossless = isLosslessConversionTarget(targetFormat);
    showAppDialog<void>(
      context: context,
      builder: (dialogContext) {
        return AppAlertDialog(
          title: Text(dialogContext.l10n.trackConvertConfirmTitle),
          content: Text(
            keepOriginal
                ? dialogContext.l10n.trackConvertConfirmKeepOriginal(
                    sourceFormat,
                    targetFormat,
                  )
                : isLossless && losslessQuality.hasCaps
                ? dialogContext.l10n.trackConvertConfirmMessageLosslessCapped(
                    sourceFormat,
                    targetFormat,
                    losslessQualityLabel(
                      losslessQuality,
                      originalLabel:
                          dialogContext.l10n.losslessConversionLabels.original,
                      originalQualityLabel: dialogContext
                          .l10n
                          .losslessConversionLabels
                          .originalQuality,
                    ),
                  )
                : isLossless
                ? dialogContext.l10n.trackConvertConfirmMessageLossless(
                    sourceFormat,
                    targetFormat,
                  )
                : dialogContext.l10n.trackConvertConfirmMessage(
                    sourceFormat,
                    targetFormat,
                    bitrate,
                  ),
          ),
          actions: [
            AppDialogAction(
              onPressed: () => Navigator.pop(dialogContext),
              child: Text(dialogContext.l10n.dialogCancel),
            ),
            AppDialogAction(
              filled: true,
              onPressed: () {
                Navigator.pop(dialogContext);
                _performConversion(
                  targetFormat: targetFormat,
                  bitrate: bitrate,
                  losslessQuality: losslessQuality,
                  losslessProcessing: losslessProcessing,
                  keepOriginal: keepOriginal,
                );
              },
              child: Text(dialogContext.l10n.trackConvertFormat),
            ),
          ],
        );
      },
    );
  }

  Future<void> _performConversion({
    required String targetFormat,
    required String bitrate,
    LosslessConversionQuality losslessQuality =
        const LosslessConversionQuality(),
    LosslessConversionProcessing losslessProcessing =
        const LosslessConversionProcessing(),
    bool keepOriginal = false,
  }) async {
    if (_isConverting) return;
    _setState(() => _isConverting = true);
    final losslessLabels = context.l10n.losslessConversionLabels;

    try {
      showAppSnackBar(
        context,
        content: Text(context.l10n.trackConvertConverting),
      );

      final settings = ref.read(settingsProvider);
      final shouldEmbedLyrics =
          settings.embedLyrics && settings.lyricsMode != 'external';
      final metadata = _buildFallbackMetadata();
      final localItem = _localLibraryItem;
      final result = await convertLibraryTrack(
        filePath: cleanFilePath,
        metadata: metadata,
        trackName: trackName,
        artistName: artistName,
        spotifyId: _spotifyId ?? '',
        durationMs: (duration ?? 0) * 1000,
        sourceBitDepth: bitDepth,
        sourceSampleRate: sampleRate,
        historyItem: localItem == null ? _downloadItem : null,
        localItem: localItem,
        targetFormat: targetFormat,
        bitrate: bitrate,
        losslessQuality: losslessQuality,
        losslessProcessing: losslessProcessing,
        keepOriginal: keepOriginal,
        shouldEmbedLyrics: shouldEmbedLyrics,
        readArtistTagMode: () => ref.read(settingsProvider).artistTagMode,
        losslessLabels: losslessLabels,
        coverTempPrefix: 'convert_cover_',
        treatEmptySafTempPathAsFailure: false,
        historySafFileNameFallback: _extractFileNameFromPathOrUri(
          cleanFilePath,
        ),
        eagerTempCleanup: true,
        onPersisted: () => localItem == null
            ? ref.read(downloadHistoryProvider.notifier).reloadFromStorage()
            : ref.read(localLibraryProvider.notifier).reloadFromStorage(),
        diagnosticsLog: _log,
        onCleanupFailed: (path, error) =>
            _log.w('Failed to clean conversion temp file $path: $error'),
      );

      if (!result.succeeded && !result.isPipelineFailure) {
        Error.throwWithStackTrace(result.error!, result.stackTrace!);
      }
      if (mounted) {
        _setState(() => _isConverting = false);
        if (!result.succeeded) {
          showAppSnackBar(
            context,
            content: Text(context.l10n.trackConvertFailed),
          );
          return;
        }
        showAppSnackBar(
          context,
          content: Text(context.l10n.trackConvertSuccess(targetFormat)),
        );
        Navigator.pop(context, true);
      }
    } catch (e) {
      if (mounted) {
        _setState(() => _isConverting = false);
        showAppSnackBar(
          context,
          content: Text(context.l10n.trackSaveFailed(context.friendlyError(e))),
        );
      }
    }
  }
}

/// The tracks a CUE sheet splits into, with the button that starts it.
@visibleForTesting
class CueSplitSheet extends StatelessWidget {
  const CueSplitSheet({
    super.key,
    required this.album,
    required this.artist,
    required this.tracks,
    required this.onSplit,
  });

  final String album;
  final String artist;
  final List<CueSplitTrackInfo> tracks;
  final VoidCallback onSplit;

  static String _duration(CueSplitTrackInfo track) {
    final duration = track.endSec > 0 ? track.endSec - track.startSec : 0.0;
    return duration > 0
        ? '${(duration ~/ 60).toString().padLeft(2, '0')}:${(duration.toInt() % 60).toString().padLeft(2, '0')}'
        : '';
  }

  @override
  Widget build(BuildContext context) {
    if (context.isMornye && isDesktopPlatform) return _desktop(context);
    if (materialPhoneLayout(context)) return _phone(context);
    final colorScheme = Theme.of(context).colorScheme;
    return SafeArea(
      child: Padding(
        padding: const EdgeInsets.all(24),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const AppSheetHandle(),
            const SizedBox(height: 16),
            Text(
              context.l10n.cueSplitTitle,
              style: Theme.of(
                context,
              ).textTheme.titleLarge?.copyWith(fontWeight: FontWeight.bold),
            ),
            const SizedBox(height: 12),
            Text(
              context.l10n.cueSplitAlbum(album),
              style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                color: colorScheme.onSurfaceVariant,
              ),
            ),
            const SizedBox(height: 4),
            Text(
              context.l10n.cueSplitArtist(artist),
              style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                color: colorScheme.onSurfaceVariant,
              ),
            ),
            const SizedBox(height: 4),
            Text(
              context.l10n.cueSplitTrackCount(tracks.length),
              style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                color: colorScheme.primary,
                fontWeight: FontWeight.w600,
              ),
            ),
            const SizedBox(height: 16),
            ConstrainedBox(
              constraints: const BoxConstraints(maxHeight: 200),
              child: ListView.builder(
                shrinkWrap: true,
                itemCount: tracks.length,
                itemBuilder: (context, index) {
                  final track = tracks[index];
                  final durationStr = _duration(track);
                  return ListTile(
                    dense: true,
                    contentPadding: EdgeInsets.zero,
                    leading: CircleAvatar(
                      radius: 14,
                      backgroundColor: colorScheme.primaryContainer,
                      child: Text(
                        '${track.number}',
                        style: TextStyle(
                          fontSize: 11,
                          color: colorScheme.onPrimaryContainer,
                        ),
                      ),
                    ),
                    title: Text(
                      track.title,
                      style: const TextStyle(fontSize: 13),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                    subtitle: track.artist.isNotEmpty
                        ? Text(
                            track.artist,
                            style: TextStyle(
                              fontSize: 11,
                              color: colorScheme.onSurfaceVariant,
                            ),
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                          )
                        : null,
                    trailing: durationStr.isNotEmpty
                        ? Text(
                            durationStr,
                            style: TextStyle(
                              fontSize: 12,
                              color: colorScheme.onSurfaceVariant,
                            ),
                          )
                        : null,
                  );
                },
              ),
            ),
            const SizedBox(height: 16),
            SizedBox(
              width: double.infinity,
              child: ExpressiveButton(
                onPressed: onSplit,
                icon: const Icon(Icons.call_split),
                style: FilledButton.styleFrom(
                  padding: const EdgeInsets.symmetric(vertical: 16),
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(12),
                  ),
                ),
                child: Text(context.l10n.cueSplitButton),
              ),
            ),
            const SizedBox(height: 8),
          ],
        ),
      ),
    );
  }

  /// A phone: the shared sheet title, the album as gray lines, the tracks as
  /// one connected run with plain numbers and Split at the bottom.
  Widget _phone(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    final textTheme = Theme.of(context).textTheme;
    final tokens = context.tokens;
    final gray = textTheme.bodyMedium?.copyWith(
      color: colorScheme.onSurfaceVariant,
    );
    return SafeArea(
      top: false,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          const AppSheetHandle(),
          Padding(
            padding: EdgeInsets.fromLTRB(
              tokens.gapXl,
              tokens.gapLg,
              tokens.gapXl,
              tokens.gapXs,
            ),
            child: Text(
              context.l10n.cueSplitTitle,
              style: textTheme.titleLarge,
            ),
          ),
          Padding(
            padding: EdgeInsets.fromLTRB(
              tokens.gapXl,
              0,
              tokens.gapXl,
              tokens.gapMd,
            ),
            child: Text(
              [
                context.l10n.cueSplitAlbum(album),
                context.l10n.cueSplitArtist(artist),
                context.l10n.cueSplitTrackCount(tracks.length),
              ].join('\n'),
              style: gray,
            ),
          ),
          ConstrainedBox(
            constraints: BoxConstraints(
              maxHeight: MediaQuery.sizeOf(context).height * 0.45,
            ),
            child: ListView.builder(
              shrinkWrap: true,
              padding: EdgeInsets.zero,
              itemCount: tracks.length,
              itemBuilder: (context, index) {
                final track = tracks[index];
                final durationStr = _duration(track);
                return ConnectedGroupRow(
                  index: index,
                  count: tracks.length,
                  child: ListTile(
                    leading: SizedBox(
                      width: 28,
                      child: Text(
                        '${track.number}',
                        textAlign: TextAlign.center,
                        style: gray?.copyWith(
                          fontFeatures: const [FontFeature.tabularFigures()],
                        ),
                      ),
                    ),
                    title: Text(
                      track.title,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                    subtitle: track.artist.isNotEmpty
                        ? Text(
                            track.artist,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                          )
                        : null,
                    trailing: durationStr.isNotEmpty
                        ? Text(durationStr, style: gray)
                        : null,
                  ),
                );
              },
            ),
          ),
          Padding(
            padding: EdgeInsets.fromLTRB(
              tokens.gapLg,
              tokens.gapLg,
              tokens.gapLg,
              tokens.gapLg,
            ),
            child: ExpressiveButton(
              onPressed: onSplit,
              icon: const Icon(Icons.call_split),
              child: Text(context.l10n.cueSplitButton),
            ),
          ),
        ],
      ),
    );
  }

  /// A computer's panel: the album as a note, the tracks as plain ruled rows
  /// like a song table, and Cancel with an accent Split capsule at the end.
  Widget _desktop(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    final note = desktopInfoNoteStyle(context);
    final gray = TextStyle(
      fontSize: 11,
      height: 14 / 11,
      color: colors.onSurfaceVariant,
      fontFeatures: const [FontFeature.tabularFigures()],
    );
    final edge = context.tokens.gapXl;
    return AppBottomSheet(
      title: context.l10n.cueSplitTitle,
      child: Padding(
        key: const ValueKey('cue-split-desktop'),
        padding: EdgeInsets.symmetric(horizontal: edge),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(context.l10n.cueSplitAlbum(album), style: note),
            Text(context.l10n.cueSplitArtist(artist), style: note),
            Text(context.l10n.cueSplitTrackCount(tracks.length), style: note),
            const SizedBox(height: 10),
            const DesktopHairline(),
            Flexible(
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxHeight: 280),
                child: ListView.separated(
                  shrinkWrap: true,
                  padding: EdgeInsets.zero,
                  itemCount: tracks.length,
                  separatorBuilder: (_, _) => const DesktopHairline(),
                  itemBuilder: (context, index) {
                    final track = tracks[index];
                    return Padding(
                      padding: const EdgeInsets.symmetric(vertical: 6),
                      child: Row(
                        children: [
                          SizedBox(
                            width: 22,
                            child: Text(
                              '${track.number}',
                              textAlign: TextAlign.end,
                              style: gray,
                            ),
                          ),
                          const SizedBox(width: 12),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  track.title,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: TextStyle(
                                    fontSize: 13,
                                    height: 16 / 13,
                                    color: colors.onSurface,
                                  ),
                                ),
                                if (track.artist.isNotEmpty)
                                  Text(
                                    track.artist,
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: gray,
                                  ),
                              ],
                            ),
                          ),
                          const SizedBox(width: 12),
                          Text(_duration(track), style: gray),
                        ],
                      ),
                    );
                  },
                ),
              ),
            ),
            const DesktopHairline(),
            DesktopSheetButtons(
              children: [
                DesktopPushButton(
                  label: context.l10n.dialogCancel,
                  onPressed: () => Navigator.pop(context),
                ),
                DesktopPushButton(
                  label: context.l10n.cueSplitButton,
                  onPressed: onSplit,
                  accent: true,
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}
