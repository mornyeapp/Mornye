import 'dart:io';

import 'package:cupertino_ui/cupertino_ui.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';
import 'package:mornye/l10n/l10n.dart';
import 'package:mornye/services/link/client/link_client_pairing.dart';
import 'package:mornye/services/link/link_protocol.dart';
import 'package:mornye/theme/app_tokens.dart';
import 'package:mornye/theme/mornye_theme.dart';
import 'package:mornye/widgets/app_alert_dialog.dart';
import 'package:mornye/widgets/app_progress_indicator.dart';
import 'package:mornye/widgets/app_switch.dart';
import 'package:mornye/widgets/app_text_field.dart';
import 'package:mornye/widgets/settings_group.dart' show materialPhoneLayout;

/// The theme's field is filled in the dialog's own colour with no border, so
/// on a Material phone these fields draw the app's outlined field instead.
InputDecoration _linkFieldDecoration(
  BuildContext context, {
  String? label,
  String? hint,
}) {
  if (!materialPhoneLayout(context)) {
    return InputDecoration(
      labelText: label,
      hintText: hint,
      border: const OutlineInputBorder(),
    );
  }
  final scheme = Theme.of(context).colorScheme;
  final radius = BorderRadius.circular(context.tokens.radiusControl);
  OutlineInputBorder outline(Color color, double width) => OutlineInputBorder(
    borderRadius: radius,
    borderSide: BorderSide(color: color, width: width),
  );
  return InputDecoration(
    labelText: label,
    hintText: hint,
    filled: false,
    border: outline(scheme.outline, 1),
    enabledBorder: outline(scheme.outline, 1),
    disabledBorder: outline(scheme.onSurface.withValues(alpha: 0.12), 1),
    focusedBorder: outline(scheme.primary, 2),
    errorBorder: outline(scheme.error, 1),
    focusedErrorBorder: outline(scheme.error, 2),
  );
}

String linkPairingErrorMessage(AppLocalizations l10n, LinkPairingError error) =>
    switch (error) {
      LinkPairingError.badPin => l10n.linkErrorBadPin,
      LinkPairingError.pairingClosed => l10n.linkErrorPairingClosed,
      LinkPairingError.tooManyAttempts => l10n.linkErrorTooManyAttempts,
      LinkPairingError.requestDenied => l10n.linkPairRequestDenied,
      LinkPairingError.requestExpired => l10n.linkPairRequestExpired,
      LinkPairingError.cancelled => l10n.linkPairRequestCancelled,
      LinkPairingError.certificateMismatch => l10n.linkErrorCertificate,
      LinkPairingError.incompatible => l10n.linkErrorIncompatible,
      LinkPairingError.hostOutdated => l10n.linkErrorHostOutdated,
      LinkPairingError.invalidAddress => l10n.linkErrorInvalidAddress,
      LinkPairingError.localNetworkPermission =>
        l10n.networkErrorLocalPermission,
      LinkPairingError.unreachable => l10n.linkErrorUnreachable,
      LinkPairingError.timeout => l10n.linkErrorTimeout,
      LinkPairingError.failed => l10n.linkErrorFailed,
    };

/// How [LinkPairRequestDialog] closed, other than cancelled (null).
enum LinkPairRequestOutcome { paired, usePin }

/// Asks a host with `pair.request` to approve this phone and shows the code
/// to compare while it waits; "Use PIN instead" falls back to the PIN.
class LinkPairRequestDialog extends StatefulWidget {
  const LinkPairRequestDialog({
    super.key,
    required this.serverName,
    required this.shortFingerprint,
    required this.onPair,
  });

  final String serverName;

  /// The fingerprint's first 8 hex characters, shown on the host too.
  final String shortFingerprint;
  final Future<void> Function(LinkPairingCancellation cancellation) onPair;

  @override
  State<LinkPairRequestDialog> createState() => _LinkPairRequestDialogState();
}

