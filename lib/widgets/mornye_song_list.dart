import 'dart:math' as math;

import 'package:cupertino_ui/cupertino_ui.dart' show CupertinoIcons;
import 'package:flutter/foundation.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mornye/l10n/l10n.dart';
import 'package:mornye/theme/app_motion.dart';
import 'package:mornye/widgets/animation_utils.dart';
import 'package:mornye/widgets/mornye_context_menu.dart';
import 'package:mornye/widgets/now_playing_indicator.dart';
import 'package:mornye/widgets/queue_swipe.dart';

/// Sizes of a Mornye phone's and tablet's list of songs.
abstract final class MornyeSongMetrics {
  static const double cover = 48;
  static const double coverRadius = 7;

  /// The page margin.
  static const double edge = 20;

  /// How far a row's content makes room for the circle that picks it.
  static const double pickShift = 38;
  static const double _gap = 12;
  static const double _button = 44;

  /// Keeps the row's button clear of the letters at the edge.
  static const double _end = 8;

  /// A row's height with the text size of [context].
  static double rowExtent(BuildContext context, {bool columns = false}) {
    final scaler = MediaQuery.textScalerOf(context);
    final lines = scaler.scale(17) * 1.3 + scaler.scale(14) * 1.35 + 2;
    return math.max(columns ? 62 : 64, lines + 16);
  }

  /// The height of a letter over its songs.
  static double headerExtent(BuildContext context) =>
      math.max(34, MediaQuery.textScalerOf(context).scale(17) * 1.3 + 12);
}

/// The widths a tablet's columns share, one for the header and the rows.
class _Columns extends StatelessWidget {
  const _Columns({
    required this.title,
    required this.artist,
    required this.album,
    required this.end,
    this.inset = 0,
  });

  final Widget title;
  final Widget artist;
  final Widget album;
  final Widget end;

  /// How far the picking circles push the title, which alone gives way.
  final double inset;

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (_, box) {
      const gap = 16.0;
      const time = 64.0;
      final part = math.max(0.0, (box.maxWidth + inset - 3 * gap - time) / 11);
      return Row(
        children: [
          Expanded(child: title),
          const SizedBox(width: gap),
          SizedBox(width: 3 * part, child: artist),
          const SizedBox(width: gap),
          SizedBox(width: 3 * part, child: album),
          const SizedBox(width: gap),
          SizedBox(width: time, child: end),
        ],
      );
    },
  );
}

/// Names a tablet's columns over the rows.
class MornyeSongColumnHeader extends StatelessWidget {
  const MornyeSongColumnHeader({
    super.key,
    required this.title,
    required this.artist,
    required this.album,
    required this.end,
    this.picking = false,
  });

  final String title;
  final String artist;
  final String album;
  final String end;

  /// Whether the picking circles push the titles aside.
  final bool picking;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    Widget name(String text, {bool atEnd = false}) => Text(
      text,
      maxLines: 1,
      overflow: TextOverflow.ellipsis,
      textAlign: atEnd ? TextAlign.end : null,
      style: Theme.of(context).textTheme.bodySmall?.copyWith(
        fontSize: 13,
        color: scheme.onSurfaceVariant,
      ),
    );
    final motion = MornyeMotion.standard;
    return TweenAnimationBuilder<double>(
      tween: Tween(end: picking ? MornyeSongMetrics.pickShift : 0),
      duration: MediaQuery.disableAnimationsOf(context)
          ? Duration.zero
          : motion.duration,
      curve: motion.curve,
      builder: (context, shift, _) => Padding(
        padding: EdgeInsetsDirectional.fromSTEB(
          MornyeSongMetrics.edge +
              MornyeSongMetrics.cover +
              MornyeSongMetrics._gap +
              shift,
          8,
          MornyeSongMetrics._end + MornyeSongMetrics._button,
          8,
        ),
        child: _Columns(
          inset: shift,
          title: name(title),
          artist: name(artist),
          album: name(album),
          // Longer than what stands under it, into the album's free end.
          end: OverflowBox(
            fit: OverflowBoxFit.deferToChild,
            alignment: AlignmentDirectional.centerEnd,
            minWidth: 0,
            maxWidth: 150,
            child: name(end, atEnd: true),
          ),
        ),
      ),
    );
  }
}

