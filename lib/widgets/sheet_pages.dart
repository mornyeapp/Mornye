import 'dart:async';

import 'package:flutter/foundation.dart'
    show ValueListenable, precisionErrorTolerance;
import 'package:flutter/gestures.dart' show GestureBinding;
import 'package:flutter/rendering.dart';
import 'package:flutter/scheduler.dart' show SchedulerPhase;
import 'package:material_ui/material_ui.dart';
import 'package:mornye/l10n/l10n.dart';
import 'package:mornye/theme/app_motion.dart';
import 'package:mornye/theme/app_tokens.dart';
import 'package:mornye/theme/material_motion.dart';
import 'package:mornye/utils/desktop_platform.dart';
import 'package:mornye/widgets/app_alert_dialog.dart';
import 'package:mornye/widgets/app_bottom_sheet.dart';
import 'package:mornye/widgets/app_icon.dart';
import 'package:mornye/widgets/app_loading_indicator.dart';
import 'package:mornye/widgets/loaded_sliver_fade_in.dart'
    show loadingMarkDelay;
import 'package:mornye/widgets/settings_group.dart';

part 'sheet_flow.dart';

const _still = AppMotionSpec(Duration.zero, Curves.linear);

/// What holds the pages of a menu: a sheet from a phone's foot, a card beside
/// a tablet's row, a panel beside a computer's menu, or a computer's dialog
/// for steps that no menu holds.
enum SheetPageForm { sheet, card, panel, dialog }

/// Tells a page what holds it: the handle, the drag and the large header are
/// a sheet's.
class SheetPageFrame extends InheritedWidget {
  const SheetPageFrame({super.key, required this.form, required super.child});

  final SheetPageForm form;

  static SheetPageForm of(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<SheetPageFrame>()?.form ??
      SheetPageForm.sheet;

  @override
  bool updateShouldNotify(SheetPageFrame oldWidget) => form != oldWidget.form;
}

/// Whether a sheet takes a phone's form: on a phone, and as a page of a
/// menu, which is as narrow wherever it is.
bool phoneSheetLayout(BuildContext context) =>
    materialPhoneLayout(context) ||
    SheetPageFrame.of(context) == SheetPageForm.panel;

/// One page of a [SheetPages] sheet.
class _SheetPage {
  _SheetPage(
    this.builder, {
    this.result,
    this.question,
    this.kind = _PageKind.sheet,
  });

  final WidgetBuilder builder;

  /// Set for a page another part of the app opened as a sheet of its own:
  /// it hears what that sheet would have closed with. A step that is asked
  /// again gets a new one.
  Completer<Object?>? result;

  /// Set for a yes or no question; a computer's menu asks it itself.
  final SheetQuestionPage? question;

  final _PageKind kind;

  /// See [SheetPageScope.stepsBack] and [SheetPageScope.leaves].
  bool Function()? stepsBack;
  Future<bool> Function()? leaves;

  /// Whether its place is only held until the next page comes.
  bool get passing => kind == _PageKind.wait || kind == _PageKind.work;

  /// Whether there is a way back from it to the page before.
  bool get goesBack => kind != _PageKind.work && kind != _PageKind.end;

  final key = GlobalKey();

  void finish(Object? value) {
    final result = this.result;
    if (result != null && !result.isCompleted) result.complete(value);
  }
}

/// What an answer, or the way back, does to a page.
enum _PageKind {
  /// Written as a sheet of its own: its answer closes the sheet.
  sheet,

  /// One of a [SheetFlow]: it stays until the flow shows the next.
  step,

  /// The last of a [SheetFlow]: what lies under it is done, so back closes.
  end,

  /// Asked by the page under it, which returns with the answer.
  choice,

  /// Says that something is looked up; back gives it up.
  wait,

  /// Says that something is written. It goes on, so back closes the sheet.
  work,
}

/// The pages of one open sheet, from the one it opened with to the one on
/// show. A menu's row that opens a sheet or asks a question gets it as the
/// next page of the menu's sheet instead of a second sheet over it.
class SheetPagesController extends ChangeNotifier {
  SheetPagesController(WidgetBuilder first, {this.asksInPlace = false})
    : _pages = [_SheetPage(first)];

