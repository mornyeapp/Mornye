import 'dart:async';
import 'dart:math' as math;
import 'dart:ui' show lerpDouble;

import 'package:audio_service/audio_service.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/gestures.dart' show PointerScrollEvent;
import 'package:flutter/physics.dart';
import 'package:flutter/rendering.dart' show ScrollDirection;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mornye/l10n/l10n.dart';
import 'package:mornye/providers/music_player_provider.dart';
import 'package:mornye/providers/song_lyrics_offset_provider.dart';
import 'package:mornye/theme/app_motion.dart';
import 'package:mornye/theme/material_motion.dart';
import 'package:mornye/theme/mornye_theme.dart';
import 'package:mornye/utils/desktop_platform.dart';
import 'package:mornye/utils/lyrics_parser.dart';
import 'package:mornye/utils/lyrics_timeline.dart';
import 'package:mornye/utils/text_direction.dart';
import 'package:mornye/widgets/app_icon.dart';
import 'package:mornye/widgets/expressive_icon_button.dart';
import 'package:mornye/widgets/indexed_extent_sliver.dart';
import 'package:mornye/widgets/motion/material_motion_route.dart';
import 'package:mornye/widgets/motion/step_swap.dart';
import 'package:mornye/widgets/player_lyric_preview.dart'
    show shouldRefreshLyricPreview;
import 'package:mornye/widgets/song_details/fact_run.dart';
import 'package:mornye/widgets/song_details/fact_tile.dart';

/// The words of one song, line by line.
@immutable
class SongLyrics {
  const SongLyrics._(this.lines, this.directions, {required this.synced});

  /// Reads [raw], the lyrics as they were stored, or else [plain] text.
  static SongLyrics? parse(String? raw, String? plain) {
    final parsed = raw == null || raw.trim().isEmpty
        ? ParsedLyrics.empty
        : LyricsParser.parse(raw);
    if (parsed.synced && parsed.lines.isNotEmpty) {
      return SongLyrics._(
        parsed.lines,
        lyricLineDirections(parsed.lines.map((line) => line.text)),
        synced: true,
      );
    }
    final text = plain?.trim() ?? '';
    if (text.isEmpty) return null;
    final lines = [
      for (final line in text.split('\n'))
        LyricLine(time: Duration.zero, text: line.trim()),
    ];
    return SongLyrics._(
      lines,
      lyricLineDirections(lines.map((line) => line.text)),
      synced: false,
    );
  }

  final List<LyricLine> lines;
  final List<TextDirection?> directions;
  final bool synced;
}

/// The line of [lyrics] being sung: -1 before the first.
typedef SungLine = ({SongLyrics lyrics, int index});

/// Follows the playing song through its [lyrics]. The line it tells is null
/// while the song does not play or its words carry no times.
class SungLineFollower extends ConsumerStatefulWidget {
  const SungLineFollower({
    super.key,
    required this.lyrics,
    required this.plays,
    required this.builder,
  });

  final SongLyrics? lyrics;

  /// Whether the page's song is the one playing now.
  final bool plays;
  final Widget Function(BuildContext context, ValueListenable<SungLine?> sung)
  builder;

  @override
  ConsumerState<SungLineFollower> createState() => _SungLineFollowerState();
}

class _SungLineFollowerState extends ConsumerState<SungLineFollower> {
  /// A line lights up this early, so it is lit as its first word starts.
  static const _lead = Duration(milliseconds: 80);

  final _sung = ValueNotifier<SungLine?>(null);
  Timer? _next;
  SongLyrics? _shifted;
  int? _offsetMs;
  List<LyricLine> _times = const [];

  @override
  void dispose() {
    _next?.cancel();
    _sung.dispose();
    super.dispose();
  }

  List<LyricLine> _timesOf(SongLyrics lyrics, int offsetMs) {
    if (!identical(lyrics, _shifted) || offsetMs != _offsetMs) {
      _shifted = lyrics;
      _offsetMs = offsetMs;
      _times = lyricsShiftedBy(lyrics.lines, Duration(milliseconds: offsetMs));
    }
    return _times;
  }

  void _follow() {
    _next?.cancel();
    if (!mounted) return;
    final lyrics = widget.lyrics;
    final state = ref.read(playbackStateProvider).value;
    if (lyrics == null ||
        !lyrics.synced ||
        !widget.plays ||
        state == null ||
        !state.playing) {
      _sung.value = null;
      return;
    }
    final song = songLyricsOffsetKeyOf(
      ref.read(currentMediaItemProvider).value,
    );
    final times = _timesOf(
      lyrics,
      ref.read(lyricsOffsetMsForSongProvider(song)),
    );
    final position = state.position + _lead;
    final index = LyricsParser.activeIndex(times, position);
    // A gap keeps the line before it lit.
    var lit = index;
    while (lit >= 0 && lyrics.lines[lit].text.isEmpty) {
      lit--;
    }
    _sung.value = (lyrics: lyrics, index: lit);
    final speed = state.speed;
    if (index + 1 >= times.length ||
        state.processingState != AudioProcessingState.ready ||
        !speed.isFinite ||
        speed <= 0) {
      return;
    }
    final wait = times[index + 1].time - position;
    _next = Timer(
      Duration(microseconds: math.max(1000, wait.inMicroseconds ~/ speed)),
      _follow,
    );
  }

