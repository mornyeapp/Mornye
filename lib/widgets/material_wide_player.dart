import 'dart:math' as math;
import 'dart:ui' show lerpDouble;

import 'package:audio_service/audio_service.dart' show MediaItem;
import 'package:material_ui/material_ui.dart';
import 'package:mornye/theme/app_motion.dart';
import 'package:mornye/theme/material_motion.dart';
import 'package:mornye/widgets/player_panel_transition.dart';
import 'package:mornye/widgets/song_mixer/mixer_pane.dart';
import 'package:mornye/widgets/song_mixer/mixer_scope.dart';
import 'package:mornye/widgets/song_mixer/mixer_stage.dart';

/// The Material player on a tablet held on its side. The cover fills the
/// first pane; when the lyrics take that pane, it moves over the title and
/// the controls in the second one, and back when they close. The mixer takes
/// the cover's and the title's place there.
class MaterialWidePlayer extends StatelessWidget {
  const MaterialWidePlayer({
    super.key,
    required this.lyricsOpen,
    required this.lyrics,
    required this.coverSide,
    required this.coverBuilder,
    required this.mediaItem,
    required this.colorScheme,
    required this.title,
    required this.controls,
    this.top = 0,
  });

  /// The side space of the title and the timeline, which the cover shares.
  static const double inset = 28;

  /// The air between the cover and the title.
  static const double gap = 20;

  /// The least air over the cover and under the controls.
  static const double margin = 8;

  /// A smaller cover than this says nothing beside the controls.
  static const double _leastCover = 120;

  /// The volume row gives the cover its room while it would be smaller.
  static const double _easyCover = 200;

  /// The cover's side over the title and the controls in a pane [height]
  /// tall. They take about 160 and two lines of text that grow with it, and
  /// 48 more with the volume row.
  static double _coverRoom(BuildContext context, double height) =>
      height -
      160 -
      MediaQuery.textScalerOf(context).scale(60) -
      gap -
      2 * margin;

  /// Whether a pane [height] tall holds a cover worth moving.
  static bool fits(BuildContext context, double height) =>
      _coverRoom(context, height) >= _leastCover;

  /// Whether the lyrics leave the volume to the device's own buttons.
  static bool foldsVolume(BuildContext context, double height) =>
      _coverRoom(context, height) - 48 < _easyCover;

  // It stops at its end: a cover that swung past the title's edge and back
  // would look misplaced.
  static final _spring = SpringCurve.standardSlow;

  final bool lyricsOpen;

  /// The first pane, from the top of the screen.
  final Widget lyrics;

  /// The cover's side while it has the first pane.
  final double coverSide;

  /// The cover at [side], from its own pane ([open] is 0) to its place over
  /// the title (1).
  final Widget Function(double side, double open) coverBuilder;

  /// What the mixer names, in its colours.
  final MediaItem mediaItem;
  final ColorScheme colorScheme;

  /// The title and, under it, the controls, each from top to bottom.
  final List<Widget> title;
  final List<Widget> controls;

  /// How much of the top the page's bar covers.
  final double top;

