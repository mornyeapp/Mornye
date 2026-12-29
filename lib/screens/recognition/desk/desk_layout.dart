import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';
import 'package:mornye/screens/recognition/recognition_stage.dart';

/// The type and the buttons of the page, by the room there is.
enum DeskSize {
  /// Stacked, as on phones.
  narrow([30, 27, 24], 14.5, 21, 6, [32, 27, 24], 17, 23, 48),

  /// Beside the shape in a window that is wide and low.
  low([34, 30, 26], 15, 21, 6, [36, 31, 26], 18, 24, 48),
  small([38, 33, 28], 15, 22, 8, [42, 36, 30], 19, 26, 56),
  medium([48, 42, 36], 16.5, 24, 10, [58, 46, 38], 21, 28, 56),
  large([56, 48, 40], 18, 26, 10, [68, 54, 42], 21, 28, 56);

  const DeskSize(
    this.titles,
    this.message,
    this.messageLine,
    this.gap,
    this.songs,
    this.artist,
    this.artistLine,
    this.button,
  );

  /// Sizes to try for what the page says, and for the name of a song.
  final List<double> titles;
  final double message;
  final double messageLine;

  /// Between the title and the line under it.
  final double gap;
  final List<double> songs;
  final double artist;
  final double artistLine;

  /// The height of the large button.
  final double button;

  bool get isNarrow => this == narrow;

  /// Whether every button can show its key.
  bool get isRoomy => index > small.index;
}

/// Where everything stands in the room beside the sidebar. Sideways places
/// count from the side a line of text starts at.
@immutable
class DeskLayout {
  const DeskLayout._({
    required this.size,
    required this.rtl,
    required this.type,
    required this.start,
    required this.end,
    required this.back,
    required this.bar,
    required this.textWidth,
    required this.top,
    required this.foot,
    required this.radius,
    required this.shape,
    required this.wordsBottom,
    required this.actionsTop,
    required this.songRadius,
    required this.songShape,
    required this.songTop,
    required this.isCrowded,
    required this.showsRow,
    required this.rowRadius,
    required this.rowGap,
    required this.captionTop,
    required this.rowMiddle,
    required this.headTop,
    required this.headLine,
    required this.captionLine,
  });

  /// [bottom] is what the player and a bar take of [size], and [taken] what
  /// a title bar has already kept above it. [text] scales the words.
  factory DeskLayout({
    required Size size,
    required double bottom,
    double taken = 0,
    double text = 1,
    bool overBar = false,
    bool rtl = false,
    required bool hasSongs,
  }) {
    final Size(:width, :height) = size;
    final narrow = width < 620;
    final low = height < 700;
    final margin = narrow
        ? 16.0
        : math.max(width > 900 ? 76.0 : 64.0, (width - 1160) / 2);
    final start = margin;
    final end = width - margin;
    // The player leaves some of its room free above it.
    final bar = height - (bottom <= 0 ? 12 : bottom - (overBar ? 18 : 12));

    final rowRadius = narrow || low ? 28.0 : 36.0;
    final captionLine = 20 * text;
    final headLine = math.max(36.0, 24 * text + 8);
    final captionTop = bar - 12 - captionLine;
    final rowMiddle = captionTop - 8 - rowRadius;
    final headTop = rowMiddle - rowRadius - 10 - headLine;

    final back = Offset(narrow ? 12 : start - 52, (narrow ? 36 : 44) - taken);
    DeskLayout make({
      required DeskSize type,
      required bool showsRow,
      required double top,
      required double foot,
      required double radius,
      required double x,
      required double y,
      required double wordsBottom,
      required double actionsTop,
      required double songRadius,
      required double songY,
      required double songTop,
      required bool isCrowded,
    }) => DeskLayout._(
      size: size,
      rtl: rtl,
      type: type,
      start: start,
      end: end,
      back: back,
      bar: bar,
      textWidth: narrow
          ? width - 40
          : math.min(520, (end - start) * (width > 900 ? .5 : .56)),
      top: top,
      foot: foot,
      radius: radius,
      shape: Offset(x, y),
      wordsBottom: wordsBottom,
      actionsTop: actionsTop,
      songRadius: songRadius,
      songShape: Offset(x, songY),
      songTop: songTop,
      isCrowded: isCrowded,
      showsRow: showsRow,
      rowRadius: rowRadius,
      rowGap: narrow
          ? 16
          : low
          ? 18
          : 22,
      captionTop: captionTop,
      rowMiddle: rowMiddle,
      headTop: headTop,
      headLine: headLine,
      captionLine: captionLine,
    );

    if (narrow) {
      const type = DeskSize.narrow;
      final top = 56.0 - taken;
      final large = text > 1.2;
      final words =
          (type.titles.first * (large ? 2.3 : 1.2) +
              type.gap +
              type.messageLine * 2) *
          text;
      final buttons = type.button + 14 + (large ? 57 : 38) * text;
      double radiusOver(double foot) =>
          (foot - top - 10 - words - 14 - buttons) / 2.34;
      var foot = headTop - 14;
      // The row gives way before the shape gets lost.
      final showsRow = hasSongs && radiusOver(foot) >= 54;
      if (!showsRow) foot = bar - 12 - (hasSongs ? 54 : 0);
      final radius = radiusOver(foot).clamp(30.0, 94.0);
      if (!showsRow) foot = bar - 12;
      final middle = top + radius * 1.17;
      final wordsBottom = middle + radius * 1.17 + 10 + words;
      // Two lines of a name, or three large ones.
      final song =
          170 +
          (type.songs[1] * (large ? 3.24 : 2.16) + type.artistLine + 48) * text;
      final songRoom = (bar - 12 - top - song) / 2.12;
      final isCrowded = songRoom < 26;
      final songRadius = songRoom.clamp(isCrowded ? 30.0 : 34.0, 100.0);
      // A small cover has room beside the back button.
      final songFrom = isCrowded ? top - 16 : top;
      return make(
        type: type,
        showsRow: showsRow,
        top: top,
        foot: foot,
        radius: radius,
        x: width / 2,
        y: middle,
        wordsBottom: wordsBottom,
        actionsTop: wordsBottom + 14,
        songRadius: songRadius,
        songY: songFrom + songRadius * 1.06,
        songTop: songFrom + songRadius * 2.12 + 14,
        isCrowded: isCrowded,
      );
    }

    const top = 44.0;
    // The tallest a page can be with words of a usual length.
    double need(DeskSize type) => math.max(
      (type.titles.first * 2.24 + type.gap + type.messageLine * 2 + 57) * text +
          26 +
          type.button +
          8,
      // Large words take more lines, and their buttons stand under each other.
      (type.songs[1] * (text > 1.2 ? 4.32 : 2.16) + type.artistLine + 37) *
              text +
          128 +
          type.button +
          (text > 1.2 ? 52 : 0),
    );
    final room = headTop - 6 - top;
    var type = width > 1240 * text
        ? DeskSize.large
        : width > 900 * text
        ? DeskSize.medium
        : DeskSize.small;
    final showsRow = hasSongs && room >= need(DeskSize.small);
    final foot = showsRow ? headTop : bar;
    while (type != DeskSize.low && foot - 6 - top < need(type)) {
      type = DeskSize.values[type.index - 1];
    }
    final radius = math
        .min(
          (foot - 56) / 2.42,
          math.min(width * (width > 900 ? .2 : .185), 250.0),
        )
        .clamp(36.0, 250.0);
    final middle = (56 + foot - 6) / 2;
    return make(
      type: type,
      showsRow: showsRow,
      top: top,
      foot: foot - 6,
      radius: radius,
      x: end - radius * 1.1,
      y: middle,
      wordsBottom: middle + 6,
      actionsTop: middle + 32,
      songRadius: radius * 1.1,
      songY: middle,
      songTop: middle,
      isCrowded:
          foot - 2 - top <
          (type.songs[1] * 2.16 + type.artistLine + 39) * text +
              109 +
              type.button +
              (text > 1.2 ? 52 : 0),
    );
  }

