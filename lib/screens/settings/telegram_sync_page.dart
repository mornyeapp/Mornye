import 'dart:io';

import 'package:file_picker/file_picker.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mornye/l10n/l10n.dart';
import 'package:mornye/providers/telegram_sync_provider.dart';
import 'package:mornye/services/telegram/telegram_sync_service.dart';
import 'package:mornye/theme/mornye_theme.dart';
import 'package:mornye/utils/desktop_folders.dart';
import 'package:mornye/utils/nav_bar_inset.dart';
import 'package:mornye/widgets/app_alert_dialog.dart';
import 'package:mornye/widgets/app_loading_indicator.dart';
import 'package:mornye/widgets/app_sliver_header.dart';
import 'package:mornye/widgets/expressive_button.dart';
import 'package:mornye/widgets/settings_group.dart';

/// Sign in to Telegram, pick a music folder and sync it with "Saved Messages".
class TelegramSyncPage extends ConsumerWidget {
  const TelegramSyncPage({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = context.l10n;
    final state = ref.watch(telegramSyncProvider);
    final controller = ref.read(telegramSyncProvider.notifier);

    final sections = <Widget>[
      if (state.error != null)
        SettingsInfoCard(
          tone: SettingsInfoTone.error,
          icon: Icons.error_outline,
          message: state.error!,
        ),
      ...switch (state.phase) {
        TelegramPhase.loading => [
          const Padding(
            padding: EdgeInsets.all(32),
            child: Center(child: AppLoadingIndicator()),
          ),
        ],
        TelegramPhase.unavailable => [
          SettingsInfoCard(
            icon: Icons.info_outline,
            message: l10n.telegramUnavailable,
          ),
        ],
        TelegramPhase.needsCredentials => _credentials(
          context,
          state,
          controller,
        ),
        TelegramPhase.needsPhone => _phone(context, state, controller),
        TelegramPhase.needsCode => _code(context, state, controller),
        TelegramPhase.needsPassword => _password(context, state, controller),
        TelegramPhase.ready => _ready(context, state, controller),
      },
    ];

    return MornyeSettingsTheme(
      child: Scaffold(
        body: CustomScrollView(
          slivers: [
            AppSliverHeader.page(title: l10n.telegramSyncTitle),
            SliverToBoxAdapter(
              child: SettingsInfoCard(
                icon: Icons.cloud_sync_outlined,
                message: l10n.telegramSyncIntro,
              ),
            ),
            SliverList.list(children: sections),
            const NavBarSliverSpacer(),
          ],
        ),
      ),
    );
  }

  List<Widget> _credentials(
    BuildContext context,
    TelegramSyncState state,
    TelegramSyncController controller,
  ) {
    final l10n = context.l10n;
    return [
      SettingsSectionHeader(title: l10n.telegramApiTitle),
      SettingsInfoCard(icon: Icons.key_outlined, message: l10n.telegramApiHelp),
      SettingsGroup(
        children: [
          SettingsItem(
            icon: Icons.vpn_key_outlined,
            title: l10n.telegramApiId,
            subtitle: l10n.telegramApiHash,
            onTap: state.busy
                ? null
                : () async {
                    final id = await _ask(
                      context,
                      title: l10n.telegramApiId,
                      label: l10n.telegramApiId,
                      keyboardType: TextInputType.number,
                    );
                    if (id == null || !context.mounted) return;
                    final parsed = int.tryParse(id.trim());
                    if (parsed == null) {
                      ScaffoldMessenger.of(context).showSnackBar(
                        SnackBar(content: Text(l10n.telegramApiIdInvalid)),
                      );
                      return;
                    }
                    final hash = await _ask(
                      context,
                      title: l10n.telegramApiHash,
                      label: l10n.telegramApiHash,
                      obscure: true,
                    );
                    if (hash == null || hash.trim().isEmpty) return;
                    await controller.saveCredentials(parsed, hash);
                  },
          ),
        ],
      ),
    ];
  }

  List<Widget> _phone(
    BuildContext context,
    TelegramSyncState state,
    TelegramSyncController controller,
  ) {
    final l10n = context.l10n;
    return [
      SettingsGroup(
        children: [
          SettingsItem(
            icon: Icons.phone_outlined,
            title: l10n.telegramSendCode,
            subtitle: l10n.telegramPhone,
            onTap: state.busy
                ? null
                : () async {
                    final phone = await _ask(
                      context,
                      title: l10n.telegramPhone,
                      label: l10n.telegramPhone,
                      hint: l10n.telegramPhoneHint,
                      keyboardType: TextInputType.phone,
                    );
                    if (phone == null || phone.trim().isEmpty) return;
                    await controller.requestCode(phone);
                  },
          ),
          SettingsItem(
            icon: Icons.key_off_outlined,
            title: l10n.telegramRemoveKeys,
            onTap: state.busy ? null : controller.forgetCredentials,
            showDivider: false,
          ),
        ],
      ),
    ];
  }

  List<Widget> _code(
    BuildContext context,
    TelegramSyncState state,
    TelegramSyncController controller,
  ) {
    final l10n = context.l10n;
    return [
      SettingsInfoCard(
        icon: Icons.sms_outlined,
        message: l10n.telegramCodeSent,
      ),
      SettingsGroup(
        children: [
          SettingsItem(
            icon: Icons.pin_outlined,
            title: l10n.telegramVerify,
            subtitle: l10n.telegramCode,
            onTap: state.busy
                ? null
                : () async {
                    final code = await _ask(
                      context,
                      title: l10n.telegramCode,
                      label: l10n.telegramCode,
                      keyboardType: TextInputType.number,
                    );
                    if (code == null || code.trim().isEmpty) return;
                    await controller.submitCode(code);
                  },
          ),
          SettingsItem(
            icon: Icons.arrow_back,
            title: l10n.telegramWrongNumber,
            onTap: state.busy ? null : controller.restartLogin,
            showDivider: false,
          ),
        ],
      ),
    ];
  }

  List<Widget> _password(
    BuildContext context,
    TelegramSyncState state,
    TelegramSyncController controller,
  ) {
    final l10n = context.l10n;
    final hint = state.passwordHint;
    return [
      SettingsSectionHeader(title: l10n.telegramPasswordTitle),
      SettingsGroup(
        children: [
          SettingsItem(
            icon: Icons.lock_outline,
            title: l10n.telegramVerify,
            subtitle: hint == null || hint.isEmpty
                ? l10n.telegramPasswordLabel
                : l10n.telegramPasswordHint(hint),
            onTap: state.busy
                ? null
                : () async {
                    final password = await _ask(
                      context,
                      title: l10n.telegramPasswordTitle,
                      label: l10n.telegramPasswordLabel,
                      obscure: true,
                    );
                    if (password == null || password.isEmpty) return;
                    await controller.submitPassword(password);
                  },
            showDivider: false,
          ),
        ],
      ),
    ];
  }

  List<Widget> _ready(
    BuildContext context,
    TelegramSyncState state,
    TelegramSyncController controller,
  ) {
    final l10n = context.l10n;
    final directionLabels = {
      TelegramSyncMode.upload: l10n.telegramDirectionUpload,
      TelegramSyncMode.download: l10n.telegramDirectionDownload,
      TelegramSyncMode.both: l10n.telegramDirectionBoth,
    };
    return [
      SettingsGroup(
        children: [
          SettingsItem(
            icon: Icons.folder_outlined,
            title: l10n.telegramMusicFolder,
            subtitle: state.folder.isEmpty
                ? l10n.telegramMusicFolderUnset
                : state.folder,
            onTap: state.syncing
                ? null
                : () async {
                    final path = Platform.isAndroid
                        // The Rust backend reads plain paths, not tree URIs.
                        // ignore: deprecated_member_use
                        ? await FilePicker.getDirectoryPath()
                        : await pickDesktopDirectoryPath();
                    if (path != null) await controller.setFolder(path);
                  },
          ),
          SettingsItem(
            icon: Icons.swap_vert,
            title: l10n.telegramDirection,
            subtitle: directionLabels[state.mode],
            onTap: state.syncing
                ? null
                : () async {
                    final picked = await showAppDialog<TelegramSyncMode>(
                      context: context,
                      builder: (dialog) => AppAlertDialog(
                        title: Text(l10n.telegramDirection),
                        content: Column(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            for (final mode in TelegramSyncMode.values)
                              ListTile(
                                title: Text(directionLabels[mode]!),
                                selected: mode == state.mode,
                                onTap: () => Navigator.pop(dialog, mode),
                              ),
                          ],
                        ),
                      ),
                    );
                    if (picked != null) await controller.setMode(picked);
                  },
            showDivider: false,
          ),
        ],
      ),
      Padding(
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
        child: state.syncing
            ? ExpressiveButton(
                tonal: true,
                onPressed: controller.cancelSync,
                icon: const Icon(Icons.stop),
                child: Text(l10n.telegramCancel),
              )
            : ExpressiveButton(
                onPressed: state.folder.isEmpty ? null : controller.startSync,
                icon: const Icon(Icons.cloud_sync_outlined),
                child: Text(l10n.telegramSyncNow),
              ),
      ),
      if (state.syncing) _progress(context, state),
      if (!state.syncing && state.finished && state.error == null)
        SettingsInfoCard(
          icon: state.failed == 0
              ? Icons.check_circle_outline
              : Icons.warning_amber,
          tone: state.failed == 0
              ? SettingsInfoTone.neutral
              : SettingsInfoTone.error,
          title: state.cancelled ? l10n.telegramStopped : null,
          message: l10n.telegramSummary(
            state.uploaded,
            state.downloaded,
            state.failed,
          ),
        ),
      if (state.failures.isNotEmpty) ...[
        SettingsSectionHeader(title: l10n.telegramFailedFiles),
        SettingsGroup(
          children: [
            for (final (i, failure) in state.failures.indexed)
              SettingsItem(
                icon: Icons.music_off_outlined,
                title: failure,
                showDivider: i < state.failures.length - 1,
              ),
          ],
        ),
      ],
      SettingsGroup(
        children: [
          SettingsItem(
            icon: Icons.logout,
            title: l10n.telegramSignOut,
            onTap: state.busy || state.syncing ? null : controller.signOut,
            showDivider: false,
          ),
        ],
      ),
    ];
  }