  @override
  Widget build(BuildContext context) {
    final direction = Directionality.of(context);
    // Built once: only their places change while the cover travels.
    final still = [
      LayoutId(id: _Part.lyrics, child: lyrics),
      LayoutId(
        id: _Part.controls,
        child: RepaintBoundary(
          // Larger text than the pane holds scrolls.
          child: SingleChildScrollView(
            child: Column(mainAxisSize: MainAxisSize.min, children: controls),
          ),
        ),
      ),
    ];
    final title = RepaintBoundary(
      child: Column(mainAxisSize: MainAxisSize.min, children: this.title),
    );
    return PlayerPanelTransition(
      open: lyricsOpen,
      motion: AppMotionSpec(
        MaterialMotionScope.allows(context, MaterialMotionTier.mid)
            ? MotionPace.duration(_spring.duration)
            : Duration.zero,
        _spring,
      ),
      builder: (context, turn) => SongMixerMotion(
        builder: (context, mixer) => CustomMultiChildLayout(
          delegate: _WidePlayerLayout(
            turn: turn,
            mixer: mixer,
            top: top,
            coverSide: coverSide,
            direction: direction,
            thumbFor: (height) => SongMixerPane.thumbFor(context, height),
          ),
          children: [
            ...still,
            LayoutId(
              id: _Part.title,
              child: SongMixerLeaving(open: mixer, child: title),
            ),
            if (mixer > 0)
              LayoutId(
                id: _Part.mixer,
                child: SongMixerPane(
                  open: mixer,
                  colorScheme: colorScheme,
                  heading: mediaItem,
                ),
              ),
            LayoutId(
              id: _Part.cover,
              // The paused cover's anchor moves even when its size is fixed.
              child: AnimatedBuilder(
                animation: turn,
                builder: (context, _) => LayoutBuilder(
                  builder: (context, area) =>
                      coverBuilder(area.maxWidth, turn.value),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

enum _Part { lyrics, title, controls, mixer, cover }

class _WidePlayerLayout extends MultiChildLayoutDelegate {
  _WidePlayerLayout({
    required this.turn,
    required this.mixer,
    required this.top,
    required this.coverSide,
    required this.direction,
    required this.thumbFor,
  }) : super(relayout: turn);

  /// From the cover's own pane (0) to its place over the title (1).
  final Animation<double> turn;

  /// From the cover and the title (0) to the mixer (1).
  final double mixer;
  final double top;
  final double coverSide;
  final TextDirection direction;
  final double Function(double height) thumbFor;

  /// The mixer takes free room over the cover up to this height.
  static const _mixerHeight = 440.0;

  @override
  void performLayout(Size size) {
    final open = turn.value;
    final pane = size.width / 2;
    final height = math.max(0.0, size.height - top);
    void place(_Part part, double start, double y, double width) =>
        positionChild(
          part,
          Offset(
            direction == TextDirection.ltr ? start : size.width - start - width,
            y,
          ),
        );

    layoutChild(_Part.lyrics, BoxConstraints.tight(Size(pane, size.height)));
    place(_Part.lyrics, 0, 0, pane);

    final title = layoutChild(
      _Part.title,
      BoxConstraints(minWidth: pane, maxWidth: pane, maxHeight: height),
    ).height;
    final controls =
        title +
        layoutChild(
          _Part.controls,
          BoxConstraints(
            minWidth: pane,
            maxWidth: pane,
            maxHeight: height - title,
          ),
        ).height;
    final room =
        height -
        controls -
        MaterialWidePlayer.gap -
        2 * MaterialWidePlayer.margin;
    // A cover almost as wide as the timeline takes its width.
    final line = pane - 2 * MaterialWidePlayer.inset;
    final widest = coverSide > line - 24 ? line : coverSide;
    final small = math.max(0.0, math.min(room, widest));
    final openTop =
        top + (height - small - MaterialWidePlayer.gap - controls) / 2;

    double at(double closed, double opened, double progress) =>
        closed + (opened - closed) * progress;
    final closedStart = (pane - coverSide) / 2;
    final openStart = pane + MaterialWidePlayer.inset;
    final closedTop = top + (height - coverSide) / 2;
    final closedTitle = top + (height - controls) / 2;
    final openTitle = openTop + small + MaterialWidePlayer.gap;

    // First the cover shrinks and the title makes room, then the cover
    // crosses into the second pane: it never travels over the words.
    final early = 1 - math.pow(1 - open, 3).toDouble();
    var bend = 1.5;
    final over = closedTop + coverSide - closedTitle;
    if (over > 0) {
      // [clear] is when the cover is over the title, [reach] how far it may
      // have come by then.
      final cleared = over / (over + MaterialWidePlayer.gap);
      final clear = 1 - math.pow(1 - cleared, 1 / 3);
      final reach =
          (openStart - at(coverSide, small, cleared) - closedStart) /
          (openStart - closedStart);
      bend = math.max(bend, math.log(math.max(reach, 0.02)) / math.log(clear));
    }
    final late = open <= 0 ? open : math.pow(open, bend).toDouble();

    var side = math.max(0.0, at(coverSide, small, early));
    var coverStart = at(closedStart, openStart, late);
    var coverTop = at(closedTop, openTop, early);
    if (hasChild(_Part.mixer)) {
      final end = openTitle + title;
      final mixerTop = math.min(
        openTop,
        math.max(top + MaterialWidePlayer.margin, end - _mixerHeight),
      );
      layoutChild(
        _Part.mixer,
        BoxConstraints.tight(Size(line, end - mixerTop)),
      );
      place(_Part.mixer, openStart, mixerTop, line);
      side = math.max(0, lerpDouble(side, thumbFor(end - mixerTop), mixer)!);
      coverStart = lerpDouble(coverStart, openStart, mixer)!;
      coverTop = lerpDouble(coverTop, mixerTop, mixer)!;
    }
    layoutChild(_Part.cover, BoxConstraints.tight(Size.square(side)));
    place(_Part.cover, coverStart, coverTop, side);
    final titleTop = at(closedTitle, openTitle, early);
    place(_Part.title, pane, titleTop, pane);
    place(_Part.controls, pane, titleTop + title, pane);
  }

  @override
  bool shouldRelayout(_WidePlayerLayout old) =>
      turn != old.turn ||
      mixer != old.mixer ||
      top != old.top ||
      coverSide != old.coverSide ||
      direction != old.direction;
}
