part of 'home_tab.dart';

/// Whether Search takes the refreshed Material layout: boxed rows in
/// connected runs, bold headings, pills, on phones, tablets and computers.
/// Mornye and TV (directional navigation) keep their own rows.
bool _plainSearchRows(BuildContext context) =>
    materialRefreshedLayout(context) &&
    MediaQuery.navigationModeOf(context) != NavigationMode.directional;

/// From this pane width Search sets runs side by side: Quick picks pages
/// and the All view's sections.
const double _searchColumnsMinWidth = expandedLayoutBreakpoint;

/// Row cover of the Material phone Search rows, and its corner radius.
const double _plainRowCover = 52;
const double _plainRowCoverRadius = 10;

/// Content inset of a boxed phone row whose end is a 48 dp button, and of
/// one that ends with a chevron.
const _boxedRowPadding = EdgeInsetsDirectional.fromSTEB(12, 8, 4, 8);
const _boxedChevronRowPadding = EdgeInsetsDirectional.fromSTEB(12, 8, 12, 8);

/// The quiet arrow of a boxed row that opens a page.
Widget _boxedRowChevron(BuildContext context) => AppIcon(
  Icons.chevron_right,
  size: 20,
  color: Theme.of(context).colorScheme.onSurfaceVariant,
);

/// The computer menu of something that opens a page: Open, then Save Cover
/// Art when it has one, the long press on its cover.
List<List<ContextMenuAction>> _openMenuGroups(
  BuildContext context, {
  required VoidCallback onOpen,
  VoidCallback? onSaveCover,
}) => [
  [
    ContextMenuAction(
      icon: Icons.open_in_new,
      label: context.l10n.desktopMenuOpen,
      onSelected: onOpen,
    ),
    if (onSaveCover != null)
      ContextMenuAction(
        icon: Icons.image_outlined,
        label: context.l10n.trackSaveCoverArt,
        onSelected: onSaveCover,
      ),
  ],
];

/// Shelf cover of the plain Search feed, its corner radius and gap.
const double _plainShelfCover = 148;
const double _plainShelfCoverRadius = 16;
const double _plainShelfGap = 12;

/// Space above a plain Search section heading, and below it.
const double _plainSectionGap = 32;
const double _plainHeadingGap = 12;

/// How far a plain heading starts inside its rows, on the page title's edge.
const double _plainHeadingInset = 8;

TextStyle? _plainHeadingStyle(BuildContext context) => Theme.of(context)
    .textTheme
    .titleLarge
    ?.copyWith(color: Theme.of(context).colorScheme.onSurface);

/// A song's quality, Dolby Atmos and In Library as one quiet line of text
/// after the artist, in place of tinted badges.
String? _plainTrackFacts(
  BuildContext context,
  Track track, {
  required bool inLibrary,
}) {
  final facts = [
    if (track.audioQuality?.isNotEmpty == true) track.audioQuality!,
    if (track.audioModes?.contains('DOLBY_ATMOS') == true) 'Dolby Atmos',
    if (inLibrary) context.l10n.libraryInLibrary,
  ];
  return facts.isEmpty ? null : facts.join(' · ');
}

/// A song cover with its preview control laid on the artwork, so the row
/// keeps one trailing control. White over artwork, with a soft shadow.
class _PlainPreviewCover extends StatelessWidget {
  const _PlainPreviewCover({
    required this.track,
    required this.cover,
    required this.overArtwork,
  });

  final Track track;
  final Widget cover;

  /// Artwork under the control; a placeholder keeps the page's colours.
  final bool overArtwork;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final button = PreviewButton(track: track, size: 28);
    return Stack(
      alignment: Alignment.center,
      children: [
        cover,
        if (!overArtwork)
          button
        else
          Theme(
            data: theme.copyWith(
              colorScheme: theme.colorScheme.copyWith(
                primary: Colors.white,
                onSurfaceVariant: Colors.white,
              ),
            ),
            child: IconTheme.merge(
              data: const IconThemeData(
                shadows: [Shadow(color: Colors.black54, blurRadius: 8)],
              ),
              child: button,
            ),
          ),
      ],
    );
  }
}

class _SearchProviderDropdown extends ConsumerWidget {
  final VoidCallback? onProviderChanged;

  /// Sets the icon alone on a badge, which turns while this is true.
  final bool? badgeBusy;

  const _SearchProviderDropdown({this.onProviderChanged, this.badgeBusy});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final rawCurrentProvider = ref.watch(
      settingsProvider.select((s) => s.searchProvider),
    );
    final extensions = ref.watch(extensionProvider.select((s) => s.extensions));
    final providerReadiness = ref.watch(
      extensionProvider.select(
        (s) => (isInitialized: s.isInitialized, error: s.error),
      ),
    );
    final colorScheme = Theme.of(context).colorScheme;
    final desktopMornye = searchMornyeDesktop(context);

    final searchProviders = extensions
        .where((ext) => ext.enabled && ext.hasCustomSearch)
        .toList();
    final hasAnyProvider = searchProviders.isNotEmpty;
    final isProviderLoading =
        !providerReadiness.isInitialized && providerReadiness.error == null;

    if (!hasAnyProvider) {
      return Padding(
        padding: const EdgeInsetsDirectional.only(start: 12, end: 8),
        child: SizedBox(
          width: 28,
          height: 28,
          child: Center(
            child: isProviderLoading
                ? AppLoadingIndicator(size: 18, color: colorScheme.primary)
                : Icon(
                    context.adaptiveIcon(Icons.search_off),
                    size: 20,
                    color: colorScheme.onSurfaceVariant,
                  ),
          ),
        ),
      );
    }

    final currentExt = resolveSearchExtension(
      searchProviders,
      rawCurrentProvider,
    );
    final automatic = currentExt?.id != rawCurrentProvider;

