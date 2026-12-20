import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mornye/l10n/l10n.dart';
import 'package:mornye/models/track.dart';
import 'package:mornye/providers/album_gap_fill_provider.dart';
import 'package:mornye/services/album_gap_fill.dart';
import 'package:mornye/theme/mornye_theme.dart';
import 'package:mornye/utils/desktop_platform.dart';
import 'package:mornye/widgets/app_alert_dialog.dart' show AppDialogAction;
import 'package:mornye/widgets/app_bottom_sheet.dart';
import 'package:mornye/widgets/app_progress_indicator.dart';
import 'package:mornye/widgets/desktop/desktop_sheet_controls.dart';
import 'package:mornye/widgets/expressive_button.dart';
import 'package:mornye/widgets/prompt_sheet.dart';
import 'package:mornye/widgets/settings_group.dart'
    show materialRefreshedLayout;
import 'package:mornye/widgets/track_detail_actions.dart';

/// Looks up the songs every incomplete Library album misses, shows what it
/// found and, on the listener's word, queues them as an album page would.
Future<void> showAlbumGapFill(BuildContext context, WidgetRef ref) async {
  final title = context.l10n.albumGapsDownload;
  final tracks = materialRefreshedLayout(context)
      ? await showPromptSheet<List<Track>>(
          context: context,
          builder: (_) => const _AlbumGapFillSheet(),
        )
      : await showAppBottomSheet<List<Track>>(
          context: context,
          // Over the tab bar and mini player, like the other sheets of Home.
          useRootNavigator: true,
          title: title,
          dialogSize: AppDialogSize.compact,
          builder: (_) => const _AlbumGapFillSheet(),
        );
  if (tracks == null || tracks.isEmpty || !context.mounted) return;
  await queueTracksSkippingDownloaded(
    context,
    ref,
    tracks,
    matchAlbum: true,
    artistNameForPicker: title,
  );
}

class _AlbumGapFillSheet extends ConsumerStatefulWidget {
  const _AlbumGapFillSheet();

  @override
  ConsumerState<_AlbumGapFillSheet> createState() => _AlbumGapFillSheetState();
}

class _AlbumGapFillSheetState extends ConsumerState<_AlbumGapFillSheet> {
  int _done = 0;
  int? _total;
  bool _finished = false;
  AlbumGapFill? _fill;
  Object? _error;

  @override
  void initState() {
    super.initState();
    unawaited(_search());
  }

