import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';
import 'package:mornye/l10n/l10n.dart';
import 'package:mornye/models/recognized_song.dart';
import 'package:mornye/screens/home_first/home_places.dart' show HomePlaceArt;
import 'package:mornye/screens/onboarding/onboarding_motion.dart';
import 'package:mornye/screens/onboarding/onboarding_shapes.dart';
import 'package:mornye/screens/onboarding/onboarding_step.dart' show StagePress;
import 'package:mornye/screens/recognition/recognition_stage.dart';
import 'package:mornye/theme/app_motion.dart';
import 'package:mornye/theme/material_symbols.dart';
import 'package:mornye/widgets/cached_cover_image.dart';

IconData recognitionGlyph(IconData icon) =>
    materialSymbolFor(icon)?.icon ?? icon;

/// The cover of [song] for the stage, [width] logical pixels wide.
HomePlaceArt recognitionArt(
  BuildContext context,
  RecognizedSong song,
  double width,
  VoidCallback onReady,
) => HomePlaceArt(
  id: song.historyKey,
  label: song.title,
  image: coverImageProvider(
    song.coverUrl,
    cacheWidth: (width * MediaQuery.devicePixelRatioOf(context)).round(),
  ),
  icon: recognitionGlyph(Icons.music_note),
)..load(createLocalImageConfiguration(context), onReady);

/// Room on the page for something the stage draws.
class RecognitionSeat extends StatefulWidget {
  const RecognitionSeat({
    super.key,
    required this.stage,
    required this.id,
    this.fill = 1,
    this.most = double.infinity,
    this.child,
  });

  final RecognitionStage stage;
  final Object id;

  /// How much of the room it takes, and the largest radius.
  final double fill;
  final double most;
  final Widget? child;

  @override
  State<RecognitionSeat> createState() => _RecognitionSeatState();
}

class _RecognitionSeatState extends State<RecognitionSeat> {
  @override
  void initState() {
    super.initState();
    widget.stage.hold(widget.id, _place);
  }

  @override
  void didUpdateWidget(RecognitionSeat oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.id == widget.id) return;
    oldWidget.stage.release(oldWidget.id, _place);
    widget.stage.hold(widget.id, _place);
  }

  @override
  void activate() {
    super.activate();
    widget.stage.hold(widget.id, _place);
  }

  // Before the stage draws once more; dispose comes after that.
  @override
  void deactivate() {
    widget.stage.release(widget.id, _place);
    super.deactivate();
  }

  RecognitionPlace? _place() {
    final box = context.findRenderObject();
    if (box is! RenderBox || !box.attached || !box.hasSize) return null;
    return (
      middle: box.localToGlobal(
        box.size.center(Offset.zero),
        ancestor: widget.stage.box?.call(),
      ),
      radius: math.min(widget.most, box.size.shortestSide / 2 * widget.fill),
    );
  }

  @override
  Widget build(BuildContext context) => widget.child ?? const SizedBox.expand();
}

/// Rises into its place a moment after the page changed.
class RecognitionRise extends StatelessWidget {
  const RecognitionRise({
    super.key,
    required this.delay,
    this.distance = 26,
    this.grows = false,
    required this.child,
  });

  final double delay;
  final double distance;

  /// Grows from its middle instead of coming from below.
  final bool grows;
  final Widget child;

  static const _settles = .8;

  @override
  Widget build(BuildContext context) {
    if (MediaQuery.disableAnimationsOf(context)) return child;
    final seconds = delay + _settles;
    return TweenAnimationBuilder<double>(
      tween: Tween(begin: 0, end: 1),
      duration: MotionPace.duration(
        Duration(microseconds: (seconds * 1e6).round()),
      ),
      child: child,
      builder: (context, t, child) {
        final way = t >= 1
            ? 1.0
            : springAt(t * seconds - delay, stiffness: 150, damping: .76);
        return Opacity(
          opacity: (way * 1.4).clamp(0.0, 1.0),
          alwaysIncludeSemantics: true,
          child: Transform(
            alignment: Alignment.center,
            transform: grows
                ? Matrix4.diagonal3Values(way, way, 1)
                : Matrix4.translationValues(0, (1 - way) * distance, 0),
            child: child,
          ),
        );
      },
    );
  }
}

/// A song in the list of identified songs, in the shape it drew.
class RecognitionSongCell extends StatelessWidget {
  const RecognitionSongCell({
    super.key,
    required this.stage,
    required this.song,
    required this.seat,
    required this.onTap,
    this.showArtist = false,
    this.delay,
    this.wordsWait = 0,
  });

  final RecognitionStage stage;
  final RecognizedSong song;
  final Object seat;
  final bool showArtist;

  /// When it grows into its place, null for one that is simply there.
  final double? delay;

  /// The least time its words wait.
  final double wordsWait;
  final VoidCallback onTap;

