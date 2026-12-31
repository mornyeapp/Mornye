import 'dart:async';

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mornye/l10n/l10n.dart';
import 'package:mornye/theme/material_motion.dart';
import 'package:mornye/widgets/app_icon.dart';
import 'package:mornye/widgets/tv/tv_room.dart';
import 'package:mornye/widgets/tv_navigation.dart';

/// The letters of the search, for a remote. One stop, with a place of its
/// own inside. A keyboard types into it as well.
class TvSearchPad extends StatefulWidget {
  const TvSearchPad({
    super.key,
    required this.focusNode,
    required this.onType,
    required this.onErase,
    required this.onClear,
    required this.onKeyboard,
    required this.onLeave,
  });

  final FocusNode focusNode;
  final ValueChanged<String> onType;
  final VoidCallback onErase;

  /// The eraser held down.
  final VoidCallback onClear;

  /// Opens the system's keyboard.
  final VoidCallback onKeyboard;

  /// Right of the last column.
  final VoidCallback onLeave;

  @override
  State<TvSearchPad> createState() => _TvSearchPadState();
}

class _TvSearchPadState extends State<TvSearchPad> {
  static const _letters = 'abcdefghijklmnopqrstuvwxyz0123456789';
  static const _columns = 6;
  static const _step = 50.0;
  static const _space = 36;
  static const _erase = 37;
  static const _keyboard = 38;

  final _at = ValueNotifier(0);
  final _focused = ValueNotifier(false);

  @override
  void dispose() {
    _at.dispose();
    _focused.dispose();
    super.dispose();
  }

  void _press([int? key]) {
    switch (key ?? _at.value) {
      case _space:
        widget.onType(' ');
      case _erase:
        widget.onErase();
      case _keyboard:
        widget.onKeyboard();
      case final letter:
        widget.onType(_letters[letter]);
    }
  }

  void _tap(int key) {
    _at.value = key;
    widget.focusNode.requestFocus();
    _press(key);
  }

  KeyEventResult _onKey(FocusNode node, KeyEvent event) {
    if (event is KeyUpEvent) return KeyEventResult.ignored;
    final at = _at.value;
    final low = at >= _space;
    final column = at % _columns;
    final held = event is KeyRepeatEvent;
    // A held arrow stops at the edge of the pad.
    final edge = held ? KeyEventResult.handled : KeyEventResult.ignored;
    switch (event.logicalKey) {
      case LogicalKeyboardKey.arrowLeft:
        if (low ? at == _space : column == 0) return edge;
        _at.value = at - 1;
      case LogicalKeyboardKey.arrowRight:
        if (low ? at < _keyboard : column < _columns - 1) {
          _at.value = at + 1;
        } else if (!held) {
          widget.onLeave();
        }
      case LogicalKeyboardKey.arrowUp:
        if (!low && at < _columns) return edge;
        _at.value = switch (at) {
          _space => 30,
          _erase => 33,
          _keyboard => 35,
          _ => at - _columns,
        };
      case LogicalKeyboardKey.arrowDown:
        if (low) return edge;
        _at.value = at + _columns < _space
            ? at + _columns
            : column < 3
            ? _space
            : column < 5
            ? _erase
            : _keyboard;
      case LogicalKeyboardKey.backspace:
        widget.onErase();
      default:
        final typed = event.character;
        if (typed == null ||
            typed.isEmpty ||
            typed.codeUnits.any((unit) => unit < 0x20 || unit == 0x7f) ||
            HardwareKeyboard.instance.isControlPressed ||
            HardwareKeyboard.instance.isMetaPressed) {
          return KeyEventResult.ignored;
        }
        widget.onType(typed);
    }
    return KeyEventResult.handled;
  }