  @override
  Widget build(BuildContext context) {
    if (TickerMode.valuesOf(context).enabled) {
      ref.listen(playbackStateProvider, (previous, next) {
        if (shouldRefreshLyricPreview(previous?.value, next.value)) _follow();
      });
      ref.listen(songLyricsOffsetsProvider, (_, _) => _follow());
      WidgetsBinding.instance.addPostFrameCallback((_) => _follow());
    } else {
      _next?.cancel();
    }
    return widget.builder(context, _sung);
  }
}

/// Plays the song of [row] in the app's player, from [at] where given.
/// [open] starts it where another song is on.
Future<void> playSongFrom(
  WidgetRef ref,
  PlaybackRowKey row, {
  required Future<void> Function()? open,
  Duration? at,
}) async {
  final playback = mediaItemPlaybackUiProvider(row);
  final before = ref.read(playback);
  if (!before.isCurrent) {
    if (open == null) return;
    await open();
    // A missing file or a newer selection can leave a different song on.
    if (at == null || !ref.context.mounted || !ref.read(playback).isCurrent) {
      return;
    }
  }
  final player = ref.read(musicPlayerControllerProvider);
  if (at != null) {
    final now = songLyricsOffsetKeyOf(ref.read(currentMediaItemProvider).value);
    final offset = ref.read(lyricsOffsetMsForSongProvider(now));
    final place = at + Duration(milliseconds: offset);
    await player.seek(place < Duration.zero ? Duration.zero : place);
  }
  if (before.isCurrent && !before.isPlaying && ref.context.mounted) {
    final now = ref.read(playback);
    if (now.isCurrent && !now.isPlaying) {
      await player.togglePlayPause(false);
    }
  }
}

/// How large the lines are drawn, and the room around them.
@immutable
class WordsSize {
  const WordsSize(this.size, this.height, this.gap);

  static const card = WordsSize(21, 27, 5);
  static const sheet = WordsSize(27, 34, 7);
  static WordsSize get column => isDesktopPlatform
      ? const WordsSize(21, 27, 6)
      : const WordsSize(23, 29, 7);

  final double size;
  final double height;
  final double gap;

  TextStyle _style(BuildContext context) =>
      SongTextStyles.heading(context).copyWith(
        fontSize: size,
        height: height / size,
        letterSpacing: -0.012 * size,
      );

  TextStyle get _translation => TextStyle(fontSize: size * 0.68, height: 1.35);
}

/// The lines of a song under each other, the sung one lit.
class SongWordsLines extends StatelessWidget {
  const SongWordsLines({
    super.key,
    required this.lyrics,
    required this.sung,
    required this.size,
    this.keys,
    this.rows,
    this.onLine,
  });

  final SongLyrics lyrics;
  final ValueListenable<SungLine?> sung;
  final WordsSize size;

  /// Finds each line's place, for a view that follows the song.
  final List<GlobalKey>? keys;

  /// A bounded view can ask for just the lines on screen. An expanded
  /// card in the page's scroll view still needs the whole column.
  final Widget Function(IndexedWidgetBuilder line)? rows;

  /// Plays from a line's time.
  final ValueChanged<LyricLine>? onLine;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final style = size._style(context);
    final duration =
        lyrics.synced &&
            MaterialMotionScope.allows(context, MaterialMotionTier.mid)
        ? MotionPace.duration(const Duration(milliseconds: 300))
        : Duration.zero;
    Widget row(BuildContext context, int index) {
      final line = lyrics.lines[index];
      if (line.text.isEmpty) return SizedBox(key: keys?[index], height: 16);
      return _line(
        line,
        index,
        style: style,
        scheme: scheme,
        duration: duration,
      );
    }

    return ValueListenableBuilder(
      valueListenable: sung,
      builder: (context, now, child) => _SungIndex(
        identical(now?.lyrics, lyrics) ? now!.index : null,
        child: child!,
      ),
      child:
          rows?.call(row) ??
          Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: List.generate(
              lyrics.lines.length,
              (i) => row(context, i),
            ),
          ),
    );
  }

  Widget _line(
    LyricLine line,
    int index, {
    required TextStyle style,
    required ColorScheme scheme,
    required Duration duration,
  }) {
    final translation = line.translation?.trim() ?? '';
    final text = Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text(line.text, textDirection: lyrics.directions[index]),
        if (translation.isNotEmpty) Text(translation, style: size._translation),
      ],
    );
    Widget words = Padding(
      padding: EdgeInsets.symmetric(vertical: size.gap),
      child: Builder(
        builder: (context) {
          final lit = _SungIndex.of(context, index);
          final colored = style.copyWith(
            color: lit == index
                // Mornye lights words in white or black, as its player does.
                ? (context.isMornye ? scheme.onSurface : scheme.primary)
                : scheme.onSurface.withValues(alpha: lit == null ? .92 : .42),
          );
          if (duration == Duration.zero) {
            return DefaultTextStyle(style: colored, child: text);
          }
          return AnimatedDefaultTextStyle(
            style: colored,
            duration: duration,
            child: text,
          );
        },
      ),
    );
    if (onLine != null && lyrics.synced) {
      words = MergeSemantics(
        child: Semantics(
          button: true,
          child: MouseRegion(
            cursor: isDesktopPlatform
                ? SystemMouseCursors.click
                : MouseCursor.defer,
            child: GestureDetector(
              behavior: HitTestBehavior.opaque,
              onTap: () => onLine!(line),
              child: words,
            ),
          ),
        ),
      );
    }
    return KeyedSubtree(key: keys?[index], child: words);
  }
}

