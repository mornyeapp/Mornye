part of 'song_menu_sheet.dart';

/// Shows [menu] on a television in the Material style: a panel over the
/// right side of the picture. What a row asks opens over the page once the
/// panel has left.
Future<bool> _showTvMenu(
  BuildContext context,
  SongMenu Function(BuildContext context, WidgetRef ref) menu,
) async {
  final navigator = Navigator.of(context, rootNavigator: true);
  final themes = InheritedTheme.capture(from: context, to: navigator.context);
  final tone =
      TvRoom.maybeToneOf(context)?.value ??
      TvTone.plain(Theme.of(context).colorScheme);
  final changed = ValueNotifier(false);
  final chosen = await navigator.push(
    _TvMenuRoute(
      motion: tvMove(context),
      dark: Theme.brightnessOf(context) == Brightness.dark,
      barrierLabel: MaterialLocalizations.of(context).modalBarrierDismissLabel,
      child: themes.wrap(
        _TvMenuPanel(menu: menu, color: tone.rail, changed: changed),
      ),
    ),
  );
  final any = changed.value || chosen != null;
  changed.dispose();
  chosen?.run();
  return any;
}

class _TvMenuRoute extends PopupRoute<_Chosen> {
  _TvMenuRoute({
    required this.motion,
    required this.dark,
    required this.barrierLabel,
    required this.child,
  });

  final AppMotionSpec motion;
  final bool dark;
  final Widget child;

  @override
  final String barrierLabel;

  @override
  bool get barrierDismissible => true;

  @override
  Color get barrierColor => Colors.black.withValues(alpha: dark ? 0.55 : 0.3);

  @override
  Duration get transitionDuration => motion.duration;

  @override
  Duration get reverseTransitionDuration => motion.duration * 0.6;

  @override
  Widget buildPage(
    BuildContext context,
    Animation<double> animation,
    Animation<double> secondaryAnimation,
  ) => Align(alignment: Alignment.centerRight, child: child);

  @override
  Widget buildTransitions(
    BuildContext context,
    Animation<double> animation,
    Animation<double> secondaryAnimation,
    Widget child,
  ) => AnimatedBuilder(
    animation: animation,
    child: child,
    builder: (context, child) {
      final t = animation.status == AnimationStatus.reverse
          ? Curves.easeOutCubic.flipped.transform(animation.value)
          : motion.curve.transform(animation.value);
      return Transform.translate(
        offset: Offset(_TvMenuPanel.width * (1 - t), 0),
        child: child,
      );
    },
  );
}

/// A line of the panel: an action, or the page that holds several.
typedef _TvMenuLine = ({ContextMenuAction? action, MenuSpot? page});

class _TvMenuPanel extends ConsumerStatefulWidget {
  const _TvMenuPanel({
    required this.menu,
    required this.color,
    required this.changed,
  });

  static const width = 352.0;

  final SongMenu Function(BuildContext context, WidgetRef ref) menu;
  final Color color;

  /// Set by a row that ran with the panel still open.
  final ValueNotifier<bool> changed;

  @override
  ConsumerState<_TvMenuPanel> createState() => _TvMenuPanelState();
}

class _TvMenuPanelState extends ConsumerState<_TvMenuPanel> {
  /// The page of the menu that is open, null for the menu itself.
  MenuSpot? _page;

  /// The page it came back from, which the remote then stands on.
  MenuSpot? _left;
  bool _leaving = false;

  static List<_TvMenuLine> _linesOf(SongMenu menu, MenuSpot? page) {
    final pages = MenuLayout.of(menu.groups, flat: menu.flat).pages;
    if (page != null) {
      return [
        for (final action in pages[page] ?? const <ContextMenuAction>[])
          (action: action, page: null),
      ];
    }
    final paged = {
      for (final MapEntry(:key, :value) in pages.entries)
        for (final action in value) action: key,
    };
    final opened = <MenuSpot>{};
    final removals = <_TvMenuLine>[];
    final lines = <_TvMenuLine>[];
    for (final action in menu.groups.expand((group) => group)) {
      final page = paged[action];
      if (action.destructive) {
        removals.add((action: action, page: null));
      } else if (page == null) {
        lines.add((action: action, page: null));
      } else if (opened.add(page)) {
        lines.add((action: null, page: page));
      }
    }
    return [...lines, ...removals];
  }

  Future<void> _open(_TvMenuLine line) async {
    if (_leaving) return;
    if (line.page case final page?) return setState(() => _page = page);
    final action = line.action!;
    final onSelected = action.onSelected;
    if (onSelected == null) return;
    if (action.stays) {
      widget.changed.value = true;
      return onSelected();
    }
    _leaving = true;
    if (action.switched != null) {
      widget.changed.value = true;
      onSelected();
      // The switch is seen turning before the panel leaves.
      await Future<void>.delayed(const Duration(milliseconds: 360));
      if (mounted) Navigator.pop(context);
      return;
    }
    Navigator.pop(context, _Chosen(onSelected));
  }

  void _toMenu() => setState(() {
    _left = _page;
    _page = null;
  });

