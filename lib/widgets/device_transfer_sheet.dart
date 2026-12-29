import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mornye/l10n/l10n.dart';
import 'package:mornye/models/track.dart';
import 'package:mornye/models/unified_library_item.dart';
import 'package:mornye/providers/collection_track_files_provider.dart';
import 'package:mornye/providers/playback_provider.dart';
import 'package:mornye/providers/settings_provider.dart';
import 'package:mornye/services/device_folder.dart';
import 'package:mornye/services/device_transfer.dart';
import 'package:mornye/services/platform_bridge.dart';
import 'package:mornye/services/playable_media.dart';
import 'package:mornye/utils/desktop_folders.dart';
import 'package:mornye/utils/desktop_platform.dart';
import 'package:mornye/utils/string_utils.dart';
import 'package:mornye/widgets/app_action_button.dart';
import 'package:mornye/widgets/app_bottom_sheet.dart';
import 'package:mornye/widgets/app_icon.dart';
import 'package:mornye/widgets/app_snack_bar.dart';
import 'package:mornye/widgets/app_switch.dart';
import 'package:mornye/widgets/batch_progress_dialog.dart';
import 'package:mornye/widgets/desktop/context_menu.dart';
import 'package:mornye/widgets/selection_action_button.dart';
import 'package:mornye/widgets/sheet_pages.dart';
import 'package:mornye/widgets/track_card.dart';

bool get deviceTransferSupported =>
    isDesktopPlatform || defaultTargetPlatform == TargetPlatform.android;

bool canTransferItems(List<UnifiedLibraryItem> items) =>
    deviceTransferSupported &&
    items.any((item) => transferablePath(item.filePath));

ContextMenuAction? deviceTransferAction(
  BuildContext context,
  List<UnifiedLibraryItem> items, {
  String? album,
  VoidCallback? onDone,
}) {
  if (!canTransferItems(items)) return null;
  final root = Navigator.of(context, rootNavigator: true).context;
  return ContextMenuAction(
    icon: Icons.usb_rounded,
    label: context.l10n.deviceTransfer,
    kind: MenuKind.send,
    hosted: true,
    onSelected: () async {
      onDone?.call();
      await showDeviceTransfer(
        root,
        items.map(playableFromLibrary).toList(),
        playlist: album == null ? null : (title: album, id: 'album:$album'),
      );
    },
  );
}

ContextMenuAction? collectionDeviceTransferAction(
  BuildContext context,
  WidgetRef ref,
  List<Track> tracks,
  TransferPlaylist playlist,
) {
  if (!deviceTransferSupported || tracks.isEmpty) return null;
  return ContextMenuAction(
    icon: Icons.usb_rounded,
    label: context.l10n.deviceTransfer,
    kind: MenuKind.send,
    hosted: true,
    onSelected: () async {
      if (!context.mounted) return;
      try {
        final media = await resolveCollectionTrackFiles(
          ref.read(playbackProvider.notifier),
          tracks,
        );
        if (!context.mounted) return;
        await showDeviceTransfer(
          context,
          media,
          missing: tracks.length - media.length,
          playlist: playlist,
        );
      } on Object {
        if (context.mounted) {
          showAppSnackBar(
            context,
            content: Text(context.l10n.deviceTransferError),
          );
        }
      }
    },
  );
}

SelectionActionButton? selectedTracksTransferButton(
  BuildContext context,
  WidgetRef ref,
  List<Track> tracks,
  VoidCallback onClose,
) {
  if (!deviceTransferSupported || tracks.isEmpty) return null;
  final files = ref
      .watch(collectionTrackFilesProvider(CollectionTrackFilesRequest(tracks)))
      .asData
      ?.value;
  if (files == null || !files.any((song) => transferablePath(song.source))) {
    return null;
  }
  return SelectionActionButton(
    id: SelectionActionId.transferToDevice,
    icon: Icons.usb_rounded,
    label: context.l10n.deviceTransfer,
    colorScheme: Theme.of(context).colorScheme,
    onPressed: () {
      final root = Navigator.of(context, rootNavigator: true).context;
      onClose();
      unawaited(
        showDeviceTransfer(root, files, missing: tracks.length - files.length),
      );
    },
  );
}

Future<DeviceFolder?> _pickFolder(String title) async {
  if (isDesktopPlatform) {
    final path = await pickDesktopDirectoryPath(dialogTitle: title);
    return path == null ? null : DeviceFolder(path, path);
  }
  final choice = await PlatformBridge.pickSafTree();
  final uri = choice?['tree_uri'] as String?;
  if (uri == null || uri.isEmpty) return null;
  return DeviceFolder(uri, choice?['display_name'] as String? ?? uri);
}

