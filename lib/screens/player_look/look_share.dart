import 'dart:io';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mornye/l10n/l10n.dart';
import 'package:mornye/models/lock_player_look.dart' show hasLockPlayer;
import 'package:mornye/models/look_kind.dart';
import 'package:mornye/models/player_look.dart';
import 'package:mornye/providers/player_look_provider.dart';
import 'package:mornye/providers/user_profile_provider.dart';
import 'package:mornye/services/look_pictures.dart';
import 'package:mornye/services/player_look_file.dart';
import 'package:mornye/utils/adaptive_layout.dart';
import 'package:mornye/utils/desktop_platform.dart';
import 'package:mornye/widgets/app_alert_dialog.dart';
import 'package:mornye/widgets/app_loading_indicator.dart';
import 'package:mornye/widgets/app_snack_bar.dart';
import 'package:mornye/widgets/app_text_field.dart';
import 'package:mornye/widgets/player_look/look_names.dart';
import 'package:mornye/widgets/player_look/look_playback.dart';
import 'package:mornye/widgets/player_look/look_preview.dart';
import 'package:share_plus/share_plus.dart';

/// Hands [look] on as a file: to another app on a phone or a tablet, into a
/// folder on a computer. [context] is the button's, with the player's colors.
Future<void> shareLook(
  BuildContext context,
  WidgetRef ref,
  PlayerLook look, {
  required LookForm form,
  required ColorScheme app,
}) async {
  final notifier = ref.read(looksProviderOf(LookKind.of(look)).notifier);
  final box = context.findRenderObject() as RenderBox?;
  final origin = box == null
      ? null
      : AdaptiveUiScale.windowRectOf(context, box);
  final file = await showAppDialog<({String name, Uint8List bytes})>(
    context: context,
    // A stray tap beside the dialog would drop the typed names.
    barrierDismissible: false,
    builder: (context) => _ShareDialog(look: look, form: form, app: app),
  );
  if (file == null || !context.mounted) return;
  if (file.name != context.l10n.lookName(look)) {
    notifier.keep(look.copyWith(name: () => file.name));
  }
  final fileName = PlayerLookFile.nameFor(file.name);
  try {
    if (isDesktopPlatform) {
      await FilePicker.saveFile(
        fileName: fileName,
        bytes: file.bytes,
        mimeType: PlayerLookFile.mimeType,
      );
      return;
    }
    await SharePlus.instance.share(
      ShareParams(
        files: [XFile.fromData(file.bytes, mimeType: PlayerLookFile.mimeType)],
        fileNameOverrides: [fileName],
        sharePositionOrigin: origin,
      ),
    );
  } catch (error) {
    if (context.mounted) _failed(context, error);
  }
}

void _failed(BuildContext context, Object error) {
  debugPrint('shareLook: ${error.runtimeType}');
  showAppSnackBar(
    context,
    content: Text(context.l10n.snackbarError(context.friendlyError(error))),
  );
}

/// An iPhone and a TV show no lock screen of the app.
class _NotHere implements Exception {}

/// Keeps the player or the lock screen in the file at [path], or in one that
/// is picked now. Null where there is none, which is said on the page of
/// [context].
Future<PlayerLook?> takeLookFile(
  BuildContext context,
  WidgetRef ref, {
  String? path,
}) async {
  try {
    final Uint8List bytes;
    if (path != null) {
      final file = File(path);
      if (await file.length() > PlayerLookFile.largest) {
        throw const FormatException('Too large');
      }
      bytes = await file.readAsBytes();
    } else {
      // No system knows the extension well enough to filter by it.
      final picked = await FilePicker.pickFile(type: FileType.any);
      if (picked == null) return null;
      if ((await picked.length() ?? 0) > PlayerLookFile.largest) {
        throw const FormatException('Too large');
      }
      bytes = await picked.readAsBytes();
    }
    if (!context.mounted || !ref.context.mounted) return null;
    final look = await PlayerLookFile.read(
      bytes,
      check: (look) {
        if (look.isLock && !hasLockPlayer) throw _NotHere();
      },
    );
    if (!context.mounted || !ref.context.mounted) return null;
    final looks = looksProviderOf(LookKind.of(look));
    return await ref.read(looks.notifier).take(look);
  } catch (error) {
    debugPrint('takeLookFile: ${error.runtimeType}');
    if (!context.mounted) return null;
    final l10n = context.l10n;
    showAppSnackBar(
      context,
      content: Text(switch (error) {
        PlayerLookTooNew() => l10n.playerLookFileNewer,
        _NotHere() => l10n.lockLookNotHere,
        _ => l10n.playerLookFileFailed,
      }),
    );
    return null;
  }
}

