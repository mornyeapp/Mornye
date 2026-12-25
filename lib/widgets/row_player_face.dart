import 'dart:async';
import 'dart:math' as math;

import 'package:audio_service/audio_service.dart' show MediaItem;
import 'package:flutter/semantics.dart' show SemanticsRole;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mornye/l10n/l10n.dart';
import 'package:mornye/providers/music_player_provider.dart';
import 'package:mornye/routes/player_morph.dart' show PlayerMorphCopy;
import 'package:mornye/screens/onboarding/onboarding_motion.dart';
import 'package:mornye/screens/onboarding/onboarding_shapes.dart';
import 'package:mornye/theme/app_motion.dart';
import 'package:mornye/theme/app_tokens.dart';
import 'package:mornye/utils/string_utils.dart';
import 'package:mornye/widgets/app_icon.dart';
import 'package:mornye/widgets/app_loading_indicator.dart';
import 'package:mornye/widgets/audio_quality_badges.dart';
import 'package:mornye/widgets/collection_hero/hero_shapes.dart';
import 'package:mornye/widgets/decorative_phase.dart';
import 'package:mornye/widgets/expressive_pressable.dart';
import 'package:mornye/widgets/motion/glyph_swap.dart';
import 'package:mornye/widgets/overflow_marquee.dart';
import 'package:mornye/widgets/player_artwork.dart';
import 'package:mornye/widgets/player_kinds/player_kind_state.dart';

/// Corner of the player in a song row.
const double rowPlayerRadius = 28;

/// Corners of the floating mini player and of the cover in it.
const double floatingCardRadius = 20;
const double floatingCoverRadius = 10;

const double _height = 84;
const double _coverSide = 58;
const double _coverStart = 17;
const double _textStart = 90;
const double _buttonSide = 48;
const double _buttonEnd = 14;
const double _textEnd = _buttonEnd + _buttonSide + 14;
const double _waveHeight = 20;
const double _lineGap = 3;

TextStyle rowPlayerTitleStyle(TextTheme theme) =>
    theme.titleMedium!.copyWith(fontSize: 18, fontWeight: FontWeight.w700);

TextStyle _timeStyle(TextTheme theme) => theme.labelLarge!.copyWith(
  fontFeatures: const [FontFeature.tabularFigures()],
);

double _lineHeight(TextStyle style, TextScaler scaler) =>
    scaler.scale(style.fontSize!) * (style.height ?? 1.3);

/// How tall the player is in a song row.
double rowPlayerHeight(BuildContext context) {
  final theme = Theme.of(context).textTheme;
  final scaler = MediaQuery.textScalerOf(context);
  return math.max(
    _height,
    _lineHeight(rowPlayerTitleStyle(theme), scaler) +
        _lineGap +
        math.max(_waveHeight, _lineHeight(_timeStyle(theme), scaler)) +
        28,
  );
}

/// The phases every copy of the card shares, so its cover and wave go on
/// where the last copy left them.
abstract final class _Turning {
  static final turn = DecorativePhase(const Duration(seconds: 21));
  static final wave = DecorativePhase(const Duration(milliseconds: 770));
  static int _users = 0;

  static void retain() {
    if (_users++ > 0) return;
    turn.start();
    wave.start();
  }

  static void release() {
    if (--_users > 0) return;
    turn.stop();
    wave.stop();
  }
}

/// What the player shows in a song row: the song's cover in a turning soft
/// shape, its title, how far it is, and pause. Toward [look] 1 the cover and
/// title take their places in the floating mini player.
class RowPlayerFace extends ConsumerStatefulWidget {
  const RowPlayerFace({
    super.key,
    required this.item,
    this.live = false,
    this.look = 0,
    this.dockTitles,
    this.dockWidth,
    this.coverKey,
    this.titleKey,
  });

  final MediaItem item;

  /// Takes touches and scrolls a long title; a copy on its way does not.
  final bool live;
  final double look;

  /// The two lines of the floating card, from its corner, and its width.
  final Rect? dockTitles;
  final double? dockWidth;

  final Key? coverKey;
  final Key? titleKey;

