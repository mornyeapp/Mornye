import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mornye/l10n/l10n.dart';
import 'package:mornye/models/track.dart';
import 'package:mornye/providers/extension_provider.dart';
import 'package:mornye/theme/mornye_icons.dart';
import 'package:mornye/theme/mornye_theme.dart';
import 'package:mornye/utils/desktop_platform.dart';
import 'package:mornye/widgets/app_bottom_sheet.dart';
import 'package:mornye/widgets/app_icon.dart';
import 'package:mornye/widgets/cross_extension_share_sheet.dart';
import 'package:mornye/widgets/desktop/desktop_plain_row.dart';
import 'package:mornye/widgets/desktop/desktop_sheet_controls.dart';
import 'package:mornye/widgets/settings_group.dart' show materialPhoneLayout;
import 'package:share_plus/share_plus.dart';

/// The text a song is shared as: its title, then its artist when it has one.
String songShareText(String title, String artist) {
  final name = title.trim();
  final by = artist.trim();
  return by.isEmpty ? name : '$name - $by';
}

/// The most songs a shared playlist lists, so the message stays sendable.
const playlistShareSongLimit = 200;

/// The text a playlist is shared as: its name, then its songs in order.
/// [more] words the line for the songs past [playlistShareSongLimit].
String playlistShareText(
  String name,
  List<Track> tracks, {
  required String Function(int count) more,
}) {
  final listed = tracks.take(playlistShareSongLimit).toList();
  return [
    name.trim(),
    '',
    for (final (index, track) in listed.indexed)
      '${index + 1}. ${songShareText(track.name, track.artistName)}',
    if (tracks.length > listed.length) more(tracks.length - listed.length),
  ].join('\n');
}

/// Shares a playlist as text out of [button]: a playlist has no link of
/// its own, and its songs are what the other person can look up.
Future<void> sharePlaylist(
  BuildContext button, {
  required String name,
  required List<Track> tracks,
}) => SharePlus.instance.share(
  ShareParams(
    text: playlistShareText(
      name,
      tracks,
      more: button.l10n.reorganizeLibraryMoreChanges,
    ),
    subject: name.trim(),
    sharePositionOrigin: shareOriginOf(button),
  ),
);

/// Share for a song: its name as text, or its link on one of the person's
/// services, which are searched for it when Share link is picked. An album
/// is shared the same way with [album] set.
Future<void> showSongShare(
  BuildContext context, {
  required String title,
  required String artist,
  bool album = false,
}) {
  final root = Navigator.of(context, rootNavigator: true).context;
  final text = songShareText(title, artist);
  return showAppBottomSheet<void>(
    context: context,
    useRootNavigator: true,
    // The same surface as the link list that may follow. A phone keeps the
    // sheet's own colour, on which its group of rows shows.
    backgroundColor: materialPhoneLayout(context)
        ? null
        : Theme.of(context).colorScheme.surfaceContainerHigh,
    title: context.l10n.trackMetadataShare,
    subtitle: text,
    builder: (sheetContext) {
      final desktop = sheetContext.isMornye && isDesktopPlatform;
      void shareName(BuildContext rowContext) {
        final origin = shareOriginOf(rowContext);
        Navigator.pop(sheetContext);
        SharePlus.instance.share(
          ShareParams(text: text, sharePositionOrigin: origin),
        );
      }

      void shareLink() {
        Navigator.pop(sheetContext);
        // The opener's own theme, as the player has, while it lasts.
        final host = context.mounted ? context : root;
        if (!host.mounted) return;
        CrossExtensionShareSheet.show(
          host,
          name: title.trim(),
          artists: artist.trim(),
          type: album ? 'album' : 'track',
          sourceExtensionId: '',
          share: true,
        );
      }

      final nameRow = Builder(
        builder: (rowContext) => desktop
            ? DesktopPlainRow(
                key: const ValueKey('song-share-name'),
                icon: mornyeIconFor(Icons.short_text_rounded),
                title: rowContext.l10n.shareSongName,
                onTap: () => shareName(rowContext),
              )
            : AppSheetOption(
                key: const ValueKey('song-share-name'),
                leading: const AppIcon(Icons.short_text_rounded),
                title: Text(rowContext.l10n.shareSongName),
                onTap: () => shareName(rowContext),
              ),
      );
      final linkRow = Consumer(
        builder: (rowContext, ref, _) {
          // Greyed with its reason while no service can look a song up.
          final canLookUp = ref.watch(
            extensionProvider.select(
              (state) =>
                  !state.isInitialized ||
                  state.extensions.any(
                    (ext) => ext.enabled && ext.hasMetadataProvider,
                  ),
            ),
          );
          final subtitle = !canLookUp
              ? rowContext.l10n.shareSongLinkNoServices
              : album
              ? rowContext.l10n.shareAlbumLinkSubtitle
              : rowContext.l10n.shareSongLinkSubtitle;
          if (desktop) {
            return Opacity(
              opacity: canLookUp ? 1 : 0.45,
              child: DesktopPlainRow(
                key: const ValueKey('song-share-link'),
                icon: mornyeIconFor(Icons.link_rounded),
                title: rowContext.l10n.shareSongLink,
                subtitle: subtitle,
                rule: false,
                onTap: canLookUp ? shareLink : null,
              ),
            );
          }
          return AppSheetOption(
            key: const ValueKey('song-share-link'),
            leading: const AppIcon(Icons.link_rounded),
            title: Text(rowContext.l10n.shareSongLink),
            subtitle: Text(subtitle),
            enabled: canLookUp,
            onTap: shareLink,
          );
        },
      );
      if (desktop) {
        return Padding(
          key: const ValueKey('song-share-desktop'),
          padding: const EdgeInsets.symmetric(horizontal: 24),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              nameRow,
              linkRow,
              DesktopSheetButtons(
                children: [
                  DesktopPushButton(
                    label: sheetContext.l10n.dialogCancel,
                    onPressed: () => Navigator.pop(sheetContext),
                  ),
                ],
              ),
            ],
          ),
        );
      }
      return Padding(
        padding: const EdgeInsets.only(bottom: 16),
        child: AppSheetOptions(children: [nameRow, linkRow]),
      );
    },
  );
}
