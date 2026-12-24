import 'package:audio_service/audio_service.dart' show MediaItem;
import 'package:material_ui/material_ui.dart';
import 'package:mornye/l10n/l10n.dart';
import 'package:mornye/providers/music_player_provider.dart';
import 'package:mornye/widgets/app_snack_bar.dart';

/// Empties Up Next of [upcoming], every song after the current one, and
/// offers to put them back. Another device's songs cannot be put back.
void clearUpNext(
  BuildContext context,
  MusicPlayerController controller,
  List<MediaItem> upcoming,
) {
  final undo = controller.clearUpcoming(upcoming);
  showAppSnackBar(
    context,
    content: Text(context.l10n.queueCleared),
    duration: const Duration(seconds: 6),
    action: undo == null
        ? null
        : SnackBarAction(label: context.l10n.queueUndo, onPressed: undo),
  );
}

/// Plays the queue that something else played over, and says so when none of
/// its songs is left.
Future<void> goToPreviousQueue(
  BuildContext context,
  MusicPlayerController controller,
) async {
  final found = await controller.previousQueue();
  if (found || !context.mounted) return;
  showAppSnackBar(context, content: Text(context.l10n.queuePreviousGone));
}