  @override
  ConsumerState<RowPlayerFace> createState() => _RowPlayerFaceState();
}

class _RowPlayerFaceState extends ConsumerState<RowPlayerFace> {
  bool _turns = false;

  void _setTurns(bool turns) {
    if (_turns == turns) return;
    _turns = turns;
    turns ? _Turning.retain() : _Turning.release();
  }

  @override
  void dispose() {
    _setTurns(false);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final item = widget.item;
    final look = widget.look;
    final playing = ref.watch(playbackPlayingProvider);
    final loading = ref.watch(playbackLoadingProvider);
    _setTurns(
      playing &&
          !loading &&
          !MediaQuery.disableAnimationsOf(context) &&
          TickerMode.valuesOf(context).enabled,
    );
    final scheme = Theme.of(context).colorScheme;
    final textTheme = Theme.of(context).textTheme;
    final ink = scheme.onPrimaryContainer;
    final copy = PlayerMorphCopy.maybeOf(context);
    final held = copy == null || copy.held ? 1.0 : 0.0;
    final own = (copy?.fading ?? 1) * (1 - segment(look, 0, .45));
    final dockTitle = textTheme.bodyLarge!.copyWith(
      fontWeight: FontWeight.w600,
      color: scheme.onSurface,
    );
    final rowTitle = rowPlayerTitleStyle(textTheme).copyWith(color: ink);
    Widget title = ExplicitTrackTitle(
      title: item.title,
      explicit: parseExplicitFlag(item.extras?['explicit']) == true,
      style: look == 0 ? rowTitle : TextStyle.lerp(rowTitle, dockTitle, look),
      maxLines: 1,
      overflow: TextOverflow.ellipsis,
    );
    if (widget.live) {
      title = OverflowMarquee(
        resetKey: (item.id, item.title),
        playing: playing,
        child: title,
      );
    }
    Widget seen(double opacity, Widget child) =>
        Opacity(opacity: opacity, child: child);

    return CustomMultiChildLayout(
      delegate: _FaceLayout(
        look: look,
        coverMini: context.tokens.coverMini,
        dockTitles: widget.dockTitles,
        dockWidth: widget.dockWidth,
        textDirection: Directionality.of(context),
      ),
      children: [
        LayoutId(
          id: _Part.cover,
          child: seen(
            held,
            ClipPath(
              key: widget.coverKey,
              clipper: _CoverClipper(look, _Turning.turn),
              child: PlayerArtwork(
                artUri: item.artUri?.toString(),
                colorScheme: scheme,
                cacheWidth: PlayerArtwork.miniCacheWidth,
                iconSize: 24,
                crossfade: widget.live ? _coverFade(context) : null,
              ),
            ),
          ),
        ),
        LayoutId(
          id: _Part.title,
          child: seen(held, KeyedSubtree(key: widget.titleKey, child: title)),
        ),
        if (look > 0)
          LayoutId(
            id: _Part.artist,
            child: seen(
              segment(look, .4, 1),
              Text(
                playerSubtitle(context, ref, item),
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: textTheme.bodyMedium?.copyWith(
                  color: scheme.onSurfaceVariant,
                ),
              ),
            ),
          ),
        if (own > 0) ...[
          LayoutId(
            id: _Part.progress,
            child: seen(
              own,
              _RowProgress(
                item: item,
                live: widget.live,
                playing: playing && !loading,
                color: ink,
                timeStyle: _timeStyle(textTheme).copyWith(color: ink),
              ),
            ),
          ),
          LayoutId(
            id: _Part.button,
            child: seen(
              own,
              _PauseButton(
                live: widget.live,
                playing: playing,
                loading: loading,
              ),
            ),
          ),
        ],
      ],
    );
  }

  static AppMotionSpec _coverFade(BuildContext context) => AppMotion.effects(
    context,
    const AppMotionSpec(Duration(milliseconds: 200), Curves.easeOut),
  );
}

enum _Part { cover, title, artist, progress, button }

class _FaceLayout extends MultiChildLayoutDelegate {
  _FaceLayout({
    required this.look,
    required this.coverMini,
    required this.dockTitles,
    required this.dockWidth,
    required this.textDirection,
  });

