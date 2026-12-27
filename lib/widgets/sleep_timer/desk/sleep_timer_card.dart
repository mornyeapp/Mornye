import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/rendering.dart' show OverflowBoxFit;
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mornye/l10n/l10n.dart';
import 'package:mornye/providers/music_player_provider.dart';
import 'package:mornye/theme/app_motion.dart';
import 'package:mornye/widgets/player_kinds/player_kind_state.dart';
import 'package:mornye/widgets/player_kinds/player_sleep_timer.dart';
import 'package:mornye/widgets/sleep_timer/desk/sleep_dial.dart';
import 'package:mornye/widgets/sleep_timer/sleep_flower.dart';
import 'package:mornye/widgets/sleep_timer/sleep_timer_choices.dart';
import 'package:mornye/widgets/sleep_timer/sleep_timer_pill.dart';
import 'package:mornye/widgets/sleep_timer/sleep_timer_reading.dart';

/// The sleep timer on a computer: the phone's flower in a small card, turned
/// by the wheel, a drag, the arrows or typed minutes. It needs no OK, the
/// timer counts from the moment the hand lets go.
class SleepTimerCard extends ConsumerStatefulWidget {
  const SleepTimerCard({
    super.key,
    required this.room,
    required this.lying,
    required this.onClose,
  });

  /// The space the card may take, its [widthFor] wide.
  final Size room;

  /// Whether the flower lies beside its choices, for want of height.
  final bool lying;
  final VoidCallback onClose;

  static const double width = 340;
  static const double _lyingWidth = 600;

  /// Less width than this has no room for the choices beside a flower.
  static const double _leastLying = 480;

  static bool liesIn(BuildContext context, Size room) =>
      room.width >= _leastLying &&
      room.height <
          _smallestFlower +
              200 *
                  math.max(1, MediaQuery.textScalerOf(context).scale(14) / 14);

  static double widthFor(Size room, {required bool lying}) =>
      math.min(lying ? _lyingWidth : width, room.width);

  /// The whole flower's side, with every petal of an hour 104 long.
  static const double _flowerSide = 237;
  static const double _smallestFlower = 150;

  @override
  ConsumerState<SleepTimerCard> createState() => SleepTimerCardState();
}

class SleepTimerCardState extends ConsumerState<SleepTimerCard> {
  /// A digit this soon after the last one belongs to the same number.
  static const _typing = Duration(milliseconds: 1100);

  static const _pad = 18.0;
  static const _corners = BorderRadius.all(Radius.circular(28));

  final _flower = GlobalKey();
  final _focus = FocusScopeNode(debugLabel: 'SleepTimerCard');
  int _bumps = 0;
  int _hovered = 0;
  int? _turned;
  String _typed = '';
  Timer? _typingEnds;

  /// The flower is on its way to the pill and leaves its place here empty.
  bool _flown = false;

  MusicPlayerController get _player => ref.read(musicPlayerControllerProvider);

  SleepTimerReading get _reading => SleepTimerReading(
    _player,
    turned: _turned,
    rest: ref.read(playerSleepRestProvider),
  );