/// Playback normally changes two colours. Starting or stopping playback
/// changes every line between its resting and its dimmed colour.
class _SungIndex extends InheritedModel<int> {
  const _SungIndex(this.index, {required super.child});

  final int? index;

  static int? of(BuildContext context, int line) =>
      InheritedModel.inheritFrom<_SungIndex>(context, aspect: line)?.index;

  @override
  bool updateShouldNotify(_SungIndex oldWidget) => oldWidget.index != index;

  @override
  bool updateShouldNotifyDependent(_SungIndex oldWidget, Set<int> lines) =>
      index == null ||
      oldWidget.index == null ||
      lines.contains(index) ||
      lines.contains(oldWidget.index);
}

/// [SongWordsLines] in a box that keeps the sung line in sight. Scrolling by
/// hand holds it for a few seconds.
class FollowingWords extends StatefulWidget {
  const FollowingWords({
    super.key,
    required this.lyrics,
    required this.sung,
    required this.size,
    this.padding = EdgeInsets.zero,
    this.onLine,
    this.lineTop,
    this.scrolls = true,
  });

  final SongLyrics lyrics;
  final ValueListenable<SungLine?> sung;
  final WordsSize size;
  final EdgeInsetsGeometry padding;
  final ValueChanged<LyricLine>? onLine;

  /// How far below the top the sung line stays: 30% of the box unless set.
  final double? lineTop;

  /// Whether it can be scrolled by hand.
  final bool scrolls;

  @override
  State<FollowingWords> createState() => _FollowingWordsState();
}

class _FollowingWordsState extends State<FollowingWords> {
  static const _hold = Duration(seconds: 3);

  final _scroll = ScrollController(keepScrollOffset: false);
  List<GlobalKey>? _keys;
  Record? _layout;
  _WordRows? _rows;
  Timer? _held;
  Future<void>? _glide;
  bool _visible = false;
  bool _still = false;
  bool _placing = false;
  bool _reset = false;

  @override
  void initState() {
    super.initState();
    widget.sung.addListener(_follow);
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final visible = TickerMode.valuesOf(context).enabled;
    final still = !MaterialMotionScope.allows(context, MaterialMotionTier.mid);
    if (visible && (!_visible || still != _still)) _placeAfterLayout();
    _visible = visible;
    _still = still;
  }

