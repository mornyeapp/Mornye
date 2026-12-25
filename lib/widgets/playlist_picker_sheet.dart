import 'dart:io';

import 'package:cupertino_ui/cupertino_ui.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:mornye/l10n/l10n.dart';
import 'package:mornye/models/track.dart';
import 'package:mornye/providers/library_collections_provider.dart';
import 'package:mornye/providers/local_library_provider.dart';
import 'package:mornye/theme/app_tokens.dart';
import 'package:mornye/theme/mornye_theme.dart';
import 'package:mornye/utils/desktop_platform.dart';
import 'package:mornye/utils/logger.dart';
import 'package:mornye/widgets/desktop/desktop_page_controls.dart';
import 'package:mornye/widgets/desktop/desktop_sheet_controls.dart';
import 'package:mornye/widgets/app_action_button.dart';
import 'package:mornye/widgets/app_alert_dialog.dart';
import 'package:mornye/widgets/app_text_field.dart';
import 'package:mornye/widgets/app_bottom_sheet.dart';
import 'package:mornye/widgets/app_snack_bar.dart';
import 'package:mornye/widgets/settings_group.dart';
import 'package:mornye/widgets/sheet_pages.dart';
import 'package:mornye/widgets/app_loading_indicator.dart';
import 'package:mornye/widgets/expressive_button.dart';
import 'package:mornye/widgets/cached_cover_image.dart';
import 'package:mornye/widgets/mornye_chrome.dart';

final _log = AppLogger('PlaylistPicker');

/// "Artist - Album": the name a playlist made from a whole album starts
/// with, which the listener can still change. The album alone when it has
/// no artist; null, so the field stays empty, when it has no name.
String? albumPlaylistName({required String album, String? artist}) {
  final name = album.trim();
  if (name.isEmpty) return null;
  final by = artist?.trim() ?? '';
  return by.isEmpty ? name : '$by - $name';
}

Future<void> showAddTrackToPlaylistSheet(
  BuildContext context,
  WidgetRef ref,
  Track track,
) async {
  return showAddTracksToPlaylistSheet(context, ref, [track]);
}

Future<void> showAddTracksToPlaylistSheet(
  BuildContext context,
  WidgetRef ref,
  List<Track> tracks, {
  String? playlistNamePrefill,
  bool preserveOccurrences = false,
}) async {
  if (tracks.isEmpty) return;

  if (!context.mounted) return;

  await showAppModalBottomSheet<void>(
    context: context,
    useRootNavigator: true,
    // The refreshed Material sheet draws the shared handle with its title.
    showDragHandle: !context.isMornye && !materialRefreshedLayout(context),
    isScrollControlled: true,
    // The picker keeps its lighter glass tint.
    mornyeGlass: false,
    builder: (sheetContext) {
      final content = _PlaylistPickerSheetContent(
        tracks: tracks,
        playlistNamePrefill: playlistNamePrefill,
        preserveOccurrences: preserveOccurrences,
      );
      if (!sheetContext.isMornye) return content;
      return isDesktopPlatform
          ? MornyeGlassPanel.desktopPanel(child: content)
          : MornyeGlassPanel(
              tintOpacity: 0.78,
              refracts: false,
              child: content,
            );
    },
  );
}

class _PlaylistPickerSheetContent extends ConsumerStatefulWidget {
  final List<Track> tracks;
  final String? playlistNamePrefill;
  final bool preserveOccurrences;

  const _PlaylistPickerSheetContent({
    required this.tracks,
    this.playlistNamePrefill,
    required this.preserveOccurrences,
  });

  @override
  ConsumerState<_PlaylistPickerSheetContent> createState() =>
      _PlaylistPickerSheetContentState();
}