  SheetPagesController._of(_SheetPage first)
    : asksInPlace = false,
      _pages = [first];

  /// Whether the menu shows a [question] itself, in the place of its row,
  /// so that it is no page of [SheetPages].
  final bool asksInPlace;

  /// Where the menu shows its cover on the screen, for a page that sends the
  /// song from there.
  Rect? Function()? coverRect;

  /// Told each time a page takes the song from the cover or brings it back.
  final coverGives = ValueNotifier(0);

  /// What the pages are shown in, for a flow that closes it at its end.
  ModalRoute<Object?>? route;

  final List<_SheetPage> _pages;
  _SheetPage? _leaving;
  bool _forward = true;
  bool _closed = false;

  /// Completes once the row that [host] runs has shown a page, or has taken
  /// this sheet for its steps.
  Completer<void>? _arrival;

  /// The flow whose steps are pages here now.
  SheetFlow? _flow;
  bool _asksToLeave = false;

  /// Whether a row or a step is on its way to its next page, so that a
  /// second tap does not start it again.
  bool get busy => identical(_awaiting, this) || (_flow?._quiet ?? false);

  _SheetPage? _pageAt(int depth) => _pages.elementAtOrNull(depth);

  /// How many pages lie under the one on show.
  int get depth => _pages.length - 1;

  /// Whether a page asks before it is left.
  bool get guarded => _pages.any((page) => page.leaves != null);

  /// The question the menu has to show itself now.
  SheetQuestionPage? get question => asksInPlace ? _pages.last.question : null;

  bool _inPlace(_SheetPage page) => asksInPlace && page.question != null;

  /// The pages from the one at [first] on that [SheetPages] shows.
  List<_SheetPage> _shownFrom(int first) => [
    for (final page in _pages.skip(first))
      if (!_inPlace(page)) page,
  ];

  /// How many pages stand beside a menu that keeps its first one on show.
  int get beside => _shownFrom(1).length;

  static SheetPagesController? _awaiting;

  /// Opens [builder] as the next page.
  void open(WidgetBuilder builder) => _push(_SheetPage(builder));

  void _push(_SheetPage page) {
    if (_closed) return page.finish(null);
    if (!_inPlace(page)) {
      final under = _pages.last;
      _leaving = _inPlace(under) ? null : under;
      _forward = true;
      if (under.passing) _pages.removeLast();
    }
    _pages.add(page);
    _arrived();
    notifyListeners();
  }

  void _arrived() {
    final arrival = _arrival;
    if (arrival != null && !arrival.isCompleted) arrival.complete();
  }

  /// Goes back one page; the first page has none before it. A page may keep
  /// the person first ([SheetPageScope.leaves]).
  void back() {
    final page = _pages.last;
    if (page.stepsBack?.call() ?? false) return;
    if (_flow?._quiet ?? false) return;
    if (!page.goesBack) return _leave();
    unawaited(
      _whenLeft([page], () {
        if (identical(_pages.last, page)) _backTo(_pages.length - 1);
      }),
    );
  }

  /// Closes the sheet for a person once every page lets them go: one under
  /// the page on show can hold changes too.
  void dismiss() {
    // Beside the question whether to leave is no to it.
    if (_asksToLeave) return back();
    unawaited(_whenLeft([..._pages.reversed], _leave));
  }

  /// Runs [then] once [pages] let the person go.
  Future<void> _whenLeft(List<_SheetPage> pages, VoidCallback then) async {
    final guards = [for (final page in pages) ?page.leaves];
    if (guards.isNotEmpty) {
      if (_asksToLeave) return;
      _asksToLeave = true;
      try {
        for (final leaves in guards) {
          if (!await leaves()) return;
        }
      } finally {
        _asksToLeave = false;
      }
    }
    if (!_closed) then();
  }

  /// Goes back to the first page at once, for a menu whose rows stay on show
  /// beside the pages they open.
  void backToFirst() => _backTo(1);

