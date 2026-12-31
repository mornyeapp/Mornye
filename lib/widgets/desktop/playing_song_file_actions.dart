import 'dart:io';

import 'package:audio_service/audio_service.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mornye/controllers/confirm_and_delete_tracks.dart'
    show trackDeletionResultMessage;
import 'package:mornye/l10n/l10n.dart';
import 'package:mornye/providers/deleted_library_files.dart';
import 'package:mornye/providers/music_player_provider.dart';
import 'package:mornye/providers/song_leftovers_provider.dart';
import 'package:mornye/services/downloaded_embedded_cover_resolver.dart';
import 'package:mornye/services/media_kind.dart';
import 'package:mornye/utils/file_access.dart';
import 'package:mornye/utils/logger.dart';
import 'package:mornye/widgets/app_alert_dialog.dart';
import 'package:mornye/widgets/app_snack_bar.dart';
import 'package:mornye/widgets/cross_extension_share_sheet.dart'
    show shareOriginOf;
import 'package:mornye/widgets/song_share_sheet.dart' show songShareText;
import 'package:path/path.dart' as p;
import 'package:share_plus/share_plus.dart' show ShareParams, SharePlus, XFile;

final _log = AppLogger('PlayerFileActions');

/// The audio file of the playing [item] when it is a plain file on this
/// computer. Null for a stream, a network or Link source, a CUE track, which
/// is a part of a file, and a file that is gone.
String? playingSongFile(MediaItem item) {
  if (!mediaKindOf(item).isSong) return null;
  final path = DownloadedEmbeddedCoverResolver.cleanFilePath(
    item.extras?['source']?.toString(),
  );
  if (path.isEmpty || !p.isAbsolute(path) || isCueVirtualPath(path)) {
    return null;
  }
  return File(path).existsSync() ? path : null;
}

/// The local file path or Android SAF content URI of the playing [item] when
/// it can be deleted from this device. Null for streams, network or Link
/// sources, CUE virtual tracks, and missing files.
String? playingDeletableSongSource(MediaItem item) {
  if (!mediaKindOf(item).isSong) return null;
  final source = item.extras?['source']?.toString().trim() ?? '';
  if (source.isEmpty || isCueVirtualPath(source)) return null;
  if (isContentUri(source)) return source;
  return playingSongFile(item);
}

/// Whether the system share sheet takes files: Linux's takes text only.
bool get playerFileShareSupported =>
    defaultTargetPlatform != TargetPlatform.linux;

/// Shares the file at [path] as the song [item], from the share sheet
/// anchored at [button].
Future<void> sharePlayingSongFile(
  BuildContext button,
  MediaItem item,
  String path,
) async {
  final origin = shareOriginOf(button);
  final failed = button.l10n.trackShareFailed;
  try {
    await SharePlus.instance.share(
      ShareParams(
        files: [XFile(path)],
        text: songShareText(item.title, item.artist ?? ''),
        sharePositionOrigin: origin,
      ),
    );
  } catch (error) {
    _log.w('Could not share a song file: $error');
    if (button.mounted) showAppSnackBar(button, content: Text(failed));
  }
}

/// Moves playback off a song, deletes its file at [path], then drops what the
/// Library keeps of it. The Library keeps its entries when the file stays.
/// Returns whether the file went.
Future<bool> deleteSongFile(
  String path, {
  required Future<void> Function() leave,
  required Future<bool> Function(String path) delete,
  required Future<void> Function(String path) forget,
}) async {
  // An open file cannot be deleted on Windows.
  await leave();
  if (!await delete(path)) return false;
  await forget(path);
  return true;
}

/// Asks, then deletes the file of the playing [item] at [path] and moves on
/// to the next song, or stops when none follows.
Future<void> deletePlayingSong(
  BuildContext context,
  MediaItem item,
  String path,
) async {
  final l10n = context.l10n;
  final container = ProviderScope.containerOf(context, listen: false);
  final confirmed = await showAppConfirmDialog(
    context,
    title: l10n.dialogDeleteSelectedTitle,
    message: l10n.dialogDeleteSelectedMessage(1),
    confirmLabel: l10n.dialogDelete,
    destructive: true,
    cancelIsDefault: true,
    confirmStyle: FilledButton.styleFrom(
      backgroundColor: Theme.of(context).colorScheme.error,
    ),
  );
  if (!confirmed) return;
  final deleted = await deleteSongFile(
    path,
    leave: () => _leaveSong(container, item),
    delete: container.read(songLeftoversProvider).delete,
    forget: (path) => removeDeletedLibraryFileEntries(container, {path}),
  );
  if (deleted) _dropFromQueue(container, item);
  if (!context.mounted) return;
  showAppSnackBar(
    context,
    content: Text(
      trackDeletionResultMessage(l10n, deleted: deleted ? 1 : 0, requested: 1),
    ),
  );
}

Future<void> _leaveSong(ProviderContainer container, MediaItem item) async {
  if (container.read(currentMediaItemProvider).value?.id != item.id) return;
  final player = container.read(musicPlayerControllerProvider);
  final queue = container.read(playQueueProvider).value ?? const <MediaItem>[];
  final hasNext = container.read(currentQueueIndexProvider) + 1 < queue.length;
  await (hasNext ? player.next() : player.endPlayback());
}

/// Removes every queued copy of the deleted song; the current entry stays.
void _dropFromQueue(ProviderContainer container, MediaItem item) {
  final source = item.extras?['source']?.toString();
  if (source == null) return;
  final queue = container.read(playQueueProvider).value ?? const <MediaItem>[];
  final gone = [
    for (final entry in queue)
      if (entry.extras?['source']?.toString() == source) entry,
  ];
  if (gone.isEmpty) return;
  container.read(musicPlayerControllerProvider).removeQueuedItems(gone);
}