Future<void> showDeviceTransfer(
  BuildContext context,
  List<PlayableMedia> media, {
  TransferPlaylist? playlist,
  int missing = 0,
  Future<DeviceFolder?> Function(String) pickFolder = _pickFolder,
}) async {
  final root = Navigator.of(context, rootNavigator: true).context;
  final l10n = root.l10n;
  final songs = [
    for (final song in media)
      if (transferablePath(song.source)) song,
  ];
  if (songs.isEmpty) {
    showAppSnackBar(root, content: Text(l10n.deviceTransferEmpty));
    return;
  }
  final unavailable = missing + media.length - songs.length;
  final artistTagMode = ProviderScope.containerOf(
    root,
    listen: false,
  ).read(settingsProvider).artistTagMode;
  final message = await SheetFlow.run<String?>(root, (flow) async {
    final request = await flow
        .step<DeviceTransfer>(
          (_) => AppScrollableSheet(
            keyboardInside: true,
            builder: (_, controller) => AppBottomSheet(
              title: l10n.deviceTransfer,
              subtitle: [
                l10n.tracksCount(songs.length),
                if (unavailable > 0)
                  l10n.deviceTransferUnavailable(unavailable),
              ].join(' • '),
              child: _TransferOptions(
                controller: controller,
                pickFolder: pickFolder,
                artistTagMode: artistTagMode,
                playlist: unavailable == 0 ? playlist : null,
              ),
            ),
          ),
        )
        .ask();
    if (request == null || !root.mounted) return null;
    return _transfer(flow, root, request, songs, unavailable);
  });
  if (message != null && root.mounted) {
    showAppSnackBar(root, content: Text(message));
  }
}

/// Copies the songs and returns what to say once the sheet is gone, null when
/// the sheet itself has said it.
Future<String?> _transfer(
  SheetFlow flow,
  BuildContext root,
  DeviceTransfer request,
  List<PlayableMedia> songs,
  int unavailable,
) async {
  final l10n = root.l10n;
  var told = false;
  try {
    final message = await BatchProgressDialog.run<String>(
      context: root,
      flow: flow,
      title: l10n.deviceTransfer,
      total: songs.length,
      icon: Icons.usb_rounded,
      canMinimize: true,
      single: songs.length == 1,
      onTold: () => told = true,
      action: (work) async {
        final result = await request.run(
          songs,
          cancelled: () => work.cancelled,
          progress: (index, title) =>
              work.update(current: index, detail: title),
        );
        work.failed =
            result.failed > 0 && result.copied == 0 && result.skipped == 0;
        work.incomplete =
            result.failed > 0 ||
            result.playlistFailed ||
            result.artworkFailed > 0;
        return work.summary = [
          if (result.cancelled) l10n.deviceTransferStopped,
          l10n.deviceTransferResult(
            result.copied,
            result.skipped,
            result.failed,
          ),
          if (unavailable > 0) l10n.deviceTransferUnavailable(unavailable),
          ?result.playlist,
          if (result.playlistFailed) l10n.deviceTransferListFailed,
          if (result.artworkFailed > 0) l10n.deviceTransferArtFailed,
        ].join('\n');
      },
    );
    return told ? null : message;
  } on Object {
    return l10n.deviceTransferError;
  }
}

class _TransferOptions extends StatefulWidget {
  const _TransferOptions({
    required this.controller,
    required this.pickFolder,
    required this.playlist,
    required this.artistTagMode,
  });

  final ScrollController controller;
  final Future<DeviceFolder?> Function(String) pickFolder;
  final TransferPlaylist? playlist;
  final String artistTagMode;

  @override
  State<_TransferOptions> createState() => _TransferOptionsState();
}

class _TransferOptionsState extends State<_TransferOptions> {
  DeviceFolder? _folder;
  int? _available;
  bool _picking = false;
  String? _error;
  DevicePreset _preset = DevicePreset.rockbox;
  bool _savePlaylist = true;
  DeviceFormat _format = DeviceFormat.original;

