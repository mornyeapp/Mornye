import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:mornye/l10n/l10n.dart';
import 'package:mornye/services/link/client/link_client_controller.dart';
import 'package:mornye/services/link/client/link_client_discovery.dart';
import 'package:mornye/services/link/client/link_client_pairing.dart';
import 'package:mornye/services/link/link_client_api.dart';
import 'package:mornye/widgets/app_action_button.dart';
import 'package:mornye/widgets/app_alert_dialog.dart';
import 'package:mornye/widgets/app_loading_indicator.dart';
import 'package:mornye/widgets/app_snack_bar.dart';

/// Accepts a discovered address without changing the playback destination.
/// Settings can also offer to follow future address changes.
class LinkNewAddressButton extends ConsumerStatefulWidget {
  const LinkNewAddressButton({
    super.key,
    required this.server,
    required this.found,
    required this.enabled,
    required this.enableAutoRediscovery,
  });

  final LinkServerRecord server;
  final LinkDiscoveredServer found;
  final bool enabled;
  final bool enableAutoRediscovery;

  @override
  ConsumerState<LinkNewAddressButton> createState() =>
      _LinkNewAddressButtonState();
}

class _LinkNewAddressButtonState extends ConsumerState<LinkNewAddressButton> {
  var _busy = false;

  Future<void> _find() async {
    if (_busy) return;
    setState(() => _busy = true);
    final controller = ref.read(linkClientControllerProvider.notifier);
    final server = widget.server;
    final found = widget.found;
    final enableAutoRediscovery = widget.enableAutoRediscovery;
    final l10n = context.l10n;
    try {
      final target = await controller.probe(
        found.host,
        found.port,
        expectedFingerprint: server.fingerprint,
      );
      if (!mounted || !widget.enabled) return;
      final reconnected = await controller.reconnectPaired(
        target,
        replacing: server,
        enableAutoRediscovery: enableAutoRediscovery,
      );
      if (!reconnected) {
        _message(l10n.linkIssueUnauthorized(server.name));
      }
    } on LinkPairingException catch (error) {
      if (!mounted || error.error == LinkPairingError.cancelled) return;
      if (error.error == LinkPairingError.certificateMismatch) {
        await showLinkCertificateWarning(context);
      } else {
        _message(switch (error.error) {
          LinkPairingError.localNetworkPermission =>
            l10n.networkErrorLocalPermission,
          LinkPairingError.incompatible => l10n.linkErrorIncompatible,
          LinkPairingError.timeout => l10n.linkErrorTimeout,
          _ => l10n.linkErrorUnreachable,
        });
      }
    } on Object {
      _message(l10n.linkRequestFailed(server.name));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  void _message(String message) {
    if (mounted) showAppSnackBar(context, content: Text(message));
  }

  @override
  Widget build(BuildContext context) {
    return AppActionButton(
      onPressed: widget.enabled && !_busy ? _find : null,
      icon: _busy
          ? const AppLoadingIndicator(size: 18)
          : const Icon(Icons.search),
      label: Text(
        widget.enableAutoRediscovery
            ? context.l10n.linkFindAutomatically
            : context.l10n.linkUseNewAddress,
      ),
      tonal: true,
    );
  }
}

Future<void> showLinkCertificateWarning(BuildContext context) =>
    showAppDialog<void>(
      context: context,
      builder: (context) => AppAlertDialog(
        icon: const Icon(Icons.gpp_maybe_outlined),
        title: Text(context.l10n.linkErrorCertificateTitle),
        content: Text(context.l10n.linkErrorCertificate),
        actions: [
          AppDialogAction(
            filled: true,
            onPressed: () => Navigator.of(context).pop(),
            child: Text(MaterialLocalizations.of(context).okButtonLabel),
          ),
        ],
      ),
    );
