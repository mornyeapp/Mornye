import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mornye/controllers/clickable_metadata.dart'
    show openLibraryArtist;
import 'package:mornye/screens/onboarding/onboarding_motion.dart';
import 'package:mornye/screens/onboarding/onboarding_shapes.dart';
import 'package:mornye/screens/settings/profile/profile_motion.dart';
import 'package:mornye/screens/settings/profile/profile_pictures.dart';
import 'package:mornye/theme/mornye_icons.dart';
import 'package:mornye/widgets/app_icon.dart';
import 'package:mornye/widgets/app_icon_button.dart';
import 'package:mornye/widgets/bar_back_button.dart' show barControlStyle;
import 'package:mornye/widgets/library_artist_picture.dart';
import 'package:mornye/widgets/motion/rolling_line.dart';
import 'package:mornye/widgets/player_artwork.dart';

/// One artist of the crowd: how long they were heard, in milliseconds.
typedef CrowdArtist = ({String name, int time, String? artwork, String note});

/// The most heard artists, as large as their share. The one somebody points
/// at grows, and the others make room.
class ProfileArtists extends StatefulWidget {
  const ProfileArtists({
    super.key,
    required this.motion,
    required this.artists,
    required this.height,
  });

  final ProfileMotion motion;
  final List<CrowdArtist> artists;

  /// The height of the crowd, without the words under it.
  final double height;

  @override
  State<ProfileArtists> createState() => _ProfileArtistsState();
}

class _ProfileArtistsState extends State<ProfileArtists> {
  ProfileCrowd get _crowd => widget.motion.crowd;

  static const _shapes = [
    SoftShape.cookie9,
    SoftShape.clover,
    SoftShape.cookie4,
    SoftShape.sun,
    SoftShape.cookie7,
    SoftShape.puff,
    SoftShape.flower,
    SoftShape.cookie6,
  ];

  void _select(int index) {
    if (!widget.motion.browsing || index == _crowd.selected) return;
    setState(() => _crowd.selected = index);
    widget.motion.wake();
  }

  void _open(String name) {
    if (widget.motion.browsing) unawaited(openLibraryArtist(context, name));
  }

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, constraints) =>
        _layout(context, Size(constraints.maxWidth, widget.height)),
  );

  Widget _layout(BuildContext context, Size room) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final artists = widget.artists;
    // Resolve the selection before building both the pictures and their label.
    _crowd.gather(
      [for (final artist in artists) artist.time],
      room,
      names: [for (final artist in artists) artist.name],
    );
    final shown = artists[_crowd.selected];
    final size = ProfileCrowd.largest(room) * 2;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        SizedBox(
          height: widget.height,
          child: Flow.unwrapped(
            clipBehavior: Clip.none,
            delegate: _CrowdFlow(widget.motion, size),
            children: [
              for (final (i, artist) in artists.indexed)
                _picture(context, i, artist, size),
            ],
          ),
        ),
        const SizedBox(height: 14),
        Row(
          children: [
            const SizedBox(width: 6),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  RollingLine(
                    shown.name,
                    style: theme.textTheme.titleMedium!.copyWith(
                      fontSize: 17,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                  RollingLine(
                    shown.note,
                    style: theme.textTheme.bodyMedium!.copyWith(
                      color: scheme.onSurfaceVariant,
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(width: 8),
            AppIconButton.filledTonal(
              key: ValueKey(shown.name),
              tooltip: shown.name,
              icon: const AppIcon(Icons.arrow_forward),
              style: barControlStyle(scheme),
              onPressed: () => _open(shown.name),
            ),
          ],
        ),
      ],
    );
  }

  Widget _picture(
    BuildContext context,
    int index,
    CrowdArtist artist,
    double size,
  ) {
    final scheme = Theme.of(context).colorScheme;
    final width = (size * MediaQuery.devicePixelRatioOf(context)).ceil();
    return RepaintBoundary(
      key: ValueKey(artist.name),
      child: Semantics(
        button: true,
        label: '${artist.name}, ${artist.note}',
        onTap: () => _open(artist.name),
        child: MouseRegion(
          cursor: SystemMouseCursors.click,
          onEnter: (_) => _select(index),
          child: GestureDetector(
            excludeFromSemantics: true,
            onTap: () {
              if (!widget.motion.browsing) return;
              if (index == _crowd.selected) return _open(artist.name);
              HapticFeedback.selectionClick();
              _select(index);
            },
            child: ClipPath(
              clipper: _TurningShape(
                widget.motion,
                _shapes[index % _shapes.length],
                index,
              ),
              child: ProfileThumbnail(
                dimension: size,
                // The picture the Library has of them, or a cover of theirs.
                child: LibraryArtistPicture(
                  artist: artist.name,
                  cacheWidth: width,
                  fallback: (context) => ColoredBox(
                    color: scheme.primaryContainer,
                    child: artist.artwork == null
                        ? Icon(
                            context.adaptiveIcon(Icons.person),
                            size: size * .45,
                            color: scheme.onPrimaryContainer,
                          )
                        : PlayerArtwork(
                            artUri: artist.artwork,
                            colorScheme: scheme,
                            cacheWidth: width,
                            iconSize: size * .4,
                          ),
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// A shape that sways as slowly as the water beside it.
class _TurningShape extends CustomClipper<Path> {
  _TurningShape(this.motion, this.shape, this.index)
    : super(reclip: motion.framesFor(ProfilePart.artists));

  final ProfileMotion motion;
  final SoftShape shape;
  final int index;

  @override
  Path getClip(Size size) => placePath(
    shape.path,
    size.width / 2,
    size.height / 2,
    size.width / 2,
    math.sin(motion.time * .25 + index * 1.7) * .1,
  );

  @override
  bool shouldReclip(_TurningShape oldClipper) => oldClipper.shape != shape;
}

/// Puts the artists where the crowd has them. A picture is as large as the
/// largest artist at rest, and drawn at its own size.
class _CrowdFlow extends FlowDelegate {
  _CrowdFlow(this.motion, this.size)
    : _places = motion.crowd.places,
      super(repaint: motion.framesFor(ProfilePart.artists));

  final ProfileMotion motion;
  final double size;
  final List<Offset> _places;

  @override
  BoxConstraints getConstraintsForChild(int i, BoxConstraints constraints) =>
      BoxConstraints.tightFor(width: size, height: size);

  @override
  void paintChildren(FlowPaintingContext context) {
    final crowd = motion.crowd;
    final since = motion.since(ProfilePart.artists);
    final middle = context.size.center(Offset.zero);
    for (var i = 0; i < context.childCount; i++) {
      final up = since >= 1.4
          ? 1.0
          : springAt(since - i * .045, stiffness: 210, damping: .6);
      final radius = crowd.radius(i) * up;
      if (radius < 1) continue;
      final at = middle + crowd.places[i];
      context.paintChild(
        i,
        transform: Matrix4.translationValues(at.dx - radius, at.dy - radius, 0)
          ..scaleByDouble(radius * 2 / size, radius * 2 / size, 1, 1),
      );
    }
  }

  @override
  bool shouldRelayout(_CrowdFlow oldDelegate) => oldDelegate.size != size;

  @override
  bool shouldRepaint(_CrowdFlow oldDelegate) =>
      oldDelegate.motion != motion || oldDelegate._places != _places;
}
