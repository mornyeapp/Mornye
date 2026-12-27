import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/gestures.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mornye/l10n/l10n.dart';
import 'package:mornye/providers/music_player_provider.dart';
import 'package:mornye/theme/app_motion.dart';
import 'package:mornye/theme/material_motion.dart';
import 'package:mornye/widgets/app_bottom_sheet.dart';
import 'package:mornye/widgets/app_icon.dart';
import 'package:mornye/widgets/app_snack_bar.dart';
import 'package:mornye/widgets/expressive_button.dart';
import 'package:mornye/widgets/player_kinds/player_kind_state.dart';
import 'package:mornye/widgets/player_kinds/player_sleep_timer.dart';
import 'package:mornye/widgets/settings_group.dart' show materialPhoneLayout;
import 'package:mornye/widgets/sheet_choice_settle.dart' show sheetPageOnShow;
import 'package:mornye/widgets/sleep_timer/sleep_flower.dart';
import 'package:mornye/widgets/sleep_timer/sleep_timer_pill.dart';

const _still = AppMotionSpec(Duration.zero, Curves.linear);

/// The sleep timer of the Material style on phones and tablets: a flower
/// with a petal for every five minutes. It closes by itself after a choice,
/// and the flower flies to the player's [SleepTimerPill].
Future<void> showSleepFlowerSheet(
  BuildContext context,
  MusicPlayerController controller,
  ColorScheme colorScheme, {
  required MediaKind kind,
  required bool offersItemEnd,
  required bool offersChapterEnd,
}) async {
  String? chosen;
  SleepTimerPill.sheetOpen = true;
  await showAppBottomSheet<void>(
    context: context,
    useRootNavigator: true,
    backgroundColor: colorScheme.surfaceContainerHigh,
    title: context.l10n.nowPlayingSleepTimer,
    maxHeightFactor: .9,
    builder: (_) => _SleepFlowerSheet(
      controller: controller,
      kind: kind,
      offersItemEnd: offersItemEnd,
      offersChapterEnd: offersChapterEnd,
      onChosen: (text) => chosen = text,
    ),
  );
  SleepTimerPill.sheetOpen = false;
  // The pill says it where there is one.
  final text = chosen;
  if (text != null && context.mounted && !SleepTimerPill.hasSlot) {
    showAppSnackBar(context, content: Text(text));
  }
}

class _SleepFlowerSheet extends ConsumerStatefulWidget {
  const _SleepFlowerSheet({
    required this.controller,
    required this.kind,
    required this.offersItemEnd,
    required this.offersChapterEnd,
    required this.onChosen,
  });

  final MusicPlayerController controller;
  final MediaKind kind;
  final bool offersItemEnd;
  final bool offersChapterEnd;

  /// Hears each choice in words.
  final ValueChanged<String> onChosen;

  @override
  ConsumerState<_SleepFlowerSheet> createState() => _SleepFlowerSheetState();
}

class _SleepFlowerSheetState extends ConsumerState<_SleepFlowerSheet> {
  static const _quick = [15, 30, 45, 60];

  final _dial = GlobalKey();
  Timer? _closing;
  int _bumps = 0;
  double _radius = 0;

  // The finger that turns the flower: where it is, and the minutes under it.
  int? _finger;
  double _angle = 0;
  double _reached = 0;
  int? _turned;

  MusicPlayerController get _player => widget.controller;

  @override
  void dispose() {
    _closing?.cancel();
    super.dispose();
  }

  // ---- what is running

  int? get _minutesLeft {
    final end = _player.sleepTimerEndsAt;
    return end == null ? null : (sleepTimerLeft(end).inSeconds / 60).ceil();
  }

  double _petalMinutes() {
    if (_turned case final turned?) return turned.toDouble();
    final end = _player.sleepTimerEndsAt;
    if (end != null) return sleepTimerLeft(end).inSeconds / 60;
    return _player.sleepTimerMode == SleepTimerMode.off
        ? 0
        : sleepFlowerMinutesOf(ref.read(playerSleepRestProvider));
  }

