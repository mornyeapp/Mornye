import 'package:audio_service/audio_service.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:mornye/l10n/l10n.dart';
import 'package:mornye/providers/library_collections_provider.dart';
import 'package:mornye/providers/music_player_provider.dart';
import 'package:mornye/theme/mornye_theme.dart';
import 'package:mornye/widgets/app_snack_bar.dart';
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
  bool _animateSwap = false;

  @override
  void didUpdateWidget(MornyePlayerFavoriteButton oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.mediaItem.id != widget.mediaItem.id) {
      _animateSwap = false;
    }
  }

  Future<void> _toggle() async {
    if (_saving) return;
    setState(() {
      _saving = true;
      _animateSwap = true;
    });
    try {
      await togglePlayerItemLoved(context, ref, widget.mediaItem);
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final loved = watchPlayerItemLoved(ref, widget.mediaItem);
    final colorScheme = Theme.of(context).colorScheme;
    final tooltip = loved
        ? context.l10n.trackOptionRemoveFromLoved
        : context.l10n.trackOptionAddToLoved;
    final iconData = loved ? Icons.favorite : Icons.favorite_border;
    final iconSize = widget.iconSize ?? (widget.compact ? 28 : 24);
    if (!context.isMornye) {
      return Semantics(
        toggled: loved,
        child: IconButton(
          tooltip: tooltip,
          onPressed: _saving ? null : _toggle,
          padding: widget.padding,
          iconSize: iconSize,
          style: IconButton.styleFrom(
            minimumSize: const Size.square(48),
          ),
          color:
              widget.color ??
              (loved ? colorScheme.primary : colorScheme.onSurfaceVariant),
          icon: GlyphSwap(
            key: ValueKey(widget.mediaItem.id),
            value: _animateSwap ? loved : null,
            kind: loved ? GlyphSwapKind.love : GlyphSwapKind.settle,
            child: Icon(iconData, key: ValueKey(loved)),
          ),
        ),
      );
    }
    return Semantics(
      toggled: loved,
      child: MornyePlaybackButton(
        icon: iconData,
        tooltip: tooltip,
        color: widget.color ?? colorScheme.onSurface,
        iconSize: iconSize,
        padding: widget.padding,
        animateSwap: _animateSwap,
        onPressed: _saving ? null : _toggle,
      ),
    );
  }
}