  // The incoming song's keys are ready only after its lines have been laid
  // out. A change of motion preference can happen in the same frame.
  void _placeAfterLayout({bool jump = true}) {
    if (_placing) return;
    _placing = true;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      _placing = false;
      _follow(jump: jump);
    });
  }

  @override
  void didUpdateWidget(FollowingWords oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.sung != widget.sung) {
      oldWidget.sung.removeListener(_follow);
      widget.sung.addListener(_follow);
      _placeAfterLayout();
    }
    if (!identical(oldWidget.lyrics, widget.lyrics)) {
      _keys = null;
      _layout = null;
      _rows?.dispose();
      _rows = null;
      _held?.cancel();
      _held = null;
      _reset = true;
      _placeAfterLayout();
    }
  }

  @override
  void dispose() {
    widget.sung.removeListener(_follow);
    _held?.cancel();
    _rows?.dispose();
    _scroll.dispose();
    super.dispose();
  }

  void _pause({bool scrolling = false}) {
    _glide = null;
    _held?.cancel();
    if (scrolling) {
      _held = null;
      return;
    }
    _held = Timer(_hold, () {
      _held = null;
      _follow();
    });
  }

  void _follow({bool jump = false}) {
    if (!mounted ||
        !_visible ||
        _placing ||
        _held != null ||
        !_scroll.hasClients ||
        (!_reset &&
            _scroll.position.userScrollDirection != ScrollDirection.idle) ||
        !_scroll.position.hasContentDimensions) {
      return;
    }
    final now = widget.sung.value;
    final reset = _reset;
    _reset = false;
    if (now == null || !identical(now.lyrics, widget.lyrics)) {
      if (reset) _scroll.jumpTo(0);
      return;
    }
    var to = 0.0;
    if (now.index >= 0) {
      final viewport = _scroll.position.viewportDimension;
      final focus = widget.lineTop ?? viewport * .3;
      final rows = _rows;
      if (rows != null) {
        if (now.index >= rows.count) return;
        final padding = widget.padding.resolve(Directionality.of(context));
        final known = rows._known;
        to = padding.top + rows.start(now.index) - focus;
        // Include the part below the target before deciding where the
        // bottom of the list limits its travel. The last line can wrap.
        rows.measureThrough(to + viewport - padding.vertical);
        to = math.min(to, rows.total + padding.vertical - viewport);
        // A far seek can reach wrapped lines beyond the previous estimate.
        // Refresh the range before starting the glide rather than clipping it.
        if (known != rows._known &&
            to > _scroll.position.maxScrollExtent + .1) {
          setState(() {});
          _placeAfterLayout(jump: jump);
          return;
        }
      } else {
        final line = _keys
            ?.elementAtOrNull(now.index)
            ?.currentContext
            ?.findRenderObject();
        final box = context.findRenderObject();
        if (line is! RenderBox || box is! RenderBox || !line.hasSize) return;
        to =
            _scroll.offset +
            line.localToGlobal(Offset.zero, ancestor: box).dy -
            focus;
      }
    }
    to = to.clamp(0.0, _scroll.position.maxScrollExtent);
    final close = (to - _scroll.offset).abs() < 0.5;
    // A seek can return to this exact spot while we're still gliding away
    // from it. Cancel that motion without interrupting a user's drag.
    if (close && _glide == null) return;
    if (close || jump || _still) {
      _glide = null;
      _scroll.jumpTo(to);
      return;
    }
    final glide = _scroll.animateTo(
      to,
      duration: MotionPace.duration(const Duration(milliseconds: 700)),
      curve: Curves.easeOutCubic,
    );
    _glide = glide;
    unawaited(
      glide.whenComplete(() {
        if (_glide == glide) _glide = null;
      }),
    );
  }

  @override
  Widget build(BuildContext context) => Listener(
    onPointerSignal: widget.scrolls
        ? (event) {
            if (event is PointerScrollEvent) _pause();
          }
        : null,
    child: NotificationListener<UserScrollNotification>(
      onNotification: (notification) {
        // Count the reading time from the end of the drag and its fling.
        if (notification.depth == 0) {
          _pause(scrolling: notification.direction != ScrollDirection.idle);
        }
        return false;
      },
      child: ScrollConfiguration(
        behavior: ScrollConfiguration.of(context).copyWith(scrollbars: false),
        child: LayoutBuilder(builder: _lines),
      ),
    ),
  );

  Widget _lines(BuildContext context, BoxConstraints constraints) {
    final lyrics = widget.lyrics;
    final count = lyrics.lines.length;
    final physics = widget.scrolls
        ? null
        : const NeverScrollableScrollPhysics();
    // Short cards are cheap to lay out directly. Let Text handle any
    // platform spacing overrides that change the measured paragraph.
    if (!constraints.hasBoundedHeight ||
        lyrics.synced &&
            (count <= 48 ||
                MediaQuery.maybeLineHeightScaleFactorOverrideOf(context) !=
                    null ||
                MediaQuery.maybeLetterSpacingOverrideOf(context) != null ||
                MediaQuery.maybeWordSpacingOverrideOf(context) != null)) {
      if (_rows != null) _placeAfterLayout();
      _layout = null;
      _rows?.dispose();
      _rows = null;
      return SingleChildScrollView(
        controller: _scroll,
        physics: physics,
        padding: widget.padding,
        child: SongWordsLines(
          lyrics: lyrics,
          sung: widget.sung,
          size: widget.size,
          keys: _keys ??= List.generate(count, (_) => GlobalKey()),
          onLine: widget.onLine,
        ),
      );
    }
    _keys = null;
    if (lyrics.synced) _measure(context, constraints.maxWidth);
    final rows = _rows;
    return SongWordsLines(
      lyrics: lyrics,
      sung: widget.sung,
      size: widget.size,
      onLine: widget.onLine,
      rows: (row) => CustomScrollView(
        controller: _scroll,
        physics: physics,
        semanticChildCount: count,
        slivers: [
          SliverPadding(
            padding: widget.padding,
            sliver: rows == null
                ? SliverList.builder(itemCount: count, itemBuilder: row)
                : IndexedExtentSliver(
                    sizes: rows,
                    delegate: SliverChildBuilderDelegate(
                      row,
                      childCount: count,
                    ),
                  ),
          ),
        ],
      ),
    );
  }

  // A seek can land far beyond the rows on screen. Keep their exact
  // wrapped heights so the normal glide can go there in one movement.
  void _measure(BuildContext context, double available) {
    final direction = Directionality.of(context);
    final padding = widget.padding.resolve(direction);
    final width = math.max(0.0, available - padding.horizontal);
    final size = widget.size;
    final style = size._style(context);
    final scaler = MediaQuery.textScalerOf(context);
    final locale = Localizations.maybeLocaleOf(context);
    final behavior = DefaultTextHeightBehavior.maybeOf(context);
    final layout = (
      width,
      style.copyWith(color: Colors.transparent),
      size.gap,
      scaler,
      direction,
      locale,
      behavior,
    );
    if (_layout == layout) return;
    _layout = layout;
    final painter = TextPainter(
      textDirection: direction,
      textScaler: scaler,
      locale: locale,
      textHeightBehavior: behavior,
    );
    double measure(String text, TextStyle font, TextDirection reading) {
      painter
        ..textDirection = reading
        ..text = TextSpan(text: text, style: font)
        ..layout(maxWidth: width);
      return painter.height;
    }

    final lyrics = widget.lyrics;
    final translated = style.merge(size._translation);
    _rows?.dispose();
    _rows = _WordRows(
      count: lyrics.lines.length,
      estimate:
          scaler.scale(size.size) * size.height / size.size + 2 * size.gap,
      dispose: painter.dispose,
      measure: (index) {
        final line = lyrics.lines[index];
        if (line.text.isEmpty) return 16.0;
        final reading = lyrics.directions[index] ?? direction;
        var height = measure(line.text, style, reading) + 2 * size.gap;
        final translation = line.translation?.trim() ?? '';
        if (translation.isNotEmpty) {
          height += measure(translation, translated, direction);
        }
        return height;
      },
    );
    _placeAfterLayout();
  }
}