  void _backTo(int count) {
    if (count < 1 || _pages.length <= count || _closed) return;
    final gone = _pages.sublist(count);
    _pages.removeRange(count, _pages.length);
    final shown = gone.where((page) => !_inPlace(page)).lastOrNull;
    if (shown != null) {
      _leaving = shown;
      _forward = false;
    }
    for (final page in gone) {
      page.finish(null);
    }
    notifyListeners();
  }

  /// Gives [value] to the page's asker. False for a page that closes with
  /// its sheet.
  bool _answer(_SheetPage page, Object? value) {
    if (page.kind == _PageKind.sheet || page.passing) return false;
    if (_closed || !identical(_pages.last, page)) return true;
    page.finish(value);
    if (page.kind == _PageKind.choice) _backTo(_pages.length - 1);
    return true;
  }

  /// Closes what the pages are in.
  void _leave() {
    final route = this.route;
    if (_closed || route == null || !route.isActive) return;
    if (route.isCurrent) {
      route.navigator?.pop();
    } else {
      route.navigator?.removeRoute(route);
    }
  }

  /// Told by a page that now asks before it is left: at once when something
  /// is typed, since back may come right after it.
  void _guarded() {
    void tell([Duration? _]) {
      if (!_closed) notifyListeners();
    }

    final binding = WidgetsBinding.instance;
    binding.schedulerPhase == SchedulerPhase.persistentCallbacks
        ? binding.addPostFrameCallback(tell)
        : tell();
  }

  /// Runs [action], whose next sheet or question becomes a page here. True
  /// once it has, or once its steps go on here ([SheetFlow]); false when it
  /// ended, or took too long, without one.
  Future<bool> host(VoidCallback action) async {
    final arrival = _arrival = Completer<void>();
    _awaiting = this;
    try {
      // The menu's callbacks are typed void; most still hand back the work
      // they started, whose end says that no page will come.
      final Object? work = Function.apply(action, const []);
      if (!arrival.isCompleted) {
        await Future.any<Object?>([
          arrival.future,
          if (work is Future<Object?>)
            work
          else
            Future<void>.delayed(_patience),
        ]);
      }
      return arrival.isCompleted;
    } finally {
      if (identical(_arrival, arrival)) {
        _arrival = null;
        if (identical(_awaiting, this)) _awaiting = null;
      }
    }
  }

  /// How long a row that does not say when it is done may take to open its
  /// page before the menu closes behind it.
  static const _patience = Duration(milliseconds: 250);

  /// The page [builder] becomes when a menu waits for one, completing as its
  /// sheet would have; null when none does and the caller opens its own.
  static Future<T?>? takeOver<T>(WidgetBuilder builder) =>
      _take(_SheetPage(builder, result: Completer<Object?>()));

  /// As [takeOver], for a yes or no question.
  static Future<bool?>? takeQuestion(SheetQuestionPage question) => _take(
    _SheetPage(
      (_) => question,
      result: Completer<Object?>(),
      question: question,
    ),
  );

  static Future<T?>? _take<T>(_SheetPage page) {
    final pages = _awaiting;
    if (pages == null || pages._closed) return null;
    _awaiting = null;
    final result = page.result!;
    pages._push(page);
    return result.future.then((value) => value as T?);
  }

  /// The sheet closed with [value]. A page opened for another part of the
  /// app takes it; null then, else [value] for the sheet's own opener.
  Object? close(Object? value) {
    _closed = true;
    if (identical(_awaiting, this)) _awaiting = null;
    final page = _pages.last;
    for (final under in _pages) {
      if (!identical(under, page)) under.finish(null);
    }
    if (page.result == null) return value;
    page.finish(value);
    return null;
  }

  @override
  void dispose() {
    _closed = true;
    coverGives.dispose();
    super.dispose();
  }
}

/// Where a page of a [SheetPages] sheet finds its way back.
class SheetPageScope extends InheritedWidget {
  const SheetPageScope({
    super.key,
    required this.pages,
    required this.depth,
    required this.endInset,
    required super.child,
  });

  final SheetPagesController pages;

  /// How many pages lie under this one.
  final int depth;

  /// The room at the end of the header that the menu's cover takes.
  final double endInset;

