import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mornye/controllers/extension_auth_launcher.dart';
import 'package:mornye/l10n/l10n.dart';
import 'package:mornye/models/external_playlist.dart';
import 'package:mornye/providers/library_collections_provider.dart';
import 'package:mornye/providers/playlist_sync_provider.dart';
import 'package:mornye/providers/settings_provider.dart';
import 'package:mornye/theme/app_tokens.dart';
import 'package:mornye/widgets/app_alert_dialog.dart';
import 'package:mornye/widgets/app_icon.dart';
import 'package:mornye/widgets/app_icon_button.dart';
import 'package:mornye/widgets/app_loading_indicator.dart';
import 'package:mornye/widgets/app_text_field.dart';

Future<void> showPlaylistSyncDialog(BuildContext context, String playlistId) =>
    showAppDialog<void>(
      context: context,
      builder: (_) => _PlaylistSyncDialog(playlistId),
    );

class _PlaylistSyncDialog extends ConsumerStatefulWidget {
  const _PlaylistSyncDialog(this.playlistId);
  final String playlistId;

  @override
  ConsumerState<_PlaylistSyncDialog> createState() =>
      _PlaylistSyncDialogState();
}

class _PlaylistSyncDialogState extends ConsumerState<_PlaylistSyncDialog> {
  final _url = TextEditingController();
  ExternalPlaylist? _preview;
  bool _working = false;
  int? _added;
  PlaylistSyncFailure? _failure;

  @override
  void dispose() {
    _url.dispose();
    super.dispose();
  }

  Future<bool> _verify(String providerId) async {
    if (!mounted) return false;
    return openVerificationAndAwaitGrant(
      providerId,
      browserMode: ref.read(settingsProvider).extensionVerificationBrowserMode,
    );
  }

  Future<void> _paste() async {
    try {
      final text = (await Clipboard.getData(
        Clipboard.kTextPlain,
      ))?.text?.trim();
      if (!mounted || _working) return;
      if (text == null || text.isEmpty) throw const FormatException();
      _url.text = text;
      setState(_clearPreview);
    } catch (_) {
      if (mounted) setState(() => _failure = PlaylistSyncFailure.invalidUrl);
    }
  }

  void _clearPreview() {
    _preview = null;
    _failure = null;
  }

  Future<void> _submit(ExternalPlaylistLink? link) async {
    if (_working) return;
    FocusScope.of(context).unfocus();
    setState(() {
      _failure = null;
      _added = null;
      _working = true;
    });
    final sync = ref.read(playlistSyncProvider.notifier);
    try {
      if (link != null) {
        _added = await sync.sync(link, verify: _verify);
      } else if (_preview case final playlist?) {
        _added = await sync.link(widget.playlistId, playlist);
        _preview = null;
        if (mounted) _url.clear();
      } else {
        _preview = await sync.preview(_url.text, verify: _verify);
      }
    } catch (error) {
      _failure = error is PlaylistSyncFailure
          ? error
          : PlaylistSyncFailure.unavailable;
    } finally {
      if (mounted) setState(() => _working = false);
    }
  }

  Future<void> _unlink(ExternalPlaylistLink link) async {
    final l10n = context.l10n;
    final confirmed = await showAppConfirmDialog(
      context,
      title: l10n.playlistSyncUnlink,
      message: l10n.playlistSyncUnlinkMessage,
      confirmLabel: l10n.playlistSyncUnlink,
      destructive: true,
    );
    if (!confirmed || !mounted) return;
    try {
      await ref
          .read(libraryCollectionsProvider.notifier)
          .unlinkExternalPlaylist(link);
      if (mounted) Navigator.pop(context);
    } catch (error) {
      if (mounted) {
        setState(() {
          _failure = error is PlaylistSyncFailure
              ? error
              : PlaylistSyncFailure.storage;
        });
      }
    }
  }

