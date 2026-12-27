import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';
import 'package:mornye/l10n/l10n.dart';
import 'package:mornye/models/recognized_song.dart';
import 'package:mornye/screens/recognition/desk/desk_cell.dart';
import 'package:mornye/screens/recognition/desk/desk_layout.dart';
import 'package:mornye/screens/recognition/desk/desk_words.dart' show DeskLink;
import 'package:mornye/screens/recognition/recognition_flow.dart';
import 'package:mornye/screens/recognition/recognition_parts.dart';
import 'package:mornye/screens/recognition/recognition_stage.dart';
import 'package:mornye/widgets/desktop/list_tab_stop.dart';

/// The songs that fit beside each other, by the middle of each, and where
/// the name of each day begins.
class DeskRowPlaces {
  factory DeskRowPlaces(
    BuildContext context,
    DeskLayout layout,
    List<RecognizedSong> songs,
  ) {
    final radius = layout.rowRadius;
    final songsAt = <(RecognizedSong, double)>[];
    final days = <(String, double)>[];
    final name = TextPainter(
      textDirection: Directionality.of(context),
      textScaler: MediaQuery.textScalerOf(context),
    );
    var x = layout.start + radius;
    var named = 0.0;
    for (final song in songs) {
      final day = recognitionDay(context, song.recognizedAt);
      final isNew = days.lastOrNull?.$1 != day;
      if (isNew) {
        // A day waits until the name of the one before has its room.
        if (days.isNotEmpty) x = math.max(x + layout.rowGap, named + radius);
        name
          ..text = TextSpan(text: day, style: dayStyle(context))
          ..layout();
        named = x - radius + name.width + 14;
        // Its own name has to fit too.
        if (songsAt.isNotEmpty && named - 14 > layout.end + 6) break;
      }
      if (x + radius > layout.end + 1) break;
      if (isNew) days.add((day, x - radius));
      songsAt.add((song, x));
      x += radius * 2 + layout.rowGap;
    }
    name.dispose();
    return DeskRowPlaces._(songsAt, days, x);
  }

  const DeskRowPlaces._(this.songs, this.days, this.next);

  final List<(RecognizedSong, double)> songs;
  final List<(String, double)> days;

  /// Where one more song would stand.
  final double next;

  static TextStyle dayStyle(BuildContext context) =>
      DefaultTextStyle.of(context).style.merge(
        const TextStyle(
          fontSize: 13,
          height: 20 / 13,
          fontWeight: FontWeight.w500,
        ),
      );
}

/// The latest songs at the foot of the page, from left to right.
class DeskRow extends StatefulWidget {
  const DeskRow({
    super.key,
    required this.layout,
    required this.stage,
    required this.songs,
    required this.keys,
    required this.actions,
    required this.onAll,
    required this.dims,
    required this.open,
    required this.over,
    required this.wait,
  });

  final DeskLayout layout;
  final RecognitionStage stage;
  final List<RecognizedSong> songs;
  final DeskSongKeys keys;
  final DeskSongActions actions;
  final VoidCallback onAll;

  /// While the page listens.
  final bool dims;

  /// The song the page is about.
  final String? open;

  /// Whether the colour of a song is under the start and the end of the row.
  final (bool, bool) over;

  /// Seconds until the first song comes in, null when they fly here.
  final double? wait;

  @override
  State<DeskRow> createState() => _DeskRowState();
}

