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

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final playback = LookPlayback.of(context);
    if (_playback?.at != playback.at) {
      _playback?.at.removeListener(_moved);
      playback.at.addListener(_moved);
    }
    _playback = playback;
  }

  @override
  void dispose() {
    _next?.cancel();
    _playback?.at.removeListener(_moved);
    super.dispose();
  }

  Duration get _position => _playback!.at.value + _lead;

  void _moved() {
    if (!mounted) return;
    if (LyricsParser.activeIndex(_lines, _position) != _index) {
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

  void _wait() {
    _next?.cancel();
    final playback = _playback!;
    if (!playback.playing ||
        playback.seekPreview.value != null ||
        !LookStill.moves(context) ||
        _index + 1 >= _lines.length) {
      return;
    }
    final speed = ref.read(playbackStateProvider).value?.speed ?? 1;
    if (!speed.isFinite || speed <= 0) return;
    // Playback reports its place twice a second; between two reports the
    // next line starts by the clock.
    final wait = _lines[_index + 1].time - _position;
    _next = Timer(
      Duration(microseconds: math.max(0, wait.inMicroseconds ~/ speed)),
      () {
        if (!mounted) return;
        final to = _index + 1;
        setState(() => _early = to);
      },
    );
  }

  /// A line started by the clock before playback reported it.
  int? _early;

  @override
  Widget build(BuildContext context) {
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
    var position = _position;
    var index = LyricsParser.activeIndex(lines, position);
    final early = _early;
    _early = null;
    if (early == index + 1 && early! < lines.length) {
      index = early;
      position = lines[early].time;
    }
    _index = index;
    _wait();
    return widget.builder(context, lines, index, position);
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
            child: AnimatedSwitcher(
              duration: motion.duration,
              switchInCurve: motion.curve,
              switchOutCurve: motion.leaving,
              transitionBuilder: (child, animation) => AnimatedBuilder(
                animation: animation,
                child: child,
                builder: (context, child) {
                  final leaving =
                      animation.status == AnimationStatus.reverse ||
                      animation.status == AnimationStatus.dismissed;
                  final away = 1 - animation.value;
                  return Opacity(
                    opacity: (1 - away * 1.9).clamp(0, 1),
                    child: Transform.translate(
                      offset: Offset(
                        0,
                        away * box.height * (leaving ? -.35 : .35),
                      ),
                      child: child,
                    ),
                  );
                },
              ),
              child: MediaQuery.withNoTextScaling(
                key: ValueKey((playback.item?.id, math.max(0, index))),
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
          : _LyricLines(size: size, lines: lines, index: index, large: large),
    ),
  );

  Widget _single(BuildContext context, List<LyricLine> lines, int index) {
    final text = lines.isEmpty
        ? sample ?? ''
        : index < 0 || index >= lines.length
        ? ''
        : lines[index].text.trim();
    final fade = AppMotion.effects(
      context,
      const AppMotionSpec(Duration(milliseconds: 200), Curves.easeOut),
    );
    return AnimatedSwitcher(
      duration: fade.duration,
      layoutBuilder: (current, previous) => Stack(
        alignment: AlignmentDirectional.centerStart,
        children: [...previous, ?current],
      ),
      child: Text(
        text,
        key: ValueKey((index, text)),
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
  });

  final Size size;
  final List<LyricLine> lines;
  final int index;
  final bool large;

  @override
  State<_LyricLines> createState() => _LyricLinesState();
}

class _LyricLinesState extends State<_LyricLines> {
  final _scroll = ScrollController();
  final _keys = <int, GlobalKey>{};
  List<LyricLine>? _shown;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => _follow(jump: true));
  }

  @override
  void didUpdateWidget(_LyricLines old) {
    super.didUpdateWidget(old);
    final other = !identical(_shown, widget.lines);
    if (other) _keys.clear();
    if (other || old.index != widget.index || old.size != widget.size) {
      WidgetsBinding.instance.addPostFrameCallback((_) => _follow(jump: other));
    }
  }

  @override
  void dispose() {
    _scroll.dispose();
    super.dispose();
  }

  void _follow({required bool jump}) {
    if (!mounted || !_scroll.hasClients) return;
    _shown = widget.lines;
    final index = math.max(0, widget.index);
    final box = _keys[index]?.currentContext?.findRenderObject();
    if (box is! RenderBox || !box.attached) return;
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
            .clamp(0.0, _scroll.position.maxScrollExtent);
    final motion = AppMotion.spatialSlow(
      context,
      const AppMotionSpec(Duration(milliseconds: 500), Curves.easeOutCubic),
    );
    if (jump ||
        motion.duration == Duration.zero ||
        MaterialMotionScope.reduced(context)) {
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
    return SizedBox.fromSize(
      size: widget.size,
      child: ScrollEdgeFade(
        size: fontSize * 1.4,
        fadeContent: true,
        child: SingleChildScrollView(
          controller: _scroll,
          physics: const NeverScrollableScrollPhysics(),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              for (final (i, line) in widget.lines.indexed)
                GestureDetector(
                  key: _keys.putIfAbsent(i, GlobalKey.new),
                  behavior: HitTestBehavior.opaque,
                  onTap: () => unawaited(playback.seek(line.time)),
                  child: Padding(
                    padding: EdgeInsets.only(bottom: fontSize * .55),
                    child: AnimatedOpacity(
                      opacity: i == math.max(0, widget.index) ? 1 : .44,
                      duration: fade.duration,
                      curve: fade.curve,
                      child: SizedBox(
                        width: widget.size.width,
                        child: Text(
                          line.text.trim().isEmpty ? '•••' : line.text.trim(),
                          style: style,
                        ),
                      ),
                    ),
                  ),
                ),
              SizedBox(height: widget.size.height),
            ],
          ),
        ),
      ),
    );
  }
}
