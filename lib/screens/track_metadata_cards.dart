part of 'track_metadata_screen.dart';

/// Content width, inside the page padding, at which the cards split into two
/// columns of about 470 or more each.
const double _trackMetadataTwoColumnMinWidth = 960;

/// The content width for a window [width]: the reading width on phones and
/// small windows, wide enough for the two columns once they fit.
double _trackMetadataContentMaxWidth(double width) =>
    width >= _trackMetadataTwoColumnMinWidth + 32
    ? math.min(width, desktopMaterialContentMaxWidth)
    : adaptiveContentMaxWidth(width);

/// Inner padding of a section, the same as the analysis cards below them.
const double _trackMetadataSectionPadding = 20;

/// The song's facts by the section that shows them. [all] keeps them in
/// reading order for Copy all.
typedef _MetadataFacts = ({
  List<_MetadataItem> tags,
  List<_MetadataItem> release,
  List<_MetadataItem> audio,
  List<_MetadataItem> file,
  List<_MetadataItem> all,
});

extension _TrackMetadataCards on _TrackMetadataScreenState {
  Widget _buildAnimatedTrackContent(
    BuildContext context,
    WidgetRef ref,
    ColorScheme colorScheme,
  ) {
    final currentKey = ValueKey<String>('metadata_content_$_itemId');
    final incoming = AppMotion.effects(
      context,
      AppMotionSpec(context.tokens.motionMedium, Curves.easeOutCubic),
    );
    final outgoing = AppMotion.effectsFast(
      context,
      AppMotionSpec(context.tokens.motionFast, Curves.easeInCubic),
    );
    return AnimatedSwitcher(
      duration: incoming.duration,
      reverseDuration: outgoing.duration,
      switchInCurve: incoming.curve,
      switchOutCurve: outgoing.leaving,
      layoutBuilder: (currentChild, previousChildren) {
        return Stack(
          alignment: Alignment.topCenter,
          children: <Widget>[...previousChildren, ?currentChild],
        );
      },
      transitionBuilder: (child, animation) {
        // The same widgets on every build: a page wrapped anew as it leaves
        // would be built again, with the next song in it.
        final isIncoming = child.key == currentKey;
        final direction = _metadataTransitionDirection.toDouble();
        final begin = Offset(
          isIncoming ? 0.18 * direction : -0.18 * direction,
          0,
        );
        return ClipRect(
          child: SlideTransition(
            position: Tween<Offset>(
              begin: begin,
              end: Offset.zero,
            ).animate(animation),
            child: FadeTransition(opacity: animation, child: child),
          ),
        );
      },
      child: Padding(
        key: currentKey,
        // The info layout's sides come from the page, lined up with the
        // header; its sections start with their own hairline. A Material
        // phone's labels and groups carry their own page margin, and a
        // Mornye label brings its own room above.
        padding: desktopInfoLayout(context) || materialPhoneLayout(context)
            ? EdgeInsets.zero
            : EdgeInsets.fromLTRB(
                touchPageMargin(context),
                context.isMornye ? 0 : context.tokens.gapLg,
                touchPageMargin(context),
                context.tokens.gapLg,
              ),
        child: LayoutBuilder(
          builder: (context, constraints) {
            final info = desktopInfoLayout(context);
            final phone = materialPhoneLayout(context);
            final gap = SizedBox(height: info ? 22 : context.tokens.gapLg);
            final facts = _metadataFacts(context);
            List<Widget> sections(BuildContext context) => [
              _buildFactsSection(
                context,
                colorScheme,
                title: context.l10n.trackMetadata,
                items: facts.tags,
                all: facts.all,
              ),
              if (facts.release.isNotEmpty || upc != null || _hasServiceLink)
                _buildFactsSection(
                  context,
                  colorScheme,
                  title: context.l10n.trackSectionRelease,
                  items: [
                    ...facts.release,
                    // The info layout names the code in a row; the plate
                    // under the rows only shows it.
                    if (info && upc != null)
                      _MetadataItem(
                        context.l10n.editMetadataFieldUpc,
                        upc!,
                        copyable: true,
                      ),
                  ],
                  all: facts.all,
                  footer: [
                    if (upc case final barcodeValue?)
                      MetadataBarcode(
                        value: barcodeValue,
                        label: context.l10n.editMetadataFieldUpc,
                        compact: info,
                        onCopy: () => _copyToClipboard(context, barcodeValue),
                      ),
                    if (_hasServiceLink) _buildOpenServiceButton(context),
                  ],
                ),
              if (facts.audio.isNotEmpty)
                _buildFactsSection(
                  context,
                  colorScheme,
                  title: context.l10n.trackSectionAudio,
                  items: facts.audio,
                  all: facts.all,
                ),
            ];
            if (phone) {
              // Copy all includes the cover dimensions and the localized date.
              // Keep the rows while only file access, size or lyrics change.
              final key = (
                _currentDownloadItem,
                _currentLocalLibraryItem,
                _editedMetadata,
                _resolvedAudioFormat,
                _embeddedCoverDimensions,
                colorScheme,
                context.l10n,
                Localizations.localeOf(context),
              );
              if (_phoneFactsKey != key) {
                _phoneFactsKey = key;
                _phoneFacts = Builder(
                  builder: (context) => Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: sections(context),
                  ),
                );
              }
            }
            final details = [
              if (phone) _phoneFacts! else ...sections(context),
              _buildFileInfoCard(context, colorScheme, facts),
            ];
            final media = [
              _buildLyricsCard(context, colorScheme),
              if (_fileExists) ...[
                AudioAnalysisCard(
                  filePath: _filePath,
                  codecHint: _storedAudioFormat,
                  exportName: _buildSaveBaseName(),
                ),
                if (HiResCheckCard.isCandidate(_filePath, _storedAudioFormat))
                  HiResCheckCard(
                    filePath: _filePath,
                    formatHint: _storedAudioFormat,
                    name: '$artistName - $trackName',
                  ),
              ],
            ];
            Widget column(List<Widget> children) => Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                for (final (index, child) in children.indexed) ...[
                  // A Mornye section starts with its label's own room.
                  if (index > 0 &&
                      (info ||
                          !context.isMornye ||
                          child is! MornyeFactSection))
                    gap,
                  child,
                ],
              ],
            );
            if (phone) {
              // Each section starts with its own label; the analysis cards
              // below the lyrics keep the page margin.
              final margin = context.tokens.gapLg;
              return Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  if (_fileAccessMessage(context) case final message?)
                    Padding(
                      padding: EdgeInsets.fromLTRB(margin, margin, margin, 0),
                      child: ErrorCard(
                        inline: true,
                        icon: Icons.insert_drive_file_outlined,
                        error: message,
                        colorScheme: colorScheme,
                      ),
                    ),
                  ...details,
                  media.first,
                  // The cards keep a 4dp margin of their own.
                  for (final (index, card) in media.skip(1).indexed)
                    Padding(
                      padding: EdgeInsets.fromLTRB(
                        margin - 4,
                        index == 0 ? context.tokens.gapXl - 4 : margin - 8,
                        margin - 4,
                        0,
                      ),
                      child: card,
                    ),
                  SizedBox(height: context.tokens.gapXl + 8),
                ],
              );
            }
            // Mornye's wider margins do not cost a tablet its columns.
            final twoColumns =
                constraints.maxWidth + 2 * (touchPageMargin(context) - 16) >=
                _trackMetadataTwoColumnMinWidth;
            return Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                if (_fileAccessMessage(context) case final message?)
                  Padding(
                    padding: EdgeInsets.only(
                      top: context.isMornye && !info ? context.tokens.gapLg : 0,
                      bottom: info
                          ? 14
                          : context.isMornye
                          ? 0
                          : context.tokens.gapLg,
                    ),
                    // A plain line in system red on the window.
                    child: info
                        ? Text(
                            message,
                            style: desktopInfoValueStyle(
                              context,
                            ).copyWith(color: colorScheme.error),
                          )
                        : ErrorCard(error: message, colorScheme: colorScheme),
                  ),
                // Wide windows put the tags and file facts beside lyrics and
                // analysis instead of one long column of stretched rows.
                if (twoColumns)
                  Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    spacing: info ? 40 : context.tokens.gapLg,
                    children: [
                      Expanded(child: column(details)),
                      Expanded(child: column(media)),
                    ],
                  )
                else
                  column([...details, ...media]),
                SizedBox(
                  height: info
                      ? desktopDetailBottomInset
                      : context.tokens.gapLg * 2,
                ),
              ],
            );
          },
        ),
      ),
    );
  }

  bool get _hasServiceLink => _spotifyId != null && _spotifyId!.isNotEmpty;

  /// The service this song's catalog ID belongs to.
  String get _linkedService =>
      _serviceForTrackId(_spotifyId!, fallbackService: _service.toLowerCase());

  _MetadataFacts _metadataFacts(BuildContext context) {
    final l10n = context.l10n;
    String? edited(String key) =>
        normalizeOptionalString(_editedMetadata?[key]?.toString());
    final replayGainTrackGain = edited('replaygain_track_gain');
    final replayGainTrackPeak = edited('replaygain_track_peak');
    final replayGainAlbumGain = edited('replaygain_album_gain');
    final replayGainAlbumPeak = edited('replaygain_album_peak');

    final tags = <_MetadataItem>[
      _MetadataItem(l10n.trackTrackName, trackName),
      _MetadataItem(l10n.trackArtist, artistName),
      if (albumArtist != null && albumArtist != artistName)
        _MetadataItem(l10n.trackAlbumArtist, albumArtist!),
      _MetadataItem(l10n.trackAlbum, albumName),
      if (trackNumber != null && trackNumber! > 0)
        _MetadataItem(l10n.trackTrackNumber, trackNumber.toString()),
      if (totalTracks != null && totalTracks! > 0)
        _MetadataItem(l10n.editMetadataFieldTrackTotal, totalTracks.toString()),
      if (discNumber != null && discNumber! > 0)
        _MetadataItem(l10n.trackDiscNumber, discNumber.toString()),
      if (totalDiscs != null && totalDiscs! > 0)
        _MetadataItem(l10n.editMetadataFieldDiscTotal, totalDiscs.toString()),
      if (releaseDate != null && releaseDate!.isNotEmpty)
        _MetadataItem(l10n.trackReleaseDate, releaseDate!),
      if (genre != null && genre!.isNotEmpty)
        _MetadataItem(l10n.trackGenre, genre!),
      if (edited('mood') case final String mood)
        _MetadataItem(l10n.trackMood, mood),
      if (composer != null && composer!.isNotEmpty)
        _MetadataItem(l10n.editMetadataFieldComposer, composer!),
      if (comment != null)
        _MetadataItem(l10n.editMetadataFieldComment, comment!),
    ];

    final release = <_MetadataItem>[
      if (albumType != null) _MetadataItem(l10n.trackAlbumType, albumType!),
      if (label != null && label!.isNotEmpty)
        _MetadataItem(l10n.trackLabel, label!),
      if (copyright != null && copyright!.isNotEmpty)
        _MetadataItem(l10n.trackCopyright, copyright!),
      if (isrc != null && isrc!.isNotEmpty)
        _MetadataItem(
          'ISRC',
          formatIsrcForDisplay(isrc),
          rawValue: canonicalIsrcForCopy(isrc),
          copyable: true,
        ),
      if (!_isLocalItem && _hasServiceLink)
        _MetadataItem(
          switch (_linkedService) {
            MusicServices.deezer => 'Deezer ID',
            MusicServices.tidal => 'Tidal ID',
            MusicServices.qobuz => 'Qobuz ID',
            MusicServices.spotify => 'Spotify ID',
            _ => 'ID',
          },
          _displayServiceTrackId(_spotifyId!),
          copyable: true,
        ),
    ];

    final audio = <_MetadataItem>[
      if (duration != null)
        _MetadataItem(l10n.trackDuration, formatClock(duration!)),
      if (_displayAudioQuality case final quality?)
        _MetadataItem(l10n.trackAudioQuality, quality),
      if (_editedMetadata?['bpm'] case final int bpm when bpm > 0)
        _MetadataItem(l10n.trackBpm, bpm.toString()),
      if (replayGainTrackGain != null)
        _MetadataItem(l10n.trackReplayGainTrackGain, replayGainTrackGain),
      if (replayGainTrackPeak != null)
        _MetadataItem(l10n.trackReplayGainTrackPeak, replayGainTrackPeak),
      if (replayGainAlbumGain != null)
        _MetadataItem(l10n.trackReplayGainAlbumGain, replayGainAlbumGain),
      if (replayGainAlbumPeak != null)
        _MetadataItem(l10n.trackReplayGainAlbumPeak, replayGainAlbumPeak),
    ];

    final file = <_MetadataItem>[
      if (_embeddedCoverDimensions case final dimensions?)
        _MetadataItem(
          l10n.trackCoverResolution,
          '${dimensions.width} × ${dimensions.height} px',
        ),
      _MetadataItem(
        l10n.trackMetadataService,
        _service == 'local'
            ? l10n.librarySourceLocal
            // As the header of a Mornye page writes it.
            : context.isMornye && _service.isNotEmpty
            ? _service[0].toUpperCase() + _service.substring(1)
            : _service.toUpperCase(),
      ),
      _MetadataItem(
        _isLocalItem ? l10n.trackAddedToLibrary : l10n.trackDownloaded,
        _formatFullDate(context, _addedAt),
      ),
    ];

    return (
      tags: tags,
      release: release,
      audio: audio,
      file: file,
      all: [...tags, ...release, ...audio, ...file],
    );
  }

  Widget _buildSectionTitle(BuildContext context, String title) => Text(
    title,
    style: Theme.of(
      context,
    ).textTheme.titleMedium?.copyWith(fontWeight: FontWeight.w600),
  );

  /// A Material phone section: a quiet label over one connected group, each
  /// of [rows] a complete row of its own.
  Widget _phoneSection({required String title, required List<Widget> rows}) =>
      Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        mainAxisSize: MainAxisSize.min,
        children: [
          SettingsSectionHeader(title: title),
          SettingsGroup(connected: true, children: rows),
        ],
      );

  /// One titled section of facts, with [footer] widgets under its rows.
  Widget _buildFactsSection(
    BuildContext context,
    ColorScheme colorScheme, {
    required String title,
    required List<_MetadataItem> items,
    required List<_MetadataItem> all,
    List<Widget> footer = const [],
  }) {
    final tokens = context.tokens;
    if (desktopInfoLayout(context)) {
      return DesktopInfoSection(
        title: title,
        children: [
          for (final item in items)
            _buildFactRow(
              context,
              colorScheme,
              item,
              all: all,
              showDivider: false,
            ),
          // Buttons and the barcode sit in the value column, under the rows.
          for (final widget in footer)
            Padding(
              padding: const EdgeInsetsDirectional.only(
                top: 10,
                start: desktopInfoLabelWidth + desktopInfoLabelGap,
              ),
              child: Align(
                alignment: AlignmentDirectional.centerStart,
                child: ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 220),
                  child: widget,
                ),
              ),
            ),
        ],
      );
    }
    if (materialPhoneLayout(context)) {
      return _phoneSection(
        title: title,
        rows: [
          for (final item in items)
            _buildFactRow(
              context,
              colorScheme,
              item,
              all: all,
              showDivider: false,
            ),
          // A plate or button under the rows is a row of its own.
          for (final widget in footer)
            widget is SettingsItem
                ? widget
                : Padding(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 6,
                      vertical: 4,
                    ),
                    child: widget,
                  ),
        ],
      );
    }
    if (context.isMornye) {
      return MornyeFactSection(
        title: title,
        rows: [
          for (final (index, item) in items.indexed)
            _buildFactRow(
              context,
              colorScheme,
              item,
              all: all,
              showDivider: index != items.length - 1 || footer.isNotEmpty,
            ),
          for (final widget in footer)
            widget is MornyeFactAction
                ? widget
                : Padding(
                    padding: EdgeInsets.symmetric(vertical: tokens.gapMd),
                    child: Align(
                      alignment: AlignmentDirectional.centerStart,
                      child: widget,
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
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            _buildSectionTitle(context, title),
            SizedBox(height: tokens.gapSm),
            for (final (index, item) in items.indexed)
              _buildFactRow(
                context,
                colorScheme,
                item,
                all: all,
                showDivider: index != items.length - 1,
              ),
            for (final widget in footer) ...[
              SizedBox(height: tokens.gapMd),
              widget,
            ],
          ],
        ),
      ),
    );
  }

  /// A label and its value. A tap copies a [_MetadataItem.copyable] value;
  /// a long press offers to copy the value, the field or every fact.
  Widget _buildFactRow(
    BuildContext context,
    ColorScheme colorScheme,
    _MetadataItem item, {
    required List<_MetadataItem> all,
    required bool showDivider,
  }) {
    final tokens = context.tokens;
    final textTheme = Theme.of(context).textTheme;
    final onTap = item.copyable
        ? () => _copyToClipboard(context, item.rawValue)
        : null;
    void onLongPress() =>
        _showMetadataCopySheet(context, metadata: item, allMetadata: all);
    if (desktopInfoLayout(context)) {
      // A right click offers the copies a long press offers on a phone.
      return DesktopInfoRow(
        label: item.label,
        value: item.value,
        trailing: item.copyable
            ? Icon(
                CupertinoIcons.doc_on_doc,
                size: 13,
                color: colorScheme.onSurfaceVariant,
              )
            : null,
        onTap: onTap,
        onLongPress: onLongPress,
        onSecondaryTap: (position) => _showMetadataCopyMenu(
          context,
          position,
          metadata: item,
          allMetadata: all,
        ),
      );
    }
    final copy = item.copyable
        ? AppIcon.adaptive(
            Icons.copy,
            size: 16,
            color: colorScheme.onSurfaceVariant,
          )
        : null;
    if (context.isMornye) {
      return MornyeMetadataRow(
        label: item.label,
        value: item.value,
        showDivider: showDivider,
        trailing: copy,
        onTap: onTap,
        onLongPress: onLongPress,
      );
    }
    // A phone row is a box of its own group, so it keeps a row's inset.
    final phone = materialPhoneLayout(context);
    // A computer's right click offers the copies a long press offers.
    final rightClick = isDesktopPlatform
        ? (Offset position) => _showMetadataCopyMenu(
            context,
            position,
            metadata: item,
            allMetadata: all,
          )
        : null;
    // Its box gives under the finger, as the rows of Settings do.
    final row = ConnectedRowPress(
      enabled: true,
      child: InkWell(
        onTap: onTap,
        onLongPress: onLongPress,
        borderRadius: phone ? null : tokens.borderRadiusThumb,
        // Every row keeps the minimum touch target for its long press.
        child: ConstrainedBox(
          constraints: BoxConstraints(minHeight: tokens.minTouchTarget),
          child: Padding(
            padding: phone
                ? EdgeInsets.symmetric(
                    horizontal: tokens.rowPaddingH,
                    vertical: tokens.rowPaddingVCompact,
                  )
                : EdgeInsets.symmetric(vertical: tokens.gapSm),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.baseline,
              textBaseline: TextBaseline.alphabetic,
              spacing: tokens.gapMd,
              children: [
                Expanded(
                  flex: 2,
                  child: Text(
                    item.label,
                    style: textTheme.bodyMedium?.copyWith(
                      color: colorScheme.onSurfaceVariant,
                    ),
                  ),
                ),
                Expanded(
                  flex: 3,
                  // On a phone the copy mark sits in the value's column, so
                  // every value of the group starts at the same place.
                  child: phone && copy != null
                      ? Row(
                          spacing: tokens.gapSm,
                          children: [
                            Expanded(
                              child: Text(
                                item.value,
                                style: textTheme.bodyLarge,
                              ),
                            ),
                            copy,
                          ],
                        )
                      : Text(item.value, style: textTheme.bodyLarge),
                ),
                if (!phone) ?copy,
              ],
            ),
          ),
        ),
      ),
    );
    if (rightClick == null) return row;
    return DesktopContextMenuRegion(onContextMenu: rightClick, child: row);
  }

  String _openServiceLabel(AppLocalizations l10n) => switch (_linkedService) {
    MusicServices.deezer => l10n.trackOpenInDeezer,
    MusicServices.tidal => l10n.trackOpenInService('Tidal'),
    MusicServices.qobuz => l10n.trackOpenInService('Qobuz'),
    MusicServices.spotify => l10n.trackOpenInSpotify,
    _ => l10n.desktopMenuOpen,
  };

  /// Opens the song in the service its catalog ID belongs to.
  Widget _buildOpenServiceButton(BuildContext context) {
    final label = _openServiceLabel(context.l10n);
    if (desktopInfoLayout(context)) {
      return SettingsFormPushButton(
        title: label,
        onPressed: () => _openServiceUrl(context),
      );
    }
    if (context.isMornye) {
      return MornyeFactAction(
        label: label,
        onPressed: () => _openServiceUrl(context),
      );
    }
    if (materialPhoneLayout(context)) {
      return SettingsItem(
        icon: Icons.open_in_new,
        title: label,
        showChevron: false,
        onTap: () => _openServiceUrl(context),
      );
    }
    return ExpressiveButton(
      outlined: true,
      onPressed: () => _openServiceUrl(context),
      icon: const AppIcon.adaptive(Icons.open_in_new, size: 18),
      child: Text(label),
    );
  }

  Future<void> _openServiceUrl(BuildContext context) async {
    if (_spotifyId == null) return;

    // Unknown services open as Spotify, as this button always has.
    final link = ServiceTrackLink(
      _linkedService,
      _displayServiceTrackId(_spotifyId!),
    );
    final webUrl = link.webUrl;
    for (final uri in {link.appUri, Uri.parse(webUrl)}) {
      try {
        if (await launchUrl(uri, mode: LaunchMode.externalApplication)) return;
      } on Exception {
        // Try the web page when the native app cannot open the track.
      }
    }
    if (context.mounted) _copyToClipboard(context, webUrl);
  }

  Future<void> _showMetadataCopySheet(
    BuildContext context, {
    required _MetadataItem metadata,
    required List<_MetadataItem> allMetadata,
  }) async {
    final action = await showAppBottomSheet<String>(
      context: context,
      title: metadata.label,
      subtitle: metadata.value,
      maxHeightFactor: 0.58,
      builder: (sheetContext) => ListView(
        shrinkWrap: true,
        padding: const EdgeInsets.only(bottom: 12),
        children: [
          SettingsGroup(
            children: [
              SettingsItem(
                icon: Icons.content_copy_rounded,
                showIconInMornye: true,
                title: sheetContext.l10n.metadataCopyValue,
                onTap: () => Navigator.pop(sheetContext, 'value'),
              ),
              SettingsItem(
                icon: Icons.label_outline_rounded,
                showIconInMornye: true,
                title: sheetContext.l10n.metadataCopyField,
                onTap: () => Navigator.pop(sheetContext, 'field'),
              ),
              SettingsItem(
                icon: Icons.copy_all_rounded,
                showIconInMornye: true,
                title: sheetContext.l10n.metadataCopyAll,
                showDivider: false,
                onTap: () => Navigator.pop(sheetContext, 'all'),
              ),
            ],
          ),
        ],
      ),
    );
    if (!context.mounted || action == null) return;
    _copyMetadata(context, action, metadata, allMetadata);
  }

  /// The copy sheet's choices as a menu at a right click's [position].
  void _showMetadataCopyMenu(
    BuildContext context,
    Offset position, {
    required _MetadataItem metadata,
    required List<_MetadataItem> allMetadata,
  }) {
    void copy(String action) {
      if (context.mounted) {
        _copyMetadata(context, action, metadata, allMetadata);
      }
    }

    final l10n = context.l10n;
    unawaited(
      showContextMenu(
        context,
        position: position,
        groups: [
          [
            ContextMenuAction(
              icon: Icons.content_copy_rounded,
              label: l10n.metadataCopyValue,
              onSelected: () => copy('value'),
            ),
            ContextMenuAction(
              icon: Icons.label_outline_rounded,
              label: l10n.metadataCopyField,
              onSelected: () => copy('field'),
            ),
            ContextMenuAction(
              icon: Icons.copy_all_rounded,
              label: l10n.metadataCopyAll,
              onSelected: () => copy('all'),
            ),
          ],
        ],
      ),
    );
  }

  void _copyMetadata(
    BuildContext context,
    String action,
    _MetadataItem metadata,
    List<_MetadataItem> allMetadata,
  ) {
    final text = switch (action) {
      'field' => '${metadata.label}: ${metadata.rawValue}',
      'all' =>
        allMetadata.map((item) => '${item.label}: ${item.rawValue}').join('\n'),
      _ => metadata.rawValue,
    };
    _copyToClipboard(context, text);
  }

  String _formatLabelForRaw(String raw) {
    final normalized = raw.toLowerCase().replaceAll('-', '_');
    return switch (normalized) {
      'flac' => 'FLAC',
      'alac' => 'ALAC',
      'wav' || 'wave' => 'WAV',
      'aiff' || 'aif' || 'aifc' => 'AIFF',
      'eac3' || 'ec_3' => 'EAC3',
      'ac3' || 'ac_3' => 'AC3',
      'ac4' || 'ac_4' => 'AC4',
      'aac' || 'mp4a' => 'AAC',
      'm4a' || 'mp4' => 'M4A',
      'mp3' => 'MP3',
      'opus' => 'Opus',
      'ogg' => 'OGG',
      _ => raw.toUpperCase(),
    };
  }

  String _displayFormatLabelForFile(String fileName) {
    final storedFormat = normalizeOptionalString(_storedAudioFormat);
    if (storedFormat == null && !fileName.contains('.')) {
      return context.l10n.extensionHealthUnknown;
    }
    final raw = storedFormat ?? fileName.split('.').last;
    return _formatLabelForRaw(raw);
  }

  bool _isBitrateFormatLabel(String label) {
    return const {
      'MP3',
      'OPUS',
      'OGG',
      'M4A',
      'AAC',
      'EAC3',
      'AC3',
      'AC4',
    }.contains(label.toUpperCase());
  }

  /// One file detail pill. Only the format is emphasized, so the group keeps
  /// a single strong container; the others stay neutral.
  Widget _fileInfoPill(
    BuildContext context,
    ColorScheme colorScheme,
    String label, {
    bool emphasized = false,
  }) {
    final tokens = context.tokens;
    return DecoratedBox(
      decoration: ShapeDecoration(
        color: emphasized
            ? colorScheme.primaryContainer
            : colorScheme.surfaceContainerHighest,
        shape: const StadiumBorder(),
      ),
      child: Padding(
        padding: EdgeInsets.symmetric(
          horizontal: tokens.gapMd,
          vertical: tokens.gapSm * 0.75,
        ),
        child: Text(
          label,
          style: Theme.of(context).textTheme.labelMedium?.copyWith(
            color: emphasized
                ? colorScheme.onPrimaryContainer
                : colorScheme.onSurfaceVariant,
            fontWeight: FontWeight.w600,
          ),
        ),
      ),
    );
  }

  Widget _buildFileInfoCard(
    BuildContext context,
    ColorScheme colorScheme,
    _MetadataFacts facts,
  ) {
    final tokens = context.tokens;
    final fileSize = _fileSize;
    final displayFilePath = _formatPathForDisplay(rawFilePath);
    final fileName = _extractFileNameFromPathOrUri(rawFilePath);
    final fileExtension = _displayFormatLabelForFile(fileName);
    final resolvedQuality = _displayAudioQuality;
    final lossyBitrateLabel = _extractLossyBitrateLabel(resolvedQuality);
    Widget pill(String label, {bool emphasized = false}) => _fileInfoPill(
      context,
      colorScheme,
      spacedAudioUnits(label),
      emphasized: emphasized,
    );

    final info = desktopInfoLayout(context);
    final phone = materialPhoneLayout(context);
    final mornye = context.isMornye && !info;
    if (info || phone || mornye) {
      final l10n = context.l10n;
      Widget fact(String label, String value) => _buildFactRow(
        context,
        colorScheme,
        _MetadataItem(label, value),
        all: facts.all,
        showDivider: mornye,
      );
      // The pills' facts as labeled rows, in the same order.
      final bitrateFormat = _isBitrateFormatLabel(fileExtension);
      final hasBitrate = _audioBitrate != null && _audioBitrate! > 0;
      final detail = bitrateFormat && lossyBitrateLabel != null
          ? (l10n.audioInfoBitrate, lossyBitrateLabel)
          : bitrateFormat && hasBitrate
          ? (l10n.audioInfoBitrate, '${_audioBitrate}kbps')
          : bitDepth != null && bitDepth! > 0 && sampleRate != null
          ? (
              l10n.trackAudioQuality,
              buildDisplayAudioQuality(
                    bitDepth: bitDepth,
                    sampleRate: sampleRate,
                  ) ??
                  '',
            )
          : null;
      final rows = [
        fact(l10n.audioInfoFormat, fileExtension),
        if (fileSize != null)
          fact(l10n.audioInfoFileSize, formatBytes(fileSize)),
        if (detail != null) fact(detail.$1, detail.$2),
        if (!bitrateFormat && hasBitrate)
          fact(l10n.audioInfoBitrate, '${_audioBitrate}kbps'),
        for (final item in facts.file)
          _buildFactRow(
            context,
            colorScheme,
            item,
            all: facts.all,
            showDivider: mornye,
          ),
      ];
      if (mornye) {
        return MornyeFactSection(
          title: l10n.trackFileInfo,
          rows: [
            ...rows,
            MornyeMetadataRow(
              label: l10n.audioInfoLocation,
              value: displayFilePath,
              showDivider: false,
              trailing: AppIcon.adaptive(
                Icons.copy,
                size: 16,
                color: colorScheme.onSurfaceVariant,
              ),
              onTap: () => _copyToClipboard(context, cleanFilePath),
            ),
          ],
        );
      }
      if (phone) {
        return _phoneSection(
          title: l10n.trackFileInfo,
          rows: [
            ...rows,
            _buildPhonePathRow(context, colorScheme, displayFilePath),
          ],
        );
      }
      return DesktopInfoSection(
        title: l10n.trackFileInfo,
        children: [
          ...rows,
          DesktopInfoRow(
            label: l10n.audioInfoLocation,
            value: displayFilePath,
            maxLines: 3,
            trailing: Icon(
              CupertinoIcons.doc_on_doc,
              size: 13,
              color: colorScheme.onSurfaceVariant,
            ),
            onTap: () => _copyToClipboard(context, cleanFilePath),
          ),
        ],
      );
    }

    return _metadataSectionSurface(
      context,
      colorScheme,
      child: Padding(
        padding: const EdgeInsets.all(_trackMetadataSectionPadding),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            _buildSectionTitle(context, context.l10n.trackFileInfo),
            SizedBox(height: tokens.gapLg),
            Wrap(
              spacing: tokens.gapSm,
              runSpacing: tokens.gapSm,
              children: [
                pill(fileExtension, emphasized: true),
                if (fileSize != null) pill(formatBytes(fileSize)),
                if (_isBitrateFormatLabel(fileExtension) &&
                    lossyBitrateLabel != null)
                  pill(lossyBitrateLabel)
                else if (_audioBitrate != null &&
                    _audioBitrate! > 0 &&
                    _isBitrateFormatLabel(fileExtension))
                  pill('${_audioBitrate}kbps')
                else if (bitDepth != null &&
                    bitDepth! > 0 &&
                    sampleRate != null)
                  pill(
                    buildDisplayAudioQuality(
                          bitDepth: bitDepth,
                          sampleRate: sampleRate,
                        ) ??
                        '',
                  ),
                if (!_isBitrateFormatLabel(fileExtension) &&
                    _audioBitrate != null &&
                    _audioBitrate! > 0)
                  pill('${_audioBitrate}kbps'),
              ],
            ),
            SizedBox(height: tokens.gapSm),
            for (final item in facts.file)
              _buildFactRow(
                context,
                colorScheme,
                item,
                all: facts.all,
                showDivider: true,
              ),
            // The path is a flat copy row like the facts above it, in both
            // styles, instead of a filled box inside the card.
            InkWell(
              onTap: () => _copyToClipboard(context, cleanFilePath),
              borderRadius: tokens.borderRadiusThumb,
              child: ConstrainedBox(
                constraints: BoxConstraints(minHeight: tokens.minTouchTarget),
                child: Padding(
                  padding: EdgeInsets.symmetric(vertical: tokens.gapSm),
                  child: Row(
                    spacing: tokens.gapSm,
                    children: [
                      Expanded(
                        child: Text(
                          displayFilePath,
                          style: Theme.of(context).textTheme.bodySmall
                              ?.copyWith(
                                fontFamily: 'monospace',
                                color: colorScheme.onSurfaceVariant,
                              ),
                          maxLines: 3,
                          overflow: TextOverflow.ellipsis,
                        ),
                      ),
                      AppIcon.adaptive(
                        Icons.copy,
                        size: 18,
                        color: colorScheme.onSurfaceVariant,
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  /// The file's place as the last row of a phone's file group: its label
  /// over the full path, which a tap copies.
  Widget _buildPhonePathRow(
    BuildContext context,
    ColorScheme colorScheme,
    String displayFilePath,
  ) {
    final tokens = context.tokens;
    final textTheme = Theme.of(context).textTheme;
    return ConnectedRowPress(
      enabled: true,
      child: InkWell(
        onTap: () => _copyToClipboard(context, cleanFilePath),
        child: Padding(
          padding: EdgeInsets.symmetric(
            horizontal: tokens.rowPaddingH,
            vertical: tokens.rowPaddingVCompact,
          ),
          child: Row(
            spacing: tokens.gapMd,
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  spacing: 2,
                  children: [
                    Text(
                      context.l10n.audioInfoLocation,
                      style: textTheme.bodyMedium?.copyWith(
                        color: colorScheme.onSurfaceVariant,
                      ),
                    ),
                    Text(
                      displayFilePath,
                      style: textTheme.bodySmall?.copyWith(
                        fontFamily: 'monospace',
                        color: colorScheme.onSurfaceVariant,
                      ),
                      maxLines: 3,
                      overflow: TextOverflow.ellipsis,
                    ),
                  ],
                ),
              ),
              AppIcon.adaptive(
                Icons.copy,
                size: 16,
                color: colorScheme.onSurfaceVariant,
              ),
            ],
          ),
        ),
      ),
    );
  }
}
