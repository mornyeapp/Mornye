import 'dart:math' as math;

import 'package:flutter/gestures.dart';
import 'package:flutter/physics.dart' show SpringSimulation;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mornye/providers/music_player_provider.dart';
import 'package:mornye/screens/onboarding/onboarding_motion.dart' show mix;
import 'package:mornye/theme/app_motion.dart';
import 'package:mornye/theme/player_artwork_theme.dart';
import 'package:mornye/widgets/desktop/desktop_inspector.dart'
    show desktopNowPlayingOpen;
import 'package:mornye/widgets/desktop/desktop_window.dart';
import 'package:mornye/widgets/player_kinds/player_kind_state.dart';
import 'package:mornye/widgets/sleep_timer/desk/sleep_timer_card.dart';
import 'package:mornye/widgets/sleep_timer/sleep_timer_pill.dart';

/// The control a computer's sleep timer card grows out of.
enum SleepCardOrigin {
  /// More in the player's bar.
  more,

  /// The pill over the bar.
  pill,

  /// The button of the open player, and the pill that takes its place.
  page,
}

/// The open sleep timer card, null while none is. Setting it opens or closes
/// the card.
final desktopSleepCard = ValueNotifier<SleepCardOrigin?>(null);

/// Whether the timer's pill stands over the bar, which takes its room from
/// the messages and the end of a page.
final desktopSleepPillUp = ValueNotifier<bool>(false);

/// Where a card stands in its host, counted from the start of the line:
/// [from] is the middle of the control it grows out of, [middle] its own as
/// far as [end] lets it, and it keeps a gap to [top] under it.
typedef SleepCardPlace = ({Offset from, double middle, double end, double top});

/// Holds the card of the controls in [child], over the window and beside
/// the control that opened it.
class SleepTimerHost extends ConsumerStatefulWidget {
  const SleepTimerHost({
    super.key,
    required this.origins,
    required this.place,
    required this.artUri,
    required this.child,
  });

  /// The controls this one answers for.
  final Set<SleepCardOrigin> origins;
  final SleepCardPlace Function(Size host, SleepCardOrigin origin) place;

  /// The cover that colours the card.
  final String? artUri;
  final Widget child;

  @override
  ConsumerState<SleepTimerHost> createState() => _SleepTimerHostState();
}