/// What the file is called and who made it, with a picture of the player.
class _ShareDialog extends ConsumerStatefulWidget {
  const _ShareDialog({
    required this.look,
    required this.form,
    required this.app,
  });

  final PlayerLook look;
  final LookForm form;
  final ColorScheme app;

  @override
  ConsumerState<_ShareDialog> createState() => _ShareDialogState();
}

class _ShareDialogState extends ConsumerState<_ShareDialog> {
  late final _name = TextEditingController(
    text: context.l10n.lookName(widget.look),
  );
  late final _by = TextEditingController(
    text: widget.look.by ?? ref.read(userProfileNameProvider),
  );
  late bool _named = _name.text.trim().isNotEmpty;
  bool _writing = false;

  @override
  void dispose() {
    _name.dispose();
    _by.dispose();
    super.dispose();
  }

  Future<void> _write() async {
    final name = _name.text.trim();
    if (_writing || name.isEmpty) return;
    setState(() => _writing = true);
    try {
      final bytes = await PlayerLookFile.write(
        widget.look,
        name: name,
        by: _by.text.trim(),
      );
      if (mounted) Navigator.pop(context, (name: name, bytes: bytes));
    } catch (error) {
      if (!mounted) return;
      setState(() => _writing = false);
      _failed(context, error);
    }
  }

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final theme = Theme.of(context);
    final tall = widget.form == LookForm.phone;
    final picture = ClipRRect(
      borderRadius: BorderRadius.circular(16),
      child: SizedBox(
        width: tall ? 96 : 280,
        child: AspectRatio(
          aspectRatio: LookPreview.aspectOf(widget.form),
          child: LookPlaybackScope(
            child: LookStill(
              child: LookThumbnail(
                look: widget.look,
                form: widget.form,
                app: widget.app,
              ),
            ),
          ),
        ),
      ),
    );
    // The length is held without the counter that maxLength brings.
    final short = [LengthLimitingTextInputFormatter(PlayerLook.mostName)];
    final fields = [
      AppTextField(
        controller: _name,
        label: l10n.networkConnectionName,
        inputFormatters: short,
        onChanged: (name) {
          final named = name.trim().isNotEmpty;
          if (_named != named) setState(() => _named = named);
        },
      ),
      AppTextField(
        controller: _by,
        label: l10n.playerLookMaker,
        inputFormatters: short,
      ),
      if (widget.look.pictures.any(LookPictures.isOwn))
        Align(
          alignment: AlignmentDirectional.centerStart,
          child: Text(
            l10n.playerLookSharePictures,
            style: theme.textTheme.bodySmall!.copyWith(
              color: theme.colorScheme.onSurfaceVariant,
            ),
          ),
        ),
    ];
    return PopScope(
      canPop: !_writing,
      child: AppAlertDialog(
        title: Text(
          widget.look.isLock
              ? l10n.lockLookShareTitle
              : l10n.playerLookShareTitle,
        ),
        content: SingleChildScrollView(
          child: Padding(
            padding: const EdgeInsets.only(top: 12),
            child: tall
                ? Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      picture,
                      const SizedBox(width: 16),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          spacing: 8,
                          children: fields,
                        ),
                      ),
                    ],
                  )
                : Column(
                    mainAxisSize: MainAxisSize.min,
                    spacing: 8,
                    children: [picture, const SizedBox(height: 8), ...fields],
                  ),
          ),
        ),
        actions: [
          AppDialogAction(
            onPressed: _writing ? null : () => Navigator.pop(context),
            child: Text(l10n.dialogCancel),
          ),
          AppDialogAction(
            filled: true,
            onPressed: _writing || !_named ? null : _write,
            child: _writing
                ? const AppLoadingIndicator(size: 24)
                : Text(
                    isDesktopPlatform
                        ? l10n.dialogSave
                        : l10n.trackMetadataShare,
                  ),
          ),
        ],
      ),
    );
  }
}