  final Size size;
  final bool rtl;
  final DeskSize type;

  /// The two lines everything stands on.
  final double start;
  final double end;

  /// The corner of the back button, 40 wide and high.
  final Offset back;

  /// The top of the player, or the foot of the page.
  final double bar;

  /// The room for buttons, which stand where the shape is less wide.
  final double textWidth;

  /// The room for words, which stand beside its middle.
  double get titleWidth => isNarrow
      ? textWidth
      : (songShape.dx - songRadius - 16 - start).clamp(200.0, 520.0);
  final double top;
  final double foot;

  /// The shape while it waits and listens.
  final double radius;
  final Offset shape;
  final double wordsBottom;
  final double actionsTop;

  /// The cover of a song.
  final double songRadius;
  final Offset songShape;

  /// The middle of a song's words, or their top when they are stacked.
  final double songTop;

  /// Whether a song has room for its name and its buttons only.
  final bool isCrowded;

  /// The latest songs at the foot.
  final bool showsRow;
  final double rowRadius;
  final double rowGap;
  final double captionTop;
  final double rowMiddle;
  final double headTop;
  final double headLine;
  final double captionLine;

  bool get isNarrow => type.isNarrow;

  /// Where words may begin: never over the shape they are stacked under.
  double get sayTop => isNarrow ? shape.dy + radius * 1.17 : top;

  double get textStart => isNarrow ? 20 : start;

  /// The middle of the back button's line.
  double get barMiddle => back.dy + 20;
  double get wallTop => barMiddle + 34;

  /// The shape beside the heading of the list.
  static const wallShape = 23.0;

  /// A place on the page, for something that stands [x] from the start.
  Offset at(double x, double y) => Offset(rtl ? size.width - x : x, y);

  RecognitionPlace _round(Offset middle, double radius) =>
      (middle: at(middle.dx, middle.dy), radius: radius);

  RecognitionPlace get listening => _round(shape, radius);
  RecognitionPlace get ready => _round(shape, radius * .84);
  RecognitionPlace get searching => _round(shape, radius * .95);
  RecognitionPlace get failed => _round(shape, radius * .9);
  RecognitionPlace get found => _round(songShape, songRadius);
  RecognitionPlace get parked => _round(Offset(end - 22, barMiddle), wallShape);

  @override
  bool operator ==(Object other) =>
      other is DeskLayout &&
      other.size == size &&
      other.rtl == rtl &&
      other.type == type &&
      other.back == back &&
      other.bar == bar &&
      other.showsRow == showsRow &&
      other.shape == shape &&
      other.radius == radius &&
      other.songShape == songShape &&
      other.songRadius == songRadius &&
      other.wordsBottom == wordsBottom &&
      other.headTop == headTop;

  @override
  int get hashCode =>
      Object.hash(size, rtl, type, bar, showsRow, shape, radius, headTop);
}