class _WordRows implements IndexedRowSizes {
  _WordRows({
    required this.count,
    required this.estimate,
    required this.measure,
    required this.dispose,
  });

  final int count;
  final double estimate;
  final double Function(int index) measure;
  final VoidCallback dispose;
  final _offsets = <double>[0];

  int get _known => _offsets.length - 1;

  void _next() => _offsets.add(_offsets.last + measure(_known));

  // Only the unseen tail is estimated. Every laid-out row and every
  // playback target has an exact start even with translations and wraps.
  @override
  double get total => _offsets.last + (count - _known) * estimate;

  @override
  double start(int index) {
    while (_known < index) {
      _next();
    }
    return _offsets[index];
  }

  @override
  double? extent(int index) =>
      index >= count ? null : start(index + 1) - _offsets[index];

  void measureThrough(double offset) {
    while (_offsets.last < offset && _known < count) {
      _next();
    }
  }

  @override
  int indexAt(double offset) {
    measureThrough(offset);
    var low = 0;
    var high = _known - 1;
    while (low < high) {
      final middle = (low + high) ~/ 2;
      if (_offsets[middle + 1] < offset) {
        low = middle + 1;
      } else {
        high = middle;
      }
    }
    return low;
  }
}

/// What stands in for the words of a song without them.
@immutable
class WordsNotice {
  const WordsNotice(this.title, {this.hint, this.action, this.onAction});

  final String title;
  final String? hint;

  /// The words of its button; without [onAction] it waits.
  final String? action;
  final VoidCallback? onAction;

  @override
  bool operator ==(Object other) =>
      other is WordsNotice && title == other.title && hint == other.hint;

  @override
  int get hashCode => Object.hash(title, hint);
}

/// What can be done with the words: each is null where it cannot be.
@immutable
class WordsTools {
  const WordsTools({
    required this.onCopy,
    required this.onSave,
    required this.saved,
    required this.onLook,
    required this.looking,
  });

  final VoidCallback onCopy;
  final VoidCallback? onSave;

  /// Whether the song's file holds these words.
  final bool saved;
  final VoidCallback? onLook;
  final bool looking;

  List<RunButton> buttons(AppLocalizations l10n) => [
    RunButton(
      label: l10n.trackOptionCopy,
      icon: Icons.content_copy_rounded,
      onPressed: onCopy,
      tooltip: l10n.trackCopyLyrics,
    ),
    if (saved || onSave != null)
      RunButton(
        label: saved ? l10n.songLyricsInFile : l10n.songLyricsSave,
        icon: saved ? Icons.check_rounded : Icons.save_as_outlined,
        onPressed: onSave,
      ),
    if (onLook != null || looking)
      RunButton(
        label: looking ? l10n.songLooking : l10n.songLyricsLook,
        icon: Icons.search_rounded,
        onPressed: onLook,
      ),
  ];
}

class _NoticeBody extends StatelessWidget {
  const _NoticeBody(this.notice, {this.stacked = false});

  final WordsNotice notice;

  /// The button stands under the words, as in a narrow column.
  final bool stacked;

  @override
  Widget build(BuildContext context) {
    final words = Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.start,
      spacing: 3,
      children: [
        RollingWords(
          notice.title,
          style: SongTextStyles.heading(
            context,
          ).copyWith(fontSize: 19, height: 24 / 19),
        ),
        if (notice.hint case final hint?)
          RollingWords(
            hint,
            style: SongTextStyles.label(
              context,
            ).copyWith(fontSize: 14, height: 19 / 14),
          ),
      ],
    );
    final button = notice.action == null
        ? null
        : SongPill(label: notice.action!, onPressed: notice.onAction);
    if (stacked || MediaQuery.textScalerOf(context).scale(1) > 1.5) {
      return Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        spacing: 14,
        children: [words, ?button],
      );
    }
    return Row(
      children: [
        Expanded(child: words),
        if (button != null) ...[const SizedBox(width: 16), button],
      ],
    );
  }
}