  /// The scope of a page with one before it, else null.
  static SheetPageScope? innerOf(BuildContext context) {
    final scope = context.dependOnInheritedWidgetOfExactType<SheetPageScope>();
    return scope == null || scope.depth == 0 ? null : scope;
  }

  /// The scope of any page, for its steps and its leave.
  static SheetPageScope? of(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<SheetPageScope>();

  /// Whether what [context] opens can be the next page of its sheet.
  static bool isIn(BuildContext context) {
    final scope = context.getInheritedWidgetOfExactType<SheetPageScope>();
    return scope != null && !scope.pages._closed;
  }

  _SheetPage? get _page => pages._pageAt(depth);

  /// Set by a page with steps of its own: true once it has gone back one of
  /// them, and the page itself stays.
  bool Function()? get stepsBack => _page?.stepsBack;
  set stepsBack(bool Function()? value) => _page?.stepsBack = value;

  /// Set by a page that may ask before the person goes back from it or
  /// closes the sheet, such as one with changes that are not saved. False
  /// keeps the page.
  Future<bool> Function()? get leaves => _page?.leaves;
  set leaves(Future<bool> Function()? value) {
    final page = _page;
    if (page == null || page.leaves == value) return;
    final guards = (page.leaves == null) != (value == null);
    page.leaves = value;
    if (guards) pages._guarded();
  }

  @override
  bool updateShouldNotify(SheetPageScope oldWidget) =>
      pages != oldWidget.pages ||
      depth != oldWidget.depth ||
      endInset != oldWidget.endInset;
}

/// The header of an inner page: the way back, the page's name and what it is
/// about, clear of the cover at the end.
class SheetPageHeader extends StatelessWidget {
  const SheetPageHeader({
    super.key,
    required this.title,
    this.subtitle,
    this.warning,
    this.trailing,
    this.goesBack = true,
  });

  final String title;
  final String? subtitle;

  /// What is wrong right now, in place of [subtitle]. A panel has only its
  /// title, so it says it there.
  final String? warning;
  final Widget? trailing;

  /// False on a page that cannot be taken back, such as while a file is
  /// written.
  final bool goesBack;

