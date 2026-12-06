import 'package:material_ui/material_ui.dart';

/// Expanded height of the album-style collapsing header, shared with the
/// loading screens that show the same header before the tracks arrive.
double collectionHeaderExpandedHeight(BuildContext context) {
  final mediaSize = MediaQuery.sizeOf(context);
  return (mediaSize.height * 0.6).clamp(400.0, 580.0);
}

/// Shared collapsing-header scroll behavior for album-style screens: owns the
/// [ScrollController] and flips [showTitleNotifier] once the header has
/// scrolled out of view.
mixin CollapsingHeaderScrollMixin<T extends StatefulWidget> on State<T> {
  // A list built anew, for example after a style change, starts at its own
  // offset, so the title follows that offset rather than the old list's.
  late final ScrollController scrollController = ScrollController(
    onAttach: (position) =>
        _showTitleAt(position.hasPixels ? position.pixels : 0),
  );
  final ValueNotifier<bool> showTitleNotifier = ValueNotifier(false);
  double? _cachedExpandedHeight;

  @override
  void initState() {
    super.initState();
    scrollController.addListener(_onHeaderScroll);
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _cachedExpandedHeight = calculateExpandedHeight(context);
  }

  @override
  void dispose() {
    scrollController.removeListener(_onHeaderScroll);
    scrollController.dispose();
    showTitleNotifier.dispose();
    super.dispose();
  }

  double calculateExpandedHeight(BuildContext context) =>
      collectionHeaderExpandedHeight(context);

  void _onHeaderScroll() => _showTitleAt(scrollController.offset);

  /// The scroll offset past which the toolbar shows the page's title.
  double get titleRevealOffset =>
      (_cachedExpandedHeight ?? calculateExpandedHeight(context)) -
      kToolbarHeight -
      20;

  void _showTitleAt(double offset) {
    showTitleNotifier.value = offset > titleRevealOffset;
  }
}