  ({String number, String unit}) _words(AppLocalizations l10n) {
    if (_turned case final turned?) {
      return (
        number: '$turned',
        unit: l10n.nowPlayingSleepTimerUnitMinutes(turned),
      );
    }
    final end = _player.sleepTimerEndsAt;
    final left = end != null
        ? sleepTimerLeft(end)
        : ref.read(playerSleepRestProvider)?.left;
    if (_player.sleepTimerMode == SleepTimerMode.off || left == null) {
      return (number: '0', unit: l10n.nowPlayingSleepTimerUnitOff);
    }
    if (end != null && left > const Duration(minutes: 1)) {
      return (
        number: '${left.inMinutes}',
        unit: l10n.nowPlayingSleepTimerUnitMinutes(left.inMinutes),
      );
    }
    return (
      number: formatPlayerClock(left.inSeconds),
      unit: l10n.nowPlayingSleepTimerUnitLeft,
    );
  }

  String _line(BuildContext context) {
    final l10n = context.l10n;
    final end = _turned == null
        ? _player.sleepTimerEndsAt
        : DateTime.now().add(Duration(minutes: _turned!));
    if (end != null) {
      final time = MaterialLocalizations.of(context).formatTimeOfDay(
        TimeOfDay.fromDateTime(end),
        alwaysUse24HourFormat: MediaQuery.alwaysUse24HourFormatOf(context),
      );
      return widget.kind.isSong
          ? l10n.nowPlayingSleepTimerMusicStopsAt(time)
          : l10n.nowPlayingSleepTimerStopsAt(time);
    }
    return switch (_player.sleepTimerMode) {
      SleepTimerMode.endOfItem => playerSleepItemEndSet(l10n, widget.kind),
      SleepTimerMode.endOfChapter => l10n.playerSleepEndOfChapterSet,
      _ => l10n.nowPlayingSleepTimerTurnHint,
    };
  }

  // ---- choices

  void _closeAfter(double seconds) {
    _closing?.cancel();
    _closing = Timer(
      MotionPace.duration(Duration(milliseconds: (seconds * 1000).round())),
      () {
        if (mounted &&
            (ModalRoute.of(context)?.isCurrent ?? false) &&
            sheetPageOnShow(context)) {
          Navigator.of(context).pop();
        }
      },
    );
  }

  void _setMinutes(int minutes) {
    final l10n = context.l10n;
    _player.setSleepTimer(Duration(minutes: minutes));
    widget.onChosen(
      l10n.nowPlayingSleepTimerSet(l10n.nowPlayingSleepTimerMinutes(minutes)),
    );
  }

  void _choose(VoidCallback set, String text, {double stays = 1.25}) {
    HapticFeedback.selectionClick();
    set();
    widget.onChosen(text);
    setState(() => _bumps++);
    _closeAfter(stays);
  }

  void _pick(int minutes) {
    HapticFeedback.selectionClick();
    _setMinutes(minutes);
    setState(() => _bumps++);
    _closeAfter(1.25);
  }

  /// A step by a screen reader. The sheet stays for the next one.
  void _stepTo(int minutes) {
    _closing?.cancel();
    HapticFeedback.selectionClick();
    _setMinutes(minutes);
    setState(() => _bumps++);
  }

  // ---- turning the flower

  double _angleAt(Offset position) {
    final middle = SleepFlower.sideFor(_radius) / 2;
    final from = position - Offset(middle, middle);
    return (math.atan2(from.dx, -from.dy) + 2 * math.pi) % (2 * math.pi);
  }

  void _fingerDown(PointerDownEvent event) {
    if (_finger != null) return;
    _closing?.cancel();
    _finger = event.pointer;
    _angle = _angleAt(event.localPosition);
    final minutes = _angle / (2 * math.pi) * 60;
    // Past an hour a touch means the second row.
    _reached = (_minutesLeft ?? 0) > 60 ? minutes + 60 : minutes;
    _turnTo(_reached);
  }

  void _fingerMove(PointerMoveEvent event) {
    if (event.pointer != _finger) return;
    final angle = _angleAt(event.localPosition);
    var by = angle - _angle;
    if (by > math.pi) by -= 2 * math.pi;
    if (by < -math.pi) by += 2 * math.pi;
    _angle = angle;
    _reached = (_reached + by / (2 * math.pi) * 60).clamp(
      1.0,
      sleepFlowerMaxMinutes.toDouble(),
    );
    _turnTo(_reached);
  }

  void _turnTo(double reached) {
    final minutes = ((reached / 5 - .25).ceil() * 5).clamp(
      5,
      sleepFlowerMaxMinutes,
    );
    if (minutes == _turned) return;
    HapticFeedback.selectionClick();
    setState(() {
      _turned = minutes;
      _bumps++;
    });
  }

