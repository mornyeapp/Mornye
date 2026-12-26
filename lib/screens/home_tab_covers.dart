part of 'home_tab.dart';

/// Space from the pane's sides to a Material computer's Home. The start is
/// narrower, as the navigation panel keeps a margin of its own.
const _homeCoversStart = 12.0;
const _homeCoversEnd = 24.0;
const _homeCoversPadding = EdgeInsetsDirectional.only(
  start: _homeCoversStart,
  end: _homeCoversEnd,
);

/// Space over a computer's first section, between its sections, and from a
/// heading to its content.
const _homeCoversTop = 12.0;
const _homeCoversSectionGap = 28.0;
const _homeCoversHeadingGap = 10.0;

const _homeCoverGap = 16.0;
const _homeCoverRadius = 20.0;

/// The smallest cover of a full shelf, and the largest that a short shelf's
/// covers grow to before they turn into wide cards.
const _homeCoverMinSize = 155.0;
const _homeCoverMaxSize = 248.0;

/// How far a shelf's back and forward buttons reach past its covers.
const _homeCoverArrowReach = 12.0;

/// Songs a computer's Quick play reads: four boxes of four rows.
const _homeComputerQuickSongCount = 16;

/// The largest Library whose songs Recently added shows on its own, without
/// Quick play repeating them.
const _homeSmallLibrary = 8;

/// A row of a box and the box around it: the row's corners are its own,
/// the box's follow them at [_homeBoxPadding].
const _homeBoxRowRadius = 24.0;
const _homeBoxPadding = 8.0;
const _homeBoxGap = 12.0;

/// How many whole covers a shelf [width] wide shows, and their side.
@visibleForTesting
({int count, double size}) homeCoverFit(double width) {
  final count = math.max(
    1,
    ((width + _homeCoverGap) / (_homeCoverMinSize + _homeCoverGap)).floor(),
  );
  return (count: count, size: _homeCoverShare(width, count));
}

/// The width each of [count] items gets of a row [width] wide.
double _homeCoverShare(double width, int count) =>
    (width - _homeCoverGap * (count - 1)) / count;

/// The Quick play boxes for [songs] songs in [width]: at most four rows
/// each and every box full, in the split that shows the most songs.
@visibleForTesting
({int boxes, int rows}) homeQuickBoxes(double width, int songs) {
  const minWidth = 220.0;
  final wide = width >= 1400
      ? 4
      : width >= 1040
      ? 3
      : 2;
  final most = ((width + _homeBoxGap) / (minWidth + _homeBoxGap)).floor().clamp(
    1,
    wide,
  );
  var best = (boxes: 0, rows: 0);
  for (var boxes = most; boxes > 0; boxes--) {
    final rows = math.min(4, songs ~/ boxes);
    if (boxes * rows > best.boxes * best.rows) {
      best = (boxes: boxes, rows: rows);
    }
  }
  return best;
}

/// Whether Home shows the covers page, for providers, which read no theme.
bool _homeCoversIn(Ref ref) =>
    isDesktopPlatform &&
    ref.watch(themeProvider.select((s) => s.style)) == AppThemeStyle.material;

const MediaPlaybackUi _homeNotPlaying = (
  isCurrent: false,
  isPlaying: false,
  isLoading: false,
);

/// How the episode or book with this id plays now.
final _homeSpokenPlaybackProvider = Provider.autoDispose
    .family<MediaPlaybackUi, String>((ref, id) {
      final current = ref.watch(
        currentMediaItemProvider.select((state) {
          final item = state.value;
          return item != null &&
              !mediaKindOf(item).isSong &&
              (item.id == id || mediaCollectionOf(item) == id);
        }),
      );
      if (!current) return _homeNotPlaying;
      return (
        isCurrent: true,
        isPlaying: ref.watch(playbackPlayingProvider),
        isLoading: ref.watch(playbackLoadingProvider),
      );
    });

/// How the playlist with this id plays now.
final _homePlaylistPlaybackProvider = Provider.autoDispose
    .family<MediaPlaybackUi, String>((ref, id) {
      if (ref.watch(playingPlaylistProvider) != id) return _homeNotPlaying;
      return (
        isCurrent: true,
        isPlaying: ref.watch(playbackPlayingProvider),
        isLoading: ref.watch(playbackLoadingProvider),
      );
    });

int _homeCacheWidth(BuildContext context, double size) {
  final pixels = (size * MediaQuery.devicePixelRatioOf(context)).round();
  return ((pixels + 63) ~/ 64) * 64;
}

TextStyle? _homeNameStyle(
  BuildContext context, {
  double size = 14,
  double? line,
}) => Theme.of(context).textTheme.bodyMedium?.copyWith(
  color: Theme.of(context).colorScheme.onSurface,
  fontSize: size,
  height: (line ?? size + 6) / size,
  fontWeight: FontWeight.w600,
  letterSpacing: 0,
);

TextStyle? _homeNoteStyle(BuildContext context) =>
    Theme.of(context).textTheme.bodySmall?.copyWith(
      color: Theme.of(context).colorScheme.onSurfaceVariant,
      fontSize: 12.5,
      height: 17 / 12.5,
      letterSpacing: 0,
    );

double _homeTextWidth(BuildContext context, String text, TextStyle? style) {
  final painter = TextPainter(
    text: TextSpan(text: text, style: style),
    textDirection: Directionality.of(context),
    textScaler: MediaQuery.textScalerOf(context),
    maxLines: 1,
  )..layout();
  final width = painter.width;
  painter.dispose();
  return width;
}

/// A computer's page header with the greeting, and the Shortcuts as chips at
/// the end of its line. Both leave with the page.
class _HomeCoversHeader extends ConsumerWidget {
  const _HomeCoversHeader({required this.greeting});

  final String greeting;

  /// The content width from which the chips carry their names.
  static const _namedChipsMinWidth = 1040.0;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final tokens = context.tokens;
    final showsShortcuts =
        ref.watch(
          settingsProvider.select((s) => s.homeShows(HomeSection.shortcuts)),
        ) &&
        _HomeShortcuts.hasContent(ref, pins: false);
    final names = showsShortcuts
        ? const _HomeShortcuts().names(context, ref)
        : const <String>[];
    // As the header sets its title.
    final style = Theme.of(context).textTheme.titleLarge?.copyWith(
      fontSize: tokens.headerExpandedTitleSize,
      fontWeight: FontWeight.bold,
    );
    final namedWidth = names.fold(
      _homeTextWidth(context, greeting, style) +
          tokens.gapXl +
          tokens.gapSm * math.max(0, names.length - 1),
      (sum, name) => sum + _HomeHeaderChip.widthOf(context, name),
    );
    return SliverLayoutInfoBuilder<bool>(
      select: (constraints) {
        final width =
            constraints.crossAxisExtent - _homeCoversStart - _homeCoversEnd;
        return width >= _namedChipsMinWidth && namedWidth <= width;
      },
      builder: (context, named) => AppSliverHeader.tabRoot(
        alignToContent: true,
        // The header adds its own page margin.
        contentInset: _homeCoversStart - _homeCoversEnd,
        title: greeting,
        markTitle: context.l10n.homeTitle,
        headingEnd: names.isEmpty
            ? null
            : _HomeShortcuts(layout: _HomeShortcutsLayout.chips, named: named),
      ),
    );
  }
}

/// A shortcut beside the greeting: its glyph and name on a quiet stadium,
/// or a round glyph with a tooltip where the names do not fit. The [tonal]
/// one acts at once; the others open a page.
class _HomeHeaderChip extends StatelessWidget {
  const _HomeHeaderChip({
    super.key,
    required this.label,
    required this.icon,
    required this.onTap,
    this.onMenu,
    this.named = true,
    this.tonal = false,
  });

  final String label;
  final IconData icon;
  final VoidCallback onTap;
  final ValueChanged<Offset>? onMenu;
  final bool named;
  final bool tonal;

  static const iconSize = 40.0;
  static const _height = 36.0;
  static const _glyphSize = 19.0;
  static const _start = 11.0;
  static const _gap = 8.0;
  static const _end = 14.0;

  static TextStyle? _style(BuildContext context) =>
      Theme.of(context).textTheme.labelLarge?.copyWith(
        fontSize: 13,
        height: 18 / 13,
        fontWeight: FontWeight.w600,
        letterSpacing: 0,
      );

