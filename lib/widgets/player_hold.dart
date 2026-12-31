import 'dart:async';

import 'package:flutter/gestures.dart' show kLongPressTimeout;
import 'package:flutter/physics.dart' show SpringSimulation;
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mornye/theme/app_motion.dart';
import 'package:mornye/theme/material_motion.dart';
import 'package:mornye/theme/page_transitions.dart';

/// A player that opens its designs while it is held. The page gives in under
/// the finger, and the page of the designs takes it on from there.
class PlayerHoldStage extends StatefulWidget {
  const PlayerHoldStage({super.key, required this.onHeld, required this.child});

  /// Opens the designs, until they close again. Null where it has none.
  final Future<void> Function()? onHeld;
  final Widget child;

  /// How much smaller the held page is, and its corners.
  static const depth = .05;
  static const corner = 28.0;

  /// The held page in a [window].
  static Rect heldIn(Rect window) => Rect.fromCenter(
    center: window.center,
    width: window.width * (1 - depth),
    height: window.height * (1 - depth),
  );

  @override
  State<PlayerHoldStage> createState() => _PlayerHoldStageState();
}

class _PlayerHoldStageState extends State<PlayerHoldStage>
    with SingleTickerProviderStateMixin {
  /// A tap or a swipe is over before the page moves.
  static const _wait = Duration(milliseconds: 160);

  late final _hold = AnimationController(vsync: this);
  late final _size = _hold.drive(
    Tween<double>(begin: 1, end: 1 - PlayerHoldStage.depth),
  );
  Timer? _soon;
  bool _opened = false;

  void _press() {
    _soon?.cancel();
    if (MaterialMotionScope.reduced(context)) return;
    _soon = Timer(
      _wait,
      () => _hold.animateTo(
        1,
        duration: kLongPressTimeout - _wait,
        curve: Curves.easeOutCubic,
      ),
    );
  }

  void _letGo() {
    _soon?.cancel();
    // The page that opens takes the finger away, which is no letting go.
    if (_opened || _hold.value == 0) return;
    unawaited(
      _hold.animateBackWith(
        SpringSimulation(
          AppMotion.returnSpring,
          _hold.value,
          0,
          0,
          snapToEnd: true,
        ),
      ),
    );
  }

  Future<void> _open() async {
    _soon?.cancel();
    _opened = true;
    unawaited(HapticFeedback.mediumImpact());
    if (!MaterialMotionScope.reduced(context)) _hold.value = 1;
    await widget.onHeld!();
    _opened = false;
    // The other page still covers it whole.
    if (mounted) _hold.value = 0;
  }

  @override
  void dispose() {
    _soon?.cancel();
    _hold.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => _HoldScope(
    stage: widget.onHeld == null ? null : this,
    child: AnimatedBuilder(
      animation: _hold,
      builder: (context, child) => ColoredBox(
        color: _hold.value == 0
            ? Colors.transparent
            : Theme.of(context).colorScheme.surface,
        child: child,
      ),
      child: PictureScaleTransition(
        scale: _size,
        filterQuality: PageScalePolicy.filterFor(context),
        child: AnimatedBuilder(
          animation: _hold,
          builder: (context, child) => ClipRRect(
            clipBehavior: _hold.value == 0 ? Clip.none : Clip.antiAlias,
            borderRadius: BorderRadius.circular(
              PlayerHoldStage.corner * _hold.value,
            ),
            child: child,
          ),
          child: widget.child,
        ),
      ),
    ),
  );
}

class _HoldScope extends InheritedWidget {
  const _HoldScope({required this.stage, required super.child});

  final _PlayerHoldStageState? stage;

  @override
  bool updateShouldNotify(_HoldScope old) => old.stage != stage;
}

/// A part of the player people can hold: its cover, or the page around it.
/// Buttons and sliders keep their own long press.
class PlayerHold extends StatelessWidget {
  const PlayerHold({super.key, this.otherwise, required this.child});

  /// What it opens where the page does not move along, as a docked player's.
  final VoidCallback? otherwise;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final stage = context
        .dependOnInheritedWidgetOfExactType<_HoldScope>()
        ?.stage;
    if (stage == null && otherwise == null) return child;
    return GestureDetector(
      behavior: HitTestBehavior.translucent,
      // The player's menu has the same for a screen reader.
      excludeFromSemantics: true,
      onLongPressDown: stage == null ? null : (_) => stage._press(),
      onLongPressCancel: stage?._letGo,
      onLongPress: stage != null
          ? stage._open
          : () {
              unawaited(HapticFeedback.mediumImpact());
              otherwise!();
            },
      child: child,
    );
  }
}
