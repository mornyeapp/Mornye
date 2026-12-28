import 'dart:math' as math;

import 'package:flutter/rendering.dart' show RenderAbstractViewport;
import 'package:material_ui/material_ui.dart';
import 'package:liquid_glass_widgets/liquid_glass_widgets.dart'
    show GlassBackdropGroup;
import 'package:mornye/l10n/l10n.dart';
import 'package:mornye/routes/card_entrance.dart';
import 'package:mornye/theme/app_motion.dart';
import 'package:mornye/theme/material_motion.dart';
import 'package:mornye/theme/mornye_icons.dart';
import 'package:mornye/theme/mornye_theme.dart';
import 'package:mornye/theme/player_artwork_theme.dart';
import 'package:mornye/utils/adaptive_layout.dart' show PageColumn;
import 'package:mornye/utils/desktop_platform.dart';
import 'package:mornye/utils/nav_bar_inset.dart';
import 'package:mornye/widgets/desktop/detail_header.dart';
import 'package:mornye/widgets/album_detail_header.dart';
import 'package:mornye/widgets/app_search_field.dart' show searchedListKeyboard;
import 'package:mornye/widgets/cached_cover_image.dart' show OpeningCovers;
import 'package:mornye/widgets/collection_hero/collection_link.dart';
import 'package:mornye/widgets/collection_hero/hero_scope.dart';
import 'package:mornye/widgets/expressive_pressable.dart' show PhonePressGive;
import 'package:mornye/widgets/mornye_selection_bar.dart';
import 'package:mornye/widgets/page_ground.dart';
import 'package:mornye/widgets/row_player.dart';
import 'package:mornye/widgets/selection_bottom_bar.dart';

typedef CollectionSelectionBarBuilder = Widget Function(double bottomPadding);

/// Keep the still cover across unrelated Material page rebuilds. A new child
/// tells SettledBlur to discard its blurred image. Mornye shows artwork
/// directly and motion banners stay outside the cached picture.
class CollectionBackdrop {
  Object? _source;
  late Widget _image;

  /// Include the artwork, decode size and placeholder inputs in [source].
  Widget resolve(
    BuildContext context,
    Object source,
    ValueGetter<Widget> build,
  ) {
    if (context.isMornye || _source != source) {
      _image = build();
      _source = source;
    }
    return _image;
  }
}

/// Build the visible rows and shelves straight away, even when their data
/// arrives during a push. Only the scroll cache and fresh suggestions wait.
class CollectionScrollView extends StatefulWidget {
  const CollectionScrollView({
    super.key,
    required this.controller,
    required this.slivers,
  });

  final ScrollController controller;
  final List<Widget> slivers;

  @override
  State<CollectionScrollView> createState() => _CollectionScrollViewState();
}

class _CollectionScrollViewState extends State<CollectionScrollView> {
  Animation<double>? _entrance;
  bool _entered = false;

  /// The scroll cache of a page that came in, until it has its usual size;
  /// null from then on, and where nothing moved.
  double? _cache;
  bool _growing = false;

  /// Less than a row, so no frame builds more than one of them.
  static const _cacheStep = 50.0;

  /// Gives the rows out of sight back a few at a time: the page's last parts
  /// still move as its entrance ends.
  void _growCache() {
    if (_growing) return;
    _growing = true;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _growing = false;
      if (!mounted) return;
      final next = (_cache ?? 0) + _cacheStep;
      setState(
        () => _cache = next < RenderAbstractViewport.defaultCacheExtent
            ? next
            : null,
      );
    });
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_entered) return;
    // A card already signals the end of its zoom. A regular slide needs
    // the actual route clock, even in the offstage Hero layout.
    final Object? route =
        isDesktopPlatform ||
            MaterialMotionScope.reduced(context) ||
            context.getInheritedWidgetOfExactType<CardEntrance>() != null
        ? null
        : ModalRoute.of(context);
    final animation = route is SteadyStartRoute<dynamic>
        ? route.entranceAnimation
        : null;
    if (animation == null || animation.isCompleted) {
      _entrance?.removeStatusListener(_onEntranceStatus);
      _entrance = null;
      _entered = true;
    } else if (!identical(_entrance, animation)) {
      _entrance?.removeStatusListener(_onEntranceStatus);
      _entrance = animation..addStatusListener(_onEntranceStatus);
    }
  }

  void _onEntranceStatus(AnimationStatus status) {
    if (status != AnimationStatus.completed) return;
    _entrance?.removeStatusListener(_onEntranceStatus);
    _entrance = null;
    setState(() => _entered = true);
  }

  @override
  void dispose() {
    _entrance?.removeStatusListener(_onEntranceStatus);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final card = context.dependOnInheritedWidgetOfExactType<CardEntrance>();
    final opening = card?.opening ?? !_entered;
    if (opening) {
      _cache = 0;
    } else if (_cache != null) {
      _growCache();
    }
    final cache = _cache;
    final view = CustomScrollView(
      controller: widget.controller,
      keyboardDismissBehavior: searchedListKeyboard,
      scrollCacheExtent: cache == null ? null : ScrollCacheExtent.pixels(cache),
      slivers: widget.slivers,
    );
    // Keep the same scroll view when the slide ends. The shelves use the
    // same signal as a zoom, so existing matches can still show mid-slide.
    if (card != null || isDesktopPlatform) return view;
    return CardEntrance(opening: opening, child: view);
  }
}