  Widget _progress(BuildContext context, TelegramSyncState state) {
    final l10n = context.l10n;
    final planned = state.plannedTotal;
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          LinearProgressIndicator(
            value: planned == 0 ? null : state.doneTotal / planned,
          ),
          const SizedBox(height: 8),
          Text(
            planned == 0
                ? l10n.telegramComparing
                : l10n.telegramProgress(state.doneTotal, planned),
          ),
          if (state.current.isNotEmpty)
            Text(
              l10n.telegramNowWorking(state.current),
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: Theme.of(context).textTheme.bodySmall,
            ),
        ],
      ),
    );
  }

  /// A one-field dialog; null when dismissed.
  Future<String?> _ask(
    BuildContext context, {
    required String title,
    required String label,
    String? hint,
    bool obscure = false,
    TextInputType? keyboardType,
  }) {
    final field = TextEditingController();
    return showAppDialog<String>(
      context: context,
      builder: (dialog) => AppAlertDialog(
        title: Text(title),
        content: TextField(
          controller: field,
          autofocus: true,
          obscureText: obscure,
          autocorrect: false,
          enableSuggestions: !obscure,
          keyboardType: keyboardType,
          decoration: InputDecoration(labelText: label, hintText: hint),
          onSubmitted: (value) => Navigator.pop(dialog, value),
        ),
        actions: [
          AppDialogAction(
            onPressed: () => Navigator.pop(dialog),
            child: Text(MaterialLocalizations.of(dialog).cancelButtonLabel),
          ),
          AppDialogAction(
            filled: true,
            onPressed: () => Navigator.pop(dialog, field.text),
            child: Text(MaterialLocalizations.of(dialog).okButtonLabel),
          ),
        ],
      ),
    );
  }
}