class _SleepTimerHostState extends ConsumerState<SleepTimerHost>
    with SingleTickerProviderStateMixin {
  static const _margin = 12.0;
  static const _gap = 10.0;

  /// The card's size as it comes out of its control.
  static const _small = .24;

  final _portal = OverlayPortalController();
  final _card = GlobalKey<SleepTimerCardState>();
  late final _grown = AnimationController.unbounded(vsync: this)
    ..addStatusListener(_settled);
  late final _seen = _grown.drive(
    Animatable<double>.fromCallback((v) => (v * 2.2 - .15).clamp(0, 1)),
  );

  /// The control the card stands at, and the one it shrinks back into.
  SleepCardOrigin? _origin;
  SleepCardOrigin? _into;
  bool _open = false;

  /// The host that shows the card.
  static _SleepTimerHostState? _holder;

  @override
  void initState() {
    super.initState();
    desktopSleepCard.addListener(_follow);
    desktopNowPlayingOpen.addListener(_pageChanged);
    final origin = desktopSleepCard.value;
    if (!widget.origins.contains(origin)) return;
    // The window's narrow layout mounts its bar anew: the card stays.
    _holder = this;
    _open = true;
    _origin = _into = origin;
    _grown.value = 1;
    _portal.show();
  }

  /// The open player comes over the bar, or goes with its own controls.
  void _pageChanged() {
    if (_open) _close();
  }

  @override
  void dispose() {
    desktopSleepCard.removeListener(_follow);
    desktopNowPlayingOpen.removeListener(_pageChanged);
    if (_holder == this) {
      _holder = null;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (_holder != null) return;
        SleepTimerPill.sheetOpen = false;
        _close();
      });
    }
    _grown.dispose();
    super.dispose();
  }

  static void _close() => desktopSleepCard.value = null;

  void _follow() {
    final origin = desktopSleepCard.value;
    final open = widget.origins.contains(origin);
    if (open == _open) return;
    if (open) {
      SleepTimerPill.sheetOpen = true;
      _holder = this;
      setState(() {
        _open = true;
        _origin = _into = origin;
      });
      if (_portal.isShowing) {
        _card.currentState?.stay();
      } else {
        _portal.show();
      }
      _spring(1);
      return;
    }
    if (_holder == this) _holder = null;
    // Before it shrinks: the flower leaves from where it is.
    final card = _card.currentState;
    if (card == null) {
      SleepTimerPill.sheetOpen = false;
    } else {
      card.leave();
    }
    setState(() {
      _open = false;
      if (_origin == SleepCardOrigin.more &&
          ref.read(playerSleepModeProvider) != SleepTimerMode.off) {
        _into = SleepCardOrigin.pill;
      }
    });
    _spring(0);
  }

  void _spring(double target) {
    if (MediaQuery.disableAnimationsOf(context)) {
      _grown.value = target;
      if (target == 0) _portal.hide();
      return;
    }
    _grown.animateWith(
      SpringSimulation(
        target > 0 ? AppMotion.growSpring : AppMotion.shrinkSpring,
        _grown.value,
        target,
        _grown.velocity,
        snapToEnd: true,
      ),
    );
  }

  void _settled(AnimationStatus status) {
    if (status == AnimationStatus.completed && !_open && _portal.isShowing) {
      _portal.hide();
    }
  }

  @override
  Widget build(BuildContext context) {
    ref
      // The pill says good night in its place.
      ..listen(playerPausedBySleepProvider, (_, paused) {
        if (paused && _open) _close();
      })
      ..listen(sleepTimerAvailableProvider, (_, available) {
        if (!available && _open) _close();
      });
    return OverlayPortal.overlayChildLayoutBuilder(
      controller: _portal,
      overlayChildBuilder: _overlay,
      child: widget.child,
    );
  }

  Widget _overlay(BuildContext context, OverlayChildLayoutInfo info) {
    final host = info.childSize;
    final window = info.overlaySize;
    final rtl = Directionality.of(context) == TextDirection.rtl;
    Offset inWindow(double x, double y) => MatrixUtils.transformPoint(
      info.childPaintTransform,
      Offset(rtl ? host.width - x : x, y),
    );

    final place = widget.place(host, _origin!);
    final from = inWindow(place.from.dx, place.from.dy);
    final edge = inWindow(place.end, place.top);
    final middle = inWindow(place.middle, place.top).dx;
    final into = _into == _origin
        ? from
        : () {
            final to = widget.place(host, _into!).from;
            return inWindow(to.dx, to.dy);
          }();

    final bottom = edge.dy - _gap;
    final top = math.max(_margin, desktopTitleBarHeightFor(context) + 4);
    final room = Size(
      math.max(0, window.width - 2 * _margin),
      math.max(0, bottom - top),
    );
    final lying = SleepTimerCard.liesIn(context, room);
    final width = SleepTimerCard.widthFor(room, lying: lying);
    // At the control, within the bar's end and the window.
    final least = rtl ? math.max(_margin, edge.dx) : _margin;
    final most =
        (rtl
            ? window.width - _margin
            : math.min(window.width - _margin, edge.dx)) -
        width;
    final left = most < least
        ? (window.width - width) / 2
        : (middle - width / 2).clamp(least, most);

    return Stack(
      children: [
        if (_open)
          Positioned.fill(
            // No BlockSemantics: the card is read at its place in the page and
            // would be gone with it.
            child: Semantics(
              label: MaterialLocalizations.of(context).modalBarrierDismissLabel,
              onTap: _close,
              child: Listener(
                key: const ValueKey('sleep-timer-barrier'),
                behavior: HitTestBehavior.opaque,
                onPointerDown: (event) {
                  // The mouse's Back closes it by itself.
                  if (event.buttons & kBackMouseButton == 0) _close();
                },
              ),
            ),
          ),
        Positioned(
          left: left.toDouble(),
          bottom: window.height - bottom,
          width: width,
          child: IgnorePointer(
            ignoring: !_open,
            child: ExcludeFocus(
              excluding: !_open,
              child: ExcludeSemantics(
                excluding: !_open,
                child: AnimatedBuilder(
                  animation: _grown,
                  builder: (context, card) => Transform.scale(
                    scale: mix(_small, 1, _grown.value),
                    // The control, from the card's bottom left corner.
                    alignment: Alignment.bottomLeft,
                    origin: Offset(into.dx - left, into.dy - bottom),
                    child: card,
                  ),
                  child: FadeTransition(
                    opacity: _seen,
                    child: ConstrainedBox(
                      constraints: BoxConstraints(maxHeight: room.height),
                      child: PlayerArtworkTheme(
                        artUri: widget.artUri,
                        child: SleepTimerCard(
                          key: _card,
                          room: room,
                          lying: lying,
                          onClose: _close,
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
      ],
    );
  }
}