/// The heading of one section of a phone page, such as an artist's Albums or
/// Songs. With [onShowAll] a chevron follows it and opens the whole list.
class CollectionSectionTitle extends StatelessWidget {
  const CollectionSectionTitle(this.title, {super.key, this.onShowAll});

  final String title;
  final VoidCallback? onShowAll;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final showAll = onShowAll;
    final label = Text(
      title,
      style: theme.textTheme.titleLarge?.copyWith(
        color: theme.colorScheme.onSurface,
        fontWeight: FontWeight.bold,
      ),
    );
    // Both kinds are a 48 dp row, so a chevron coming later moves nothing.
    Widget row = SizedBox(
      height: math.max(48, MediaQuery.textScalerOf(context).scale(28)),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        spacing: 2,
        children: [
          Flexible(child: label),
          if (showAll != null)
            Icon(
              context.adaptiveIcon(Icons.chevron_right_rounded),
              size: 24,
              color: theme.colorScheme.onSurfaceVariant,
            ),
        ],
      ),
    );
    row = showAll == null
        ? Semantics(header: true, child: row)
        : Semantics(
            button: true,
            label: context.l10n.searchShowAllCategory(title),
            onTap: showAll,
            excludeSemantics: true,
            child: PhonePressGive(
              child: GestureDetector(
                behavior: HitTestBehavior.opaque,
                onTap: showAll,
                child: row,
              ),
            ),
          );
    final margin = PageColumn.marginOf(context);
    return Padding(
      padding: EdgeInsets.fromLTRB(margin, 12, margin, 0),
      child: Align(alignment: AlignmentDirectional.centerStart, child: row),
    );
  }
}

/// Gives a whole page the colours of the cover it opens with. The page's
/// background moves to them; the controls take them in one step.
class CollectionTint extends StatefulWidget {
  const CollectionTint({
    super.key,
    required this.source,
    this.previewSource,
    this.color,
    required this.child,
  });

  /// The cover, as a link or a file; the app's own colours without one.
  final String? source;

  /// The small copy of the cover the page was opened from.
  final String? previewSource;

  /// The page's colour without a cover, as a mood has.
  final Color? color;
  final Widget child;

  @override
  State<CollectionTint> createState() => _CollectionTintState();
}

class _CollectionTintState extends State<CollectionTint> {
  String? _warmed;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _warm();
  }

  @override
  void didUpdateWidget(CollectionTint oldWidget) {
    super.didUpdateWidget(oldWidget);
    _warm();
  }

  /// Reads the colours as soon as the page's first covers have decoded. On
  /// the lower tiers the page then takes them as it lands, not later.
  void _warm() {
    final source = widget.source;
    if (source == _warmed) return;
    _warmed = source;
    final brightness = Theme.of(context).brightness;
    OpeningCovers.decoded(context)?.then((_) {
      if (mounted && source == widget.source) {
        PlayerArtworkTheme.warm(source, brightness);
      }
    });
  }

  @override
  Widget build(BuildContext context) => PlayerArtworkTheme(
    artUri: widget.source,
    previewUri: widget.previewSource,
    color: widget.color,
    fadesSurfaceOnly: true,
    deferLocalPalette: true,
    child: Builder(
      builder: (context) {
        final scheme = Theme.of(context).colorScheme;
        final surface = scheme.surface;
        return PageGround(
          color: surface,
          container: scheme.surfaceContainer,
          child: PlayerArtworkSurface(surface: surface, child: widget.child),
        );
      },
    ),
  );
}

/// Shared shell for every track-collection screen: album, playlist, local
/// album, downloaded album and library folders.
///
/// * back gesture exits selection mode instead of popping the route,
/// * the selection bar is mounted in the root overlay so it floats above the
///   shell navigation bar,
/// * trailing space is reserved so the last row stays reachable while the bar
///   is up.
class CollectionScaffold extends StatefulWidget {
  const CollectionScaffold({
    super.key,
    required this.scrollController,
    required this.isSelectionMode,
    required this.onExitSelectionMode,
    required this.appBar,
    required this.slivers,
    this.bottomInset,
    this.selectionBarBuilder,
    this.backgroundColor,
    this.rowsHoldPlayer = false,
    this.loading = false,
  });

  /// Whether the songs are still being read.
  final bool loading;

