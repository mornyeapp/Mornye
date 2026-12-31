part of 'settings_tab.dart';

/// A row at the left of Settings on a television.
typedef _TvCategory = ({
  Object id,
  String title,
  Widget Function(Color color) leading,
  Widget Function() page,
});

/// Settings on a television in the Material style: the categories, and the
/// one the remote is on open beside them. The right arrow goes into it.
class _TvSettings extends StatefulWidget {
  const _TvSettings({required this.categories, required this.first});

  final List<_TvCategory> categories;

  /// The category open at first.
  final Object first;

  @override
  State<_TvSettings> createState() => _TvSettingsState();
}

class _TvSettingsState extends State<_TvSettings> {
  /// How long the remote rests on a category before its page opens.
  static const _rest = Duration(milliseconds: 220);
  static const _paneSize = Size(466, 442);

  final _cells = GlobalKey<TvCellsState>();
  final _list = FocusNode(debugLabel: 'TV settings');

  /// Only takes the remote once that enters it: a page that opens while the
  /// remote is on the list would pull it over.
  final _pane = FocusScopeNode(debugLabel: 'TV settings page')
    ..descendantsAreFocusable = false;
  final _entered = ValueNotifier(false);
  late Object _open = widget.first;
  var _navigator = GlobalKey<NavigatorState>();
  Timer? _opening;
  bool _inPane = false;

  @override
  void initState() {
    super.initState();
    _pane.addListener(() {
      if (_pane.hasFocus != _inPane) setState(() => _inPane = _pane.hasFocus);
    });
    _list.addListener(() {
      if (_list.hasFocus) _pane.descendantsAreFocusable = false;
    });
  }

  @override
  void dispose() {
    _opening?.cancel();
    _list.dispose();
    _pane.dispose();
    _entered.dispose();
    super.dispose();
  }

  int get _openIndex =>
      max(0, widget.categories.indexWhere((category) => category.id == _open));

  void _show(int index) {
    _opening?.cancel();
    _opening = null;
    final id = widget.categories[index].id;
    if (id == _open) return;
    _entered.value = false;
    setState(() {
      _open = id;
      _navigator = GlobalKey<NavigatorState>();
    });
  }

  void _at(int? index) {
    _opening?.cancel();
    if (index == null) return;
    _opening = Timer(_rest, () => _show(index));
  }

