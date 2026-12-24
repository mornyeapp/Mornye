import 'package:material_ui/material_ui.dart';
import 'package:liquid_glass_widgets/liquid_glass_widgets.dart'
    show GlassBackdropGroup;
import 'package:mornye/routes/card_entrance.dart';
import 'package:mornye/theme/app_motion.dart';
import 'package:mornye/theme/mornye_theme.dart';
import 'package:mornye/utils/desktop_platform.dart';
import 'package:mornye/utils/nav_bar_inset.dart';
import 'package:mornye/widgets/desktop/detail_header.dart';
import 'package:mornye/widgets/album_detail_header.dart';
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

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_entered) return;
    // A card already signals the end of its zoom. A regular Mornye slide
    // needs the actual route clock, even in the offstage Hero layout.
    final Object? route =
        context.isMornye &&
            !isDesktopPlatform &&
            !MediaQuery.disableAnimationsOf(context) &&
            context.getInheritedWidgetOfExactType<CardEntrance>() == null
        ? ModalRoute.of(context)
        : null;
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
    final view = CustomScrollView(
      controller: widget.controller,
      scrollCacheExtent: opening ? const ScrollCacheExtent.pixels(0) : null,
      slivers: widget.slivers,
    );
    // Keep the same scroll view when the slide ends. The shelves use the
    // same signal as a zoom, so existing matches can still show mid-slide.
    if (card != null || !context.isMornye || isDesktopPlatform) return view;
    return CardEntrance(opening: opening, child: view);
  }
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
  });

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
      (_) => KeyedSubtree(key: _selectionBarKey, child: bar),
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

    final page = PopScope(
      canPop: !widget.isSelectionMode,
      onPopInvokedWithResult: (didPop, result) {
        if (!didPop && widget.isSelectionMode) {
          widget.onExitSelectionMode();
        }
      },
      child: Scaffold(
        backgroundColor: widget.backgroundColor,
        body: () {
          final scrollView = CollectionScrollView(
            controller: widget.scrollController,
            slivers: [
              if (widget.appBar case final AlbumDetailHeader header)
                ...header.buildSlivers(context)
              else
                widget.appBar,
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

    // Keep the same page and scroll view when only the inset changes.
    return Builder(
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
        return page;
      },
    );
  }
}