  /// The header without the handle over it, at the standard text size.
  static const double height = 72;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scope = SheetPageScope.innerOf(context);
    final goesBack =
        this.goesBack && scope != null && (scope._page?.goesBack ?? true);
    final form = SheetPageFrame.of(context);
    if (form == SheetPageForm.panel) {
      return _panelLine(context, theme, scope, goesBack);
    }
    if (form == SheetPageForm.dialog) {
      return _dialogLine(context, theme, scope, goesBack);
    }
    return ConstrainedBox(
      constraints: const BoxConstraints(minHeight: height),
      child: Padding(
        padding: EdgeInsetsDirectional.fromSTEB(
          goesBack ? context.tokens.gapLg : context.tokens.gapXl,
          0,
          context.tokens.gapLg + (scope?.endInset ?? 0),
          context.tokens.gapMd,
        ),
        child: Row(
          children: [
            if (goesBack) ...[
              IconButton.filled(
                style: IconButton.styleFrom(
                  backgroundColor: theme.colorScheme.surfaceContainerHigh,
                  foregroundColor: theme.colorScheme.onSurface,
                ),
                tooltip: MaterialLocalizations.of(context).backButtonTooltip,
                onPressed: scope.pages.back,
                icon: const AppIcon(Icons.arrow_back_rounded),
              ),
              SizedBox(width: context.tokens.gapMd),
            ],
            Expanded(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    title,
                    style: theme.textTheme.titleLarge,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                  ),
                  ?_under(theme, theme.textTheme.bodyMedium),
                ],
              ),
            ),
            ?trailing,
          ],
        ),
      ),
    );
  }

  /// The line under the title. A warning fades in and out over it.
  Widget? _under(ThemeData theme, TextStyle? style) {
    final words = warning ?? subtitle ?? '';
    if (words.isEmpty) return null;
    return _fading(
      Text(
        words,
        key: ValueKey(warning),
        style: style?.copyWith(
          color: warning == null
              ? theme.colorScheme.onSurfaceVariant
              : theme.colorScheme.error,
        ),
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
      ),
    );
  }

  /// Fades one line out and then the other in, as [child] gets a new key.
  static Widget _fading(Widget child) => AnimatedSwitcher(
    duration: const Duration(milliseconds: 260),
    switchInCurve: const Interval(.4, 1),
    switchOutCurve: const Interval(.4, 1),
    layoutBuilder: (current, before) => Stack(
      alignment: AlignmentDirectional.centerStart,
      children: [...before, ?current],
    ),
    child: child,
  );

  /// One quiet line over a computer's panel: the menu beside it still says
  /// what the page is about.
  Widget _panelLine(
    BuildContext context,
    ThemeData theme,
    SheetPageScope? scope,
    bool goesBack,
  ) => Padding(
    padding: EdgeInsetsDirectional.fromSTEB(goesBack ? 6 : 14, 0, 10, 4),
    child: Row(
      children: [
        if (goesBack) ...[
          _smallBack(context, theme, scope, side: 32, icon: 18),
          const SizedBox(width: 6),
        ],
        Expanded(
          child: _fading(
            Text(
              warning ?? title,
              key: ValueKey(warning),
              style: theme.textTheme.titleSmall?.copyWith(
                fontWeight: FontWeight.w600,
                color: warning == null ? null : theme.colorScheme.error,
              ),
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
            ),
          ),
        ),
        ?trailing,
      ],
    ),
  );

  /// The title line of a computer's dialog, as large as that of its first
  /// page, with the way back before it.
  Widget _dialogLine(
    BuildContext context,
    ThemeData theme,
    SheetPageScope? scope,
    bool goesBack,
  ) {
    final tokens = context.tokens;
    return Padding(
      padding: EdgeInsetsDirectional.fromSTEB(
        goesBack ? tokens.gapMd : tokens.gapXl,
        tokens.gapXs,
        tokens.gapMd,
        tokens.gapSm,
      ),
      child: Row(
        children: [
          if (goesBack) ...[
            _smallBack(context, theme, scope, side: 40, icon: 20),
            SizedBox(width: tokens.gapXs),
          ],
          Expanded(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  title,
                  style: theme.textTheme.titleMedium?.copyWith(
                    fontWeight: FontWeight.w600,
                  ),
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                ),
                ?_under(theme, theme.textTheme.bodySmall),
              ],
            ),
          ),
          SizedBox(width: tokens.gapSm),
          ?trailing,
          const SheetDialogCloseButton(),
        ],
      ),
    );
  }

  Widget _smallBack(
    BuildContext context,
    ThemeData theme,
    SheetPageScope? scope, {
    required double side,
    required double icon,
  }) => IconButton(
    style: IconButton.styleFrom(
      fixedSize: Size.square(side),
      minimumSize: Size.square(side),
      padding: EdgeInsets.zero,
      tapTargetSize: MaterialTapTargetSize.shrinkWrap,
      foregroundColor: theme.colorScheme.onSurfaceVariant,
    ),
    tooltip: MaterialLocalizations.of(context).backButtonTooltip,
    onPressed: scope?.pages.back,
    icon: AppIcon(Icons.arrow_back_rounded, size: icon),
  );
}

/// A yes or no question as a page of a menu's sheet.
class SheetQuestionPage extends StatelessWidget {
  const SheetQuestionPage({
    super.key,
    required this.title,
    required this.content,
    required this.confirmLabel,
    required this.cancelLabel,
    required this.removes,
  });

  final String title;
  final Widget? content;
  final String confirmLabel;
  final String cancelLabel;

  /// Whether yes takes something away, so its button says so.
  final bool removes;

  @override
  Widget build(BuildContext context) {
    final tokens = context.tokens;
    final theme = Theme.of(context);
    return SafeArea(
      top: false,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          const AppSheetHandle(),
          SheetPageHeader(title: title),
          if (content case final content?)
            Flexible(
              child: SingleChildScrollView(
                padding: EdgeInsets.symmetric(horizontal: tokens.gapXl),
                child: DefaultTextStyle.merge(
                  style: theme.textTheme.bodyLarge?.copyWith(
                    color: theme.colorScheme.onSurfaceVariant,
                  ),
                  child: content,
                ),
              ),
            ),
          SheetPageAnswers(
            confirmLabel: confirmLabel,
            onConfirm: () => SheetFlow.answer(context, true),
            otherLabel: cancelLabel,
            onOther: switch (SheetPageScope.of(context)) {
              null => () => Navigator.pop(context, false),
              SheetPageScope(depth: 0, :final pages) => pages.dismiss,
              final scope => scope.pages.back,
            },
            removes: removes,
          ),
        ],
      ),
    );
  }
}