  String _lastSync(DateTime timestamp) {
    final date = timestamp.toLocal();
    final local = MaterialLocalizations.of(context);
    final time = local.formatTimeOfDay(
      TimeOfDay.fromDateTime(date),
      alwaysUse24HourFormat: MediaQuery.alwaysUse24HourFormatOf(context),
    );
    return context.l10n.playlistSyncLast(
      '${local.formatMediumDate(date)} $time',
    );
  }

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final links = ref.watch(externalPlaylistLinksProvider);
    final link = links.value?[widget.playlistId];
    final status = ref.watch(
      playlistSyncProvider.select((states) => states[link?.revision]),
    );
    final loading = _working || status?.isLoading == true || links.isLoading;
    final error = _failure ?? status?.error;
    final preview = link == null ? _preview : null;
    final name = link?.name ?? preview?.name;
    final added = _added;
    final scheme = Theme.of(context).colorScheme;
    return AppAlertDialog(
      title: Text(
        link == null ? l10n.playlistSyncLink : l10n.playlistSyncManage,
      ),
      content: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          spacing: context.tokens.gapMd,
          children: [
            if (links.hasError)
              Text(
                l10n.playlistSyncReadFailed,
                style: TextStyle(color: scheme.error),
              )
            else if (links.hasValue) ...[
              if (link == null) ...[
                Text(l10n.playlistSyncDescription),
                AbsorbPointer(
                  absorbing: loading,
                  child: AppTextField(
                    controller: _url,
                    autocorrect: false,
                    keyboardType: TextInputType.url,
                    textInputAction: TextInputAction.done,
                    decoration: InputDecoration(
                      labelText: l10n.playlistSyncUrl,
                      suffixIcon: AppIconButton(
                        constraints: const BoxConstraints.tightFor(
                          width: 48,
                          height: 48,
                        ),
                        tooltip: l10n.actionPaste,
                        onPressed: loading ? null : _paste,
                        icon: const AppIcon.adaptive(Icons.content_paste),
                      ),
                    ),
                    onChanged: (_) => setState(_clearPreview),
                    onSubmitted: (_) {
                      if (_preview == null) _submit(null);
                    },
                  ),
                ),
              ],
              if (name != null) ...[
                Text(name, style: Theme.of(context).textTheme.titleMedium),
                Text(link?.providerName ?? preview!.providerName),
                if (preview != null)
                  Text(l10n.collectionPlaylistTracks(preview.tracks.length)),
                if (link != null) Text(_lastSync(link.lastSync)),
              ],
            ],
            Semantics(
              liveRegion: true,
              child: loading
                  ? Row(
                      children: [
                        const AppLoadingIndicator(size: 18, strokeWidth: 2),
                        SizedBox(width: context.tokens.gapSm),
                        Flexible(
                          child: Text(
                            name == null
                                ? l10n.playlistSyncChecking
                                : l10n.playlistSyncSyncing,
                          ),
                        ),
                      ],
                    )
                  : error is PlaylistSyncFailure
                  ? Text(
                      _message(l10n, error),
                      style: TextStyle(color: scheme.error),
                    )
                  : added != null
                  ? Text(
                      added == 0
                          ? l10n.playlistSyncCurrent
                          : l10n.playlistSyncAdded(added),
                      style: TextStyle(color: scheme.primary),
                    )
                  : const SizedBox.shrink(),
            ),
          ],
        ),
      ),
      actions: [
        AppDialogAction(
          onPressed: () => Navigator.pop(context),
          child: Text(link == null ? l10n.dialogCancel : l10n.dialogDone),
        ),
        if (link != null)
          AppDialogAction(
            onPressed: () => _unlink(link),
            isDestructive: true,
            child: Text(l10n.playlistSyncUnlink),
          ),
        if (links.hasError)
          AppDialogAction(
            onPressed: () => ref.invalidate(externalPlaylistLinksProvider),
            child: Text(l10n.dialogRetry),
          )
        else
          AppDialogAction(
            filled: true,
            onPressed: loading ? null : () => _submit(link),
            child: Text(
              link != null
                  ? l10n.playlistSyncNow
                  : preview == null
                  ? l10n.playlistSyncPreview
                  : l10n.playlistSyncConfirm,
            ),
          ),
      ],
    );
  }

  String _message(AppLocalizations l10n, PlaylistSyncFailure error) =>
      switch (error) {
        PlaylistSyncFailure.invalidUrl => l10n.playlistSyncInvalid,
        PlaylistSyncFailure.unsupported => l10n.playlistSyncUnsupported,
        PlaylistSyncFailure.notPlaylist => l10n.playlistSyncWrongType,
        PlaylistSyncFailure.incomplete => l10n.playlistSyncIncomplete,
        PlaylistSyncFailure.unavailable => l10n.playlistSyncUnavailable,
        PlaylistSyncFailure.verification => l10n.playlistSyncVerification,
        PlaylistSyncFailure.rateLimited => l10n.playlistSyncRateLimited,
        PlaylistSyncFailure.changed => l10n.playlistSyncChanged,
        PlaylistSyncFailure.storage => l10n.playlistSyncStorage,
      };
}
