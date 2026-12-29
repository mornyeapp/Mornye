import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';
import 'package:mornye/controllers/clickable_metadata.dart'
    show openLibraryArtist;
import 'package:mornye/screens/listening_statistics/listening_words.dart';
import 'package:mornye/screens/listening_statistics/moving_stack.dart';
import 'package:mornye/screens/listening_statistics/riding_cover.dart';
import 'package:mornye/screens/onboarding/onboarding_shapes.dart';
import 'package:mornye/services/listening_statistics.dart';
import 'package:mornye/theme/app_motion.dart';
import 'package:mornye/widgets/app_icon.dart';
import 'package:mornye/widgets/player_artwork.dart';

const _still = AppMotionSpec(Duration.zero, Curves.linear);

/// The top artists of a computer's page: two rows of covers that get smaller
/// down the ranks, each in its own outline.
class DeskArtists extends StatelessWidget {
  const DeskArtists({
    super.key,
    required this.summary,
    required this.words,
    required this.outlines,
    required this.width,
    required this.perRow,
  });

  final ListeningSummary summary;
  final ListeningWords words;
  final ArtistOutlines outlines;
  final double width;
  final int perRow;

  static const _sizes = [1.0, .88, .79, .72, .66, .62, .59, .56];

  /// The second row's tallest cover against the first's.
  static const _lower = .66;

  static TextStyle _name(ThemeData theme) =>
      theme.textTheme.titleSmall!.copyWith(
        fontSize: 13,
        height: 1.38,
        letterSpacing: 0,
        fontWeight: FontWeight.w600,
      );

  static TextStyle _time(ThemeData theme) =>
      theme.textTheme.bodySmall!.copyWith(
        fontSize: 13,
        height: 1.3,
        letterSpacing: 0,
        color: theme.colorScheme.onSurfaceVariant,
      );

  /// The largest cover, a little larger in a tall window.
  static double _base(BuildContext context, double slot) => math.min(
    slot - 12,
    98 + math.max(0, MediaQuery.heightOf(context) - 800) * .09,
  );

  static double _words(BuildContext context) {
    final scaler = MediaQuery.textScalerOf(context);
    // Each line is laid out in whole pixels.
    return scaler.scale(13) * (1.38 + 1.3) + 2;
  }

  static const double _under = 8;
  static const double _between = 11;

  static double heightOf(BuildContext context, double width, int perRow) {
    final base = _base(context, width / perRow);
    return (base * (1 + _lower) + (_under + _words(context)) * 2 + _between)
        .ceilToDouble();
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final slot = width / perRow;
    final base = _base(context, slot);
    final words = _words(context);
    final artwork = summary.artistArtwork;
    final artists =
        (summary.artists.entries.toList()
              ..sort((a, b) => b.value.compareTo(a.value)))
            .take(perRow * 2)
            .toList();
    final cacheWidth = (116 * MediaQuery.devicePixelRatioOf(context)).ceil();
    return RepaintBoundary(
      child: MovingStack(
        width: width,
        height: heightOf(context, width, perRow),
        items: [
          for (final (index, MapEntry(key: artist, value: milliseconds))
              in artists.indexed)
            () {
              final lower = index >= perRow;
              final box = lower ? base * _lower : base;
              final size =
                  base *
                  // The lower row starts smaller, however many stand in one.
                  _sizes[lower ? 4 + index - perRow : index];
              return MovingItem(
                id: artist,
                start: index % perRow * slot,
                top: lower ? base + _under + words + _between : 0,
                width: slot,
                height: box + _under + words,
                child: _DeskArtist(
                  artist: artist,
                  time: this.words.time(milliseconds),
                  artwork: artwork[artist],
                  outline: outlines.of(artist),
                  base: base,
                  scale: size / base,
                  cacheWidth: cacheWidth,
                  name: _name(theme),
                  detail: _time(theme),
                ),
              );
            }(),
        ],
      ),
    );
  }
}

class _DeskArtist extends StatefulWidget {
  const _DeskArtist({
    required this.artist,
    required this.time,
    required this.artwork,
    required this.outline,
    required this.base,
    required this.scale,
    required this.cacheWidth,
    required this.name,
    required this.detail,
  });

  final String artist;
  final String time;
  final String? artwork;
  final SoftShape outline;

  /// The side the cover is painted at, to be shown [scale] as large.
  final double base;
  final double scale;
  final int cacheWidth;
  final TextStyle name;
  final TextStyle detail;

  @override
  State<_DeskArtist> createState() => _DeskArtistState();
}

class _DeskArtistState extends State<_DeskArtist> {
  bool _pointed = false;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    final grow = AppMotion.spatial(context, _still);
    final nudge = AppMotion.spatialFast(context, _still);
    final cover = RepaintBoundary(
      child: ClipPath(
        clipper: SoftShapeClipper(widget.outline),
        child: SizedBox.square(
          dimension: widget.base,
          child: widget.artwork == null
              ? ColoredBox(
                  color: colors.surfaceContainerHighest,
                  child: AppIcon.adaptive(
                    Icons.person_outline,
                    size: widget.base * .38,
                    color: colors.onSurfaceVariant,
                  ),
                )
              : PlayerArtwork(
                  artUri: widget.artwork,
                  colorScheme: colors,
                  cacheWidth: widget.cacheWidth,
                  iconSize: 28,
                ),
        ),
      ),
    );
    const shape = RoundedRectangleBorder(
      borderRadius: BorderRadius.all(Radius.circular(20)),
    );
    return Semantics(
      button: true,
      child: Material(
        type: MaterialType.transparency,
        child: InkWell(
          customBorder: shape,
          hoverColor: Colors.transparent,
          onTap: () => openLibraryArtist(context, widget.artist),
          onHover: (pointed) => setState(() => _pointed = pointed),
          child: Column(
            children: [
              // The cover grows and turns as a picture; nothing is laid out.
              Expanded(
                child: OverflowBox(
                  minWidth: 0,
                  minHeight: widget.base,
                  maxHeight: widget.base,
                  child: AnimatedScale(
                    scale: widget.scale * (_pointed ? 1.06 : 1),
                    duration: _pointed ? nudge.duration : grow.duration,
                    curve: _pointed ? nudge.curve : grow.curve,
                    child: AnimatedRotation(
                      turns: _pointed ? .025 : 0,
                      duration: nudge.duration,
                      curve: nudge.curve,
                      child: cover,
                    ),
                  ),
                ),
              ),
              const SizedBox(height: DeskArtists._under),
              Text(
                widget.artist,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                textAlign: TextAlign.center,
                style: widget.name,
              ),
              Text(
                widget.time,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: widget.detail,
              ),
            ],
          ),
        ),
      ),
    );
  }
}