/// The one or two answers at the foot of a page: side by side and wide under
/// a thumb, at the end of the line in a computer's dialog.
class SheetPageAnswers extends StatelessWidget {
  const SheetPageAnswers({
    super.key,
    required this.confirmLabel,
    required this.onConfirm,
    this.otherLabel,
    this.onOther,
    this.removes = false,
  });

  final String confirmLabel;
  final VoidCallback onConfirm;
  final String? otherLabel;
  final VoidCallback? onOther;

  /// See [SheetQuestionPage.removes].
  final bool removes;

  @override
  Widget build(BuildContext context) {
    final tokens = context.tokens;
    final scheme = Theme.of(context).colorScheme;
    final dialog = SheetPageFrame.of(context) == SheetPageForm.dialog;
    Widget button(
      String label,
      VoidCallback? onPressed,
      Color background,
      Color foreground, {
      required bool focused,
    }) => FilledButton(
      // The keys start on the answer that takes nothing away.
      autofocus: dialog && focused,
      style: FilledButton.styleFrom(
        backgroundColor: background,
        foregroundColor: foreground,
        minimumSize: dialog ? null : const Size.fromHeight(56),
        padding: EdgeInsets.symmetric(
          horizontal: dialog ? tokens.gapXl : tokens.gapMd,
          vertical: tokens.gapSm,
        ),
      ),
      onPressed: onPressed,
      child: Text(label, textAlign: TextAlign.center),
    );
    final other = otherLabel;
    final answers = [
      if (other != null)
        button(
          other,
          onOther,
          scheme.surfaceContainerHigh,
          scheme.onSurface,
          focused: removes,
        ),
      removes
          ? button(
              confirmLabel,
              onConfirm,
              scheme.errorContainer,
              scheme.onErrorContainer,
              focused: false,
            )
          : button(
              confirmLabel,
              onConfirm,
              scheme.primary,
              scheme.onPrimary,
              focused: true,
            ),
    ];
    return Padding(
      padding: EdgeInsets.all(tokens.gapLg),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.end,
        spacing: tokens.gapSm,
        children: [
          for (final answer in answers)
            if (dialog) Flexible(child: answer) else Expanded(child: answer),
        ],
      ),
    );
  }
}

/// Shows a sheet whose pages [controller] turns. [cover] is drawn over every
/// page, in place of a part of their headers, and told how far the sheet is
/// from its first page.
class SheetPages extends StatefulWidget {
  const SheetPages({
    super.key,
    required this.controller,
    this.first = 0,
    this.cover,
    this.coverInset = 0,
  });

  final SheetPagesController controller;

  /// The first page shown here: 1 beside a menu that is the first itself.
  final int first;
  final Widget Function(BuildContext context, Animation<double> inner)? cover;

  /// See [SheetPageScope.endInset].
  final double coverInset;

  @override
  State<SheetPages> createState() => _SheetPagesState();
}

class _SheetPagesState extends State<SheetPages> with TickerProviderStateMixin {
  /// How far a page moves sideways as it comes and goes.
  static const _travel = 40.0;

  // One rule for all three: the first build of the next page must not
  // swallow a part of the turn, the height or the cover's way.
  late final _ticks = SteadyStartTicks(this);
  late final _turn = AnimationController(vsync: _ticks, value: 1)
    ..addStatusListener(_turned);
  late final _height = AnimationController(vsync: _ticks, value: 1)
    ..addStatusListener(_turned);
  late final _inner = AnimationController.unbounded(vsync: _ticks, value: 0);
  bool _wasInner = false;
  bool _animate = true;

  /// The sheet eases to the next page's height; at other times it takes its
  /// page's height at once, so a finger moves it.
  bool _easing = false;

