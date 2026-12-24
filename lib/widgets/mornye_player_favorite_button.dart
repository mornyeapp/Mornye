import 'package:audio_service/audio_service.dart';
import 'package:cupertino_ui/cupertino_ui.dart' show CupertinoIcons;
import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:mornye/l10n/l10n.dart';
import 'package:mornye/providers/library_collections_provider.dart';
import 'package:mornye/providers/music_player_provider.dart';
import 'package:mornye/theme/mornye_theme.dart';
import 'package:mornye/widgets/app_snack_bar.dart';
import 'package:mornye/widgets/expressive_icon_button.dart';
import 'package:mornye/widgets/mornye_playback_button.dart';
import 'package:mornye/widgets/motion/glyph_swap.dart';

/// Whether the player's [mediaItem] is a loved song.
bool watchPlayerItemLoved(WidgetRef ref, MediaItem mediaItem) {
  final track = ref.watch(playerCollectionTrackProvider(mediaItem)).value;
  return ref.watch(
    libraryCollectionsProvider.select(
      (state) => track != null && state.isLoved(track),
    ),
  );
}

/// Loves or unloves the player's [mediaItem], with a snack bar on failure.
Future<void> togglePlayerItemLoved(
  BuildContext context,
  WidgetRef ref,
  MediaItem mediaItem,
) async {
  try {
    final provider = playerCollectionTrackProvider(mediaItem);
    if (ref.read(provider).hasError) ref.invalidate(provider);
    final track = await ref.read(provider.future);
    if (!context.mounted) return;
    await ref.read(libraryCollectionsProvider.notifier).toggleLoved(track);
  } catch (error) {
    if (!context.mounted) return;
    showAppSnackBar(
      context,
      content: Text(context.l10n.snackbarError(context.friendlyError(error))),
    );
  }
}

class MornyePlayerFavoriteButton extends ConsumerStatefulWidget {
  const MornyePlayerFavoriteButton({
    super.key,
    required this.mediaItem,
    this.compact = false,
    this.color,
    this.iconSize,
    this.padding = const EdgeInsets.all(8),
  });

  final MediaItem mediaItem;
  final bool compact;
  final Color? color;
  final double? iconSize;
  final EdgeInsetsGeometry padding;

  @override
  ConsumerState<MornyePlayerFavoriteButton> createState() =>
      _MornyePlayerFavoriteButtonState();
}

class _MornyePlayerFavoriteButtonState
    extends ConsumerState<MornyePlayerFavoriteButton> {
  bool _saving = false;
  bool? _lastLoved;
  bool? _pendingUserLoved;
  int _externalStateVersion = 0;

  Future<void> _toggle() async {
    if (_saving) return;
    _pendingUserLoved = !(_lastLoved ?? false);
    setState(() => _saving = true);
    try {
      await togglePlayerItemLoved(context, ref, widget.mediaItem);
    } finally {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        _pendingUserLoved = null;
      });
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final loved = watchPlayerItemLoved(ref, widget.mediaItem);
    if (_lastLoved != null && _lastLoved != loved) {
      if (_pendingUserLoved == loved) {
        _pendingUserLoved = null;
      } else {
        // Skip GlyphSwap on initial async resolution and external updates.
        _externalStateVersion++;
      }
    }
    _lastLoved = loved;
    final tooltip = loved
        ? context.l10n.trackOptionRemoveFromLoved
        : context.l10n.trackOptionAddToLoved;
    final colorScheme = Theme.of(context).colorScheme;
    final iconSize = widget.iconSize ?? (widget.compact ? 28 : 24);
    return Semantics(
      toggled: loved,
      child: context.isMornye
          ? MornyePlaybackButton(
              icon: loved ? CupertinoIcons.star_fill : CupertinoIcons.star,
              tooltip: tooltip,
              color: widget.color ?? colorScheme.onSurface,
              iconSize: iconSize,
              padding: widget.padding,
              onPressed: _saving ? null : _toggle,
            )
          : ExpressiveIconButton(
              selected: loved,
              tooltip: tooltip,
              iconSize: iconSize,
              foregroundColor: loved
                  ? colorScheme.primary
                  : widget.color ?? colorScheme.onSurfaceVariant,
              icon: GlyphSwap(
                key: ValueKey(_externalStateVersion),
                value: loved,
                kind: loved ? GlyphSwapKind.love : GlyphSwapKind.settle,
                child: Icon(loved ? Icons.favorite : Icons.favorite_border),
              ),
              onPressed: _saving ? null : _toggle,
            ),
    );
  }
}