  static double heightFor(
    BuildContext context,
    double width, {
    required bool showArtist,
  }) {
    final theme = Theme.of(context).textTheme;
    double line(TextStyle? style) =>
        MediaQuery.textScalerOf(context).scale(style?.fontSize ?? 14) *
        (style?.height ?? 1.43);
    return width +
        7 +
        line(theme.labelLarge) +
        (showArtist ? line(theme.bodySmall) : 0) +
        2;
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    Widget appear(Widget child) => delay == null
        ? child
        : RecognitionRise(delay: delay!, grows: true, child: child);
    final label = Column(
      children: [
        Text(
          song.title,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          textAlign: TextAlign.center,
          style: theme.textTheme.labelLarge?.copyWith(color: scheme.onSurface),
        ),
        if (showArtist)
          Text(
            song.artist,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            textAlign: TextAlign.center,
            style: theme.textTheme.bodySmall?.copyWith(
              color: scheme.onSurfaceVariant,
            ),
          ),
      ],
    );
    return StagePress(
      label: context.l10n.homeFirstTitleByArtist(song.title, song.artist),
      onPressed: onTap,
      child: ExcludeSemantics(
        child: Column(
          children: [
            AspectRatio(
              aspectRatio: 1,
              child: RecognitionSeat(
                stage: stage,
                id: seat,
                child: ValueListenableBuilder(
                  valueListenable: stage.flying,
                  // The stage draws a song that is on its way here.
                  builder: (context, flying, child) => Visibility.maintain(
                    visible: !flying.contains(song.historyKey),
                    child: child!,
                  ),
                  child: appear(SongShapeCover(stage: stage, song: song)),
                ),
              ),
            ),
            const SizedBox(height: 7),
            if (delay == null)
              label
            else
              RecognitionRise(
                delay: math.max(wordsWait, delay! + .08),
                distance: 10,
                child: label,
              ),
          ],
        ),
      ),
    );
  }
}

/// How a cover in a list follows the page and the pointer: [dim] is how much
/// of it shows, and [over] brings all of it and makes it a little larger.
typedef SongCoverLook = ({
  Animation<double> dim,
  Animation<double> over,
  Color edge,
});

/// The cover of a song, cut in the shape the song drew.
class SongShapeCover extends StatefulWidget {
  const SongShapeCover({
    super.key,
    required this.stage,
    required this.song,
    this.look,
  });

  final RecognitionStage stage;
  final RecognizedSong song;
  final SongCoverLook? look;

  @override
  State<SongShapeCover> createState() => _SongShapeCoverState();
}

class _SongShapeCoverState extends State<SongShapeCover> {
  HomePlaceArt? _art;
  late Path _outline = _draw();

  Path _draw() => softPath(widget.song.outline.radii);

  void _load() {
    _art?.dispose();
    _art = recognitionArt(context, widget.song, 128, () {
      if (mounted) setState(() {});
    });
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_art == null) _load();
  }

  @override
  void didUpdateWidget(SongShapeCover oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.song == widget.song) return;
    _outline = _draw();
    if (oldWidget.song.coverUrl != widget.song.coverUrl) _load();
  }

  @override
  void dispose() {
    _art?.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => CustomPaint(
    size: Size.infinite,
    painter: _SongShapePainter(
      stage: widget.stage,
      art: _art!,
      picture: _art!.picture ?? _art!.ready,
      outline: _outline,
      scheme: Theme.of(context).colorScheme,
      look: widget.look,
    ),
  );
}

class _SongShapePainter extends CustomPainter {
  _SongShapePainter({
    required this.stage,
    required this.art,
    required this.picture,
    required this.outline,
    required this.scheme,
    this.look,
  }) : super(
         repaint: look == null ? null : Listenable.merge([look.dim, look.over]),
       );

  final RecognitionStage stage;
  final SongCoverLook? look;
  final HomePlaceArt art;

  /// What [art] had when this was built.
  final Object picture;
  final Path outline;
  final ColorScheme scheme;

  @override
  void paint(Canvas canvas, Size size) {
    final over = look?.over.value ?? 0;
    paintSongCover(
      canvas,
      outline: outline,
      middle: size.center(Offset.zero),
      radius: size.shortestSide / 2 * (1 + over * .1),
      art: art,
      glyphs: stage.glyphs,
      tone: scheme.primaryContainer,
      mark: scheme.onPrimaryContainer,
      alpha: mix(look?.dim.value ?? 1, 1, over),
      edge: look?.edge,
    );
  }

  @override
  bool shouldRepaint(_SongShapePainter oldDelegate) =>
      oldDelegate.look != look ||
      oldDelegate.picture != picture ||
      oldDelegate.outline != outline ||
      oldDelegate.scheme != scheme;
}

/// The day of a recognition as a heading: today, yesterday or its date.
/// [short] leaves the weekday out, for the end of a row.
String recognitionDay(BuildContext context, DateTime at, {bool short = false}) {
  final day = at.toLocal();
  final now = DateTime.now();
  final days = DateTime.utc(
    now.year,
    now.month,
    now.day,
  ).difference(DateTime.utc(day.year, day.month, day.day)).inDays;
  final dates = MaterialLocalizations.of(context);
  return switch (days) {
    <= 0 => context.l10n.dateToday,
    1 => context.l10n.dateYesterday,
    _ when day.year == now.year =>
      short ? dates.formatShortMonthDay(day) : dates.formatMediumDate(day),
    _ => dates.formatShortDate(day),
  };
}

/// Songs in the order they were identified, by the day it happened.
List<(String, List<RecognizedSong>)> songsByDay(
  BuildContext context,
  List<RecognizedSong> songs,
) {
  final days = <(String, List<RecognizedSong>)>[];
  for (final song in songs) {
    final day = recognitionDay(context, song.recognizedAt);
    if (days.lastOrNull?.$1 != day) days.add((day, []));
    days.last.$2.add(song);
  }
  return days;
}
