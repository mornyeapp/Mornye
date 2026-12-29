part of 'picture_sheet.dart';

enum SheetActionTone { main, tonal, quiet }

/// A button of a [PictureSheet]: at most one that leads, and quiet ones.
@immutable
class SheetAction {
  const SheetAction(
    this.label,
    this.onPressed, {
    this.tone = SheetActionTone.main,
    this.busy = false,
  });

  const SheetAction.quiet(this.label, this.onPressed)
    : tone = SheetActionTone.quiet,
      busy = false;

  final String label;
  final VoidCallback? onPressed;
  final SheetActionTone tone;

  /// Whether it does its work, shown by a turning mark.
  final bool busy;
}

/// What a [PictureSheet] says. The words change with [id]; the [body] stays
/// where it is as long as its [bodyId] is the same.
@immutable
class SheetWords {
  const SheetWords({
    required this.id,
    required this.title,
    this.text,
    this.textLines,
    this.notice,
    this.noticeIsError = true,
    this.body,
    this.bodyId,
    this.actions = const [],
    this.scroll,
  });

  final Object id;
  final String title;
  final String? text;

  /// How many lines a [text] that changes all the time keeps to, so that the
  /// sheet does not change its size with it.
  final int? textLines;

  /// What came of the last press, said in the sheet itself.
  final String? notice;
  final bool noticeIsError;
  final Widget? body;
  final Object? bodyId;

  /// The leading one first.
  final List<SheetAction> actions;

  /// Moves the words, for a sheet that turns to other long ones.
  final ScrollController? scroll;

  VoidCallback? get confirm {
    final lead = actions.firstOrNull;
    if (lead == null || lead.busy || lead.tone != SheetActionTone.main) {
      return null;
    }
    return lead.onPressed;
  }
}

TextStyle? _titleStyle(BuildContext context, double size) {
  final theme = Theme.of(context);
  return theme.textTheme.headlineSmall?.copyWith(
    fontSize: size,
    height: 1.16,
    fontWeight: FontWeight.w700,
    color: theme.colorScheme.onSurface,
  );
}

const _figures = [FontFeature.tabularFigures()];

class _Words extends StatelessWidget {
  const _Words({
    required this.words,
    required this.shape,
    required this.urgent,
  });

  final SheetWords words;
  final PictureSheetShape shape;
  final bool urgent;

  @override
  Widget build(BuildContext context) {
    final SheetWords(:text, :notice, :body, :actions) = words;
    final padding = shape.padding;
    final sides = EdgeInsets.symmetric(horizontal: padding.left);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      mainAxisAlignment: MainAxisAlignment.spaceBetween,
      children: [
        Flexible(
          child: ScrollEdgeFade(
            fadeContent: true,
            size: 28,
            child: SingleChildScrollView(
              controller: words.scroll,
              padding: sides.copyWith(top: padding.top),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  // A shorter text lets what follows come up with a spring.
                  EasedSize(
                    alignment: AlignmentDirectional.topStart,
                    clipBehavior: Clip.none,
                    child: StepSwap(
                      value: words.id,
                      step: 0,
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          Semantics(
                            header: true,
                            liveRegion: true,
                            child: Text(
                              words.title,
                              style: _titleStyle(
                                context,
                                shape.stacks ? 27 : 28,
                              ),
                            ),
                          ),
                          if (text != null && text.isNotEmpty) ...[
                            const SizedBox(height: 8),
                            Text(
                              text,
                              maxLines: words.textLines,
                              overflow: words.textLines == null
                                  ? null
                                  : TextOverflow.ellipsis,
                              style: promptMessageStyle(
                                context,
                              )?.copyWith(fontFeatures: _figures),
                            ),
                          ],
                        ],
                      ),
                    ),
                  ),
                  if (notice != null) ...[
                    const SizedBox(height: 10),
                    Semantics(
                      liveRegion: true,
                      child: Text(
                        notice,
                        style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                          color: words.noticeIsError
                              ? Theme.of(context).colorScheme.error
                              : Theme.of(context).colorScheme.primary,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ),
                  ],
                  StepSwap(
                    value: body == null ? null : words.bodyId ?? true,
                    step: 0,
                    child: body == null
                        ? const SizedBox(width: double.infinity)
                        : Padding(
                            padding: const EdgeInsets.only(top: 18),
                            child: body,
                          ),
                  ),
                ],
              ),
            ),
          ),
        ),
        Padding(
          padding: sides.copyWith(
            top: actions.isEmpty ? 14 : 24,
            bottom: padding.bottom,
          ),
          child: actions.isEmpty
              ? const SizedBox.shrink()
              : StepSwap(
                  value: [
                    for (final action in actions) action.label,
                  ].join('\n'),
                  step: 0,
                  alignment: AlignmentDirectional.bottomEnd,
                  child: shape.stacks || !_fitSideBySide(context)
                      ? _StackedActions(
                          actions: actions,
                          width: shape.wordsWidth,
                          urgent: urgent,
                        )
                      : Align(
                          alignment: AlignmentDirectional.centerEnd,
                          child: Wrap(
                            alignment: WrapAlignment.end,
                            spacing: 6,
                            runSpacing: 6,
                            children: [
                              for (final action in actions.reversed)
                                _ActionButton(
                                  action: action,
                                  height: 48,
                                  size: 15,
                                  urgent: urgent,
                                ),
                            ],
                          ),
                        ),
                ),
        ),
      ],
    );
  }

  /// Whether a wide sheet has its buttons at the end of a line. Two filled
  /// ones need all of them on it; a single one may stand under the quiet.
  bool _fitSideBySide(BuildContext context) {
    final actions = words.actions;
    final loud = actions.where(
      (action) => action.tone != SheetActionTone.quiet,
    );
    if (loud.length < 2) return true;
    final taken = [
      for (final action in actions)
        _labelWidth(context, action.label, 15) +
            (action.tone == SheetActionTone.quiet ? 28 : 48),
    ].reduce((a, b) => a + b);
    return taken + 6 * (actions.length - 1) <= shape.wordsWidth;
  }
}