    IconData displayIcon = Icons.search;
    String? iconPath;
    if (currentExt != null) {
      iconPath = currentExt.iconPath;
      if (currentExt.searchBehavior?.icon != null) {
        displayIcon = _getIconFromName(currentExt.searchBehavior!.icon!);
      }
    }

    final badgeBusy = this.badgeBusy;
    final badgeInk = colorScheme.onSecondaryContainer;
    return Padding(
      padding: EdgeInsetsDirectional.only(start: badgeBusy == null ? 8 : 0),
      child: AppMenuButton<String>(
        fieldPicker: true,
        icon: badgeBusy != null
            ? _TurningBadge(
                turning: badgeBusy,
                color: colorScheme.secondaryContainer,
                child: iconPath != null && iconPath.isNotEmpty
                    ? ClipRRect(
                        borderRadius: BorderRadius.circular(6),
                        child: Image(
                          image: ExtensionIconImage(
                            FileImage(File(iconPath)),
                            extent:
                                (20 * MediaQuery.devicePixelRatioOf(context))
                                    .ceil(),
                          ),
                          width: 20,
                          height: 20,
                          fit: BoxFit.cover,
                          errorBuilder: (_, e, st) =>
                              Icon(displayIcon, size: 20, color: badgeInk),
                        ),
                      )
                    : Icon(displayIcon, size: 20, color: badgeInk),
              )
            : Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  if (iconPath != null && iconPath.isNotEmpty)
                    ClipRRect(
                      borderRadius: BorderRadius.circular(4),
                      child: Image(
                        image: ExtensionIconImage(
                          FileImage(File(iconPath)),
                          extent: (20 * MediaQuery.devicePixelRatioOf(context))
                              .ceil(),
                        ),
                        width: 20,
                        height: 20,
                        fit: BoxFit.cover,
                        errorBuilder: (_, e, st) => Icon(displayIcon, size: 20),
                      ),
                    )
                  else if (desktopMornye)
                    AppIcon.adaptive(
                      displayIcon,
                      size: 16,
                      color: colorScheme.onSurfaceVariant,
                    )
                  else
                    Icon(displayIcon, size: 20),
                  // A computer marks the pop-up with a small chevron.
                  if (desktopMornye) ...[
                    const SizedBox(width: 3),
                    Icon(
                      CupertinoIcons.chevron_down,
                      size: 10,
                      color: colorScheme.onSurfaceVariant,
                    ),
                  ] else ...[
                    const SizedBox(width: 2),
                    Icon(
                      context.adaptiveIcon(Icons.arrow_drop_down),
                      size: 16,
                      color: colorScheme.onSurfaceVariant,
                    ),
                  ],
                ],
              ),
        tooltip: context.l10n.homeChangeSearchProviderTooltip,
        offset: const Offset(0, 40),
        alignStart: true,
        onSelected: (providerId) {
          ref.read(settingsProvider.notifier).setSearchProvider(providerId);
          onProviderChanged?.call();
        },
        items: [
          AppMenuItem(
            value: '',
            label:
                '${context.l10n.extensionsHomeFeedAuto} (${resolveSearchExtension(searchProviders)!.displayName})',
            selected: automatic,
            leading: const Icon(Icons.auto_awesome, size: 20),
          ),
          for (final ext in searchProviders)
            AppMenuItem(
              value: ext.id,
              label: ext.displayName,
              selected: !automatic && currentExt?.id == ext.id,
              leading: ext.iconPath != null && ext.iconPath!.isNotEmpty
                  ? ClipRRect(
                      borderRadius: BorderRadius.circular(4),
                      child: Image(
                        image: ExtensionIconImage(
                          FileImage(File(ext.iconPath!)),
                          extent: (20 * MediaQuery.devicePixelRatioOf(context))
                              .ceil(),
                        ),
                        width: 20,
                        height: 20,
                        fit: BoxFit.cover,
                        errorBuilder: (_, e, st) => Icon(
                          _getIconFromName(ext.searchBehavior?.icon),
                          size: 20,
                        ),
                      ),
                    )
                  : Icon(_getIconFromName(ext.searchBehavior?.icon), size: 20),
            ),
        ],
      ),
    );
  }

  IconData _getIconFromName(String? iconName) {
    switch (iconName) {
      case 'video':
      case 'movie':
        return Icons.video_library;
      case 'music':
        return Icons.music_note;
      case 'podcast':
        return Icons.podcasts;
      case 'book':
      case 'audiobook':
        return Icons.menu_book;
      case 'cloud':
        return Icons.cloud;
      case 'download':
        return Icons.download;
      default:
        return Icons.search;
    }
  }
}

/// A flower behind an extension's icon. It turns while the extension looks,
/// and runs out to an upright petal when it is done.
class _TurningBadge extends StatefulWidget {
  const _TurningBadge({
    required this.turning,
    required this.color,
    required this.child,
  });

  final bool turning;
  final Color color;
  final Widget child;

  @override
  State<_TurningBadge> createState() => _TurningBadgeState();
}

