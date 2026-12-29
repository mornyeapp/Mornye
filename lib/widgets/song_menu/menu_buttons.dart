import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/services.dart' show HapticFeedback;
import 'package:material_ui/material_ui.dart';
import 'package:mornye/l10n/l10n.dart';
import 'package:mornye/theme/app_motion.dart';
import 'package:mornye/theme/app_tokens.dart';
import 'package:mornye/theme/material_motion.dart';
import 'package:mornye/widgets/app_icon.dart';
import 'package:mornye/widgets/desktop/context_menu.dart'
    show ContextMenuAction;
import 'package:mornye/widgets/expressive_button_group.dart';
import 'package:mornye/widgets/expressive_pressable.dart';
import 'package:mornye/widgets/player_artwork.dart';
import 'package:mornye/widgets/settings_group.dart' show settingsGroupColor;
import 'package:mornye/widgets/sheet_pages.dart' show SheetPageScope;
import 'package:mornye/widgets/song_menu/menu_accents.dart';
import 'package:mornye/widgets/song_menu/menu_kind.dart';

const _still = AppMotionSpec(Duration.zero, Curves.linear);

/// What a button says: the short word for the kinds whose rows read as a
/// sentence.
String menuButtonLabel(BuildContext context, ContextMenuAction action) {
  final l10n = context.l10n;
  return action.short ??
      switch (action.kind) {
        MenuKind.love =>
          action.checked ? l10n.songMenuLoved : l10n.songMenuLove,
        MenuKind.wishlist => l10n.collectionWishlist,
        MenuKind.addToPlaylist => l10n.collectionPlaylist,
        MenuKind.addToQueue => l10n.sectionPlaybackQueue,
        _ => action.label,
      };
}

/// The labelled buttons under a menu's header: the strong one in the
/// cover's colours, then the others as one connected group in which the
/// pressed one takes room from the rest.
class MenuButtonRow extends StatefulWidget {
  const MenuButtonRow({
    super.key,
    this.strong,
    required this.buttons,
    required this.onSelected,
  });

  final ContextMenuAction? strong;
  final List<ContextMenuAction> buttons;
  final ValueChanged<ContextMenuAction> onSelected;

  @override
  State<MenuButtonRow> createState() => _MenuButtonRowState();
}

class _MenuButtonRowState extends State<MenuButtonRow> {
  static const _strongShare = 0.33;

