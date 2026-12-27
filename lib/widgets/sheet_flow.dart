part of 'sheet_pages.dart';

/// Steps that follow each other in one sheet, each with the way back to the
/// one before it. Started by a row of a menu, they are the next pages of that
/// menu; started elsewhere, they open one sheet of their own, a dialog on a
/// computer.
///
/// ```dart
/// SheetFlow.run(context, (flow) async {
///   final found = await flow.wait(search(), title: ..., label: ...);
///   if (found == null) return;
///   final pick = flow.step<Song>((_) => PickPage(found));
///   while (true) {
///     final song = await pick.ask();
///     if (song == null) return;
///     final fields = await flow.step<Fields>((_) => ReviewPage(song)).ask();
///     if (fields == null) continue; // Back: the list, as it was left.
///     await flow.work(write(song, fields), title: ..., label: ...);
///     return;
///   }
/// });
/// ```
///
/// A page gives its answer with [SheetFlow.answer] instead of
/// `Navigator.pop`. When the flow ends on one of its pages the sheet closes;
/// when the person went back to the menu, the menu stays.
///
/// Mornye and the TV have no pages: there each step is the sheet of its own
/// it always was ([step]'s `otherwise`).
class SheetFlow {
  SheetFlow._(this._context, this._pages, this._dialogSize, this._paged)
    : _under = _pages?._pages.length ?? 0;

  final BuildContext _context;
  final AppDialogSize _dialogSize;
  final bool _paged;

  /// How many pages of a menu lie under this flow.
  final int _under;
  SheetPagesController? _pages;
  bool _shown = false;
  bool _left = false;

  /// Work has begun and nothing says so yet.
  bool _quiet = false;

  /// Whether the person still has the sheet, or none has opened yet. Once it
  /// is false every step answers null at once.
  bool get isOpen => !_left && !(_pages?._closed ?? false);

  /// Runs [steps] and then closes their sheet. [dialogSize] is the width of
  /// their dialog on a computer.
  static Future<T> run<T>(
    BuildContext context,
    Future<T> Function(SheetFlow flow) steps, {
    AppDialogSize dialogSize = AppDialogSize.medium,
  }) async {
    final awaiting = SheetPagesController._awaiting;
    final menu = awaiting == null || awaiting._closed ? null : awaiting;
    if (menu != null) SheetPagesController._awaiting = null;
    final flow = SheetFlow._(
      context,
      menu,
      dialogSize,
      menu != null || materialRefreshedLayout(context),
    );
    menu
      ?.._flow = flow
      .._arrived();
    try {
      return await steps(flow);
    } finally {
      flow._end();
    }
  }

  /// Answers the page [context] is in with [value]. The sheet stays for the
  /// step that follows; one without steps closes with the value.
  static void answer(BuildContext context, [Object? value]) {
    final scope = context.getInheritedWidgetOfExactType<SheetPageScope>();
    final page = scope?._page;
    if (page != null && scope!.pages._answer(page, value)) return;
    Navigator.pop(context, value);
  }

  /// Asks [builder] over the page [context] is in, which returns with the
  /// answer. Anywhere else, and where there are no pages, it is a sheet of
  /// its own, or what [otherwise] opens. The answer comes through [answer].
  static Future<T?> choose<T>(
    BuildContext context,
    WidgetBuilder builder, {
    Future<T?> Function()? otherwise,
  }) {
    final pages = context
        .getInheritedWidgetOfExactType<SheetPageScope>()
        ?.pages;
    if (pages == null || pages._closed) {
      return otherwise?.call() ??
          showAppModalBottomSheet<T>(
            context: context,
            useRootNavigator: true,
            isScrollControlled: true,
            builder: builder,
          );
    }
    final page = _SheetPage(
      builder,
      result: Completer<Object?>(),
      kind: _PageKind.choice,
    );
    pages._push(page);
    return page.result!.future.then((value) => value as T?);
  }

  /// A page of this flow, shown by [SheetStep.ask]. [otherwise] opens it as
  /// a sheet of its own where there are no pages.
  SheetStep<T> step<T>(
    WidgetBuilder builder, {
    Future<T?> Function()? otherwise,
  }) => SheetStep._(this, builder, otherwise);

  /// Waits for [lookup] and says [label] once it takes longer than a moment.
  /// Null when the person went back or closed the sheet meanwhile; the page
  /// before it is on show again then.
  Future<T?> wait<T>(
    Future<T> lookup, {
    required String title,
    String? subtitle,
    required String label,
  }) async {
    if (!isOpen) {
      lookup.ignore();
      return null;
    }
    if (!_paged) return _told(lookup, label);
    final gone = Object();
    final page = _SheetPage(
      (_) => SheetWaitPage(title: title, subtitle: subtitle, label: label),
      result: Completer<Object?>(),
      kind: _PageKind.wait,
    );
    final result = await _during<Object?>(
      page,
      Future.any<Object?>([lookup, page.result!.future.then((_) => gone)]),
    );
    if (identical(result, gone)) {
      lookup.ignore();
      return null;
    }
    return isOpen ? result as T : null;
  }

  /// As [wait], for something that is written: it goes on without the sheet
  /// and always gives its result. [progress] fills a bar.
  Future<T> work<T>(
    Future<T> write, {
    required String title,
    String? subtitle,
    required String label,
    ValueListenable<double?>? progress,
  }) {
    if (!isOpen) return write;
    if (!_paged) return _told(write, label);
    return _during(
      _SheetPage(
        (_) => SheetWaitPage(
          title: title,
          subtitle: subtitle,
          label: label,
          progress: progress,
          stays: true,
        ),
        result: Completer<Object?>(),
        kind: _PageKind.work,
      ),
      write,
    );
  }

