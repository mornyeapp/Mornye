import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mornye/widgets/app_icon.dart';
import 'package:mornye/widgets/tv/tv_room.dart';
import 'package:mornye/widgets/tv_navigation.dart';

/// The parts of a page, over its top. The one the remote is on opens.
class TvTabs extends StatefulWidget {
  const TvTabs({
    super.key,
    required this.labels,
    required this.selected,
    required this.onSelected,
    this.focusNode,
  });

  final List<String> labels;
  final int selected;
  final ValueChanged<int> onSelected;
  final FocusNode? focusNode;

  @override
  State<TvTabs> createState() => _TvTabsState();
}

class _TvTabsState extends State<TvTabs> {
  bool _focused = false;

  KeyEventResult _onKey(FocusNode node, KeyEvent event) {
    if (event is KeyUpEvent) return KeyEventResult.ignored;
    final step = switch (event.logicalKey) {
      LogicalKeyboardKey.arrowLeft => -1,
      LogicalKeyboardKey.arrowRight => 1,
      _ => 0,
    };
    final next = widget.selected + step;
    if (step == 0 || next < 0 || next >= widget.labels.length) {
      return step != 0 && event is KeyRepeatEvent
          ? KeyEventResult.handled
          : KeyEventResult.ignored;
    }
    widget.onSelected(next);
    return KeyEventResult.handled;
  }

