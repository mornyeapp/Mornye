import 'dart:async';

import 'package:material_ui/material_ui.dart';
import 'package:mornye/l10n/l10n.dart';
import 'package:mornye/models/recognized_song.dart';
import 'package:mornye/widgets/desktop/context_menu.dart';
import 'package:mornye/widgets/expressive_actions.dart';
import 'package:mornye/widgets/track_collection_quick_actions.dart'
    show copyTrackText;

/// The menu of an identified [song]. What is null cannot be done with it.
void showDeskSongMenu(
  BuildContext context, {
  required RecognizedSong song,
  required Offset at,
  ExpressiveAction? play,
  ExpressiveAction? search,
  ExpressiveAction? shazam,
  VoidCallback? onAddToPlaylist,
}) {
  final l10n = context.l10n;
  ContextMenuAction item(ExpressiveAction action, [MenuKind? kind]) =>
      ContextMenuAction(
        icon: action.icon,
        label: action.label,
        kind: kind,
        onSelected: action.onTap,
      );
  unawaited(
    showContextMenu(
      context,
      position: at,
      subject: MenuSubject(
        title: song.title,
        subtitle: song.artist,
        art: song.coverUrl,
        icon: Icons.music_note,
      ),
      groups: [
        [
          if (play != null) item(play, MenuKind.play),
          if (search != null) item(search),
          if (onAddToPlaylist != null)
            ContextMenuAction(
              icon: Icons.playlist_add,
              label: l10n.collectionAddToPlaylist,
              kind: MenuKind.addToPlaylist,
              onSelected: onAddToPlaylist,
            ),
        ],
        [
          ContextMenuAction(
            icon: Icons.copy,
            label: l10n.trackOptionCopyTrackName,
            kind: MenuKind.copy,
            onSelected: () => copyTrackText(context, song.title),
          ),
          if (shazam != null) item(shazam, MenuKind.website),
        ],
      ],
    ),
  );
}