double _labelWidth(BuildContext context, String label, double size) {
  final style = Theme.of(
    context,
  ).textTheme.labelLarge?.copyWith(fontSize: size, fontWeight: FontWeight.w600);
  final painter = TextPainter(
    text: TextSpan(text: label, style: style),
    textDirection: Directionality.of(context),
    textScaler: MediaQuery.textScalerOf(context),
    maxLines: 1,
  )..layout();
  final width = painter.width;
  painter.dispose();
  return width;
}

/// The buttons in their order, each over the whole width; quiet ones that
/// follow each other stand side by side where their words fit.
class _StackedActions extends StatelessWidget {
  const _StackedActions({
    required this.actions,
    required this.width,
    required this.urgent,
  });

  final List<SheetAction> actions;
  final double width;
  final bool urgent;

  bool _fit(BuildContext context, List<SheetAction> quiet) {
    final room = width / quiet.length - 28;
    return quiet.every(
      (action) => _labelWidth(context, action.label, 15.5) <= room,
    );
  }

  @override
  Widget build(BuildContext context) {
    final rows = <List<SheetAction>>[];
    for (final action in actions) {
      if (action.tone == SheetActionTone.quiet &&
          rows.lastOrNull?.last.tone == SheetActionTone.quiet) {
        rows.last.add(action);
      } else {
        rows.add([action]);
      }
    }
    Widget button(SheetAction action) => _ActionButton(
      action: action,
      height: action.tone == SheetActionTone.quiet ? 48 : 58,
      size: action.tone == SheetActionTone.quiet ? 15.5 : 17,
      urgent: urgent,
    );
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      spacing: 6,
      children: [
        for (final row in rows)
          if (row.length == 1)
            button(row.single)
          else if (_fit(context, row))
            Row(
              children: [
                for (final action in row) Expanded(child: button(action)),
              ],
            )
          else
            for (final action in row) button(action),
      ],
    );
  }
}

class _ActionButton extends StatelessWidget {
  const _ActionButton({
    required this.action,
    required this.height,
    required this.size,
    this.urgent = false,
  });

  final SheetAction action;
  final double height;
  final double size;
  final bool urgent;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final quiet = action.tone == SheetActionTone.quiet;
    final red = urgent && action.tone == SheetActionTone.main;
    return ExpressiveButton(
      onPressed: action.busy ? null : action.onPressed,
      text: quiet,
      tonal: action.tone == SheetActionTone.tonal,
      icon: action.busy
          ? const AppLoadingIndicator(size: 18, strokeWidth: 2)
          : null,
      style: ButtonStyle(
        minimumSize: WidgetStatePropertyAll(Size(48, height)),
        padding: WidgetStatePropertyAll(
          EdgeInsets.symmetric(
            horizontal: quiet ? 14 : math.min(25, height * .5),
            vertical: 6,
          ),
        ),
        backgroundColor: red ? WidgetStatePropertyAll(scheme.error) : null,
        foregroundColor: red ? WidgetStatePropertyAll(scheme.onError) : null,
        textStyle: WidgetStatePropertyAll(
          theme.textTheme.labelLarge?.copyWith(
            fontSize: size,
            fontWeight: FontWeight.w600,
          ),
        ),
      ),
      child: Text(action.label, textAlign: TextAlign.center),
    );
  }
}

/// The words of the small card in a window's corner.
class _CompactWords extends StatelessWidget {
  const _CompactWords({required this.words, required this.onClose});