  void _fingerUp(PointerEvent event) {
    if (event.pointer != _finger) return;
    _finger = null;
    final minutes = _turned;
    if (event is PointerUpEvent && minutes != null) {
      _setMinutes(minutes);
      _closeAfter(1.35);
    }
    setState(() => _turned = null);
  }

  // ---- closing

  void _leave() {
    _closing?.cancel();
    SleepTimerPill.sheetOpen = false;
    if (_player.sleepTimerMode == SleepTimerMode.off ||
        !SleepTimerPill.hasSlot ||
        !MaterialMotionScope.allows(context, MaterialMotionTier.high) ||
        MediaQuery.accessibleNavigationOf(context)) {
      return;
    }
    final box = _dial.currentContext?.findRenderObject();
    final overlay = Navigator.of(context, rootNavigator: true).overlay;
    if (box is! RenderBox || !box.hasSize || overlay == null) return;
    final words = _words(context.l10n);
    setState(() => _flown = true);
    SleepTimerPill.receive(
      overlay,
      middle: box.localToGlobal(box.size.center(Offset.zero)),
      radius: _radius,
      minutes: _petalMinutes(),
      colors: SleepFlowerColors(
        Theme.of(context).colorScheme,
        rim: _surface(context),
      ),
      label: SleepFlowerLabel.of(
        context,
        number: words.number,
        unit: words.unit,
      ),
    );
  }

  /// The flower is on its way and leaves its place here empty.
  bool _flown = false;

  // ---- the sheet

  /// The sheet's own colour, as [showAppBottomSheet] picks it.
  Color _surface(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return materialPhoneLayout(context)
        ? scheme.surfaceContainerLow
        : scheme.surfaceContainerHigh;
  }

