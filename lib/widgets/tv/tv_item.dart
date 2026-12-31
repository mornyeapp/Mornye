import 'package:flutter_riverpod/misc.dart' show ProviderListenable;
import 'package:material_ui/material_ui.dart';
import 'package:mornye/providers/music_player_provider.dart';
import 'package:mornye/widgets/tv/tv_page_route.dart';
import 'package:mornye/widgets/tv/tv_room.dart';

/// One cover on the television: an album, a mix, a station or a song.
class TvItem {
  const TvItem({
    required this.id,
    required this.title,
    required this.subtitle,
    required this.label,
    required this.art,
    required this.onOpen,
    this.cover,
    this.onMenu,
    this.playback,
    this.progress,
    this.round = false,
    this.plays = false,
  });

  /// Its key, unique in its shelf.
  final String id;
  final String title;
  final String subtitle;

  /// What a screen reader says.
  final String label;

  /// The artwork filling a square this large.
  final Widget Function(BuildContext context, double size) art;

  /// The picture the room takes its colour from.
  final String? cover;

  /// OK on it. Gets the place of its cover, and returns the page that took
  /// the cover over, if one did.
  final TvPageRoute<dynamic>? Function(
    BuildContext context,
    ValueGetter<Rect?> from,
  )
  onOpen;

  /// A held OK on it.
  final void Function(BuildContext context, Offset position)? onMenu;

  /// Whether the player is on it.
  final ProviderListenable<MediaPlaybackUi>? playback;

  /// How far it was heard, from 0 to 1.
  final double? progress;

  /// An artist's round picture.
  final bool round;

  /// Whether OK starts it, which its cover shows with a play sign.
  final bool plays;
}

/// A row of covers under one name.
class TvShelf {
  const TvShelf({required this.id, required this.title, required this.items});

  final String id;
  final String title;
  final List<TvItem> items;
}

/// A picture in the corners of its size, with the thin edge that keeps a
/// dark cover apart from a dark room.
class TvPicture extends StatelessWidget {
  const TvPicture({
    super.key,
    required this.size,
    required this.child,
    this.round = false,
    this.radius,
  });

  final double size;
  final bool round;
  final double? radius;
  final Widget child;

  static double radiusFor(double size) => size * 22 / 280;

  @override
  Widget build(BuildContext context) {
    final ink = TvInk.of(context);
    final corners = BorderRadius.circular(
      round ? size / 2 : radius ?? radiusFor(size),
    );
    return SizedBox.square(
      dimension: size,
      child: DecoratedBox(
        position: DecorationPosition.foreground,
        decoration: BoxDecoration(
          borderRadius: corners,
          border: Border.all(
            color: ink.on.withValues(alpha: 0.11),
            width: size > 200 ? 1.5 : 1,
          ),
        ),
        child: ClipRRect(
          borderRadius: corners,
          child: ColoredBox(color: ink.fill, child: child),
        ),
      ),
    );
  }
}

/// The line around the cover the remote is on.
class TvCoverRing extends StatelessWidget {
  const TvCoverRing({
    super.key,
    required this.size,
    required this.shown,
    this.round = false,
  });

  /// The side of the cover it goes around.
  final double size;
  final bool shown;
  final bool round;

  static double gapFor(double size) => size > 200 ? 9 : 7;

  @override
  Widget build(BuildContext context) {
    final fade = tvFade(context);
    final side = size + gapFor(size) * 2;
    return IgnorePointer(
      child: AnimatedOpacity(
        opacity: shown ? 1 : 0,
        duration: fade.duration,
        curve: fade.curve,
        child: SizedBox.square(
          dimension: side,
          child: DecoratedBox(
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(
                round ? side / 2 : TvPicture.radiusFor(size) + gapFor(size) - 1,
              ),
              border: Border.all(
                color: TvInk.of(context).on,
                width: size > 200 ? 3.5 : 3,
              ),
            ),
          ),
        ),
      ),
    );
  }
}