  /// A named chip's width, rounded up so its name is never cut.
  static double widthOf(BuildContext context, String label) =>
      (_start +
              _glyphSize +
              _gap +
              _homeTextWidth(context, label, _style(context)) +
              _end)
          .ceilToDouble();

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    final content = tonal
        ? colorScheme.onSecondaryContainer
        : colorScheme.onSurface;
    final chip = ExpressivePressable(
      color: tonal
          ? colorScheme.secondaryContainer
          : named
          ? colorScheme.surfaceContainerLow
          : Colors.transparent,
      shape: named ? const StadiumBorder() : const CircleBorder(),
      onTap: onTap,
      onLongPress: () {
        final origin = contextMenuOriginOf(context);
        if (origin != null) onMenu?.call(origin);
      },
      child: named
          ? ConstrainedBox(
              constraints: const BoxConstraints(minHeight: _height),
              child: Padding(
                padding: const EdgeInsetsDirectional.only(
                  start: _start,
                  end: _end,
                ),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Icon(
                      icon,
                      size: _glyphSize,
                      color: tonal ? content : colorScheme.primary,
                    ),
                    const SizedBox(width: _gap),
                    Text(
                      label,
                      maxLines: 1,
                      style: _style(context)?.copyWith(color: content),
                    ),
                  ],
                ),
              ),
            )
          : SizedBox.square(
              dimension: iconSize,
              child: Icon(
                icon,
                size: 22,
                color: tonal ? content : colorScheme.onSurfaceVariant,
              ),
            ),
    );
    return DesktopContextMenuRegion(
      onContextMenu: onMenu,
      child: Semantics(
        button: true,
        label: named ? null : label,
        child: named ? chip : Tooltip(message: label, child: chip),
      ),
    );
  }
}

/// A computer section's heading, with [onShowAll] as a text button at its
/// end where a page shows the section in full.
class _HomeCoversHeading extends StatelessWidget {
  const _HomeCoversHeading({
    required this.title,
    this.onShowAll,
    this.note,
    this.trailing,
  });

  final String title;
  final VoidCallback? onShowAll;

  /// A quiet word before the button.
  final Widget? trailing;

  /// The button's tooltip.
  final String? note;