  @override
  Widget build(BuildContext context) {
    // The player's own values are read; these say when they change.
    ref
      ..watch(playerSleepModeProvider)
      ..watch(playerSleepLeftProvider)
      ..watch(playerSleepRestProvider);
    final screen = MediaQuery.sizeOf(context);
    return PopScope(
      onPopInvokedWithResult: (popped, _) {
        if (popped && !_flown) _leave();
      },
      child: LayoutBuilder(
        builder: (context, box) {
          final scale = MediaQuery.textScalerOf(context).scale(14) / 14;
          final low = screen.width > screen.height && box.maxHeight < 420;
          if (low && box.maxWidth >= 460) {
            final side = math.min(box.maxHeight - 12, box.maxWidth * .42);
            return Padding(
              padding: const EdgeInsets.fromLTRB(16, 0, 16, 12),
              child: Row(
                children: [
                  _flower(context, side.clamp(140.0, 320.0)),
                  const SizedBox(width: 20),
                  Expanded(
                    child: SingleChildScrollView(child: _controls(context)),
                  ),
                ],
              ),
            );
          }
          final side = math.min(
            box.maxWidth - 32,
            box.maxHeight - 210 * math.max(1, scale * .9),
          );
          return SingleChildScrollView(
            padding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Center(child: _flower(context, side.clamp(200.0, 336.0))),
                const SizedBox(height: 10),
                _controls(context),
              ],
            ),
          );
        },
      ),
    );
  }

  Widget _flower(BuildContext context, double side) {
    _radius = SleepFlower.radiusFor(side);
    final l10n = context.l10n;
    final words = _words(l10n);
    final minutes = _turned ?? _minutesLeft ?? 0;
    final up = (minutes ~/ 5 + 1) * 5;
    final down = ((minutes + 4) ~/ 5 - 1) * 5;
    String spoken(int minutes) => l10n.nowPlayingSleepTimerMinutes(minutes);
    return Semantics(
      container: true,
      slider: true,
      label: l10n.nowPlayingSleepTimer,
      value: _player.sleepTimerEndsAt == null && _turned == null
          ? _line(context)
          : spoken(minutes),
      increasedValue: up <= sleepFlowerMaxMinutes ? spoken(up) : null,
      decreasedValue: down >= 5 ? spoken(down) : null,
      onIncrease: up <= sleepFlowerMaxMinutes ? () => _stepTo(up) : null,
      onDecrease: down >= 5 ? () => _stepTo(down) : null,
      excludeSemantics: true,
      child: Opacity(
        opacity: _flown ? 0 : 1,
        child: Listener(
          onPointerDown: _fingerDown,
          onPointerMove: _fingerMove,
          onPointerUp: _fingerUp,
          onPointerCancel: _fingerUp,
          // A finger on a petal turns the flower and never drags the sheet.
          child: RawGestureDetector(
            key: _dial,
            gestures: {
              EagerGestureRecognizer:
                  GestureRecognizerFactoryWithHandlers<EagerGestureRecognizer>(
                    EagerGestureRecognizer.new,
                    (_) {},
                  ),
            },
            child: SleepFlower(
              key: const ValueKey('sleep-flower'),
              minutes: _petalMinutes(),
              radius: _radius,
              rim: _surface(context),
              number: words.number,
              unit: words.unit,
              bumps: _bumps,
              unfolds: true,
              touchable: true,
            ),
          ),
        ),
      ),
    );
  }

  Widget _controls(BuildContext context) => LayoutBuilder(
    builder: (context, box) {
      final letter = MediaQuery.textScalerOf(context).scale(14);
      return _choices(
        context,
        fourWide: box.maxWidth / 4 >= letter * 5,
        twoWide: box.maxWidth / 2 >= letter * 8.5,
      );
    },
  );

  /// The line and the choices: four lengths in a row and two ends where the
  /// words fit, else two and one.
  Widget _choices(
    BuildContext context, {
    required bool fourWide,
    required bool twoWide,
  }) {
    final l10n = context.l10n;
    final theme = Theme.of(context);
    final mode = _player.sleepTimerMode;
    final running = mode != SleepTimerMode.off || _turned != null;
    final minutes = _turned ?? _minutesLeft;
    final both = widget.offersItemEnd && widget.offersChapterEnd;
    _Choice quick(int value) => _Choice(
      key: ValueKey('sleep-timer-$value'),
      label: l10n.nowPlayingSleepTimerShortMinutes(value),
      chosen: minutes == value,
      first: value == _quick.first || !fourWide && value == _quick[2],
      last: value == _quick.last || !fourWide && value == _quick[1],
      onTap: () => _pick(value),
    );
    final itemEnd = _Choice(
      key: const ValueKey('sleep-timer-item-end'),
      icon: widget.kind.isSong
          ? Icons.music_note_outlined
          : Icons.bedtime_outlined,
      label: playerSleepEndOfItem(l10n, widget.kind),
      chosen: _turned == null && mode == SleepTimerMode.endOfItem,
      last: !both || !twoWide,
      onTap: () => _choose(
        _player.setSleepTimerEndOfSong,
        playerSleepItemEndSet(l10n, widget.kind),
        stays: 1.5,
      ),
    );
    final chapterEnd = _Choice(
      key: const ValueKey('sleep-timer-chapter-end'),
      icon: Icons.format_list_numbered,
      label: l10n.playerSleepEndOfChapter,
      chosen: _turned == null && mode == SleepTimerMode.endOfChapter,
      first: !both || !twoWide,
      onTap: () => _choose(
        _player.setSleepTimerEndOfChapter,
        l10n.playerSleepEndOfChapterSet,
        stays: 1.5,
      ),
    );
    _Choice off({bool first = true}) => _Choice(
      key: const ValueKey('sleep-timer-off'),
      icon: Icons.close,
      label: l10n.nowPlayingSleepTimerTurnOff,
      first: first,
      onTap: () => _choose(
        _player.cancelSleepTimer,
        l10n.nowPlayingSleepTimerCancelled,
        stays: .75,
      ),
    );
    // Turning it off makes itself room beside a single choice, and has a row
    // of its own under two.
    final beside = widget.offersItemEnd && !both && twoWide;
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        ConstrainedBox(
          constraints: const BoxConstraints(minHeight: 24),
          child: Semantics(
            liveRegion: true,
            child: Text(
              _line(context),
              textAlign: TextAlign.center,
              style: theme.textTheme.titleSmall?.copyWith(
                fontSize: 15,
                fontWeight: FontWeight.w600,
                color: theme.colorScheme.onSurface,
              ),
            ),
          ),
        ),
        const SizedBox(height: 14),
        if (!fourWide)
          for (final pair in const [
            [15, 30],
            [45, 60],
          ]) ...[
            if (pair.first != _quick.first) const SizedBox(height: 3),
            _ChoiceRow(children: [for (final value in pair) quick(value)]),
          ]
        else
          _ChoiceRow(children: [for (final value in _quick) quick(value)]),
        if (beside) ...[
          const SizedBox(height: 3),
          _RoomForOff(shown: running, choice: itemEnd, off: off(first: false)),
        ] else ...[
          if (both && twoWide) ...[
            const SizedBox(height: 3),
            _ChoiceRow(children: [itemEnd, chapterEnd]),
          ] else
            for (final choice in [
              if (widget.offersItemEnd) itemEnd,
              if (widget.offersChapterEnd) chapterEnd,
            ]) ...[
              const SizedBox(height: 3),
              _ChoiceRow(children: [choice]),
            ],
          // It makes the sheet taller, so not under a finger on the flower.
          if (mode != SleepTimerMode.off) ...[
            const SizedBox(height: 3),
            _ChoiceRow(children: [off()]),
          ],
        ],
      ],
    );
  }
}

