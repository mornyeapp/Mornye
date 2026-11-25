import 'dart:async';

import 'package:audio_service/audio_service.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:mornye/providers/music_player_provider.dart';
import 'package:mornye/providers/player_artwork_video_provider.dart';
import 'package:mornye/providers/player_motion_artwork_provider.dart';
import 'package:mornye/providers/runtime_profile_provider.dart';
import 'package:mornye/providers/settings_provider.dart';
import 'package:mornye/services/media_kind.dart';
import 'package:mornye/widgets/cached_cover_image.dart';

/// Readies the next song's cover while the full player shows the current
/// one: its picture at the player's size and, where the player shows them,
/// its animated cover. A change of song then finds both prepared.
class PlayerNextArtworkPrewarmer extends ConsumerStatefulWidget {
  const PlayerNextArtworkPrewarmer({
    super.key,
    this.coverWidth,
    this.motion = false,
  });

  /// The width the player decodes its cover at, or null to leave it alone.
  final int? coverWidth;

  /// Whether this player shows animated covers.
  final bool motion;

  /// How long a song is next before its cover is prepared, so the work
  /// never lands on the change of song that made it next.
  static const settle = Duration(milliseconds: 1500);

  @override
  ConsumerState<PlayerNextArtworkPrewarmer> createState() =>
      _PlayerNextArtworkPrewarmerState();
}

class _PlayerNextArtworkPrewarmerState
    extends ConsumerState<PlayerNextArtworkPrewarmer> {
  ProviderSubscription<MediaItem?>? _next;
  Timer? _timer;

  /// The song whose animated cover is held. It stays held through the
  /// change that makes it current, until the player has taken it over.
  MediaItem? _held;

  /// The video that did not prepare ahead of its song.
  String? _failed;

  @override
  void initState() {
    super.initState();
    _next = ref.listenManual<MediaItem?>(nextQueueItemProvider, (
      previous,
      next,
    ) {
      if (previous?.id != next?.id || previous?.artUri != next?.artUri) {
        _schedule(next);
      }
    });
    _schedule(ref.read(nextQueueItemProvider));
  }

  void _schedule(MediaItem? next) {
    _timer?.cancel();
    if (next == null && _held == null) return;
    _timer = Timer(PlayerNextArtworkPrewarmer.settle, () {
      if (!mounted) return;
      _warmCover(next);
      setState(() => _held = next);
    });
  }

  void _warmCover(MediaItem? next) {
    final width = widget.coverWidth;
    if (next == null || width == null) return;
    final cover = coverImageProvider(
      next.artUri?.toString(),
      cacheWidth: width,
    );
    if (cover == null) return;
    // A failed warm-up leaves the cover to the artwork widget, as before.
    unawaited(precacheImage(cover, context, onError: (_, _) {}));
  }

  @override
  void dispose() {
    _timer?.cancel();
    _next?.close();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final next = _held;
    // The mini player prepares the current song's video under the same
    // conditions; a second decoder is kept to the devices that get that one.
    if (next == null ||
        !widget.motion ||
        !mediaKindOf(next).isSong ||
        !ref.watch(mornyeLiquidGlassProvider) ||
        !ref.watch(settingsProvider.select((s) => s.motionArtworkEnabled)) ||
        MediaQuery.disableAnimationsOf(context)) {
      return const SizedBox.shrink();
    }
    final artwork = ref
        .watch(
          songMotionArtworkProvider((
            album: next.album ?? '',
            artist: next.artist ?? '',
            source: next.extras?['source']?.toString() ?? '',
          )),
        )
        .value;
    if (artwork != null && artwork.source != _failed) {
      // A video that fails beside the playing one is let go, so the player
      // prepares it again once it is the only one.
      if (ref.watch(playerArtworkVideoProvider(artwork.source)).hasError) {
        final source = artwork.source;
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (mounted) setState(() => _failed = source);
        });
      }
    }
    return const SizedBox.shrink();
  }
}
