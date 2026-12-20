import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:mornye/l10n/l10n.dart';
import 'package:mornye/providers/music_player_provider.dart';
import 'package:mornye/services/playback_webhook_service.dart';
import 'package:mornye/widgets/app_alert_dialog.dart';
import 'package:mornye/widgets/app_text_field.dart';
import 'package:mornye/widgets/settings_group.dart';

class PlaybackWebhookSettings extends ConsumerWidget {
  const PlaybackWebhookSettings({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final service = ref.read(musicPlayerRuntimeProvider).playbackWebhook;
    final l10n = context.l10n;
    return ListenableBuilder(
      listenable: Listenable.merge([service.enabled, service.url]),
      builder: (context, _) {
        final enabled = service.enabled.value;
        return SettingsGroup(
          children: [
            SettingsSwitchItem(
              icon: Icons.webhook_outlined,
              title: l10n.playbackWebhookTitle,
              subtitle: l10n.playbackWebhookDescription,
              value: enabled,
              onChanged: service.url.value.isEmpty
                  ? (_) => _configure(context, service)
                  : (value) => _setEnabled(context, service, value),
            ),
            SettingsItem(
              icon: Icons.settings_ethernet_outlined,
              title: l10n.playbackWebhookConfigure,
              subtitle: service.url.value.isEmpty
                  ? l10n.playbackWebhookConfigureDescription
                  : service.url.value,
              onTap: () => _configure(context, service),
              showDivider: false,
            ),
          ],
        );
      },
    );
  }

  Future<void> _setEnabled(
    BuildContext context,
    PlaybackWebhookService service,
    bool value,
  ) async {
    try {
      await service.setEnabled(value);
    } on Object {
      if (context.mounted) await _showSaveError(context);
    }
  }

  Future<void> _showSaveError(BuildContext context) async {
    if (!context.mounted) return;
    final l10n = context.l10n;
    await showAppDialog<void>(
      context: context,
      builder: (context) => AppAlertDialog(
        title: Text(l10n.playbackWebhookTitle),
        content: Text(l10n.playbackWebhookSaveError),
        actions: [
          AppDialogAction(
            onPressed: () => Navigator.pop(context),
            child: Text(l10n.dialogClose),
          ),
        ],
      ),
    );
  }

  Future<void> _configure(
    BuildContext context,
    PlaybackWebhookService service,
  ) async {
    final saved = await showAppDialog<bool>(
      context: context,
      builder: (_) => _PlaybackWebhookDialog(service: service),
    );
    if (saved != true) return;
    try {
      await service.setEnabled(true);
    } on Object {
      if (context.mounted) await _showSaveError(context);
    }
  }
}

class _PlaybackWebhookDialog extends StatefulWidget {
  const _PlaybackWebhookDialog({required this.service});

  final PlaybackWebhookService service;

  @override
  State<_PlaybackWebhookDialog> createState() => _PlaybackWebhookDialogState();
}

class _PlaybackWebhookDialogState extends State<_PlaybackWebhookDialog> {
  late final _endpoint = TextEditingController(text: widget.service.url.value);
  final _token = TextEditingController();
  String? _endpointError;

  @override
  void dispose() {
    _endpoint.dispose();
    _token.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    final l10n = context.l10n;
    if (normalizePlaybackWebhookUrl(_endpoint.text) == null) {
      setState(() => _endpointError = l10n.playbackWebhookInvalidUrl);
      return;
    }
    try {
      await widget.service.save(
        endpoint: _endpoint.text,
        token: _token.text.isEmpty ? null : _token.text,
      );
      if (mounted) Navigator.pop(context, true);
    } on Object {
      if (mounted) {
        setState(() => _endpointError = l10n.playbackWebhookSaveError);
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    return AppAlertDialog(
      title: Text(l10n.playbackWebhookTitle),
      content: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(l10n.playbackWebhookDialogDescription),
          const SizedBox(height: 16),
          AppTextField(
            controller: _endpoint,
            label: l10n.playbackWebhookUrl,
            hint: 'https://example.com/playback',
            errorText: _endpointError,
            keyboardType: TextInputType.url,
            textInputAction: TextInputAction.next,
            autocorrect: false,
            onChanged: (_) {
              if (_endpointError != null) {
                setState(() => _endpointError = null);
              }
            },
          ),
          const SizedBox(height: 12),
          TextField(
            controller: _token,
            obscureText: true,
            autocorrect: false,
            enableSuggestions: false,
            enableIMEPersonalizedLearning: false,
            decoration: InputDecoration(
              labelText: l10n.playbackWebhookToken,
              helperText: l10n.playbackWebhookTokenKeep,
            ),
            textInputAction: TextInputAction.done,
            onSubmitted: (_) => _save(),
          ),
        ],
      ),
      actions: [
        AppDialogAction(
          onPressed: () => Navigator.pop(context),
          child: Text(l10n.dialogCancel),
        ),
        AppDialogAction(onPressed: _save, child: Text(l10n.dialogSave)),
      ],
    );
  }
}