  final SheetWords words;
  final VoidCallback? onClose;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final onClose = this.onClose;
    return Stack(
      children: [
        Padding(
          padding: const EdgeInsetsDirectional.fromSTEB(18, 18, 14, 12),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Flexible(
                child: SingleChildScrollView(
                  physics: const NeverScrollableScrollPhysics(),
                  child: StepSwap(
                    value: words.id,
                    step: 0,
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Padding(
                          padding: const EdgeInsetsDirectional.only(end: 26),
                          child: Semantics(
                            liveRegion: true,
                            child: Text(
                              words.title,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: _titleStyle(context, 17.5),
                            ),
                          ),
                        ),
                        const SizedBox(height: 4),
                        Text(
                          words.notice ?? words.text ?? '',
                          maxLines: 3,
                          overflow: TextOverflow.ellipsis,
                          style: theme.textTheme.bodyMedium?.copyWith(
                            fontSize: 14,
                            height: 1.35,
                            fontFeatures: _figures,
                            color: words.notice != null && words.noticeIsError
                                ? theme.colorScheme.error
                                : theme.colorScheme.onSurfaceVariant,
                          ),
                        ),
                        const SizedBox(height: 10),
                      ],
                    ),
                  ),
                ),
              ),
              StepSwap(
                value: [
                  for (final action in words.actions) action.label,
                ].join('\n'),
                step: 0,
                alignment: AlignmentDirectional.bottomEnd,
                child: Align(
                  alignment: AlignmentDirectional.centerEnd,
                  child: Wrap(
                    alignment: WrapAlignment.end,
                    spacing: 2,
                    children: [
                      for (final action in words.actions.reversed)
                        _ActionButton(action: action, height: 40, size: 14.5),
                    ],
                  ),
                ),
              ),
            ],
          ),
        ),
        if (onClose != null)
          PositionedDirectional(
            top: 6,
            end: 6,
            child: AppIconButton(
              icon: const AppIcon(Icons.close_rounded, size: 19),
              tooltip: MaterialLocalizations.of(context).closeButtonTooltip,
              onPressed: onClose,
            ),
          ),
      ],
    );
  }
}

/// Behind the rows and tabs of a [PictureSheet]. On a dark card a settings
/// group is hardly to be seen.
Color sheetGroupColor(BuildContext context) {
  final theme = Theme.of(context);
  return theme.brightness == Brightness.dark && !materialPhoneLayout(context)
      ? theme.colorScheme.surfaceContainerHighest
      : settingsGroupColor(context);
}

/// A line of a [SheetRows]. With [note] it opens under a press, otherwise
/// [onTap] leads somewhere.
@immutable
class SheetRow {
  const SheetRow({
    required this.title,
    this.subtitle,
    this.note,
    this.icon,
    this.leads = false,
    this.accented = false,
    this.onTap,
  });

  final String title;
  final String? subtitle;
  final String? note;
  final IconData? icon;

  /// Whether an arrow says that it opens a page.
  final bool leads;
  final bool accented;
  final VoidCallback? onTap;
}

/// Connected rows in a [PictureSheet], of which one at a time is open.
class SheetRows extends StatefulWidget {
  const SheetRows({super.key, required this.rows});

  final List<SheetRow> rows;

  @override
  State<SheetRows> createState() => _SheetRowsState();
}

class _SheetRowsState extends State<SheetRows> {
  int? _open;

  @override
  Widget build(BuildContext context) => Column(
    mainAxisSize: MainAxisSize.min,
    crossAxisAlignment: CrossAxisAlignment.stretch,
    spacing: 3,
    children: [
      for (final (index, row) in widget.rows.indexed)
        _RowBox(
          row: row,
          index: index,
          first: index == 0,
          last: index == widget.rows.length - 1,
          open: _open == index,
          onTap: row.note == null
              ? row.onTap
              : () => setState(() => _open = _open == index ? null : index),
        ),
    ],
  );
}

class _RowBox extends StatelessWidget {
  const _RowBox({
    required this.row,
    required this.index,
    required this.first,
    required this.last,
    required this.open,
    required this.onTap,
  });

  final SheetRow row;
  final int index;
  final bool first;
  final bool last;
  final bool open;
  final VoidCallback? onTap;