  /// How the finger last left the screen, to tell a tap beside the sheet,
  /// which closes it, from the system's back, which turns a page back.
  /// Taken where the system took the finger away.
  ({bool taken, bool beside, DateTime at})? _lastUp;

  /// When a scrolling page was last pulled down to where it closes.
  DateTime? _pulledShut;

  /// The page on show, null where none is.
  _SheetPage? _last;

  SheetPagesController get _pages => widget.controller;

  @override
  void initState() {
    super.initState();
    _last = _pages._shownFrom(widget.first).lastOrNull;
    _pages.addListener(_changed);
    GestureBinding.instance.pointerRouter.addGlobalRoute(_pointer);
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _pages.route = ModalRoute.of(context);
    _animate = MaterialMotionScope.allows(context, MaterialMotionTier.mid);
    if (_animate || _last == null) return;
    if (_turn.isAnimating) _turn.value = 1;
    if (_height.isAnimating) _height.value = 1;
    if (_inner.isAnimating) _inner.value = _wasInner ? 1 : 0;
    _easing = false;
    _pages._leaving = null;
  }

  @override
  void dispose() {
    GestureBinding.instance.pointerRouter.removeGlobalRoute(_pointer);
    _pages.removeListener(_changed);
    _turn.dispose();
    _height.dispose();
    _inner.dispose();
    super.dispose();
  }

  void _pointer(PointerEvent event) {
    final taken = event is PointerCancelEvent;
    if (!taken && event is! PointerUpEvent) return;
    // Measured now: the page a tap opens may be smaller than the tapped one.
    _lastUp = (
      taken: taken,
      beside: !taken && _beside(event.position),
      at: DateTime.now(),
    );
  }

  static bool _justNow(DateTime? time) =>
      time != null &&
      DateTime.now().difference(time) < const Duration(milliseconds: 100);

  bool _resized(DraggableScrollableNotification notification) {
    final shut =
        notification.shouldCloseOnMinExtent &&
        notification.extent - notification.minExtent < precisionErrorTolerance;
    _pulledShut = shut ? DateTime.now() : null;
    return false;
  }