  void _enter(int index) {
    _show(index);
    // A still picture draws no frame of its own.
    WidgetsBinding.instance.ensureVisualUpdate();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      _pane.descendantsAreFocusable = true;
      _entered.value = true;
      final kept = _pane.focusedChild;
      if (kept != null && kept.context != null) {
        return _pane.requestFocus();
      }
      final page = _navigator.currentState?.focusNode;
      if (page == null) return;
      tvStartOf(page.traversalDescendants)?.requestFocus();
    });
  }

  KeyEventResult _listKey(FocusNode node, KeyEvent event) {
    if (event is KeyUpEvent) return KeyEventResult.ignored;
    switch (event.logicalKey) {
      case LogicalKeyboardKey.arrowRight:
        if (event is KeyDownEvent) _enter(_cells.currentState!.at);
        return KeyEventResult.handled;
      case LogicalKeyboardKey.arrowUp || LogicalKeyboardKey.arrowDown:
        return KeyEventResult.handled;
    }
    return KeyEventResult.ignored;
  }

  /// The arrow to the left that nothing on the page took.
  KeyEventResult _paneKey(FocusNode node, KeyEvent event) {
    if (event is KeyUpEvent ||
        event.logicalKey != LogicalKeyboardKey.arrowLeft) {
      return KeyEventResult.ignored;
    }
    final focus = FocusManager.instance.primaryFocus;
    if (focus == null || tvTextFieldOf(focus) != null) {
      return KeyEventResult.ignored;
    }
    if (focus is! FocusScopeNode &&
        focus.focusInDirection(TraversalDirection.left)) {
      return KeyEventResult.handled;
    }
    if (event is KeyDownEvent) _list.requestFocus();
    return KeyEventResult.handled;
  }

  Future<void> _back() async {
    final navigator = _navigator.currentState;
    if (navigator != null && await navigator.maybePop()) return;
    if (mounted) _list.requestFocus();
  }

  @override
  Widget build(BuildContext context) {
    final media = MediaQuery.of(context);
    final fade = tvFade(context);
    final open = widget.categories[_openIndex];
    return PopScope(
      canPop: !_inPane,
      onPopInvokedWithResult: (popped, _) {
        if (!popped) unawaited(_back());
      },
      child: TvEntry(
        node: _list,
        child: TvRoomTint(
          cover: null,
          child: Stack(
            children: [
              Positioned(
                left: 18,
                top: 98,
                bottom: 0,
                width: 300,
                child: TvBelowEdge(
                  child: Focus(
                    canRequestFocus: false,
                    skipTraversal: true,
                    onKeyEvent: _listKey,
                    child: TvCells(
                      key: _cells,
                      focusNode: _list,
                      count: widget.categories.length,
                      initial: _openIndex,
                      extent: 54,
                      padding: const EdgeInsets.only(bottom: 27),
                      labelOf: (index) => widget.categories[index].title,
                      onAt: _at,
                      onOpen: (_, index) => _enter(index),
                      builder: (context, index, focused) => _TvCategoryRow(
                        category: widget.categories[index],
                        focused: focused,
                        open: widget.categories[index].id == _open,
                      ),
                    ),
                  ),
                ),
              ),
              Positioned(
                left: tvContentStart,
                top: 34,
                child: Text(
                  context.l10n.settingsTitle,
                  style: tvText(
                    context,
                    34,
                    height: 42,
                    weight: FontWeight.w700,
                  ),
                ),
              ),
              Positioned(
                left: 358,
                top: 98,
                width: _paneSize.width,
                height: _paneSize.height,
                child: FocusScope(
                  node: _pane,
                  onKeyEvent: _paneKey,
                  child: ClipRect(
                    child: TvFrameInsets(
                      insets: EdgeInsets.zero,
                      // Pages measure their pane, not the picture.
                      child: MediaQuery(
                        data: media.copyWith(
                          size: _paneSize,
                          padding: const EdgeInsets.only(bottom: 27),
                          viewPadding: const EdgeInsets.only(bottom: 27),
                        ),
                        child: AnimatedSwitcher(
                          duration: fade.duration,
                          switchInCurve: fade.curve,
                          layoutBuilder: (current, _) =>
                              current ?? const SizedBox.shrink(),
                          child: KeyedSubtree(
                            key: ValueKey(open.id),
                            child: _TvSettingsPane(
                              navigatorKey: _navigator,
                              page: () => SettingsPreviewScope(
                                entered: _entered,
                                child: open.page(),
                              ),
                            ),
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// The open category's page, and the ones opened from it.
class _TvSettingsPane extends StatelessWidget {
  const _TvSettingsPane({required this.navigatorKey, required this.page});

  final GlobalKey<NavigatorState> navigatorKey;
  final Widget Function() page;

  @override
  Widget build(BuildContext context) => HeroControllerScope.none(
    child: Navigator(
      key: navigatorKey,
      onGenerateInitialRoutes: (_, _) => [
        PageRouteBuilder<void>(
          requestFocus: false,
          transitionDuration: Duration.zero,
          reverseTransitionDuration: Duration.zero,
          pageBuilder: (_, _, _) => MornyeSettingsTheme(child: page()),
        ),
      ],
    ),
  );
}

class _TvCategoryRow extends StatelessWidget {
  const _TvCategoryRow({
    required this.category,
    required this.focused,
    required this.open,
  });

  final _TvCategory category;
  final bool focused;
  final bool open;

  @override
  Widget build(BuildContext context) {
    final ink = TvInk.of(context);
    return DecoratedBox(
      decoration: BoxDecoration(
        // Where the remote was, while it is on the page or the rail.
        color: open && !focused ? ink.selected : null,
        borderRadius: BorderRadius.circular(16),
      ),
      child: TvRowCell(
        focused: focused,
        title: category.title,
        leading: SizedBox(
          width: 24,
          child: Center(
            child: category.leading(focused ? ink.onFocus : ink.on),
          ),
        ),
      ),
    );
  }
}