  final double look;
  final double coverMini;
  final Rect? dockTitles;
  final double? dockWidth;
  final TextDirection textDirection;

  @override
  void performLayout(Size size) {
    final rtl = textDirection == TextDirection.rtl;
    void put(_Part part, double start, double top, Size child) => positionChild(
      part,
      Offset(rtl ? size.width - start - child.width : start, top),
    );

    final middle = size.height / 2;
    final side = mix(_coverSide, coverMini, look);
    put(
      _Part.cover,
      mix(_coverStart, 10, look),
      middle - side / 2,
      layoutChild(_Part.cover, BoxConstraints.tight(Size.square(side))),
    );

    // The floating card's own lines, wherever its text size puts them.
    final lines = dockTitles;
    final width = dockWidth ?? size.width;
    final dockStart = lines == null
        ? coverMini + 22
        : rtl
        ? width - lines.right
        : lines.left;
    final dockEnd = lines == null
        ? _textEnd
        : rtl
        ? lines.left
        : width - lines.right;
    final start = mix(_textStart, dockStart, look);
    final end = mix(_textEnd, dockEnd, look);
    final room = math.max(0.0, size.width - start - end);
    final title = layoutChild(_Part.title, BoxConstraints(maxWidth: room));
    final progress = hasChild(_Part.progress)
        ? layoutChild(
            _Part.progress,
            BoxConstraints.tightFor(
              width: math.max(0, size.width - _textStart - _textEnd),
            ),
          )
        : const Size(0, _waveHeight);
    final rowTop = middle - (title.height + _lineGap + progress.height) / 2;
    final dockTop = lines?.top ?? middle - title.height;
    put(_Part.title, start, mix(rowTop, dockTop, look), title);
    if (hasChild(_Part.progress)) {
      put(
        _Part.progress,
        _textStart,
        rowTop + title.height + _lineGap,
        progress,
      );
    }
    if (hasChild(_Part.artist)) {
      final artist = layoutChild(_Part.artist, BoxConstraints(maxWidth: room));
      put(
        _Part.artist,
        start,
        lines == null ? middle : lines.bottom - artist.height,
        artist,
      );
    }
    if (hasChild(_Part.button)) {
      final button = layoutChild(_Part.button, const BoxConstraints());
      put(
        _Part.button,
        size.width - _buttonEnd - button.width,
        middle - button.height / 2,
        button,
      );
    }
  }

  @override
  bool shouldRelayout(_FaceLayout oldDelegate) =>
      look != oldDelegate.look ||
      coverMini != oldDelegate.coverMini ||
      dockTitles != oldDelegate.dockTitles ||
      dockWidth != oldDelegate.dockWidth ||
      textDirection != oldDelegate.textDirection;
}

/// The cover's outline, from the turning soft shape of a row to the floating
/// card's square.
class _CoverClipper extends CustomClipper<Path> {
  _CoverClipper(this.look, this.turn) : super(reclip: turn);

  final double look;
  final DecorativePhase turn;

  @override
  Path getClip(Size size) {
    final half = size.shortestSide / 2;
    final angle = turn.value * math.pi * 2;
    if (look == 0) {
      return placePath(
        SoftShape.cookie9.path,
        size.width / 2,
        size.height / 2,
        half,
        angle,
      );
    }
    return heroOutline(
      center: size.center(Offset.zero),
      half: half,
      top: floatingCoverRadius,
      bottom: floatingCoverRadius,
      melt: 1 - look,
      shape: SoftShape.cookie9.radii,
      turn: angle,
    );
  }

  @override
  bool shouldReclip(_CoverClipper oldClipper) => look != oldClipper.look;
}

class _PauseButton extends ConsumerWidget {
  const _PauseButton({
    required this.live,
    required this.playing,
    required this.loading,
  });