  Future<void> _choose() async {
    if (_picking) return;
    setState(() {
      _picking = true;
      _error = null;
    });
    try {
      final folder = await widget.pickFolder(context.l10n.deviceTransferPick);
      if (folder == null || !mounted) return;
      if (folder.isFirmwareFolder) {
        setState(() {
          _folder = null;
          _error = context.l10n.deviceTransferFirmware;
        });
        return;
      }
      final space = await folder.freeBytes();
      if (!mounted) return;
      setState(() {
        _folder = folder;
        _available = space;
      });
    } on Object {
      if (mounted) setState(() => _error = context.l10n.deviceTransferError);
    } finally {
      if (mounted) setState(() => _picking = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final folder = _folder;
    final colors = Theme.of(context).colorScheme;
    final formats = {
      DeviceFormat.original: l10n.deviceTransferOriginal,
      DeviceFormat.mp3: 'MP3 · 320 kbps',
      DeviceFormat.aac: 'AAC · 256 kbps',
      DeviceFormat.flac: 'FLAC',
    };
    final players = {
      DevicePreset.rockbox: ('Rockbox', l10n.deviceTransferRockbox),
      DevicePreset.walkman: (
        'Sony Walkman NW-A306',
        l10n.deviceTransferWalkman,
      ),
      DevicePreset.fiio: ('FiiO X5 II', l10n.deviceTransferFiio),
      DevicePreset.other: (
        l10n.deviceTransferOther,
        l10n.deviceTransferGeneric,
      ),
    };
    final (player, description) = players[_preset]!;
    final includePlaylist = widget.playlist != null && _savePlaylist;
    final available = _available;
    return SingleChildScrollView(
      controller: widget.controller,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        mainAxisSize: MainAxisSize.min,
        children: [
          AppSheetOptions(
            children: [
              AppSheetOption(
                leading: const AppIcon.adaptive(Icons.folder_open_outlined),
                title: Text(
                  folder?.label ?? l10n.deviceTransferPick,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                ),
                subtitle: _error != null
                    ? Text(_error!, style: TextStyle(color: colors.error))
                    : folder == null
                    ? null
                    : Text(
                        available == null
                            ? l10n.deviceTransferSpaceUnknown
                            : l10n.deviceTransferSpace(formatBytes(available)),
                      ),
                trailing: const RowChevron(size: 24),
                enabled: !_picking,
                onTap: _choose,
              ),
              AppSheetOption(
                leading: const AppIcon.adaptive(Icons.usb_rounded),
                title: Text(l10n.deviceTransferPreset),
                subtitle: Text(player),
                trailing: const RowChevron(size: 24),
                onTap: () => showAppChoiceSheet<DevicePreset>(
                  context: context,
                  title: l10n.deviceTransferPreset,
                  selected: _preset,
                  choices: [
                    for (final MapEntry(key: preset, value: (name, hint))
                        in players.entries)
                      AppChoice(
                        preset,
                        preset == DevicePreset.other
                            ? Icons.usb_rounded
                            : Icons.music_note_outlined,
                        name,
                        subtitle: hint,
                      ),
                  ],
                  onSelected: (value) => setState(() => _preset = value),
                ),
              ),
              AppSheetOption(
                leading: const AppIcon.adaptive(Icons.audio_file_outlined),
                title: Text(l10n.deviceTransferFormat),
                subtitle: Text(formats[_format]!),
                trailing: const RowChevron(size: 24),
                onTap: () => showAppChoiceSheet<DeviceFormat>(
                  context: context,
                  title: l10n.deviceTransferFormat,
                  selected: _format,
                  choices: [
                    for (final option in formats.entries)
                      AppChoice(
                        option.key,
                        Icons.audio_file_outlined,
                        option.value,
                      ),
                  ],
                  onSelected: (value) => setState(() => _format = value),
                ),
              ),
              if (widget.playlist case final list?)
                AppSheetOption(
                  leading: const AppIcon.adaptive(Icons.queue_music),
                  title: Text(
                    l10n.deviceTransferPlaylist(
                      _preset.playlistExtension.toUpperCase(),
                    ),
                  ),
                  subtitle: Text(
                    list.title,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                  ),
                  trailing: AppSwitch(
                    value: _savePlaylist,
                    onChanged: (value) => setState(() => _savePlaylist = value),
                  ),
                  onTap: () => setState(() => _savePlaylist = !_savePlaylist),
                ),
            ],
          ),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
            child: Text(
              [
                l10n.deviceTransferLayout,
                if (_preset == DevicePreset.rockbox || includePlaylist)
                  description,
                if (includePlaylist) l10n.deviceTransferRefresh,
              ].join('\n'),
              style: Theme.of(
                context,
              ).textTheme.bodySmall?.copyWith(color: colors.onSurfaceVariant),
            ),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
            child: AppActionButton(
              icon: const AppIcon.adaptive(Icons.usb_rounded),
              label: Text(l10n.deviceTransferStart),
              onPressed: folder == null || _picking || _error != null
                  ? null
                  : () {
                      SheetFlow.answer(
                        context,
                        DeviceTransfer(
                          folder: folder,
                          preset: _preset,
                          format: _format,
                          artistTagMode: widget.artistTagMode,
                          playlist: _savePlaylist ? widget.playlist : null,
                        ),
                      );
                    },
            ),
          ),
        ],
      ),
    );
  }
}