class _LinkPairRequestDialogState extends State<LinkPairRequestDialog> {
  var _cancellation = LinkPairingCancellation();
  LinkPairingError? _error;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => _pair());
  }

  @override
  void dispose() {
    // Closing the dialog any other way (Back, a route change) must not leave
    // the request waiting: a later approval would pair this phone unseen.
    _cancellation.cancel();
    super.dispose();
  }

  Future<void> _pair() async {
    if (!mounted) return;
    final cancellation = _cancellation;
    try {
      await widget.onPair(cancellation);
      if (mounted) Navigator.of(context).pop(LinkPairRequestOutcome.paired);
    } on LinkPairingException catch (error) {
      if (!mounted || cancellation.isCancelled) return;
      setState(() => _error = error.error);
    } on Object {
      if (!mounted || cancellation.isCancelled) return;
      setState(() => _error = LinkPairingError.failed);
    }
  }

  void _retry() {
    setState(() {
      _cancellation = LinkPairingCancellation();
      _error = null;
    });
    _pair();
  }

  void _close([LinkPairRequestOutcome? outcome]) {
    _cancellation.cancel();
    Navigator.of(context).pop(outcome);
  }

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final theme = Theme.of(context);
    final error = _error;
    return AppAlertDialog(
      title: Text(l10n.linkPinTitle(widget.serverName)),
      content: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (error == null) ...[
            Text(
              l10n.linkPairRequestPending(
                widget.serverName,
                widget.shortFingerprint,
              ),
            ),
            const SizedBox(height: 16),
            const AppProgressIndicator.linear(),
          ] else
            Text(
              linkPairingErrorMessage(l10n, error),
              style: theme.textTheme.bodyMedium?.copyWith(
                color: theme.colorScheme.error,
              ),
            ),
        ],
      ),
      actions: error == null
          ? [
              AppDialogAction(
                onPressed: _close,
                child: Text(l10n.dialogCancel),
              ),
              AppDialogAction(
                onPressed: () => _close(LinkPairRequestOutcome.usePin),
                child: Text(l10n.linkPairUsePin),
              ),
            ]
          : [
              AppDialogAction(onPressed: _close, child: Text(l10n.dialogClose)),
              AppDialogAction(
                filled: true,
                onPressed: _retry,
                child: Text(l10n.dialogRetry),
              ),
            ],
    );
  }
}

/// Host and port from what someone typed: `192.168.1.20`, `host:47710`,
/// `https://[fe80::2]:47710/` and the like. [portInput] is used when the
/// address carries no port. Null when either part is unusable.
({String host, int port})? linkParseManualAddress(
  String hostInput,
  String portInput,
) {
  var text = hostInput.trim().replaceFirst(
    RegExp(r'^[a-z]+://', caseSensitive: false),
    '',
  );
  final slash = text.indexOf('/');
  if (slash >= 0) text = text.substring(0, slash);
  String host;
  String? port;
  final bracketed = RegExp(r'^\[([^\]]+)\](?::(\d+))?$').firstMatch(text);
  if (bracketed != null) {
    host = bracketed[1]!;
    port = bracketed[2];
  } else if (RegExp(r'^[^:]+:\d+$').hasMatch(text)) {
    final colon = text.lastIndexOf(':');
    host = text.substring(0, colon);
    port = text.substring(colon + 1);
  } else {
    host = text;
  }
  host = host.trim();
  final parsedPort = int.tryParse((port ?? portInput).trim());
  if (host.isEmpty ||
      parsedPort == null ||
      parsedPort < 1 ||
      parsedPort > 65535 ||
      host.contains(RegExp(r'[\s@/?#]')) ||
      (host.contains(':') && InternetAddress.tryParse(host) == null)) {
    return null;
  }
  return (host: host, port: parsedPort);
}

/// Asks for the desktop's PIN and pairs. [onSubmit] answers null on success,
/// which pops `true`, or the error to show while the dialog stays open.
class LinkPinDialog extends StatefulWidget {
  const LinkPinDialog({
    super.key,
    required this.serverName,
    required this.shortFingerprint,
    required this.pairingOpen,
    required this.onSubmit,
  });