  // A motion change can replace the buttons inside ExpressiveButtonGroup.
  // Keep the pending action on the row until the check has had its moment.
  ContextMenuAction? _checked;
  Timer? _wait;
  Listenable? _pages;
  bool _animate = true;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _animate = MaterialMotionScope.allows(context, MaterialMotionTier.mid);
    if (!_animate && (_wait?.isActive ?? false)) {
      _wait!.cancel();
      WidgetsBinding.instance.addPostFrameCallback((_) => _answer());
    }
  }

  @override
  void didUpdateWidget(MenuButtonRow oldWidget) {
    super.didUpdateWidget(oldWidget);
    final kind = _checked?.kind;
    if (kind == null) return;
    // Live choices can change before the check has finished.
    final current = widget.strong?.kind == kind
        ? widget.strong
        : widget.buttons.where((action) => action.kind == kind).firstOrNull;
    if (current?.onSelected == null) {
      _stopWaiting();
      _checked = null;
    } else {
      _checked = current;
    }
  }

  @override
  void dispose() {
    _stopWaiting();
    super.dispose();
  }

  void _stopWaiting() {
    _wait?.cancel();
    _wait = null;
    _pages?.removeListener(_turned);
    _pages = null;
  }

  // A question can open on this same route while the check is showing.
  // Only that question can now answer the sheet.
  void _turned() {
    _stopWaiting();
    setState(() => _checked = null);
  }

  void _answer() {
    final checked = _checked;
    if (!mounted || checked == null) return;
    _stopWaiting();
    // Back may have dismissed the menu before the check was done.
    if (ModalRoute.isCurrentOf(context) == false) {
      setState(() => _checked = null);
      return;
    }
    widget.onSelected(checked);
  }

  void _tap(ContextMenuAction action) {
    if (_checked != null) return;
    final scope = context.getInheritedWidgetOfExactType<SheetPageScope>();
    if (scope != null && scope.pages.depth != scope.depth) return;
    if (!action.kind!.queues || !_animate) {
      widget.onSelected(action);
      return;
    }
    unawaited(HapticFeedback.lightImpact());
    setState(() => _checked = action);
    _pages = scope?.pages?..addListener(_turned);
    _wait = Timer(
      MotionPace.duration(const Duration(milliseconds: 260)),
      _answer,
    );
  }

  @override
  Widget build(BuildContext context) {
    final tokens = context.tokens;
    final strong = widget.strong;
    final buttons = widget.buttons;
    return LayoutBuilder(
      builder: (context, constraints) {
        final width = constraints.maxWidth - 2 * tokens.gapLg;
        final strongWidth = strong == null
            ? 0.0
            : buttons.isEmpty
            ? width
            : math.max(108.0, width * _strongShare);
        final rest = width - (strong == null ? 0 : strongWidth + tokens.gapSm);
        final each = buttons.isEmpty
            ? 0.0
            : (rest - 2 * (buttons.length - 1)) / buttons.length;
        final style = Theme.of(context).textTheme.labelMedium!;
        final lines = math.max(
          menuLabelLines(context, style, [
            for (final button in buttons) menuButtonLabel(context, button),
          ], each - 2 * _MenuButton.side),
          menuLabelLines(context, style, [
            if (strong != null) menuButtonLabel(context, strong),
          ], strongWidth - 2 * _MenuButton.side),
        );
        final line =
            MediaQuery.textScalerOf(context).scale(style.fontSize ?? 12) *
            (style.height ?? 1.33);
        final height = math.max(80.0, 24 + 6 + lines * line + 2 * 10);
        Widget button(ContextMenuAction action, int index, int count) =>
            SizedBox(
              height: height,
              child: _MenuButton(
                key: ValueKey('song-menu-${action.kind!.name}'),
                action: action,
                first: index == 0,
                last: index == count - 1,
                checking: action.kind == _checked?.kind,
                onSelected: _tap,
              ),
            );
        return Padding(
          padding: EdgeInsets.fromLTRB(tokens.gapLg, 0, tokens.gapLg, 6),
          child: Row(
            children: [
              if (strong != null)
                SizedBox(
                  width: strongWidth,
                  child: LiveAccents(child: button(strong, 0, 1)),
                ),
              if (strong != null && buttons.isNotEmpty)
                SizedBox(width: tokens.gapSm),
              if (buttons.isNotEmpty)
                Expanded(
                  child: ExpressiveButtonGroup(
                    spacing: 2,
                    flexible: {for (final (i, _) in buttons.indexed) i},
                    children: [
                      for (final (i, action) in buttons.indexed)
                        button(action, i, buttons.length),
                    ],
                  ),
                ),
            ],
          ),
        );
      },
    );
  }
}

/// One line for each of the [labels] side by side, or two for all where one
/// of them needs it, so the icons over them keep one height.
int menuLabelLines(
  BuildContext context,
  TextStyle style,
  List<String> labels,
  double width,
) {
  if (labels.isEmpty) return 1;
  final text = TextPainter(
    textDirection: Directionality.of(context),
    textScaler: MediaQuery.textScalerOf(context),
    maxLines: 1,
  );
  try {
    for (final label in labels) {
      text
        ..text = TextSpan(text: label, style: style)
        ..layout();
      if (text.width > width) return 2;
    }
    return 1;
  } finally {
    text.dispose();
  }
}

class _MenuButton extends StatelessWidget {
  const _MenuButton({
    super.key,
    required this.action,
    required this.first,
    required this.last,
    required this.checking,
    required this.onSelected,
  });

  final ContextMenuAction action;
  final bool first;
  final bool last;
  final bool checking;
  final ValueChanged<ContextMenuAction> onSelected;

  static const side = 6.0;