/// Choices joined in a row, equally wide.
class _ChoiceRow extends StatelessWidget {
  const _ChoiceRow({required this.children});

  final List<_Choice> children;

  @override
  Widget build(BuildContext context) => IntrinsicHeight(
    child: Row(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      spacing: 3,
      children: [for (final child in children) Expanded(child: child)],
    ),
  );
}

/// [choice] across the row, giving half of it to [off] once [shown].
class _RoomForOff extends StatelessWidget {
  const _RoomForOff({
    required this.shown,
    required this.choice,
    required this.off,
  });

  final bool shown;
  final _Choice choice;
  final _Choice off;

  @override
  Widget build(BuildContext context) {
    final motion = AppMotion.spatialFast(context, _still);
    return LayoutBuilder(
      builder: (context, box) => TweenAnimationBuilder<double>(
        tween: Tween(end: shown ? 1 : 0),
        duration: motion.duration,
        curve: motion.curve,
        builder: (context, value, _) {
          final half = (box.maxWidth - 3) / 2;
          final room = ((half + 3) * value).clamp(0.0, box.maxWidth * .6);
          return IntrinsicHeight(
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Expanded(child: choice.joined(value > .5)),
                if (value > .001)
                  SizedBox(
                    width: room,
                    child: ClipRect(
                      child: OverflowBox(
                        alignment: AlignmentDirectional.centerEnd,
                        minWidth: 0,
                        maxWidth: half,
                        // At its full width from the start, uncovered.
                        child: Opacity(
                          opacity: (value * 1.6 - .5).clamp(0.0, 1.0),
                          child: SizedBox(width: half, child: off),
                        ),
                      ),
                    ),
                  ),
              ],
            ),
          );
        },
      ),
    );
  }
}

/// A button of the sheet. Its outer corners are round, the ones between two
/// of a row small, and a chosen one is filled and round all over.
class _Choice extends StatelessWidget {
  const _Choice({
    super.key,
    this.icon,
    required this.label,
    this.chosen = false,
    this.first = true,
    this.last = true,
    required this.onTap,
  });

  final IconData? icon;
  final String label;
  final bool chosen;
  final bool first;
  final bool last;
  final VoidCallback onTap;

  _Choice joined(bool joined) => _Choice(
    key: key,
    icon: icon,
    label: label,
    chosen: chosen,
    first: first,
    last: !joined,
    onTap: onTap,
  );

  @override
  Widget build(BuildContext context) {
    const round = Radius.circular(28);
    const inner = Radius.circular(8);
    return MergeSemantics(
      child: Semantics(
        selected: chosen,
        child: ExpressiveButton(
          tonal: !chosen,
          onPressed: onTap,
          style: ButtonStyle(
            minimumSize: const WidgetStatePropertyAll(Size(0, 56)),
            padding: const WidgetStatePropertyAll(
              EdgeInsets.symmetric(horizontal: 8, vertical: 8),
            ),
            shape: WidgetStatePropertyAll(
              RoundedRectangleBorder(
                borderRadius: BorderRadiusDirectional.horizontal(
                  start: first || chosen ? round : inner,
                  end: last || chosen ? round : inner,
                ),
              ),
            ),
          ),
          icon: icon == null ? null : AppIcon(icon, size: 20),
          child: Text(
            label,
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
            textAlign: TextAlign.center,
          ),
        ),
      ),
    );
  }
}
