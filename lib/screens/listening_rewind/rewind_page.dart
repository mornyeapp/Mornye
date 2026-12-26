import 'dart:math' as math;

import 'package:flutter/widgets.dart';
import 'package:intl/intl.dart' hide TextDirection;
import 'package:material_color_utilities/hct/hct.dart';
import 'package:mornye/l10n/app_localizations.dart';
import 'package:mornye/screens/listening_rewind/rewind_covers.dart';
import 'package:mornye/screens/listening_rewind/rewind_stage.dart';
import 'package:mornye/screens/onboarding/onboarding_shapes.dart';
import 'package:mornye/services/listening_rewind.dart';

export 'package:mornye/screens/listening_rewind/rewind_covers.dart';
export 'package:mornye/screens/listening_rewind/rewind_number.dart';
export 'package:mornye/screens/listening_rewind/rewind_stage.dart';
export 'package:mornye/screens/onboarding/onboarding_motion.dart';
export 'package:mornye/screens/onboarding/onboarding_shapes.dart';

/// What the pages tell and how they write it.
class RewindTale {
  RewindTale({
    required this.stage,
    required ListeningRewind? rewind,
    required this.period,
    required this.l10n,
    required this.locale,
  }) : _rewind = rewind,
       _number = NumberFormat.decimalPattern(locale),
       _day = DateFormat.MMMd(locale);

  final RewindStage stage;
  final ListeningRewind? _rewind;

  /// Only the first page shows before this has been read.
  ListeningRewind get rewind => _rewind!;
  final ListeningRewindPeriod period;
  final AppLocalizations l10n;
  final String locale;
  final NumberFormat _number;
  final DateFormat _day;
  final _fallbacks = <Color, CoverHue>{};
  final _artistShapes = <String, SoftShape>{};

  String number(num value) => _number.format(value);
  String day(DateTime date) => _day.format(date);
  String minutesOf(int milliseconds) {
    final minutes = (milliseconds / 60000).round();
    return minutes < 60
        ? l10n.listeningStatsMinutes(minutes)
        : l10n.listeningStatsHoursMinutes(minutes ~/ 60, minutes % 60);
  }

  String? coverOf(String? artist) => rewind.summary.artistArtwork[artist];

  /// Every cover the pages show, in their order, and how wide.
  List<(String, int)> get covers {
    const small = RewindCovers.small;
    const large = RewindCovers.large;
    final artists = [
      for (final artist in rewind.topArtists.take(5)) artist.key,
    ];
    final tracks = rewind.summary.tracks;
    return {
      for (final (cover, width) in [
        (rewind.year?.firstPlay?.track.artwork, large),
        for (final artist in {
          ...?rewind.year?.monthlyTopArtists.values,
          ...rewind.newArtists.take(3),
          ...artists,
          ?rewind.year?.loyalArtist,
        })
          (coverOf(artist), small),
        (coverOf(artists.firstOrNull), large),
        for (final song in tracks.take(5)) (song.track.artwork, small),
        (tracks.firstOrNull?.track.artwork, large),
        (rewind.replay?.track.artwork, large),
        (rewind.topAlbums.firstOrNull?.artwork, large),
      ])
        if (cover != null) (cover, width),
    }.toList();
  }

  static const _shapes = [
    SoftShape.flower,
    SoftShape.hexagon,
    SoftShape.cookie4,
    SoftShape.sun,
    SoftShape.cookie9,
    SoftShape.puff,
    SoftShape.cookie6,
    SoftShape.clover,
    SoftShape.cookie7,
    SoftShape.burst,
  ];

  /// An artist keeps one shape through the whole story.
  SoftShape shapeOf(String artist) {
    if (_artistShapes[artist] case final shape?) return shape;
    final rank = rewind.topArtists.indexWhere((entry) => entry.key == artist);
    final index = (rank < 0 ? artist.length : rank) % _shapes.length;
    return _artistShapes[artist] = _shapes[index];
  }

  /// The hue of [cover], or of [fallback] while it is not known.
  CoverHue hue(String? cover, Color fallback) =>
      stage.covers.hueOf(cover) ??
      (_fallbacks[fallback] ??= CoverHue.of(fallback));
}

/// One page of the story. It draws its own part of the numbers its own way.
abstract class RewindPage {
  RewindPage(this.tale);

  final RewindTale tale;
  RewindStage get stage => tale.stage;
  ListeningRewind get rewind => tale.rewind;
  AppLocalizations get l10n => tale.l10n;

  /// The page and its ink in Material. Mornye darkens [color] under
  /// [picture]'s own colours and writes in white.
  Color get color;
  Color get onColor;

  /// The cover whose colours lie behind the page in Mornye.
  String? get picture => rewind.summary.tracks.firstOrNull?.track.artwork;

  Color get page => stage.mornye ? _dim(color) : color;
  Color get ink => stage.mornye ? const Color(0xFFFFFFFF) : onColor;

  /// The ink of the row over the page.
  Color get rowInk => ink;

  /// The ink of the buttons at a computer window's edges.
  Color get backInk => rowInk;
  Color get forwardInk => rowInk;

  /// Colours that run ahead of the page as it comes in.
  List<Color> get edges => const [];

  /// How long the page stays, and when all of it has come.
  double get seconds => 6.5;
  double get told => 5;

  /// What a screen reader says.
  String get spoken;

  static final _dimmed = <Color, Color>{};
  static Color _dim(Color color) => _dimmed[color] ??= () {
    final hct = Hct.fromInt(color.toARGB32());
    return Color(Hct.from(hct.hue, math.min(hct.chroma, 26), 13).toInt());
  }();

  /// The part of the window the page fills at [f] of the way in, coming
  /// after [before].
  Path reveal(double f, RewindPage before);

  /// Runs each time the page comes in over [before].
  void enter(RewindPage? before) {}

  void paint(RewindBrush brush, double t, double entered);

  void dispose() {}

  /// The furthest any point of the window is from any other.
  double get reach =>
      math.sqrt(stage.width * stage.width + stage.height * stage.height);

  /// Slow at first and then all at once.
  static double grow(double f) => f * f * (1.6 - .6 * f);

  /// A circle that comes up from the foot of the window.
  Path sunrise(double f) => placePath(
    SoftShape.circle.path,
    stage.width / 2,
    stage.height + 40,
    reach * 1.24 * grow(f),
  );
}

/// The words of a page with their place: over the picture in an upright
/// window, beside it in a wide one.
mixin RewindHeading on RewindPage {
  RewindWords? _words;
  (Color, Color)? _colors;
  double wordsHeight = 0;

  List<RewindLine> get lines;

  /// A cover's hue can come after the page did, so the words follow it.
  RewindWords get words {
    final colors = (page, ink);
    if (_colors != colors) forgetWords();
    _colors = colors;
    return _words ??= RewindWords(stage, lines, color: colors.$2);
  }

  double layoutWords() => wordsHeight = words.layout(stage.words.width);

  /// Where the words start.
  Offset get wordsAt {
    final column = stage.words;
    return Offset(
      column.left,
      stage.wide
          ? math.max(column.top + 8, column.center.dy - wordsHeight / 2 - 12)
          : column.top + 14 * stage.k,
    );
  }

  /// The first free line under the words.
  double get underWords => wordsAt.dy + wordsHeight;

  void paintWords(RewindBrush brush, double t) {
    layoutWords();
    words.paint(brush.canvas, wordsAt, t);
  }

  void forgetWords() {
    _words?.dispose();
    _words = null;
  }

  @override
  void dispose() {
    forgetWords();
    super.dispose();
  }
}
