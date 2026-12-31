import 'dart:async';

import 'package:flutter/foundation.dart' show ValueListenable, setEquals;
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mornye/l10n/l10n.dart';
import 'package:mornye/providers/radio_provider.dart';
import 'package:mornye/screens/tv/tv_collection_page.dart';
import 'package:mornye/widgets/radio/radio_services.dart';
import 'package:mornye/widgets/radio/radio_station_logo.dart';
import 'package:mornye/widgets/radio/radio_station_tile.dart';
import 'package:mornye/widgets/tv/tv_controls.dart';
import 'package:mornye/widgets/tv/tv_item.dart';
import 'package:mornye/widgets/tv/tv_page_route.dart';
import 'package:mornye/widgets/tv/tv_room.dart';
import 'package:mornye/widgets/tv_navigation.dart';

/// The stations as a tuner: the one under the needle large at the left, and
/// a scale with all their names that slides past it.
class TvRadioTuner extends ConsumerStatefulWidget {
  const TvRadioTuner({
    super.key,
    required this.stations,
    required this.focusNode,
    required this.onFind,
  });

  /// At least one, without duplicates.
  final List<RadioStation> stations;
  final FocusNode focusNode;

  /// Opens the search for more stations.
  final VoidCallback onFind;

  @override
  ConsumerState<TvRadioTuner> createState() => _TvRadioTunerState();
}

