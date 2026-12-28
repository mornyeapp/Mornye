part of 'queue_tab.dart';

extension _QueueTabFilterSheet on _QueueTabState {
  void _showFilterSheet(BuildContext context) {
    String? tempSource = _filterSource;
    String? tempQuality = _filterQuality;
    String? tempFormat = _filterFormat;
    String? tempMetadata = _filterMetadata;
    String tempSortMode = _sortMode;
    // Material's Albums page chooses albums or singles here.
    final views =
        _coverLibrary(context) &&
        const [
          'albums',
          'singles',
        ].contains(ref.read(settingsProvider).historyFilterMode);
    bool tempSingles = views && _albumsShowSingles;

    _showLibraryOptionsSheet<void>(
      context,
      builder: (context, scrollController) => StatefulBuilder(
        builder: (context, setSheetState) {
          final canReset =
              tempSource != null ||
              tempQuality != null ||
              tempFormat != null ||
              tempMetadata != null ||
              tempSingles ||
              tempSortMode != 'latest';
          void reset() => setSheetState(() {
            tempSingles = false;
            tempSource = null;
            tempQuality = null;
            tempFormat = null;
            tempMetadata = null;
            tempSortMode = 'latest';
          });
          void applyChoices() {
            ref.read(librarySourceProvider.notifier).choose(tempSource);
            _setState(() {
              _filterQuality = tempQuality;
              _filterFormat = tempFormat;
              _filterMetadata = tempMetadata;
              _resetLibraryPaging();
            });
            if (tempSortMode != _sortMode) {
              ref
                  .read(settingsProvider.notifier)
                  .setHistorySortMode(tempSortMode);
            }
            if (views && tempSingles != _albumsShowSingles) {
              _showAlbumsAs(singles: tempSingles);
            }
          }

          void apply() {
            // Completeness is told of albums: that filter opens them.
            final albums =
                widget.librarySection == null &&
                isAlbumCompletenessFilter(tempMetadata);
            if (albums && !views) {
              applyChoices();
              Navigator.pop(context);
              _animateToFilterPage(_filterModes.indexOf('albums'));
              return;
            }
            Navigator.pop(context);
            _restackCovers(expectsChange: true, applyChoices);
          }

          if (context.isMornye && isDesktopPlatform) {
            return AppBottomSheet(
              title: context.l10n.libraryFilterTitle,
              child: _desktopFilterForm(
                context,
                scrollController: scrollController,
                source: tempSource,
                quality: tempQuality,
                format: tempFormat,
                metadata: tempMetadata,
                sortMode: tempSortMode,
                onSource: (value) => setSheetState(() => tempSource = value),
                onQuality: (value) => setSheetState(() => tempQuality = value),
                onFormat: (value) => setSheetState(() => tempFormat = value),
                onMetadata: (value) =>
                    setSheetState(() => tempMetadata = value),
                onSortMode: (value) =>
                    setSheetState(() => tempSortMode = value),
                onReset: canReset ? reset : null,
                onApply: apply,
              ),
            );
          }
          final sections = <Widget>[
            if (views) ...[
              LibraryViewToggle(
                labels: [
                  context.l10n.historyFilterAlbums,
                  context.l10n.historyFilterSingles,
                ],
                selected: tempSingles ? 1 : 0,
                onChanged: (index) =>
                    setSheetState(() => tempSingles = index == 1),
              ),
              const SizedBox(height: 16),
            ],
            Text(
              context.l10n.libraryFilterSource,
              style: Theme.of(
                context,
              ).textTheme.titleSmall?.copyWith(fontWeight: FontWeight.w600),
            ),
            const SizedBox(height: 8),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                for (final option in _filterSourceOptions(context))
                  AppChoiceChip(
                    label: Text(librarySourceOptionText(context.l10n, option)),
                    selected: tempSource == option.value,
                    // A folder that is away has no songs to show.
                    onSelected: option.available
                        ? (_) => setSheetState(() => tempSource = option.value)
                        : null,
                  ),
              ],
            ),
            const SizedBox(height: 16),

            Text(
              context.l10n.libraryFilterQuality,
              style: Theme.of(
                context,
              ).textTheme.titleSmall?.copyWith(fontWeight: FontWeight.w600),
            ),
            const SizedBox(height: 8),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                for (final (value, label) in _filterQualityOptions(context))
                  AppChoiceChip(
                    label: Text(label),
                    selected: tempQuality == value,
                    onSelected: (_) => setSheetState(() => tempQuality = value),
                  ),
              ],
            ),
            const SizedBox(height: 16),

            Text(
              context.l10n.libraryFilterFormat,
              style: Theme.of(
                context,
              ).textTheme.titleSmall?.copyWith(fontWeight: FontWeight.w600),
            ),
            const SizedBox(height: 8),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                AppChoiceChip(
                  label: Text(context.l10n.libraryFilterAll),
                  selected: tempFormat == null,
                  onSelected: (_) => setSheetState(() => tempFormat = null),
                ),
                for (final format in libraryFormatFilterAliases.keys)
                  AppChoiceChip(
                    label: Text(_filterFormatLabel(format)),
                    selected: tempFormat == format,
                    onSelected: (_) => setSheetState(() => tempFormat = format),
                  ),
              ],
            ),
            const SizedBox(height: 16),

            Text(
              context.l10n.libraryFilterMetadata,
              style: Theme.of(
                context,
              ).textTheme.titleSmall?.copyWith(fontWeight: FontWeight.w600),
            ),
            const SizedBox(height: 8),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                for (final (value, label) in _filterMetadataOptions(context))
                  AppChoiceChip(
                    label: Text(label),
                    selected: tempMetadata == value,
                    onSelected: (_) =>
                        setSheetState(() => tempMetadata = value),
                  ),
              ],
            ),
            const SizedBox(height: 16),

            Text(
              context.l10n.libraryFilterSort,
              style: Theme.of(
                context,
              ).textTheme.titleSmall?.copyWith(fontWeight: FontWeight.w600),
            ),
            const SizedBox(height: 8),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                for (final mode in librarySortChoices(
                  _availableLibrarySortModes,
                  tempSortMode,
                ))
                  AppChoiceChip(
                    label: Text(_sortParts(context, mode).name),
                    selected: tempSortMode == mode,
                    onSelected: (_) => setSheetState(() => tempSortMode = mode),
                  ),
              ],
            ),
            const SizedBox(height: 12),
            _sortWayToggle(
              context,
              tempSortMode,
              (mode) => setSheetState(() => tempSortMode = mode),
            ),
          ];
          final tokens = context.tokens;
          final resetButton = ExpressiveButton(
            text: true,
            onPressed: canReset ? reset : null,
            child: Text(context.l10n.libraryFilterReset),
          );
          if (materialRefreshedLayout(context)) {
            return AppBottomSheet(
              title: context.l10n.libraryFilterTitle,
              titleTrailing: resetButton,
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Flexible(
                    child: SingleChildScrollView(
                      controller: scrollController,
                      padding: EdgeInsets.fromLTRB(
                        tokens.gapXl,
                        tokens.gapSm,
                        tokens.gapXl,
                        tokens.gapSm,
                      ),
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: sections,
                      ),
                    ),
                  ),
                  // Apply stays at the foot while the choices scroll.
                  Padding(
                    padding: EdgeInsets.fromLTRB(
                      tokens.gapLg,
                      tokens.gapSm,
                      tokens.gapLg,
                      tokens.gapLg,
                    ),
                    child: ExpressiveButton(
                      onPressed: apply,
                      style: ButtonStyle(
                        minimumSize: const WidgetStatePropertyAll(
                          Size.fromHeight(56),
                        ),
                        textStyle: WidgetStatePropertyAll(
                          Theme.of(context).textTheme.titleMedium,
                        ),
                      ),
                      child: Text(context.l10n.libraryFilterApply),
                    ),
                  ),
                ],
              ),
            );
          }
          return AppBottomSheet(
            title: context.l10n.libraryFilterTitle,
            titleTrailing: resetButton,
            child: SingleChildScrollView(
              controller: scrollController,
              // The same start edge as the sheet's title.
              padding: EdgeInsets.fromLTRB(tokens.gapXl, 8, tokens.gapXl, 16),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  ...sections,
                  const SizedBox(height: 24),
                  SizedBox(
                    width: double.infinity,
                    child: AppDialogAction(
                      filled: true,
                      onPressed: apply,
                      child: Text(context.l10n.libraryFilterApply),
                    ),
                  ),
                ],
              ),
            ),
          );
        },
      ),
    );
  }

  List<LibrarySourceOption> _filterSourceOptions(BuildContext context) =>
      readLibrarySourceOptions(context, ref);

  List<(String?, String)> _filterQualityOptions(BuildContext context) => [
    (null, context.l10n.libraryFilterAll),
    // The Songs menu's Lossless, which the sheet shows as it stands.
    if (_mornyeSongs(context)) ('lossless', context.l10n.audioInfoLossless),
    ('hires', context.l10n.libraryFilterQualityHiRes),
    ('cd', context.l10n.libraryFilterQualityCD),
    ('lossy', context.l10n.libraryFilterQualityLossy),
  ];

  String _filterFormatLabel(String format) => switch (format) {
    'm4a' => 'M4A / MP4',
    'wv' => 'WavPack',
    _ => format.toUpperCase(),
  };

  List<(String?, String)> _filterMetadataOptions(BuildContext context) {
    final l10n = context.l10n;
    return [
      (null, l10n.libraryFilterAll),
      ('complete', l10n.libraryFilterMetadataComplete),
      ('missing-any', l10n.libraryFilterMetadataMissingAny),
      ('missing-year', l10n.libraryFilterMetadataMissingYear),
      ('missing-genre', l10n.libraryFilterMetadataMissingGenre),
      ('missing-album-artist', l10n.libraryFilterMetadataMissingAlbumArtist),
      ('missing-track-number', l10n.libraryFilterMetadataMissingTrackNumber),
      ('missing-disc-number', l10n.libraryFilterMetadataMissingDiscNumber),
      ('missing-artist', l10n.libraryFilterMetadataMissingArtist),
      ('incorrect-isrc-format', l10n.libraryFilterMetadataIncorrectIsrcFormat),
      ('missing-isrc', l10n.libraryFilterMetadataMissingIsrc),
      ('missing-label', l10n.libraryFilterMetadataMissingLabel),
      ('missing-lyrics', l10n.libraryFilterMetadataMissingLyrics),
      ('has-replaygain', l10n.libraryFilterMetadataHasReplayGain),
      ('missing-replaygain', l10n.libraryFilterMetadataMissingReplayGain),
      (incompleteAlbumFilter, l10n.libraryFilterIncompleteAlbums),
      (unknownAlbumCompletenessFilter, l10n.libraryAlbumCompletenessUnknown),
    ];
  }

  /// The two ways the order [mode] can run: chips as the choices above them,
  /// or Mornye's segments.
  Widget _sortWayToggle(
    BuildContext context,
    String mode,
    ValueChanged<String> onChanged,
  ) {
    final (start, turned) = librarySortWays(mode);
    if (!context.isMornye) {
      return Wrap(
        spacing: 8,
        runSpacing: 8,
        children: [
          for (final way in [start, turned])
            AppChoiceChip(
              label: Text(_sortParts(context, way).way),
              selected: way == mode,
              onSelected: (_) => onChanged(way),
            ),
        ],
      );
    }
    return LibraryViewToggle(
      labels: [
        for (final way in [start, turned]) _sortParts(context, way).way,
      ],
      selected: mode == start ? 0 : 1,
      onChanged: (index) => onChanged(index == 0 ? start : turned),
    );
  }

  /// The filters as a form on a computer: right-aligned 12 pt labels with a
  /// pop-up each, as the Convert panel, and Reset, Cancel and Apply below.
  Widget _desktopFilterForm(
    BuildContext context, {
    required ScrollController scrollController,
    required String? source,
    required String? quality,
    required String? format,
    required String? metadata,
    required String sortMode,
    required ValueChanged<String?> onSource,
    required ValueChanged<String?> onQuality,
    required ValueChanged<String?> onFormat,
    required ValueChanged<String?> onMetadata,
    required ValueChanged<String> onSortMode,
    required VoidCallback? onReset,
    required VoidCallback onApply,
  }) {
    final l10n = context.l10n;
    final note = desktopInfoNoteStyle(context);
    final sources = _filterSourceOptions(context);
    Widget popUp<T>(
      String label,
      List<(T, String)> options,
      T selected,
      ValueChanged<T> onSelect, {
      String? semanticLabel,
    }) => Padding(
      padding: const EdgeInsets.only(bottom: 10),
      child: Row(
        children: [
          SizedBox(
            width: desktopInfoLabelWidth,
            child: Text(label, textAlign: TextAlign.end, style: note),
          ),
          const SizedBox(width: desktopInfoLabelGap),
          Flexible(
            child: SettingsFormPopUp(
              labels: [for (final (_, text) in options) text],
              selectedIndex: options
                  .indexWhere((option) => option.$1 == selected)
                  .clamp(0, options.length - 1),
              semanticLabel: semanticLabel ?? label,
              onChanged: (index) => onSelect(options[index].$1),
            ),
          ),
        ],
      ),
    );
    final edge = context.tokens.gapXl;
    return Column(
      key: const ValueKey('library-filter-desktop'),
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Flexible(
          child: SingleChildScrollView(
            controller: scrollController,
            padding: EdgeInsets.fromLTRB(edge, 8, edge, 0),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                popUp(
                  l10n.libraryFilterSource,
                  [
                    for (final option in sources)
                      (option.value, librarySourceOptionText(l10n, option)),
                  ],
                  source,
                  // A folder that is away has no songs to show.
                  (value) {
                    if (sources.any((o) => o.value == value && o.available)) {
                      onSource(value);
                    }
                  },
                ),
                popUp(
                  l10n.libraryFilterQuality,
                  _filterQualityOptions(context),
                  quality,
                  onQuality,
                ),
                popUp(
                  l10n.libraryFilterFormat,
                  [
                    (null, l10n.libraryFilterAll),
                    for (final value in libraryFormatFilterAliases.keys)
                      (value, _filterFormatLabel(value)),
                  ],
                  format,
                  onFormat,
                ),
                popUp(
                  l10n.libraryFilterMetadata,
                  _filterMetadataOptions(context),
                  metadata,
                  onMetadata,
                ),
                popUp(
                  l10n.libraryFilterSort,
                  [
                    for (final mode in librarySortChoices(
                      _availableLibrarySortModes,
                      sortMode,
                    ))
                      (mode, _sortParts(context, mode).name),
                  ],
                  sortMode,
                  onSortMode,
                ),
                popUp(
                  '',
                  [
                    for (final mode in [
                      librarySortWays(sortMode).$1,
                      librarySortWays(sortMode).$2,
                    ])
                      (mode, _sortParts(context, mode).way),
                  ],
                  sortMode,
                  onSortMode,
                  semanticLabel: l10n.libraryFilterSort,
                ),
              ],
            ),
          ),
        ),
        Padding(
          padding: EdgeInsets.symmetric(horizontal: edge),
          child: DesktopSheetButtons(
            children: [
              DesktopPushButton(
                label: l10n.libraryFilterReset,
                onPressed: onReset,
              ),
              const Spacer(),
              DesktopPushButton(
                label: l10n.dialogCancel,
                onPressed: () => Navigator.pop(context),
              ),
              DesktopPushButton(
                label: l10n.libraryFilterApply,
                onPressed: onApply,
                accent: true,
              ),
            ],
          ),
        ),
      ],
    );
  }
}
