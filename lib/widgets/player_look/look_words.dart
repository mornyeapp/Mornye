import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/scheduler.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mornye/models/player_look.dart';
import 'package:mornye/providers/lyrics_output_offset_provider.dart';
import 'package:mornye/providers/lyrics_translation_provider.dart';
import 'package:mornye/providers/music_player_provider.dart';
import 'package:mornye/providers/song_lyrics_offset_provider.dart';
import 'package:mornye/theme/app_motion.dart';
import 'package:mornye/theme/app_theme.dart';
import 'package:mornye/theme/material_motion.dart';
import 'package:mornye/utils/look_text.dart';
import 'package:mornye/utils/lyrics_parser.dart';
import 'package:mornye/utils/lyrics_timeline.dart';
import 'package:mornye/widgets/motion/step_swap.dart';
import 'package:mornye/widgets/player_look/look_playback.dart';
import 'package:mornye/widgets/player_lyrics.dart';
import 'package:mornye/widgets/scroll_edge_fade.dart';

/// The letters of a text at a size.
typedef LookLetters = TextStyle Function(double size);

/// The letters of a player's title, in the app's own font.
TextStyle lookTitleStyle(
  BuildContext context,
  LookTitle title,
  double size, {
  Color? color,
  double height = 1.06,
}) {
  final theme = Theme.of(context);
  return lookTitleStyleOf(
    theme.textTheme.headlineMedium ?? const TextStyle(),
    title,
    size,
    color: color ?? theme.colorScheme.onSurface,
    height: height,
  );
}

/// [lookTitleStyle] in the font of [base], where there are no widgets.
TextStyle lookTitleStyleOf(
  TextStyle base,
  LookTitle title,
  double size, {
  required Color color,
  double height = 1.06,
}) {
  final round =
      title == LookTitle.round && base.fontFamily == AppTheme.bundledFontFamily;
  return base.copyWith(
    fontSize: size,
    height: height,
    letterSpacing: size > 30
        ? size * -.02
        : size > 20
        ? size * -.012
        : 0,
    fontWeight: switch (title) {
      LookTitle.plain => FontWeight.w700,
      LookTitle.light => FontWeight.w400,
      LookTitle.heavy => FontWeight.w900,
      LookTitle.round => FontWeight.w800,
    },
    fontVariations: [
      if (base.fontFamily == AppTheme.bundledFontFamily)
        FontVariation('ROND', round ? AppTheme.brandRoundness : 0),
    ],
    color: color,
  );
}

/// The line being sung, for [builder] to draw. It builds again only when
/// another line starts, or the song's place jumps.
class LookLyricClock extends ConsumerStatefulWidget {
  const LookLyricClock({super.key, required this.builder});

  final Widget Function(
    BuildContext context,
    List<LyricLine> lines,
    int index,
    Duration position,
  )
  builder;

  @override
  ConsumerState<LookLyricClock> createState() => _LookLyricClockState();
}

class _LookLyricClockState extends ConsumerState<LookLyricClock> {
  static const _lead = Duration(milliseconds: 80);