  @override
  Widget build(BuildContext context) {
    final ink = TvInk.of(context);
    final fade = tvFade(context);
    return TvFocusable(
      focusNode: widget.focusNode,
      drawsFocus: true,
      onKeyEvent: _onKey,
      onFocusChange: (focused) => setState(() => _focused = focused),
      onPressed: () {},
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          for (final (index, label) in widget.labels.indexed)
            Semantics(
              button: true,
              selected: index == widget.selected,
              label: label,
              onTap: () => widget.onSelected(index),
              excludeSemantics: true,
              child: GestureDetector(
                onTap: () => widget.onSelected(index),
                child: AnimatedContainer(
                  duration: fade.duration,
                  curve: fade.curve,
                  height: 44,
                  alignment: Alignment.center,
                  padding: const EdgeInsets.symmetric(horizontal: 18),
                  margin: const EdgeInsets.only(right: 4),
                  decoration: ShapeDecoration(
                    shape: const StadiumBorder(),
                    color: index != widget.selected
                        ? ink.selected.withValues(alpha: 0)
                        : (_focused ? ink.focus : ink.selected),
                  ),
                  child: Text(
                    label,
                    maxLines: 1,
                    style: tvText(
                      context,
                      20,
                      height: 26,
                      weight: FontWeight.w600,
                      color: index != widget.selected
                          ? ink.quiet
                          : (_focused ? ink.onFocus : ink.on),
                    ),
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  }
}

/// A button for the remote: with a label a pill, without one a circle.
class TvButton extends StatefulWidget {
  const TvButton({
    super.key,
    required this.icon,
    this.label,
    required this.tooltip,
    required this.onPressed,
    this.onMenu,
    this.focusNode,
    this.onKeyEvent,
    this.autofocus = false,
    this.on = false,
    this.filled = true,
    this.size = const Size(52, 48),
    this.iconSize = 24,
    this.glyph,
  });

  final IconData icon;

  /// Drawn in place of [icon], such as a speed.
  final Widget Function(Color color)? glyph;
  final String? label;

  /// What a screen reader says.
  final String tooltip;
  final VoidCallback? onPressed;
  final VoidCallback? onMenu;
  final FocusNode? focusNode;
  final FocusOnKeyEventCallback? onKeyEvent;
  final bool autofocus;

  /// Switched on, such as a loved song: the symbol takes the cover's colour
  /// and fills.
  final bool on;

  /// Whether it has a ground while the remote is elsewhere.
  final bool filled;
  final Size size;
  final double iconSize;

  @override
  State<TvButton> createState() => _TvButtonState();
}

class _TvButtonState extends State<TvButton> {
  bool _focused = false;

  @override
  Widget build(BuildContext context) {
    final ink = TvInk.of(context);
    final fade = tvFade(context);
    final move = tvMoveFast(context);
    final color = _focused ? ink.onFocus : ink.on;
    final enabled = widget.onPressed != null;
    Widget icon(Color color) =>
        widget.glyph?.call(color) ??
        AppIcon(
          widget.icon,
          size: widget.iconSize,
          color: color.withValues(alpha: enabled ? color.a : 0.4),
          fill: widget.on ? 1 : null,
        );
    return Semantics(
      button: true,
      enabled: enabled,
      toggled: widget.on ? true : null,
      label: widget.tooltip,
      onTap: widget.onPressed,
      excludeSemantics: true,
      child: TvFocusable(
        focusNode: widget.focusNode,
        autofocus: widget.autofocus,
        drawsFocus: true,
        onKeyEvent: widget.onKeyEvent,
        onFocusChange: (focused) => setState(() => _focused = focused),
        onPressed: widget.onPressed ?? () {},
        onMenu: widget.onMenu,
        child: GestureDetector(
          onTap: widget.onPressed,
          child: AnimatedScale(
            scale: _focused ? 1.05 : 1,
            duration: move.duration,
            curve: move.curve,
            child: AnimatedContainer(
              duration: fade.duration,
              curve: fade.curve,
              height: widget.size.height,
              constraints: BoxConstraints(minWidth: widget.size.width),
              padding: widget.label == null
                  ? EdgeInsets.zero
                  : const EdgeInsets.fromLTRB(18, 0, 24, 0),
              alignment: widget.label == null ? Alignment.center : null,
              width: widget.label == null ? widget.size.width : null,
              decoration: ShapeDecoration(
                shape: const StadiumBorder(),
                color: _focused
                    ? ink.focus
                    : ink.fill.withValues(
                        alpha: widget.filled ? ink.fill.a : 0,
                      ),
              ),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  if (widget.on && !_focused)
                    ValueListenableBuilder(
                      valueListenable: TvRoom.toneOf(context),
                      builder: (context, tone, _) => icon(tone.accent),
                    )
                  else
                    icon(color),
                  if (widget.label case final label?) ...[
                    const SizedBox(width: 10),
                    Text(
                      label,
                      maxLines: 1,
                      style: tvText(
                        context,
                        18,
                        weight: FontWeight.w600,
                        color: color,
                      ),
                    ),
                  ],
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// Something to do on an empty page.
typedef TvEmptyAction = ({IconData icon, String label, VoidCallback onPressed});

/// A page with nothing in it yet, and what to do about it.
class TvEmpty extends StatelessWidget {
  const TvEmpty({
    super.key,
    required this.icon,
    required this.title,
    this.message,
    this.actions = const [],
    this.focusNode,
    this.autofocus = true,
  });

  final IconData icon;
  final String title;
  final String? message;
  final List<TvEmptyAction> actions;
  final FocusNode? focusNode;

  /// Whether the first action takes the remote at once.
  final bool autofocus;

  @override
  Widget build(BuildContext context) {
    final ink = TvInk.of(context);
    return Align(
      alignment: Alignment.centerLeft,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(tvContentStart, 40, 48, 40),
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 640),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              AppIcon(icon, size: 56, color: ink.quiet),
              const SizedBox(height: 20),
              Text(
                title,
                style: tvText(context, 33, height: 38, weight: FontWeight.w700),
              ),
              if (message case final message?) ...[
                const SizedBox(height: 8),
                Text(
                  message,
                  style: tvText(context, 18, height: 25, color: ink.quiet),
                ),
              ],
              if (actions.isNotEmpty) ...[
                const SizedBox(height: 24),
                Wrap(
                  spacing: 12,
                  runSpacing: 12,
                  children: [
                    for (final (index, action) in actions.indexed)
                      TvButton(
                        icon: action.icon,
                        label: action.label,
                        tooltip: action.label,
                        onPressed: action.onPressed,
                        focusNode: index == 0 ? focusNode : null,
                        autofocus: autofocus && index == 0,
                      ),
                  ],
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}
