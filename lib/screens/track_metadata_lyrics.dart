part of 'track_metadata_screen.dart';

extension _TrackMetadataLyricsAndSaving on _TrackMetadataScreenState {
  /// Whether the file is still to say what lyrics it has. The page looks by
  /// itself, so it asks nobody to load them yet.
  bool get _awaitsLyrics =>
      _lyricsLoading ||
      (!_embeddedLyricsChecked &&
          _lyrics == null &&
          _lyricsError == null &&
          (_fileExists || _fileAccess == null));

  /// Only the room of the wheel until the file has been found, which mostly
  /// takes less than a blink.
  Widget _lyricsWheel({double size = 32, double strokeWidth = 3}) =>
      _fileAccess == null && !_lyricsLoading
      ? SizedBox.square(dimension: size)
      : AppLoadingIndicator(size: size, strokeWidth: strokeWidth);

  bool _movesLyrics(BuildContext context) =>
      !MediaQuery.disableAnimationsOf(context) &&
      (!materialRefreshedLayout(context) ||
          MaterialMotionScope.allows(
            context,
            MaterialMotionTier.mid,
            MotionArea.lyrics,
          ));

  /// The lyrics come after the page: their box grows to them, so nothing
  /// below jumps.
  Widget _lyricsRoom(BuildContext context, Widget child) =>
      !_movesLyrics(context)
      ? child
      : AnimatedSize(
          duration: MotionPace.duration(const Duration(milliseconds: 320)),
          curve: Curves.easeOutCubic,
          alignment: Alignment.topCenter,
          child: child,
        );

  /// Fades in what the lyrics section says next.
  Widget _lyricsFade(BuildContext context, Widget child) =>
      !_movesLyrics(context)
      ? child
      : TweenAnimationBuilder<double>(
          key: ValueKey((
            _awaitsLyrics,
            _lyricsError,
            _isInstrumental,
            _lyrics,
          )),
          tween: Tween(begin: 0, end: 1),
          duration: MotionPace.duration(const Duration(milliseconds: 240)),
          builder: (context, shown, child) =>
              Opacity(opacity: shown, child: child),
          child: child,
        );