/// The Lyrics section between the others: a few lines that follow the song.
/// A tap calls [onOpen] with the card's place on the screen, or grows the
/// card in its place where there is no [onOpen].
class SongWordsSection extends StatefulWidget {
  const SongWordsSection({
    super.key,
    required this.lyrics,
    required this.sung,
    required this.notice,
    required this.source,
    required this.tools,
    this.onOpen,
  });

  final SongLyrics? lyrics;
  final ValueListenable<SungLine?> sung;

  /// Shown while there are no [lyrics]; null while they are being read.
  final WordsNotice? notice;

  /// Where the words are from.
  final String? source;
  final WordsTools tools;
  final ValueChanged<Rect>? onOpen;

  @override
  State<SongWordsSection> createState() => _SongWordsSectionState();
}

class _SongWordsSectionState extends State<SongWordsSection> {
  static const _height = 148.0;

  final _card = GlobalKey();
  bool _open = false;

  /// Where the words are from, kept while the next song's words are read.
  String? _source;

  @override
  void didUpdateWidget(SongWordsSection oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (!identical(oldWidget.lyrics, widget.lyrics) || widget.onOpen != null) {
      _open = false;
    }
  }

  void _tap() {
    final open = widget.onOpen;
    if (open == null) {
      setState(() => _open = !_open);
      return;
    }
    final box = _card.currentContext!.findRenderObject()! as RenderBox;
    open(box.localToGlobal(Offset.zero) & box.size);
  }

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final lyrics = widget.lyrics;
    if (lyrics != null) {
      _source = widget.source;
    } else if (widget.notice != null) {
      _source = null;
    }
    final fill = FactTile.fill(context);
    final motion = MaterialMotionScope.allows(context, MaterialMotionTier.mid)
        ? MotionPace.duration(const Duration(milliseconds: 480))
        : Duration.zero;
    Widget card;
    if (lyrics == null && widget.notice == null) {
      // Most songs have words, so the card waits for them at their height.
      card = const SizedBox(width: double.infinity, height: _height + 36);
    } else if (lyrics == null) {
      card = ConstrainedBox(
        constraints: const BoxConstraints(minHeight: 96),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 18),
          child: Align(
            alignment: AlignmentDirectional.centerStart,
            heightFactor: 1,
            child: _NoticeBody(widget.notice!),
          ),
        ),
      );
    } else if (_open) {
      card = Padding(
        padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 18),
        child: SongWordsLines(
          lyrics: lyrics,
          sung: widget.sung,
          size: WordsSize.card,
        ),
      );
    } else {
      card = Stack(
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(20, 18, 20, 18),
            child: SizedBox(
              height: _height,
              child: FollowingWords(
                lyrics: lyrics,
                sung: widget.sung,
                size: WordsSize.card,
                lineTop: 34,
                scrolls: false,
              ),
            ),
          ),
          Positioned.fill(
            child: IgnorePointer(
              child: DecoratedBox(
                decoration: BoxDecoration(
                  gradient: LinearGradient(
                    begin: Alignment.topCenter,
                    end: Alignment.bottomCenter,
                    colors: [
                      fill.withValues(alpha: 0),
                      fill.withValues(alpha: 0.9),
                    ],
                    stops: const [0.5, 0.94],
                  ),
                ),
              ),
            ),
          ),
        ],
      );
    }
    card = StepSwap(
      value: lyrics ?? widget.notice,
      step: SongTurn.of(context),
      child: card,
    );
    if (motion > Duration.zero) {
      card = AnimatedSize(
        duration: motion,
        curve: Curves.easeOutCubic,
        alignment: Alignment.topCenter,
        child: card,
      );
    }
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        // Its place is always there, so a note rolls in and out.
        SongSectionHeading(l10n.trackLyrics, note: _source ?? ''),
        FactRun(
          cells: [
            FactCell(
              'words',
              KeyedSubtree(
                key: _card,
                // The same card with and without words, or it would vanish and
                // grow in again when they arrive.
                child: Semantics(
                  button: lyrics == null ? null : true,
                  label: lyrics == null ? null : l10n.trackLyrics,
                  expanded: lyrics != null && widget.onOpen == null
                      ? _open
                      : null,
                  excludeSemantics: lyrics != null && !_open,
                  onTap: lyrics == null ? null : _tap,
                  child: Material(
                    color: fill,
                    shape: FactTile.shape,
                    clipBehavior: Clip.antiAlias,
                    child: InkWell(
                      onTap: lyrics == null ? null : _tap,
                      excludeFromSemantics: true,
                      child: card,
                    ),
                  ),
                ),
              ),
              wide: true,
              resizesItself: true,
            ),
            if (lyrics != null && _open)
              FactCell(
                'words-tools',
                RunButtons(buttons: widget.tools.buttons(l10n)),
                wide: true,
              ),
          ],
        ),
      ],
    );
  }
}