  final bool live;
  final bool playing;
  final bool loading;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final scheme = Theme.of(context).colorScheme;
    final label = playing ? context.l10n.actionPause : context.l10n.tooltipPlay;
    final morph = AppMotion.spatial(
      context,
      const AppMotionSpec(Duration.zero, Curves.linear),
    );
    final button = TweenAnimationBuilder<double>(
      tween: Tween(end: playing ? 15 : _buttonSide / 2),
      duration: morph.duration,
      curve: morph.curve,
      builder: (context, radius, child) => Material(
        color: scheme.primary,
        clipBehavior: Clip.antiAlias,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(
            radius.clamp(0.0, _buttonSide / 2),
          ),
        ),
        child: child,
      ),
      child: InkWell(
        key: live ? const ValueKey('row-player-play-pause') : null,
        onTap: !live || loading
            ? null
            : () => ref
                  .read(musicPlayerControllerProvider)
                  .togglePlayPause(playing),
        child: SizedBox.square(
          dimension: _buttonSide,
          child: Center(
            child: loading
                ? AppLoadingIndicator(
                    size: 22,
                    strokeWidth: 2.5,
                    color: scheme.onPrimary,
                  )
                : GlyphSwap(
                    value: playing,
                    child: AppIcon(
                      playing ? Icons.pause_rounded : Icons.play_arrow_rounded,
                      size: 26,
                      color: scheme.onPrimary,
                    ),
                  ),
          ),
        ),
      ),
    );
    if (!live) return button;
    return Tooltip(
      message: label,
      excludeFromSemantics: true,
      child: Semantics(
        button: true,
        label: label,
        child: ExpressivePressable.tracking(enabled: !loading, child: button),
      ),
    );
  }
}

/// How far the song is, as a wave that moves while it plays, and the time.
/// A sideways drag along the wave moves through the song.
class _RowProgress extends ConsumerStatefulWidget {
  const _RowProgress({
    required this.item,
    required this.live,
    required this.playing,
    required this.color,
    required this.timeStyle,
  });

  final MediaItem item;
  final bool live;
  final bool playing;
  final Color color;
  final TextStyle timeStyle;

  @override
  ConsumerState<_RowProgress> createState() => _RowProgressState();
}

class _RowProgressState extends ConsumerState<_RowProgress> {
  final _shown = ValueNotifier(0.0);
  final _seconds = ValueNotifier(0);
  final _waveKey = GlobalKey();

  /// Where a finger has dragged the song to, kept until playback is there.
  double? _dragged;
  bool _dragging = false;
  Timer? _wait;

  double get _length =>
      (widget.item.duration ?? Duration.zero).inMilliseconds / 1000;

  void _show(Duration position) {
    final length = _length;
    final at = position.inMilliseconds / 1000;
    if (_dragged case final dragged?) {
      final there = length > 0 && (at - dragged * length).abs() < 1.5;
      if (_dragging || !there) {
        _publish(dragged, dragged * length);
        return;
      }
      _dragged = null;
    }
    _publish(length > 0 ? (at / length).clamp(0.0, 1.0) : 0, at);
  }

  void _publish(double progress, double seconds) {
    _shown.value = progress;
    _seconds.value = seconds.floor();
  }

  void _drag(double x) {
    final width = _waveKey.currentContext?.size?.width ?? 0;
    if (width <= 0 || _length <= 0) return;
    final along = Directionality.of(context) == TextDirection.rtl
        ? 1 - x / width
        : x / width;
    _dragging = true;
    _dragged = along.clamp(0.0, 1.0);
    _publish(_dragged!, _dragged! * _length);
  }

  void _drop({required bool seeks}) {
    _dragging = false;
    final to = _dragged;
    if (!seeks || to == null) {
      _dragged = null;
      _show(ref.read(playbackPositionProvider));
      return;
    }
    ref
        .read(musicPlayerControllerProvider)
        .seek(Duration(milliseconds: (to * _length * 1000).round()));
    // A seek the player turns down does not hold the wave.
    _wait?.cancel();
    _wait = Timer(const Duration(seconds: 2), () {
      if (!mounted || _dragging || _dragged != to) return;
      _dragged = null;
      _show(ref.read(playbackPositionProvider));
    });
  }