  void _tap() => onSelected(action);

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final strong = action.kind!.strong;
    final enabled = action.onSelected != null;
    final tokens = context.tokens;
    final outer = Radius.circular(strong ? tokens.radiusSheet : 22);
    final inner = strong ? outer : const Radius.circular(8);
    final foreground = strong ? scheme.onPrimary : scheme.onSurface;
    final label = menuButtonLabel(context, action);
    final filled =
        action.checked &&
        (action.kind == MenuKind.love || action.kind == MenuKind.wishlist);
    final content = ExpressivePressable(
      onTap: enabled ? _tap : null,
      color: strong ? scheme.primary : settingsGroupColor(context),
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadiusDirectional.horizontal(
          start: first ? outer : inner,
          end: last ? outer : inner,
        ),
      ),
      pressedShape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(strong ? 16 : 30),
      ),
      child: Stack(
        fit: StackFit.expand,
        children: [
          if (action.progress case final progress?)
            MenuFill(progress: progress, color: foreground),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: _MenuButton.side),
            child: Column(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                MenuPopIcon(
                  icon: checking ? Icons.check_rounded : action.icon,
                  size: strong ? 28 : 24,
                  color: filled && action.kind == MenuKind.love
                      ? scheme.error
                      : foreground,
                ),
                const SizedBox(height: 6),
                MenuChangingText(
                  label,
                  textAlign: TextAlign.center,
                  maxLines: 2,
                  style: theme.textTheme.labelMedium!.copyWith(
                    color: foreground,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
    return Semantics(
      button: true,
      enabled: enabled,
      toggled: action.stays ? action.checked : null,
      label: action.label,
      onTap: enabled ? _tap : null,
      excludeSemantics: true,
      child: Tooltip(
        message: action.label,
        excludeFromSemantics: true,
        // One that shows its own work is busy, not out of reach.
        child: Opacity(
          opacity: enabled || action.progress != null ? 1 : 0.38,
          child: content,
        ),
      ),
    );
  }
}

/// How far a download is, as a darker part of its button.
class MenuFill extends StatelessWidget {
  const MenuFill({super.key, required this.progress, required this.color});

  final double progress;
  final Color color;

  @override
  Widget build(BuildContext context) {
    final motion = MaterialMotionScope.allows(context, MaterialMotionTier.mid)
        ? AppMotion.effects(context, _still)
        : _still;
    // Both menu forms give the fill a tight box. Its progress only changes
    // how much is painted, not the size of the button.
    return TweenAnimationBuilder<double>(
      tween: Tween(end: progress.clamp(0.0, 1.0)),
      duration: motion.duration,
      curve: motion.curve,
      builder: (_, value, child) => Transform.scale(
        alignment: AlignmentDirectional.centerStart,
        scaleX: value.clamp(0.0, 1.0),
        child: child,
      ),
      child: ColoredBox(color: color.withValues(alpha: 0.16)),
    );
  }
}

/// An icon that pops as another takes its place.
class MenuPopIcon extends StatefulWidget {
  const MenuPopIcon({
    super.key,
    required this.icon,
    required this.size,
    required this.color,
  });

  final IconData icon;
  final double size;
  final Color color;

  @override
  State<MenuPopIcon> createState() => _MenuPopIconState();
}

class _MenuPopIconState extends State<MenuPopIcon>
    with SingleTickerProviderStateMixin {
  static const _from = 0.55;

  late final _pop = AnimationController.unbounded(vsync: this, value: 1);

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_pop.isAnimating &&
        !MaterialMotionScope.allows(context, MaterialMotionTier.mid)) {
      _pop.value = 1;
    }
  }

  @override
  void didUpdateWidget(MenuPopIcon oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.icon == widget.icon ||
        !MaterialMotionScope.allows(context, MaterialMotionTier.mid)) {
      return;
    }
    final motion = AppMotion.spatialFast(context, _still);
    if (motion.duration == Duration.zero) return;
    _pop.value = _from;
    unawaited(
      _pop.animateTo(1, duration: motion.duration, curve: Curves.easeOutBack),
    );
  }

  @override
  void dispose() {
    _pop.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => ScaleTransition(
    scale: _pop,
    child: AppIcon(widget.icon, size: widget.size, color: widget.color),
  );
}

/// A label whose next words rise in as the last ones leave.
class MenuChangingText extends StatelessWidget {
  const MenuChangingText(
    this.text, {
    super.key,
    required this.style,
    this.maxLines = 1,
    this.textAlign = TextAlign.start,
  });

  final String text;
  final TextStyle style;
  final int maxLines;
  final TextAlign textAlign;

  @override
  Widget build(BuildContext context) {
    final label = Text(
      text,
      key: ValueKey(text),
      style: style,
      maxLines: maxLines,
      overflow: TextOverflow.ellipsis,
      textAlign: textAlign,
    );
    if (!MaterialMotionScope.allows(context, MaterialMotionTier.mid)) {
      return label;
    }
    final motion = AppMotion.effects(context, _still);
    return AnimatedSwitcher(
      duration: motion.duration,
      layoutBuilder: (current, previous) => Stack(
        alignment: textAlign == TextAlign.center
            ? Alignment.center
            : AlignmentDirectional.centerStart,
        children: [...previous, ?current],
      ),
      transitionBuilder: (child, animation) => FadeTransition(
        opacity: animation.drive(CurveTween(curve: const Interval(0.4, 1))),
        child: SlideTransition(
          position: Tween(
            begin: const Offset(0, 0.5),
            end: Offset.zero,
          ).chain(CurveTween(curve: motion.curve)).animate(animation),
          child: child,
        ),
      ),
      child: label,
    );
  }
}