  @override
  Widget build(BuildContext context) {
    final words = MaterialLocalizations.of(context);
    String nameOf(int key) => switch (key) {
      _space => words.keyboardKeySpace,
      _erase => context.l10n.dialogDelete,
      _keyboard => words.inputTimeModeButtonLabel,
      _ => _letters[key],
    };
    Widget key(int index, double left, double top, double width) => Positioned(
      left: left,
      top: top,
      width: width,
      height: 44,
      child: _PadKey(
        index: index,
        at: _at,
        focused: _focused,
        onTap: () => _tap(index),
        child: switch (index) {
          _erase => const _PadIcon(Icons.backspace_outlined),
          _keyboard => const _PadIcon(Icons.keyboard_outlined),
          _ => Text(nameOf(index), maxLines: 1),
        },
      ),
    );
    return ListenableBuilder(
      listenable: Listenable.merge([_at, _focused]),
      builder: (context, child) => Semantics(
        container: true,
        button: true,
        liveRegion: _focused.value,
        label: nameOf(_at.value),
        onTap: _press,
        child: TvFocusable(
          focusNode: widget.focusNode,
          autofocus: true,
          drawsFocus: true,
          onKeyEvent: _onKey,
          onFocusChange: (focused) => _focused.value = focused,
          onPressed: _press,
          onMenu: _at.value == _erase ? widget.onClear : null,
          child: child!,
        ),
      ),
      child: ExcludeSemantics(
        child: SizedBox(
          width: _step * _columns - 6,
          height: 352,
          child: Stack(
            clipBehavior: Clip.none,
            children: [
              for (var i = 0; i < _letters.length; i++)
                key(i, i % _columns * _step, i ~/ _columns * _step, 44),
              key(_space, 0, 308, 144),
              key(_erase, 150, 308, 94),
              key(_keyboard, 250, 308, 44),
            ],
          ),
        ),
      ),
    );
  }
}

class _PadIcon extends StatelessWidget {
  const _PadIcon(this.icon);

  final IconData icon;

  @override
  Widget build(BuildContext context) =>
      AppIcon(icon, size: 23, color: DefaultTextStyle.of(context).style.color);
}

/// One key. Only the two a step changes build again.
class _PadKey extends StatefulWidget {
  const _PadKey({
    required this.index,
    required this.at,
    required this.focused,
    required this.onTap,
    required this.child,
  });

  final int index;
  final ValueNotifier<int> at;
  final ValueNotifier<bool> focused;
  final VoidCallback onTap;
  final Widget child;

  @override
  State<_PadKey> createState() => _PadKeyState();
}

class _PadKeyState extends State<_PadKey> {
  late bool _focused = _now;

  bool get _now => widget.focused.value && widget.at.value == widget.index;

  @override
  void initState() {
    super.initState();
    widget.at.addListener(_follow);
    widget.focused.addListener(_follow);
  }

  void _follow() {
    if (_now != _focused) setState(() => _focused = _now);
  }

  @override
  void dispose() {
    widget.at.removeListener(_follow);
    widget.focused.removeListener(_follow);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final ink = TvInk.of(context);
    final fade = tvFade(context);
    final move = tvMoveFast(context);
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: widget.onTap,
      child: AnimatedScale(
        scale: _focused ? 1.12 : 1,
        duration: move.duration,
        curve: move.curve,
        child: AnimatedContainer(
          duration: fade.duration,
          curve: fade.curve,
          alignment: Alignment.center,
          decoration: BoxDecoration(
            color: _focused ? ink.focus : ink.fill,
            borderRadius: BorderRadius.circular(_focused ? 16 : 12),
          ),
          child: DefaultTextStyle(
            style: tvText(
              context,
              widget.index < 36 ? 21 : 17,
              weight: FontWeight.w600,
              color: _focused ? ink.onFocus : ink.on,
            ),
            child: widget.child,
          ),
        ),
      ),
    );
  }
}

/// The blinking line after what was typed.
class TvSearchCaret extends StatefulWidget {
  const TvSearchCaret({super.key});

  @override
  State<TvSearchCaret> createState() => _TvSearchCaretState();
}

class _TvSearchCaretState extends State<TvSearchCaret> {
  static const _on = Duration(milliseconds: 600);
  static const _off = Duration(milliseconds: 500);

  Timer? _next;
  bool _shown = true;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _next?.cancel();
    _shown = true;
    final still =
        MaterialMotionScope.reduced(context) ||
        !TickerMode.valuesOf(context).enabled ||
        ModalRoute.isCurrentOf(context) == false;
    if (!still) _next = Timer(_on, _blink);
  }

  void _blink() {
    setState(() => _shown = !_shown);
    _next = Timer(_shown ? _on : _off, _blink);
  }

  @override
  void dispose() {
    _next?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => ValueListenableBuilder(
    valueListenable: TvRoom.toneOf(context),
    builder: (context, tone, _) => SizedBox(
      width: 3,
      height: 34,
      child: DecoratedBox(
        decoration: BoxDecoration(
          color: tone.accent.withValues(alpha: _shown ? 1 : 0),
          borderRadius: BorderRadius.circular(2),
        ),
      ),
    ),
  );
}