class _TurningBadgeState extends State<_TurningBadge>
    with SingleTickerProviderStateMixin {
  // Only the short ease out needs its own ticker. Loading can last as long
  // as the request, so the turn shares the decorative clock.
  late final _turn = DecorativePhase(
    MotionPace.duration(const Duration(milliseconds: 4200)),
  )..addListener(_rotate);
  late final _angle = AnimationController(vsync: this);
  double _offset = 0;
  bool _visible = true;
  bool _enabled = false;

  void _rotate() => _angle.value = (_offset + _turn.value) % 1;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _enabled =
        TickerMode.valuesOf(context).enabled &&
        !MediaQuery.disableAnimationsOf(context);
    _follow();
  }

  @override
  void didUpdateWidget(_TurningBadge oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.turning != widget.turning) _follow();
  }

  void _follow() {
    if (!_enabled || !_visible) {
      _turn.stop();
      _angle.value = 0;
    } else if (widget.turning) {
      if (_turn.isRunning) return;
      _angle.stop();
      _offset = _angle.value - _turn.value;
      _turn.start();
    } else if (_turn.isRunning) {
      _turn.stop();
      // Twelve petals: the next one is never far.
      final next = ((_angle.value * 12).floor() + 2) / 12;
      unawaited(
        _angle.animateTo(
          math.min(1, next),
          duration: MotionPace.duration(const Duration(milliseconds: 520)),
          curve: Curves.easeOutCubic,
        ),
      );
    }
  }

  @override
  void dispose() {
    _turn.dispose();
    _angle.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => OnScreenListener(
    onChanged: (visible) {
      _visible = visible;
      _follow();
    },
    child: SizedBox.square(
      dimension: 40,
      child: Stack(
        alignment: Alignment.center,
        children: [
          Positioned.fill(
            child: RepaintBoundary(
              child: RotationTransition(
                turns: _angle,
                child: AppShapeClip(
                  kind: AppShapes.brand,
                  child: ColoredBox(color: widget.color),
                ),
              ),
            ),
          ),
          widget.child,
        ],
      ),
    ),
  );
}

({bool isInHistory, bool isQueued, bool isInLocalLibrary}) _watchSearchSong(
  WidgetRef ref,
  Track track,
  ProviderListenable<bool> history,
  bool showLocalLibraryIndicator,
) => (
  isInHistory: ref.watch(history),
  isQueued: ref.watch(
    downloadQueueLookupProvider.select(
      (lookup) => lookup.byTrackId.containsKey(track.id),
    ),
  ),
  isInLocalLibrary:
      showLocalLibraryIndicator &&
      ref.watch(
        localLibraryProvider.select(
          (state) => state.existsInLibrary(
            isrc: track.isrc,
            trackName: track.name,
            artistName: track.artistName,
          ),
        ),
      ),
);

class _TrackItemWithStatus extends ConsumerWidget {
  final Track track;
  final bool showDivider;
  final void Function({bool forceQualityPicker}) onDownload;
  final String? searchExtensionId;
  final bool showLocalLibraryIndicator;
  final Map<String, (double, double)> thumbnailSizesByExtensionId;
  final VoidCallback onSaveCover;

  final ProviderListenable<bool> history;

  /// Sets the album and length in columns before More, for a wide list of
  /// songs alone.
  final bool columns;

  const _TrackItemWithStatus({
    super.key,
    required this.track,
    required this.showDivider,
    required this.onDownload,
    required this.searchExtensionId,
    required this.showLocalLibraryIndicator,
    required this.thumbnailSizesByExtensionId,
    required this.history,
    required this.onSaveCover,
    this.columns = false,
  });

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final colorScheme = Theme.of(context).colorScheme;

    final (:isInHistory, :isQueued, :isInLocalLibrary) = _watchSearchSong(
      ref,
      track,
      history,
      showLocalLibraryIndicator,
    );

    double thumbWidth = 56;
    double thumbHeight = 56;

    final extensionId = track.source ?? searchExtensionId;
    final thumbSize = extensionId == null
        ? null
        : thumbnailSizesByExtensionId[extensionId];
    if (thumbSize != null) {
      thumbWidth = thumbSize.$1;
      thumbHeight = thumbSize.$2;
    }

    final hasCover = track.coverUrl?.isNotEmpty == true;

