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
import 'package:mornye/widgets/repainting_slide_transition.dart';
import 'package:mornye/widgets/settings_group.dart';
import 'package:mornye/widgets/sheet_lift.dart';
import 'package:mornye/widgets/transition_tap_guard.dart';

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
    this.follows = false,
    this.kind = _PageKind.sheet,
  });

  final WidgetBuilder builder;

  // Keep the builder's element and its inherited dependencies alive offstage.
  // Refresh the visible page when its owner or the controller changes.
  Widget? _body;

  /// Set for a page another part of the app opened as a sheet of its own:
  /// it hears what that sheet would have closed with. A step that is asked
  /// again gets a new one.
  Completer<Object?>? result;

  /// Set for a short yes or no question: a sheet becomes its card, and a
  /// computer's menu asks it itself.
  final SheetQuestionPage? question;

  /// Whether another page asked it. It turns like one in a computer's menu.
  final bool follows;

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

  /// The sheet's own surface where it can rise into the card of a question.
  SheetLift? _lift;

  /// The card's picture on the screen, null while no card shows one.
  Rect? get cardPicture => _lift?.picture;

  final List<_SheetPage> _pages;
  _SheetPage? _leaving;

  /// A page that is gone, kept on show until the card of a question hides it.
  _SheetPage? _held;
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
  SheetQuestionPage? get question =>
      asksInPlace && _inPlace(_pages.last) ? _pages.last.question : null;

  /// The question whose card the sheet is now.
  _SheetPage? get _card =>
      _lift != null && _pages.last.question != null ? _pages.last : null;

  /// Whether [page] is no page of [SheetPages].
  bool _inPlace(_SheetPage page) =>
      page.question != null && (_lift != null || asksInPlace && !page.follows);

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
    final under = _pages.last;
    if (!_inPlace(page)) {
      _leaving = _inPlace(under) ? null : under;
      _forward = true;
    } else if (under.passing) {
      _held = under;
    }
    if (under.passing) _pages.removeLast();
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
      if (_card != null) {
        _held = shown;
      } else {
        _leaving = shown;
        _forward = false;
      }
    }
    for (final page in gone) {
      page.finish(null);
    }
    notifyListeners();
  }

  /// Gives [value] to the page's asker. False for a page that closes with
  /// its sheet.
  bool _answer(_SheetPage page, Object? value) {
    if (_closed || !identical(_pages.last, page)) return true;
    if (page.kind == _PageKind.sheet || page.passing) return false;
    page.finish(value);
    if (page.kind == _PageKind.choice) _backTo(_pages.length - 1);
    return true;
  }

  /// The answer given on the card of [page].
  void _answered(_SheetPage page, bool yes) {
    if (!yes) return depth == 0 ? dismiss() : back();
    if (_answer(page, true)) return;
    final route = this.route;
    if (!_closed && route != null && route.isCurrent) {
      route.navigator?.pop(true);
    }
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
  SheetPageScope({
    super.key,
    required this.pages,
    required this.depth,
    required this.endInset,
    required super.child,
  }) : _page = pages._pageAt(depth);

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

  // Back and a new choice can reuse this depth before the next build.
  final _SheetPage? _page;

  void _back() {
    if (pages._closed || !identical(_page, pages._pages.last)) return;
    depth == 0 ? pages.dismiss() : pages.back();
  }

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
                onPressed: scope._back,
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
                  ?_under(context, theme, theme.textTheme.bodyMedium),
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
  Widget? _under(BuildContext context, ThemeData theme, TextStyle? style) {
    final words = warning ?? subtitle ?? '';
    if (words.isEmpty) return null;
    return _fading(
      context,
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
  static Widget _fading(BuildContext context, Widget child) =>
      MediaQuery.disableAnimationsOf(context)
      ? child
      : AnimatedSwitcher(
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
            context,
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
                ?_under(context, theme, theme.textTheme.bodySmall),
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
    onPressed: scope?._back,
    icon: AppIcon(Icons.arrow_back_rounded, size: icon),
  );
}

/// A yes or no question of a menu or a sheet: as a page where the menu is a
/// card or a panel already, and as [card] everywhere else.
class SheetQuestionPage extends StatelessWidget {
  const SheetQuestionPage({
    super.key,
    required this.title,
    required this.content,
    required this.confirmLabel,
    required this.cancelLabel,
    required this.removes,
    this.cancelIsDefault = false,
    this.confirmIsDefault = false,
    this.confirm,
  });

  final String title;
  final Widget? content;
  final String confirmLabel;
  final String cancelLabel;

  /// Whether yes takes something away, so its button says so.
  final bool removes;

  /// See [AppDialogAction.isDefault].
  final bool cancelIsDefault;
  final bool confirmIsDefault;

  /// The confirming action of [card], where the caller styles it.
  final Widget Function(BuildContext context, VoidCallback onYes)? confirm;

  /// The question as a dialog.
  Widget card(
    BuildContext context, {
    Widget? icon,
    required ValueChanged<bool> onAnswer,
  }) => AppAlertDialog(
    icon: icon,
    title: Text(title),
    content: content,
    actions: [
      AppDialogAction(
        isDefault: cancelIsDefault,
        onPressed: () => onAnswer(false),
        child: Text(cancelLabel),
      ),
      confirm?.call(context, () => onAnswer(true)) ??
          AppDialogAction(
            filled: true,
            isDefault: confirmIsDefault,
            isDestructive: removes,
            onPressed: () => onAnswer(true),
            child: Text(confirmLabel),
          ),
    ],
  );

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
              final scope => scope._back,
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
              promptDangerFill(scheme),
              scheme.error,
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

/// The picture a sheet's cover shows, for the card the sheet can become:
/// drawn [SheetLift.pictureExtent] wide, and [box], where the sheet has it.
typedef SheetPicture = ({Widget child, RenderBox? Function() box});

/// Shows a sheet whose pages [controller] turns. [cover] is drawn over every
/// page, in place of a part of their headers, and told how far the sheet is
/// from its first page. A short question is the card the sheet becomes.
class SheetPages extends StatefulWidget {
  const SheetPages({
    super.key,
    required this.controller,
    this.first = 0,
    this.cover,
    this.coverInset = 0,
    this.picture,
  });

  final SheetPagesController controller;

  /// The first page shown here: 1 beside a menu that is the first itself.
  final int first;
  final Widget Function(BuildContext context, Animation<double> inner)? cover;

  /// See [SheetPageScope.endInset].
  final double coverInset;
  final SheetPicture? picture;

  @override
  State<SheetPages> createState() => _SheetPagesState();
}

typedef _PagePose = ({double x, double alpha});

/// One page's slide and fade, sampled directly by the render objects.
class _PageTurn {
  _PageTurn(Animation<double> turn, _PagePose from, {double? exit})
    : x = Tween<double>(
        begin: from.x,
        end: exit ?? 0,
      ).chain(_slide).animate(turn),
      alpha = Tween<double>(
        begin: from.alpha,
        end: exit == null ? 1 : 0,
      ).chain(exit == null ? _enter : _leave).animate(turn);

  // Out before the next is in, so the lines never read through each other.
  static final _slide = CurveTween(curve: Curves.easeOutCubic);
  static final _enter = CurveTween(curve: const Interval(0.12, 0.52));
  static final _leave = CurveTween(curve: const Interval(0, 0.22));

  final Animation<double> x;
  final Animation<double> alpha;
  _PagePose get pose => (x: x.value, alpha: alpha.value);
}

class _SheetPagesState extends State<SheetPages> with TickerProviderStateMixin {
  /// How far a page moves sideways as it comes and goes.
  static const _travel = 40.0;

  // One rule for all three: the first build of the next page must not
  // swallow a part of the turn, the height or the cover's way.
  late final _ticks = SteadyStartTicks(this, smoothGaps: true);
  late final _turn = AnimationController(vsync: _ticks, value: 1)
    ..addStatusListener(_turned);
  late final _height = AnimationController(vsync: _ticks, value: 1)
    ..addStatusListener(_turned);
  late final _inner = AnimationController.unbounded(vsync: _ticks, value: 0);
  bool _wasInner = false;
  bool _animate = true;
  bool _settleScheduled = false;

  // Logical offsets, mirrored at paint time. A turn can reverse while the
  // old page is still visible, or another page can replace a loading page.
  _PageTurn? _arrival;
  Map<_SheetPage, _PageTurn> _departing = const {};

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

  /// The question the sheet has become the card of.
  _SheetPage? _asked;

  SheetPagesController get _pages => widget.controller;

  _SheetPage? get _onShow =>
      _pages._held ?? _pages._shownFrom(widget.first).lastOrNull;

  @override
  void initState() {
    super.initState();
    _connect();
    GestureBinding.instance.pointerRouter.addGlobalRoute(_pointer);
  }

  void _connect() {
    _rememberPage();
    _pages.addListener(_changed);
  }

  void _rememberPage() {
    _last = _onShow;
    _wasInner = _last != null && !identical(_last, _pages._pages.first);
    _inner.value = _wasInner ? 1 : 0;
  }

  void _disconnect(SheetPages previous) {
    final controller = previous.controller;
    controller.removeListener(_changed);
    if (previous.first == 0) {
      controller._lift?.removeListener(_liftMoved);
      controller._lift = null;
    }
  }

  @override
  void didUpdateWidget(SheetPages oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.controller != _pages || oldWidget.first != widget.first) {
      _disconnect(oldWidget);
      final route = ModalRoute.of(context);
      if (oldWidget.controller != _pages &&
          oldWidget.controller.route == route) {
        // A late completion from the previous flow cannot close this one.
        oldWidget.controller.route = null;
      }
      _connect();
      _bindRoute(route);
      _settle();
      _lastUp = null;
      _pulledShut = null;
    }
    _last?._body = null;
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _bindRoute(ModalRoute.of(context));
    _animate = MaterialMotionScope.allows(
      context,
      MaterialMotionTier.mid,
      MotionArea.pages,
    );
    if (!_animate && _last != null) _settle();
  }

  void _bindRoute(ModalRoute<Object?>? route) {
    _pages.route = route;
    if (_pages._lift == null && widget.first == 0) {
      _pages._lift = switch (route) {
        SheetLiftRoute(:final lift)
            when SheetPageFrame.of(context) == SheetPageForm.sheet =>
          lift..addListener(_liftMoved),
        _ => null,
      };
      // A question may predate this sheet, or belong to the previous flow.
      // The route owns the card above us, so change it after this build.
      if (_pages._lift != null && _pages._card != _asked) {
        _rememberPage();
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (mounted) _syncCard();
        });
      }
    }
  }

  void _settle() {
    if (_turn.isAnimating) _turn.value = 1;
    if (_height.isAnimating) _height.value = 1;
    _inner.value = _wasInner ? 1 : 0;
    _easing = false;
    _arrival = null;
    _departing = const {};
    _pages._leaving = null;
  }

  @override
  void dispose() {
    GestureBinding.instance.pointerRouter.removeGlobalRoute(_pointer);
    _disconnect(widget);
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
      beside: !taken && _pages._card == null && _beside(event.position),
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
    if (!status.isCompleted || _settleScheduled) return;
    _settleScheduled = true;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _settleScheduled = false;
      if (!mounted || _turn.isAnimating) return;
      final easing = _height.isAnimating;
      if (_pages._leaving == null && _departing.isEmpty && _easing == easing) {
        return;
      }
      setState(() {
        _arrival = null;
        _departing = const {};
        _pages._leaving = null;
        _easing = easing;
      });
    });
    WidgetsBinding.instance.scheduleFrame();
  }

  void _startTurn(_SheetPage was, _SheetPage last) {
    // Sample the old animations before resetting the shared clock. Keep
    // older pages only if they still contribute pixels to this frame.
    final start = _pages._forward ? _travel : -_travel;
    final from = _departing[last]?.pose ?? (x: start, alpha: 0.0);
    final current = _arrival?.pose ?? (x: 0.0, alpha: 1.0);
    final leaving = {was: _PageTurn(_turn, current, exit: -start)};
    for (final entry in _departing.entries) {
      if (entry.key != last && entry.value.alpha.value > 0) {
        leaving[entry.key] = _PageTurn(_turn, entry.value.pose, exit: -start);
      }
    }
    _arrival = _PageTurn(_turn, from);
    _departing = leaving;
  }

  void _changed() {
    if (!mounted) return;
    if (_pages._card == null) _pages._held = null;
    final (was, last) = (_last, _onShow);
    _last = last;
    last?._body = null;
    // The card going back into the sheet is the only thing that moves then.
    final lifted = _pages._lift?.away ?? false;
    _syncCard();
    // A question the menu asks itself, or on a card, turns no page.
    if (identical(was, last)) return setState(() {});
    final spec = AppMotion.spatial(context, _still);
    final still =
        was == null ||
        last == null ||
        lifted ||
        spec.duration == Duration.zero ||
        !_animate;
    setState(() => _easing = !still);
    // What holds the pages comes and goes with its first one.
    if (last == null) {
      _arrival = null;
      _departing = const {};
      _turn.value = 1;
      return;
    }
    if (still) {
      _wasInner = !identical(last, _pages._pages.first);
      return _settle();
    } else {
      _startTurn(was, last);
      _height.duration = spec.duration;
      _turn
        ..duration = spec.duration
        ..forward(from: 0);
    }
    final inner = !identical(last, _pages._pages.first);
    if (inner == _wasInner) return;
    _wasInner = inner;
    _inner.animateTo(inner ? 1 : 0, duration: spec.duration, curve: spec.curve);
  }

  /// Raises the sheet into the card of a question, or lowers it again.
  void _syncCard() {
    final lift = _pages._lift;
    final page = _pages._card;
    if (lift == null || identical(page, _asked)) return;
    _asked = page;
    // A simple phone lifts it too: that costs less than a fade over the page.
    final moves = !MaterialMotionScope.reduced(context);
    final fade = AppMotion.effects(context, _still);
    if (page == null) {
      return lift.lower(
        motion: moves ? AppMotion.surface(context) : fade,
        moves: moves,
      );
    }
    final theme = Theme.of(context);
    final picture = widget.picture;
    final themes = InheritedTheme.capture(
      from: context,
      to: _pages.route?.navigator?.context,
    );
    lift.raise(
      LiftedCard(
        sheet: () => mounted ? context.findRenderObject() as RenderBox? : null,
        color:
            theme.dialogTheme.backgroundColor ??
            theme.colorScheme.surfaceContainerHigh,
        picture: picture == null ? null : themes.wrap(picture.child),
        pictureBox: picture?.box,
        child: themes.wrap(
          Builder(
            // A held confirmation belongs to this question alone.
            key: ObjectKey(page),
            builder: (context) => page.question!.card(
              context,
              icon: picture == null
                  ? null
                  : SizedBox.square(
                      key: lift.slot,
                      dimension: SheetLift.slotExtent,
                    ),
              onAnswer: (yes) {
                if (mounted && identical(page, _pages._card)) {
                  _pages._answered(page, yes);
                }
              },
            ),
          ),
        ),
      ),
      motion: moves ? AppMotion.spatial(context, _still) : fade,
      moves: moves,
    );
  }

  /// Under the card the sheet turns to the page Cancel leads back to.
  void _liftMoved() {
    if (!mounted || _pages._held == null) return;
    if (!_pages._lift!.covers || _pages._shownFrom(widget.first).isEmpty) {
      return;
    }
    _pages._held = null;
    _changed();
  }

  /// Back turns a page back. On the first page it closes the sheet, as a tap
  /// beside it and a pull down do on every page. Beside a card it is a no.
  void _popped(bool popped, Object? _) {
    if (popped) return;
    if (_pages._card != null) {
      return _pages.depth == 0 ? _pages.dismiss() : _pages.back();
    }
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
    final last = _onShow ?? leaving;
    final cover = widget.cover;
    final motion = AppMotion.spatial(context, _still);
    final content = SheetResizeBox(
      animation: _height,
      curve: motion.curve,
      eases: _easing,
      pageKey: last?.key,
      child: Stack(
        clipBehavior: Clip.none,
        children: [
          for (final page in [
            ...pages,
            ?_pages._held,
            for (final page in _departing.keys)
              if (!all.contains(page) && page != _pages._held) page,
            if (pages.isEmpty &&
                _pages._held == null &&
                leaving != null &&
                !_departing.containsKey(leaving))
              leaving,
          ])
            _slot(
              page,
              shown: identical(page, last),
              leaving: _departing.containsKey(page),
              depth: all.contains(page) ? all.indexOf(page) : all.length,
            ),
          if (cover != null) cover(context, _inner),
        ],
      ),
    );
    if (widget.first > 0) return content;
    return PopScope(
      canPop:
          all.length < 2 && (last?.leaves == null && last?.stepsBack == null),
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
    final motion = shown ? _arrival : _departing[page];
    final rtl = Directionality.of(context) == TextDirection.rtl;
    return KeyedSubtree(
      key: page.key,
      child: Offstage(
        offstage: !shown && !leaving,
        child: TickerMode(
          enabled: shown || leaving,
          child: ExcludeFocus(
            excluding: !shown,
            child: TransitionTapGuard(
              ignoring: !shown,
              child: _Weight(
                weighs: shown,
                opacity: motion?.alpha,
                child: RepaintingTranslation(
                  direction: rtl ? AxisDirection.left : AxisDirection.right,
                  distance: motion?.x,
                  child: FadeTransition(
                    opacity: motion?.alpha ?? kAlwaysCompleteAnimation,
                    child: SheetPageScope(
                      pages: _pages,
                      depth: depth,
                      endInset: widget.cover == null ? 0 : widget.coverInset,
                      child: page._body ??= Builder(builder: page.builder),
                    ),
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
  const _Weight({required this.weighs, this.opacity, super.child});

  final bool weighs;
  final Animation<double>? opacity;

  @override
  RenderObject createRenderObject(BuildContext context) =>
      _RenderWeight(weighs, opacity);

  @override
  void updateRenderObject(BuildContext context, _RenderWeight renderObject) {
    renderObject
      ..weighs = weighs
      ..opacity = opacity;
  }
}

class _RenderWeight extends RenderProxyBox {
  _RenderWeight(this._weighs, this.opacity);

  // FadeTransition can still receive a tap at zero opacity. Check the
  // painted alpha on a hit, without rebuilding the slot as it moves.
  Animation<double>? opacity;

  @override
  bool hitTest(BoxHitTestResult result, {required Offset position}) =>
      _weighs &&
      (opacity?.value ?? 1) >= 0.5 / 255 &&
      super.hitTest(result, position: position);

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