  /// Shows [page] once [work] has taken a moment.
  Future<T> _during<T>(_SheetPage page, Future<T> work) async {
    _quiet = true;
    final timer = Timer(loadingMarkDelay, () {
      _quiet = false;
      if (isOpen) _show(page);
    });
    try {
      return await work;
    } finally {
      timer.cancel();
      _quiet = false;
    }
  }

  /// A message says it where there is no page for it.
  Future<T> _told<T>(Future<T> work, String label) async {
    final messenger = _context.mounted
        ? ScaffoldMessenger.maybeOf(_context)
        : null;
    messenger?.showSnackBar(SnackBar(content: Text(label)));
    try {
      return await work;
    } finally {
      if (messenger?.mounted ?? false) messenger!.hideCurrentSnackBar();
    }
  }

  void _show(_SheetPage page) {
    _shown = true;
    final pages = _pages;
    if (pages != null) return pages._push(page);
    if (!_context.mounted) {
      _left = true;
      return page.finish(null);
    }
    final own = _pages = SheetPagesController._of(page).._flow = this;
    unawaited(
      showAppModalBottomSheet<Object?>(
        context: _context,
        useRootNavigator: true,
        isScrollControlled: true,
        sizesItself: true,
        dialogSize: _dialogSize,
        builder: (_) => _FlowSheet(pages: own),
      ).then(own.close),
    );
  }

  void _end() {
    final pages = _pages;
    if (pages == null) return;
    if (identical(pages._flow, this)) pages._flow = null;
    if (pages._closed) return;
    // Back at the menu it started from, the person goes on there.
    if (!_shown || pages._pages.length > _under) pages._leave();
  }
}

/// One page of a [SheetFlow].
class SheetStep<T> {
  SheetStep._(this._flow, this._builder, this._otherwise);

  final SheetFlow _flow;
  final WidgetBuilder _builder;
  final Future<T?> Function()? _otherwise;
  _SheetPage? _page;

  /// Shows the page and completes with its answer, or null once the person
  /// went back from it or closed the sheet. Asked again while it still lies
  /// under the page on show, it returns as it was left.
  Future<T?> ask() async {
    if (!_flow.isOpen) return null;
    if (!_flow._paged) {
      if (!_flow._context.mounted) return null;
      final value =
          await (_otherwise?.call() ??
              showAppModalBottomSheet<T>(
                context: _flow._context,
                useRootNavigator: true,
                isScrollControlled: true,
                builder: _builder,
              ));
      // Closed is closed: there is no page to go back to.
      if (value == null) _flow._left = true;
      return value;
    }
    final answer = Completer<Object?>();
    final pages = _flow._pages;
    final page = _page;
    final at = page == null ? -1 : pages?._pages.indexOf(page) ?? -1;
    if (at >= 0) {
      page!.result = answer;
      pages!._backTo(at + 1);
    } else {
      _flow._show(
        _page = _SheetPage(_builder, result: answer, kind: _PageKind.step),
      );
    }
    return await answer.future as T?;
  }
}

/// The sheet of a flow that no menu started.
class _FlowSheet extends StatefulWidget {
  const _FlowSheet({required this.pages});

  final SheetPagesController pages;

  @override
  State<_FlowSheet> createState() => _FlowSheetState();
}

class _FlowSheetState extends State<_FlowSheet> {
  @override
  void dispose() {
    widget.pages.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => SheetPages(controller: widget.pages);
}

/// Says that work goes on, in the place of the page that shows its result.
class SheetWaitPage extends StatelessWidget {
  const SheetWaitPage({
    super.key,
    required this.title,
    this.subtitle,
    required this.label,
    this.progress,
    this.stays = false,
  });

  final String title;
  final String? subtitle;
  final String label;
  final ValueListenable<double?>? progress;

  /// Whether the work goes on without the sheet, so there is no way back.
  final bool stays;

  @override
  Widget build(BuildContext context) {
    final tokens = context.tokens;
    final theme = Theme.of(context);
    final progress = this.progress;
    final body = Padding(
      padding: EdgeInsets.fromLTRB(
        tokens.gapXl,
        tokens.gapLg,
        tokens.gapXl,
        tokens.gapXl * 2,
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (progress == null)
            const AppLoadingIndicator(size: 48)
          else
            ValueListenableBuilder<double?>(
              valueListenable: progress,
              builder: (_, value, _) => LinearProgressIndicator(value: value),
            ),
          SizedBox(height: tokens.gapLg),
          Semantics(
            liveRegion: true,
            child: Text(
              label,
              textAlign: TextAlign.center,
              style: theme.textTheme.bodyLarge?.copyWith(
                color: theme.colorScheme.onSurfaceVariant,
              ),
            ),
          ),
        ],
      ),
    );
    if (SheetPageScope.innerOf(context) == null) {
      return AppBottomSheet(title: title, subtitle: subtitle, child: body);
    }
    return SafeArea(
      top: false,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          const AppSheetHandle(),
          SheetPageHeader(title: title, subtitle: subtitle, goesBack: !stays),
          Flexible(child: SingleChildScrollView(child: body)),
        ],
      ),
    );
  }
}
