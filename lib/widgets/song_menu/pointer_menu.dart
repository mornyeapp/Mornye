part of 'song_menu_sheet.dart';

const _still = AppMotionSpec(Duration.zero, Curves.linear);

AppMotionSpec _pointerMotion(BuildContext context) =>
    MaterialMotionScope.allows(context, MaterialMotionTier.mid)
    ? AppMotion.spatialFast(context, _still)
    : _still;

/// A computer's menu: the cover, up to four small buttons and rows a pointer
/// can hit. A row with more behind it opens a panel beside the menu, whose
/// further pages turn inside it, and a question takes the place of its row.
class _PointerMenu extends ConsumerStatefulWidget {
  const _PointerMenu({
    required this.session,
    required this.point,
    required this.aboveEnd,
  });

  final _Session session;
  final Offset point;
  final bool aboveEnd;

  @override
  ConsumerState<_PointerMenu> createState() => _PointerMenuState();
}

/// The panel beside the menu, and the row it belongs to.
class _Side {
  _Side(this.by, this.top, this.part);

  final _PanelItemState by;

  /// The row's top, from the top of the menu.
  final double top;

  /// Which of the menu's own pages it opened with; null for another part of
  /// the app, which a pointer passing over the menu does not close.
  final MenuSpot? part;
  final items = _PanelItems();
  final key = GlobalKey();
  bool leaving = false;
}