/// Two by two: what has a name or a value of its own, such as the album of
/// a song or the speed it plays at. A last one alone takes the whole line.
class MenuTiles extends StatelessWidget {
  const MenuTiles({super.key, required this.tiles, required this.onSelected});

  final List<ContextMenuAction> tiles;
  final ValueChanged<ContextMenuAction> onSelected;

  @override
  Widget build(BuildContext context) {
    final tokens = context.tokens;
    final rows = (tiles.length + 1) ~/ 2;
    final outer = Radius.circular(tokens.radiusCard);
    const inner = Radius.circular(4);
    return Padding(
      padding: EdgeInsets.fromLTRB(tokens.gapLg, 4, tokens.gapLg, 6),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          for (var row = 0; row < rows; row++) ...[
            if (row > 0) const SizedBox(height: 2),
            IntrinsicHeight(
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  for (var column = 0; column < 2; column++)
                    if (row * 2 + column < tiles.length) ...[
                      if (column > 0) const SizedBox(width: 2),
                      Expanded(
                        child: () {
                          final alone = row * 2 + 1 == tiles.length;
                          final start = column == 0;
                          final end = column == 1 || alone;
                          final action = tiles[row * 2 + column];
                          final tile = _MenuTile(
                            action: action,
                            onSelected: onSelected,
                            radius: BorderRadiusDirectional.only(
                              topStart: row == 0 && start ? outer : inner,
                              topEnd: row == 0 && end ? outer : inner,
                              bottomStart: row == rows - 1 && start
                                  ? outer
                                  : inner,
                              bottomEnd: row == rows - 1 && end ? outer : inner,
                            ),
                          );
                          // One that turns on in place keeps its press.
                          return action.checked || action.stays
                              ? LiveAccents(active: action.checked, child: tile)
                              : tile;
                        }(),
                      ),
                    ],
                ],
              ),
            ),
          ],
        ],
      ),
    );
  }
}

class _MenuTile extends StatelessWidget {
  const _MenuTile({
    required this.action,
    required this.onSelected,
    required this.radius,
  });

  final ContextMenuAction action;
  final ValueChanged<ContextMenuAction> onSelected;
  final BorderRadiusGeometry radius;

  static const _art = 38.0;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final enabled = action.onSelected != null;
    final on = action.checked;
    final foreground = on ? scheme.onSecondaryContainer : scheme.onSurface;
    final quiet = on ? scheme.onSecondaryContainer : scheme.onSurfaceVariant;
    final art = action.art;
    final icon = AppIcon(action.icon, color: quiet);
    return Semantics(
      button: true,
      enabled: enabled,
      toggled: action.stays ? on : null,
      child: Opacity(
        opacity: enabled ? 1 : 0.38,
        child: ExpressivePressable(
          onTap: enabled ? () => onSelected(action) : null,
          color: on ? scheme.secondaryContainer : settingsGroupColor(context),
          shape: RoundedRectangleBorder(borderRadius: radius),
          pressedShape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(30),
          ),
          child: ConstrainedBox(
            constraints: const BoxConstraints(minHeight: 62),
            child: Padding(
              padding: EdgeInsets.symmetric(
                horizontal: art == null ? 14 : 12,
                vertical: 8,
              ),
              child: Row(
                children: [
                  if (art == null)
                    icon
                  else
                    ClipRRect(
                      borderRadius: BorderRadius.circular(8),
                      child: SizedBox.square(
                        dimension: _art,
                        child: PlayerArtwork(
                          artUri: art,
                          colorScheme: scheme,
                          cacheWidth:
                              (_art * MediaQuery.devicePixelRatioOf(context))
                                  .round(),
                          iconSize: 20,
                        ),
                      ),
                    ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      mainAxisAlignment: MainAxisAlignment.center,
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          action.short ?? action.label,
                          style: theme.textTheme.titleSmall?.copyWith(
                            color: foreground,
                          ),
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                        ),
                        if (action.value case final value?)
                          MenuChangingText(
                            value,
                            style: theme.textTheme.bodySmall!.copyWith(
                              color: quiet,
                            ),
                          ),
                      ],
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
}