/// The lyrics as a column of their own beside the facts of a wide page.
class SongWordsColumn extends StatefulWidget {
  const SongWordsColumn({
    super.key,
    required this.lyrics,
    required this.sung,
    required this.notice,
    required this.tools,
    this.onLine,
    this.bottom = 0,
  });

  final SongLyrics? lyrics;
  final ValueListenable<SungLine?> sung;
  final WordsNotice? notice;
  final WordsTools tools;
  final ValueChanged<LyricLine>? onLine;

  /// The player's room at the foot of the page.
  final double bottom;

  @override
  State<SongWordsColumn> createState() => _SongWordsColumnState();
}

class _SongWordsColumnState extends State<SongWordsColumn> {
  /// The tools in the heading, kept while the next song's words are read.
  WordsTools? _tools;

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final SongWordsColumn(:lyrics, :sung, :notice, :onLine, :bottom) = widget;
    if (lyrics != null) {
      _tools = widget.tools;
    } else if (notice != null) {
      _tools = null;
    }
    final tools = _tools;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        SongSectionHeading(
          l10n.trackLyrics,
          tools: [
            StepSwap(
              value: tools != null,
              step: 0,
              alignment: AlignmentDirectional.centerEnd,
              child: IgnorePointer(
                ignoring: lyrics == null,
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    if (tools != null)
                      for (final button in tools.buttons(l10n))
                        SongRoundTool(
                          icon: button.icon!,
                          label: button.tooltip ?? button.label,
                          onPressed: button.onPressed,
                        ),
                  ],
                ),
              ),
            ),
          ],
        ),
        Expanded(
          child: StepSwap(
            value: lyrics ?? notice,
            step: SongTurn.of(context),
            child: lyrics == null && notice == null
                ? const SizedBox.expand()
                : lyrics == null
                ? Align(
                    alignment: AlignmentDirectional.topStart,
                    child: ClipRRect(
                      borderRadius: BorderRadius.circular(FactRun.outerRadius),
                      child: Material(
                        color: FactTile.fill(context),
                        child: Padding(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 20,
                            vertical: 18,
                          ),
                          child: SizedBox(
                            width: double.infinity,
                            child: _NoticeBody(notice!, stacked: true),
                          ),
                        ),
                      ),
                    ),
                  )
                : _EdgeFade(
                    top: 26,
                    bottom: 96 + bottom,
                    color: Theme.of(context).colorScheme.surface,
                    child: FollowingWords(
                      lyrics: lyrics,
                      sung: sung,
                      size: WordsSize.column,
                      padding: EdgeInsetsDirectional.fromSTEB(
                        6,
                        10,
                        4,
                        110 + bottom,
                      ),
                      onLine: onLine,
                    ),
                  ),
          ),
        ),
      ],
    );
  }
}

/// Lets the ends of a list sink into [color], the ground it lies on.
class _EdgeFade extends StatelessWidget {
  const _EdgeFade({
    required this.top,
    required this.bottom,
    required this.color,
    required this.child,
  });

  final double top;
  final double bottom;
  final Color color;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    Widget edge(double height, Alignment from, Alignment to) => IgnorePointer(
      child: SizedBox(
        height: height,
        child: DecoratedBox(
          decoration: BoxDecoration(
            gradient: LinearGradient(
              begin: from,
              end: to,
              colors: [color, color.withValues(alpha: 0)],
            ),
          ),
        ),
      ),
    );
    return Stack(
      children: [
        Positioned.fill(child: child),
        Positioned(
          left: 0,
          right: 0,
          top: 0,
          child: edge(top, Alignment.topCenter, Alignment.bottomCenter),
        ),
        Positioned(
          left: 0,
          right: 0,
          bottom: 0,
          child: edge(bottom, Alignment.bottomCenter, Alignment.topCenter),
        ),
      ],
    );
  }
}

/// A round tool at the end of a section's heading.
class SongRoundTool extends StatelessWidget {
  const SongRoundTool({
    super.key,
    required this.icon,
    required this.label,
    required this.onPressed,
  });

  final IconData icon;
  final String label;
  final VoidCallback? onPressed;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final size = isDesktopPlatform ? 36.0 : 44.0;
    final button = ExpressiveIconButton(
      icon: AppIcon(icon, size: isDesktopPlatform ? 19 : 22),
      tooltip: label,
      onPressed: onPressed,
      width: size,
      size: size,
      foregroundColor: scheme.onSurfaceVariant,
    );
    // A pointer needs no margin around it, which would push the heading down.
    return isDesktopPlatform
        ? SizedBox.square(dimension: size, child: button)
        : button;
  }
}

/// All the words of the song over the whole screen. It opens out of the
/// card at [from] and folds back into it.
class SongWordsRoute<T> extends MaterialMotionRoute<T> {
  SongWordsRoute({required this.from, required this.builder});

  final Rect from;
  final WidgetBuilder builder;

  static final _spring = SpringDescription.withDampingRatio(
    mass: 1,
    stiffness: 230,
    ratio: 0.86,
  );

  @override
  bool get opaque => false;

  @override
  bool get barrierDismissible => false;

  @override
  Duration get openingTime =>
      MotionPace.duration(const Duration(milliseconds: 520));