    if (_plainSearchRows(context)) {
      final row = _buildPlain(
        context,
        ref,
        isQueued: isQueued,
        isInHistory: isInHistory,
        isInLocalLibrary: isInLocalLibrary,
        thumbWidth: thumbWidth,
        thumbHeight: thumbHeight,
      );
      if (!isDesktopPlatform) return row;
      return DesktopContextMenuRegion(
        onContextMenu: (position) =>
            TrackCollectionQuickActions.showTrackOptionsSheet(
              context,
              ref,
              track,
              position: position,
              hasLocalPlaybackCandidate: isInHistory || isInLocalLibrary,
              onSaveCover: hasCover ? onSaveCover : null,
            ),
        child: RowActionHost(child: row),
      );
    }

    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        DesktopContextMenuRegion(
          onContextMenu: (position) =>
              TrackCollectionQuickActions.showTrackOptionsSheet(
                context,
                ref,
                track,
                position: position,
                hasLocalPlaybackCandidate: isInHistory || isInLocalLibrary,
              ),
          child: InkWell(
            onTap: () => activate(
              context,
              ref,
              track,
              isQueued: isQueued,
              isInHistory: isInHistory,
              isInLocalLibrary: isInLocalLibrary,
              onDownload: onDownload,
            ),
            onLongPress: () =>
                TrackCollectionQuickActions.showTrackOptionsSheet(
                  context,
                  ref,
                  track,
                  held: true,
                  hasLocalPlaybackCandidate: isInHistory || isInLocalLibrary,
                ),
            splashColor: rowSplash(
              context,
              colorScheme.primary.withValues(alpha: 0.12),
            ),
            highlightColor: rowHighlight(
              context,
              colorScheme.primary.withValues(alpha: 0.08),
            ),
            child: Padding(
              padding: EdgeInsetsDirectional.fromSTEB(
                12,
                context.tokens.trackRowPaddingV,
                6,
                context.tokens.trackRowPaddingV,
              ),
              child: Row(
                children: [
                  Semantics(
                    label:
                        '${context.l10n.dialogDownload} '
                        '${context.l10n.editMetadataFieldCover}: ${track.name}',
                    button: hasCover,
                    onLongPress: hasCover ? onSaveCover : null,
                    child: GestureDetector(
                      behavior: HitTestBehavior.opaque,
                      excludeFromSemantics: true,
                      onLongPress: hasCover ? onSaveCover : null,
                      child: ClipRRect(
                        borderRadius: BorderRadius.circular(10),
                        child: LocalOrNetworkCoverImage(
                          url: track.coverUrl ?? '',
                          width: thumbWidth,
                          height: thumbHeight,
                          placeholder: (_) => Container(
                            width: thumbWidth,
                            height: thumbHeight,
                            color: colorScheme.surfaceContainerHighest,
                            child: Icon(
                              context.adaptiveIcon(Icons.music_note),
                              color: colorScheme.onSurfaceVariant,
                            ),
                          ),
                        ),
                      ),
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          track.name,
                          style: Theme.of(context).textTheme.bodyMedium
                              ?.copyWith(
                                fontWeight: context.isMornye
                                    ? FontWeight.w600
                                    : FontWeight.w500,
                              ),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                        ),
                        const SizedBox(height: 2),
                        TrackMetadataBadgesLine(
                          primary: ClickableArtistName(
                            artistName: track.artistName,
                            artistId: track.artistId,
                            coverUrl: track.coverUrl,
                            extensionId: extensionId,
                            style: Theme.of(context).textTheme.bodySmall
                                ?.copyWith(color: colorScheme.onSurfaceVariant),
                          ),
                          badges: [
                            ...buildQualityBadges(
                              audioQuality: track.audioQuality,
                              audioModes: track.audioModes,
                              colorScheme: colorScheme,
                              explicit: track.isExplicit,
                            ),
                            if (isInLocalLibrary) const InLibraryBadge(),
                          ],
                        ),
                      ],
                    ),
                  ),
                  PreviewButton(track: track),
                  TrackCollectionQuickActions(
                    track: track,
                    hasLocalPlaybackCandidate: isInHistory || isInLocalLibrary,
                  ),
                ],
              ),
            ),
          ),
        ),
        if (showDivider)
          Divider(
            height: 1,
            thickness: 1,
            indent: thumbWidth + 24,
            endIndent: 12,
            color: colorScheme.outlineVariant.withValues(alpha: 0.3),
          ),
      ],
    );
  }

  /// The Material phone row, boxed by its connected run: the preview on the
  /// cover, quality as plain text and More as the one trailing control.
  Widget _buildPlain(
    BuildContext context,
    WidgetRef ref, {
    required bool isQueued,
    required bool isInHistory,
    required bool isInLocalLibrary,
    required double thumbWidth,
    required double thumbHeight,
  }) {
    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;
    final hasCover = track.coverUrl?.isNotEmpty == true;
    // Wide provider thumbnails keep their shape at the row's cover height.
    final coverWidth = (_plainRowCover * thumbWidth / thumbHeight).clamp(
      _plainRowCover,
      _plainRowCover * 16 / 9,
    );
    final hasLocalCandidate = isInHistory || isInLocalLibrary;
    final facts = _plainTrackFacts(context, track, inLibrary: isInLocalLibrary);
    final supporting = theme.textTheme.bodySmall?.copyWith(
      color: colorScheme.onSurfaceVariant,
    );
    final cover = ClipRRect(
      borderRadius: BorderRadius.circular(_plainRowCoverRadius),
      child: LocalOrNetworkCoverImage(
        url: track.coverUrl ?? '',
        width: coverWidth,
        height: _plainRowCover,
        placeholder: (_) => Container(
          width: coverWidth,
          height: _plainRowCover,
          color: colorScheme.surfaceContainerHigh,
          // The preview glyph takes the middle when there is one.
          child: track.hasPreview
              ? null
              : Icon(
                  context.adaptiveIcon(Icons.music_note),
                  color: colorScheme.onSurfaceVariant,
                ),
        ),
      ),
    );

    return InkWell(
      onTap: () => activate(
        context,
        ref,
        track,
        isQueued: isQueued,
        isInHistory: isInHistory,
        isInLocalLibrary: isInLocalLibrary,
        onDownload: onDownload,
      ),
      onLongPress: () => TrackCollectionQuickActions.showTrackOptionsSheet(
        context,
        ref,
        track,
        held: true,
        hasLocalPlaybackCandidate: hasLocalCandidate,
      ),
      child: Padding(
        padding: _boxedRowPadding,
        child: Row(
          children: [
            Semantics(
              label:
                  '${context.l10n.dialogDownload} '
                  '${context.l10n.editMetadataFieldCover}: ${track.name}',
              button: hasCover,
              onLongPress: hasCover ? onSaveCover : null,
              child: GestureDetector(
                behavior: HitTestBehavior.opaque,
                excludeFromSemantics: true,
                onLongPress: hasCover ? onSaveCover : null,
                child: _PlainPreviewCover(
                  track: track,
                  cover: cover,
                  overArtwork: hasCover,
                ),
              ),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  ExplicitTrackTitle(
                    title: track.name,
                    explicit: track.isExplicit,
                    style: theme.textTheme.bodyLarge?.copyWith(
                      fontWeight: FontWeight.w500,
                      color: colorScheme.onSurface,
                    ),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                  Row(
                    children: [
                      Flexible(
                        flex: 3,
                        child: ClickableArtistName(
                          artistName: track.artistName,
                          artistId: track.artistId,
                          coverUrl: track.coverUrl,
                          extensionId: track.source ?? searchExtensionId,
                          style: supporting,
                        ),
                      ),
                      if (facts != null)
                        Flexible(
                          flex: 2,
                          child: Text(
                            ' · $facts',
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: supporting,
                          ),
                        ),
                    ],
                  ),
                ],
              ),
            ),
            if (columns) ...[
              SizedBox(width: context.tokens.gapLg),
              SizedBox(
                width: (MediaQuery.widthOf(context) * 0.18).clamp(140, 260),
                child: Text(
                  track.albumName,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: supporting,
                ),
              ),
              SizedBox(width: context.tokens.gapLg),
              SizedBox(
                width: 44,
                child: Text(
                  track.duration > 0 ? formatClock(track.duration) : '',
                  maxLines: 1,
                  textAlign: TextAlign.end,
                  style: supporting?.copyWith(
                    fontFeatures: const [FontFeature.tabularFigures()],
                  ),
                ),
              ),
              SizedBox(width: context.tokens.gapSm),
            ],
            RowActionReveal(
              child: TrackCollectionQuickActions(
                track: track,
                hasLocalPlaybackCandidate: hasLocalCandidate,
              ),
            ),
          ],
        ),
      ),
    );
  }

  /// A tap on a search song: skip a queued song, play a copy the person
  /// already has unless duplicates or variants are allowed, otherwise
  /// download it. The desktop song table runs the same on a click.
  static Future<void> activate(
    BuildContext context,
    WidgetRef ref,
    Track track, {
    required bool isQueued,
    required bool isInHistory,
    required bool isInLocalLibrary,
    required void Function({bool forceQualityPicker}) onDownload,
  }) async {
    if (isQueued) return;

    void download({required bool another}) => LiftedCover.opening(
      context,
      () => onDownload(forceQualityPicker: another),
    );

    final settings = ref.read(settingsProvider);
    final allowExistingDownload =
        settings.allowQualityVariants || !settings.deduplicateDownloads;

    if (!allowExistingDownload && (isInHistory || isInLocalLibrary)) {
      if (await playLocalIfAvailable(context, ref, track)) return;
    }

    if (!allowExistingDownload && isInLocalLibrary) {
      if (context.mounted) {
        showAppSnackBar(
          context,
          content: Text(context.l10n.snackbarAlreadyInLibrary(track.name)),
        );
      }
      return;
    }

    if (!allowExistingDownload) {
      final historyNotifier = ref.read(downloadHistoryProvider.notifier);
      final historyItem = await historyNotifier.findExistingTrackAsync(
        historyLookupForTrack(track),
      );
      if (historyItem != null) {
        final exists =
            await fileExists(historyItem.filePath) ||
            await historyNotifier.settleMissingDownload(historyItem) != null;
        if (exists) {
          if (context.mounted) {
            showAppSnackBar(
              context,
              content: Text(context.l10n.snackbarAlreadyDownloaded(track.name)),
            );
          }
          return;
        }
      }
    }

    download(
      another:
          settings.allowQualityVariants && (isInHistory || isInLocalLibrary),
    );
  }
}