  @override
  void didUpdateWidget(_RowProgress oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.item.id != widget.item.id) _dragged = null;
  }

  @override
  void dispose() {
    _wait?.cancel();
    _shown.dispose();
    _seconds.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    _show(ref.read(playbackPositionProvider));
    if (TickerMode.valuesOf(context).enabled) {
      ref.listen(playbackPositionProvider, (_, next) => _show(next));
    }
    final still = MediaQuery.disableAnimationsOf(context);
    final wave = TweenAnimationBuilder<double>(
      tween: Tween(end: widget.playing && !still ? 1 : 0),
      duration: still
          ? Duration.zero
          : MotionPace.duration(const Duration(milliseconds: 260)),
      curve: Curves.easeInOut,
      builder: (context, swell, _) => CustomPaint(
        size: const Size(double.infinity, _waveHeight),
        painter: _WavePainter(
          progress: _shown,
          phase: _Turning.wave,
          swell: swell,
          color: widget.color,
          textDirection: Directionality.of(context),
        ),
      ),
    );
    final line = Row(
      children: [
        Expanded(
          child: RepaintBoundary(key: _waveKey, child: wave),
        ),
        const SizedBox(width: 10),
        ValueListenableBuilder(
          valueListenable: _seconds,
          builder: (context, seconds, _) =>
              Text(formatClock(seconds), style: widget.timeStyle, maxLines: 1),
        ),
      ],
    );
    if (!widget.live) return line;
    return GestureDetector(
      behavior: HitTestBehavior.translucent,
      excludeFromSemantics: true,
      onHorizontalDragStart: (details) => _drag(details.localPosition.dx),
      onHorizontalDragUpdate: (details) => _drag(details.localPosition.dx),
      onHorizontalDragEnd: (_) => _drop(seeks: true),
      onHorizontalDragCancel: () => _drop(seeks: false),
      child: ValueListenableBuilder(
        valueListenable: _seconds,
        child: line,
        builder: (context, _, line) => Semantics(
          role: SemanticsRole.progressBar,
          minValue: '0',
          maxValue: '100',
          value: '${(_shown.value * 100).round()}%',
          child: ExcludeSemantics(child: line),
        ),
      ),
    );
  }
}

class _WavePainter extends CustomPainter {
  _WavePainter({
    required this.progress,
    required this.phase,
    required this.swell,
    required this.color,
    required this.textDirection,
  }) : super(repaint: Listenable.merge([progress, phase]));

  final ValueNotifier<double> progress;
  final DecorativePhase phase;

  /// 0 for a straight line, as while paused, to 1 for the whole wave.
  final double swell;
  final Color color;
  final TextDirection textDirection;

  static const _stroke = 4.0;
  static const _amplitude = 3.4;
  static const _length = 20.0;

  /// Over how much of either end the wave dies down.
  static const _taper = 9.0;

  @override
  void paint(Canvas canvas, Size size) {
    if (textDirection == TextDirection.rtl) {
      canvas
        ..translate(size.width, 0)
        ..scale(-1, 1);
    }
    final y = size.height / 2;
    const left = _stroke / 2;
    final right = size.width - _stroke / 2;
    if (right <= left) return;
    final end = mix(left, right, progress.value.clamp(0.0, 1.0));
    final paint = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = _stroke
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round;
    if (end + _stroke * 2 < right) {
      canvas.drawLine(
        Offset(end + _stroke * 2, y),
        Offset(right, y),
        paint..color = color.withValues(alpha: color.a * 0.3),
      );
    }
    paint.color = color;
    final height = _amplitude * swell;
    if (height < 0.05) {
      canvas.drawLine(Offset(left, y), Offset(end, y), paint);
      return;
    }
    final path = Path()..moveTo(left, y);
    for (var x = left; x < end; x += 1.5) {
      final near = math.min(1.0, math.min(x - left, end - x) / _taper);
      path.lineTo(
        x,
        y +
            math.sin(((x - left) / _length - phase.value) * math.pi * 2) *
                height *
                near,
      );
    }
    canvas.drawPath(path..lineTo(end, y), paint);
  }

  @override
  bool shouldRepaint(_WavePainter oldDelegate) =>
      swell != oldDelegate.swell ||
      color != oldDelegate.color ||
      progress != oldDelegate.progress ||
      textDirection != oldDelegate.textDirection;
}