  @override
  Duration get closingTime =>
      MotionPace.duration(const Duration(milliseconds: 420));

  @override
  Simulation simulation({required bool forward}) => SpringSimulation(
    MotionPace.spring(_spring),
    controller?.value ?? (forward ? 0 : 1),
    forward ? 1 : 0,
    controller?.velocity ?? 0,
    snapToEnd: true,
  );

  @override
  bool get includeRouteSemantics => false;

  @override
  Widget buildContent(BuildContext context) => builder(context);

  @override
  Widget buildMotion(
    BuildContext context,
    Animation<double> animation,
    Widget child,
  ) {
    return FadeTransition(
      opacity: animation.drive(
        Animatable.fromCallback((along) => (along * 8).clamp(0.0, 1.0)),
      ),
      child: ClipRRect(clipper: _RevealClip(animation, from), child: child),
    );
  }
}

class _RevealClip extends CustomClipper<RRect> {
  _RevealClip(this.along, this.from) : super(reclip: along);

  final Animation<double> along;
  final Rect from;

  @override
  RRect getClip(Size size) {
    final value = along.value.clamp(0.0, 1.0);
    return RRect.fromRectAndRadius(
      Rect.lerp(from, Offset.zero & size, value)!,
      Radius.circular(
        value == 1 ? 0 : lerpDouble(FactRun.outerRadius, 32, value)!,
      ),
    );
  }

  @override
  bool shouldReclip(_RevealClip oldClipper) =>
      along != oldClipper.along || from != oldClipper.from;
}

/// The page [SongWordsRoute] opens.
class SongWordsSheet extends StatelessWidget {
  const SongWordsSheet({
    super.key,
    required this.from,
    required this.cover,
    required this.title,
    required this.source,
    required this.lyrics,
    required this.sung,
    required this.tools,
    this.onLine,
  });

  /// Where the card was, for the way its lines travel.
  final Rect from;
  final Widget cover;
  final String title;
  final String? source;
  final SongLyrics lyrics;
  final ValueListenable<SungLine?> sung;
  final WordsTools tools;
  final ValueChanged<LyricLine>? onLine;

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final fill = FactTile.fill(context);
    final wide = MediaQuery.sizeOf(context).width >= 600;
    final inset = MediaQuery.paddingOf(context);
    final buttons = tools.buttons(l10n);
    final route =
        MaterialMotionRoute.entranceOf(context) ?? kAlwaysCompleteAnimation;
    final late = route.drive(CurveTween(curve: const Interval(0.45, 0.95)));
    // A Scaffold, so messages show over it.
    return Scaffold(
      backgroundColor: fill,
      body: Column(
        children: [
          FadeTransition(
            opacity: late,
            child: Padding(
              padding: EdgeInsetsDirectional.fromSTEB(
                20,
                inset.top + (wide ? 20 : 12),
                12,
                14,
              ),
              child: Row(
                children: [
                  ClipRRect(
                    borderRadius: BorderRadius.circular(12),
                    child: SizedBox.square(dimension: 52, child: cover),
                  ),
                  const SizedBox(width: 14),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          title,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: SongTextStyles.heading(
                            context,
                          ).copyWith(fontSize: 18),
                        ),
                        if (source case final source?)
                          Text(
                            source,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: SongTextStyles.label(
                              context,
                            ).copyWith(fontSize: 14),
                          ),
                      ],
                    ),
                  ),
                  const SizedBox(width: 8),
                  ExpressiveIconButton(
                    icon: const AppIcon(Icons.expand_more_rounded, size: 26),
                    tooltip: l10n.dialogClose,
                    onPressed: () => Navigator.of(context).maybePop(),
                    width: 48,
                    size: 48,
                    foregroundColor: Theme.of(context).colorScheme.onSurface,
                    backgroundColor: FactTile.hoverFill(context),
                  ),
                ],
              ),
            ),
          ),
          Expanded(
            child: AnimatedBuilder(
              animation: route,
              builder: (context, child) => Transform.translate(
                offset: Offset(
                  0,
                  (1 - route.value.clamp(0.0, 1.0)) *
                      math.max(0, from.top - 120) *
                      0.9,
                ),
                child: child,
              ),
              child: _EdgeFade(
                top: 24,
                bottom: 60,
                color: fill,
                child: FollowingWords(
                  lyrics: lyrics,
                  sung: sung,
                  size: WordsSize.sheet,
                  padding: EdgeInsets.fromLTRB(
                    wide ? 80 : 24,
                    18,
                    wide ? 80 : 24,
                    120,
                  ),
                  onLine: onLine,
                ),
              ),
            ),
          ),
          FadeTransition(
            opacity: late,
            child: Padding(
              padding: EdgeInsets.fromLTRB(16, 0, 16, 16 + inset.bottom),
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 520),
                child: ClipRRect(
                  borderRadius: BorderRadius.circular(FactRun.outerRadius),
                  child: RunButtons(
                    buttons: buttons,
                    height: 58,
                    color: FactTile.hoverFill(context),
                  ),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}