  static const fieldKey = ValueKey('link-pin-field');

  final String serverName;

  /// The fingerprint's first 8 hex characters, shown on the desktop too.
  final String shortFingerprint;

  /// Whether the desktop reported an open pairing window.
  final bool pairingOpen;
  final Future<LinkPairingError?> Function(String pin) onSubmit;

  @override
  State<LinkPinDialog> createState() => _LinkPinDialogState();
}

class _LinkPinDialogState extends State<LinkPinDialog> {
  final _pin = TextEditingController();
  var _busy = false;
  LinkPairingError? _error;

  bool get _complete => RegExp(r'^\d{6}$').hasMatch(_pin.text);

  @override
  void dispose() {
    _pin.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    if (!_complete || _busy) return;
    setState(() {
      _busy = true;
      _error = null;
    });
    final error = await widget.onSubmit(_pin.text);
    if (!mounted) return;
    if (error == null) {
      Navigator.of(context).pop(true);
      return;
    }
    setState(() {
      _busy = false;
      _error = error;
      if (error == LinkPairingError.badPin) _pin.clear();
    });
  }

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final theme = Theme.of(context);
    final formatters = [
      FilteringTextInputFormatter.digitsOnly,
      LengthLimitingTextInputFormatter(6),
    ];
    final pinStyle = theme.textTheme.headlineSmall?.copyWith(
      letterSpacing: 8,
      fontFeatures: const [FontFeature.tabularFigures()],
    );
    final field = context.isMornye
        ? CupertinoTextField(
            key: LinkPinDialog.fieldKey,
            controller: _pin,
            enabled: !_busy,
            autofocus: true,
            placeholder: l10n.linkPinField,
            keyboardType: TextInputType.number,
            inputFormatters: formatters,
            autofillHints: const [AutofillHints.oneTimeCode],
            textAlign: TextAlign.center,
            style: pinStyle,
            padding: const EdgeInsets.all(12),
            onChanged: (_) => setState(() {}),
            onSubmitted: (_) => _submit(),
          )
        : Semantics(
            label: l10n.linkPinField,
            child: TextField(
              key: LinkPinDialog.fieldKey,
              controller: _pin,
              enabled: !_busy,
              autofocus: true,
              keyboardType: TextInputType.number,
              inputFormatters: formatters,
              autofillHints: const [AutofillHints.oneTimeCode],
              textAlign: TextAlign.center,
              style: pinStyle,
              decoration: _linkFieldDecoration(
                context,
                label: l10n.linkPinField,
              ),
              onChanged: (_) => setState(() {}),
              onSubmitted: (_) => _submit(),
            ),
          );
    final note = theme.textTheme.bodySmall?.copyWith(
      color: theme.colorScheme.onSurfaceVariant,
    );
    return AppAlertDialog(
      title: Text(l10n.linkPinTitle(widget.serverName)),
      content: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(l10n.linkPinMessage),
          const SizedBox(height: 16),
          field,
          const SizedBox(height: 12),
          Text(l10n.linkPinCode(widget.shortFingerprint), style: note),
          if (!widget.pairingOpen) ...[
            const SizedBox(height: 8),
            Text(l10n.linkPinNotOpen, style: note),
          ],
          if (_error case final error?) ...[
            const SizedBox(height: 12),
            Text(
              linkPairingErrorMessage(l10n, error),
              style: theme.textTheme.bodyMedium?.copyWith(
                color: theme.colorScheme.error,
              ),
            ),
          ],
          if (_busy) ...[
            const SizedBox(height: 12),
            const AppProgressIndicator.linear(),
          ],
        ],
      ),
      actions: [
        AppDialogAction(
          onPressed: _busy ? null : () => Navigator.of(context).pop(false),
          child: Text(l10n.dialogCancel),
        ),
        AppDialogAction(
          filled: true,
          onPressed: _busy || !_complete ? null : _submit,
          child: Text(l10n.linkPair),
        ),
      ],
    );
  }
}