class _PointerMenuState extends ConsumerState<_PointerMenu>
    with SingleTickerProviderStateMixin, _LiftsCover {
  /// How long a pointer rests on a row before its page opens, and how long
  /// it may cross other rows on its way to an open one.
  static const _rest = Duration(milliseconds: 120);
  static const _crossing = Duration(milliseconds: 260);

  final _main = _PanelItems();
  final _place = _PanelPlace();
  _Side? _side;
  Timer? _hover;

  /// The row that ran last and the page it opens, for the panel that follows.
  _PanelItemState? _ran;
  MenuSpot? _opening;

  /// The label of the row whose question shows, and the panel it is in.
  String? _asking;
  _PanelItems? _askingIn;
  bool _asked = false;

  /// Where the pointer was as a key moved the highlight, so that rows which
  /// scroll under a pointer at rest do not take it back.
  Offset? _resting;
  Offset? _pointer;

  @override
  _Session get _session => widget.session;
  SheetPagesController get _pages => widget.session.pages;

  /// A page of another part of the app has its own keys, and what a person
  /// did on it is not lost to a passing pointer.
  bool get _busyBeside =>
      _side != null &&
      !_side!.leaving &&
      (_side!.part == null || _pages.beside > 1);

  @override
  AnimationStyle? _travel(BuildContext context) {
    final motion = _pointerMotion(context);
    return AnimationStyle(duration: motion.duration, curve: motion.curve);
  }

  @override
  void initState() {
    super.initState();
    _pages.addListener(_paged);
    // Opened by a key, the first row shows at once that it is the one.
    final byKey = HardwareKeyboard.instance.logicalKeysPressed.any(
      (key) =>
          key == LogicalKeyboardKey.contextMenu ||
          key == LogicalKeyboardKey.f10,
    );
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _main.start(shown: byKey);
    });
  }

  @override
  void dispose() {
    _hover?.cancel();
    _pages.removeListener(_paged);
    _main.dispose();
    _side?.items.dispose();
    super.dispose();
  }

  void _paged() {
    if (!mounted) return;
    final asks = _pages.question != null;
    if (_asked && !asks) _askingIn?.focusLabel(_asking);
    _asked = asks;
    final side = _side;
    final open = side != null && !side.leaving;
    if (_pages.beside > 0 && !open) {
      final by = _ran;
      if (by == null || !by.mounted) return;
      final next = _Side(by, _main.topOf(by), _opening);
      if (side != null) _letGo(side);
      setState(() => _side = next);
      _main.hold(by);
      if (next.part == null) _focus(next.items.scope);
    } else if (_pages.beside == 0 && open) {
      final within = side.items.scope.hasFocus;
      // Escape can come before the first frame. There is no panel to fade
      // yet, and starting its entrance now would leave it on screen.
      if (side.key.currentContext == null) {
        setState(() => _side = null);
        _letGo(side);
      } else {
        setState(() => side.leaving = true);
      }
      _main.hold(null);
      if (within && side.by.mounted) _main.heat(side.by);
    } else {
      setState(() {});
    }
  }

  /// Its rows still hold on to it until the next frame is built.
  void _letGo(_Side side) =>
      WidgetsBinding.instance.addPostFrameCallback((_) => side.items.dispose());

  void _focus(FocusScopeNode scope) =>
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) scope.requestFocus();
      });

  /// Opens the menu's own page [page] beside [item].
  void _openPart(_PanelItemState item, MenuSpot page, {bool byKey = false}) {
    _hover?.cancel();
    final open = _side;
    if (open == null ||
        open.leaving ||
        open.part != page ||
        _pages.beside != 1) {
      // What is typed beside the menu is asked about before it goes.
      if (_pages.guarded) return _pages.back();
      _pages.backToFirst();
      _ran = item;
      _opening = page;
      _pages.open((_) => _PointerPart(session: _session, page: page));
    }
    if (!byKey) return;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _side?.items.start(shown: true);
    });
  }

  void _run(_PanelItems items, _PanelItemState item, ContextMenuAction action) {
    _hover?.cancel();
    if (identical(items, _main)) {
      if (_pages.guarded) return _pages.back();
      _pages.backToFirst();
    } else if (_pages.question != null) {
      _pages.back();
    }
    _ran = item;
    _opening = null;
    _asking = action.label;
    _askingIn = items;
    unawaited(_session.run(context, action));
  }

  void _hovered(_PanelItems items, _PanelItemState item, Offset position) {
    _pointer = position;
    if (position == _resting) return;
    _resting = null;
    if (items._hot == item) return;
    _hover?.cancel();
    if (!identical(items, _main)) return items.heat(item);
    items.heat(item, focus: !_busyBeside);
    if (_busyBeside || _pages.question != null) return;
    final side = _side;
    final shown = side != null && !side.leaving;
    if (shown && side.by == item) return;
    final open = item.widget.onOpen;
    if (open != null) {
      _hover = Timer(shown ? _crossing : _rest, () {
        if (item.mounted) open(item, false);
      });
    } else if (shown) {
      _hover = Timer(_crossing, _pages.backToFirst);
    }
  }

  KeyEventResult _key(FocusNode _, KeyEvent event) {
    if (event is KeyUpEvent) return KeyEventResult.ignored;
    final key = event.logicalKey;
    if (key == LogicalKeyboardKey.escape) {
      if (_pages.depth > 0) {
        _pages.back();
      } else {
        Navigator.pop(context);
      }
      return KeyEventResult.handled;
    }
    final side = _side;
    final beside = side != null && !side.leaving && side.items.scope.hasFocus;
    if (beside && _busyBeside) return KeyEventResult.ignored;
    final items = beside ? side.items : _main;
    _resting = _pointer;
    final rtl = Directionality.of(context) == TextDirection.rtl;
    final onward = rtl
        ? LogicalKeyboardKey.arrowLeft
        : LogicalKeyboardKey.arrowRight;
    if (key == LogicalKeyboardKey.arrowDown) {
      items.step(1);
    } else if (key == LogicalKeyboardKey.arrowUp) {
      items.step(-1);
    } else if (key == LogicalKeyboardKey.home) {
      items.step(1, from: -1);
    } else if (key == LogicalKeyboardKey.end) {
      items.step(-1, from: 0);
    } else if (key == LogicalKeyboardKey.arrowRight ||
        key == LogicalKeyboardKey.arrowLeft) {
      if (items.across(key == LogicalKeyboardKey.arrowRight ? 1 : -1)) {
        return KeyEventResult.handled;
      }
      final item = items.current;
      if (key == onward) {
        if (item != null) item.widget.onOpen?.call(item, true);
      } else if (beside) {
        _pages.back();
      }
    } else {
      final typed = event.character;
      final keyboard = HardwareKeyboard.instance;
      if (typed == null ||
          typed.trim().isEmpty ||
          keyboard.isControlPressed ||
          keyboard.isMetaPressed ||
          keyboard.isAltPressed) {
        return KeyEventResult.ignored;
      }
      items.type(typed);
    }
    return KeyEventResult.handled;
  }

  @override
  Widget build(BuildContext context) {
    final color = Theme.of(context).colorScheme.surfaceContainerHigh;
    final menu = _session.menu(context, ref);
    final subject = menu.subject;
    final layout = _session.layoutOf(menu);
    _enter(subject, layout);
    final side = _side;
    return _MenuScope(
      subject: subject,
      layout: layout,
      child: PopScope(
        canPop: !_pages.guarded,
        onPopInvokedWithResult: (popped, _) {
          if (!popped) _pages.dismiss();
        },
        child: Focus(
          canRequestFocus: false,
          skipTraversal: true,
          onKeyEvent: _key,
          child: CustomMultiChildLayout(
            delegate: _PanelsLayout(
              point: widget.point,
              aboveEnd: widget.aboveEnd,
              top: menuWindowButtonRow(context),
              rtl: Directionality.of(context) == TextDirection.rtl,
              sideTop: side?.top ?? 0,
              place: _place,
            ),
            children: [
              LayoutId(
                id: _Panel.menu,
                child: _panel(
                  context,
                  color: color,
                  items: _main,
                  child: Builder(
                    builder: (context) => _menu(context, layout, subject),
                  ),
                ),
              ),
              if (side != null)
                LayoutId(
                  id: _Panel.side,
                  child: _SideEntrance(
                    key: side.key,
                    leaving: side.leaving,
                    onGone: () {
                      if (!mounted || !identical(_side, side)) return;
                      setState(() => _side = null);
                      _letGo(side);
                    },
                    child: MouseRegion(
                      onEnter: (_) => _hover?.cancel(),
                      child: _panel(
                        context,
                        color: color,
                        items: side.items,
                        child: SizedBox(
                          width: _sideWidth,
                          child: SheetPages(controller: _pages, first: 1),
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

  static const _sideWidth = 344.0;

  Widget _panel(
    BuildContext context, {
    required Color color,
    required _PanelItems items,
    required Widget child,
  }) => _PanelScope(
    items: items,
    menu: this,
    child: FocusScope(
      node: items.scope,
      child: MouseRegion(
        onExit: (_) => items.cool(),
        child: SettingsGroupOnSheet(
          child: _MenuSurface(
            color: color,
            radius: context.tokens.radiusCard,
            child: SheetPageFrame(
              form: SheetPageForm.panel,
              child: _PanelTheme(child: child),
            ),
          ),
        ),
      ),
    ),
  );

  Widget _menu(BuildContext context, MenuLayout layout, MenuSubject? subject) {
    final pictured = _session.pictures(subject);
    final lines = [
      if (layout.tiles.isNotEmpty)
        [for (final action in layout.tiles) MenuActionLine(action)],
      ...layout.lines,
    ];
    return SizedBox(
      width: _widthOf(context, lines),
      child: _PointerList(
        header: subject == null
            ? null
            : Stack(
                clipBehavior: Clip.none,
                children: [
                  _MenuHeader(subject: subject, pictured: pictured),
                  if (pictured)
                    Positioned.fill(
                      child: _HeaderCover(
                        session: _session,
                        subject: subject,
                        play: layout.play,
                        flight: _flight,
                        inner: kAlwaysDismissedAnimation,
                      ),
                    ),
                ],
              ),
        strong: layout.strong,
        buttons: layout.buttons,
        groups: lines,
        asking: _pages.question == null ? null : _asking,
        question: _pages.question,
      ),
    );
  }

  /// As wide as its longest row asks, between two bounds that keep it a menu.
  double _widthOf(BuildContext context, List<List<MenuLine>> lines) {
    final theme = Theme.of(context);
    final painter = TextPainter(
      textDirection: Directionality.of(context),
      textScaler: MediaQuery.textScalerOf(context),
      maxLines: 1,
    );
    double measure(String text, TextStyle? style) {
      painter
        ..text = TextSpan(text: text, style: style)
        ..layout();
      return painter.width;
    }

    const chrome = 2 * _PointerList.inset + _PointerRow.chrome;
    final labelStyle = _PointerRow.labelStyle(theme);
    var widest = 0.0;
    for (final line in lines.expand((group) => group)) {
      final row = _RowText.of(context, line);
      final value = row.value;
      widest = math.max(
        widest,
        measure(row.label, labelStyle) +
            (value == null
                ? 0
                : 16 +
                      math.min(
                        _PointerRow.valueRoom,
                        measure(value, theme.textTheme.bodySmall),
                      )) +
            (row.switched != null
                ? 48
                : row.opens || row.checked
                ? 26
                : 0),
      );
      if (widest + chrome >= 380) break;
    }
    painter.dispose();
    return (widest + chrome).clamp(304.0, 380.0);
  }
}

/// A page of the menu for the actions of one kind, beside its row, which
/// names it.
class _PointerPart extends StatelessWidget {
  const _PointerPart({required this.session, required this.page});

  final _Session session;
  final MenuSpot page;

  @override
  Widget build(BuildContext context) {
    final actions = _MenuScope.of(context).layout.pages[page] ?? const [];
    // The menu asks and answers above it, and this page only hears of it.
    final question = session.pages.question;
    return _PointerList(
      groups: [
        [for (final action in actions) MenuActionLine(action)],
      ],
      asking: question == null ? null : _PanelScope.of(context).menu._asking,
      question: question,
    );
  }
}

/// Smaller type and closer rows for what a menu shows on a computer, the
/// sheets of other parts of the app among it.
class _PanelTheme extends StatelessWidget {
  const _PanelTheme({required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final text = theme.textTheme;
    final tokens = context.tokens;
    return Theme(
      data: theme.copyWith(
        textTheme: text.copyWith(
          titleLarge: text.titleLarge?.copyWith(fontSize: 18),
          bodyLarge: text.bodyLarge?.copyWith(fontSize: 14, height: 1.35),
          bodyMedium: text.bodyMedium?.copyWith(fontSize: 13, height: 1.35),
        ),
        extensions: [
          ...theme.extensions.values.where(
            (extension) => extension is! AppTokens,
          ),
          tokens.copyWith(
            gapLg: 12,
            gapXl: 16,
            radiusCard: 14,
            rowPaddingH: 12,
            rowPaddingV: 6,
            rowIconGap: 12,
            rowMinHeight: 24,
          ),
        ],
        filledButtonTheme: FilledButtonThemeData(
          style: FilledButton.styleFrom(
            minimumSize: const Size(64, 40),
            tapTargetSize: MaterialTapTargetSize.shrinkWrap,
          ).merge(theme.filledButtonTheme.style),
        ),
      ),
      child: child,
    );
  }
}

/// What a panel's items share: the one under the pointer or reached by the
/// keys, and the way from each to the next.
class _PanelItems extends ChangeNotifier {
  final scope = FocusScopeNode(debugLabel: 'menu panel');

  /// The scrolled list that the highlight lies in.
  final area = GlobalKey();
  final _all = <_PanelItemState>{};
  _PanelItemState? _hot;
  _PanelItemState? _held;
  Rect? _mark;
  bool _gone = false;

  String _typed = '';
  Timer? _typing;

  /// Where the highlight lies, null while no row has it.
  Rect? get mark => (_hot ?? _held)?.widget.marks ?? false ? _mark : null;
  bool get markRemoves => (_hot ?? _held)?.widget.removes ?? false;

  bool lit(_PanelItemState item) => _hot == item || _held == item;

  _PanelItemState? get current =>
      _hot ?? _all.where((item) => item.node.hasFocus).firstOrNull;

  void add(_PanelItemState item) {
    _all.add(item);
    // The single highlight paints behind the rows. Only the buttons change
    // their own shape or fill, and only when they gain or lose the pointer.
    if (!item.widget.marks) addListener(item._light);
  }

  void remove(_PanelItemState item) {
    _all.remove(item);
    if (!item.widget.marks) removeListener(item._light);
    if (_hot == item) _hot = null;
    if (_held == item) _held = null;
  }

  Rect? _rectOf(_PanelItemState item) {
    final box = item.context.findRenderObject();
    final area = this.area.currentContext?.findRenderObject();
    return box is RenderBox && box.hasSize && area is RenderBox
        ? box.localToGlobal(Offset.zero, ancestor: area) & box.size
        : null;
  }

  /// The top of [item] from the top of its panel.
  double topOf(_PanelItemState item) {
    final box = item.context.findRenderObject();
    final panel = scope.context?.findRenderObject();
    return box is RenderBox && box.hasSize && panel is RenderBox
        ? box.localToGlobal(Offset.zero, ancestor: panel).dy
        : 0;
  }

  void _changed() {
    if (_gone) return;
    if (_hot ?? _held case final item? when item.widget.marks) {
      _mark = _rectOf(item);
    }
    notifyListeners();
  }

  void heat(_PanelItemState item, {bool focus = true}) {
    if (item.widget.onRun == null) return cool();
    if (focus) item.node.requestFocus();
    if (_hot == item) return;
    _hot = item;
    _changed();
  }

  void cool() {
    if (_hot == null) return;
    _hot = null;
    _changed();
  }

  /// Keeps [item] marked while its page stands beside the menu.
  void hold(_PanelItemState? item) {
    _held = item;
    // One tapped without a pointer over it takes the mark all the same.
    if (item != null) _hot = item;
    _changed();
  }

  /// Follows the marked row where the list around it changed.
  void settle() {
    final item = _hot ?? _held;
    if (_gone || item == null || !item.mounted) return;
    if (item.widget.onRun == null) return cool();
    if (item.widget.marks && _rectOf(item) != _mark) _changed();
  }

  /// Gives the keys back to the row called [label], once it is there again.
  void focusLabel(String? label) =>
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (_gone) return;
        _all
            .where((item) => item.widget.label == label)
            .firstOrNull
            ?.node
            .requestFocus();
      });

  /// The items a person can run, line by line as they lie.
  List<List<_PanelItemState>> get _lines {
    final placed = [
      for (final item in _all)
        if (item.widget.onRun != null)
          if (item.context.findRenderObject() case final RenderBox box
              when box.hasSize)
            (item, box.localToGlobal(Offset.zero) & box.size),
    ]..sort((a, b) => a.$2.top.compareTo(b.$2.top));
    final lines = <List<(_PanelItemState, Rect)>>[];
    for (final item in placed) {
      final line = lines.lastOrNull;
      if (line != null && item.$2.center.dy < line.first.$2.bottom) {
        line.add(item);
      } else {
        lines.add([item]);
      }
    }
    return [
      for (final line in lines)
        [
          for (final (item, _)
              in line..sort((a, b) => a.$2.left.compareTo(b.$2.left)))
            item,
        ],
    ];
  }

  /// Gives the first item the keys; [shown] marks it too.
  void start({required bool shown}) {
    final first = _lines.firstOrNull?.firstOrNull;
    if (first == null) return;
    if (shown) return heat(first);
    first.node.requestFocus();
  }

  void _reach(_PanelItemState item) {
    heat(item);
    unawaited(
      Scrollable.ensureVisible(
        item.context,
        alignmentPolicy: ScrollPositionAlignmentPolicy.keepVisibleAtEnd,
      ),
    );
    unawaited(
      Scrollable.ensureVisible(
        item.context,
        alignmentPolicy: ScrollPositionAlignmentPolicy.keepVisibleAtStart,
      ),
    );
  }

  /// Moves [by] lines, round the ends, from the marked one or from [from].
  void step(int by, {int? from}) {
    final lines = _lines;
    if (lines.isEmpty) return;
    final hot = _hot;
    if (hot == null && from == null) {
      // The first key shows where the keys are.
      final here = current;
      return _reach(here ?? (by > 0 ? lines.first : lines.last).first);
    }
    final at = from ?? lines.indexWhere((line) => line.contains(hot));
    // A live answer can disable the marked row before the panel settles.
    if (from == null && at < 0) {
      return _reach((by > 0 ? lines.first : lines.last).first);
    }
    final next = lines[(at + by) % lines.length];
    final column = hot == null || from != null ? 0 : lines[at].indexOf(hot);
    _reach(next[column.clamp(0, next.length - 1)]);
  }

  /// Moves along a line of several, false where there is but one.
  bool across(int by) {
    final here = current;
    final line = _lines.where((line) => line.contains(here)).firstOrNull;
    if (here == null || line == null || line.length < 2) return false;
    final next = line.indexOf(here) + by;
    if (next >= 0 && next < line.length) _reach(line[next]);
    return true;
  }

  /// Goes to the next item that starts with what was typed.
  void type(String character) {
    _typing?.cancel();
    _typing = Timer(const Duration(milliseconds: 500), () => _typed = '');
    _typed += character.toLowerCase();
    final items = _lines.expand((line) => line).toList();
    if (items.isEmpty) return;
    final here = current;
    // One more letter may still mean the item it stands on.
    final start =
        (here == null ? -1 : items.indexOf(here)) +
        (_typed.length > 1 && here != null ? 0 : 1);
    for (var step = 0; step < items.length; step++) {
      final item = items[(start + step) % items.length];
      if (item.widget.label.toLowerCase().startsWith(_typed)) {
        return _reach(item);
      }
    }
  }

  @override
  void dispose() {
    _gone = true;
    _typing?.cancel();
    scope.dispose();
    super.dispose();
  }
}

class _PanelScope extends InheritedWidget {
  const _PanelScope({
    required this.items,
    required this.menu,
    required super.child,
  });

  final _PanelItems items;
  final _PointerMenuState menu;

  static _PanelScope of(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<_PanelScope>()!;

  @override
  bool updateShouldNotify(_PanelScope oldWidget) =>
      items != oldWidget.items || menu != oldWidget.menu;
}

/// One thing in a panel that a click, Enter or a screen reader runs.
class _PanelItem extends StatefulWidget {
  const _PanelItem({
    super.key,
    required this.label,
    this.value,
    required this.onRun,
    this.onOpen,
    this.marks = false,
    this.removes = false,
    this.toggled,
    required this.shape,
    this.fill,
    this.gives = false,
    required this.builder,
  });

  final String label;
  final String? value;
  final ValueChanged<_PanelItemState>? onRun;

  /// Opens the page beside it; the second is whether a key asked.
  final void Function(_PanelItemState item, bool byKey)? onOpen;

  /// Whether the panel's highlight comes to it, or it shows by itself.
  final bool marks;
  final bool removes;
  final bool? toggled;
  final ShapeBorder Function(bool lit) shape;
  final Color Function(bool lit)? fill;

  /// Whether it gives under a press.
  final bool gives;
  final Widget Function(BuildContext context, bool lit) builder;

  @override
  State<_PanelItem> createState() => _PanelItemState();
}

class _PanelItemState extends State<_PanelItem> {
  final node = FocusNode();
  _PanelScope? _scope;
  bool _lit = false;

  void _light() {
    final lit = _scope!.items.lit(this);
    if (lit != _lit) setState(() => _lit = lit);
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final scope = _PanelScope.of(context);
    if (identical(scope.items, _scope?.items)) return;
    _scope?.items.remove(this);
    _scope = scope..items.add(this);
    _lit = scope.items.lit(this);
  }

  @override
  void dispose() {
    _scope?.items.remove(this);
    node.dispose();
    super.dispose();
  }

  void _run() => widget.onRun?.call(this);

  @override
  Widget build(BuildContext context) {
    final scope = _scope!;
    final live = widget.onRun != null;
    final motion = _pointerMotion(context);
    final ink = Theme.of(context).colorScheme.onSurface;
    Widget surface(ValueChanged<bool>? onHighlight) {
      final lit = live && _lit;
      final shape = widget.shape(lit);
      final content = Material(
        type: MaterialType.transparency,
        child: InkWell(
          focusNode: node,
          canRequestFocus: live,
          onTap: live ? _run : null,
          onHighlightChanged: onHighlight,
          customBorder: shape,
          hoverColor: Colors.transparent,
          focusColor: Colors.transparent,
          highlightColor: Colors.transparent,
          splashColor: ink.withValues(alpha: 0.08),
          child: widget.builder(context, lit),
        ),
      );
      return widget.fill == null
          ? content
          : AnimatedContainer(
              duration: motion.duration,
              curve: motion.curve,
              clipBehavior: Clip.antiAlias,
              decoration: ShapeDecoration(
                shape: shape,
                color: widget.fill!(lit),
              ),
              child: content,
            );
    }

    return Semantics(
      button: true,
      enabled: live,
      label: widget.label,
      value: widget.value,
      toggled: widget.toggled,
      expanded: widget.onOpen == null ? null : scope.items._held == this,
      onTap: live ? _run : null,
      excludeSemantics: true,
      child: MouseRegion(
        onEnter: (event) =>
            scope.menu._hovered(scope.items, this, event.position),
        onHover: (event) =>
            scope.menu._hovered(scope.items, this, event.position),
        child: widget.gives
            ? ExpressivePressable.builder(
                pressedGive: 4,
                builder: (_, onHighlight) => surface(onHighlight),
              )
            : surface(null),
      ),
    );
  }
}

/// Play, on the corner of a computer menu's cover.
class _PointerPlay extends StatelessWidget {
  const _PointerPlay({required this.label, required this.onPlay});

  final String label;
  final VoidCallback? onPlay;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Tooltip(
      message: label,
      excludeFromSemantics: true,
      child: _PanelItem(
        key: const ValueKey('song-menu-play'),
        label: label,
        onRun: onPlay == null ? null : (_) => onPlay!(),
        shape: (lit) => lit
            ? const CircleBorder(
                side: BorderSide(
                  color: Colors.white,
                  width: 2,
                  strokeAlign: BorderSide.strokeAlignInside,
                ),
              )
            : const CircleBorder(),
        fill: (_) => scheme.primary,
        gives: true,
        builder: (context, _) => Center(
          child: AppIcon(
            Icons.play_arrow_rounded,
            size: 18,
            color: scheme.onPrimary,
          ),
        ),
      ),
    );
  }
}

/// What a row says: its label, and at its end what it is set to or where it
/// leads.
class _RowText {
  const _RowText(
    this.label, {
    this.value,
    this.opens = false,
    this.checked = false,
    this.switched,
  });

  factory _RowText.of(BuildContext context, MenuLine line) => switch (line) {
    MenuActionLine(:final action) => _RowText(
      action.label,
      value: switch (action.kind) {
        MenuKind.album || MenuKind.artist => action.short,
        _ => action.value,
      },
      opens: action.hostedIn(panel: true) && !_asksOnly(action),
      checked: action.checked && !action.stays,
      switched: action.switched,
    ),
    MenuPageLine(:final page) => _RowText(
      _pageTitle(context, page),
      opens: true,
    ),
  };

  /// Asks in its own place, so nothing opens beside it.
  static bool _asksOnly(ContextMenuAction action) =>
      action.destructive || action.kind == MenuKind.asks;

  final String label;
  final String? value;
  final bool opens;
  final bool checked;
  final bool? switched;
}

/// The contents of a panel: what stands over the list, then the list, which
/// scrolls where the window is short.
class _PointerList extends StatefulWidget {
  const _PointerList({
    this.header,
    this.strong,
    this.buttons = const [],
    required this.groups,
    this.asking,
    this.question,
  });

  final Widget? header;
  final ContextMenuAction? strong;
  final List<ContextMenuAction> buttons;
  final List<List<MenuLine>> groups;

  /// The label of the row whose [question] takes its place.
  final String? asking;
  final SheetQuestionPage? question;

  static const inset = 8.0;

  @override
  State<_PointerList> createState() => _PointerListState();
}

class _PointerListState extends State<_PointerList> {
  final _scroll = ScrollController();
  late final _slots = <(int, int), GlobalKey>{};

  @override
  void dispose() {
    _scroll.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final scope = _PanelScope.of(context);
    final motion = _pointerMotion(context);
    final strong = widget.strong;
    const inset = _PointerList.inset;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) scope.items.settle();
    });
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: inset),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (widget.header case final header?)
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: inset),
              child: header,
            ),
          Flexible(
            child: SingleChildScrollView(
              controller: _scroll,
              padding: const EdgeInsets.symmetric(horizontal: inset),
              child: Stack(
                key: scope.items.area,
                children: [
                  _Highlight(items: scope.items),
                  Column(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      if (strong != null || widget.buttons.isNotEmpty)
                        _PointerButtons(
                          strong: strong,
                          buttons: widget.buttons,
                        ),
                      for (final (index, group) in widget.groups.indexed) ...[
                        if (index > 0) const _GroupLine(),
                        for (final (row, line) in group.indexed)
                          _line(line, motion, (index, row)),
                      ],
                    ],
                  ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _line(MenuLine line, AppMotionSpec motion, (int, int) slot) {
    // Only a hosted action can grow into a question. Keep its focus when
    // a motion change adds or removes AnimatedSize around it.
    if (line is! MenuActionLine || !line.action.hostedIn(panel: true)) {
      return _PointerRow(line: line);
    }
    final question = widget.question;
    final child = KeyedSubtree(
      key: _slots.putIfAbsent(slot, GlobalKey.new),
      child: question != null && line.action.label == widget.asking
          ? _QuestionInPlace(icon: line.action.icon, question: question)
          : _PointerRow(line: line),
    );
    // Without a duration it would end inside its layout.
    if (motion.duration == Duration.zero) return child;
    return AnimatedSize(
      alignment: Alignment.topCenter,
      duration: motion.duration,
      curve: motion.curve,
      child: child,
    );
  }
}

class _GroupLine extends StatelessWidget {
  const _GroupLine();

  @override
  Widget build(BuildContext context) => Divider(
    height: 9,
    thickness: 1,
    indent: 12,
    endIndent: 12,
    color: Theme.of(context).colorScheme.outlineVariant,
  );
}

/// The one highlight of a panel, which goes from row to row with the pointer
/// and the keys alike.
class _Highlight extends StatefulWidget {
  const _Highlight({required this.items});

  final _PanelItems items;

  @override
  State<_Highlight> createState() => _HighlightState();
}

class _HighlightState extends State<_Highlight> {
  Rect? _last;

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: widget.items,
    builder: (context, _) {
      final scheme = Theme.of(context).colorScheme;
      final mark = widget.items.mark;
      // It fades in where it is, and only then travels.
      final travels = mark != null && _last != null;
      final rect = mark ?? _last ?? Rect.zero;
      _last = mark;
      final move = _pointerMotion(context);
      final fade = move.duration == Duration.zero
          ? _still
          : AppMotion.effectsFast(context, _still);
      final color = widget.items.markRemoves
          ? scheme.error.withValues(alpha: 0.14)
          : scheme.onSurface.withValues(alpha: 0.1);
      // A moving highlight need not lay out the panel on each frame.
      return Positioned.fill(
        child: IgnorePointer(
          child: RepaintBoundary(
            child: AnimatedOpacity(
              opacity: mark == null ? 0 : 1,
              duration: fade.duration,
              curve: fade.curve,
              child: TweenAnimationBuilder<Color?>(
                tween: ColorTween(end: color),
                duration: fade.duration,
                builder: (_, fill, _) => TweenAnimationBuilder<Rect?>(
                  tween: RectTween(end: rect),
                  duration: travels ? move.duration : Duration.zero,
                  curve: move.curve,
                  builder: (_, bounds, _) => CustomPaint(
                    key: const ValueKey('song-menu-highlight'),
                    painter: _HighlightPainter(bounds!, fill!),
                  ),
                ),
              ),
            ),
          ),
        ),
      );
    },
  );
}

class _HighlightPainter extends CustomPainter {
  const _HighlightPainter(this.rect, this.color);

  final Rect rect;
  final Color color;

  @override
  void paint(Canvas canvas, Size size) => canvas.drawRRect(
    RRect.fromRectAndRadius(rect, const Radius.circular(_PointerRow.radius)),
    Paint()..color = color,
  );

  @override
  bool shouldRepaint(_HighlightPainter oldDelegate) =>
      rect != oldDelegate.rect || color != oldDelegate.color;
}

/// One row: what it does, and at its end what it is set to, a check, or the
/// arrow to its page.
class _PointerRow extends StatelessWidget {
  const _PointerRow({required this.line});

  final MenuLine line;

  static const radius = 10.0;
  static const _side = 12.0;
  static const _icon = 20.0;
  static const _gap = 12.0;

  /// All of a row but its words.
  static const chrome = 2 * _side + _icon + _gap;

  /// The most a value takes of the row.
  static const valueRoom = 132.0;

  static TextStyle? labelStyle(ThemeData theme) =>
      theme.textTheme.labelLarge?.copyWith(letterSpacing: 0);

  @override
  Widget build(BuildContext context) {
    final scope = _PanelScope.of(context);
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final text = _RowText.of(context, line);
    final (icon, live, removes) = switch (line) {
      MenuActionLine(:final action) => (
        action.icon,
        action.onSelected != null,
        action.destructive,
      ),
      MenuPageLine(:final page) => (_pageIcon(page), true, false),
    };
    final color = removes ? scheme.error : scheme.onSurface;
    final quiet = removes ? scheme.error : scheme.onSurfaceVariant;
    final menu = scope.menu;
    final (run, open) = switch (line) {
      MenuActionLine(:final action) => (
        (_PanelItemState item) => menu._run(scope.items, item, action),
        // Only its own page may open under a passing pointer; the keys open
        // both.
        null,
      ),
      MenuPageLine(:final page) => (
        (_PanelItemState item) => menu._openPart(item, page),
        (_PanelItemState item, bool byKey) =>
            menu._openPart(item, page, byKey: byKey),
      ),
    };
    return _PanelItem(
      key: ValueKey(switch (line) {
        MenuActionLine(:final action) => 'song-menu-row-${action.label}',
        MenuPageLine(:final page) => 'song-menu-${page.name}',
      }),
      label: text.label,
      value: text.value,
      onRun: live ? run : null,
      onOpen: open,
      marks: true,
      removes: removes,
      toggled: switch (line) {
        MenuActionLine(:final action) when action.stays => action.checked,
        MenuActionLine(:final action) => action.switched,
        _ => null,
      },
      shape: (_) =>
          RoundedRectangleBorder(borderRadius: BorderRadius.circular(radius)),
      builder: (context, _) => Opacity(
        opacity: live ? 1 : 0.38,
        child: ConstrainedBox(
          constraints: const BoxConstraints(
            minHeight: materialPointerMenuRowHeight,
          ),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: _side),
            child: Row(
              children: [
                AppIcon(icon, size: _icon, color: quiet),
                const SizedBox(width: _gap),
                Expanded(
                  child: Text(
                    text.label,
                    style: labelStyle(theme)?.copyWith(color: color),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
                if (text.value case final value? when value.isNotEmpty) ...[
                  const SizedBox(width: 16),
                  ConstrainedBox(
                    constraints: const BoxConstraints(maxWidth: valueRoom),
                    child: MenuChangingText(
                      value,
                      style: theme.textTheme.bodySmall!.copyWith(color: quiet),
                    ),
                  ),
                ],
                if (text.switched case final switched?) ...[
                  const SizedBox(width: 12),
                  // The row turns it.
                  ExcludeSemantics(
                    child: IgnorePointer(
                      child: SizedBox(
                        height: 22,
                        child: FittedBox(
                          child: AppSwitch(value: switched, onChanged: (_) {}),
                        ),
                      ),
                    ),
                  ),
                ],
                if (text.opens || text.checked) ...[
                  const SizedBox(width: 8),
                  AppIcon(
                    text.checked ? Icons.check : Icons.chevron_right_rounded,
                    size: 18,
                    color: quiet,
                  ),
                ],
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// The small labelled buttons under a computer menu's header, the strong one
/// first and in the cover's colours.
class _PointerButtons extends StatelessWidget {
  const _PointerButtons({required this.strong, required this.buttons});

  final ContextMenuAction? strong;
  final List<ContextMenuAction> buttons;

  static const _gap = 2.0;
  static const _side = 4.0;

  @override
  Widget build(BuildContext context) {
    final scope = _PanelScope.of(context);
    final theme = Theme.of(context);
    final style = theme.textTheme.labelSmall!.copyWith(
      fontWeight: FontWeight.w600,
      letterSpacing: 0,
    );
    final all = [?strong, ...buttons];
    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: LayoutBuilder(
        builder: (context, constraints) {
          final share = strong == null ? 0.0 : 0.5;
          final each =
              (constraints.maxWidth - _gap * (all.length - 1)) /
              (all.length + share);
          final lines = menuLabelLines(context, style, [
            for (final action in all) menuButtonLabel(context, action),
          ], each - 2 * _side);
          final line =
              MediaQuery.textScalerOf(context).scale(style.fontSize ?? 11) *
              (style.height ?? 1.45);
          return SizedBox(
            height: math.max(54, 20 + 4 + lines * line + 2 * 8),
            child: Row(
              children: [
                for (final (index, action) in all.indexed) ...[
                  if (index > 0) const SizedBox(width: _gap),
                  Expanded(
                    flex: identical(action, strong) ? 3 : 2,
                    child: _button(
                      context,
                      scope,
                      action,
                      style,
                      first: index == 0,
                      last: index == all.length - 1,
                    ),
                  ),
                ],
              ],
            ),
          );
        },
      ),
    );
  }

  Widget _button(
    BuildContext context,
    _PanelScope scope,
    ContextMenuAction action,
    TextStyle style, {
    required bool first,
    required bool last,
  }) {
    final scheme = Theme.of(context).colorScheme;
    final main = action.kind!.strong;
    final foreground = main ? scheme.onPrimary : scheme.onSurface;
    final fill = main
        ? scheme.primary
        : scheme.onSurface.withValues(alpha: 0.07);
    final loved = action.kind == MenuKind.love && action.checked;
    const outer = Radius.circular(16);
    const inner = Radius.circular(5);
    final live = action.onSelected != null;
    return Tooltip(
      message: action.label,
      excludeFromSemantics: true,
      child: Opacity(
        // One that shows its own work is busy, not out of reach.
        opacity: live || action.progress != null ? 1 : 0.38,
        child: _PanelItem(
          key: ValueKey('song-menu-${action.kind!.name}'),
          label: action.label,
          toggled: action.stays ? action.checked : null,
          onRun: live
              ? (item) => scope.menu._run(scope.items, item, action)
              : null,
          gives: true,
          shape: (lit) => RoundedRectangleBorder(
            borderRadius: lit
                ? BorderRadius.circular(18)
                : BorderRadiusDirectional.horizontal(
                    start: first ? outer : inner,
                    end: last ? outer : inner,
                  ),
          ),
          fill: (lit) => !lit
              ? fill
              : main
              ? Color.alphaBlend(scheme.onPrimary.withValues(alpha: 0.12), fill)
              : scheme.onSurface.withValues(alpha: 0.16),
          builder: (context, _) => Stack(
            fit: StackFit.expand,
            children: [
              if (action.progress case final progress?)
                MenuFill(progress: progress, color: foreground),
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: _side),
                child: Column(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    MenuPopIcon(
                      icon: action.icon,
                      size: 20,
                      color: loved ? scheme.error : foreground,
                    ),
                    const SizedBox(height: 4),
                    MenuChangingText(
                      menuButtonLabel(context, action),
                      style: style.copyWith(color: foreground),
                      maxLines: 2,
                      textAlign: TextAlign.center,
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
}

/// A question in the place of the row that asked it.
class _QuestionInPlace extends StatefulWidget {
  const _QuestionInPlace({required this.icon, required this.question});

  final IconData icon;
  final SheetQuestionPage question;

  @override
  State<_QuestionInPlace> createState() => _QuestionInPlaceState();
}

class _QuestionInPlaceState extends State<_QuestionInPlace> {
  final _no = GlobalKey<_PanelItemState>();

  @override
  void initState() {
    super.initState();
    // The keys land on the answer that changes nothing.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      final no = _no.currentState;
      if (mounted && no != null) no._scope?.items.heat(no);
    });
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final scope = _PanelScope.of(context);
    final question = widget.question;
    final color = question.removes ? scheme.error : scheme.primary;
    Widget answer(
      String label, {
      Key? key,
      required VoidCallback onRun,
      required Color fill,
      required Color text,
    }) => Expanded(
      child: _PanelItem(
        key: key,
        label: label,
        onRun: (_) => onRun(),
        gives: true,
        shape: (lit) => RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(lit ? 18 : 12),
        ),
        fill: (lit) =>
            lit ? Color.alphaBlend(text.withValues(alpha: 0.12), fill) : fill,
        builder: (context, _) => ConstrainedBox(
          constraints: const BoxConstraints(
            minHeight: materialPointerMenuRowHeight,
          ),
          child: Center(
            heightFactor: 1,
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 6),
              child: Text(
                label,
                textAlign: TextAlign.center,
                style: theme.textTheme.labelLarge?.copyWith(color: text),
              ),
            ),
          ),
        ),
      ),
    );

    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Semantics(
          liveRegion: true,
          child: Container(
            constraints: const BoxConstraints(
              minHeight: materialPointerMenuRowHeight,
            ),
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 7),
            decoration: BoxDecoration(
              color: color.withValues(alpha: 0.14),
              borderRadius: BorderRadius.circular(_PointerRow.radius),
            ),
            child: Row(
              children: [
                AppIcon(widget.icon, size: 20, color: color),
                const SizedBox(width: 12),
                Expanded(
                  child: Text(
                    question.title,
                    style: _PointerRow.labelStyle(
                      theme,
                    )?.copyWith(color: color, fontWeight: FontWeight.w600),
                  ),
                ),
              ],
            ),
          ),
        ),
        if (question.content case final content?)
          Padding(
            padding: const EdgeInsets.fromLTRB(12, 8, 12, 0),
            child: DefaultTextStyle.merge(
              style: theme.textTheme.bodySmall?.copyWith(
                color: scheme.onSurfaceVariant,
              ),
              child: content,
            ),
          ),
        Padding(
          padding: const EdgeInsets.fromLTRB(2, 10, 2, 2),
          child: Row(
            spacing: 6,
            children: [
              answer(
                question.cancelLabel,
                key: _no,
                onRun: scope.menu._pages.back,
                fill: scheme.onSurface.withValues(alpha: 0.08),
                text: scheme.onSurface,
              ),
              answer(
                question.confirmLabel,
                onRun: () => Navigator.pop(context, true),
                fill: question.removes ? scheme.errorContainer : scheme.primary,
                text: question.removes
                    ? scheme.onErrorContainer
                    : scheme.onPrimary,
              ),
            ],
          ),
        ),
      ],
    );
  }
}

/// The panel beside the menu grows out of the row it belongs to, and fades
/// where it stands.
class _SideEntrance extends StatefulWidget {
  const _SideEntrance({
    super.key,
    required this.leaving,
    required this.onGone,
    required this.child,
  });

  final bool leaving;
  final VoidCallback onGone;
  final Widget child;

  @override
  State<_SideEntrance> createState() => _SideEntranceState();
}

class _SideEntranceState extends State<_SideEntrance>
    with SingleTickerProviderStateMixin {
  late final _shown = AnimationController(vsync: this)
    ..addStatusListener((status) {
      if (status != AnimationStatus.dismissed || !widget.leaving) return;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted && widget.leaving) widget.onGone();
      });
    });
  AppMotionSpec? _grow;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final opening = _grow == null;
    final grow = _grow = _pointerMotion(context);
    _shown
      ..duration = grow.duration
      ..reverseDuration = grow.duration == Duration.zero
          ? Duration.zero
          : MotionPace.duration(const Duration(milliseconds: 100));
    if (opening) {
      _shown.forward();
    } else if (grow.duration == Duration.zero) {
      _shown.value = widget.leaving ? 0 : 1;
    }
  }

  @override
  void didUpdateWidget(_SideEntrance oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (!widget.leaving || oldWidget.leaving) return;
    _shown.reverse();
  }

  @override
  void dispose() {
    _shown.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => IgnorePointer(
    ignoring: widget.leaving,
    child: ExcludeSemantics(
      excluding: widget.leaving,
      child: AnimatedBuilder(
        animation: _shown,
        builder: (context, child) {
          final t = _shown.value;
          return Opacity(
            opacity: widget.leaving ? t : (t / 0.4).clamp(0.0, 1.0),
            child: Transform.scale(
              scale: widget.leaving
                  ? 1
                  : 0.94 + 0.06 * _grow!.curve.transform(t),
              alignment: AlignmentDirectional.topStart.resolve(
                Directionality.of(context),
              ),
              child: child,
            ),
          );
        },
        child: widget.child,
      ),
    ),
  );
}

enum _Panel { menu, side }

/// The way a menu hangs from its point, chosen as it opens, so that a
/// question that makes it taller does not turn it round.
class _PanelPlace {
  bool? above;
  bool? fromEnd;
}

/// The menu at the pointer, as a computer's own: below it, above it where
/// only that fits, else moved up; and its panel on the side with room, level
/// with its row.
class _PanelsLayout extends MultiChildLayoutDelegate {
  _PanelsLayout({
    required this.point,
    required this.aboveEnd,
    required this.top,
    required this.rtl,
    required this.sideTop,
    required this.place,
  });

  final Offset point;
  final bool aboveEnd;
  final double top;
  final bool rtl;
  final double sideTop;
  final _PanelPlace place;

  static const _edge = 8.0;

  /// How far the panel lies over the menu's edge.
  static const _over = 6.0;

  @override
  void performLayout(Size size) {
    final first = top + _edge;
    final room = BoxConstraints(
      maxWidth: math.max(0, size.width - 2 * _edge),
      maxHeight: math.max(0, size.height - first - _edge),
    );
    final menu = layoutChild(_Panel.menu, room);
    final lastX = math.max(_edge, size.width - _edge - menu.width);
    final lastY = math.max(first, size.height - _edge - menu.height);
    final fromEnd = place.fromEnd ??=
        aboveEnd || (rtl ? point.dx - menu.width >= _edge : point.dx > lastX);
    final above = place.above ??=
        (aboveEnd || point.dy > lastY) && point.dy - menu.height >= first;
    final at = Offset(
      (fromEnd ? point.dx - menu.width : point.dx).clamp(_edge, lastX),
      (above ? point.dy - menu.height : point.dy).clamp(first, lastY),
    );
    positionChild(_Panel.menu, at);
    if (!hasChild(_Panel.side)) return;
    final side = layoutChild(_Panel.side, room);
    final right = at.dx + menu.width - _over;
    final left = at.dx + _over - side.width;
    final fitsRight = right + side.width <= size.width - _edge;
    final fitsLeft = left >= _edge;
    final x = (rtl ? fitsLeft || !fitsRight : !fitsRight && fitsLeft)
        ? left
        : right;
    final lastSideX = math.max(_edge, size.width - _edge - side.width);
    positionChild(
      _Panel.side,
      Offset(
        x.clamp(_edge, lastSideX),
        (at.dy + sideTop - _PointerList.inset).clamp(
          first,
          math.max(first, size.height - _edge - side.height),
        ),
      ),
    );
  }

  @override
  bool shouldRelayout(_PanelsLayout oldDelegate) =>
      point != oldDelegate.point ||
      aboveEnd != oldDelegate.aboveEnd ||
      top != oldDelegate.top ||
      rtl != oldDelegate.rtl ||
      sideTop != oldDelegate.sideTop ||
      place != oldDelegate.place;
}