  static const _marks = [
    SoftShape.cookie9,
    SoftShape.clover,
    SoftShape.sun,
    SoftShape.cookie4,
  ];

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final motion = AppMotion.surface(context);
    final fill = sheetGroupColor(context);
    final note = row.note;
    final icon = row.icon;
    final marked = icon != null || note != null;
    final trailing = note != null
        ? Icons.keyboard_arrow_down_rounded
        : row.leads
        ? Icons.arrow_forward_rounded
        : null;
    return Semantics(
      button: true,
      expanded: note == null ? null : open,
      child: TweenAnimationBuilder<double>(
        tween: Tween(end: open ? 1 : 0),
        duration: motion.duration,
        curve: motion.curve,
        builder: (context, on, child) {
          final inner = Radius.circular(mix(6, 16, on));
          const outer = Radius.circular(22);
          return ExpressivePressable(
            color: fill,
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.vertical(
                top: first ? outer : inner,
                bottom: last ? outer : inner,
              ),
            ),
            onTap: onTap,
            child: ConstrainedBox(
              constraints: const BoxConstraints(minHeight: 52),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                mainAxisAlignment: MainAxisAlignment.center,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Padding(
                    padding: EdgeInsetsDirectional.fromSTEB(
                      marked ? 16 : 18,
                      9,
                      14,
                      9,
                    ),
                    child: Row(
                      children: [
                        if (icon != null) ...[
                          AppIcon(icon, size: 21, color: scheme.primary),
                          const SizedBox(width: 13),
                        ] else if (note != null) ...[
                          SizedBox.square(
                            dimension: 22,
                            child: CustomPaint(
                              painter: _MarkPainter(
                                _marks[index % _marks.length],
                                Color.lerp(
                                  Color.lerp(fill, scheme.primary, .55),
                                  scheme.primary,
                                  on,
                                )!,
                                on,
                              ),
                            ),
                          ),
                          const SizedBox(width: 12),
                        ],
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                row.title,
                                style: theme.textTheme.titleSmall?.copyWith(
                                  fontSize: 15.5,
                                  height: 1.25,
                                  fontWeight: FontWeight.w600,
                                  color: row.accented
                                      ? scheme.primary
                                      : scheme.onSurface,
                                ),
                              ),
                              if (row.subtitle case final subtitle?)
                                Text(
                                  subtitle,
                                  style: theme.textTheme.bodySmall?.copyWith(
                                    fontSize: 13.5,
                                    color: scheme.onSurfaceVariant,
                                  ),
                                ),
                            ],
                          ),
                        ),
                        if (trailing != null) ...[
                          const SizedBox(width: 10),
                          Transform.rotate(
                            angle: on * math.pi,
                            child: AppIcon(
                              trailing,
                              size: 20,
                              color: row.accented
                                  ? scheme.primary
                                  : scheme.onSurfaceVariant,
                            ),
                          ),
                        ],
                      ],
                    ),
                  ),
                  ?child,
                ],
              ),
            ),
          );
        },
        child: note == null
            ? null
            : EasedSize(
                child: open
                    ? Padding(
                        padding: const EdgeInsetsDirectional.fromSTEB(
                          50,
                          0,
                          18,
                          14,
                        ),
                        child: Text(
                          note,
                          style: theme.textTheme.bodyMedium?.copyWith(
                            fontSize: 14.5,
                            height: 1.4,
                            color: scheme.onSurfaceVariant,
                          ),
                        ),
                      )
                    : const SizedBox(width: double.infinity),
              ),
      ),
    );
  }
}

/// The soft shape before a row, which turns as the row opens.
class _MarkPainter extends CustomPainter {
  const _MarkPainter(this.shape, this.color, this.open);

  final SoftShape shape;
  final Color color;
  final double open;

  @override
  void paint(Canvas canvas, Size size) => canvas.drawPath(
    placePath(
      shape.path,
      size.width / 2,
      size.height / 2,
      size.width / 2 * (.86 + .14 * open),
      open * 1.6,
    ),
    Paint()..color = color,
  );

  @override
  bool shouldRepaint(_MarkPainter oldDelegate) =>
      oldDelegate.shape != shape ||
      oldDelegate.color != color ||
      oldDelegate.open != open;
}

/// The bar of work on many songs, with what is done and the percent.
class SheetProgress extends StatelessWidget {
  const SheetProgress({
    super.key,
    required this.value,
    required this.label,
    this.semanticsLabel,
  });

  final double? value;

  /// Null for one song, which has nothing to count.
  final String? label;
  final String? semanticsLabel;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final value = this.value;
    final percent = value == null
        ? null
        : '${(value.clamp(0.0, 1.0) * 100).floor()}%';
    final style = theme.textTheme.bodyMedium?.copyWith(
      fontSize: 14.5,
      color: scheme.onSurfaceVariant,
      fontFeatures: _figures,
    );
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        AppProgressIndicator.linear(
          value: value,
          minHeight: 6,
          borderRadius: BorderRadius.circular(3),
          trackColor: scheme.surfaceContainerHighest,
          semanticsLabel: semanticsLabel,
          semanticsValue: percent,
        ),
        if (label case final label?) ...[
          const SizedBox(height: 10),
          Row(
            children: [
              Expanded(child: Text(label, style: style)),
              if (percent != null)
                Text(
                  percent,
                  style: style?.copyWith(
                    color: scheme.onSurface,
                    fontWeight: FontWeight.w600,
                  ),
                ),
            ],
          ),
        ],
      ],
    );
  }
}