  Widget _buildLyricsCard(BuildContext context, ColorScheme colorScheme) {
    final hasDisplayLyrics = _lyrics?.trim().isNotEmpty == true;
    final hasDisplaySource =
        (hasDisplayLyrics || _isInstrumental) &&
        _lyricsSource?.trim().isNotEmpty == true;
    if (desktopInfoLayout(context)) {
      return _buildDesktopLyricsSection(
        context,
        colorScheme,
        hasDisplayLyrics: hasDisplayLyrics,
        hasDisplaySource: hasDisplaySource,
      );
    }
    if (materialPhoneLayout(context)) {
      return _buildPhoneLyricsSection(
        context,
        colorScheme,
        hasDisplayLyrics: hasDisplayLyrics,
        hasDisplaySource: hasDisplaySource,
      );
    }
    if (context.isMornye) {
      final tokens = context.tokens;
      return MornyeFactSection(
        title: context.l10n.trackLyrics,
        rows: [
          Padding(
            // A failure's Retry button is as tall as a row.
            padding: EdgeInsets.symmetric(
              vertical: _lyricsError == null ? tokens.gapMd : 0,
            ),
            child: _lyricsRoom(
              context,
              _lyricsFade(
                context,
                Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    if (hasDisplaySource || hasDisplayLyrics)
                      Padding(
                        padding: EdgeInsets.only(bottom: context.tokens.gapSm),
                        child: Row(
                          children: [
                            Expanded(
                              child: Text(
                                hasDisplaySource
                                    ? context.l10n.trackLyricsSource(
                                        _lyricsSource!,
                                      )
                                    : '',
                                style: Theme.of(context).textTheme.bodySmall
                                    ?.copyWith(
                                      color: colorScheme.onSurfaceVariant,
                                    ),
                              ),
                            ),
                            if (hasDisplayLyrics)
                              AppIconButton(
                                icon: const Icon(
                                  CupertinoIcons.doc_on_doc,
                                  size: 18,
                                ),
                                onPressed: () =>
                                    _copyToClipboard(context, _lyrics!),
                                tooltip: context.l10n.trackCopyLyrics,
                              ),
                          ],
                        ),
                      ),
                    _lyricsCardBody(context, colorScheme),
                  ],
                ),
              ),
            ),
          ),
        ],
      );
    }
    return _metadataSectionSurface(
      context,
      colorScheme,
      child: Padding(
        padding: const EdgeInsets.all(_trackMetadataSectionPadding),
        child: _lyricsRoom(
          context,
          Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Expanded(
                    child: _buildSectionTitle(
                      context,
                      context.l10n.trackLyrics,
                    ),
                  ),
                  if (hasDisplayLyrics)
                    _lyricsFade(
                      context,
                      AppIconButton(
                        icon: const Icon(Icons.copy, size: 20),
                        onPressed: () => _copyToClipboard(context, _lyrics!),
                        tooltip: context.l10n.trackCopyLyrics,
                      ),
                    ),
                ],
              ),
              _lyricsFade(
                context,
                Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    if (hasDisplaySource)
                      Padding(
                        padding: const EdgeInsets.only(top: 4),
                        child: Text(
                          context.l10n.trackLyricsSource(_lyricsSource!),
                          style: Theme.of(context).textTheme.bodySmall
                              ?.copyWith(color: colorScheme.onSurfaceVariant),
                        ),
                      ),
                    const SizedBox(height: 12),
                    _lyricsCardBody(context, colorScheme),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _lyricsCardBody(BuildContext context, ColorScheme colorScheme) {
    final hasDisplayLyrics = _lyrics?.trim().isNotEmpty == true;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        if (_awaitsLyrics)
          Center(
            child: Padding(
              padding: const EdgeInsets.all(20),
              child: _lyricsWheel(),
            ),
          )
        // Status rows sit flat on the lyrics card instead of a second box.
        else if (_lyricsError != null)
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 4),
            child: Row(
              children: [
                Icon(
                  context.adaptiveIcon(Icons.error_outline),
                  color: colorScheme.error,
                  size: 20,
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Text(
                    _lyricsError!,
                    style: TextStyle(color: colorScheme.onSurface),
                  ),
                ),
                ExpressiveButton(
                  text: true,
                  onPressed: _fetchLyrics,
                  child: Text(context.l10n.dialogRetry),
                ),
              ],
            ),
          )
        else if (_isInstrumental)
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 12),
            child: Row(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                Icon(
                  context.adaptiveIcon(Icons.music_note),
                  color: colorScheme.onSurfaceVariant,
                  size: 20,
                ),
                const SizedBox(width: 12),
                Text(
                  context.l10n.trackInstrumental,
                  style: TextStyle(
                    color: colorScheme.onSurfaceVariant,
                    fontStyle: FontStyle.italic,
                  ),
                ),
              ],
            ),
          )
        else if (hasDisplayLyrics)
          Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              // A visible scrollbar and a fade at the cut show that the
              // box scrolls, instead of a line clipped in half. Full
              // width keeps the scrollbar at the card's edge rather than
              // after the longest line.
              _LyricsBox(
                _lyrics!,
                fade: 48,
                thumbVisibility: isDesktopPlatform,
                style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                  color: colorScheme.onSurface,
                  height: 1.6,
                ),
              ),
              if (!_lyricsEmbedded && _canEditMetadataFile) ...[
                const SizedBox(height: 16),
                Center(
                  child: ExpressiveButton(
                    tonal: true,
                    onPressed: _isEmbedding ? null : _embedLyrics,
                    icon: _isEmbedding
                        ? const AppLoadingIndicator(size: 18, strokeWidth: 2)
                        : const Icon(Icons.save_alt),
                    child: Text(context.l10n.trackEmbedLyrics),
                  ),
                ),
              ],
            ],
          )
        else if (_embeddedLyricsChecked && _fileExists)
          Column(
            children: [
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 4),
                child: Row(
                  children: [
                    Icon(
                      context.adaptiveIcon(Icons.lyrics_outlined),
                      color: colorScheme.onSurfaceVariant,
                      size: 20,
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Text(
                        context.l10n.trackLyricsNotInFile,
                        style: TextStyle(color: colorScheme.onSurfaceVariant),
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 12),
              Center(
                child: ExpressiveButton(
                  tonal: true,
                  onPressed: _fetchLyrics,
                  icon: const Icon(Icons.cloud_download_outlined),
                  child: Text(context.l10n.trackFetchOnlineLyrics),
                ),
              ),
            ],
          )
        else
          Center(
            child: ExpressiveButton(
              tonal: true,
              onPressed: () => _fetchLyrics(checkEmbedded: true),
              icon: const Icon(Icons.download),
              child: Text(context.l10n.trackLoadLyrics),
            ),
          ),
      ],
    );
  }

  /// The lyrics on a Material phone: the text in a box of its own, its
  /// actions and states as rows of the same group.
  Widget _buildPhoneLyricsSection(
    BuildContext context,
    ColorScheme colorScheme, {
    required bool hasDisplayLyrics,
    required bool hasDisplaySource,
  }) {
    final l10n = context.l10n;
    final tokens = context.tokens;
    final textTheme = Theme.of(context).textTheme;
    final rowPadding = EdgeInsets.symmetric(
      horizontal: tokens.rowPaddingH,
      vertical: tokens.rowPaddingV,
    );
    final rows = <Widget>[
      if (_awaitsLyrics)
        Padding(
          padding: rowPadding,
          child: Center(child: _lyricsWheel()),
        )
      else if (_lyricsError != null)
        SettingsItem(
          icon: Icons.error_outline,
          iconColor: colorScheme.error,
          title: _lyricsError!,
          trailing: ExpressiveButton(
            text: true,
            onPressed: _fetchLyrics,
            child: Text(l10n.dialogRetry),
          ),
        )
      else if (_isInstrumental)
        SettingsItem(
          icon: Icons.music_note,
          title: l10n.trackInstrumental,
          subtitle: hasDisplaySource
              ? l10n.trackLyricsSource(_lyricsSource!)
              : null,
        )
      else if (hasDisplayLyrics) ...[
        Padding(
          padding: rowPadding,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            spacing: tokens.gapMd,
            children: [
              if (hasDisplaySource)
                Text(
                  l10n.trackLyricsSource(_lyricsSource!),
                  style: textTheme.bodySmall?.copyWith(
                    color: colorScheme.onSurfaceVariant,
                  ),
                ),
              // The fade at the cut and the scrollbar show that it scrolls.
              _lyricsFade(
                context,
                _LyricsBox(
                  _lyrics!,
                  fade: 48,
                  style: textTheme.bodyMedium?.copyWith(
                    color: colorScheme.onSurface,
                    height: 1.6,
                  ),
                ),
              ),
            ],
          ),
        ),
        SettingsItem(
          icon: Icons.copy,
          title: l10n.trackCopyLyrics,
          showChevron: false,
          onTap: () => _copyToClipboard(context, _lyrics!),
        ),
        if (!_lyricsEmbedded && _canEditMetadataFile)
          SettingsDimmed(
            enabled: !_isEmbedding,
            child: SettingsItem(
              icon: Icons.save_alt,
              title: l10n.trackEmbedLyrics,
              showChevron: false,
              trailing: _isEmbedding
                  ? const AppLoadingIndicator(size: 18, strokeWidth: 2)
                  : null,
              onTap: _isEmbedding ? null : _embedLyrics,
            ),
          ),
      ] else if (_embeddedLyricsChecked && _fileExists)
        SettingsItem(
          icon: Icons.cloud_download_outlined,
          title: l10n.trackFetchOnlineLyrics,
          subtitle: l10n.trackLyricsNotInFile,
          showChevron: false,
          onTap: _fetchLyrics,
        )
      else
        SettingsItem(
          icon: Icons.download,
          title: l10n.trackLoadLyrics,
          showChevron: false,
          onTap: () => _fetchLyrics(checkEmbedded: true),
        ),
    ];
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      mainAxisSize: MainAxisSize.min,
      children: [
        SettingsSectionHeader(title: l10n.trackLyrics),
        _lyricsRoom(context, SettingsGroup(connected: true, children: rows)),
      ],
    );
  }

  /// The lyrics group of the desktop info layout: the same states and
  /// actions as the card, as gray lines and push buttons on the window.
  Widget _buildDesktopLyricsSection(
    BuildContext context,
    ColorScheme colorScheme, {
    required bool hasDisplayLyrics,
    required bool hasDisplaySource,
  }) {
    final l10n = context.l10n;
    final note = desktopInfoNoteStyle(context);
    final body = desktopInfoValueStyle(context);
    Widget button(String title, VoidCallback? onPressed) => Padding(
      padding: const EdgeInsets.only(top: 10),
      child: Align(
        alignment: AlignmentDirectional.centerStart,
        child: SettingsFormPushButton(title: title, onPressed: onPressed),
      ),
    );
    return DesktopInfoSection(
      title: l10n.trackLyrics,
      trailing: hasDisplayLyrics
          ? DesktopGlyphButton(
              icon: CupertinoIcons.doc_on_doc,
              label: l10n.trackCopyLyrics,
              size: 22,
              onPressed: () => _copyToClipboard(context, _lyrics!),
            )
          : null,
      children: [
        _lyricsRoom(
          context,
          _lyricsFade(
            context,
            Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                if (hasDisplaySource)
                  Padding(
                    padding: const EdgeInsets.only(bottom: 8),
                    child: Text(
                      l10n.trackLyricsSource(_lyricsSource!),
                      style: note,
                    ),
                  ),
                if (_awaitsLyrics)
                  Padding(
                    padding: const EdgeInsets.symmetric(vertical: 8),
                    child: Align(
                      alignment: AlignmentDirectional.centerStart,
                      child: _lyricsWheel(size: 16, strokeWidth: 2),
                    ),
                  )
                else if (_lyricsError != null) ...[
                  Text(
                    _lyricsError!,
                    style: body.copyWith(color: colorScheme.error),
                  ),
                  button(l10n.dialogRetry, _fetchLyrics),
                ] else if (_isInstrumental)
                  Text(
                    l10n.trackInstrumental,
                    style: note.copyWith(
                      fontStyle: FontStyle.italic,
                      fontSize: 13,
                    ),
                  )
                else if (hasDisplayLyrics) ...[
                  // The scrollbar and the fade at the cut show that the box scrolls.
                  _LyricsBox(
                    _lyrics!,
                    fade: 40,
                    thumbVisibility: true,
                    style: body.copyWith(height: 1.6),
                  ),
                  if (!_lyricsEmbedded && _canEditMetadataFile)
                    button(
                      l10n.trackEmbedLyrics,
                      _isEmbedding ? null : _embedLyrics,
                    ),
                ] else if (_embeddedLyricsChecked && _fileExists) ...[
                  Text(
                    l10n.trackLyricsNotInFile,
                    style: note.copyWith(fontSize: 13),
                  ),
                  button(l10n.trackFetchOnlineLyrics, _fetchLyrics),
                ] else
                  button(
                    l10n.trackLoadLyrics,
                    () => _fetchLyrics(checkEmbedded: true),
                  ),
              ],
            ),
          ),
        ),
      ],
    );
  }

  /// The lyrics reader can miss files outside the extension file grants.
  /// Fall back to the same local tag reader used by Now Playing before
  /// reporting that a file has no lyrics. Neither call fetches online lyrics.
  Future<Map<String, dynamic>> _readLocalLyrics(
    String sourcePath, [
    _ReadFullTags? readTags,
  ]) async {
    if (safPlayerLyrics.pendingLyrics(sourcePath) case final waiting?) {
      return {'lyrics': waiting, 'source': ''};
    }
    Future<Map<String, dynamic>> fullTags() =>
        readTags?.call() ?? readPlaybackFileMetadataWithRetry(sourcePath);
    if (sourcePath.startsWith('network://')) {
      final metadata = await fullTags();
      return {'lyrics': metadata['lyrics']?.toString() ?? '', 'source': ''};
    }
    try {
      final result = await PlatformBridge.getLyricsLRCWithSource(
        '',
        trackName,
        artistName,
        filePath: sourcePath,
      ).timeout(const Duration(seconds: 5));
      if (hasUsableLyricsContent(result['lyrics']?.toString() ?? '')) {
        return result;
      }
    } catch (e) {
      _log.d('Local lyrics reader failed; trying playback metadata: $e');
    }
    final metadata = await fullTags().timeout(const Duration(seconds: 5));
    final lyrics = metadata['lyrics']?.toString() ?? '';
    if (hasUsableLyricsContent(lyrics)) return {'lyrics': lyrics, 'source': ''};
    // An Android document's .lrc file is out of the lyrics reader's reach.
    String? lrc;
    try {
      lrc = await const LyricsSidecarStore(
        extension: lrcExtension,
      ).read(sourcePath).timeout(const Duration(seconds: 5));
    } catch (e) {
      _log.d('Could not read the .lrc lyrics: $e');
    }
    return {
      'lyrics': lrc != null && hasUsableLyricsContent(lrc) ? lrc : lyrics,
      'source': '',
    };
  }

  /// Check for lyrics embedded in the audio file only (no network requests).
  /// Called automatically when the screen opens.
  Future<void> _checkEmbeddedLyrics([_ReadFullTags? readTags]) async {
    if (_lyricsLoading || !_fileExists) return;
    final generation = _metadataLoadGeneration;
    final sourcePath = cleanFilePath;
    if (!mounted) return;

    // After an edit the card keeps what it says until the file is read again.
    final again = _embeddedLyricsChecked || _lyrics != null;
    if (!again) {
      _setState(() {
        _lyricsLoading = true;
        _lyricsError = null;
        _isInstrumental = false;
        _lyricsSource = null;
      });
    }
    // An online search that started meanwhile has the last word.
    bool isWanted() =>
        _isCurrentSource(generation, sourcePath) && !(again && _lyricsLoading);

    try {
      final embeddedResult = await _readLocalLyrics(sourcePath, readTags);

      final embeddedLyrics = embeddedResult['lyrics']?.toString() ?? '';
      final embeddedSource = embeddedResult['source']?.toString() ?? '';

      if (!isWanted()) return;
      _lyricsChanged = false;
      final instrumental = isInstrumentalLyricsMarker(embeddedLyrics);
      final cleanLyrics = instrumental
          ? ''
          : cleanLyricsForDisplay(embeddedLyrics);
      _setState(() {
        _lyrics = cleanLyrics.isEmpty ? null : cleanLyrics;
        _rawLyrics = cleanLyrics.isEmpty ? null : embeddedLyrics;
        _lyricsEmbedded = instrumental || cleanLyrics.isNotEmpty;
        _lyricsSource = !_lyricsEmbedded
            ? null
            : embeddedSource.isNotEmpty
            ? embeddedSource
            : context.l10n.trackLyricsEmbeddedSource;
        _isInstrumental = instrumental;
        _lyricsError = null;
        _lyricsLoading = false;
        _embeddedLyricsChecked = true;
      });
    } catch (e) {
      if (isWanted()) {
        _lyricsChanged = false;
        _setState(() {
          _lyrics = null;
          _rawLyrics = null;
          _isInstrumental = false;
          _lyricsLoading = false;
          _embeddedLyricsChecked = true;
          _lyricsError = context.l10n.trackLyricsLoadFailed;
        });
      }
    }
  }

  /// Fetches lyrics from online providers. Only called by user action.
  /// With [checkEmbedded], lyrics embedded in an existing file win; the
  /// "Load Lyrics" button uses that.
  Future<void> _fetchLyrics({bool checkEmbedded = false}) async {
    if (_lyricsLoading) return;
    if (!checkEmbedded && _canEditMetadataFile) return _findLyrics();
    final sourcePath = cleanFilePath;
    // A swipe to another song while the lyrics load drops them.
    bool isCurrent() => mounted && sourcePath == cleanFilePath;

    _setState(() {
      _lyricsLoading = true;
      _lyricsError = null;
      _isInstrumental = false;
      _lyricsSource = null;
    });

    try {
      final durationMs = (duration ?? 0) * 1000;

      if (checkEmbedded && _fileExists) {
        final embeddedResult = await _readLocalLyrics(sourcePath);
        if (!isCurrent()) return;

        final embeddedLyrics = embeddedResult['lyrics']?.toString() ?? '';
        final embeddedSource = embeddedResult['source']?.toString() ?? '';

        final embeddedInstrumental = isInstrumentalLyricsMarker(embeddedLyrics);
        final cleanEmbeddedLyrics = cleanLyricsForDisplay(embeddedLyrics);
        if (embeddedInstrumental || cleanEmbeddedLyrics.isNotEmpty) {
          if (mounted) {
            _setState(() {
              _lyrics = embeddedInstrumental ? null : cleanEmbeddedLyrics;
              _rawLyrics = embeddedInstrumental ? null : embeddedLyrics;
              _lyricsSource = embeddedSource.isNotEmpty
                  ? embeddedSource
                  : context.l10n.trackLyricsEmbeddedSource;
              _lyricsEmbedded = true;
              _isInstrumental = embeddedInstrumental;
              _lyricsLoading = false;
              _embeddedLyricsChecked = true;
            });
          }
          return;
        }
      }

      final result = await PlatformBridge.getLyricsLRCWithSource(
        _spotifyId ?? '',
        trackName,
        artistName,
        filePath: null,
        durationMs: durationMs,
      ).timeout(const Duration(seconds: 20));

      final lrcText = result['lyrics']?.toString() ?? '';
      final source = result['source']?.toString() ?? '';
      final instrumental =
          (result['instrumental'] as bool? ?? false) ||
          isInstrumentalLyricsMarker(lrcText);
      final cleanLyrics = cleanLyricsForDisplay(lrcText);

      if (isCurrent()) {
        if (instrumental) {
          _setState(() {
            _lyrics = null;
            _rawLyrics = null;
            _isInstrumental = true;
            _lyricsSource = source.isNotEmpty ? source : null;
            _lyricsEmbedded = false;
            _lyricsLoading = false;
          });
        } else if (cleanLyrics.isEmpty) {
          _setState(() {
            _lyrics = null;
            _rawLyrics = null;
            _lyricsSource = null;
            _lyricsEmbedded = false;
            _lyricsError = context.l10n.trackLyricsNotAvailable;
            _lyricsLoading = false;
          });
        } else {
          _setState(() {
            _lyrics = cleanLyrics;
            _rawLyrics = lrcText;
            _lyricsSource = source.isNotEmpty ? source : null;
            _lyricsEmbedded = false;
            _lyricsLoading = false;
          });
        }
      }
    } on TimeoutException {
      if (isCurrent()) {
        _setState(() {
          _lyricsError = context.l10n.trackLyricsTimeout;
          _lyricsLoading = false;
        });
      }
    } catch (e) {
      if (isCurrent()) {
        _setState(() {
          _lyricsError = context.l10n.trackLyricsLoadFailed;
          _lyricsLoading = false;
        });
      }
    }
  }

  /// Shows what the providers have before anything is written: the lyrics are
  /// saved in the song once the person agrees to them.
  Future<void> _findLyrics() async {
    if (_isEmbedding) return;
    final sourcePath = cleanFilePath;
    final path = rawFilePath;
    await ref.read(settingsProvider.notifier).syncLyricsSettingsToBackend();
    if (!mounted || sourcePath != cleanFilePath) return;
    final found = await showLyricsFinder(
      context,
      LyricsFinderSong(
        title: trackName,
        artist: artistName,
        spotifyId: _spotifyId ?? '',
        durationMs: (duration ?? 0) * 1000,
        row: (id: _itemId, path: path),
        open: ref.read(settingsProvider).playerMode == 'internal'
            ? () => _openFile(context, path)
            : null,
      ),
      replaces: _lyricsEmbedded && (_lyrics?.isNotEmpty ?? false),
    );
    if (found == null || !mounted || sourcePath != cleanFilePath) return;
    final instrumental = isInstrumentalLyricsMarker(found.text);
    _setState(() {
      _lyrics = instrumental ? null : cleanLyricsForDisplay(found.text);
      _rawLyrics = instrumental ? null : found.text;
      _isInstrumental = instrumental;
      _lyricsSource = found.source;
      _lyricsEmbedded = false;
      _lyricsError = null;
    });
    await _embedLyrics(found.text);
  }

  /// Looks online for the words. The ones the song has stay where nothing
  /// better is found.
  Future<void> _lookForLyrics() async {
    if (_canEditMetadataFile) return _findLyrics();
    final (lyrics, raw, source, embedded) = (
      _lyrics,
      _rawLyrics,
      _lyricsSource,
      _lyricsEmbedded,
    );
    final generation = _metadataLoadGeneration;
    final sourcePath = cleanFilePath;
    await _fetchLyrics();
    if (!mounted || !_isCurrentSource(generation, sourcePath)) return;
    if (lyrics == null || (_lyrics != null && _lyricsError == null)) return;
    final message = _lyricsError ?? context.l10n.trackLyricsNotAvailable;
    _setState(() {
      _lyrics = lyrics;
      _rawLyrics = raw;
      _lyricsSource = source;
      _lyricsEmbedded = embedded;
      _isInstrumental = false;
      _lyricsError = null;
    });
    _showSnackBarMessage(message);
  }

  /// Writes [text], or else the lyrics on show, into the song's file.
  Future<void> _embedLyrics([String? text]) async {
    final rawLyrics = text ?? _rawLyrics;
    if (_isEmbedding || rawLyrics == null || !_fileExists) return;
    if (_isNetworkItem) {
      await _embedNetworkLyrics(rawLyrics);
      return;
    }

    _setState(() => _isEmbedding = true);
    // A swipe may show another song before the file work ends.
    final sourcePath = cleanFilePath;
    final isSafFile = _isSafFile;
    final fallbackMetadata = _buildFallbackMetadata();
    final artistTagMode = artistTagModeForExistingTags(
      ref.read(settingsProvider).artistTagMode,
    );

    final l10nFailedToWriteStorage = context.l10n.snackbarFailedToWriteStorage;
    final l10nFailedToEmbedLyrics = context.l10n.snackbarFailedToEmbedLyrics;
    final l10nUnsupportedFormat = context.l10n.snackbarUnsupportedAudioFormat;

    String? safTempPath;
    String? coverPath;

    try {
      var workingPath = sourcePath;
      final waits = isSafFile && await savePlayingLyrics(sourcePath, rawLyrics);

      if (isSafFile && !waits) {
        safTempPath = await PlatformBridge.copyContentUriToTemp(sourcePath);
        if (safTempPath == null || safTempPath.isEmpty) {
          throw Exception('Failed to access SAF file');
        }
        workingPath = safTempPath;
      }

      final lower = workingPath.toLowerCase();
      final isFlac = lower.endsWith('.flac');
      final isMp3 = lower.endsWith('.mp3');
      final isOpus = lower.endsWith('.opus') || lower.endsWith('.ogg');
      final isM4A = lower.endsWith('.m4a') || lower.endsWith('.aac');

      bool success = false;
      String? error;

      if (waits) {
        success = true;
      } else if (isFlac) {
        final result = await PlatformBridge.embedLyricsToFile(
          workingPath,
          rawLyrics,
        );
        success = result['success'] == true;
        if (!success) {
          error = userFacingErrorMessage(
            result['error'],
            fallback: l10nFailedToEmbedLyrics,
          );
        }
      } else if (isMp3 || isM4A) {
        // The native editor replaces just the lyrics frame or atom. Rebuilding
        // all tags from the displayed values would lose unrecognized fields.
        final saved = await MetadataPersistenceService.saveOnce(
          MetadataSaveRequest(
            filePath: workingPath,
            metadata: {'lyrics': rawLyrics},
            artistTagMode: artistTagMode,
            preserveUnspecifiedTags: true,
          ),
          stagedCopy: isSafFile,
        );
        success = saved.failure == null;
        if (!success) error = l10nFailedToEmbedLyrics;
      } else if (isOpus) {
        final metadata = fallbackMetadata;
        try {
          final result = await PlatformBridge.readFileMetadata(workingPath);
          if (result['error'] == null) {
            // Map separately so a non-explicit file keeps the fallback advisory.
            final mapped = <String, String>{};
            mergePlatformMetadataForTagEmbed(target: mapped, source: result);
            metadata.addAll(mapped);
          }
        } catch (e) {
          _log.w('Failed reading file metadata before lyrics embed: $e');
        }

        metadata['LYRICS'] = rawLyrics;
        metadata['UNSYNCEDLYRICS'] = rawLyrics;

        try {
          final tempDir = await getTemporaryDirectory();
          final coverOutput =
              '${tempDir.path}${Platform.pathSeparator}lyrics_cover_${DateTime.now().millisecondsSinceEpoch}.jpg';
          final coverResult = await PlatformBridge.extractCoverToFile(
            workingPath,
            coverOutput,
          );
          if (coverResult['error'] == null) {
            coverPath = coverOutput;
          }
        } catch (_) {}

        final ffmpegResult = await FFmpegMetadata.embedMetadataToOpus(
          opusPath: workingPath,
          coverPath: coverPath,
          metadata: metadata,
          artistTagMode: artistTagMode,
          preserveMetadata: true,
        );
        success = ffmpegResult != null;
        if (!success) error = l10nFailedToEmbedLyrics;
      } else {
        error = l10nUnsupportedFormat;
      }

      if (success && isSafFile && !waits) {
        success = await PlatformBridge.writeTempToSaf(workingPath, sourcePath);
        if (success) {
          await SourceMetadataEvents.instance.publish(sourcePath);
        } else {
          error = l10nFailedToWriteStorage;
        }
      }

      if (mounted) {
        if (success) {
          _setState(() {
            if (sourcePath == cleanFilePath) _lyricsEmbedded = true;
            _isEmbedding = false;
          });
          showAppSnackBar(
            context,
            content: Text(context.l10n.trackLyricsEmbedded),
          );
        } else {
          _setState(() => _isEmbedding = false);
          showAppSnackBar(
            context,
            content: Text(error ?? context.l10n.snackbarFailedToEmbedLyrics),
          );
        }
      }
    } catch (e) {
      if (mounted) {
        _setState(() => _isEmbedding = false);
        showAppSnackBar(
          context,
          content: Text(context.l10n.snackbarError(context.friendlyError(e))),
        );
      }
    } finally {
      if (coverPath != null) {
        try {
          await File(coverPath).delete();
        } catch (_) {}
      }
      if (safTempPath != null) {
        try {
          await File(safTempPath).delete();
        } catch (_) {}
      }
    }
  }

  Future<void> _embedNetworkLyrics(String lyrics) async {
    if (!_canEditMetadataFile) return;
    final sourcePath = cleanFilePath;
    final instrumental = isInstrumentalLyricsMarker(lyrics);
    final artistTagMode = artistTagModeForExistingTags(
      ref.read(settingsProvider).artistTagMode,
    );
    _setState(() => _isEmbedding = true);
    try {
      final before = _reEnrichItem();
      final saved = await MetadataPersistenceService.saveOnce(
        MetadataSaveRequest(
          filePath: sourcePath,
          metadata: {'lyrics': lyrics},
          artistTagMode: artistTagMode,
          preserveUnspecifiedTags: true,
        ),
      );
      if (saved.failure != null) {
        throw saved.error ??
            StateError('Could not save lyrics to network storage');
      }
      final readback = await readPlaybackFileMetadataWithRetry(sourcePath);
      if (!mounted || cleanFilePath != sourcePath) return;
      final refreshed = partialMetadataReadback(
        readback,
        stored: before.toJson(),
        previousTags: _editedMetadata,
        edits: {'lyrics': lyrics},
      );
      _setState(() {
        _editedMetadata = refreshed;
        _tagsChanged = false;
        _rawLyrics = instrumental ? null : lyrics;
        _lyrics = instrumental ? null : cleanLyricsForDisplay(lyrics);
        _lyricsEmbedded = true;
        _embeddedLyricsChecked = true;
      });
      await _syncNetworkLibraryMetadata(refreshed);
      if (!mounted || cleanFilePath != sourcePath) return;
      _markMetadataChanged();
      showAppSnackBar(context, content: Text(context.l10n.trackLyricsEmbedded));
    } catch (error) {
      if (mounted && cleanFilePath == sourcePath) {
        showAppSnackBar(
          context,
          content: Text(
            context.friendlyError(
              error,
              fallback: context.l10n.snackbarFailedToEmbedLyrics,
            ),
          ),
        );
      }
    } finally {
      // Also after a swipe: the next song's Embed waits for this flag.
      _setState(() => _isEmbedding = false);
    }
  }

  String _sanitizeFileNameSegment(String value) {
    var sanitized = value
        .replaceAll(_TrackMetadataScreenState._invalidFileNameChars, '_')
        .trim();
    sanitized = sanitized.replaceAll(
      _TrackMetadataScreenState._leadingOrTrailingDots,
      '',
    );
    sanitized = sanitized.replaceAll(
      _TrackMetadataScreenState._multiUnderscore,
      '_',
    );
    if (sanitized.isEmpty) {
      return 'untitled';
    }
    return sanitized;
  }

  String _buildSaveBaseName() {
    final artist = _sanitizeFileNameSegment(artistName);
    final track = _sanitizeFileNameSegment(trackName);
    return '$artist - $track';
  }

  String _getFileDirectory() {
    if (isContentUri(cleanFilePath)) {
      // SAF URIs don't have a filesystem parent directory
      return '';
    }
    final file = File(cleanFilePath);
    return file.parent.path;
  }

  bool get _isSafFile => isContentUri(cleanFilePath);

  /// A folder the user chose, as a SAF tree on Android and otherwise a path,
  /// with a security-scoped bookmark on iOS. Null when they cancel.
  Future<({String? treeUri, String? path, String? bookmark})?>
  _pickSidecarFolder() async {
    switch (defaultTargetPlatform) {
      case TargetPlatform.android:
        final picked = await PlatformBridge.pickSafTree();
        final treeUri = picked?['tree_uri'] as String? ?? '';
        if (treeUri.isEmpty) return null;
        return (treeUri: treeUri, path: null, bookmark: null);
      case TargetPlatform.iOS:
        final picked = await PlatformBridge.pickIosDirectory();
        if (picked == null) return null;
        return (treeUri: null, path: picked.path, bookmark: picked.bookmark);
      default:
        final path = await pickDesktopDirectoryPath();
        if (path == null) return null;
        return (treeUri: null, path: path, bookmark: null);
    }
  }

  String _networkSidecarSource(String fileName) {
    final uri = Uri.parse(cleanFilePath);
    final folder = uri.pathSegments.take(uri.pathSegments.length - 1);
    return NetworkStorageService.source(
      uri.host,
      [...folder, fileName].join('/'),
    );
  }

  /// Writes `baseName.extension` as a sidecar of the current track.
  ///
  /// `writeTo` renders the file at the given path and returns the bridge
  /// result, or null when it has already told the user why nothing was
  /// written. SAF and network tracks are rendered into a temp directory and
  /// published to the download tree or the scanned audio document's parent,
  /// or uploaded to the song's NAS folder, replacing a file of that name as
  /// a local save does; filesystem tracks are written next to the audio
  /// file. Once the audio file is gone, its old folder says nothing about
  /// where the song went, so the user picks the folder instead.
  /// Exceptions propagate to the caller.
  Future<void> _publishSidecarFile({
    required String baseName,
    required String tempDirPrefix,
    required String extension,
    required String mimeType,
    required String Function() successMessage,
    required bool hideCurrentSnackBar,
    required Future<Map<String, dynamic>?> Function(String outputPath) writeTo,
  }) async {
    void showMessage(String message) {
      showAppSnackBar(context, content: Text(message));
    }

    final fileName = '$baseName.$extension';
    final hasFile = _fileExists;
    final folder = hasFile ? null : await _pickSidecarFolder();
    if (!mounted) return;
    if (!hasFile && folder == null) {
      if (hideCurrentSnackBar) {
        ScaffoldMessenger.of(context).hideCurrentSnackBar();
      }
      return;
    }

    // Renders the file in a temp directory for `publish`, which says whether
    // it reached its place.
    Future<void> publishFromTemp(
      Future<bool> Function(String tempOutput) publish,
    ) async {
      final tempDir = await Directory.systemTemp.createTemp(tempDirPrefix);
      final tempOutput = '${tempDir.path}${Platform.pathSeparator}$fileName';
      try {
        final result = await writeTo(tempOutput);
        if (result == null) return;
        if (result['error'] != null) {
          if (mounted) {
            showMessage(
              context.l10n.trackSaveFailed(
                context.friendlyError(result['error']),
              ),
            );
          }
          return;
        }
        final published = await publish(tempOutput);
        if (mounted) {
          showMessage(
            published
                ? successMessage()
                : context.l10n.trackSaveFailed(
                    context.l10n.trackNoFolderAccess,
                  ),
          );
        }
      } finally {
        try {
          await tempDir.delete(recursive: true);
        } catch (_) {}
      }
    }

    if (folder == null && _isNetworkItem) {
      await publishFromTemp((tempOutput) async {
        await NetworkFileEditor.instance.saveSidecar(
          _networkSidecarSource(fileName),
          File(tempOutput),
        );
        return true;
      });
      return;
    }

    if (folder == null ? _isSafFile : folder.treeUri != null) {
      final audioUri = cleanFilePath;
      final treeUri = folder?.treeUri ?? _downloadItem?.downloadTreeUri;
      final relativeDir = folder == null
          ? _downloadItem?.safRelativeDir ?? ''
          : '';
      await publishFromTemp((tempOutput) async {
        final safUri = treeUri != null && treeUri.isNotEmpty
            ? await PlatformBridge.createSafFileFromPath(
                treeUri: treeUri,
                relativeDir: relativeDir,
                fileName: fileName,
                mimeType: mimeType,
                srcPath: tempOutput,
              )
            : await PlatformBridge.writeSafSidecarFromPath(
                audioUri: audioUri,
                fileName: fileName,
                mimeType: mimeType,
                srcPath: tempOutput,
              );
        return safUri != null && safUri.isNotEmpty;
      });
      return;
    }

    final bookmark = folder?.bookmark;
    final access = bookmark == null
        ? null
        : await PlatformBridge.startAccessingIosBookmark(bookmark);
    if (bookmark != null && access == null) {
      if (mounted) {
        showMessage(
          context.l10n.trackSaveFailed(context.l10n.trackNoFolderAccess),
        );
      }
      return;
    }
    final dir = access?.path ?? folder?.path ?? _getFileDirectory();
    final outputPath = '$dir${Platform.pathSeparator}$fileName';

    final Map<String, dynamic>? result;
    try {
      result = await writeTo(outputPath);
    } finally {
      if (access != null) {
        await PlatformBridge.stopAccessingIosBookmark(access);
      }
    }
    if (result == null) {
      return;
    }

    if (mounted) {
      if (result['error'] != null) {
        showMessage(
          context.l10n.trackSaveFailed(context.friendlyError(result['error'])),
        );
      } else {
        showMessage(successMessage());
      }
    }
  }

  Future<void> _saveCoverArt() async {
    try {
      final baseName = _buildSaveBaseName();
      final audioPath = cleanFilePath;
      final coverUrl = _coverUrl;
      final cachedCover = _embeddedCoverPreviewPath ?? _localCoverPath;
      final hasFile = _fileExists;
      final networkFile = _isNetworkItem;

      Future<bool> copyCover(String? path, String outputPath) async {
        if (path == null || path.isEmpty) return false;
        final uri = Uri.tryParse(path);
        final file = uri?.scheme == 'file' ? File.fromUri(uri!) : File(path);
        if (!await file.exists() || await file.length() == 0) return false;
        if (file.absolute.path != File(outputPath).absolute.path) {
          await file.copy(outputPath);
        }
        return true;
      }

      await _publishSidecarFile(
        baseName: baseName,
        tempDirPrefix: 'cover_',
        extension: 'jpg',
        mimeType: 'image/jpeg',
        successMessage: () => context.l10n.trackCoverSaved(baseName),
        hideCurrentSnackBar: false,
        writeTo: (outputPath) async {
          Map<String, dynamic>? result;
          if (networkFile) {
            // The artwork embedded in the NAS file, as Now Playing reads it.
            try {
              final metadata = await readPlaybackFileMetadataWithRetry(
                audioPath,
              );
              final embedded = metadata['cover_path']?.toString();
              if (await copyCover(embedded, outputPath)) {
                return {'success': true};
              }
            } catch (e) {
              _log.d('Could not read the network cover: $e');
            }
            if (coverUrl != null && coverUrl.isNotEmpty) {
              result = await PlatformBridge.downloadCoverToFile(
                coverUrl,
                outputPath,
              );
            }
          } else if (hasFile) {
            // Imported files carry their own embedded artwork as well.
            result = await PlatformBridge.extractCoverToFile(
              audioPath,
              outputPath,
            );
            if (result['error'] != null &&
                coverUrl != null &&
                coverUrl.isNotEmpty) {
              result = await PlatformBridge.downloadCoverToFile(
                coverUrl,
                outputPath,
              );
            }
          } else if (coverUrl != null && coverUrl.isNotEmpty) {
            result = await PlatformBridge.downloadCoverToFile(
              coverUrl,
              outputPath,
            );
          }
          if ((result == null || result['error'] != null) &&
              await copyCover(cachedCover, outputPath)) {
            return {'success': true};
          }
          if (result == null && mounted) {
            showAppSnackBar(
              context,
              content: Text(context.l10n.trackCoverNoSource),
            );
          }
          return result;
        },
      );
    } catch (e) {
      if (mounted) {
        showAppSnackBar(
          context,
          content: Text(context.l10n.trackSaveFailed(context.friendlyError(e))),
        );
      }
    }
  }

  Future<void> _saveLyrics() async {
    try {
      final baseName = _buildSaveBaseName();
      final durationMs = (duration ?? 0) * 1000;
      if (mounted) {
        showAppSnackBar(
          context,
          content: Text(context.l10n.trackSaveLyricsProgress),
        );
      }

      final networkFile = _isNetworkItem;
      await _publishSidecarFile(
        baseName: baseName,
        tempDirPrefix: 'lyrics_',
        extension: 'lrc',
        mimeType: 'application/octet-stream',
        successMessage: () => context.l10n.trackLyricsSaved(baseName),
        hideCurrentSnackBar: true,
        writeTo: (outputPath) async {
          if (networkFile) {
            // The native writer reads only files on this device, so the
            // lyrics the NAS file holds are written here, as it would.
            try {
              final stored = await _readLocalLyrics(cleanFilePath);
              final lyrics = stored['lyrics']?.toString() ?? '';
              if (hasUsableLyricsContent(lyrics)) {
                await File(outputPath).writeAsString(lyrics);
                return {'success': true};
              }
            } catch (e) {
              _log.d('Could not read the network lyrics: $e');
            }
          }
          return PlatformBridge.fetchAndSaveLyrics(
            trackName: trackName,
            artistName: artistName,
            spotifyId: _spotifyId ?? '',
            durationMs: durationMs,
            outputPath: outputPath,
            audioFilePath: _fileExists && !networkFile ? cleanFilePath : '',
          );
        },
      );
    } catch (e) {
      if (mounted) {
        showAppSnackBar(
          context,
          content: Text(context.l10n.trackSaveFailed(context.friendlyError(e))),
        );
      }
    }
  }

  Future<void> _reEnrichMetadata() async {
    if (!_fileExists) return;
    final covers = MetadataCoverResources();
    try {
      await SheetFlow.run(context, (flow) async {
        try {
          await _reEnrichSteps(flow, covers);
        } catch (error) {
          if (!mounted) return;
          await _reEnrichResult(
            flow,
            context.l10n.trackSaveFailed(context.friendlyError(error)),
          );
        }
      }, dialogSize: AppDialogSize.wide);
    } finally {
      await covers.dispose();
    }
  }

  /// Search, results, review and writing, each with the way back to the one
  /// before it.
  Future<void> _reEnrichSteps(
    SheetFlow flow,
    MetadataCoverResources covers,
  ) async {
    final container = ProviderScope.containerOf(context, listen: false);
    final settings = ref.read(settingsProvider);
    final artistTagMode = settings.artistTagMode;
    final l10n = context.l10n;
    final source = cleanFilePath;
    final item = _reEnrichItem();
    final title = l10n.trackReEnrich;
    final song = [
      trackName,
      artistName,
    ].where((value) => value.trim().isNotEmpty).join(' · ');

    final durationMs = (duration ?? 0) * 1000;
    final request = <String, dynamic>{
      'file_path': source,
      'cover_url': _coverUrl ?? '',
      'cover_max_dimension': settings.embeddedCoverMaxDimension,
      'embed_lyrics': settings.embedLyrics,
      'lyrics_mode': settings.lyricsMode,
      'artist_tag_mode': artistTagMode,
      'spotify_id': _spotifyId ?? '',
      'track_name': trackName,
      'artist_name': artistName,
      'album_name': albumName,
      'album_artist': albumArtist ?? '',
      'track_number': trackNumber ?? 0,
      'total_tracks': totalTracks ?? 0,
      'disc_number': discNumber ?? 0,
      'total_discs': totalDiscs ?? 0,
      'release_date': releaseDate ?? '',
      'isrc': isrc ?? '',
      'genre': genre ?? '',
      'label': label ?? '',
      'copyright': copyright ?? '',
      'composer': composer ?? '',
      'duration_ms': durationMs,
      'search_online': true,
      'replace_release_metadata': allowsReleaseIdentityReplacement(
        ReEnrichOperationScope.singleFile,
      ),
    };

    // A common title also finds other songs, so the person picks the result
    // instead of the search guessing for them. The list comes from every
    // provider, unlike a batch, which stops at the first confident one.
    final preview = await flow.wait(
      ref
          .read(settingsProvider.notifier)
          .syncLyricsSettingsToBackend()
          .then(
            (_) => PlatformBridge.reEnrichFile({
              ...request,
              'preview_only': true,
              'include_candidates': true,
            }),
          ),
      title: title,
      subtitle: song,
      label: l10n.trackReEnrichSearching,
    );
    if (preview == null || !mounted) return;
    final candidates = reEnrichCandidates(preview['candidates']);
    if (candidates.isEmpty) {
      await _reEnrichResult(flow, l10n.reEnrichNoResults);
      return;
    }

    // The pick is previewed, reviewed change by change and written through
    // the Library's re-enrich path, which saves the song's previous state.
    final runner = BatchReEnrichRunner(
      sourceTrackIds: {item.id: ?_spotifyId},
      saveMotionArtwork: (item, metadata) => saveReEnrichedMotionArtwork(
        container,
        metadata: metadata,
        albumName: item.albumName,
        artistName: item.artistName,
      ),
      beginPhase: () async {
        final settings = ref.read(settingsProvider);
        await ref
            .read(settingsProvider.notifier)
            .syncLyricsSettingsToBackend(settings: settings);
        return settings;
      },
    );
    final providerName = reEnrichProviderNames(ref.read(extensionProvider));
    final results = flow.step<Map<String, dynamic>>(
      (_) => reEnrichCandidatePage(
        candidates: candidates,
        title: title,
        subtitle: song,
        providerName: providerName,
      ),
      otherwise: () => showReEnrichCandidateSheet(
        context,
        candidates: candidates,
        title: title,
        subtitle: song,
        providerName: providerName,
      ),
    );
    while (true) {
      final chosen = await results.ask();
      if (chosen == null || !mounted) return;
      final looked = await flow.wait(
        runner
            .choose(
              BatchReEnrichPreview(
                item: item,
                updateFields: ReEnrichFields.all,
                enrichedMetadata: const {},
                changes: const [],
                candidates: candidates,
              ),
              chosen,
            )
            .then<({BatchReEnrichPreview? picked, Object? error})>(
              (picked) => (picked: picked, error: null),
              onError: (Object error) => (picked: null, error: error),
            ),
        title: title,
        subtitle: song,
        label: l10n.trackReEnrichSearching,
      );
      if (!mounted) return;
      // Given up: the results again.
      if (looked == null) continue;
      final picked = looked.picked;
      if (picked == null || picked.changes.isEmpty) {
        final answer = await _reEnrichResult(
          flow,
          picked == null
              ? l10n.trackSaveFailed(context.friendlyError(looked.error))
              : l10n.trackReEnrichAlreadyMatches,
        );
        if (answer == null) continue;
        return;
      }
      if (await _reviewReEnrich(
        flow,
        runner,
        picked,
        source: source,
        subtitle: song,
        loadCovers: (preview) => loadReEnrichReviewCovers(
          covers,
          preview,
          maxDimension: settings.embeddedCoverMaxDimension,
        ),
      )) {
        return;
      }
    }
  }

  /// Shows what [picked] changes and writes it. False when the person went
  /// back to the results.
  Future<bool> _reviewReEnrich(
    SheetFlow flow,
    BatchReEnrichRunner runner,
    BatchReEnrichPreview picked, {
    required String source,
    required String subtitle,
    required ReEnrichCoverLoader loadCovers,
  }) async {
    final l10n = context.l10n;
    final providerName = reEnrichProviderNames(ref.read(extensionProvider));
    final review = flow.step<List<BatchReEnrichPreview>>(
      (_) => ReEnrichReviewPage(
        previews: [picked],
        onChoose: runner.choose,
        providerName: providerName,
        chooseFields: true,
        loadCovers: loadCovers,
      ),
      otherwise: () => showReEnrichReviewSheet(
        context,
        previews: [picked],
        onChoose: runner.choose,
        providerName: providerName,
        chooseFields: true,
        loadCovers: loadCovers,
      ),
    );
    while (true) {
      final reviewed = (await review.ask())?.singleOrNull;
      if (!mounted) return true;
      if (reviewed == null) return false;
      if (reviewed.changes.isEmpty) return true;

      var result = const <String, dynamic>{};
      Object? failure;
      Future<int> write() async {
        final written = await runner.apply(
          [reviewed],
          shouldStop: () => !mounted,
          onProgress: (_, _) {},
          onResult: (value) => result = value,
          onFailed: (_, error) => failure = error,
        );
        if (written == 0 || !mounted) return written;
        await _reloadAfterReEnrichWrite(
          source,
          beforeApply: reviewed.item,
          hasLyrics:
              hasUsableLyricsContent(
                (result['lyrics'] ?? result['lyrics_lrc'])?.toString() ?? '',
              )
              ? true
              : null,
        );
        return written;
      }

      final written = await flow.work(
        write(),
        title: l10n.trackReEnrich,
        subtitle: subtitle,
        label: l10n.trackReEnrichProgress,
      );
      if (!mounted) return true;
      if (written == 0) {
        final answer = await _reEnrichResult(
          flow,
          l10n.trackSaveFailed(
            context.friendlyError(
              failure,
              fallback: l10n.metadataSaveFailedFfmpeg,
            ),
          ),
        );
        if (answer == null) continue;
        return true;
      }
      final message = reEnrichCompletionMessage(l10n, result);
      if (runner.undoSources.isEmpty) {
        await _reEnrichDone(flow, message);
        return true;
      }
      final undo = await _reEnrichResult(
        flow,
        message,
        undoLabel: l10n.trackReEnrichUndoAction,
        last: true,
      );
      if (undo == true && mounted && source == cleanFilePath) {
        await _restoreReEnrich(flow, batch: runner.undoBatch);
      }
      return true;
    }
  }

  /// Says how a re-enrich ended, over the menus: true to undo it, null to
  /// go back a page. A dialog once its sheet is closed.
  Future<bool?> _reEnrichResult(
    SheetFlow flow,
    String message, {
    String? undoLabel,
    bool last = false,
  }) {
    Future<bool> dialog() => showReEnrichResultDialog(
      context,
      message: message,
      undoLabel: undoLabel,
    );
    if (!flow.isOpen) return dialog();
    return flow
        .step<bool>(
          (context) => ReEnrichResultPage(
            title: context.l10n.trackReEnrich,
            message: message,
            undoLabel: undoLabel,
          ),
          otherwise: dialog,
          last: last,
        )
        .ask();
  }

  /// Says what is done and leaves nothing to do.
  Future<void> _reEnrichDone(SheetFlow flow, String message) async {
    if (!flow.hasPages) {
      await showReEnrichResultDialog(context, message: message);
      return;
    }
    flow.close();
    showAppSnackBar(context, content: Text(message));
  }

  /// The song as re-enrich compares and writes it: what this page shows.
  LocalLibraryItem _reEnrichItem() => LocalLibraryItem(
    id: _itemId,
    trackName: trackName,
    artistName: artistName,
    albumName: albumName,
    albumArtist: albumArtist,
    filePath: cleanFilePath,
    coverPath: _localCoverPath ?? _coverUrl,
    scannedAt: DateTime.now(),
    isrc: isrc,
    trackNumber: trackNumber,
    totalTracks: totalTracks,
    discNumber: discNumber,
    totalDiscs: totalDiscs,
    duration: duration,
    releaseDate: releaseDate,
    genre: genre,
    composer: composer,
    label: label,
    copyright: copyright,
    explicit: isExplicit,
    hasLyrics: _lyricsEmbedded,
    format: _storedAudioFormat,
  );

  Future<void> _reloadAfterReEnrichWrite(
    String sourcePath, {
    LocalLibraryItem? beforeApply,
    bool? hasLyrics,
    Map<String, dynamic>? previous,
  }) async {
    final generation = _metadataLoadGeneration;
    if (!_isCurrentSource(generation, sourcePath)) return;
    Map<String, dynamic>? tags;
    try {
      final refreshed = await readPlaybackFileMetadataWithRetry(sourcePath);
      if (!_isCurrentSource(generation, sourcePath)) return;
      if (refreshed['error'] == null) {
        // Undo can intentionally remove a newly added tag. Only merge when
        // applying changes, where an empty value never requests deletion.
        final updated = beforeApply == null
            ? refreshed
            : partialMetadataReadback(
                refreshed,
                stored: beforeApply.toJson(),
                previousTags: _editedMetadata,
              );
        tags = updated;
        _setState(() {
          _editedMetadata = updated;
          _tagsChanged = false;
        });
        if (_isNetworkItem) await _syncNetworkLibraryMetadata(updated);
      }
    } catch (error) {
      _log.w('Could not read the song after re-enrich: $error');
    }
    if (!_isCurrentSource(generation, sourcePath)) return;
    if (!_isNetworkItem) await _refreshEmbeddedCoverPreview(force: true);
    if (!_isCurrentSource(generation, sourcePath)) return;
    _markMetadataChanged();
    await _checkEmbeddedLyrics(tags == null ? null : () async => tags!);
    if (!_isCurrentSource(generation, sourcePath)) return;
    await _syncDownloadHistoryMetadata(
      tags: tags,
      previous: previous,
      hasLyrics: hasLyrics,
    );
    if (_isCurrentSource(generation, sourcePath)) await _refreshReEnrichUndo();
  }

  /// Whether this song has a state saved before its last re-enrich.
  Future<void> _refreshReEnrichUndo() async {
    final source = cleanFilePath;
    final available =
        _fileExists && await ReEnrichUndo.instance.canUndo(source);
    if (mounted &&
        source == cleanFilePath &&
        available != _reEnrichUndoAvailable) {
      _setState(() => _reEnrichUndoAvailable = available);
    }
  }

  /// Restores the song's metadata from before its last re-enrich.
  Future<void> _undoReEnrich({bool confirm = true}) =>
      SheetFlow.run(context, (flow) async {
        final l10n = context.l10n;
        final question = flow.question(
          title: l10n.trackReEnrichUndoConfirmTitle,
          message: l10n.trackReEnrichUndoConfirmMessage,
          confirmLabel: l10n.trackReEnrichUndoAction,
        );
        if (confirm && !(await question.ask() ?? false)) return;
        if (mounted) await _restoreReEnrich(flow);
      });

  /// With [batch], only a state that run saved is restored.
  Future<void> _restoreReEnrich(SheetFlow flow, {String? batch}) async {
    final l10n = context.l10n;
    final source = cleanFilePath;
    final previous = _editedMetadata;
    Future<ReEnrichUndoResult> restore() async {
      final result = await ReEnrichUndo.instance.restore(
        source,
        artistTagMode: artistTagModeForExistingTags(
          ref.read(settingsProvider).artistTagMode,
        ),
        batch: batch,
      );
      if (!mounted) return result;
      if (result.restored) {
        await _reloadAfterReEnrichWrite(source, previous: previous);
      } else {
        await _refreshReEnrichUndo();
      }
      return result;
    }

    final result = flow.hasPages
        ? await flow.work(
            restore(),
            title: l10n.trackReEnrichUndo,
            label: l10n.trackReEnrichUndoProgress,
          )
        : await restore();
    if (!mounted) return;
    await _reEnrichDone(flow, switch (result.outcome) {
      ReEnrichUndoOutcome.restored => l10n.trackReEnrichUndoDone,
      ReEnrichUndoOutcome.coverKept =>
        '${l10n.trackReEnrichUndoDone}\n${l10n.trackReEnrichUndoCoverKept}',
      _ => l10n.trackSaveFailed(context.friendlyError(result.error)),
    });
  }

  /// Stores what the file now says: [tags] were read back from it, and
  /// [previous] holds what it said before.
  Future<void> _syncDownloadHistoryMetadata({
    Map<String, dynamic>? tags,
    Map<String, dynamic>? previous,
    bool? hasLyrics,
  }) async {
    final resolvedHasLyrics =
        hasLyrics ?? (_embeddedLyricsChecked ? _lyricsEmbedded : null);
    if (_localLibraryItem case final item?) {
      final generation = _metadataLoadGeneration;
      final path = cleanFilePath;
      final library = ref.read(localLibraryProvider.notifier);
      try {
        final hasTags = tags != null && !_isNetworkItem && !_isCueVirtualTrack;
        final edited =
            (hasTags
                    ? item.withFileTags(
                        tags,
                        fileName: _extractFileNameFromPathOrUri(item.filePath),
                      )
                    : item)
                .withAudioMetadata(
                  explicit: isExplicit,
                  hasLyrics: resolvedHasLyrics,
                );
        if (hasTags) {
          final updated = await LibraryDatabase.instance.updateFileTags(
            edited,
            explicit: parseExplicitFlag(tags['explicit']),
            hasLyrics: resolvedHasLyrics,
          );
          if (!updated) return;
        } else {
          await LibraryDatabase.instance.updateAudioMetadata(
            item.id,
            explicit: edited.explicit,
            hasLyrics: resolvedHasLyrics,
          );
        }
        if (_isCurrentSource(generation, path) &&
            identical(item, _localLibraryItem)) {
          _setState(() => _currentLocalLibraryItem = edited);
        }
        if (hasTags) {
          await library.refreshEditedTags();
        } else {
          library.notifyTrackMetadataChanged();
        }
      } catch (e) {
        _log.w('Failed to sync local library metadata: $e');
      }
      return;
    }
    if (_downloadItem == null) return;

    String? normalizedOrNull(String? value) {
      if (value == null) return null;
      final trimmed = value.trim();
      if (trimmed.isEmpty) return null;
      return trimmed;
    }

    bool hasTag(Map<String, dynamic> values, String key) =>
        !const {'', '0'}.contains(values[key]?.toString().trim() ?? '');
    final item = _downloadItem!;
    // Only a tag that was there and is gone; one the file never had stays.
    final cleared = {
      if (tags != null && previous != null)
        for (final MapEntry(key: tag, value: field)
            in optionalTagFields.entries)
          if (hasTag(previous, tag) && !hasTag(tags, tag)) field,
    };
    if (cleared.isNotEmpty) {
      _setState(() => _currentDownloadItem = item.without(cleared));
    }
    String? text(String field, String? value) =>
        cleared.contains(field) ? '' : normalizedOrNull(value);
    int? number(String field, int? value) =>
        cleared.contains(field) ? 0 : value;

    try {
      await ref
          .read(downloadHistoryProvider.notifier)
          .updateMetadataForItem(
            id: item.id,
            trackName: trackName,
            artistName: artistName,
            albumName: albumName,
            albumArtist: text('albumArtist', albumArtist),
            isrc: text('isrc', isrc),
            trackNumber: number('trackNumber', trackNumber),
            totalTracks: number('totalTracks', totalTracks),
            discNumber: number('discNumber', discNumber),
            totalDiscs: number('totalDiscs', totalDiscs),
            releaseDate: text('releaseDate', releaseDate),
            genre: text('genre', genre),
            composer: text('composer', composer),
            label: text('label', label),
            copyright: text('copyright', copyright),
            explicit: isExplicit,
            hasLyrics: resolvedHasLyrics,
            lyricsMetadataScanVersion: resolvedHasLyrics == null ? null : 1,
          );
    } catch (e) {
      _log.w('Failed to sync download history metadata: $e');
    }
  }
}

/// The lyrics in a box that scrolls. It scrolls on its own: while the page
/// turns, the song before still shows its words.
class _LyricsBox extends StatefulWidget {
  const _LyricsBox(
    this.words, {
    required this.fade,
    this.thumbVisibility,
    this.style,
  });

  final String words;
  final double fade;
  final bool? thumbVisibility;
  final TextStyle? style;

  @override
  State<_LyricsBox> createState() => _LyricsBoxState();
}

class _LyricsBoxState extends State<_LyricsBox> {
  final _scroll = ScrollController();

  @override
  void dispose() {
    _scroll.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => ConstrainedBox(
    constraints: const BoxConstraints(maxHeight: 300),
    child: ScrollEdgeFade(
      size: widget.fade,
      fadeContent: true,
      child: Scrollbar(
        controller: _scroll,
        thumbVisibility: widget.thumbVisibility,
        child: SingleChildScrollView(
          controller: _scroll,
          child: SizedBox(
            width: double.infinity,
            child: Text(widget.words, style: widget.style),
          ),
        ),
      ),
    ),
  );
}