  Future<void> _search() async {
    try {
      final fill = await ref.read(albumGapFinderProvider)(
        cancelled: () => !mounted,
        onProgress: (done, total) {
          if (!mounted) return;
          setState(() {
            _done = done;
            _total = total;
          });
        },
      );
      if (!mounted) return;
      setState(() {
        _fill = fill;
        _finished = true;
      });
    } on Object catch (error) {
      if (!mounted) return;
      setState(() {
        _error = error;
        _finished = true;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final theme = Theme.of(context);
    final muted = theme.textTheme.bodyMedium?.copyWith(
      color: theme.colorScheme.onSurfaceVariant,
    );
    final fill = _fill;
    final total = _total;
    final songs = fill?.tracks ?? const <Track>[];
    if (context.isMornye && isDesktopPlatform) {
      return _buildDesktop(context, fill, total, songs);
    }
    if (materialRefreshedLayout(context)) {
      return _buildPrompt(context, fill, total, songs);
    }
    return Padding(
      padding: const EdgeInsets.fromLTRB(24, 4, 24, 24),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (!_finished) ...[
            Text(
              total == null
                  ? l10n.albumGapsDownload
                  : l10n.albumGapsSearching(
                      (_done + 1).clamp(1, total == 0 ? 1 : total),
                      total,
                    ),
              style: theme.textTheme.bodyLarge,
            ),
            const SizedBox(height: 16),
            AppProgressIndicator.linear(
              value: total == null || total == 0 ? null : _done / total,
            ),
          ] else if (_error != null)
            Text(
              context.friendlyError(_error!),
              style: theme.textTheme.bodyLarge,
            )
          else if (fill == null)
            Text(l10n.albumGapsNoCatalog, style: theme.textTheme.bodyLarge)
          else ...[
            Text(
              songs.isEmpty
                  ? l10n.albumGapsNone
                  : l10n.albumGapsFound(songs.length, fill.albums),
              style: theme.textTheme.bodyLarge,
            ),
            if (fill.unmatched > 0) ...[
              const SizedBox(height: 4),
              Text(l10n.albumGapsUnmatched(fill.unmatched), style: muted),
            ],
          ],
          const SizedBox(height: 24),
          if (songs.isNotEmpty) ...[
            ExpressiveButton(
              onPressed: () => Navigator.pop(context, songs),
              icon: const Icon(Icons.download),
              child: Text(l10n.albumGapsDownloadCount(songs.length)),
            ),
            const SizedBox(height: 8),
          ],
          ExpressiveButton(
            text: true,
            onPressed: () => Navigator.pop(context),
            child: Text(
              _finished && songs.isEmpty ? l10n.dialogDone : l10n.dialogCancel,
            ),
          ),
        ],
      ),
    );
  }

  /// Material: the prompt sheet, with the search's bar and count until it
  /// ends, then what it found and Download first.
  Widget _buildPrompt(
    BuildContext context,
    AlbumGapFill? fill,
    int? total,
    List<Track> songs,
  ) {
    final l10n = context.l10n;
    final unmatched = _finished && _error == null ? fill?.unmatched ?? 0 : 0;
    final message = !_finished
        ? total == null || total == 0
              ? null
              : l10n.albumGapsSearching((_done + 1).clamp(1, total), total)
        : _error != null
        ? context.friendlyError(_error!)
        : fill == null
        ? l10n.albumGapsNoCatalog
        : [
            songs.isEmpty
                ? l10n.albumGapsNone
                : l10n.albumGapsFound(songs.length, fill.albums),
            // The editions not found read on as part of the answer.
            if (unmatched > 0) l10n.albumGapsUnmatched(unmatched),
          ].join('\n');
    return PromptSheet(
      key: const ValueKey('album-gap-fill-prompt'),
      icon: Icons.library_add_outlined,
      error: _error != null,
      title: l10n.albumGapsDownload,
      message: message,
      footer: _finished
          ? null
          : PromptProgress(
              value: total == null || total == 0 ? null : _done / total,
              semanticsLabel: l10n.albumGapsDownload,
            ),
      actions: [
        if (songs.isNotEmpty)
          AppDialogAction(
            filled: true,
            onPressed: () => Navigator.pop(context, songs),
            child: Text(l10n.albumGapsDownloadCount(songs.length)),
          ),
        AppDialogAction(
          onPressed: () => Navigator.pop(context),
          child: Text(
            _finished && songs.isEmpty ? l10n.dialogDone : l10n.dialogCancel,
          ),
        ),
      ],
    );
  }

  /// Mornye on a computer: 13 pt lines under the sheet's title and push
  /// buttons at the bottom end, the download one in the accent.
  Widget _buildDesktop(
    BuildContext context,
    AlbumGapFill? fill,
    int? total,
    List<Track> songs,
  ) {
    final l10n = context.l10n;
    final colors = Theme.of(context).colorScheme;
    final body = TextStyle(
      fontSize: 13,
      height: 16 / 13,
      color: colors.onSurface,
    );
    final note = body.copyWith(
      fontSize: 11,
      height: 14 / 11,
      color: colors.onSurfaceVariant,
    );
    return Padding(
      key: const ValueKey('album-gap-fill-desktop'),
      padding: const EdgeInsets.fromLTRB(24, 2, 24, 0),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (!_finished) ...[
            Text(
              total == null
                  ? l10n.albumGapsDownload
                  : l10n.albumGapsSearching(
                      (_done + 1).clamp(1, total == 0 ? 1 : total),
                      total,
                    ),
              style: body,
            ),
            const SizedBox(height: 10),
            AppProgressIndicator.linear(
              value: total == null || total == 0 ? null : _done / total,
            ),
          ] else if (_error != null)
            Text(context.friendlyError(_error!), style: body)
          else if (fill == null)
            Text(l10n.albumGapsNoCatalog, style: body)
          else ...[
            Text(
              songs.isEmpty
                  ? l10n.albumGapsNone
                  : l10n.albumGapsFound(songs.length, fill.albums),
              style: body,
            ),
            if (fill.unmatched > 0) ...[
              const SizedBox(height: 3),
              Text(l10n.albumGapsUnmatched(fill.unmatched), style: note),
            ],
          ],
          const SizedBox(height: 8),
          DesktopSheetButtons(
            children: [
              DesktopPushButton(
                label: _finished && songs.isEmpty
                    ? l10n.dialogDone
                    : l10n.dialogCancel,
                accent: _finished && songs.isEmpty,
                onPressed: () => Navigator.pop(context),
              ),
              if (songs.isNotEmpty)
                DesktopPushButton(
                  label: l10n.albumGapsDownloadCount(songs.length),
                  accent: true,
                  onPressed: () => Navigator.pop(context, songs),
                ),
            ],
          ),
        ],
      ),
    );
  }
}