class _CollectionItemWidget extends StatelessWidget {
  final Track item;
  final bool showDivider;
  final VoidCallback onTap;
  final VoidCallback onSaveCover;

  const _CollectionItemWidget({
    super.key,
    required this.item,
    required this.showDivider,
    required this.onTap,
    required this.onSaveCover,
  });

  /// The artist or owner of [item], or its kind when the provider gives
  /// none.
  static String subtitleOf(BuildContext context, Track item) {
    if (item.artistName.isNotEmpty) return item.artistName;
    if (item.isPlaylistItem) return context.l10n.recentTypePlaylist;
    if (item.isArtistItem) return context.l10n.recentTypeArtist;
    return context.l10n.recentTypeAlbum;
  }

  @override
  Widget build(BuildContext context) {
    final row = _buildRow(context);
    if (!isDesktopPlatform || context.isMornye) return row;
    // A computer opens the row's menu at the pointer, as a wide cell does.
    return DesktopContextMenuRegion(
      onContextMenu: (position) => showContextMenu(
        context,
        position: position,
        subject: MenuSubject(
          title: item.name,
          subtitle: subtitleOf(context, item),
          art: item.coverUrl,
          round: item.isArtistItem,
        ),
        groups: _openMenuGroups(
          context,
          onOpen: onTap,
          onSaveCover: item.coverUrl?.isNotEmpty == true ? onSaveCover : null,
        ),
      ),
      child: row,
    );
  }