  // Also called by the height while the sheet lays out, so it waits a frame.
  void _turned(AnimationStatus status) {
    if (!status.isCompleted) return;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || _turn.isAnimating) return;
      final easing = _height.isAnimating;
      if (_pages._leaving == null && _easing == easing) return;
      setState(() {
        _pages._leaving = null;
        _easing = easing;
      });
    });
    WidgetsBinding.instance.scheduleFrame();
  }

  void _changed() {
    if (!mounted) return;
    final spec = AppMotion.spatial(context, _still);
    final (was, last) = (_last, _pages._shownFrom(widget.first).lastOrNull);
    _last = last;
    // A question the menu asks itself turns no page.
    if (identical(was, last)) return setState(() {});
    final still =
        was == null ||
        last == null ||
        spec.duration == Duration.zero ||
        !_animate;
    setState(() => _easing = !still);
    // What holds the pages comes and goes with its first one.
    if (last == null) {
      _turn.value = 1;
      return;
    }
    if (still) {
      _turn.value = 1;
      _pages._leaving = null;
    } else {
      _height.duration = spec.duration;
      _turn
        ..duration = spec.duration
        ..forward(from: 0);
    }
    final inner = _pages.depth > 0;
    if (inner == _wasInner) return;
    _wasInner = inner;
    if (still) {
      _inner.value = inner ? 1 : 0;
    } else {
      _inner.animateTo(
        inner ? 1 : 0,
        duration: spec.duration,
        curve: spec.curve,
      );
    }
  }

  /// Back turns a page back. On the first page it closes the sheet, as a tap
  /// beside it and a pull down do on every page.
  void _popped(bool popped, Object? _) {
    if (popped) return;
    final up = _justNow(_lastUp?.at) ? _lastUp : null;
    final pulled =
        _justNow(_pulledShut) || (_pages.route?.animation?.value ?? 1) < 1;
    // The system took the finger away: the sheet settles where it was.
    if (pulled && (up?.taken ?? false)) return;
    if (pulled || (up?.beside ?? false) || _pages.depth == 0) {
      return _pages.dismiss();
    }
    _pages.back();
  }

  bool _beside(Offset place) {
    final box = context.findRenderObject();
    return box is RenderBox &&
        box.hasSize &&
        !(Offset.zero & box.size).contains(box.globalToLocal(place));
  }

  @override
  Widget build(BuildContext context) {
    final all = _pages._pages;
    final pages = _pages._shownFrom(widget.first);
    final leaving = _pages._leaving;
    // The last one stays as it is while what holds it fades.
    final last = pages.lastOrNull ?? leaving;
    final cover = widget.cover;
    final motion = AppMotion.spatial(context, _still);
    final content = SheetResizeBox(
      animation: _height,
      curve: motion.curve,
      eases: _easing,
      child: Stack(
        clipBehavior: Clip.none,
        children: [
          for (final page in [
            ...pages,
            if (leaving != null && !all.contains(leaving)) leaving,
          ])
            _slot(
              page,
              shown: identical(page, last),
              leaving: identical(page, leaving),
              depth: all.contains(page) ? all.indexOf(page) : all.length,
            ),
          if (cover != null) cover(context, _inner),
        ],
      ),
    );
    if (widget.first > 0) return content;
    return PopScope(
      canPop:
          pages.length < 2 && (last?.leaves == null && last?.stepsBack == null),
      onPopInvokedWithResult: _popped,
      child: NotificationListener<DraggableScrollableNotification>(
        onNotification: _resized,
        child: content,
      ),
    );
  }

  Widget _slot(
    _SheetPage page, {
    required bool shown,
    required bool leaving,
    required int depth,
  }) {
    final side = Directionality.of(context) == TextDirection.rtl ? -1 : 1;
    final direction = (_pages._forward ? 1 : -1) * side;
    return KeyedSubtree(
      key: page.key,
      child: Offstage(
        offstage: !shown && !leaving,
        child: TickerMode(
          enabled: shown || leaving,
          child: IgnorePointer(
            ignoring: !shown,
            child: ExcludeSemantics(
              excluding: !shown,
              child: _Weight(
                weighs: shown,
                child: AnimatedBuilder(
                  // Older pages keep their state offstage. Only the two
                  // trading places need to follow this turn.
                  animation: shown || leaving
                      ? _turn
                      : kAlwaysCompleteAnimation,
                  builder: (context, child) {
                    final t = _turn.value;
                    final moved = Curves.easeOutCubic.transform(t);
                    return Transform.translate(
                      offset: Offset(
                        shown
                            ? _travel * direction * (1 - moved)
                            : -_travel * direction * moved,
                        0,
                      ),
                      // Out before the next is in, so the lines of the two
                      // never read through each other.
                      child: Opacity(
                        opacity: shown
                            ? ((t - 0.12) / 0.4).clamp(0.0, 1.0)
                            : (1 - t / 0.22).clamp(0.0, 1.0),
                        child: child,
                      ),
                    );
                  },
                  child: SheetPageScope(
                    pages: _pages,
                    depth: depth,
                    endInset: widget.cover == null ? 0 : widget.coverInset,
                    child: Builder(builder: page.builder),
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

/// A page that is not the one on show has no height of its own: the sheet is
/// as tall as the page it shows.
class _Weight extends SingleChildRenderObjectWidget {
  const _Weight({required this.weighs, super.child});

  final bool weighs;

  @override
  RenderObject createRenderObject(BuildContext context) =>
      _RenderWeight(weighs);

  @override
  void updateRenderObject(BuildContext context, _RenderWeight renderObject) =>
      renderObject.weighs = weighs;
}

class _RenderWeight extends RenderProxyBox {
  _RenderWeight(this._weighs);

  bool _weighs;
  set weighs(bool value) {
    if (value == _weighs) return;
    _weighs = value;
    markNeedsLayout();
  }

  @override
  void performLayout() {
    final child = this.child;
    if (child == null) {
      size = constraints.smallest;
      return;
    }
    child.layout(constraints, parentUsesSize: true);
    size = constraints.constrain(
      _weighs ? child.size : Size(child.size.width, 0),
    );
  }
}