  ParsedLyrics? _source;
  int? _offset;
  List<LyricLine> _lines = const [];
  int _index = -1;
  Timer? _next;
  LookPlayback? _playback;
  bool _live = false;
  bool _seeking = false;
  Duration? _visibleStart;
  double _speed = 1;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final playback = LookPlayback.of(context);
    final live = LookStill.moves(context);
    if (_playback?.at != playback.at ||
        _playback?.seekPreview != playback.seekPreview ||
        _live != live) {
      _playback?.at.removeListener(_moved);
      _playback?.seekPreview.removeListener(_moved);
      if (live) {
        playback.at.addListener(_moved);
        // A hold can begin or end without changing the reported position.
        playback.seekPreview.addListener(_moved);
      }
    }
    if (_playback?.item?.id != playback.item?.id ||
        !identical(_playback?.lines, playback.lines) ||
        _live != live) {
      _visibleStart = null;
    }
    _live = live;
    _playback = playback;
  }

  @override
  void dispose() {
    _next?.cancel();
    _playback?.at.removeListener(_moved);
    _playback?.seekPreview.removeListener(_moved);
    super.dispose();
  }

  bool get _running =>
      _live && _playback!.playing && _playback!.seekPreview.value == null;

  Duration get _position {
    final playback = _playback!;
    final preview = playback.seekPreview.value;
    if (preview != null) return preview;
    // The value on the scope is sampled only twice a second. Between samples
    // read the same advancing audio clock as the full lyrics view.
    final now = _running
        ? ref.read(playbackStateProvider).value?.position
        : null;
    return (now ?? playback.at.value) + _lead;
  }

  Duration _steady(Duration position) {
    final shown = _visibleStart;
    if (_running &&
        shown != null &&
        position < shown &&
        shown - position < const Duration(milliseconds: 750)) {
      // A slightly late report after a boundary must not revive the old line.
      return shown;
    }
    return position;
  }

  void _moved() {
    if (!mounted || !_live) return;
    final position = _position;
    if (!_running) _visibleStart = null;
    // Grabbing the current phrase also settles a transition in progress.
    if (_seeking == (_playback!.seekPreview.value != null) &&
        LyricsParser.activeIndex(_lines, _steady(position)) == _index) {
      // A seek within the line still changes when its successor is due.
      _wait(position);
    } else {
      _next?.cancel();
      // The place can be reported while a frame builds.
      if (SchedulerBinding.instance.schedulerPhase ==
          SchedulerPhase.persistentCallbacks) {
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (mounted) setState(() {});
        });
      } else {
        setState(() {});
      }
    }
  }

  List<LyricLine> _timeline(ParsedLyrics lyrics, int offset) {
    if (identical(lyrics, _source) && offset == _offset) return _lines;
    _visibleStart = null;
    _source = lyrics;
    _offset = offset;
    return _lines = lyrics.synced
        ? lyricsWithDisplayEnds(
            lyricsTimelineWithGaps(
              lyricsShiftedBy(
                lyrics.lines,
                Duration(milliseconds: offset),
              ).where((line) => !line.isBackground),
            ),
          )
        : const [];
  }

  void _wait(Duration position) {
    _next?.cancel();
    if (!_running ||
        !_speed.isFinite ||
        _speed <= 0 ||
        _index + 1 >= _lines.length) {
      return;
    }
    final wait = _lines[_index + 1].time - position;
    final ms = (wait.inMicroseconds / (1000 * _speed)).ceil();
    _next = Timer(Duration(milliseconds: math.max(1, ms)), _moved);
  }

  @override
  Widget build(BuildContext context) {
    if (_live && _playback!.playing) {
      _speed = ref.watch(
        playbackStateProvider.select((state) => state.value?.speed ?? 1.0),
      );
    }
    if (LookPlayback.of(context).lines case final lines?) {
      _lines = lines;
      return _shown(context, lines);
    }
    final output = ref.watch(lyricsOutputOffsetMsProvider);
    final songs = ref.watch(songLyricsOffsetsProvider);
    ref.watch(lyricsTranslationProvider.select((state) => state.results));
    final translation = ref.read(lyricsTranslationProvider.notifier);
    final metadata = LookPlayback.of(context).metadata;
    return ListenableBuilder(
      listenable: metadata,
      builder: (context, _) {
        final offset =
            output +
            (songs[songLyricsOffsetKeyOf(metadata.item)]?.offsetMs ?? 0);
        return _shown(
          context,
          _timeline(translation.shown(metadata.lyrics), offset),
        );
      },
    );
  }

  Widget _shown(BuildContext context, List<LyricLine> lines) {
    _seeking = _playback!.seekPreview.value != null;
    final reported = _position;
    final position = _steady(reported);
    _index = LyricsParser.activeIndex(lines, position);
    _visibleStart = _running && _index >= 0 ? lines[_index].time : null;
    _wait(reported);
    return widget.builder(context, lines, _index, position);
  }
}

/// The line being sung, as large as it fits, in place of the cover.
class LookWords extends StatelessWidget {
  const LookWords({super.key, required this.middle, required this.title});

  final bool middle;
  final LookTitle title;

  static const _sizes = [.2, .175, .15, .13, .11, .095, .08, .068];

  TextStyle _style(BuildContext context, String text, Size box) => fit(
    text,
    box,
    (size) => lookTitleStyle(context, title, size, height: 1.08),
  );