  Widget _buildRow(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    final isPlaylist = item.isPlaylistItem;
    final isArtist = item.isArtistItem;

    IconData placeholderIcon = Icons.album;
    if (isPlaylist) placeholderIcon = Icons.playlist_play;
    if (isArtist) placeholderIcon = Icons.person;

    final hasCover = item.coverUrl != null && item.coverUrl!.isNotEmpty;
    final plain = _plainSearchRows(context);
    final coverSize = plain ? _plainRowCover : 56.0;
    // A refreshed Material artist without a picture keeps its shape in tone.
    final tonalArtist = isArtist && materialRefreshedLayout(context);
    final image = LocalOrNetworkCoverImage(
      url: item.coverUrl ?? '',
      width: coverSize,
      height: coverSize,
      placeholder: (_) => Container(
        width: coverSize,
        height: coverSize,
        color: tonalArtist
            ? colorScheme.secondaryContainer
            : plain
            ? colorScheme.surfaceContainerHigh
            : colorScheme.surfaceContainerHighest,
        child: Icon(
          context.adaptiveIcon(placeholderIcon),
          color: tonalArtist
              ? colorScheme.onSecondaryContainer
              : colorScheme.onSurfaceVariant,
        ),
      ),
    );
    final cover = Semantics(
      label:
          '${context.l10n.dialogDownload} '
          '${context.l10n.editMetadataFieldCover}: ${item.name}',
      button: hasCover,
      onLongPress: hasCover ? onSaveCover : null,
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        excludeFromSemantics: true,
        onLongPress: hasCover ? onSaveCover : null,
        child: isArtist
            ? AppShapeClip(
                kind: AppShapes.artist,
                fallbackRadius: BorderRadius.circular(28),
                child: image,
              )
            : ClipRRect(borderRadius: BorderRadius.circular(10), child: image),
      ),
    );
    if (plain) {
      final textTheme = Theme.of(context).textTheme;
      // A boxed row of its run; the quiet arrow says it opens a page.
      return InkWell(
        onTap: onTap,
        child: Padding(
          padding: _boxedChevronRowPadding,
          child: Row(
            children: [
              cover,
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      item.name,
                      style: textTheme.bodyLarge?.copyWith(
                        fontWeight: FontWeight.w500,
                        color: colorScheme.onSurface,
                      ),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                    Text(
                      subtitleOf(context, item),
                      style: textTheme.bodySmall?.copyWith(
                        color: colorScheme.onSurfaceVariant,
                      ),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 8),
              _boxedRowChevron(context),
            ],
          ),
        ),
      );
    }
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        InkWell(
          onTap: onTap,
          splashColor: rowSplash(
            context,
            colorScheme.primary.withValues(alpha: 0.12),
          ),
          highlightColor: rowHighlight(
            context,
            colorScheme.primary.withValues(alpha: 0.08),
          ),
          child: Padding(
            padding: EdgeInsets.symmetric(
              horizontal: 12,
              vertical: context.tokens.trackRowPaddingV,
            ),
            child: Row(
              children: [
                cover,
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        item.name,
                        style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                          fontWeight: context.isMornye
                              ? FontWeight.w600
                              : FontWeight.w500,
                        ),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                      const SizedBox(height: 2),
                      Text(
                        subtitleOf(context, item),
                        style: Theme.of(context).textTheme.bodySmall?.copyWith(
                          color: colorScheme.onSurfaceVariant,
                        ),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                    ],
                  ),
                ),
                if (!context.isMornye)
                  Icon(
                    context.adaptiveIcon(Icons.chevron_right),
                    color: colorScheme.onSurfaceVariant,
                    size: 24,
                  ),
              ],
            ),
          ),
        ),
        if (showDivider)
          Divider(
            height: 1,
            thickness: 1,
            indent: 80,
            endIndent: 12,
            color: colorScheme.outlineVariant.withValues(alpha: 0.3),
          ),
      ],
    );
  }
}

/// The cover a downloaded file carries, for whatever draws it: its path once
/// the resolver has it, null while the file has none or is not read yet.
class _DownloadedCoverSource extends StatefulWidget {
  const _DownloadedCoverSource({
    required this.downloadedFilePath,
    required this.builder,
    this.remoteUrl,
    this.cacheWidth,
  });

  final String? downloadedFilePath;

  /// The cover's online address; a change of it asks the resolver again.
  final String? remoteUrl;

  /// The width in pixels the cover is decoded at, when the builder decodes
  /// it at one that is known.
  final int? cacheWidth;
  final Widget Function(BuildContext context, String? embeddedCoverPath)
  builder;

  @override
  State<_DownloadedCoverSource> createState() => _DownloadedCoverSourceState();
}

class _DownloadedCoverSourceState extends State<_DownloadedCoverSource> {
  String? _embeddedCoverPath;
  bool _refreshScheduled = false;

  @override
  void initState() {
    super.initState();
    _embeddedCoverPath = _resolveEmbeddedCoverPath();
    DownloadedEmbeddedCoverResolver.previewsCleared.addListener(
      _onEmbeddedCoverChanged,
    );
  }

  @override
  void dispose() {
    DownloadedEmbeddedCoverResolver.previewsCleared.removeListener(
      _onEmbeddedCoverChanged,
    );
    super.dispose();
  }

  @override
  void didUpdateWidget(covariant _DownloadedCoverSource oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.downloadedFilePath != widget.downloadedFilePath ||
        oldWidget.remoteUrl != widget.remoteUrl) {
      final nextPath = _resolveEmbeddedCoverPath();
      if (nextPath != _embeddedCoverPath) {
        setState(() => _embeddedCoverPath = nextPath);
      }
    }
  }

  String? _resolveEmbeddedCoverPath() {
    final filePath = widget.downloadedFilePath;
    if (filePath == null || filePath.isEmpty) return null;
    return DownloadedEmbeddedCoverResolver.resolve(
      filePath,
      onChanged: _onEmbeddedCoverChanged,
      width: widget.cacheWidth,
    );
  }

  void _onEmbeddedCoverChanged() {
    if (!mounted || _refreshScheduled) return;
    _refreshScheduled = true;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _refreshScheduled = false;
      if (!mounted) return;
      final nextPath = _resolveEmbeddedCoverPath();
      if (nextPath != _embeddedCoverPath) {
        setState(() => _embeddedCoverPath = nextPath);
      }
    });
  }

  @override
  Widget build(BuildContext context) =>
      widget.builder(context, _embeddedCoverPath);
}

class _DownloadedOrRemoteCover extends StatelessWidget {
  final String? downloadedFilePath;
  final String? imageUrl;
  final double width;
  final double height;
  final BorderRadius borderRadius;
  final IconData fallbackIcon;
  final double fallbackIconSize;
  final ColorScheme colorScheme;

  const _DownloadedOrRemoteCover({
    required this.downloadedFilePath,
    required this.imageUrl,
    required this.width,
    required this.height,
    required this.borderRadius,
    required this.fallbackIcon,
    required this.colorScheme,
    this.fallbackIconSize = 24,
  });