  /// The button's padding past its label, which ends flush with the covers.
  static const _buttonEnd = 14.0;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;
    final onShowAll = this.onShowAll;
    Widget button(VoidCallback onTap) => Semantics(
      button: true,
      label: context.l10n.searchShowAllCategory(title),
      onTap: onTap,
      excludeSemantics: true,
      child: Material(
        type: MaterialType.transparency,
        child: InkWell(
          customBorder: const StadiumBorder(),
          mouseCursor: controlCursor(context),
          onTap: onTap,
          child: ConstrainedBox(
            constraints: const BoxConstraints(minHeight: 32),
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: _buttonEnd),
              child: Center(
                widthFactor: 1,
                heightFactor: 1,
                child: Text(
                  context.l10n.searchShowAll,
                  style: theme.textTheme.labelLarge?.copyWith(
                    color: colorScheme.primary,
                    fontSize: 13,
                    height: 18 / 13,
                    fontWeight: FontWeight.w600,
                    letterSpacing: 0,
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
    return Padding(
      padding: EdgeInsetsDirectional.only(
        start: _homeCoversStart,
        end: onShowAll == null ? _homeCoversEnd : _homeCoversEnd - _buttonEnd,
        bottom: _homeCoversHeadingGap,
      ),
      child: ConstrainedBox(
        constraints: const BoxConstraints(minHeight: 32),
        child: Row(
          children: [
            Expanded(
              child: Semantics(
                header: true,
                child: _HomeFoldHeading(
                  child: Align(
                    alignment: AlignmentDirectional.centerStart,
                    heightFactor: 1,
                    child: FoldTitle(
                      words: title,
                      child: Text(
                        title,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: _homeHeadingStyle(context),
                      ),
                    ),
                  ),
                ),
              ),
            ),
            if (trailing case final trailing?)
              Padding(
                padding: const EdgeInsetsDirectional.only(start: 16),
                child: trailing,
              ),
            if (onShowAll != null)
              note == null
                  ? button(onShowAll)
                  : Tooltip(message: note, child: button(onShowAll)),
          ],
        ),
      ),
    );
  }
}

/// One item of a computer's shelf, drawn as a cover or as a wide card.
@immutable
class _HomeCover {
  const _HomeCover({
    required this.id,
    required this.title,
    required this.subtitle,
    required this.label,
    required this.art,
    required this.onTap,
    this.onPlay,
    this.onMenu,
    this.playback,
    this.progress,
    this.round = false,
    this.corner,
    this.shownAs,
    this.onShown,
  });

  /// Its key, unique in the shelf.
  final String id;
  final String title;
  final String subtitle;

  /// What a screen reader says.
  final String label;

  /// The artwork filling a square this large.
  final Widget Function(BuildContext context, double size) art;
  final VoidCallback onTap;

  /// Starts it from the button on the cover; null shows no button.
  final VoidCallback? onPlay;

  /// Opens its menu at a global position, until the menu closes.
  final Future<void> Function(BuildContext context, Offset position)? onMenu;

  /// Whether the player is on it.
  final ProviderListenable<MediaPlaybackUi>? playback;

  /// How far it was heard, from 0 to 1.
  final double? progress;

  /// An artist's round picture.
  final bool round;

  /// Another button in Play's corner, told whether the pointer or the
  /// keyboard is on the item.
  final Widget Function(BuildContext context, bool lit)? corner;

  /// What [onShown] reports, once for each value.
  final Object? shownAs;
  final VoidCallback? onShown;
}

/// A computer section of covers under its heading.
class _HomeCoverSection extends StatelessWidget {
  const _HomeCoverSection({
    required this.title,
    required this.covers,
    this.onShowAll,
    this.note,
    this.trailing,
    this.onLead,
  });

  final String title;
  final List<_HomeCover> covers;
  final VoidCallback? onShowAll;
  final String? note;
  final Widget? trailing;

  /// Told which cover leads the row as it scrolls.
  final ValueChanged<int>? onLead;

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      _HomeCoversHeading(
        title: title,
        onShowAll: onShowAll,
        note: note,
        trailing: trailing,
      ),
      _HomeCoverRow(covers: covers, onLead: onLead),
    ],
  );
}

/// The height of a cover's name and note under it, with the gap above.
double _homeCaptionHeight(BuildContext context) {
  final scaler = MediaQuery.textScalerOf(context);
  return (coverCaptionGap(context) +
          scaler.scale(14) * 20 / 14 +
          scaler.scale(12.5) * 17 / 12.5)
      .ceilToDouble();
}

/// Covers over the pane's whole width: a shelf that pages by whole covers,
/// or, with too few to fill it, covers grown to fit or equal wide cards.
class _HomeCoverRow extends StatelessWidget {
  const _HomeCoverRow({required this.covers, this.onLead});

  final List<_HomeCover> covers;
  final ValueChanged<int>? onLead;

  static Widget _oneTabStop(Widget child) => ListTabStop(
    itemOf: (control) => control,
    entry: () => null,
    child: child,
  );

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsetsDirectional.only(
      start: _homeCoversStart - _homeCoverArrowReach,
      end: _homeCoversEnd - _homeCoverArrowReach,
    ),
    child: LayoutBuilder(
      builder: (context, constraints) {
        final width = constraints.maxWidth - 2 * _homeCoverArrowReach;
        final fit = homeCoverFit(width);
        final count = covers.length;
        const reach = EdgeInsets.symmetric(horizontal: _homeCoverArrowReach);
        if (count < fit.count) {
          final share = _homeCoverShare(width, count);
          final size = share > _homeCoverMaxSize ? null : share;
          return Padding(
            padding: reach,
            child: _oneTabStop(
              Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                spacing: _homeCoverGap,
                children: [
                  for (final (index, cover) in covers.indexed)
                    Expanded(
                      key: ValueKey(cover.id),
                      child: CoverKickPlace(
                        index: index,
                        child: _HomeCoverItem(cover: cover, size: size),
                      ),
                    ),
                ],
              ),
            ),
          );
        }
        return SizedBox(
          height: fit.size + _homeCaptionHeight(context),
          child: DesktopScrollArrows(
            edge: 0,
            centerAt: fit.size / 2,
            pageOf: (viewport) {
              final (:count, :size) = homeCoverFit(viewport);
              return count * (size + _homeCoverGap);
            },
            builder: (context, controller) => Padding(
              padding: reach,
              child: _oneTabStop(
                _HomeLeadListener(
                  extent: fit.size + _homeCoverGap,
                  onLead: onLead,
                  child: ClipRect(
                    clipper: const SidesClipper(),
                    child: ListView.builder(
                      controller: controller,
                      clipBehavior: Clip.none,
                      scrollDirection: Axis.horizontal,
                      physics: const _WholeCoverPhysics(),
                      itemCount: count,
                      itemExtentBuilder: (index, _) => index >= count
                          ? null
                          : fit.size + (index < count - 1 ? _homeCoverGap : 0),
                      itemBuilder: (context, index) => Align(
                        key: ValueKey(covers[index].id),
                        alignment: AlignmentDirectional.topStart,
                        child: SizedBox(
                          width: fit.size,
                          child: CoverKickPlace(
                            index: index,
                            child: _HomeCoverItem(
                              cover: covers[index],
                              size: fit.size,
                            ),
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ),
        );
      },
    ),
  );
}

/// Rests a shelf on whole covers. It reads their size from the viewport, as
/// a scroll position keeps the physics it started with.
class _WholeCoverPhysics extends ScrollPhysics {
  const _WholeCoverPhysics({super.parent});

  static double _step(ScrollMetrics position) =>
      homeCoverFit(position.viewportDimension).size + _homeCoverGap;

  @override
  _WholeCoverPhysics applyTo(ScrollPhysics? ancestor) =>
      _WholeCoverPhysics(parent: buildParent(ancestor));

  @override
  double adjustPositionForNewDimensions({
    required ScrollMetrics oldPosition,
    required ScrollMetrics newPosition,
    required bool isScrolling,
    required double velocity,
  }) {
    if (oldPosition.viewportDimension == newPosition.viewportDimension) {
      return super.adjustPositionForNewDimensions(
        oldPosition: oldPosition,
        newPosition: newPosition,
        isScrolling: isScrolling,
        velocity: velocity,
      );
    }
    // The first cover stays first while the window is resized.
    final first = (oldPosition.pixels / _step(oldPosition)).round();
    return (first * _step(newPosition)).clamp(
      newPosition.minScrollExtent,
      newPosition.maxScrollExtent,
    );
  }

  @override
  Simulation? createBallisticSimulation(
    ScrollMetrics position,
    double velocity,
  ) {
    if (position.outOfRange) {
      return super.createBallisticSimulation(position, velocity);
    }
    final step = _step(position);
    final target = (((position.pixels + velocity * 0.18) / step).round() * step)
        .clamp(position.minScrollExtent, position.maxScrollExtent);
    final tolerance = toleranceFor(position);
    if ((target - position.pixels).abs() < tolerance.distance) return null;
    return ScrollSpringSimulation(
      spring,
      position.pixels,
      target,
      velocity,
      tolerance: tolerance,
    );
  }
}

/// A [_HomeCover] with its [size] given as a cover over its name, or else
/// as a wide card. The pointer or the keyboard on it brings up Play.
class _HomeCoverItem extends ConsumerStatefulWidget {
  const _HomeCoverItem({required this.cover, required this.size});

  final _HomeCover cover;
  final double? size;

  @override
  ConsumerState<_HomeCoverItem> createState() => _HomeCoverItemState();
}

class _HomeCoverItemState extends ConsumerState<_HomeCoverItem> {
  static const _cardCoverSize = 96.0;
  static const _buttonInset = 6.0;
  static const _buttonSize = 44.0;
  static const _cardButtonSize = 40.0;

  bool _hovered = false;
  bool _focused = false;
  bool _menuOpen = false;

  @override
  void initState() {
    super.initState();
    widget.cover.onShown?.call();
  }

  @override
  void didUpdateWidget(_HomeCoverItem oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.cover.shownAs != widget.cover.shownAs) {
      widget.cover.onShown?.call();
    }
  }

  Future<void> _openMenu(Offset position) async {
    setState(() => _menuOpen = true);
    await widget.cover.onMenu?.call(context, position);
    if (mounted) setState(() => _menuOpen = false);
  }

  void _openMenuHere() {
    final origin = contextMenuOriginOf(context);
    if (origin != null) _openMenu(origin);
  }

  void _play(MediaPlaybackUi playback) {
    if (playback.isCurrent) {
      ref
          .read(musicPlayerControllerProvider)
          .togglePlayPause(playback.isPlaying);
    } else {
      widget.cover.onPlay?.call();
    }
  }

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final cover = widget.cover;
    final playback = switch (cover.playback) {
      null => _homeNotPlaying,
      final provider => ref.watch(provider),
    };
    final lit = _hovered || _focused || _menuOpen;
    final card = widget.size == null;
    final radius = card ? context.tokens.radiusSheet : _homeCoverRadius;
    final hasMenu = cover.onMenu != null;
    return DesktopContextMenuRegion(
      onContextMenu: hasMenu ? _openMenu : null,
      child: MornyeZoomSource(
        radius: radius,
        child: MouseRegion(
          onEnter: (_) => setState(() => _hovered = true),
          onExit: (_) => setState(() => _hovered = false),
          child: Semantics(
            button: true,
            label: cover.label,
            selected: playback.isCurrent ? true : null,
            focusable: true,
            focused: _focused,
            onTap: cover.onTap,
            onLongPress: hasMenu ? _openMenuHere : null,
            customSemanticsActions: {
              if (cover.onPlay != null)
                CustomSemanticsAction(
                  label: playback.isPlaying
                      ? l10n.actionPause
                      : l10n.tooltipPlay,
                ): () =>
                    _play(playback),
            },
            excludeSemantics: true,
            child: ExpressivePressable.builder(
              builder: (context, onPress) => InkWell(
                onTap: cover.onTap,
                onLongPress: hasMenu ? _openMenuHere : null,
                onFocusChange: (focused) => setState(() => _focused = focused),
                onHighlightChanged: onPress,
                mouseCursor: controlCursor(context),
                borderRadius: BorderRadius.circular(radius),
                // The cover or the card answers the pointer itself.
                hoverColor: Colors.transparent,
                focusColor: Colors.transparent,
                highlightColor: Colors.transparent,
                splashFactory: NoSplash.splashFactory,
                child: card
                    ? _card(context, playback, lit)
                    : _tile(context, widget.size!, playback, lit),
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _tile(
    BuildContext context,
    double size,
    MediaPlaybackUi playback,
    bool lit,
  ) => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      _artwork(context, size, playback, lit),
      SizedBox(height: coverCaptionGap(context)),
      for (final line in _caption(context, playback))
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 2),
          child: line,
        ),
    ],
  );

  Widget _card(BuildContext context, MediaPlaybackUi playback, bool lit) {
    final progress = widget.cover.progress;
    return _HomeCardSurface(
      lit: lit,
      cover: _artwork(context, _cardCoverSize, playback, lit),
      children: [
        ..._caption(context, playback, size: 16),
        if (progress != null) ...[
          SizedBox(height: context.tokens.gapSm),
          AppProgressIndicator.linear(
            value: progress,
            minHeight: 4,
            borderRadius: BorderRadius.circular(2),
            wavy: false,
          ),
        ],
      ],
    );
  }

  List<Widget> _caption(
    BuildContext context,
    MediaPlaybackUi playback, {
    double size = 14,
  }) => [
    Text(
      widget.cover.title,
      maxLines: 1,
      overflow: TextOverflow.ellipsis,
      style: _homeNameStyle(context, size: size)?.copyWith(
        color: playback.isCurrent
            ? Theme.of(context).colorScheme.primary
            : null,
      ),
    ),
    Text(
      widget.cover.subtitle,
      maxLines: 1,
      overflow: TextOverflow.ellipsis,
      style: _homeNoteStyle(context),
    ),
  ];

  Widget _artwork(
    BuildContext context,
    double size,
    MediaPlaybackUi playback,
    bool lit,
  ) {
    final cover = widget.cover;
    final card = widget.size == null;
    final button = card ? _cardButtonSize : _buttonSize;
    final shown = lit || playback.isCurrent;
    final progress = card ? null : cover.progress;
    final motion = AppMotion.effectsFast(
      context,
      const AppMotionSpec(Duration(milliseconds: 150), Curves.linear),
    );
    return SizedBox.square(
      dimension: size,
      child: Stack(
        fit: StackFit.expand,
        children: [
          KickedCover(
            child: ClipRRect(
              borderRadius: BorderRadius.circular(
                cover.round ? size / 2 : _homeCoverRadius,
              ),
              child: Stack(
                fit: StackFit.expand,
                children: [
                  cover.art(context, size),
                  AnimatedOpacity(
                    opacity: lit ? 1 : 0,
                    duration: motion.duration,
                    curve: motion.curve,
                    child: ColoredBox(
                      color: Colors.black.withValues(alpha: 0.18),
                    ),
                  ),
                ],
              ),
            ),
          ),
          if (progress != null)
            // Short of the button while it shows.
            AnimatedPositionedDirectional(
              duration: motion.duration,
              curve: motion.curve,
              start: 10,
              end: shown && cover.onPlay != null
                  ? _buttonInset + _buttonSize + 8
                  : 10,
              bottom: 10,
              child: AppProgressIndicator.linear(
                value: progress,
                minHeight: 4,
                borderRadius: BorderRadius.circular(2),
                wavy: false,
              ),
            ),
          if (cover.onPlay != null)
            PositionedDirectional(
              end: _buttonInset,
              bottom: _buttonInset,
              child: _HomeReveal(
                shown: shown,
                child: _HomePlayButton(
                  size: button,
                  playback: playback,
                  onPressed: () => _play(playback),
                ),
              ),
            ),
          if (cover.corner case final corner?)
            PositionedDirectional(
              end: _buttonInset,
              bottom: _buttonInset,
              child: corner(context, lit),
            ),
        ],
      ),
    );
  }
}

/// A wide card: a [cover] 8 from its edges and what [children] say beside
/// it.
class _HomeCardSurface extends StatelessWidget {
  const _HomeCardSurface({
    required this.lit,
    required this.cover,
    required this.children,
  });

  /// Whether the pointer or the keyboard is on it.
  final bool lit;
  final Widget cover;
  final List<Widget> children;

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    final motion = AppMotion.effectsFast(
      context,
      const AppMotionSpec(Duration(milliseconds: 150), Curves.linear),
    );
    return AnimatedContainer(
      duration: motion.duration,
      curve: motion.curve,
      padding: const EdgeInsets.all(8),
      decoration: BoxDecoration(
        color: lit
            ? Color.alphaBlend(
                colorScheme.onSurface.withValues(alpha: 0.08),
                colorScheme.surfaceContainerLow,
              )
            : colorScheme.surfaceContainerLow,
        borderRadius: BorderRadius.circular(context.tokens.radiusSheet),
      ),
      child: Row(
        children: [
          cover,
          const SizedBox(width: 16),
          Expanded(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: children,
            ),
          ),
          const SizedBox(width: 12),
        ],
      ),
    );
  }
}

/// Fades [child] in while it rises a little, and back out. It is built once
/// it first shows.
class _HomeReveal extends StatefulWidget {
  const _HomeReveal({required this.shown, required this.child});

  final bool shown;
  final Widget child;

  @override
  State<_HomeReveal> createState() => _HomeRevealState();
}

class _HomeRevealState extends State<_HomeReveal> {
  static const _rise = 6.0;
  late bool _built = widget.shown;

  @override
  void didUpdateWidget(_HomeReveal oldWidget) {
    super.didUpdateWidget(oldWidget);
    _built |= widget.shown;
  }

  @override
  Widget build(BuildContext context) {
    if (!_built) return const SizedBox.shrink();
    final motion = AppMotion.effectsFast(
      context,
      const AppMotionSpec(Duration(milliseconds: 150), Curves.linear),
    );
    return IgnorePointer(
      ignoring: !widget.shown,
      child: TweenAnimationBuilder<double>(
        tween: Tween(begin: 0, end: widget.shown ? 1 : 0),
        duration: motion.duration,
        curve: motion.curve,
        builder: (context, shown, child) => Opacity(
          opacity: shown.clamp(0, 1),
          child: Transform.translate(
            offset: Offset(0, _rise * (1 - shown)),
            child: child,
          ),
        ),
        child: widget.child,
      ),
    );
  }
}

/// Play over a cover, or Pause while it plays. The item around it is the
/// one keyboard stop.
class _HomePlayButton extends StatelessWidget {
  const _HomePlayButton({
    required this.size,
    required this.playback,
    required this.onPressed,
  });

  final double size;
  final MediaPlaybackUi playback;
  final VoidCallback? onPressed;

  /// Parallel to a cover's corner, 6 inside it.
  static const _radius = 14.0;

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    final playing = playback.isPlaying;
    return Tooltip(
      message: playing ? context.l10n.actionPause : context.l10n.tooltipPlay,
      child: ExpressivePressable.builder(
        builder: (context, onPress) => Material(
          color: colorScheme.primary,
          borderRadius: BorderRadius.circular(_radius),
          clipBehavior: Clip.antiAlias,
          child: InkWell(
            canRequestFocus: false,
            mouseCursor: controlCursor(context),
            onTap: onPressed,
            onHighlightChanged: onPress,
            child: SizedBox.square(
              dimension: size,
              child: Center(
                child: playback.isLoading
                    ? AppLoadingIndicator(
                        size: 20,
                        color: colorScheme.onPrimary,
                      )
                    : GlyphSwap(
                        value: playing,
                        child: Icon(
                          playing
                              ? Icons.pause_rounded
                              : Icons.play_arrow_rounded,
                          size: 26,
                          color: colorScheme.onPrimary,
                        ),
                      ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// A recommended song's preview in Play's corner: with the pointer or
/// the keyboard on the song, and while it previews.
class _HomePreviewCorner extends ConsumerWidget {
  const _HomePreviewCorner({
    required this.track,
    required this.lit,
    required this.onPreview,
  });

  final Track track;
  final bool lit;
  final VoidCallback onPreview;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final active = ref.watch(
      previewPlayerProvider.select((s) => s.isActiveUrl(track.previewUrl)),
    );
    return _HomeReveal(
      shown: lit || active,
      child: ExcludeFocus(
        child: PreviewButton(
          track: track,
          size: 28,
          dense: true,
          overArtwork: true,
          onPreview: onPreview,
        ),
      ),
    );
  }
}

/// A quiet panel of rows, on the navigation panel's surface.
class _HomeBox extends StatelessWidget {
  const _HomeBox({required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    return Material(
      color: colorScheme.surfaceContainer,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(
          _homeBoxRowRadius + _homeBoxPadding,
        ),
        side: BorderSide(color: colorScheme.onSurface.withValues(alpha: 0.06)),
      ),
      child: Padding(
        padding: const EdgeInsets.all(_homeBoxPadding),
        child: child,
      ),
    );
  }
}

/// The body of a row in a [_HomeBox]: 48 tall, its corners parallel to the
/// box's.
class _HomeBoxRow extends StatelessWidget {
  const _HomeBoxRow({
    required this.fill,
    required this.leading,
    required this.children,
    this.trailing,
  });

  final Color fill;

  /// 36 square.
  final Widget leading;
  final List<Widget> children;
  final Widget? trailing;

  static const leadingSize = 36.0;
  static const start = 6.0;

  @override
  Widget build(BuildContext context) {
    final motion = AppMotion.effectsFast(
      context,
      const AppMotionSpec(Duration(milliseconds: 150), Curves.linear),
    );
    return AnimatedContainer(
      duration: motion.duration,
      curve: motion.curve,
      constraints: const BoxConstraints(minHeight: 48),
      decoration: BoxDecoration(
        color: fill,
        borderRadius: BorderRadius.circular(_homeBoxRowRadius),
      ),
      child: Row(
        children: [
          const SizedBox(width: start),
          SizedBox.square(dimension: leadingSize, child: leading),
          const SizedBox(width: 12),
          Expanded(
            child: Padding(
              padding: const EdgeInsets.symmetric(vertical: 4),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: children,
              ),
            ),
          ),
          trailing ?? const SizedBox(width: 16),
        ],
      ),
    );
  }
}

/// The height each row of a box gives the song on air.
const _homeSongRowGives = 8.0;

/// Library songs one click from playing, in boxes of four rows that are
/// always full.
class _HomeQuickBoxes extends ConsumerWidget {
  const _HomeQuickBoxes();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final songs =
        ref.watch(homeQuickSongsProvider.select((s) => s.value)) ??
        const <UnifiedLibraryItem>[];
    final grid = Padding(
      key: const ValueKey('home-quick-play-grid'),
      padding: _homeCoversPadding,
      child: LayoutBuilder(
        builder: (context, constraints) {
          final (:boxes, :rows) = homeQuickBoxes(
            constraints.maxWidth,
            songs.length,
          );
          final shown = songs.take(boxes * rows).toList();
          final current = _homeCurrentSong(ref, shown);
          final rowHeight = math.max(
            48.0,
            MediaQuery.textScalerOf(context).scale(36) + 12,
          );
          return _HomeCoverRow._oneTabStop(
            Row(
              spacing: _homeBoxGap,
              children: [
                for (var box = 0; box < boxes; box++)
                  Expanded(
                    child: _HomeBox(
                      child: SharedRun(
                        axis: Axis.vertical,
                        height: rowHeight * rows,
                        grown: current >= 0 && current ~/ rows == box
                            ? current % rows
                            : null,
                        extra: (_) => _homeSongRowGives * (rows - 1),
                        children: [
                          for (
                            var index = box * rows;
                            index < (box + 1) * rows;
                            index++
                          )
                            _HomeSongRow(
                              key: ValueKey(
                                'home-quick-play-${shown[index].id}',
                              ),
                              index: index,
                              song: shown[index],
                              onPlay: () => _homePlayLibraryItems(
                                context,
                                ref,
                                shown,
                                index,
                              ),
                            ),
                        ],
                      ),
                    ),
                  ),
              ],
            ),
          );
        },
      ),
    );
    return PlayingInView(child: grid);
  }
}

/// A Quick play song: a click plays it, and More, a right click or the menu
/// key opens its menu. The song on air takes its cover's colours and shows
/// how far it is.
class _HomeSongRow extends ConsumerStatefulWidget {
  const _HomeSongRow({
    super.key,
    required this.index,
    required this.song,
    required this.onPlay,
  });

  final int index;
  final UnifiedLibraryItem song;
  final VoidCallback onPlay;

  @override
  ConsumerState<_HomeSongRow> createState() => _HomeSongRowState();
}

class _HomeSongRowState extends ConsumerState<_HomeSongRow> {
  static const _moreSize = 32.0;
  static const _playingCover = 50.0;

  bool _hovered = false;
  bool _focused = false;
  bool _menuOpen = false;

  Future<void> _openMenu(Offset position) async {
    setState(() => _menuOpen = true);
    await showLibrarySongMenu(
      context,
      ref,
      widget.song,
      position,
      onPlay: widget.onPlay,
    );
    if (mounted) setState(() => _menuOpen = false);
  }

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final song = widget.song;
    final playback = ref.watch(
      mediaItemPlaybackUiProvider((id: song.id, path: song.filePath)),
    );
    final current = playback.isCurrent;
    final lit = _hovered || _focused || _menuOpen;
    final cover = KickedCover(
      index: widget.index,
      turn: 0.5,
      child: _homeLibraryCover(
        song,
        Theme.of(context).colorScheme,
        _playingCover,
        _homeCacheWidth(context, _playingCover),
      ),
    );
    final row = DesktopContextMenuRegion(
      onContextMenu: _openMenu,
      child: MouseRegion(
        onEnter: (_) => setState(() => _hovered = true),
        onExit: (_) => setState(() => _hovered = false),
        child: Semantics(
          button: true,
          selected: current ? true : null,
          label: l10n.a11yOpenTrackByArtist(song.trackName, song.artistName),
          focusable: true,
          focused: _focused,
          onTap: widget.onPlay,
          excludeSemantics: true,
          child: PlayingTile(
            current: current,
            cover: _homeCoverSource(song),
            builder: (context, on) =>
                _tile(context, on.clamp(0.0, 1.0), playback, lit, cover),
          ),
        ),
      ),
    );
    return SongDragSource(drag: SongDrag.single(song), child: row);
  }

  Widget _tile(
    BuildContext context,
    double on,
    MediaPlaybackUi playback,
    bool lit,
    Widget cover,
  ) {
    final scheme = Theme.of(context).colorScheme;
    final song = widget.song;
    final content = Color.lerp(
      scheme.onSurface,
      scheme.onPrimaryContainer,
      on,
    )!;
    final note = _homeNoteStyle(context);
    final quiet = note?.copyWith(color: Color.lerp(note.color, content, on));
    final fade = AppMotion.effectsFast(
      context,
      const AppMotionSpec(Duration.zero, Curves.linear),
    );
    return InkWell(
      onTap: widget.onPlay,
      onLongPress: () {
        final origin = contextMenuOriginOf(this.context);
        if (origin != null) _openMenu(origin);
      },
      onFocusChange: (focused) => setState(() => _focused = focused),
      mouseCursor: controlCursor(context),
      borderRadius: BorderRadius.circular(_homeBoxRowRadius),
      hoverColor: Colors.transparent,
      focusColor: Colors.transparent,
      splashFactory: NoSplash.splashFactory,
      highlightColor: content.withValues(alpha: 0.04),
      child: DecoratedBox(
        decoration: BoxDecoration(
          color: scheme.primaryContainer.withValues(alpha: on),
          borderRadius: BorderRadius.circular(_homeBoxRowRadius),
        ),
        child: AnimatedContainer(
          duration: fade.duration,
          curve: fade.curve,
          decoration: BoxDecoration(
            color: content.withValues(alpha: lit ? 0.08 : 0),
            borderRadius: BorderRadius.circular(_homeBoxRowRadius),
          ),
          child: Row(
            children: [
              SizedBox(width: _HomeBoxRow.start + 2 * on),
              SizedBox.square(
                dimension: ui.lerpDouble(
                  _HomeBoxRow.leadingSize,
                  _playingCover,
                  on,
                ),
                child: _cover(context, on, playback, lit, cover),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  mainAxisAlignment: MainAxisAlignment.center,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                song.trackName,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: _homeNameStyle(
                                  context,
                                  line: 19,
                                )?.copyWith(color: content),
                              ),
                              Text(
                                song.artistName,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: quiet,
                              ),
                            ],
                          ),
                        ),
                        _trailing(context, content, quiet, on > 0.5, lit),
                      ],
                    ),
                    if (on > 0)
                      ClipRect(
                        child: Align(
                          heightFactor: on,
                          child: Opacity(
                            opacity: on,
                            child: Padding(
                              padding: const EdgeInsetsDirectional.only(
                                end: 16,
                              ),
                              child: ProgressWave(
                                duration: _homeSongLength(song),
                                playing: playback.isPlaying,
                                color: scheme.onPrimaryContainer,
                                stroke: 3.5,
                              ),
                            ),
                          ),
                        ),
                      ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  /// The song's cover, with Play over it while lit. Only the cover pauses:
  /// the row plays from the song.
  Widget _cover(
    BuildContext context,
    double on,
    MediaPlaybackUi playback,
    bool lit,
    Widget cover,
  ) {
    const size = _HomeBoxRow.leadingSize;
    final motion = AppMotion.spatialFast(
      context,
      const AppMotionSpec(Duration.zero, Curves.linear),
    );
    final face = TweenAnimationBuilder<double>(
      tween: Tween(end: lit ? size / 2 : size / 3),
      duration: motion.duration,
      curve: motion.curve,
      child: cover,
      builder: (context, corner, cover) => PlayingTileCover(
        on: on,
        playing: playback.isPlaying,
        loading: playback.isLoading,
        side: _playingCover,
        corner: corner.clamp(0, size / 2),
        lit: lit,
        child: cover!,
      ),
    );
    if (!playback.isCurrent) return face;
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: () => ref
          .read(musicPlayerControllerProvider)
          .togglePlayPause(playback.isPlaying),
      child: face,
    );
  }

  /// The song's length, or where it is while on air, giving its place to
  /// More while the row is lit.
  Widget _trailing(
    BuildContext context,
    Color content,
    TextStyle? note,
    bool onAir,
    bool lit,
  ) => Stack(
    alignment: AlignmentDirectional.centerEnd,
    children: [
      const SizedBox(width: _moreSize + _HomeBoxRow.start),
      Padding(
        padding: const EdgeInsetsDirectional.only(start: 8, end: 16),
        child: Opacity(
          opacity: lit ? 0 : 1,
          child: onAir
              ? PlayingClock(style: note)
              : Text(
                  switch (_homeSongLength(widget.song).inSeconds) {
                    0 => '',
                    final seconds => formatClock(seconds),
                  },
                  style: note?.copyWith(
                    fontFeatures: const [FontFeature.tabularFigures()],
                  ),
                ),
        ),
      ),
      if (lit)
        Padding(
          padding: const EdgeInsetsDirectional.only(end: _HomeBoxRow.start),
          child: Builder(
            builder: (button) => Tooltip(
              message: MaterialLocalizations.of(context).moreButtonTooltip,
              child: InkWell(
                canRequestFocus: false,
                customBorder: const CircleBorder(),
                mouseCursor: controlCursor(context),
                hoverColor: content.withValues(alpha: 0.12),
                onTap: () =>
                    _openMenu(contextMenuPositionBelow(button) ?? Offset.zero),
                child: SizedBox.square(
                  dimension: _moreSize,
                  child: Icon(Icons.more_horiz, size: 20, color: content),
                ),
              ),
            ),
          ),
        ),
    ],
  );
}

/// Rows of glyphs in one box, for what Home says in words: downloads, the
/// Link device and loose ends. They sit side by side where they fit evenly.
class _HomeNoteRows extends StatelessWidget {
  const _HomeNoteRows({required this.rows});

  final List<Widget> rows;

  static const _minWidth = 260.0;

  @override
  Widget build(BuildContext context) => Padding(
    padding: _homeCoversPadding,
    child: LayoutBuilder(
      builder: (context, constraints) {
        final width = constraints.maxWidth - 2 * _homeBoxPadding;
        var columns = rows.length;
        while (columns > 1 &&
            (rows.length % columns != 0 || width / columns < _minWidth)) {
          columns--;
        }
        return _HomeCoverRow._oneTabStop(
          _HomeBox(
            child: Column(
              children: [
                for (var row = 0; row < rows.length; row += columns)
                  Row(
                    children: [
                      for (var column = 0; column < columns; column++)
                        Expanded(child: rows[row + column]),
                    ],
                  ),
              ],
            ),
          ),
        );
      },
    ),
  );
}

/// One row of [_HomeNoteRows].
class _HomeNoteRow extends StatefulWidget {
  const _HomeNoteRow({
    super.key,
    required this.icon,
    required this.title,
    required this.onTap,
    this.subtitle,
    this.progress,
    this.trailing,
  });

  final IconData icon;
  final String title;
  final String? subtitle;

  /// A download's progress, from 0 to 1.
  final double? progress;

  /// A button at the row's end, its own keyboard stop.
  final Widget? trailing;
  final VoidCallback onTap;

  @override
  State<_HomeNoteRow> createState() => _HomeNoteRowState();
}

class _HomeNoteRowState extends State<_HomeNoteRow> {
  bool _hovered = false;
  bool _focused = false;

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    final progress = widget.progress;
    final trailing = widget.trailing;
    return Semantics(
      button: true,
      child: InkWell(
        onTap: widget.onTap,
        onHover: (hovered) => setState(() => _hovered = hovered),
        onFocusChange: (focused) => setState(() => _focused = focused),
        mouseCursor: controlCursor(context),
        borderRadius: BorderRadius.circular(_homeBoxRowRadius),
        hoverColor: Colors.transparent,
        focusColor: Colors.transparent,
        splashFactory: NoSplash.splashFactory,
        highlightColor: colorScheme.onSurface.withValues(alpha: 0.04),
        child: _HomeBoxRow(
          fill: colorScheme.onSurface.withValues(
            alpha: _hovered || _focused ? 0.08 : 0,
          ),
          leading: Icon(widget.icon, size: 24, color: colorScheme.primary),
          trailing: trailing == null
              ? null
              : Padding(
                  padding: const EdgeInsetsDirectional.only(start: 8, end: 4),
                  child: trailing,
                ),
          children: [
            Text(
              widget.title,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: _homeNameStyle(context, line: 19),
            ),
            if (widget.subtitle case final subtitle?)
              Text(
                subtitle,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: _homeNoteStyle(context),
              ),
            if (progress != null) ...[
              const SizedBox(height: 4),
              AppProgressIndicator.linear(
                wavy: false,
                value: progress,
                minHeight: 4,
                borderRadius: BorderRadius.circular(2),
                semanticsLabel: widget.title,
              ),
            ],
          ],
        ),
      ),
    );
  }
}

/// Holds a section's place while its first read runs, in the sizes its
/// content takes: a shelf, or with [boxes] a Quick play.
class _HomeCoversSkeleton extends StatelessWidget {
  const _HomeCoversSkeleton({
    required this.title,
    this.count = 0,
    this.boxes = false,
  });

  final String title;

  /// How many covers or songs are expected; 0 for a full section.
  final int count;
  final bool boxes;

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _HomeCoversHeading(title: title),
        Padding(
          padding: _homeCoversPadding,
          child: ExcludeSemantics(
            child: LayoutBuilder(
              builder: (context, constraints) => boxes
                  ? _boxes(context, constraints.maxWidth)
                  : _covers(context, constraints.maxWidth),
            ),
          ),
        ),
      ],
    );
  }

  Widget _covers(BuildContext context, double width) {
    final fit = homeCoverFit(width);
    final shown = count > 0 ? math.min(count, fit.count) : fit.count;
    final size = _homeCoverShare(width, shown);
    // A short shelf grows its covers, then turns them into wide cards.
    if (size > _homeCoverMaxSize && shown < fit.count) {
      return ShimmerLoading(
        surface: Theme.of(context).colorScheme.surfaceContainerLow,
        child: Row(
          spacing: _homeCoverGap,
          children: [
            for (var index = 0; index < shown; index++)
              const Expanded(
                child: _HomeCardSurface(
                  lit: false,
                  cover: SkeletonBox(
                    width: _HomeCoverItemState._cardCoverSize,
                    height: _HomeCoverItemState._cardCoverSize,
                    borderRadius: _homeCoverRadius,
                  ),
                  children: [
                    SkeletonBox(width: 120, height: 14, borderRadius: 7),
                    SizedBox(height: 10),
                    SkeletonBox(width: 72, height: 10, borderRadius: 5),
                  ],
                ),
              ),
          ],
        ),
      );
    }
    return SizedBox(
      height: size + _homeCaptionHeight(context),
      child: ShimmerLoading(
        child: Row(
          spacing: _homeCoverGap,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            for (var index = 0; index < shown; index++)
              Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  SkeletonBox(
                    width: size,
                    height: size,
                    borderRadius: _homeCoverRadius,
                  ),
                  const SizedBox(height: 12),
                  SkeletonBox(width: size * 0.7, height: 12, borderRadius: 6),
                  const SizedBox(height: 8),
                  SkeletonBox(width: size * 0.45, height: 10, borderRadius: 5),
                ],
              ),
          ],
        ),
      ),
    );
  }

  Widget _boxes(BuildContext context, double width) {
    final (:boxes, :rows) = homeQuickBoxes(
      width,
      count > 0 ? count : _homeComputerQuickSongCount,
    );
    return Row(
      spacing: _homeBoxGap,
      children: [
        for (var box = 0; box < boxes; box++)
          Expanded(
            child: _HomeBox(
              child: ShimmerLoading(
                surface: Theme.of(context).colorScheme.surfaceContainer,
                child: Column(
                  children: [
                    for (var row = 0; row < rows; row++)
                      const _HomeBoxRow(
                        fill: Colors.transparent,
                        leading: SkeletonBox(
                          width: _HomeBoxRow.leadingSize,
                          height: _HomeBoxRow.leadingSize,
                          borderRadius: 12,
                        ),
                        children: [
                          SkeletonBox(width: 120, height: 12, borderRadius: 6),
                          SizedBox(height: 8),
                          SkeletonBox(width: 72, height: 10, borderRadius: 5),
                        ],
                      ),
                  ],
                ),
              ),
            ),
          ),
      ],
    );
  }
}

/// Loved's cover: its first song's own, or a heart while it has none.
class _HomeLovedArt extends ConsumerWidget {
  const _HomeLovedArt({required this.size});

  final double size;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final colorScheme = Theme.of(context).colorScheme;
    final first = ref.watch(
      libraryCollectionsProvider.select((s) => s.loved.firstOrNull?.track),
    );
    final cover = first == null
        ? null
        : ref
              .watch(
                localLibraryCoverProvider(LocalLibraryCoverRequest.of(first)),
              )
              .value;
    if (cover != null && cover.isNotEmpty) {
      return PlayerArtwork(
        artUri: cover,
        colorScheme: colorScheme,
        cacheWidth: _homeCacheWidth(context, size),
        iconSize: 32,
      );
    }
    return ColoredBox(
      color: colorScheme.secondaryContainer,
      child: Center(
        child: Icon(
          Icons.favorite,
          size: size * 0.3,
          color: colorScheme.onSecondaryContainer,
        ),
      ),
    );
  }
}

/// Runs [play] for the item at [tile], which may scroll away meanwhile, and
/// says so on the page when its file cannot be opened.
Future<void> _homePlay(BuildContext tile, Future<void> Function() play) async {
  final page = Scaffold.of(tile).context;
  try {
    await play();
  } catch (error) {
    if (page.mounted) showCannotOpenFileSnackBar(page, error);
  }
}

/// Plays the songs of a mix that are still there, as the mix's page does,
/// from its first one or [from].
Future<void> _homePlayMix(
  BuildContext tile,
  WidgetRef ref,
  LibraryMixView view, {
  bool shuffle = false,
  UnifiedLibraryItem? from,
}) => _homePlay(tile, () async {
  final page = Scaffold.of(tile).context;
  final controller = ref.read(musicPlayerControllerProvider);
  final present = await Future.wait([
    for (final item in view.items) fileExists(item.filePath),
  ]);
  final songs = <PlayableMedia>[];
  var first = 0;
  for (final (index, item) in view.items.indexed) {
    if (identical(item, from)) first = songs.length;
    if (!present[index]) continue;
    if (_homePlayableFromLibrary(item) case final song?) songs.add(song);
  }
  if (songs.isEmpty) {
    if (!page.mounted) return;
    showAppSnackBar(page, content: Text(page.l10n.collectionNothingPlayable));
    return;
  }
  if (!shuffle) {
    await controller.setShuffle(false);
    return controller.playMix(
      view.mix.kind,
      songs,
      initialIndex: math.min(first, songs.length - 1),
    );
  }
  await controller.playMix(
    view.mix.kind,
    songs,
    initialIndex: math.Random().nextInt(songs.length),
  );
  await controller.setShuffle(true);
});

/// Plays the Library album [key] of [source] from its first song.
Future<void> _homePlayAlbum(
  BuildContext tile,
  WidgetRef ref, {
  required String? source,
  required String key,
  required String name,
  required String artist,
}) => _homePlay(
  tile,
  () async => switch (source) {
    'mixed' => await playMixedAlbum(ref, key),
    'local' => await playLocalAlbum(ref, [
      for (final row
          in await LibraryDatabase.instance.getQueueLocalAlbumTracksByKey(key))
        LocalLibraryItem.fromJson(row),
    ]),
    _ => await playDownloadedAlbum(ref, albumName: name, artistName: artist),
  },
);

/// The song at [index] of [songs] as a cover. A click plays it with the
/// others after it.
_HomeCover _homeSongCover(
  BuildContext context,
  WidgetRef ref,
  List<UnifiedLibraryItem> songs,
  int index,
) {
  final song = songs[index];
  void play() => _homePlayLibraryItems(context, ref, songs, index);
  return _HomeCover(
    id: song.id,
    title: song.trackName,
    subtitle: song.artistName,
    label: context.l10n.a11yOpenTrackByArtist(song.trackName, song.artistName),
    art: (context, size) => _homeLibraryCover(
      song,
      Theme.of(context).colorScheme,
      size,
      _homeCacheWidth(context, size),
    ),
    onTap: play,
    onPlay: play,
    playback: mediaItemPlaybackUiProvider((id: song.id, path: song.filePath)),
    onMenu: (context, position) =>
        showLibrarySongMenu(context, ref, song, position, onPlay: play),
  );
}

_HomeCover _homeMixCover(
  BuildContext context,
  WidgetRef ref,
  LibraryMixView view,
) {
  final l10n = context.l10n;
  final title = libraryMixTitle(l10n, view.mix);
  final subtitle = libraryMixSubtitle(l10n, view.mix);
  void open() =>
      pushCardPage<void>(context, (_) => LibraryMixScreen(view: view));
  return _HomeCover(
    id: 'mix:${view.mix.kind.name}:${view.mix.key}',
    title: title,
    subtitle: subtitle,
    label: subtitle.isEmpty ? title : '$title, $subtitle',
    art: (context, size) => LibraryMixCover(items: view.items, size: size),
    onTap: open,
    onPlay: () => _homePlayMix(context, ref, view),
    onMenu: (tile, position) {
      final root = Navigator.of(context, rootNavigator: true).context;
      void enqueue({required bool playNext}) => enqueueLibraryItemsWithFeedback(
        root,
        ref.read(musicPlayerControllerProvider),
        view.items,
        playNext: playNext,
      );
      return showContextMenu(
        tile,
        position: position,
        title: title,
        subtitle: subtitle,
        subject: MenuSubject(
          title: title,
          subtitle: subtitle,
          note: l10n.tracksCount(view.items.length),
          arts: menuCoversOf(view.items),
          icon: Icons.auto_awesome,
        ),
        groups: [
          [
            ContextMenuAction(
              icon: Icons.play_arrow_rounded,
              label: l10n.tooltipPlay,
              kind: MenuKind.play,
              onSelected: () => _homePlayMix(context, ref, view),
            ),
            ContextMenuAction(
              icon: Icons.shuffle,
              label: l10n.actionShuffle,
              kind: MenuKind.shuffle,
              onSelected: () => _homePlayMix(context, ref, view, shuffle: true),
            ),
            ContextMenuAction(
              icon: Icons.playlist_play,
              label: l10n.trackPlayNext,
              kind: MenuKind.playNext,
              onSelected: () => enqueue(playNext: true),
            ),
            ContextMenuAction(
              icon: Icons.queue_music,
              label: l10n.trackAddToQueue,
              kind: MenuKind.addToQueue,
              onSelected: () => enqueue(playNext: false),
            ),
          ],
          [
            ContextMenuAction(
              icon: Icons.open_in_new,
              label: l10n.desktopMenuOpen,
              onSelected: open,
            ),
            ContextMenuAction(
              icon: Icons.playlist_add,
              label: l10n.homeMixSaveAsPlaylist,
              kind: MenuKind.asks,
              onSelected: () => showAddTracksToPlaylistSheet(root, ref, [
                for (final item in view.items) item.toTrack(),
              ], playlistNamePrefill: title),
            ),
          ],
        ],
      );
    },
  );
}

_HomeCover _homeLovedCover(BuildContext context, WidgetRef ref, int count) {
  final l10n = context.l10n;
  final title = l10n.collectionLoved;
  final subtitle = l10n.tracksCount(count);
  void open() => pushPage<void>(
    context,
    (_) => const LibraryTracksFolderScreen(mode: LibraryTracksFolderMode.loved),
  );
  void play({bool shuffle = false}) =>
      _homePlay(context, () => playSavedPlaylist(ref, null, shuffle: shuffle));
  return _HomeCover(
    id: 'loved',
    title: title,
    subtitle: subtitle,
    label: '$title, $subtitle',
    art: (context, size) => _HomeLovedArt(size: size),
    onTap: open,
    onPlay: play,
    onMenu: (tile, position) => showContextMenu(
      tile,
      position: position,
      title: title,
      subtitle: subtitle,
      subject: MenuSubject(
        title: title,
        subtitle: subtitle,
        icon: Icons.favorite,
      ),
      groups: [
        _homeListActions(l10n, play: play, open: open),
        [homePinMenuAction(context, ref, HomePin.loved)],
      ],
    ),
  );
}

/// Play, Shuffle and Open of a list of songs.
List<ContextMenuAction> _homeListActions(
  AppLocalizations l10n, {
  required void Function({bool shuffle}) play,
  required VoidCallback open,
  bool shuffles = true,
}) => [
  ContextMenuAction(
    icon: Icons.play_arrow_rounded,
    label: l10n.tooltipPlay,
    kind: MenuKind.play,
    onSelected: play,
  ),
  if (shuffles)
    ContextMenuAction(
      icon: Icons.shuffle,
      label: l10n.actionShuffle,
      kind: MenuKind.shuffle,
      onSelected: () => play(shuffle: true),
    ),
  ContextMenuAction(
    icon: Icons.open_in_new,
    label: l10n.desktopMenuOpen,
    onSelected: open,
  ),
];

_HomeCover _homeAlbumCover(
  BuildContext context,
  WidgetRef ref,
  LibraryBrowseEntry album,
) {
  void open() => _openHomeLibraryAlbum(context, album);
  void play({bool shuffle = false}) => _homePlayAlbum(
    context,
    ref,
    source: album.source,
    key: album.key,
    name: album.name,
    artist: album.artist,
  );
  return _HomeCover(
    id: 'album:${album.source}:${album.key}',
    title: album.name,
    subtitle: album.artist,
    label: context.l10n.a11yOpenAlbum(album.name),
    art: (context, size) => album.source == 'local'
        ? LocalLibraryArtworkBuilder(
            coverPath: album.cover,
            filePath: album.samplePath,
            builder: (context, cover) => PlayerArtwork(
              artUri: cover,
              colorScheme: Theme.of(context).colorScheme,
              cacheWidth: _homeCacheWidth(context, size),
              iconSize: 32,
            ),
          )
        : _DownloadedOrRemoteCover(
            downloadedFilePath: album.samplePath,
            imageUrl: album.cover,
            width: size,
            height: size,
            borderRadius: BorderRadius.zero,
            fallbackIcon: Icons.album_outlined,
            fallbackIconSize: 32,
            colorScheme: Theme.of(context).colorScheme,
          ),
    onTap: open,
    onPlay: play,
    onMenu: (tile, position) => showContextMenu(
      tile,
      position: position,
      title: album.name,
      subtitle: album.artist,
      groups: [
        _homeListActions(context.l10n, play: play, open: open, shuffles: false),
        [
          homePinMenuAction(
            context,
            ref,
            homePinOfBrowseEntry(album, HomePinKind.album),
          ),
        ],
      ],
    ),
  );
}

/// [pin] as a cover: its picture, name and kind. Albums, playlists and
/// Loved also play from it.
_HomeCover _homePinCover(BuildContext context, WidgetRef ref, HomePin pin) {
  final l10n = context.l10n;
  final shown = _homePinShown(context, ref, pin);
  final subtitle = _homePinSubtitle(l10n, shown);
  final plays = switch (pin.kind) {
    HomePinKind.album || HomePinKind.playlist || HomePinKind.loved => true,
    HomePinKind.artist || HomePinKind.genre || HomePinKind.folder => false,
  };
  void open() => _openHomePin(context, pin);
  void play({bool shuffle = false}) => pin.kind == HomePinKind.album
      ? _homePlayAlbum(
          context,
          ref,
          source: pin.source,
          key: pin.id,
          name: pin.title,
          artist: pin.subtitle,
        )
      : _homePlay(
          context,
          () => playSavedPlaylist(
            ref,
            pin.kind == HomePinKind.loved ? null : pin.id,
            shuffle: shuffle,
          ),
        );
  return _HomeCover(
    id: pin.key,
    title: shown.title,
    subtitle: subtitle,
    label: subtitle.isEmpty ? shown.title : '${shown.title}, $subtitle',
    round: pin.kind == HomePinKind.artist,
    art: (context, size) {
      final colorScheme = Theme.of(context).colorScheme;
      if (pin.kind == HomePinKind.loved) return _HomeLovedArt(size: size);
      return _homePinArtwork(
        context,
        shown,
        size,
        fallback: ColoredBox(
          color: colorScheme.surfaceContainerHighest,
          child: Center(
            child: Icon(
              _homePinIcon(pin.kind),
              size: size * 0.3,
              color: colorScheme.onSurfaceVariant,
            ),
          ),
        ),
      );
    },
    onTap: open,
    onPlay: plays ? play : null,
    playback: pin.kind == HomePinKind.playlist
        ? _homePlaylistPlaybackProvider(pin.id)
        : null,
    onMenu: (tile, position) => _showHomePinMenu(
      tile,
      ref,
      pin,
      position,
      more: plays
          ? _homeListActions(
              l10n,
              play: play,
              open: open,
              shuffles: pin.kind != HomePinKind.album,
            )
          : const [],
    ),
  );
}

_HomeCover _homeSpokenItemCover(
  BuildContext context,
  WidgetRef ref,
  _HomeSpokenItem item,
) {
  final episode = item.episode;
  final book = item.book?.book;
  final title = episode?.episode.title ?? book!.title;
  final timeLeft = _homeTimeLeft(context.l10n, item.remaining);
  final id = episode?.id ?? book!.id;
  void play() => episode != null
      ? playEpisode(ref, episode.episode, episode.show)
      : playBook(ref, book!);
  return _HomeCover(
    id: '${episode == null ? 'book' : 'episode'}:$id',
    title: title,
    subtitle: timeLeft,
    label: '$title, $timeLeft',
    progress: item.fraction,
    art: (context, size) => _HomeSpokenCover(
      art: episode != null
          ? episode.episode.imageUrl ?? episode.show.imageUrl
          : book!.coverPath,
      icon: radioTabPageIcon(
        episode != null ? RadioTabPage.podcasts : RadioTabPage.audiobooks,
        mornye: false,
      ),
      size: size,
    ),
    onTap: play,
    onPlay: play,
    playback: _homeSpokenPlaybackProvider(id),
    onMenu: (tile, position) => episode != null
        ? showPodcastEpisodeMenu(tile, ref, episode, position: position)
        : showAudiobookMenu(tile, ref, book!, position),
  );
}

_HomeCover _homeEpisodeCover(WidgetRef ref, PodcastEpisodeView view) {
  void play() => playEpisode(ref, view.episode, view.show);
  return _HomeCover(
    id: view.id,
    title: view.episode.title,
    subtitle: view.show.title,
    label: '${view.episode.title}, ${view.show.title}',
    art: (context, size) => _HomeSpokenCover(
      art: view.episode.imageUrl ?? view.show.imageUrl,
      icon: radioTabPageIcon(RadioTabPage.podcasts, mornye: false),
      size: size,
    ),
    onTap: play,
    onPlay: play,
    playback: _homeSpokenPlaybackProvider(view.id),
    onMenu: (tile, position) =>
        showPodcastEpisodeMenu(tile, ref, view, position: position),
  );
}

_HomeCover _homeStationCover(
  BuildContext context,
  WidgetRef ref,
  RadioStation station,
  List<RadioStation> stations,
) {
  final live = context.l10n.libraryLiveRadio;
  final about = station.country.isNotEmpty
      ? station.country
      : radioStationGenres(station).firstOrNull ?? '';
  void play() =>
      ref.read(radioProvider.notifier).play(station, among: stations);
  return _HomeCover(
    id: station.id,
    title: station.name,
    subtitle: about.isEmpty ? live : about,
    label: '${station.name}, $live',
    art: (context, size) => _HomeSpokenCover(
      art: station.artUrl,
      icon: radioTabPageIcon(RadioTabPage.stations, mornye: false),
      size: size,
    ),
    onTap: play,
    onPlay: play,
    playback: radioStationPlaybackProvider(station.id),
    onMenu: (tile, position) =>
        showRadioStationMenu(tile, ref, station, position: position),
  );
}

/// A recommended song: a click downloads it, and learning logs that it
/// showed at [rank] and what the listener did with it.
_HomeCover _homeRecommendationCover(
  BuildContext context,
  WidgetRef ref,
  Track track,
  int rank,
) {
  final outcomes = ref.read(musicPlayerRuntimeProvider).suggestionOutcomes;
  void acted(SuggestionAction action) => outcomes.recommendationActed(
    artist: track.artistName,
    title: track.name,
    action: action,
  );
  return _HomeCover(
    id: '$rank:${track.id}',
    title: track.name,
    subtitle: track.artistName,
    label: '${context.l10n.dialogDownload}: ${track.name}, ${track.artistName}',
    art: (context, size) => PlayerArtwork(
      artUri: track.coverUrl,
      colorScheme: Theme.of(context).colorScheme,
      cacheWidth: _homeCacheWidth(context, size),
      iconSize: 32,
    ),
    shownAs: (track, rank),
    onShown: () => outcomes.recommendationShown(
      artist: track.artistName,
      title: track.name,
      rank: rank,
    ),
    corner: (context, lit) => _HomePreviewCorner(
      track: track,
      lit: lit,
      onPreview: () => acted(SuggestionAction.previewed),
    ),
    onTap: () {
      acted(SuggestionAction.downloaded);
      downloadSingleTrack(context, ref, track);
    },
    onMenu: (tile, position) async =>
        TrackCollectionQuickActions.showTrackOptionsSheet(
          tile,
          ref,
          track,
          position: position,
          onAction: acted,
        ),
  );
}

_HomeCover _homeRepeatCover(
  BuildContext context,
  WidgetRef ref,
  List<HomeRepeatTrack> tracks,
  int index,
) {
  final (:track, :item) = tracks[index];
  void play() => _homePlayRepeatTracks(ref, tracks, index);
  return _HomeCover(
    id: track.key,
    title: track.title,
    subtitle: track.artist,
    label: context.l10n.a11yOpenTrackByArtist(track.title, track.artist),
    art: (context, size) {
      final colorScheme = Theme.of(context).colorScheme;
      final cacheWidth = _homeCacheWidth(context, size);
      return item != null
          ? _homeLibraryCover(item, colorScheme, size, cacheWidth)
          : PlayerArtwork(
              artUri: track.artwork,
              colorScheme: colorScheme,
              cacheWidth: cacheWidth,
              iconSize: 32,
            );
    },
    onTap: play,
    onPlay: play,
    playback: mediaItemPlaybackUiProvider((
      id: item?.id ?? track.key,
      path: item?.filePath ?? track.key,
    )),
    onMenu: item == null
        ? null
        : (context, position) =>
              showLibrarySongMenu(context, ref, item, position, onPlay: play),
  );
}

/// The newest songs. "Show all" opens the Library, whose size it names.
class _HomeRecentlyAddedCovers extends ConsumerWidget {
  const _HomeRecentlyAddedCovers();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final shelf = ref.watch(homeRecentlyAddedProvider.select((s) => s.value));
    if (shelf == null) return const SizedBox.shrink();
    final (:items, :trackCount) = shelf;
    return _HomeArrivals(
      builder: (context, day, onLead) => _HomeCoverSection(
        title: context.l10n.homeRecentlyAdded,
        onShowAll: () => ShellNavigationService.requestTab(ShellTab.library),
        note: context.l10n.tracksCount(trackCount),
        trailing: day,
        onLead: onLead,
        covers: [
          for (var index = 0; index < items.length; index++)
            _homeSongCover(context, ref, items, index),
        ],
      ),
    );
  }
}

/// The favorite artists' newest albums. They are online, so a cover only
/// opens its album.
class _HomeNewReleasesCovers extends ConsumerWidget {
  const _HomeNewReleasesCovers();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final releases =
        ref.watch(homeNewReleasesProvider.select((s) => s.value)) ??
        const <WeeklyRelease>[];
    return _HomeCoverSection(
      title: context.l10n.weeklyReleases,
      onShowAll: () => pushPage<void>(
        context,
        (_) => const WeeklyReleasesScreen(days: homeReleaseDays),
      ),
      covers: [
        for (final release in releases)
          _HomeCover(
            id: '${release.providerId}:${release.id}',
            title: release.name,
            subtitle: release.artist,
            label: context.l10n.a11yOpenAlbum(release.name),
            art: (context, size) => PlayerArtwork(
              artUri: release.coverUrl,
              colorScheme: Theme.of(context).colorScheme,
              cacheWidth: _homeCacheWidth(context, size),
              iconSize: 32,
            ),
            onTap: () => navigateToAlbum(
              context,
              albumName: release.name,
              albumId: release.id,
              artistName: release.artist,
              coverUrl: release.coverUrl,
              previewCacheWidth: _homeCacheWidth(context, _homeCoverMinSize),
              extensionId: release.providerId,
            ),
          ),
      ],
    );
  }
}

class _HomePinCovers extends ConsumerWidget {
  const _HomePinCovers();

  @override
  Widget build(BuildContext context, WidgetRef ref) => _HomeCoverSection(
    title: context.l10n.homePinned,
    covers: [
      for (final pin in ref.watch(homePinsProvider))
        _homePinCover(context, ref, pin),
    ],
  );
}