/// One song of a Mornye phone's or tablet's Songs list.
///
/// Holding it lifts it over its menu. While [picking], a circle slides in
/// before the cover and a finger drawn along the circles picks a range.
class MornyeSongRow extends StatefulWidget {
  const MornyeSongRow({
    super.key,
    required this.cover,
    required this.title,
    required this.artist,
    required this.onTap,
    required this.onMenu,
    this.note,
    this.album,
    this.end,
    this.columns = false,
    this.current = false,
    this.playing = false,
    this.missing = false,
    this.picking = false,
    this.picked = false,
    this.divider = true,
    this.onSlide,
    this.queueSwipe,
  });

  /// Drawn [MornyeSongMetrics.cover] square, with its own corners.
  final Widget cover;
  final String title;
  final String artist;

  /// Follows the artist after a middle dot: the format, or the day added.
  final String? note;

  /// A tablet's column of albums and the one at its end.
  final String? album;
  final String? end;
  final bool columns;

  final bool current;
  final bool playing;

  /// The file is gone.
  final bool missing;

  final bool picking;
  final bool picked;

  /// Off for the last song of a section.
  final bool divider;

  final VoidCallback onTap;

  /// Opens the song's menu at the given control. [onLift] is null for the
  /// row's button; a held row hides while its card is up.
  final void Function(BuildContext anchor, {ValueChanged<bool>? onLift}) onMenu;

  /// A finger began to draw along the circles here.
  final VoidCallback? onSlide;

  final QueueSwipeActions? queueSwipe;

  @override
  State<MornyeSongRow> createState() => _MornyeSongRowState();
}

class _MornyeSongRowState extends State<MornyeSongRow> {
  bool _lifted = false;