  Widget _fallback(BuildContext context) {
    return Container(
      width: width,
      height: height,
      color: colorScheme.surfaceContainerHighest,
      child: Icon(
        context.adaptiveIcon(fallbackIcon),
        color: colorScheme.onSurfaceVariant,
        size: fallbackIconSize,
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final cacheWidth = (width * 2).round();
    final cacheHeight = (height * 2).round();
    final remote = imageUrl;

    return _DownloadedCoverSource(
      downloadedFilePath: downloadedFilePath,
      remoteUrl: remote,
      cacheWidth: cacheWidth,
      builder: (context, embeddedCoverPath) {
        Widget child;
        if (embeddedCoverPath != null) {
          child = Image.file(
            File(embeddedCoverPath),
            width: width,
            height: height,
            fit: BoxFit.cover,
            cacheWidth: cacheWidth,
            cacheHeight: cacheHeight,
            gaplessPlayback: true,
            filterQuality: FilterQuality.low,
            errorBuilder: (context, _, _) => _fallback(context),
          );
        } else if (remote != null && remote.isNotEmpty) {
          child = LocalOrNetworkCoverImage(
            url: remote,
            width: width,
            height: height,
            networkCacheWidth: cacheWidth,
            placeholder: _fallback,
          );
        } else {
          child = _fallback(context);
        }

        return ClipRRect(borderRadius: borderRadius, child: child);
      },
    );
  }
}

class _QuickPicksPageView extends StatefulWidget {
  final ExploreSection section;
  final ColorScheme colorScheme;
  final int itemsPerPage;
  final int totalPages;
  final ExploreItemTap onItemTap;
  final ExploreItemTap onItemMenu;

  /// A right click on a computer's Material row, at the pointer.
  final void Function(ExploreItem item, BuildContext context, Offset position)?
  onItemContextMenu;

  /// Opens the feed, where the plain heading sits closer to the field.
  final bool first;

  const _QuickPicksPageView({
    required this.section,
    required this.colorScheme,
    required this.itemsPerPage,
    required this.totalPages,
    required this.onItemTap,
    required this.onItemMenu,
    this.onItemContextMenu,
    this.first = false,
  });

  @override
  State<_QuickPicksPageView> createState() => _QuickPicksPageViewState();
}

class _QuickPicksPageViewState extends State<_QuickPicksPageView> {
  final _currentPage = ValueNotifier(0);
  final _pageController = PageController();

  @override
  void dispose() {
    _currentPage.dispose();
    _pageController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, constraints) => _buildPages(
      context,
      columns:
          _plainSearchRows(context) &&
              widget.totalPages > 1 &&
              constraints.maxWidth >= _searchColumnsMinWidth
          ? 2
          : 1,
    ),
  );

  Widget _buildPages(BuildContext context, {required int columns}) {
    final plain = _plainSearchRows(context);
    final edge = searchSectionEdge(context) - homeContentInset(context);
    final totalPages = (widget.totalPages / columns).ceil();

    // A pane grown past the breakpoint holds fewer pages.
    if (totalPages > 0 && _currentPage.value >= totalPages) {
      _currentPage.value = totalPages - 1;
    }
    // A phone page is one connected run: boxed rows 2 dp apart, 4 above.
    final rowHeight = MediaQuery.textScalerOf(context).scale(plain ? 68 : 64);
    final pageHeight = plain
        ? widget.itemsPerPage * rowHeight + 4 + (widget.itemsPerPage - 1) * 2
        : widget.itemsPerPage * rowHeight;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Padding(
          padding: plain
              ? EdgeInsetsDirectional.fromSTEB(
                  16 + _plainHeadingInset,
                  widget.first ? 16 : _plainSectionGap,
                  16,
                  _plainHeadingGap - 4,
                )
              : EdgeInsets.fromLTRB(edge, 16, edge, 8),
          child: Row(
            children: [
              Expanded(
                child: Text(
                  widget.section.title,
                  style: plain
                      ? _plainHeadingStyle(context)
                      : Theme.of(context).textTheme.titleMedium?.copyWith(
                          fontWeight: FontWeight.bold,
                        ),
                ),
              ),
              if (isDesktopPlatform && totalPages > 1)
                ValueListenableBuilder(
                  valueListenable: _currentPage,
                  builder: (context, page, _) =>
                      _pageButtons(context, page, totalPages),
                ),
            ],
          ),
        ),
        SizedBox(
          height: pageHeight,
          child: PageView.builder(
            controller: _pageController,
            itemCount: totalPages,
            // Only the controls change as the drag crosses the midpoint.
            onPageChanged: (page) => _currentPage.value = page,
            itemBuilder: (context, pageIndex) {
              Widget run(int runIndex) {
                final startIndex = runIndex * widget.itemsPerPage;
                if (startIndex >= widget.section.items.length) {
                  return const SizedBox.shrink();
                }
                final endIndex = (startIndex + widget.itemsPerPage).clamp(
                  0,
                  widget.section.items.length,
                );
                final pageItemCount = endIndex - startIndex;

                return Column(
                  children: List.generate(pageItemCount, (index) {
                    final item = widget.section.items[startIndex + index];
                    final row = Builder(
                      builder: (itemContext) =>
                          _buildQuickPickItem(itemContext, item),
                    );
                    return KeyedSubtree(
                      key: ValueKey(
                        'quick-pick-${item.type}-${item.id}-${item.uri}',
                      ),
                      child: plain
                          ? ConnectedGroupRow(
                              index: index,
                              count: pageItemCount,
                              pressable: true,
                              child: row,
                            )
                          : row,
                    );
                  }),
                );
              }

              if (columns == 1) return run(pageIndex);
              return Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  for (var column = 0; column < columns; column++)
                    Expanded(child: run(pageIndex * columns + column)),
                ],
              );
            },
          ),
        ),
        if (totalPages > 1)
          Padding(
            padding: const EdgeInsets.only(top: 8, bottom: 4),
            child: ValueListenableBuilder(
              valueListenable: _currentPage,
              builder: (context, page, _) {
                final dot = AppMotion.spatialFast(
                  context,
                  const AppMotionSpec(Duration.zero, Curves.linear),
                  mornye: MornyeMotion.fast,
                );
                // Plain dots stay small; the page is marked by the accent.
                final activeSize = plain ? 6.0 : 8.0;
                return Row(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: List.generate(totalPages, (index) {
                    final isActive = index == page;
                    return AnimatedContainer(
                      duration: dot.duration,
                      curve: dot.curve,
                      width: isActive ? activeSize : 6,
                      height: isActive ? activeSize : 6,
                      margin: const EdgeInsets.symmetric(horizontal: 3),
                      decoration: BoxDecoration(
                        shape: BoxShape.circle,
                        color: isActive
                            ? widget.colorScheme.primary
                            : widget.colorScheme.onSurfaceVariant.withValues(
                                alpha: 0.3,
                              ),
                      ),
                    );
                  }),
                );
              },
            ),
          ),
      ],
    );
  }

  Widget _pageButtons(BuildContext context, int page, int totalPages) {
    final strings = MaterialLocalizations.of(context);
    final motion = AppMotion.spatial(
      context,
      const AppMotionSpec(Duration(milliseconds: 250), Curves.easeOut),
    );
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        AppIconButton(
          tooltip: strings.previousPageTooltip,
          icon: const AppIcon.adaptive(Icons.chevron_left),
          onPressed: page > 0
              ? () => _pageController.previousPage(
                  duration: motion.duration,
                  curve: motion.curve,
                )
              : null,
        ),
        AppIconButton(
          tooltip: strings.nextPageTooltip,
          icon: const AppIcon.adaptive(Icons.chevron_right),
          onPressed: page < totalPages - 1
              ? () => _pageController.nextPage(
                  duration: motion.duration,
                  curve: motion.curve,
                )
              : null,
        ),
      ],
    );
  }

  Widget _buildQuickPickItem(BuildContext itemContext, ExploreItem item) {
    final plain = _plainSearchRows(itemContext);
    final coverSize = plain ? _plainRowCover : 48.0;
    final placeholderFill = plain
        ? widget.colorScheme.surfaceContainerHigh
        : widget.colorScheme.surfaceContainerHighest;
    int? previewWidth() =>
        CachedCoverImage.cacheExtentForLogicalSize(itemContext, coverSize);
    final onContextMenu = widget.onItemContextMenu;
    final row = InkWell(
      onTap: () => widget.onItemTap(
        item,
        itemContext,
        previewCacheWidth: previewWidth(),
      ),
      child: Padding(
        padding: plain
            ? _boxedRowPadding
            : EdgeInsets.symmetric(
                horizontal:
                    searchSectionEdge(context) - homeContentInset(context),
                vertical: 8,
              ),
        child: Row(
          children: [
            DownloadableCover(
              coverUrl: item.coverUrl,
              baseName: '${item.artists} - ${item.name}',
              child: ClipRRect(
                borderRadius: BorderRadius.circular(
                  plain ? _plainRowCoverRadius : 4,
                ),
                child: item.coverUrl != null && item.coverUrl!.isNotEmpty
                    ? CachedCoverImage(
                        imageUrl: item.coverUrl!,
                        width: coverSize,
                        height: coverSize,
                        fit: BoxFit.cover,
                        errorWidget: (context, url, error) => Container(
                          width: coverSize,
                          height: coverSize,
                          color: placeholderFill,
                          child: Icon(
                            context.adaptiveIcon(Icons.music_note),
                            color: widget.colorScheme.onSurfaceVariant,
                            size: 24,
                          ),
                        ),
                      )
                    : Container(
                        width: coverSize,
                        height: coverSize,
                        color: placeholderFill,
                        child: Icon(
                          context.adaptiveIcon(Icons.music_note),
                          color: widget.colorScheme.onSurfaceVariant,
                          size: 24,
                        ),
                      ),
              ),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisSize: MainAxisSize.min,
                children: [
                  ExplicitTrackTitle(
                    title: item.name,
                    explicit: item.explicit == true,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: plain
                        ? Theme.of(context).textTheme.bodyLarge?.copyWith(
                            fontWeight: FontWeight.w500,
                            color: widget.colorScheme.onSurface,
                          )
                        : Theme.of(context).textTheme.bodyMedium?.copyWith(
                            color: widget.colorScheme.onSurface,
                          ),
                  ),
                  if (item.artists.isNotEmpty)
                    ClickableArtistName(
                      artistName: item.artists,
                      coverUrl: item.coverUrl,
                      extensionId: item.providerId,
                      style: Theme.of(context).textTheme.bodySmall?.copyWith(
                        color: widget.colorScheme.onSurfaceVariant,
                      ),
                    ),
                ],
              ),
            ),
            Builder(
              builder: (buttonContext) => AppIconButton(
                tooltip: MaterialLocalizations.of(context).showMenuTooltip,
                icon: Icon(
                  Icons.more_vert,
                  color: widget.colorScheme.onSurfaceVariant,
                  size: 20,
                ),
                onPressed: () => widget.onItemMenu(
                  item,
                  buttonContext,
                  previewCacheWidth: previewWidth(),
                ),
                padding: EdgeInsets.zero,
                constraints: const BoxConstraints(minWidth: 48, minHeight: 48),
              ),
            ),
          ],
        ),
      ),
    );
    if (onContextMenu == null || !isDesktopPlatform || context.isMornye) {
      return row;
    }
    return DesktopContextMenuRegion(
      onContextMenu: (position) => onContextMenu(item, itemContext, position),
      child: row,
    );
  }
}
