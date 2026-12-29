import 'package:audio_service/audio_service.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mornye/controllers/player_metadata_controller.dart';
import 'package:mornye/utils/string_utils.dart';
import 'package:mornye/widgets/audio_quality_badges.dart';

/// File metadata can arrive after playback starts without rebuilding the layout.
/// An explicit mark that only the file knows grows in beside the title.
class PlayerMetadataTitle extends StatefulWidget {
  const PlayerMetadataTitle({
    super.key,
    required this.mediaItem,
    required this.metadata,
    this.style,
    this.textAlign,
    this.maxLines,
  });

  final MediaItem mediaItem;
  final PlayerMetadataController metadata;
  final TextStyle? style;
  final TextAlign? textAlign;
  final int? maxLines;

  @override
  State<PlayerMetadataTitle> createState() => _PlayerMetadataTitleState();
}

class _PlayerMetadataTitleState extends State<PlayerMetadataTitle> {
  /// What the file said. The title of the song before keeps it while it
  /// leaves, when [PlayerMetadataTitle.metadata] is already about the next.
  bool? _read;

  /// Whether the title already stood without its mark.
  bool _stoodPlain = false;

  @override
  void didUpdateWidget(PlayerMetadataTitle oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.mediaItem.id != widget.mediaItem.id) {
      _read = null;
      _stoodPlain = false;
    }
  }

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: widget.metadata,
    builder: (context, _) {
      final mediaItem = widget.mediaItem;
      final metadata = widget.metadata;
      final source = mediaItem.extras?['source']?.toString();
      final loaded = source == metadata.source ? metadata.metadata : null;
      if (loaded != null) _read = parseExplicitFlag(loaded['explicit']);
      final explicit =
          _read ?? parseExplicitFlag(mediaItem.extras?['explicit']) ?? false;
      if (!explicit) _stoodPlain = true;
      return ExplicitTrackTitle(
        title: mediaItem.title,
        explicit: explicit,
        badgeGrows: _stoodPlain,
        style: widget.style,
        textAlign: widget.textAlign,
        maxLines: widget.maxLines,
        overflow: TextOverflow.ellipsis,
      );
    },
  );
}