  KeyEventResult _onKey(FocusNode node, KeyEvent event) {
    if (event is! KeyDownEvent ||
        event.logicalKey != LogicalKeyboardKey.arrowLeft) {
      return KeyEventResult.ignored;
    }
    if (_page != null) {
      _toMenu();
    } else if (!_leaving) {
      _leaving = true;
      Navigator.pop(context);
    }
    return KeyEventResult.handled;
  }

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final ink = TvInk.of(context);
    final menu = widget.menu(context, ref);
    final subject = menu.subject;
    final lines = _linesOf(menu, _page);
    final actions = [for (final line in lines) ?line.action];
    final icons = menuIconsDiffer(actions) || actions.length < lines.length;
    final checked = lines.indexWhere(
      (line) => _page == null && _left != null
          ? line.page == _left
          : line.action?.checked ?? false,
    );
    final pictured =
        subject != null &&
        ((subject.art ?? '').isNotEmpty ||
            subject.arts.isNotEmpty ||
            (subject.songFile ?? '').isNotEmpty ||
            subject.picture != null ||
            subject.icon != null);
    final title = switch (_page) {
      final page? => _pageTitle(context, page),
      null => subject?.title ?? '',
    };
    final subtitle = _page != null ? subject?.title : subject?.subtitle;
    return PopScope(
      canPop: _page == null,
      onPopInvokedWithResult: (popped, _) {
        if (!popped) _toMenu();
      },
      child: Focus(
        canRequestFocus: false,
        skipTraversal: true,
        onKeyEvent: _onKey,
        child: SizedBox(
          width: _TvMenuPanel.width,
          height: double.infinity,
          child: Material(
            color: widget.color,
            child: Semantics(
              scopesRoute: true,
              namesRoute: true,
              label: title.isEmpty ? l10n.updateMore : title,
              explicitChildNodes: true,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  SizedBox(height: title.isEmpty ? 27 : 40),
                  if (title.isNotEmpty)
                    Padding(
                      padding: const EdgeInsets.only(left: 34, right: 28),
                      child: ExcludeSemantics(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            if (pictured) ...[
                              TvPicture(
                                size: 80,
                                radius: 14,
                                round: subject.round,
                                child:
                                    subject.picture ??
                                    _Picture(
                                      art:
                                          subject.art ??
                                          subject.arts.firstOrNull,
                                      songFile: subject.songFile,
                                      icon: subject.icon,
                                    ),
                              ),
                              const SizedBox(height: 14),
                            ],
                            Text(
                              title,
                              maxLines: 2,
                              overflow: TextOverflow.ellipsis,
                              style: tvText(
                                context,
                                23,
                                height: 28,
                                weight: FontWeight.w700,
                              ),
                            ),
                            if (subtitle != null && subtitle.isNotEmpty)
                              Text(
                                subtitle,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: tvText(
                                  context,
                                  17,
                                  height: 23,
                                  color: ink.quiet,
                                ),
                              ),
                          ],
                        ),
                      ),
                    ),
                  SizedBox(height: title.isEmpty ? 0 : 14),
                  Expanded(
                    child: Padding(
                      padding: const EdgeInsets.only(left: 20, right: 28),
                      child: TvBelowEdge(
                        child: TvCells(
                          key: ValueKey(_page),
                          autofocus: true,
                          initial: math.max(0, checked),
                          count: lines.length,
                          extent: 51,
                          padding: const EdgeInsets.only(bottom: 27),
                          labelOf: (index) => _labelOf(context, lines[index]),
                          onOpen: (_, index) => unawaited(_open(lines[index])),
                          builder: (context, index, focused) => _TvMenuRow(
                            line: lines[index],
                            focused: focused,
                            icon: icons,
                          ),
                        ),
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }

  static String _labelOf(BuildContext context, _TvMenuLine line) {
    final action = line.action;
    if (action == null) return _pageTitle(context, line.page!);
    return [action.label, ?action.value].join(', ');
  }
}

class _TvMenuRow extends StatelessWidget {
  const _TvMenuRow({
    required this.line,
    required this.focused,
    required this.icon,
  });

  final _TvMenuLine line;
  final bool focused;

  /// Whether the rows of this menu carry icons.
  final bool icon;

  @override
  Widget build(BuildContext context) {
    final ink = TvInk.of(context);
    final action = line.action;
    final color = focused
        ? ink.onFocus
        : action?.destructive ?? false
        ? Theme.of(context).colorScheme.error
        : ink.on;
    final end = action == null
        ? AppIcon(Icons.chevron_right, size: 22, color: color)
        : action.switched != null
        ? ExcludeFocus(
            child: AppSwitch(value: action.switched!, onChanged: (_) {}),
          )
        : action.checked
        ? AppIcon(
            switch (action.way?.ascending) {
              null => Icons.check,
              true => Icons.arrow_upward,
              false => Icons.arrow_downward,
            },
            size: 22,
            color: color,
          )
        : null;
    return Opacity(
      opacity: action != null && action.onSelected == null ? 0.4 : 1,
      child: TvRowCell(
        focused: focused,
        titleSize: 19,
        color: color,
        leading: icon
            ? AppIcon(
                action?.icon ?? _pageIcon(line.page!),
                size: 24,
                color: color,
              )
            : null,
        title: action?.label ?? _pageTitle(context, line.page!),
        subtitle: action?.value ?? '',
        end: end,
      ),
    );
  }
}