/// Edits this host's user-selected public HTTPS origin. A host advertisement
/// only pre-fills the field and never activates itself. Pops the normalized
/// address, '' to remove it, or null when cancelled.
class LinkPublicUrlDialog extends StatefulWidget {
  const LinkPublicUrlDialog({
    super.key,
    required this.currentAddress,
    required this.suggestedAddress,
  });

  static const fieldKey = ValueKey('link-public-url');

  final String? currentAddress;
  final String? suggestedAddress;

  @override
  State<LinkPublicUrlDialog> createState() => _LinkPublicUrlDialogState();
}

class _LinkPublicUrlDialogState extends State<LinkPublicUrlDialog> {
  static const _example = 'https://music.example.net';

  late final TextEditingController _address = TextEditingController(
    text: widget.currentAddress ?? widget.suggestedAddress ?? '',
  );
  var _invalid = false;

  @override
  void dispose() {
    _address.dispose();
    super.dispose();
  }

  void _submit() {
    final value = _address.text.trim();
    final normalized = value.isEmpty ? '' : linkPublicUrl(value);
    if (normalized == null) {
      setState(() => _invalid = true);
      return;
    }
    Navigator.of(context).pop(normalized);
  }

  Widget _field() {
    if (context.isMornye) {
      return CupertinoTextField(
        key: LinkPublicUrlDialog.fieldKey,
        autofocus: true,
        controller: _address,
        placeholder: _example,
        keyboardType: TextInputType.url,
        autocorrect: false,
        enableSuggestions: false,
        padding: const EdgeInsets.all(12),
        textInputAction: TextInputAction.done,
        onSubmitted: (_) => _submit(),
      );
    }
    return AppTextField(
      key: LinkPublicUrlDialog.fieldKey,
      autofocus: true,
      controller: _address,
      hint: _example,
      keyboardType: TextInputType.url,
      autocorrect: false,
      outlined: true,
      textInputAction: TextInputAction.done,
      onSubmitted: (_) => _submit(),
      decoration: _linkFieldDecoration(context, hint: _example),
    );
  }

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final theme = Theme.of(context);
    final current = widget.currentAddress;
    final suggested = widget.suggestedAddress;
    return AppAlertDialog(
      title: Text(l10n.linkPublicUrlTitle),
      content: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          _field(),
          if (_invalid) ...[
            const SizedBox(height: 12),
            Text(
              l10n.linkPublicUrlError,
              style: theme.textTheme.bodyMedium?.copyWith(
                color: theme.colorScheme.error,
              ),
            ),
          ],
          // Without a saved address the suggestion is already in the field.
          if (current != null && suggested != null && suggested != current) ...[
            const SizedBox(height: 12),
            Text(
              l10n.linkPublicUrlSuggested(suggested),
              style: theme.textTheme.bodyMedium?.copyWith(
                color: theme.colorScheme.onSurfaceVariant,
              ),
            ),
          ],
        ],
      ),
      actions: [
        AppDialogAction(
          onPressed: () => Navigator.of(context).pop(),
          child: Text(l10n.dialogCancel),
        ),
        if (current != null)
          AppDialogAction(
            isDestructive: true,
            onPressed: () => Navigator.of(context).pop(''),
            child: Text(l10n.dialogRemove),
          ),
        AppDialogAction(
          filled: true,
          onPressed: _submit,
          child: Text(l10n.dialogSave),
        ),
      ],
    );
  }
}

/// Asks for a desktop's address and port, for networks without mDNS and
/// emulators. Pops the parsed address, or null when cancelled.
class LinkManualAddDialog extends StatefulWidget {
  const LinkManualAddDialog({super.key});

  static const hostKey = ValueKey('link-manual-host');
  static const portKey = ValueKey('link-manual-port');

  @override
  State<LinkManualAddDialog> createState() => _LinkManualAddDialogState();
}

class _LinkManualAddDialogState extends State<LinkManualAddDialog> {
  final _host = TextEditingController();
  final _port = TextEditingController(text: '$linkPortFirst');
  var _invalid = false;