class _PlaylistPickerSheetContentState
    extends ConsumerState<_PlaylistPickerSheetContent> {
  late final PlaylistPickerSummaryRequest _summaryRequest;
  final Set<String> _selectedPlaylistIds = {};
  final Set<String> _committedPlaylistIds = {};
  bool _isSubmitting = false;

  /// Why the last write failed. It shows in the sheet, as a page snackbar
  /// would be painted behind it.
  String? _notice;

  @override
  void initState() {
    super.initState();
    _summaryRequest = PlaylistPickerSummaryRequest.fromTracks(
      widget.tracks,
      preserveOccurrences: widget.preserveOccurrences,
    );
  }

  Future<void> _handleDone(List<PlaylistPickerSummary> playlists) async {
    if (_isSubmitting) return;
    setState(() {
      _isSubmitting = true;
      _notice = null;
    });
    final notifier = ref.read(libraryCollectionsProvider.notifier);
    final effectiveDisabledIds = <String>{
      ..._committedPlaylistIds,
      for (final playlist in playlists)
        if (playlist.containsAllRequestedTracks) playlist.id,
    };
    final idsToAdd = _selectedPlaylistIds.difference(effectiveDisabledIds);
    final playlistNamesById = {
      for (final playlist in playlists) playlist.id: playlist.name,
    };
    final addedNames = <String>[];

    try {
      for (final playlistId in idsToAdd) {
        await notifier.addTracksToPlaylist(
          playlistId,
          widget.tracks,
          preserveOccurrences: widget.preserveOccurrences,
        );
        _committedPlaylistIds.add(playlistId);
        final playlistName = playlistNamesById[playlistId];
        if (playlistName != null && playlistName.isNotEmpty) {
          addedNames.add(playlistName);
        }
      }
    } catch (error, stack) {
      _log.e('Failed to add tracks to selected playlists', error, stack);
      if (!mounted) return;
      setState(() {
        _isSubmitting = false;
        _notice = context.friendlyError(error);
      });
      return;
    }

    if (!mounted) return;
    Navigator.of(context).pop();

    if (addedNames.isNotEmpty) {
      final name = addedNames.length == 1
          ? addedNames.first
          : addedNames.join(', ');
      showAppSnackBar(
        context,
        content: Text(context.l10n.collectionAddedToPlaylist(name)),
      );
    }
  }

  void _toggle(String playlistId) {
    if (_isSubmitting) return;
    setState(() {
      if (!_selectedPlaylistIds.remove(playlistId)) {
        _selectedPlaylistIds.add(playlistId);
      }
    });
  }

  Future<void> _createPlaylist() async {
    if (_isSubmitting) return;
    final notifier = ref.read(libraryCollectionsProvider.notifier);
    final name = await promptPlaylistName(
      context,
      title: context.l10n.collectionCreatePlaylist,
      confirmLabel: context.l10n.actionCreate,
      initialName: widget.playlistNamePrefill,
      textInputAction: TextInputAction.done,
      isDefault: true,
    );
    if (name == null || name.trim().isEmpty || !mounted) {
      return;
    }
    setState(() {
      _isSubmitting = true;
      _notice = null;
    });
    final String playlistId;
    try {
      playlistId = await notifier.createPlaylist(name.trim());
      await notifier.addTracksToPlaylist(
        playlistId,
        widget.tracks,
        preserveOccurrences: widget.preserveOccurrences,
      );
    } catch (error, stack) {
      _log.e('Failed to create playlist from picker', error, stack);
      if (!mounted) return;
      setState(() {
        _isSubmitting = false;
        _notice = context.friendlyError(error);
      });
      return;
    }
    if (!mounted) return;
    setState(() {
      _isSubmitting = false;
      _committedPlaylistIds.add(playlistId);
      _selectedPlaylistIds.remove(playlistId);
    });
    if (!mounted) return;
    showAppSnackBar(
      context,
      content: Text(context.l10n.collectionAddedToPlaylist(name.trim())),
    );
  }

  @override
  Widget build(BuildContext context) {
    final playlistSummariesValue = ref.watch(
      libraryPlaylistPickerSummariesProvider(_summaryRequest),
    );

    final String subtitle;
    if (widget.tracks.length == 1) {
      final track = widget.tracks.first;
      subtitle = '${track.name} • ${track.artistName}';
    } else {
      subtitle = context.l10n.tracksCount(widget.tracks.length);
    }

    final resolvedPlaylists = playlistSummariesValue.asData?.value ?? const [];
    final effectiveDisabledIds = <String>{
      ..._committedPlaylistIds,
      for (final playlist in resolvedPlaylists)
        if (playlist.containsAllRequestedTracks) playlist.id,
    };
    final idsToAdd = _selectedPlaylistIds.difference(effectiveDisabledIds);
    final hasNewSelections = idsToAdd.isNotEmpty;

    void onDone() {
      if (_isSubmitting) return;
      if (hasNewSelections) {
        _handleDone(resolvedPlaylists);
      } else {
        setState(() => _isSubmitting = true);
        Navigator.of(context).pop();
      }
    }

    if (context.isMornye && isDesktopPlatform) {
      return _buildDesktop(
        context,
        subtitle: subtitle,
        summaries: playlistSummariesValue,
        disabledIds: effectiveDisabledIds,
        onDone: onDone,
      );
    }

    final refreshed = materialRefreshedLayout(context);
    final tokens = context.tokens;
    return SafeArea(
      top: false,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (SheetPageScope.innerOf(context) != null) ...[
            const AppSheetHandle(),
            SheetPageHeader(
              title: context.l10n.collectionAddToPlaylist,
              subtitle: subtitle,
            ),
          ] else if (refreshed) ...[
            // The title block of the shared sheets.
            const AppSheetHandle(),
            Padding(
              padding: EdgeInsets.fromLTRB(
                tokens.gapXl,
                tokens.gapLg,
                tokens.gapXl,
                tokens.gapXs,
              ),
              child: SizedBox(
                width: double.infinity,
                child: Text(
                  context.l10n.collectionAddToPlaylist,
                  style: Theme.of(context).textTheme.titleLarge,
                ),
              ),
            ),
            Padding(
              padding: EdgeInsets.fromLTRB(
                tokens.gapXl,
                0,
                tokens.gapXl,
                tokens.gapMd,
              ),
              child: SizedBox(
                width: double.infinity,
                child: Text(
                  subtitle,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                    color: Theme.of(context).colorScheme.onSurfaceVariant,
                  ),
                ),
              ),
            ),
          ] else if (context.isMornye) ...[
            const AppSheetHandle(),
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 16, 20, 20),
              child: SizedBox(
                width: double.infinity,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      context.l10n.collectionAddToPlaylist,
                      style: Theme.of(context).textTheme.titleLarge,
                    ),
                    const SizedBox(height: 6),
                    Text(
                      subtitle,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                        color: Theme.of(context).colorScheme.onSurfaceVariant,
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ] else
            ListTile(
              leading: const Icon(Icons.playlist_add),
              title: Text(context.l10n.collectionAddToPlaylist),
              subtitle: Text(subtitle),
            ),
          if (context.isMornye) const Divider(height: 1),
          ConnectedGroupRow(
            index: 0,
            count: 1,
            child: _PlaylistPickerRow(
              leading: Icon(
                context.isMornye
                    ? CupertinoIcons.add_circled
                    : Icons.add_circle_outline,
                color: Theme.of(context).colorScheme.primary,
              ),
              title: Text(context.l10n.collectionCreatePlaylist),
              enabled: !_isSubmitting,
              onTap: _createPlaylist,
            ),
          ),
          Flexible(
            child: ConstrainedBox(
              // The refreshed sheet lists about five playlists on a phone
              // before it scrolls.
              constraints: BoxConstraints(
                maxHeight: refreshed
                    ? MediaQuery.sizeOf(context).height * 0.5
                    : 320,
              ),
              child: playlistSummariesValue.when(
                data: (playlists) {
                  if (playlists.isEmpty) {
                    return Padding(
                      padding: const EdgeInsets.fromLTRB(20, 8, 20, 24),
                      child: Text(
                        context.l10n.collectionNoPlaylistsYet,
                        style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                          color: Theme.of(context).colorScheme.onSurfaceVariant,
                        ),
                      ),
                    );
                  }
                  return ListView.builder(
                    // Small lists hug their content; long lists scroll lazily.
                    shrinkWrap: playlists.length <= 8,
                    padding: EdgeInsets.only(top: context.isMornye ? 0 : 8),
                    itemCount: playlists.length,
                    itemBuilder: (context, index) {
                      final playlist = playlists[index];
                      final isAlreadyIn = effectiveDisabledIds.contains(
                        playlist.id,
                      );
                      final isSelected =
                          _selectedPlaylistIds.contains(playlist.id) ||
                          isAlreadyIn;

                      return ConnectedGroupRow(
                        index: index,
                        count: playlists.length,
                        child: _PlaylistPickerRow(
                          // A refreshed row marks the choice at its end.
                          leading: _PlaylistPickerThumbnail(
                            playlist: playlist,
                            isSelected:
                                !context.isMornye && !refreshed && isSelected,
                          ),
                          title: Text(playlist.name),
                          subtitle: Text(
                            context.l10n.collectionPlaylistTracks(
                              playlist.trackCount,
                            ),
                          ),
                          enabled: !isAlreadyIn && !_isSubmitting,
                          selected: isSelected,
                          onTap: !isAlreadyIn && !_isSubmitting
                              ? () => _toggle(playlist.id)
                              : null,
                        ),
                      );
                    },
                  );
                },
                loading: () => const Padding(
                  padding: EdgeInsets.all(24),
                  child: Center(
                    heightFactor: 1,
                    child: AppLoadingIndicator(size: 24, strokeWidth: 2),
                  ),
                ),
                error: (_, _) => Padding(
                  padding: const EdgeInsets.fromLTRB(20, 8, 20, 24),
                  child: Text(
                    context.l10n.collectionPlaylistsLoadFailed,
                    style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                      color: Theme.of(context).colorScheme.onSurfaceVariant,
                    ),
                  ),
                ),
              ),
            ),
          ),
          const SizedBox(height: 8),
          if (_notice case final notice?)
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 8, 20, 0),
              child: SizedBox(
                width: double.infinity,
                child: Text(
                  notice,
                  style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                    color: Theme.of(context).colorScheme.error,
                  ),
                ),
              ),
            ),
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 8, 16, 16),
            child: SizedBox(
              width: double.infinity,
              child: context.isMornye
                  ? AppActionButton(
                      onPressed: _isSubmitting ? null : onDone,
                      icon: const Icon(CupertinoIcons.checkmark),
                      label: Text(context.l10n.dialogDone),
                    )
                  : ExpressiveButton(
                      onPressed: _isSubmitting ? null : onDone,
                      child: Text(context.l10n.dialogDone),
                    ),
            ),
          ),
        ],
      ),
    );
  }

  /// Mornye on a computer: a bold 15 pt title, New Playlist as a plain row,
  /// playlists as Up Next rows with a checkbox, and Done at the bottom end.
  Widget _buildDesktop(
    BuildContext context, {
    required String subtitle,
    required AsyncValue<List<PlaylistPickerSummary>> summaries,
    required Set<String> disabledIds,
    required VoidCallback onDone,
  }) {
    final l10n = context.l10n;
    final colors = Theme.of(context).colorScheme;
    final gray = TextStyle(
      fontSize: 12,
      height: 15 / 12,
      color: colors.onSurfaceVariant,
    );
    Widget quiet(String text) => Padding(
      padding: const EdgeInsets.symmetric(vertical: 18),
      child: Text(text, textAlign: TextAlign.center, style: gray),
    );
    return Padding(
      key: const ValueKey('playlist-picker-desktop'),
      padding: const EdgeInsets.fromLTRB(
        desktopSheetEdge,
        18,
        desktopSheetEdge,
        0,
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(
            l10n.collectionAddToPlaylist,
            style: TextStyle(
              fontSize: 15,
              height: 18 / 15,
              fontWeight: FontWeight.w700,
              color: colors.onSurface,
            ),
          ),
          const SizedBox(height: 2),
          Text(
            subtitle,
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
            style: gray.copyWith(fontSize: 11, height: 14 / 11),
          ),
          const SizedBox(height: 10),
          const DesktopHairline(),
          DesktopSheetChoiceRow(
            key: const ValueKey('playlist-picker-create'),
            label: l10n.collectionCreatePlaylist,
            selected: false,
            // The label lines up with the playlist names past their covers.
            leadingWidth: _DesktopPlaylistRow.textStart,
            leading: SizedBox(
              width: _DesktopPlaylistRow.cover,
              child: Icon(
                CupertinoIcons.plus_circle,
                size: 18,
                color: colors.primary,
              ),
            ),
            onTap: _isSubmitting ? null : _createPlaylist,
          ),
          Flexible(
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxHeight: 336),
              child: summaries.when(
                data: (playlists) {
                  if (playlists.isEmpty) {
                    return quiet(l10n.collectionNoPlaylistsYet);
                  }
                  return ListView.builder(
                    shrinkWrap: playlists.length <= 8,
                    padding: EdgeInsets.zero,
                    itemExtent: _DesktopPlaylistRow.height,
                    itemCount: playlists.length,
                    itemBuilder: (context, index) {
                      final playlist = playlists[index];
                      final isAlreadyIn = disabledIds.contains(playlist.id);
                      return _DesktopPlaylistRow(
                        key: ValueKey('playlist-picker-${playlist.id}'),
                        playlist: playlist,
                        checked:
                            isAlreadyIn ||
                            _selectedPlaylistIds.contains(playlist.id),
                        onToggle: !isAlreadyIn && !_isSubmitting
                            ? () => _toggle(playlist.id)
                            : null,
                        rule: index < playlists.length - 1,
                      );
                    },
                  );
                },
                loading: () => const Padding(
                  padding: EdgeInsets.all(18),
                  child: Center(
                    heightFactor: 1,
                    child: AppLoadingIndicator(size: 16, strokeWidth: 2),
                  ),
                ),
                error: (_, _) => quiet(l10n.collectionPlaylistsLoadFailed),
              ),
            ),
          ),
          if (_notice case final notice?)
            Padding(
              padding: const EdgeInsets.only(top: 10),
              child: Text(
                notice,
                style: TextStyle(
                  fontSize: 11,
                  height: 14 / 11,
                  color: CupertinoDynamicColor.resolve(
                    CupertinoColors.systemRed,
                    context,
                  ),
                ),
              ),
            ),
          DesktopSheetButtons(
            children: [
              DesktopPushButton(
                label: l10n.dialogDone,
                accent: true,
                onPressed: _isSubmitting ? null : onDone,
              ),
            ],
          ),
        ],
      ),
    );
  }
}