  @override
  void initState() {
    super.initState();
    // The card itself takes the keys, no button in it: Space still plays and
    // pauses.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _focus.requestFocus();
    });
  }

  @override
  void dispose() {
    _typingEnds?.cancel();
    _focus.dispose();
    super.dispose();
  }

  /// Hands a running timer's flower to the pill as the card leaves.
  void leave() {
    _typingEnds?.cancel();
    final flown = SleepTimerPill.takeFlower(
      context,
      overlay: Overlay.of(context),
      flower: _flower.currentContext?.findRenderObject(),
      reading: _reading,
      rim: _fill(context),
      bud: SleepFlowerBud.long,
    );
    setState(() {
      _hovered = 0;
      _flown = flown;
    });
  }

  /// Back before it was gone.
  void stay() {
    _focus.requestFocus();
    setState(() => _flown = false);
  }

  static Color _fill(BuildContext context) =>
      Theme.of(context).colorScheme.surfaceContainerHigh;

  // ---- setting it

  void _set(int minutes, {bool typed = false}) {
    if (!typed) _typed = '';
    if (minutes > 0) {
      _player.setSleepTimer(Duration(minutes: minutes));
    } else if (_reading.runs) {
      _player.cancelSleepTimer();
    }
    setState(() {
      _turned = null;
      _hovered = 0;
      _bumps++;
    });
  }

  void _run(VoidCallback set) {
    _typed = '';
    set();
    setState(() => _bumps++);
  }

  void _step(int petals) =>
      _set(SleepTimerReading.step(_reading.minutesLeft ?? 0, petals));

  void _type(String digits) {
    _typed = digits;
    _typingEnds?.cancel();
    _typingEnds = Timer(_typing, () => _typed = '');
    final minutes = math.min(int.tryParse(digits) ?? 0, sleepFlowerMaxMinutes);
    if (minutes == sleepFlowerMaxMinutes) _typed = '$minutes';
    _set(minutes, typed: true);
  }

  static final _digits = {
    for (final (index, key) in const [
      LogicalKeyboardKey.numpad0,
      LogicalKeyboardKey.numpad1,
      LogicalKeyboardKey.numpad2,
      LogicalKeyboardKey.numpad3,
      LogicalKeyboardKey.numpad4,
      LogicalKeyboardKey.numpad5,
      LogicalKeyboardKey.numpad6,
      LogicalKeyboardKey.numpad7,
      LogicalKeyboardKey.numpad8,
      LogicalKeyboardKey.numpad9,
    ].indexed)
      key: '$index',
    for (final (index, key) in const [
      LogicalKeyboardKey.digit0,
      LogicalKeyboardKey.digit1,
      LogicalKeyboardKey.digit2,
      LogicalKeyboardKey.digit3,
      LogicalKeyboardKey.digit4,
      LogicalKeyboardKey.digit5,
      LogicalKeyboardKey.digit6,
      LogicalKeyboardKey.digit7,
      LogicalKeyboardKey.digit8,
      LogicalKeyboardKey.digit9,
    ].indexed)
      key: '$index',
  };

  KeyEventResult _onKey(FocusNode node, KeyEvent event) {
    final keyboard = HardwareKeyboard.instance;
    if (event is KeyUpEvent ||
        keyboard.isControlPressed ||
        keyboard.isMetaPressed ||
        keyboard.isAltPressed) {
      return KeyEventResult.ignored;
    }
    final key = event.logicalKey;
    final rtl = Directionality.of(context) == TextDirection.rtl;
    final petals = switch (key) {
      LogicalKeyboardKey.arrowUp => 1,
      LogicalKeyboardKey.arrowDown => -1,
      LogicalKeyboardKey.arrowRight => rtl ? -1 : 1,
      LogicalKeyboardKey.arrowLeft => rtl ? 1 : -1,
      _ => 0,
    };
    if (petals != 0) {
      _step(petals * (keyboard.isShiftPressed ? 3 : 1));
      return KeyEventResult.handled;
    }
    // Some keyboards type digits with Shift, so the character counts too.
    final digit =
        _digits[key] ??
        (event.character?.length == 1 && int.tryParse(event.character!) != null
            ? event.character
            : null);
    if (digit != null) {
      if (event is KeyDownEvent) _type(_typed + digit);
      return KeyEventResult.handled;
    }
    switch (key) {
      case LogicalKeyboardKey.backspace || LogicalKeyboardKey.delete:
        _type(_typed.isEmpty ? '' : _typed.substring(0, _typed.length - 1));
        return KeyEventResult.handled;
      case LogicalKeyboardKey.escape:
        widget.onClose();
        return KeyEventResult.handled;
      // On a button it presses that one.
      case LogicalKeyboardKey.enter || LogicalKeyboardKey.numpadEnter
          when _focus.hasPrimaryFocus:
        widget.onClose();
        return KeyEventResult.handled;
    }
    return KeyEventResult.ignored;
  }

  // ---- what it says

  /// What the timer does now, or what to do while it is off.
  String _line(BuildContext context, SleepTimerReading reading) {
    final l10n = context.l10n;
    final kind = ref.read(playerMediaKindProvider);
    return reading.stopsAt(context, kind) ??
        (reading.runs
            ? playerSleepTimerSubtitle(context, _player, kind: kind)
            : null) ??
        l10n.nowPlayingSleepTimerWheelHint;
  }

  /// What a click on the petal under the pointer would give.
  String? _preview(BuildContext context, SleepTimerReading reading) =>
      _hovered == 0 || _turned != null || _hovered == reading.minutesLeft
      ? null
      : context.l10n.nowPlayingSleepTimerPreview(
          _hovered,
          sleepTimerClock(
            context,
            DateTime.now().add(Duration(minutes: _hovered)),
          ),
        );

  @override
  Widget build(BuildContext context) {
    // The player's own values are read; these say when they change.
    ref
      ..watch(playerSleepModeProvider)
      ..watch(playerSleepLeftProvider)
      ..watch(playerSleepRestProvider);
    final kind = ref.watch(playerMediaKindProvider);
    final chapters = ref.watch(playerChaptersProvider).isNotEmpty;
    final offersItemEnd = !kind.isLive && _player.canSleepAtItemEnd;
    final offersChapterEnd = kind.isSpoken && chapters;
    final scheme = Theme.of(context).colorScheme;
    final width = SleepTimerCard.widthFor(widget.room, lying: widget.lying);

    final lying = widget.lying;
    final inner = width - 2 * _pad;
    final side = math.max(
      SleepTimerCard._smallestFlower,
      math.min(
        SleepTimerCard._flowerSide,
        lying ? widget.room.height - 2 * _pad : double.infinity,
      ),
    );
    final beside = lying ? inner - side - 20 : inner;
    final offInTitle = !SleepTimerChoices.offFitsBeside(
      context,
      beside,
      offersItemEnd: offersItemEnd,
      offersChapterEnd: offersChapterEnd,
    );
    final line = SleepTimerLine.heightFor(
      context,
      context.l10n.nowPlayingSleepTimerWheelHint,
      beside,
    );
    final title = _title(context, offInTitle: offInTitle);
    final rest = [
      SizedBox(
        height: line,
        child: Center(child: _words(context)),
      ),
      const SizedBox(height: 12),
      _choices(kind, offersItemEnd, offersChapterEnd),
    ];

    final Widget content;
    if (lying) {
      content = Row(
        children: [
          _dial(context, side),
          const SizedBox(width: 20),
          Expanded(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [title, const SizedBox(height: 12), ...rest],
            ),
          ),
        ],
      );
    } else {
      final rows = SleepTimerChoices.denseHeight(
        context,
        inner,
        offersItemEnd: offersItemEnd,
        offersChapterEnd: offersChapterEnd,
      );
      final free =
          widget.room.height -
          (16 + _titleHeight(context) + 11 + 12 + line + 12 + rows + _pad);
      content = Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          title,
          const SizedBox(height: 11),
          Center(
            child: _dial(
              context,
              free.clamp(SleepTimerCard._smallestFlower, side),
            ),
          ),
          const SizedBox(height: 12),
          ...rest,
        ],
      );
    }
    return FocusScope(
      node: _focus,
      onKeyEvent: _onKey,
      child: Semantics(
        scopesRoute: true,
        namesRoute: true,
        explicitChildNodes: true,
        label: context.l10n.nowPlayingSleepTimer,
        child: SleepWheel(
          onPetals: _step,
          child: DecoratedBox(
            decoration: BoxDecoration(
              borderRadius: _corners,
              boxShadow: [
                BoxShadow(
                  color: scheme.shadow.withValues(alpha: .34),
                  blurRadius: 34,
                  offset: const Offset(0, 14),
                ),
              ],
            ),
            child: Material(
              color: _fill(context),
              clipBehavior: Clip.antiAlias,
              shape: RoundedRectangleBorder(
                borderRadius: _corners,
                side: BorderSide(
                  color: scheme.onSurface.withValues(alpha: .08),
                ),
              ),
              child: SingleChildScrollView(
                // The wheel belongs to the flower; keys and a screen reader
                // still reach what a tiny window cuts off.
                physics: const NeverScrollableScrollPhysics(),
                padding: lying
                    ? const EdgeInsets.all(_pad)
                    : const EdgeInsets.fromLTRB(_pad, 16, _pad, _pad),
                child: content,
              ),
            ),
          ),
        ),
      ),
    );
  }

  static double _titleHeight(BuildContext context) =>
      MediaQuery.textScalerOf(context).scale(24);

  /// The card's name, with Turn off at its end when the rows below have no
  /// place for it.
  Widget _title(BuildContext context, {required bool offInTitle}) {
    final motion = AppMotion.effects(
      context,
      const AppMotionSpec(Duration.zero, Curves.linear),
    );
    final off = offInTitle && (_reading.runs || _turned != null);
    final height = _titleHeight(context);
    return SizedBox(
      height: height,
      child: Row(
        children: [
          const SizedBox(width: 4),
          Expanded(
            child: ExcludeSemantics(
              child: FittedBox(
                fit: BoxFit.scaleDown,
                alignment: AlignmentDirectional.centerStart,
                child: Text(
                  context.l10n.nowPlayingSleepTimer,
                  maxLines: 1,
                  style: Theme.of(context).textTheme.titleMedium?.copyWith(
                    color: Theme.of(context).colorScheme.onSurface,
                    fontSize: 17,
                    height: 24 / 17,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ),
            ),
          ),
          if (offInTitle) const SizedBox(width: 12),
          if (offInTitle)
            IgnorePointer(
              ignoring: !off,
              child: ExcludeFocus(
                excluding: !off,
                child: AnimatedOpacity(
                  opacity: off ? 1 : 0,
                  duration: motion.duration,
                  curve: motion.curve,
                  // Higher than the name beside it, on the same middle.
                  child: SizedBox(
                    height: height,
                    child: OverflowBox(
                      fit: OverflowBoxFit.deferToChild,
                      maxHeight: height + 16,
                      child: SleepTimerChoice(
                        key: const ValueKey('sleep-timer-off'),
                        icon: Icons.close,
                        label: context.l10n.nowPlayingSleepTimerTurnOff,
                        dense: true,
                        onTap: () => _run(_player.cancelSleepTimer),
                      ),
                    ),
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  }

  Widget _words(BuildContext context) {
    final reading = _reading;
    final preview = _preview(context, reading);
    return SleepTimerLine(
      preview ?? _line(context, reading),
      quiet: preview != null || !reading.runs && _turned == null,
    );
  }

  Widget _dial(BuildContext context, double side) {
    final reading = _reading;
    final words = reading.words(context.l10n);
    final radius = SleepFlower.radiusFor(side);
    return SleepFlowerSemantics(
      reading: reading,
      line: _line(context, reading),
      onStep: _set,
      child: SleepDial(
        key: const ValueKey('sleep-flower'),
        radius: radius,
        secondRow: reading.petals > 60,
        onHover: (minutes) => setState(() => _hovered = minutes),
        onTurn: (minutes) => setState(() {
          _turned = minutes;
          if (minutes != null) _bumps++;
        }),
        onSet: _set,
        child: Opacity(
          opacity: _flown ? 0 : 1,
          child: SleepFlower(
            key: _flower,
            minutes: reading.petals,
            radius: radius,
            rim: _fill(context),
            number: words.number,
            unit: words.unit,
            bumps: _bumps,
            unfolds: true,
            touchable: true,
            hint: _hovered,
            bud: SleepFlowerBud.long,
          ),
        ),
      ),
    );
  }

  Widget _choices(MediaKind kind, bool offersItemEnd, bool offersChapterEnd) =>
      SleepTimerChoices(
        kind: kind,
        mode: _player.sleepTimerMode,
        turning: _turned != null,
        minutes: _turned ?? _reading.minutesLeft,
        offersItemEnd: offersItemEnd,
        offersChapterEnd: offersChapterEnd,
        dense: true,
        onMinutes: _set,
        onItemEnd: () => _run(_player.setSleepTimerEndOfSong),
        onChapterEnd: () => _run(_player.setSleepTimerEndOfChapter),
        onOff: () => _run(_player.cancelSleepTimer),
      );
}
