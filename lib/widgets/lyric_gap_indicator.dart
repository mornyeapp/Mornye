import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:mornye/l10n/l10n.dart';
import 'package:mornye/providers/music_player_provider.dart';
import 'package:mornye/providers/runtime_profile_provider.dart';
import 'package:mornye/theme/material_motion.dart';
import 'package:mornye/theme/mornye_theme.dart';
import 'package:mornye/utils/synced_lyrics_scroll.dart';
import 'package:mornye/widgets/decorative_phase.dart';

const _dotCount = 3;
const _diameter = 10.0;
const _spacing = _diameter + 8;

/// Playback controls the fill; a gentle pulse accompanies instrumental gaps.
class LyricGapIndicator extends ConsumerStatefulWidget {
  const LyricGapIndicator({
    super.key,
    required this.start,
    required this.end,
    required this.color,
    this.position,
  });

  final Duration start;
  final Duration end;
  final Color color;
  final Duration? position;

  @override
  ConsumerState<LyricGapIndicator> createState() => _LyricGapIndicatorState();
}

class _LyricGapIndicatorState extends ConsumerState<LyricGapIndicator>
    with WidgetsBindingObserver {
  final _pulse = DecorativePhase(const Duration(milliseconds: 3600));

  bool get _appVisible => switch (WidgetsBinding.instance.lifecycleState) {
    null || AppLifecycleState.resumed || AppLifecycleState.inactive => true,
    _ => false,
  };

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (!_appVisible) {
      _pulse.stop();
    } else if (mounted) {
      setState(() {});
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _pulse.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final visible = TickerMode.valuesOf(context).enabled && _appVisible;
    final Duration position =
        widget.position ??
        (visible
            ? ref.watch(playbackPositionProvider)
            : ref.read(playbackPositionProvider));
    final progress = syncedLyricSegmentProgress(
      position: position,
      start: widget.start,
      end: widget.end,
    );
    final pulses =
        widget.position == null &&
        MaterialMotionScope.allows(
          context,
          MaterialMotionTier.mid,
          MotionArea.lyrics,
        ) &&
        (!context.isMornye ||
            !ref.watch(calmAnimationsProvider(MotionArea.lyrics)));
    final playing = visible
        ? ref.watch(playbackPlayingProvider)
        : ref.read(playbackPlayingProvider);
    final loading = visible
        ? ref.watch(playbackLoadingProvider)
        : ref.read(playbackLoadingProvider);
    final animate =
        visible &&
        playing &&
        !loading &&
        pulses &&
        position >= widget.start &&
        position < widget.end;
    // A hidden indicator holds its pulse, as a muted ticker did.
    if (animate) {
      _pulse.start();
    } else {
      _pulse.stop();
    }
    final dotDuration = animate
        ? const Duration(milliseconds: 120)
        : Duration.zero;
    final dots = List<Widget>.generate(
      _dotCount,
      (index) => AnimatedContainer(
        key: ValueKey('lyric-gap-dot-$index'),
        duration: dotDuration,
        decoration: BoxDecoration(
          shape: BoxShape.circle,
          color: Color.lerp(
            widget.color.withValues(alpha: 0.25),
            widget.color,
            (progress * _dotCount - index).clamp(0.0, 1.0),
          ),
        ),
      ),
      growable: false,
    );
    return Semantics(
      label: context.l10n.nowPlayingInstrumental,
      value: '${(progress * 100).round()}%',
      child: Flow.unwrapped(
        clipBehavior: Clip.none,
        delegate: _PulseDots(
          pulses ? _pulse : null,
          Directionality.of(context),
        ),
        children: dots,
      ),
    );
  }
}

/// The dots keep their centers and layout. Their fill follows playback,
/// while the shared pulse needs only the paint step of the flow.
class _PulseDots extends FlowDelegate {
  _PulseDots(this.phase, this.direction) : super(repaint: phase);

  final DecorativePhase? phase;
  final TextDirection direction;

  @override
  Size getSize(BoxConstraints constraints) =>
      const Size((_dotCount - 1) * _spacing + _diameter, _diameter);

  @override
  BoxConstraints getConstraintsForChild(int i, BoxConstraints constraints) =>
      const BoxConstraints.tightFor(width: _diameter, height: _diameter);

  @override
  void paintChildren(FlowPaintingContext context) {
    final breath = math.sin(math.pi * (phase?.value ?? 0));
    final scale = 1 + 0.24 * breath * breath;
    final inset = _diameter * (1 - scale) / 2;
    for (var i = 0; i < context.childCount; i++) {
      final slot = direction == TextDirection.ltr
          ? i
          : context.childCount - 1 - i;
      context.paintChild(
        i,
        transform: Matrix4.diagonal3Values(scale, scale, 1)
          ..setTranslationRaw(slot * _spacing + inset, inset, 0),
      );
    }
  }

  @override
  bool shouldRepaint(_PulseDots oldDelegate) =>
      phase != oldDelegate.phase || direction != oldDelegate.direction;
}