class _TvRadioTunerState extends ConsumerState<TvRadioTuner>
    with SingleTickerProviderStateMixin {
  static const _badge = 240.0;

  /// How many neighbours of the station are ready on each side.
  static const _beside = 2;

  final _find = FocusNode(debugLabel: 'TV radio search');
  final _picture = GlobalKey();
  late final _motion = AnimationController(vsync: this, value: 1);
  Curve _curve = Curves.linear;
  double _from = 0;

  late List<RadioStation> _dial = widget.stations;
  late int _at;

  /// The way of the last step, for the text that follows it.
  int _way = 1;

  /// The station started here last: the dial follows any other.
  String? _tuned;
  bool _focused = false;

  RadioStation get _station => _dial[_at];

  /// Where the needle stands on the scale, in stations.
  double get _position {
    final t = _motion.value;
    return t >= 1
        ? _at.toDouble()
        : _from + (_at - _from) * _curve.transform(t);
  }

  @override
  void initState() {
    super.initState();
    final lead = ref.read(radioLeadStationProvider);
    _at = _placeOf(lead?.id) ?? 0;
  }

  @override
  void didUpdateWidget(TvRadioTuner oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (identical(widget.stations, oldWidget.stations)) return;
    final here = _station.id;
    final next = {for (final station in widget.stations) station.id: station};
    // Playing a station makes it a recent one. The dial keeps its order.
    _dial = setEquals(next.keys.toSet(), {for (final s in _dial) s.id})
        ? [for (final station in _dial) next[station.id]!]
        : widget.stations;
    _at = _placeOf(here) ?? _at.clamp(0, _dial.length - 1);
    _motion.value = 1;
  }

  int? _placeOf(String? id) {
    final at = _dial.indexWhere((station) => station.id == id);
    return at < 0 ? null : at;
  }

  void _tune(int next, {bool held = false}) {
    if (next == _at) return;
    final motion = held ? tvMoveFast(context) : tvMove(context);
    _from = _position;
    setState(() {
      _way = next > _at ? 1 : -1;
      _at = next;
    });
    if (motion.duration == Duration.zero) {
      _motion.value = 1;
      return;
    }
    _curve = motion.curve;
    _motion
      ..duration = motion.duration
      ..forward(from: 0);
  }

  KeyEventResult _onKey(FocusNode node, KeyEvent event) {
    if (event is KeyUpEvent) return KeyEventResult.ignored;
    final held = event is KeyRepeatEvent;
    switch (event.logicalKey) {
      case LogicalKeyboardKey.arrowLeft:
        // A held arrow stops at the first station; a new press leaves it.
        if (_at == 0) {
          return held ? KeyEventResult.handled : KeyEventResult.ignored;
        }
        _tune(_at - 1, held: held);
        return KeyEventResult.handled;
      case LogicalKeyboardKey.arrowRight:
        if (_at < _dial.length - 1) _tune(_at + 1, held: held);
        return KeyEventResult.handled;
      case LogicalKeyboardKey.arrowDown:
        if (!held) _find.requestFocus();
        return KeyEventResult.handled;
    }
    return KeyEventResult.ignored;
  }

  KeyEventResult _onFindKey(FocusNode node, KeyEvent event) {
    if (event is! KeyDownEvent ||
        event.logicalKey != LogicalKeyboardKey.arrowUp &&
            event.logicalKey != LogicalKeyboardKey.arrowLeft) {
      return KeyEventResult.ignored;
    }
    widget.focusNode.requestFocus();
    return KeyEventResult.handled;
  }

  void _play() {
    final station = _station;
    _tuned = station.id;
    unawaited(
      playOrToggleRadioStation(
        context,
        ref,
        station,
        among: _dial,
        current: ref.read(radioStationPlaybackProvider(station.id)).isCurrent,
      ),
    );
  }

  void _menu() {
    final station = _station;
    final picture = _picture.currentContext;
    final rect = picture == null ? null : tvWindowRect(picture);
    showRadioStationMenu(
      context,
      ref,
      station,
      position: rect?.center ?? Offset.zero,
      inRecents: ref
          .read(radioProvider)
          .recents
          .any((recent) => recent.id == station.id),
    );
  }

  @override
  void dispose() {
    _find.dispose();
    _motion.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    // The remote's own next and previous turn the dial as well.
    ref.listen(radioCurrentStationIdProvider, (_, id) {
      if (id == null || id == _tuned) return;
      _tuned = null;
      if (_placeOf(id) case final place?) _tune(place);
    });
    final station = _station;
    final playback = ref.watch(radioStationPlaybackProvider(station.id));
    final details = radioStationDetails(context, station);
    final first = (_at - _beside).clamp(0, _dial.length - 1);
    final last = (_at + _beside).clamp(0, _dial.length - 1);
    return TvRoomTint(
      cover: station.artUrl,
      child: Stack(
        fit: StackFit.expand,
        children: [
          Positioned.fill(
            top: 86,
            child: Semantics(
              container: true,
              button: true,
              liveRegion: _focused,
              selected: playback.isCurrent,
              label: [station.name, if (details.isNotEmpty) details].join(', '),
              onTap: _play,
              onLongPress: _menu,
              child: TvFocusable(
                focusNode: widget.focusNode,
                drawsFocus: true,
                onKeyEvent: _onKey,
                onFocusChange: (focused) => setState(() => _focused = focused),
                onPressed: _play,
                onMenu: _menu,
                child: ExcludeSemantics(
                  child: Stack(
                    fit: StackFit.expand,
                    clipBehavior: Clip.none,
                    children: [
                      Positioned(
                        left: tvContentStart,
                        top: 12,
                        width: _badge,
                        height: _badge,
                        child: GestureDetector(
                          onTap: _play,
                          onLongPress: _menu,
                          child: Flow(
                            clipBehavior: Clip.none,
                            delegate: _BadgeFlow(
                              repaint: _motion,
                              positionOf: () => _position,
                              at: _at,
                              first: first,
                            ),
                            children: [
                              for (var i = first; i <= last; i++)
                                _Badge(
                                  key: ValueKey(_dial[i].id),
                                  picture: i == _at ? _picture : null,
                                  station: _dial[i],
                                  size: _badge,
                                  focused: _focused && i == _at,
                                ),
                            ],
                          ),
                        ),
                      ),
                      Positioned(
                        left: 322,
                        top: 50,
                        right: 48,
                        height: 170,
                        child: _Sliding(
                          way: _way,
                          child: _StationText(
                            key: ValueKey(station.id),
                            station: station,
                          ),
                        ),
                      ),
                      Positioned(
                        left: 0,
                        top: 304,
                        right: 0,
                        height: 150,
                        child: RepaintBoundary(
                          child: CustomPaint(
                            painter: _ScalePainter(
                              motion: _motion,
                              positionOf: () => _position,
                              names: [for (final s in _dial) s.name],
                              tone: TvRoom.toneOf(context),
                              ink: TvInk.of(context).on,
                              style: tvText(context, 17, height: 21),
                              scaler: MediaQuery.textScalerOf(context),
                            ),
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
          Positioned(
            left: 322,
            top: 302,
            child: TvButton(
              icon: Icons.search,
              label: context.l10n.radioSearchHint,
              tooltip: context.l10n.radioSearchHint,
              size: const Size(52, 44),
              iconSize: 22,
              focusNode: _find,
              onKeyEvent: _onFindKey,
              onPressed: widget.onFind,
            ),
          ),
        ],
      ),
    );
  }
}

class _Badge extends StatelessWidget {
  const _Badge({
    super.key,
    required this.picture,
    required this.station,
    required this.size,
    required this.focused,
  });

  final Key? picture;
  final RadioStation station;
  final double size;
  final bool focused;

  @override
  Widget build(BuildContext context) => Stack(
    clipBehavior: Clip.none,
    children: [
      TvPicture(
        key: picture,
        size: size,
        child: RadioStationArtwork(
          station: station,
          size: size,
          borderRadius: BorderRadius.zero,
        ),
      ),
      Positioned(
        left: -TvCoverRing.gapFor(size),
        top: -TvCoverRing.gapFor(size),
        child: TvCoverRing(size: size, shown: focused),
      ),
    ],
  );
}

/// Moves the station's badge and its neighbours without building them.
class _BadgeFlow extends FlowDelegate {
  _BadgeFlow({
    required Listenable repaint,
    required this.positionOf,
    required this.at,
    required this.first,
  }) : super(repaint: repaint);

  static const _step = 330.0;
  static const _small = 0.81;

  final double Function() positionOf;
  final int at;

  /// The station of the first child.
  final int first;

  @override
  void paintChildren(FlowPaintingContext context) {
    // While an arrow is held the scale falls behind; the badges stay near.
    final position = at + (positionOf() - at).clamp(-1.0, 1.0);
    for (var i = 0; i < context.childCount; i++) {
      final away = first + i - position;
      final near = 1 - away.abs();
      if (near <= 0) continue;
      final scale = _small + (1 - _small) * near;
      final half = context.size.width / 2;
      context.paintChild(
        i,
        opacity: near,
        transform: Matrix4.identity()
          ..translateByDouble(half + away * _step, half, 0, 1)
          ..scaleByDouble(scale, scale, 1, 1)
          ..translateByDouble(-half, -half, 0, 1),
      );
    }
  }

  @override
  bool shouldRepaint(_BadgeFlow oldDelegate) => true;
}

/// Brings a new text in from the side the dial turned from, while the old
/// one leaves at the other.
class _Sliding extends StatelessWidget {
  const _Sliding({required this.way, required this.child});

  static const _shift = 34.0;

  final int way;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final fade = tvFade(context);
    return AnimatedSwitcher(
      duration: fade.duration,
      switchInCurve: fade.curve,
      switchOutCurve: fade.leaving,
      layoutBuilder: (current, previous) => Stack(
        fit: StackFit.expand,
        clipBehavior: Clip.none,
        children: [...previous, ?current],
      ),
      transitionBuilder: (text, animation) {
        final from = text.key == child.key ? _shift * way : -_shift * way;
        return FadeTransition(
          opacity: animation,
          child: AnimatedBuilder(
            animation: animation,
            child: text,
            builder: (context, child) => Transform.translate(
              offset: Offset(from * (1 - animation.value), 0),
              child: child,
            ),
          ),
        );
      },
      child: child,
    );
  }
}

/// A station's name, where it is from, and what it plays now.
class _StationText extends ConsumerWidget {
  const _StationText({super.key, required this.station});

  final RadioStation station;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final ink = TvInk.of(context);
    final playback = ref.watch(radioStationPlaybackProvider(station.id));
    final details = radioStationDetails(context, station);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        _StationName(station.name),
        if (details.isNotEmpty) ...[
          const SizedBox(height: 6),
          Text(
            details,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: tvText(context, 19, height: 25, color: ink.quiet),
          ),
        ],
        if (playback.isCurrent) ...[
          const SizedBox(height: 14),
          Row(
            children: [
              TvPlayingBars(playing: playback.isPlaying, focused: false),
              const SizedBox(width: 12),
              Expanded(
                child: Text(
                  playback.isLoading
                      ? context.l10n.playerLiveConnecting
                      : ref.watch(radioOnAirTitleProvider) ??
                            context.l10n.libraryLiveRadio,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: tvText(context, 19, height: 25),
                ),
              ),
            ],
          ),
        ],
      ],
    );
  }
}

/// A station's name on one large line, or a long one on two smaller.
class _StationName extends StatelessWidget {
  const _StationName(this.name);

  final String name;

  @override
  Widget build(BuildContext context) {
    final large = tvText(context, 52, height: 56, weight: FontWeight.w700);
    return LayoutBuilder(
      builder: (context, constraints) {
        final line = TextPainter(
          text: TextSpan(text: name, style: large),
          textDirection: Directionality.of(context),
          textScaler: MediaQuery.textScalerOf(context),
          maxLines: 1,
        )..layout();
        final fits = line.width <= constraints.maxWidth;
        line.dispose();
        return Text(
          name,
          maxLines: fits ? 1 : 2,
          overflow: TextOverflow.ellipsis,
          style: fits
              ? large
              : tvText(context, 34, height: 38, weight: FontWeight.w700),
        );
      },
    );
  }
}

/// The scale under a needle that stands still, with the stations' names
/// under their marks.
class _ScalePainter extends CustomPainter {
  _ScalePainter({
    required Listenable motion,
    required this.positionOf,
    required this.names,
    required this.tone,
    required this.ink,
    required this.style,
    required this.scaler,
  }) : super(repaint: Listenable.merge([motion, tone]));

  static const _needle = 152.0;
  static const _gap = 226.0;
  static const _ticks = 20;

  final double Function() positionOf;
  final List<String> names;
  final ValueListenable<TvTone> tone;
  final Color ink;
  final TextStyle style;
  final TextScaler scaler;

  @override
  void paint(Canvas canvas, Size size) {
    final position = positionOf();
    final stroke = Paint()..strokeCap = StrokeCap.round;
    final start = ((position - _needle / _gap) * _ticks).floor();
    final end = ((position + (size.width - _needle) / _gap) * _ticks).ceil();
    for (var tick = start; tick <= end; tick++) {
      if (tick < -_ticks ~/ 2 || tick > names.length * _ticks - _ticks ~/ 2) {
        continue;
      }
      final x = _needle + (tick / _ticks - position) * _gap;
      final edge =
          (x / 60).clamp(0.0, 1.0) * ((size.width - x) / 130).clamp(0.0, 1.0);
      if (edge == 0) continue;
      final station = tick ~/ _ticks;
      final main = tick >= 0 && tick % _ticks == 0 && station < names.length;
      final middle = tick % (_ticks ~/ 2) == 0;
      final (length, strength) = main
          ? (34.0, 1.0)
          : middle
          ? (22.0, 0.55)
          : (14.0, 0.32);
      canvas.drawLine(
        Offset(x, 20),
        Offset(x, 20 + length),
        stroke
          ..strokeWidth = main ? 3 : 2
          ..color = ink.withValues(alpha: edge * strength),
      );
      if (main) _name(canvas, station, x, edge, position);
    }
    canvas.drawLine(
      const Offset(_needle, 6),
      const Offset(_needle, 60),
      Paint()
        ..strokeWidth = 5
        ..strokeCap = StrokeCap.round
        ..color = tone.value.accent,
    );
  }

  void _name(
    Canvas canvas,
    int station,
    double x,
    double edge,
    double position,
  ) {
    final near = (1 - (station - position).abs()).clamp(0.0, 1.0);
    final text = TextPainter(
      text: TextSpan(
        text: names[station],
        style: style.copyWith(
          fontWeight: near > 0.5 ? FontWeight.w700 : FontWeight.w500,
          color: ink.withValues(alpha: edge * (0.62 + 0.38 * near)),
        ),
      ),
      textAlign: TextAlign.center,
      textDirection: TextDirection.ltr,
      textScaler: scaler,
      maxLines: 1,
      ellipsis: '…',
    )..layout(maxWidth: _gap - 22);
    text
      ..paint(canvas, Offset(x - text.width / 2, 66))
      ..dispose();
  }

  @override
  bool shouldRepaint(_ScalePainter oldDelegate) =>
      names != oldDelegate.names ||
      tone != oldDelegate.tone ||
      ink != oldDelegate.ink ||
      style != oldDelegate.style ||
      scaler != oldDelegate.scaler;
}