  /// The largest [letters] in which [text] fits into [box].
  static TextStyle fit(String text, Size box, LookLetters letters) {
    late TextStyle style;
    for (final size in _sizes) {
      style = letters(box.width * size);
      final painter = TextPainter(
        text: TextSpan(text: text, style: style),
        textDirection: TextDirection.ltr,
      )..layout(maxWidth: box.width);
      final word = painter.minIntrinsicWidth;
      final fits = painter.height <= box.height && word <= box.width;
      painter.dispose();
      if (fits) break;
    }
    return style;
  }

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, constraints) {
      final box = constraints.biggest;
      final motion = AppMotion.spatial(
        context,
        const AppMotionSpec(Duration(milliseconds: 420), Curves.easeOutCubic),
      );
      final playback = LookPlayback.of(context);
      final color = Theme.of(context).colorScheme.onSurface;
      return LookLyricClock(
        builder: (context, lines, index, position) {
          final line = lines.isEmpty ? null : lines[math.max(0, index)];
          final text = line?.text.trim() ?? '';
          final style = _style(context, text, box);
          final Widget child;
          if (line == null || text.isEmpty) {
            child = Row(
              mainAxisAlignment: middle
                  ? MainAxisAlignment.center
                  : MainAxisAlignment.start,
              children: [
                for (var i = 0; i < 3; i++)
                  Padding(
                    padding: EdgeInsetsDirectional.only(end: box.width * .05),
                    child: DecoratedBox(
                      decoration: ShapeDecoration(
                        color: color,
                        shape: const CircleBorder(),
                      ),
                      child: SizedBox.square(dimension: box.width * .072),
                    ),
                  ),
              ],
            );
          } else if (line.hasWordTiming && index >= 0) {
            child = WordTimedLyricLine(
              line: line,
              initialPosition: position,
              seekPreview: playback.seekPreview,
              style: style,
              textAlign: middle ? TextAlign.center : TextAlign.start,
            );
          } else {
            child = Text(
              text,
              textScaler: TextScaler.noScaling,
              textAlign: middle ? TextAlign.center : TextAlign.start,
              style: style,
            );
          }
          return ClipRect(
            child: StepSwap.passing(
              value: (playback.item?.id, math.max(0, index)),
              step: 1,
              axis: Axis.vertical,
              distance: box.height * .35,
              motion: motion,
              fade: 1.9,
              moving:
                  LookStill.moves(context) &&
                  playback.seekPreview.value == null,
              child: MediaQuery.withNoTextScaling(
                child: SizedBox(
                  width: box.width,
                  height: box.height,
                  child: Align(
                    alignment: middle
                        ? Alignment.center
                        : AlignmentDirectional.centerStart,
                    child: child,
                  ),
                ),
              ),
            ),
          );
        },
      );
    },
  );
}

/// Short lyrics fade in place during playback and track a seek directly.
Widget lookLyricFade(
  BuildContext context, {
  required Object line,
  required Widget child,
  AlignmentGeometry alignment = AlignmentDirectional.centerStart,
}) {
  final fade = AppMotion.effects(
    context,
    const AppMotionSpec(Duration(milliseconds: 200), Curves.linear),
  );
  return StepSwap.passing(
    value: line,
    step: 0,
    distance: 0,
    alignment: alignment,
    motion: AppMotionSpec(fade.duration, Curves.linear),
    fade: 1,
    moving:
        LookStill.moves(context) &&
        LookPlayback.of(context).seekPreview.value == null,
    child: child,
  );
}

/// The song's lyrics in a box: one line where it is low, and otherwise the
/// lines around the one being sung.
class LookLyricBox extends StatelessWidget {
  const LookLyricBox({
    super.key,
    required this.size,
    this.sample,
    this.large = false,
  });

  final Size size;

  /// In letters to read from afar, on a lock screen.
  final bool large;

  /// Stands in for the lines of a song without lyrics while a player is put
  /// together.
  final String? sample;

  static const _low = 74.0;

  @override
  Widget build(BuildContext context) => LookTextScale(
    child: LookLyricClock(
      builder: (context, lines, index, position) =>
          size.height < _low || lines.isEmpty
          ? _single(context, lines, index)
          : _LyricLines(
              size: size,
              lines: lines,
              index: index,
              large: large,
              moves:
                  LookStill.moves(context) &&
                  !MaterialMotionScope.reduced(context),
            ),
    ),
  );

  Widget _single(BuildContext context, List<LyricLine> lines, int index) {
    final text = lines.isEmpty
        ? sample ?? ''
        : index < 0 || index >= lines.length
        ? ''
        : lines[index].text.trim();
    return lookLyricFade(
      context,
      line: (index, text),
      child: Text(
        text,
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
        style: Theme.of(context).textTheme.titleMedium!.copyWith(
          fontSize: (size.height * .45).clamp(15, 22),
          height: 1.3,
          fontWeight: FontWeight.w600,
          color: Theme.of(context).colorScheme.primary,
        ),
      ),
    );
  }
}

class _LyricLines extends StatefulWidget {
  const _LyricLines({
    required this.size,
    required this.lines,
    required this.index,
    required this.large,
    required this.moves,
  });

  final Size size;
  final List<LyricLine> lines;
  final int index;
  final bool large;
  final bool moves;

  @override
  State<_LyricLines> createState() => _LyricLinesState();
}

class _LyricLinesState extends State<_LyricLines> {
  final _scroll = ScrollController(keepScrollOffset: false);
  final _keys = <int, GlobalKey>{};
  static const _forward = ValueKey('current and following lines');
  Key _window = UniqueKey();
  late int _first;

  int get _index => math.max(0, widget.index);

  @override
  void initState() {
    super.initState();
    _first = math.max(0, _index - 1);
    WidgetsBinding.instance.addPostFrameCallback((_) => _follow(jump: true));
  }