  /// On a phone the row of the song that plays is its player
  /// ([RowPlayerScope]), as in an album, a playlist and an artist's songs.
  final bool rowsHoldPlayer;

  final ScrollController scrollController;
  final bool isSelectionMode;
  final VoidCallback onExitSelectionMode;

  /// The collapsing header sliver.
  final Widget appBar;

  /// Content slivers below the header (track list, error card, footer, ...).
  final List<Widget> slivers;

  /// Overrides the shell inset; otherwise only the trailing spacer watches it.
  final double? bottomInset;

  /// Only the bar follows the bottom padding while the shell folds.
  /// Prepare the selected items once in the page when selection is active.
  final CollectionSelectionBarBuilder? selectionBarBuilder;

  final Color? backgroundColor;

  @override
  State<CollectionScaffold> createState() => _CollectionScaffoldState();
}

class _CollectionScaffoldState extends State<CollectionScaffold> {
  final SelectionOverlayController _selectionOverlay =
      SelectionOverlayController();
  final GlobalKey _selectionBarKey = GlobalKey();

  // Used for the first frame only. Once the overlay has laid out, the spacer
  // tracks its real height so multi-row actions and large text cannot cover the
  // final collection rows.
  final _selectionBarHeight = ValueNotifier<double>(160);

  @override
  void dispose() {
    _selectionOverlay.dispose();
    _selectionBarHeight.dispose();
    super.dispose();
  }

  void _syncSelectionOverlay(Widget? bar) {
    if (!mounted) return;
    if (!widget.isSelectionMode || bar == null) {
      _selectionOverlay.hide();
      return;
    }
    _selectionOverlay.show(
      context,
      // Mornye builds the bar again in the page's toolbar.
      (context) => MornyePickSlot.maybeOf(context)?.place == MornyePickPlace.top
          ? bar
          : KeyedSubtree(key: _selectionBarKey, child: bar),
    );
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || !widget.isSelectionMode) return;
      final height = _selectionBarKey.currentContext?.size?.height;
      if (height == null || height <= 0) return;
      if ((height - _selectionBarHeight.value).abs() < 0.5) return;
      _selectionBarHeight.value = height;
    });
  }

  @override
  Widget build(BuildContext context) {
    Widget spacer(double height) => SizedBox(
      key: const ValueKey('collection-selection-spacer'),
      height: height,
    );

    final header = widget.appBar;
    final tinted = header is AlbumDetailHeader && header.tintsPage(context);
    // A large cover gives the songs their column.
    final columns = header is AlbumDetailHeader && header.hero != null;
    Widget page = PopScope(
      canPop: !widget.isSelectionMode,
      onPopInvokedWithResult: (didPop, result) {
        if (!didPop && widget.isSelectionMode) {
          widget.onExitSelectionMode();
        }
      },
      child: Scaffold(
        backgroundColor: tinted ? Colors.transparent : widget.backgroundColor,
        body: () {
          final scrollView = CollectionScrollView(
            controller: widget.scrollController,
            slivers: [
              if (widget.appBar case final AlbumDetailHeader header)
                ...header.buildSlivers(context)
              else
                widget.appBar,
              if (columns)
                for (final sliver in widget.slivers)
                  CollectionSliver(key: sliver.key, sliver: sliver)
              else
                ...widget.slivers,
              SliverToBoxAdapter(
                child: widget.isSelectionMode
                    ? ValueListenableBuilder<double>(
                        valueListenable: _selectionBarHeight,
                        builder: (_, height, _) => spacer(height),
                      )
                    // Desktop pages scroll under the floating player.
                    : spacer(isDesktopPlatform ? desktopDetailBottomInset : 32),
              ),
              NavBarSliverSpacer(bottomInset: widget.bottomInset),
            ],
          );
          // Share one backdrop capture across the pinned leading back circle
          // and trailing MornyeActionCapsule in collection detail headers.
          if (!context.isMornye) return scrollView;
          return GlassBackdropGroup(child: BackdropGroup(child: scrollView));
        }(),
      ),
    );
    if (columns) page = CollectionLink(child: page);
    if (widget.rowsHoldPlayer) {
      page = RowPlayerScope(enabled: !widget.isSelectionMode, child: page);
    }

    // Keep the same page and scroll view when only the inset changes.
    return OpeningCovers(
      loading: widget.loading,
      child: Builder(
        builder: (context) {
          if (widget.isSelectionMode || _selectionOverlay.isVisible) {
            final bar = widget.isSelectionMode
                ? widget.selectionBarBuilder?.call(
                    MediaQuery.paddingOf(context).bottom,
                  )
                : null;
            WidgetsBinding.instance.addPostFrameCallback(
              (_) => _syncSelectionOverlay(bar),
            );
          }
          if (!tinted) return page;
          return CollectionTint(
            source: header.paletteSource,
            previewSource: header.previewSource,
            child: page,
          );
        },
      ),
    );
  }
}