  @override
  void dispose() {
    _host.dispose();
    _port.dispose();
    super.dispose();
  }

  void _submit() {
    final address = linkParseManualAddress(_host.text, _port.text);
    if (address == null) {
      setState(() => _invalid = true);
      return;
    }
    Navigator.of(context).pop(address);
  }

  Widget _field(
    Key key,
    TextEditingController controller,
    String label, {
    required TextInputType keyboardType,
    String? hint,
    bool last = false,
  }) {
    if (context.isMornye) {
      return CupertinoTextField(
        key: key,
        controller: controller,
        placeholder: hint ?? label,
        keyboardType: keyboardType,
        autocorrect: false,
        enableSuggestions: false,
        padding: const EdgeInsets.all(12),
        textInputAction: last ? TextInputAction.done : TextInputAction.next,
        onSubmitted: last ? (_) => _submit() : null,
      );
    }
    return AppTextField(
      key: key,
      controller: controller,
      label: label,
      hint: hint,
      keyboardType: keyboardType,
      autocorrect: false,
      outlined: true,
      textInputAction: last ? TextInputAction.done : TextInputAction.next,
      onSubmitted: last ? (_) => _submit() : null,
      decoration: _linkFieldDecoration(context, label: label, hint: hint),
    );
  }

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final theme = Theme.of(context);
    return AppAlertDialog(
      title: Text(l10n.linkAddManually),
      content: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(l10n.linkManualMessage),
          const SizedBox(height: 16),
          _field(
            LinkManualAddDialog.hostKey,
            _host,
            l10n.linkManualHost,
            hint: '192.168.1.20',
            keyboardType: TextInputType.url,
          ),
          const SizedBox(height: 12),
          _field(
            LinkManualAddDialog.portKey,
            _port,
            l10n.linkManualPort,
            keyboardType: TextInputType.number,
            last: true,
          ),
          if (_invalid) ...[
            const SizedBox(height: 12),
            Text(
              l10n.linkErrorInvalidAddress,
              style: theme.textTheme.bodyMedium?.copyWith(
                color: theme.colorScheme.error,
              ),
            ),
          ],
        ],
      ),
      actions: [
        AppDialogAction(
          onPressed: () => Navigator.of(context).pop(),
          child: Text(l10n.dialogCancel),
        ),
        AppDialogAction(
          filled: true,
          onPressed: _submit,
          child: Text(l10n.linkContinue),
        ),
      ],
    );
  }
}

/// Confirms forgetting [name]. Pops whether its music should leave Library
/// too, or null when cancelled.
class LinkForgetDialog extends StatefulWidget {
  const LinkForgetDialog({super.key, required this.name});

  final String name;

  @override
  State<LinkForgetDialog> createState() => _LinkForgetDialogState();
}

class _LinkForgetDialogState extends State<LinkForgetDialog> {
  var _removeLibrary = true;

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final error = Theme.of(context).colorScheme.error;
    return AppAlertDialog(
      title: Text(l10n.linkForgetTitle(widget.name)),
      content: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(l10n.linkForgetMessage),
          const SizedBox(height: 12),
          MergeSemantics(
            child: Row(
              children: [
                Expanded(child: Text(l10n.linkForgetRemoveLibrary)),
                const SizedBox(width: 12),
                AppSwitch(
                  value: _removeLibrary,
                  semanticLabel: l10n.linkForgetRemoveLibrary,
                  onChanged: (value) => setState(() => _removeLibrary = value),
                ),
              ],
            ),
          ),
        ],
      ),
      actions: [
        AppDialogAction(
          onPressed: () => Navigator.of(context).pop(),
          child: Text(l10n.dialogCancel),
        ),
        AppDialogAction(
          isDestructive: true,
          style: TextButton.styleFrom(foregroundColor: error),
          onPressed: () => Navigator.of(context).pop(_removeLibrary),
          child: Text(l10n.linkForget),
        ),
      ],
    );
  }
}