/// A playlist of the computer's picker, as an Up Next row: 48 pt high, a
/// 34 pt cover, a 13 pt name over an 11 pt gray count and a checkbox.
class _DesktopPlaylistRow extends StatelessWidget {
  const _DesktopPlaylistRow({
    super.key,
    required this.playlist,
    required this.checked,
    required this.onToggle,
    required this.rule,
  });

  static const double height = 48;
  static const double cover = 34;
  static const double textStart = cover + 12;

  final PlaylistPickerSummary playlist;
  final bool checked;

  /// Null when the playlist holds the songs already or the sheet is busy.
  final VoidCallback? onToggle;
  final bool rule;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    final onToggle = this.onToggle;
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: onToggle,
      child: Stack(
        children: [
          if (rule)
            const PositionedDirectional(
              start: textStart,
              end: 0,
              bottom: 0,
              child: DesktopHairline(),
            ),
          Opacity(
            opacity: onToggle == null && !checked ? 0.45 : 1,
            child: Row(
              children: [
                ExcludeSemantics(
                  child: _PlaylistPickerThumbnail(
                    playlist: playlist,
                    isSelected: false,
                    size: cover,
                    radius: 4,
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    mainAxisAlignment: MainAxisAlignment.center,
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        playlist.name,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontSize: 13,
                          height: 16 / 13,
                          color: colors.onSurface,
                        ),
                      ),
                      Text(
                        context.l10n.collectionPlaylistTracks(
                          playlist.trackCount,
                        ),
                        maxLines: 1,
                        style: TextStyle(
                          fontSize: 11,
                          height: 14 / 11,
                          color: colors.onSurfaceVariant,
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(width: 12),
                DesktopCheckRow(
                  title: null,
                  semanticLabel: playlist.name,
                  value: checked,
                  onChanged: onToggle == null ? null : (_) => onToggle(),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

/// Asks for a non-empty playlist name and returns it trimmed, or null when
/// the dialog is cancelled.
Future<String?> promptPlaylistName(
  BuildContext context, {
  required String title,
  required String confirmLabel,
  String? initialName,
  TextInputAction? textInputAction,
  bool isDefault = false,
}) {
  return showAppDialog<String>(
    context: context,
    builder: (_) => _PlaylistNameDialog(
      title: title,
      confirmLabel: confirmLabel,
      initialName: initialName,
      textInputAction: textInputAction,
      isDefault: isDefault,
    ),
  );
}

class _PlaylistNameDialog extends StatefulWidget {
  const _PlaylistNameDialog({
    required this.title,
    required this.confirmLabel,
    required this.initialName,
    required this.textInputAction,
    required this.isDefault,
  });

  final String title;
  final String confirmLabel;
  final String? initialName;
  final TextInputAction? textInputAction;
  final bool isDefault;

  @override
  State<_PlaylistNameDialog> createState() => _PlaylistNameDialogState();
}

class _PlaylistNameDialogState extends State<_PlaylistNameDialog> {
  late final TextEditingController _controller = TextEditingController(
    text: widget.initialName,
  );
  final _formKey = GlobalKey<FormState>();

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  void _submit() {
    if (_formKey.currentState?.validate() != true) return;
    Navigator.of(context).pop(_controller.text.trim());
  }

  @override
  Widget build(BuildContext context) {
    return AppAlertDialog(
      title: Text(widget.title),
      content: Form(
        key: _formKey,
        child: AppTextField(
          controller: _controller,
          autofocus: true,
          textInputAction: widget.textInputAction,
          hint: context.l10n.collectionPlaylistNameHint,
          validator: (value) {
            final trimmed = value?.trim() ?? '';
            if (trimmed.isEmpty) {
              return context.l10n.collectionPlaylistNameRequired;
            }
            return null;
          },
          onSubmitted: (_) => _submit(),
        ),
      ),
      actions: [
        AppDialogAction(
          onPressed: () => Navigator.of(context).pop(),
          child: Text(context.l10n.dialogCancel),
        ),
        AppDialogAction(
          filled: true,
          isDefault: widget.isDefault,
          onPressed: _submit,
          child: Text(widget.confirmLabel),
        ),
      ],
    );
  }
}

class _PlaylistPickerRow extends StatelessWidget {
  const _PlaylistPickerRow({
    required this.leading,
    required this.title,
    this.subtitle,
    this.enabled = true,
    this.selected,
    this.onTap,
  });

  final Widget leading;
  final Widget title;
  final Widget? subtitle;
  final bool enabled;
  final bool? selected;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    if (!context.isMornye) {
      final selected = this.selected;
      if (materialRefreshedLayout(context)) {
        // The choice is a check circle at the end. A live row's check grows
        // over its ring as the shared choice mark does; the box gives under
        // a press.
        final mark = switch (selected) {
          null => null,
          final selected when !enabled => Icon(
            selected ? Icons.check_circle : Icons.radio_button_unchecked,
          ),
          final selected => Stack(
            alignment: Alignment.center,
            children: [
              const Icon(Icons.radio_button_unchecked),
              SettingsChoiceMark(selected: selected, icon: Icons.check_circle),
            ],
          ),
        };
        return AppSheetOption(
          leading: leading,
          title: title,
          subtitle: subtitle,
          trailing: mark == null
              ? null
              : Semantics(checked: selected, child: mark),
          enabled: enabled,
          selected: selected,
          onTap: onTap,
        );
      }
      return ListTile(
        leading: leading,
        title: title,
        subtitle: subtitle,
        enabled: enabled,
        onTap: onTap,
      );
    }
    final theme = Theme.of(context);
    return Semantics(
      selected: selected,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          CupertinoButton(
            padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 14),
            onPressed: enabled ? onTap : null,
            child: Opacity(
              opacity: enabled ? 1 : 0.5,
              child: Row(
                children: [
                  leading,
                  const SizedBox(width: 14),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        DefaultTextStyle(
                          style: theme.textTheme.bodyLarge!,
                          child: title,
                        ),
                        if (subtitle != null) ...[
                          const SizedBox(height: 3),
                          DefaultTextStyle(
                            style: theme.textTheme.bodyMedium!.copyWith(
                              color: theme.colorScheme.onSurfaceVariant,
                            ),
                            child: subtitle!,
                          ),
                        ],
                      ],
                    ),
                  ),
                  if (selected != null) ...[
                    const SizedBox(width: 14),
                    Icon(
                      selected!
                          ? CupertinoIcons.checkmark_circle_fill
                          : CupertinoIcons.circle,
                      size: 24,
                      color: selected!
                          ? theme.colorScheme.primary
                          : theme.colorScheme.onSurfaceVariant,
                    ),
                  ],
                ],
              ),
            ),
          ),
          const Divider(height: 0.5, thickness: 0.5, indent: 20, endIndent: 20),
        ],
      ),
    );
  }
}

class _PlaylistPickerThumbnail extends StatelessWidget {
  final PlaylistPickerSummary playlist;
  final bool isSelected;
  final double size;
  final double radius;

  const _PlaylistPickerThumbnail({
    required this.playlist,
    required this.isSelected,
    this.size = 48,
    this.radius = 8,
  });

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    final borderRadius = BorderRadius.circular(radius);

    return SizedBox(
      width: size,
      height: size,
      child: Stack(
        children: [
          ClipRRect(
            borderRadius: borderRadius,
            child: _buildCoverImage(context, colorScheme, size),
          ),
          if (isSelected) ...[
            Positioned.fill(
              child: Container(
                decoration: BoxDecoration(
                  color: colorScheme.primary.withValues(alpha: 0.3),
                  borderRadius: borderRadius,
                ),
              ),
            ),
            PositionedDirectional(
              end: 2,
              top: 2,
              child: Container(
                decoration: BoxDecoration(
                  color: colorScheme.primary,
                  shape: BoxShape.circle,
                  border: Border.all(color: colorScheme.primary, width: 1.5),
                ),
                child: Icon(
                  Icons.check,
                  color: colorScheme.onPrimary,
                  size: 14,
                ),
              ),
            ),
          ],
        ],
      ),
    );
  }

  Widget _buildCoverImage(
    BuildContext context,
    ColorScheme colorScheme,
    double size,
  ) {
    final customCoverPath = playlist.coverImagePath;
    if (customCoverPath != null && customCoverPath.isNotEmpty) {
      return Image.file(
        File(customCoverPath),
        width: size,
        height: size,
        fit: BoxFit.cover,
        cacheWidth: (size * MediaQuery.devicePixelRatioOf(context)).round(),
        cacheHeight: (size * MediaQuery.devicePixelRatioOf(context)).round(),
        filterQuality: FilterQuality.low,
        errorBuilder: (_, _, _) => _iconFallback(context, colorScheme, size),
      );
    }

    Widget image(String? cover) => cover == null
        ? _iconFallback(context, colorScheme, size)
        : LocalOrNetworkCoverImage(
            url: cover,
            width: size,
            height: size,
            networkCacheWidth: (size * 2).toInt(),
            placeholder: (_) => _iconFallback(context, colorScheme, size),
          );

    final firstCoverUrl = playlist.previewCover;
    if (collectionCoverIsPortable(firstCoverUrl) || playlist.trackCount == 0) {
      return image(firstCoverUrl);
    }
    // As the Library's playlist tiles: the Library answers a cover this
    // device cannot load from the first song's stored path.
    return Consumer(
      builder: (context, ref, _) => image(
        ref
            .watch(
              playlistCoverProvider((
                id: playlist.id,
                cover: firstCoverUrl,
                updatedAt: null,
              )),
            )
            .maybeWhen(data: (cover) => cover, orElse: () => firstCoverUrl),
      ),
    );
  }

  Widget _iconFallback(
    BuildContext context,
    ColorScheme colorScheme,
    double size,
  ) {
    return Container(
      width: size,
      height: size,
      decoration: BoxDecoration(
        color: colorScheme.surfaceContainerHighest,
        borderRadius: BorderRadius.circular(radius),
      ),
      child: Icon(
        context.isMornye ? CupertinoIcons.music_note_list : Icons.queue_music,
        color: colorScheme.onSurfaceVariant,
        size: size == 48 ? null : size / 2,
      ),
    );
  }
}