class _DeskRowState extends State<DeskRow> with SingleTickerProviderStateMixin {
  late final _dim = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 260),
    lowerBound: .5,
    value: widget.dims ? .5 : 1,
  );
  late final _wait = widget.wait;
  DeskLayout? _before;
  RecognizedSong? _hot;
  bool _names = false;

  @override
  void didUpdateWidget(DeskRow oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.dims == widget.dims) return;
    final to = widget.dims ? .5 : 1.0;
    MediaQuery.disableAnimationsOf(context)
        ? _dim.value = to
        : _dim.animateTo(to, curve: Curves.easeOut);
  }

  @override
  void dispose() {
    _dim.dispose();
    super.dispose();
  }

  void _over(RecognizedSong song, bool over) {
    if (!mounted || !over && _hot != song) return;
    setState(() {
      if (over) _hot = song;
      _names = over;
    });
  }

  @override
  Widget build(BuildContext context) {
    final layout = widget.layout;
    final l10n = context.l10n;
    final scheme = Theme.of(context).colorScheme;
    final still = MediaQuery.disableAnimationsOf(context);
    final places = DeskRowPlaces(context, layout, widget.songs);
    // A resized window has its songs in place at once.
    final glide = still || _before != null && _before != layout
        ? Duration.zero
        : const Duration(milliseconds: 420);
    _before = layout;

    final song = widget.stage.songColors;
    final dark = scheme.brightness == Brightness.dark;
    Color ink(bool over, Color rest, Color? Function(SongColors) onSong) =>
        over && song != null ? onSong(song)! : rest;
    final (atStart, atEnd) = widget.over;
    final head = ink(atStart, scheme.onSurface, (song) => song.ink);
    final all = ink(atEnd, scheme.onSurface, (song) => song.ink);
    final quiet = ink(atStart, scheme.onSurfaceVariant, (song) => song.quiet);
    final edge = coverEdgeOn(dark || atStart);

    final fade = still ? Duration.zero : const Duration(milliseconds: 160);
    final hot = _hot;
    final hotAt = places.songs
        .where((place) => place.$1.historyKey == hot?.historyKey)
        .firstOrNull
        ?.$2;
    final names = _names && hotAt != null;
    final wait = _wait;

    // One more than fits, so that the last one can leave as a new one comes.
    final count = places.songs.length;
    final cells = [
      ...places.songs,
      if (count < widget.songs.length) (widget.songs[count], places.next),
    ];
    Widget rise(double after, Widget child) => wait == null
        ? RecognitionRise(delay: .06, distance: 16, child: child)
        : RecognitionRise(delay: wait + after, distance: 16, child: child);
    return Stack(
      children: [
        PositionedDirectional(
          start: layout.start,
          end: layout.size.width - layout.end - 8,
          top: layout.headTop,
          height: layout.headLine,
          child: rise(
            .04,
            AnimatedOpacity(
              opacity: widget.dims ? .7 : 1,
              duration: fade,
              child: Row(
                spacing: 12,
                children: [
                  Expanded(
                    child: Semantics(
                      header: true,
                      child: DeskInk(
                        color: head,
                        builder: (context, color) => Text(
                          l10n.recognizeHistory,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            fontSize: 17,
                            height: 1.3,
                            fontWeight: FontWeight.w700,
                            letterSpacing: -.17,
                            color: color,
                          ),
                        ),
                      ),
                    ),
                  ),
                  DeskInk(
                    color: all,
                    builder: (context, color) => DeskLink(
                      label: l10n.searchShowAll,
                      color: color,
                      onPressed: widget.onAll,
                      height: 36,
                      fontSize: 14,
                      weight: FontWeight.w600,
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
        // The names of the days, or of the song under the pointer.
        Positioned.fill(
          child: IgnorePointer(
            child: AnimatedOpacity(
              opacity: names ? 0 : 1,
              duration: fade,
              child: AnimatedOpacity(
                opacity: widget.dims ? .7 : 1,
                duration: fade,
                child: Stack(
                  children: [
                    for (final (index, (day, x)) in places.days.indexed)
                      PositionedDirectional(
                        key: ValueKey(day),
                        start: x,
                        top: layout.captionTop,
                        child: rise(
                          .1 + index * .04,
                          DeskInk(
                            color: quiet,
                            builder: (context, color) => Text(
                              day,
                              maxLines: 1,
                              style: DeskRowPlaces.dayStyle(
                                context,
                              ).copyWith(color: color),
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
        if (hot != null && hotAt != null)
          PositionedDirectional(
            start: layout.start,
            end: layout.size.width - layout.end,
            top: layout.captionTop,
            height: layout.captionLine,
            child: IgnorePointer(
              child: ExcludeSemantics(
                child: AnimatedOpacity(
                  opacity: names ? 1 : 0,
                  duration: fade,
                  child: CustomSingleChildLayout(
                    delegate: _Under(
                      layout.rtl ? layout.end - hotAt : hotAt - layout.start,
                    ),
                    child: DeskInk(
                      color: head,
                      builder: (context, color) => Text.rich(
                        TextSpan(
                          children: [
                            TextSpan(
                              text: hot.title,
                              style: const TextStyle(
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                            TextSpan(text: '  ${hot.artist}'),
                          ],
                        ),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: DeskRowPlaces.dayStyle(
                          context,
                        ).copyWith(color: color, fontWeight: FontWeight.w400),
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ),
        Positioned.fill(
          child: ListTabStop(
            itemOf: DeskSongCell.of,
            entry: () => null,
            child: Stack(
              children: [
                for (final (index, (song, x)) in cells.indexed)
                  PositionedDirectional(
                    key: ValueKey(song.historyKey),
                    start: 0,
                    top: layout.rowMiddle - layout.rowRadius,
                    child: TweenAnimationBuilder<double>(
                      tween: Tween(end: x - layout.rowRadius),
                      duration: glide,
                      curve: Curves.easeOutCubic,
                      builder: (context, x, child) => Transform.translate(
                        offset: Offset(layout.rtl ? -x : x, 0),
                        child: child,
                      ),
                      child: DeskSongCell(
                        stage: widget.stage,
                        song: song,
                        seat: (RecognitionPage.ready, song.historyKey),
                        radius: layout.rowRadius,
                        keys: widget.keys,
                        actions: widget.actions,
                        edge: edge,
                        dim: _dim,
                        shown: index < count,
                        ghost: song.historyKey == widget.open
                            ? widget.stage.songColors?.ink ?? scheme.onSurface
                            : null,
                        delay: wait == null ? null : wait + .06 + index * .035,
                        onOver: (over) => _over(song, over),
                      ),
                    ),
                  ),
              ],
            ),
          ),
        ),
      ],
    );
  }
}

/// The line around a small or large cover: light on a dark page, dark on a
/// light one.
Color coverEdgeOn(bool dark) =>
    dark ? const Color(0x2bffffff) : const Color(0x1a000000);

/// Puts a line of text under a song, inside the lines of the page.
class _Under extends SingleChildLayoutDelegate {
  const _Under(this.middle);

  final double middle;

  @override
  BoxConstraints getConstraintsForChild(BoxConstraints constraints) =>
      constraints.loosen();

  @override
  Offset getPositionForChild(Size size, Size child) => Offset(
    (middle - child.width / 2).clamp(0, math.max(0, size.width - child.width)),
    0,
  );

  @override
  bool shouldRelayout(_Under oldDelegate) => oldDelegate.middle != middle;
}