  void _hold() {
    HapticFeedback.mediumImpact();
    widget.onMenu(
      context,
      onLift: (lifted) {
        if (mounted) setState(() => _lifted = lifted);
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final still = MediaQuery.disableAnimationsOf(context);
    final motion = MornyeMotion.standard;
    final body = TweenAnimationBuilder<double>(
      // A row scrolled in while picking stands in its place at once.
      tween: Tween(end: widget.picking ? 1 : 0),
      duration: still ? Duration.zero : motion.duration,
      curve: motion.curve,
      builder: (context, pick, _) => _content(context, theme, pick),
    );
    final row = Material(
      type: MaterialType.transparency,
      child: InkWell(
        onTap: widget.onTap,
        onLongPress: widget.picking ? null : _hold,
        child: body,
      ),
    );
    final slide = widget.onSlide;
    return Semantics(
      selected: widget.picking ? widget.picked : null,
      label: context.l10n.a11yTrackByArtist(widget.title, widget.artist),
      child: Visibility(
        visible: !_lifted,
        maintainState: true,
        maintainAnimation: true,
        maintainSize: true,
        maintainInteractivity: true,
        maintainSemantics: true,
        child: Stack(
          fit: StackFit.passthrough,
          children: [
            QueueSwipe(
              actions: widget.queueSwipe,
              enabled: !widget.picking,
              child: row,
            ),
            if (widget.picking && slide != null)
              PositionedDirectional(
                start: 0,
                top: 0,
                bottom: 0,
                width: MornyeSongMetrics.edge + MornyeSongMetrics.pickShift,
                child: GestureDetector(
                  behavior: HitTestBehavior.translucent,
                  dragStartBehavior: DragStartBehavior.down,
                  excludeFromSemantics: true,
                  onVerticalDragStart: (_) => slide(),
                  onVerticalDragUpdate: (_) {},
                ),
              ),
            if (widget.divider)
              _divider(scheme, still ? Duration.zero : motion.duration),
          ],
        ),
      ),
    );
  }

  Widget _divider(ColorScheme scheme, Duration duration) =>
      AnimatedPositionedDirectional(
        duration: duration,
        curve: MornyeMotion.standard.curve,
        start:
            MornyeSongMetrics.edge +
            MornyeSongMetrics.cover +
            MornyeSongMetrics._gap +
            (widget.picking ? MornyeSongMetrics.pickShift : 0),
        end: MornyeSongMetrics.edge,
        bottom: 0,
        height: 0.5,
        child: IgnorePointer(
          child: ColoredBox(color: scheme.onSurface.withValues(alpha: 0.16)),
        ),
      );

  Widget _content(BuildContext context, ThemeData theme, double pick) {
    final scheme = theme.colorScheme;
    final shown = pick.clamp(0.0, 1.0);
    final line = theme.textTheme.bodyMedium?.copyWith(
      fontSize: widget.columns ? 15 : 14,
      height: 1.3,
      color: scheme.onSurfaceVariant,
    );
    Widget text(String value, {bool atEnd = false}) => Text(
      value,
      maxLines: 1,
      overflow: TextOverflow.ellipsis,
      textAlign: atEnd ? TextAlign.end : null,
      style: atEnd
          ? line?.copyWith(fontFeatures: const [FontFeature.tabularFigures()])
          : line,
    );
    final title = Row(
      children: [
        Flexible(
          child: Text(
            widget.title,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: theme.textTheme.bodyLarge?.copyWith(
              fontSize: 17,
              height: 1.25,
              fontWeight: FontWeight.w400,
              color: widget.current ? scheme.primary : scheme.onSurface,
            ),
          ),
        ),
        // A page tinted by its cover has a white accent, as every title is.
        if (widget.current &&
            HSVColor.fromColor(scheme.primary).saturation < 0.1) ...[
          const SizedBox(width: 8),
          NowPlayingIndicator(playing: widget.playing, color: scheme.primary),
        ],
      ],
    );
    final note = widget.note;
    final names = widget.columns
        ? _Columns(
            title: title,
            artist: text(widget.artist),
            album: text(widget.album ?? ''),
            end: text(widget.end ?? '', atEnd: true),
            inset: pick * MornyeSongMetrics.pickShift,
          )
        : Column(
            mainAxisAlignment: MainAxisAlignment.center,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              title,
              const SizedBox(height: 2),
              if (note == null || note.isEmpty)
                text(widget.artist)
              else
                LayoutBuilder(
                  builder: (_, box) => Row(
                    children: [
                      // The artist gives way first.
                      Flexible(child: text(widget.artist)),
                      ConstrainedBox(
                        constraints: BoxConstraints(maxWidth: box.maxWidth),
                        child: text(' · $note'),
                      ),
                    ],
                  ),
                ),
            ],
          );
    return Stack(
      fit: StackFit.passthrough,
      children: [
        if (shown > 0)
          PositionedDirectional(
            start:
                MornyeSongMetrics.edge -
                (1 - pick) * MornyeSongMetrics.pickShift,
            top: 0,
            bottom: 0,
            child: Opacity(
              opacity: shown,
              child: Center(
                child: AnimatedSelectionCheckbox(
                  selected: widget.picked,
                  colorScheme: scheme,
                  size: 24,
                ),
              ),
            ),
          ),
        Padding(
          padding: EdgeInsetsDirectional.only(
            start: MornyeSongMetrics.edge + pick * MornyeSongMetrics.pickShift,
            end: MornyeSongMetrics._end,
          ),
          child: Row(
            children: [
              SizedBox.square(
                dimension: MornyeSongMetrics.cover,
                child: widget.cover,
              ),
              const SizedBox(width: MornyeSongMetrics._gap),
              Expanded(child: names),
              if (widget.missing)
                Tooltip(
                  message: context.l10n.queueDownloadedFileMissing,
                  child: Padding(
                    padding: const EdgeInsetsDirectional.only(start: 8),
                    child: Icon(
                      CupertinoIcons.exclamationmark_circle,
                      size: 18,
                      color: scheme.error,
                    ),
                  ),
                ),
              Opacity(
                opacity: 1 - shown,
                child: IgnorePointer(
                  ignoring: widget.picking,
                  child: ExcludeSemantics(
                    excluding: widget.picking,
                    child: MornyeMenuReturn(
                      child: Builder(
                        builder: (button) => IconButton(
                          tooltip: MaterialLocalizations.of(
                            context,
                          ).moreButtonTooltip,
                          padding: EdgeInsets.zero,
                          style: IconButton.styleFrom(
                            tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                          ),
                          constraints: const BoxConstraints.tightFor(
                            width: MornyeSongMetrics._button,
                            height: MornyeSongMetrics._button,
                          ),
                          icon: Icon(
                            CupertinoIcons.ellipsis,
                            size: 20,
                            color: scheme.onSurface,
                          ),
                          onPressed: () => widget.onMenu(button),
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }
}

/// The letter over its songs.
class MornyeSongHeader extends StatelessWidget {
  const MornyeSongHeader(this.label, {super.key});

  final String label;

  @override
  Widget build(BuildContext context) => Semantics(
    header: true,
    child: Container(
      alignment: AlignmentDirectional.bottomStart,
      padding: const EdgeInsetsDirectional.only(
        start: MornyeSongMetrics.edge,
        end: MornyeSongMetrics.edge,
        bottom: 4,
      ),
      child: Text(
        label,
        maxLines: 1,
        style: Theme.of(context).textTheme.titleMedium?.copyWith(
          fontSize: 17,
          fontWeight: FontWeight.w600,
          color: Theme.of(context).colorScheme.onSurface,
        ),
      ),
    ),
  );
}

/// Where each song and letter of a list stands, known without laying the
/// list out, so that a letter leads straight to its songs.
@immutable
class MornyeSongLayout {
  const MornyeSongLayout({
    required this.starts,
    required this.songs,
    required this.row,
    required this.header,
  });

  /// The first song under each letter, in order. Empty without letters.
  final List<int> starts;
  final int songs;
  final double row;
  final double header;

  int get count => songs + starts.length;
  double get extent => songs * row + starts.length * header;

  /// How many of the letters stand before what [before] says yes to.
  int _letters(bool Function(int letter) before) {
    var low = 0;
    var high = starts.length;
    while (low < high) {
      final middle = (low + high) >> 1;
      before(middle) ? low = middle + 1 : high = middle;
    }
    return low;
  }

  /// The letter child [index] is, or its song.
  ({int? letter, int song}) at(int index) {
    final letters = _letters((letter) => starts[letter] + letter < index);
    return letters < starts.length && starts[letters] + letters == index
        ? (letter: letters, song: starts[letters])
        : (letter: null, song: index - letters);
  }

  double offsetOf(int index) {
    final letters = _letters((letter) => starts[letter] + letter < index);
    return letters * header + (index - letters) * row;
  }

  double offsetOfLetter(int letter) => starts[letter] * row + letter * header;

  int indexAt(double offset) {
    final letters = _letters((letter) => offsetOfLetter(letter) <= offset);
    if (letters == 0) return (offset / row).floor();
    final inside = offset - offsetOfLetter(letters - 1) - header;
    final first = starts[letters - 1] + letters - 1;
    return inside < 0 ? first : first + 1 + (inside / row).floor();
  }

  @override
  bool operator ==(Object other) =>
      other is MornyeSongLayout &&
      other.songs == songs &&
      other.row == row &&
      other.header == header &&
      listEquals(other.starts, starts);

  @override
  int get hashCode => Object.hash(songs, row, header, starts.length);
}

/// A list of songs under their letters, placed by [layout].
class SliverMornyeSongs extends SliverMultiBoxAdaptorWidget {
  const SliverMornyeSongs({
    super.key,
    required super.delegate,
    required this.layout,
  });

  final MornyeSongLayout layout;

  @override
  RenderSliverMultiBoxAdaptor createRenderObject(BuildContext context) =>
      _RenderSongs(
        childManager: context as SliverMultiBoxAdaptorElement,
        layout: layout,
      );

  @override
  void updateRenderObject(
    BuildContext context,
    covariant RenderSliverMultiBoxAdaptor renderObject,
  ) => (renderObject as _RenderSongs).places = layout;
}

class _RenderSongs extends RenderSliverFixedExtentBoxAdaptor {
  _RenderSongs({required super.childManager, required MornyeSongLayout layout})
    : _layout = layout;

  MornyeSongLayout _layout;
  set places(MornyeSongLayout value) {
    if (_layout == value) return;
    _layout = value;
    markNeedsLayout();
  }

  @override
  double? get itemExtent => null;

  @override
  ItemExtentBuilder get itemExtentBuilder =>
      (index, _) => index >= _layout.count
      ? null
      : _layout.at(index).letter == null
      ? _layout.row
      : _layout.header;

  @override
  double indexToLayoutOffset(double itemExtent, int index) =>
      _layout.offsetOf(index);

  @override
  int getMinChildIndexForScrollOffset(double scrollOffset, double itemExtent) =>
      math.min(_layout.indexAt(scrollOffset), math.max(0, _layout.count - 1));

  @override
  int getMaxChildIndexForScrollOffset(double scrollOffset, double itemExtent) =>
      math.min(_layout.indexAt(scrollOffset), math.max(0, _layout.count - 1));

  @override
  double computeMaxScrollOffset(
    SliverConstraints constraints,
    double itemExtent,
  ) => _layout.extent;

  @override
  double estimateMaxScrollOffset(
    SliverConstraints constraints, {
    int? firstIndex,
    int? lastIndex,
    double? leadingScrollOffset,
    double? trailingScrollOffset,
  }) => _layout.extent;
}

/// The letters down the edge of a list. A tap or a drag leads to one.
class MornyeLetterIndex extends StatefulWidget {
  const MornyeLetterIndex({super.key, required this.onLetter});

  final ValueChanged<String> onLetter;

  static const letters = [
    'A', 'B', 'C', 'D', 'E', 'F', 'G', 'H', 'I', 'J', 'K', 'L', 'M', //
    'N', 'O', 'P', 'Q', 'R', 'S', 'T', 'U', 'V', 'W', 'X', 'Y', 'Z', '#',
  ];

  /// Where a finger can hold it.
  static const double width = 24;

  @override
  State<MornyeLetterIndex> createState() => _MornyeLetterIndexState();
}

class _MornyeLetterIndexState extends State<MornyeLetterIndex> {
  static const _all = MornyeLetterIndex.letters;
  static const double _line = 16;
  static const double _tightest = 11;
  String? _last;

  void _at(double y, double height) {
    final letter =
        _all[(y / height * _all.length).floor().clamp(0, _all.length - 1)];
    if (letter == _last) return;
    _last = letter;
    HapticFeedback.selectionClick();
    widget.onLetter(letter);
  }

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, constraints) {
      final room = constraints.maxHeight;
      final height = math.min(room, _all.length * _line);
      // A low window names every second letter, or fewer; a finger still
      // finds those between them.
      var step = 1;
      while ((_all.length / step).ceil() * _tightest > height) {
        step++;
        if (step > 6) return const SizedBox.shrink();
      }
      final style = Theme.of(context).textTheme.labelSmall?.copyWith(
        fontSize: 11,
        height: 1,
        letterSpacing: 0,
        fontWeight: FontWeight.w600,
        color: Theme.of(context).colorScheme.primary,
      );
      return Center(
        child: ExcludeSemantics(
          child: GestureDetector(
            behavior: HitTestBehavior.opaque,
            onTapDown: (details) => _at(details.localPosition.dy, height),
            onTapUp: (_) => _last = null,
            onVerticalDragStart: (details) =>
                _at(details.localPosition.dy, height),
            onVerticalDragUpdate: (details) =>
                _at(details.localPosition.dy, height),
            onVerticalDragEnd: (_) => _last = null,
            onVerticalDragCancel: () => _last = null,
            child: SizedBox(
              width: MornyeLetterIndex.width,
              height: height,
              child: MediaQuery.withNoTextScaling(
                child: Column(
                  children: [
                    for (var i = 0; i < _all.length; i += step)
                      Expanded(
                        child: Center(child: Text(_all[i], style: style)),
                      ),
                  ],
                ),
              ),
            ),
          ),
        ),
      );
    },
  );
}