  @override
  void didUpdateWidget(_LyricLines old) {
    super.didUpdateWidget(old);
    final other = !identical(old.lines, widget.lines);
    final settle = old.moves && !widget.moves;
    if (!other &&
        !settle &&
        old.index == widget.index &&
        old.size == widget.size &&
        old.large == widget.large) {
      return;
    }
    _keys.removeWhere((_, key) => key.currentContext == null);
    // The same viewport glides in both directions for adjacent lines. For
    // a distant seek start beside the target, without laying out the song
    // from the beginning or racing through hundreds of intervening lines.
    final jump = other || !_keys.containsKey(_index);
    if (jump) _centerOn(math.max(0, _index - 1));
    WidgetsBinding.instance.addPostFrameCallback((_) => _follow(jump: jump));
  }

  void _centerOn(int first) {
    _first = first;
    _window = UniqueKey();
    _keys.clear();
  }

  @override
  void dispose() {
    _scroll.dispose();
    super.dispose();
  }

  void _follow({required bool jump}) {
    if (!mounted || !_scroll.hasClients) return;
    final index = _index;
    final box = _keys[index]?.currentContext?.findRenderObject();
    if (box is! RenderBox || !box.attached) {
      // A wrapped previous line can be taller than the whole cache.
      if (_first != index) setState(() => _centerOn(index));
      return;
    }
    final viewport = context.findRenderObject()! as RenderBox;
    // The line before stays in sight where there is room for it.
    final before = index == 0
        ? 0.0
        : math.min(
            widget.size.height * .42,
            _keys[index - 1]?.currentContext?.size?.height ?? 0,
          );
    final to =
        (_scroll.offset +
                box.localToGlobal(Offset.zero, ancestor: viewport).dy -
                before)
            .clamp(
              _scroll.position.minScrollExtent,
              _scroll.position.maxScrollExtent,
            );
    final motion = AppMotion.spatialSlow(
      context,
      const AppMotionSpec(Duration(milliseconds: 500), Curves.easeOutCubic),
    );
    if (jump || !widget.moves || motion.duration == Duration.zero) {
      _scroll.jumpTo(to);
    } else {
      _scroll.animateTo(to, duration: motion.duration, curve: motion.curve);
    }
  }

  @override
  Widget build(BuildContext context) {
    final playback = LookPlayback.of(context);
    final scheme = Theme.of(context).colorScheme;
    final fontSize = widget.large
        ? math
              .min(widget.size.width / 9.4, widget.size.height / 4.6)
              .clamp(15.0, 78.0)
        : (widget.size.width / 14.5).clamp(15.0, 46.0);
    final style = Theme.of(context).textTheme.titleLarge!.copyWith(
      fontSize: fontSize,
      height: 1.22,
      fontWeight: FontWeight.w700,
      color: scheme.onSurface,
    );
    final fade = AppMotion.effects(
      context,
      const AppMotionSpec(Duration(milliseconds: 260), Curves.easeOut),
    );
    Widget row(int i) {
      final line = widget.lines[i];
      final text = line.text.trim();
      final opacity = i == _index ? 1.0 : .44;
      final label = Text(text.isEmpty ? '•••' : text, style: style);
      return IndexedSemantics(
        index: i,
        child: GestureDetector(
          key: _keys.putIfAbsent(i, GlobalKey.new),
          behavior: HitTestBehavior.opaque,
          onTap: () => unawaited(playback.seek(line.time)),
          child: Padding(
            padding: EdgeInsets.only(bottom: fontSize * .55),
            child: widget.moves
                ? AnimatedOpacity(
                    opacity: opacity,
                    duration: fade.duration,
                    curve: fade.curve,
                    child: label,
                  )
                : Opacity(opacity: opacity, child: label),
          ),
        ),
      );
    }

    return SizedBox.fromSize(
      size: widget.size,
      child: ScrollEdgeFade(
        size: fontSize * 1.4,
        fadeContent: true,
        child: CustomScrollView(
          key: _window,
          controller: _scroll,
          physics: const NeverScrollableScrollPhysics(),
          center: _forward,
          semanticChildCount: widget.lines.length,
          slivers: [
            if (_first > 0)
              SliverList.builder(
                itemCount: _first,
                addSemanticIndexes: false,
                addAutomaticKeepAlives: false,
                itemBuilder: (_, i) => row(_first - i - 1),
              ),
            SliverList.builder(
              key: _forward,
              itemCount: widget.lines.length - _first,
              addSemanticIndexes: false,
              addAutomaticKeepAlives: false,
              itemBuilder: (_, i) => row(_first + i),
            ),
            SliverToBoxAdapter(child: SizedBox(height: widget.size.height)),
          ],
        ),
      ),
    );
  }
}
