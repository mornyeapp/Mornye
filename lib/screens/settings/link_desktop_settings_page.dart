import 'dart:async';

import 'package:cupertino_ui/cupertino_ui.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';
import 'package:mornye/l10n/l10n.dart';
import 'package:mornye/providers/settings_provider.dart';
import 'package:mornye/screens/settings/desk/desk_devices_options.dart';
import 'package:mornye/screens/settings/link_device_permissions_page.dart';
import 'package:mornye/services/link/desktop/link_desktop_backend.dart';
import 'package:mornye/services/link/desktop/link_desktop_host.dart';
import 'package:mornye/theme/app_tokens.dart';
import 'package:mornye/widgets/app_alert_dialog.dart';
import 'package:mornye/widgets/app_icon.dart';
import 'package:mornye/widgets/app_icon_button.dart';
import 'package:mornye/widgets/app_snack_bar.dart';
import 'package:mornye/widgets/beta_badge.dart';
import 'package:mornye/widgets/desktop/link_text_input_dialog.dart';
import 'package:mornye/widgets/link/link_pairing_digits.dart';
import 'package:mornye/widgets/link/link_pairing_qr.dart';
import 'package:mornye/widgets/link/link_row_action.dart';
import 'package:mornye/widgets/link/link_transfers_view.dart';
import 'package:mornye/widgets/settings_form.dart';
import 'package:mornye/widgets/settings_group.dart';
import 'package:mornye/widgets/settings_page_frame.dart';
import 'package:mornye/widgets/settings_reveal_group.dart';

/// The username third-party Subsonic apps enter; the server accepts any.
const linkSubsonicUsername = 'mornye';

/// Desktop settings for Mornye Link: share the Library with the phone app,
/// pair phones, remove them, follow the songs copied with them and mint
/// keys for other Subsonic apps.
class LinkDesktopSettingsPage extends ConsumerWidget {
  const LinkDesktopSettingsPage({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    if (materialRefreshedLayout(context)) return const DeskDevicesOptions();
    final l10n = context.l10n;
    final host = ref.watch(linkDesktopHostProvider);
    final notifier = ref.read(linkDesktopHostProvider.notifier);
    final server = host.server;
    final phones = [
      for (final device in host.devices)
        if (!device.isSubsonicApp) device,
    ];
    final apps = [
      for (final device in host.devices)
        if (device.isSubsonicApp) device,
    ];

    return SettingsPageFrame(
      title: l10n.linkDesktopSettingsTitle,
      slivers: [
        SliverToBoxAdapter(
          child: SettingsGroup(
            children: [
              SettingsSwitchItem(
                key: const ValueKey('link-enable'),
                icon: Icons.phone_android,
                title: l10n.linkDesktopEnableTitle,
                titleTrailing: const BetaBadge(),
                subtitle: _status(context, host),
                value: host.enabled,
                onChanged: (enabled) => unawaited(notifier.setEnabled(enabled)),
                showDivider: false,
              ),
            ],
          ),
        ),
        SliverToBoxAdapter(
          child: SettingsRevealSlot(
            child: host.phase == LinkHostPhase.failed
                ? SettingsInfoCard(
                    tone: SettingsInfoTone.error,
                    icon: Icons.error_outline,
                    message: l10n.linkDesktopStatusFailed(
                      l10n.errorMessage(host.error),
                    ),
                    action: SettingsFormPushButton(
                      title: l10n.dialogRetry,
                      onPressed: () => unawaited(notifier.retry()),
                    ),
                  )
                : null,
          ),
        ),
        SliverToBoxAdapter(
          child: SettingsRevealSlot(
            child: host.enabled && host.phase != LinkHostPhase.failed
                ? SettingsInfoCard(
                    key: const ValueKey('link-firewall-hint'),
                    icon: Icons.security_outlined,
                    message: l10n.linkDesktopFirewallHint,
                  )
                : null,
          ),
        ),
        ...settingsSectionSlivers(
          title: l10n.linkDesktopSectionComputer,
          children: linkHostInfoRows(context, ref, host),
        ),
        // Paired devices stay listed, and removable, while the server is
        // off; pairing and new keys need it running.
        SliverToBoxAdapter(
          child: SettingsRevealSlot.section(
            visible: server != null || phones.isNotEmpty,
            title: l10n.linkDesktopSectionPhones,
            children: linkHostPhoneRows(
              context,
              ref,
              host,
              pairing: [
                SettingsSwitchItem(
                  key: const ValueKey('link-trust-network'),
                  icon: Icons.wifi_lock,
                  title: l10n.linkDesktopTrustNetworkTitle,
                  subtitle: l10n.linkDesktopTrustNetworkSubtitle,
                  value: host.trustNetwork,
                  onChanged: (trust) =>
                      unawaited(notifier.setTrustNetwork(trust)),
                ),
              ],
              more: [
                SettingsSwitchItem(
                  key: const ValueKey('link-hide-disconnected'),
                  icon: Icons.visibility_off,
                  title: l10n.linkHideDisconnectedTitle,
                  subtitle: l10n.linkHideDisconnectedSubtitle,
                  value: ref.watch(
                    settingsProvider.select((s) => s.linkHideDisconnectedSongs),
                  ),
                  onChanged: ref
                      .read(settingsProvider.notifier)
                      .setLinkHideDisconnectedSongs,
                ),
                const LinkTransfersSettingsItem(),
              ],
            ),
          ),
        ),
        SliverToBoxAdapter(
          child: SettingsRevealSlot.section(
            visible: server != null || apps.isNotEmpty,
            title: l10n.linkDesktopSectionOtherApps,
            children: [
              if (server != null)
                SettingsItem(
                  key: const ValueKey('link-add-app'),
                  icon: Icons.vpn_key_outlined,
                  title: l10n.linkDesktopAddSubsonicApp,
                  subtitle: l10n.linkDesktopAddSubsonicAppSubtitle,
                  onTap: () => unawaited(linkHostAddApp(context, ref)),
                  showDivider: apps.isNotEmpty,
                ),
              for (final device in apps)
                _DeviceRow(device: device, showDivider: device != apps.last),
            ],
          ),
        ),
      ],
    );
  }

  String _status(BuildContext context, LinkDesktopHostState host) =>
      host.enabled
      ? linkHostStatus(context, host)
      : context.l10n.linkDesktopEnableSubtitle;
}

/// Asks for a name and shows the key a Subsonic app of that name gets.
Future<void> linkHostAddApp(BuildContext context, WidgetRef ref) async {
  final l10n = context.l10n;
  final name = await showLinkTextInputDialog(
    context,
    title: l10n.linkDesktopAddSubsonicApp,
    label: l10n.linkDesktopAppName,
    confirmLabel: l10n.linkDesktopCreateKey,
    maxLength: 63,
  );
  if (name == null || !context.mounted) return;
  final LinkAppKey key;
  try {
    key = await ref.read(linkDesktopHostProvider.notifier).createAppKey(name);
  } on Object catch (error) {
    if (context.mounted) _toastError(context, error);
    return;
  }
  if (!context.mounted) return;
  final urls = ref.read(linkDesktopHostProvider).server?.urls ?? const [];
  await showAppDialog<void>(
    context: context,
    builder: (context) =>
        _AppKeyDialog(name: name, urls: urls, apiKey: key.apiKey),
  );
}

/// The running host's state for its switch: on with the phones connected,
/// starting, or why it failed.
String linkHostStatus(BuildContext context, LinkDesktopHostState host) {
  final l10n = context.l10n;
  return switch (host.phase) {
    LinkHostPhase.running => l10n.linkDesktopStatusRunning(host.clients.length),
    LinkHostPhase.failed => l10n.linkDesktopStatusFailed(
      l10n.errorMessage(host.error),
    ),
    LinkHostPhase.starting ||
    LinkHostPhase.stopped => l10n.linkDesktopStatusStarting,
  };
}

/// A USB adapter can appear without changing the default network. Only
/// follow addresses while the host page or its pairing dialog is in use.
final linkHostAddressesProvider = Provider.autoDispose<void>((ref) {
  final host = ref.watch(linkDesktopHostProvider.notifier);
  Timer? timer;
  Future<void> refresh() async {
    final lifecycle = WidgetsBinding.instance.lifecycleState;
    // A desktop window can stay visible when system settings take focus.
    if (lifecycle == null ||
        lifecycle == AppLifecycleState.resumed ||
        lifecycle == AppLifecycleState.inactive) {
      await host.refreshAddresses();
    }
    if (ref.mounted) timer = Timer(const Duration(seconds: 5), refresh);
  }

  unawaited(refresh());
  ref.onDispose(() => timer?.cancel());
});

/// This device's rows on a Link host page: its name, and while the server
/// runs its address, security code and the songs it shares. [phone] words
/// them for a phone shared with other phones.
List<Widget> linkHostInfoRows(
  BuildContext context,
  WidgetRef ref,
  LinkDesktopHostState host, {
  bool phone = false,
}) {
  final l10n = context.l10n;
  final server = host.server;
  if (server != null) ref.watch(linkHostAddressesProvider);
  return [
    SettingsItem(
      key: const ValueKey('link-name'),
      icon: phone ? Icons.phone_android : Icons.computer,
      title: l10n.linkDesktopDeviceName,
      subtitle: host.name,
      onTap: () => unawaited(linkHostRename(context, ref, phone: phone)),
      showDivider: server != null,
    ),
    if (server != null) ...[
      SettingsItem(
        icon: Icons.lan_outlined,
        title: l10n.linkDesktopAddress,
        subtitle: server.urls.join('\n'),
        trailing: server.urls.isEmpty
            ? null
            : _CopyButton(
                label: l10n.linkDesktopAddress,
                value: server.urls.first,
              ),
      ),
      SettingsItem(
        key: const ValueKey('link-security-code'),
        icon: Icons.security_outlined,
        title: l10n.linkDesktopSecurityCode,
        subtitle: phone
            ? l10n.linkPhoneHostSecurityCodeHint
            : l10n.linkDesktopSecurityCodeHint,
        trailing: Text(
          linkGroupedCode(server.shortFingerprint),
          style: Theme.of(context).textTheme.bodyLarge?.copyWith(
            fontFeatures: const [FontFeature.tabularFigures()],
          ),
        ),
        showDivider: host.catalogSongs != null,
      ),
      if (host.catalogSongs != null)
        SettingsItem(
          icon: Icons.library_music_outlined,
          title: l10n.linkDesktopCatalogSongs(host.catalogSongs!),
          showDivider: false,
        ),
    ],
  ];
}

/// The paired phones on a Link host page: Pair a phone while the server
/// runs and the rows in [pairing], then each phone with Remove and the rows
/// in [more], or a note that none is paired. [phone] words them for a phone
/// shared with other phones.
List<Widget> linkHostPhoneRows(
  BuildContext context,
  WidgetRef ref,
  LinkDesktopHostState host, {
  bool phone = false,
  List<Widget> pairing = const [],
  List<Widget> more = const [],
}) {
  final l10n = context.l10n;
  final phones = [
    for (final device in host.devices)
      if (!device.isSubsonicApp) device,
  ];
  return [
    if (host.server != null)
      SettingsItem(
        key: const ValueKey('link-pair'),
        icon: Icons.add,
        showIconInMornye: phone,
        title: l10n.linkDesktopPairPhone,
        subtitle: phone
            ? l10n.linkPhoneHostPairSubtitle
            : l10n.linkDesktopPairPhoneSubtitle,
        onTap: () => unawaited(linkHostPair(context, ref, phone: phone)),
      ),
    ...pairing,
    if (phones.isEmpty)
      SettingsItem(title: l10n.linkDesktopNoDevices, showDivider: false)
    else ...[
      for (final device in phones)
        _DeviceRow(
          device: device,
          phone: phone,
          showDivider: more.isNotEmpty || device != phones.last,
        ),
      ...more,
    ],
  ];
}

/// Asks for a new name for this device; a running server restarts under it.
Future<void> linkHostRename(
  BuildContext context,
  WidgetRef ref, {
  bool phone = false,
}) async {
  final l10n = context.l10n;
  final name = await showLinkTextInputDialog(
    context,
    title: l10n.linkDesktopDeviceName,
    label: l10n.linkDesktopDeviceName,
    hint: phone ? l10n.linkPhoneHostNameHint : l10n.linkDesktopDeviceNameHint,
    confirmLabel: l10n.dialogSave,
    initialValue: ref.read(linkDesktopHostProvider).name,
    maxLength: 63,
  );
  if (name == null) return;
  await ref.read(linkDesktopHostProvider.notifier).setName(name);
}

/// Opens a pairing window and shows its PIN until a phone pairs, the window
/// closes or the owner cancels.
Future<void> linkHostPair(
  BuildContext context,
  WidgetRef ref, {
  bool phone = false,
}) async {
  final l10n = context.l10n;
  final notifier = ref.read(linkDesktopHostProvider.notifier);
  final LinkPairingWindow window;
  try {
    window = await notifier.beginPairing();
  } on Object {
    if (context.mounted) _toast(context, l10n.linkDesktopPairFailed);
    return;
  }
  if (!context.mounted) return;
  final outcome = await showAppDialog<LinkPairingEvent>(
    context: context,
    barrierDismissible: false,
    builder: (context) => LinkDesktopPairingDialog(
      window: window,
      events: notifier.pairingEvents(),
      phone: phone,
    ),
  );
  if (outcome == null) {
    await notifier.endPairing();
    return;
  }
  final message = switch (outcome) {
    LinkPairedEvent(:final name) => l10n.linkDesktopPaired(name),
    LinkPairingEndedEvent(reason: LinkPairingEndReason.expired) =>
      l10n.linkDesktopPairExpired,
    LinkPairingEndedEvent(reason: LinkPairingEndReason.attempts) =>
      l10n.linkDesktopPairAttempts,
    LinkPairingEndedEvent() => null,
  };
  if (message != null && context.mounted) _toast(context, message);
}

/// Whether [device] is connected, or when it last was, and whether it may
/// do less than all.
String linkHostDeviceStatus(
  BuildContext context,
  LinkPairedDevice device, {
  bool phone = false,
  bool? connected,
}) {
  final l10n = context.l10n;
  final locale = Localizations.localeOf(context).toLanguageTag();
  final status = connected ?? device.connected
      ? l10n.linkDesktopDeviceConnected
      : device.lastSeenMs > 0
      ? l10n.linkDesktopDeviceLastSeen(
          DateFormat.yMMMd(locale).add_jm().format(
            DateTime.fromMillisecondsSinceEpoch(device.lastSeenMs),
          ),
        )
      : l10n.linkDesktopDeviceNeverSeen;
  return [
    if (device.isSubsonicApp) l10n.linkDesktopSubsonicApp,
    status,
    if (linkDeviceLimited(l10n, device, phone: phone))
      l10n.linkPermissionsLimited,
  ].join(' · ');
}

/// A paired phone or Subsonic app with its status and a remove button. On a
/// phone the button matches the other device rows of its Link page.
class _DeviceRow extends ConsumerWidget {
  const _DeviceRow({
    required this.device,
    required this.showDivider,
    this.phone = false,
  });

  final LinkPairedDevice device;
  final bool showDivider;
  final bool phone;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = context.l10n;
    final name = device.name.isEmpty ? l10n.linkDeviceUnnamed : device.name;
    void revoke() =>
        unawaited(linkHostRevoke(context, ref, device, phone: phone));
    return SettingsItem(
      key: ValueKey('link-device-${device.deviceId}'),
      icon: device.isSubsonicApp ? Icons.vpn_key_outlined : Icons.phone_android,
      showIconInMornye: phone,
      title: name,
      subtitle: linkHostDeviceStatus(context, device, phone: phone),
      showDivider: showDivider,
      // The device's page holds its permissions and Remove.
      onTap: () =>
          unawaited(showLinkDevicePermissions(context, device, phone: phone)),
      trailing: phone
          ? LinkRowAction(
              key: ValueKey('link-revoke-${device.deviceId}'),
              tooltip: l10n.linkDesktopRevoke,
              icon: Icons.link_off,
              cupertinoIcon: CupertinoIcons.minus_circle,
              onPressed: revoke,
            )
          : AppIconButton(
              key: ValueKey('link-revoke-${device.deviceId}'),
              tooltip: l10n.linkDesktopRevoke,
              icon: AppIcon.adaptive(Icons.delete_outline, size: 22),
              onPressed: revoke,
            ),
    );
  }
}

void _toast(BuildContext context, String message) =>
    showAppSnackBar(context, content: Text(message));

void _toastError(BuildContext context, Object error) =>
    _toast(context, context.l10n.snackbarError(context.friendlyError(error)));

/// Shows the pairing PIN, a code to scan instead and a countdown until a phone
/// pairs or the window closes. Pops the [LinkPairingEvent] that ended it,
/// or null when the owner cancels.
class LinkDesktopPairingDialog extends ConsumerStatefulWidget {
  const LinkDesktopPairingDialog({
    super.key,
    required this.window,
    required this.events,
    this.phone = false,
    this.nowMs,
  });

  final LinkPairingWindow window;
  final Stream<LinkPairingEvent> events;

  /// Words the instructions for a phone shared with other phones.
  final bool phone;

  /// Overrides the clock in tests.
  final int Function()? nowMs;

  @override
  ConsumerState<LinkDesktopPairingDialog> createState() =>
      _LinkDesktopPairingDialogState();
}

class _LinkDesktopPairingDialogState
    extends ConsumerState<LinkDesktopPairingDialog> {
  late final StreamSubscription<LinkPairingEvent> _events;
  Timer? _ticker;
  Timer? _pairedFallback;
  bool _closed = false;
  late int _remainingMs = _remaining();
  late String? _scanText = widget.window.scanText;

  int _now() => widget.nowMs?.call() ?? DateTime.now().millisecondsSinceEpoch;

  int _remaining() => (widget.window.expiresMs - _now()).clamp(0, 1 << 31);

  @override
  void initState() {
    super.initState();
    _events = widget.events.listen(_onEvent);
    _ticker = Timer.periodic(const Duration(seconds: 1), (_) {
      if (!mounted) return;
      setState(() => _remainingMs = _remaining());
      if (_remainingMs == 0) {
        _close(const LinkPairingEndedEvent(LinkPairingEndReason.expired));
      }
    });
  }

  void _onEvent(LinkPairingEvent event) {
    // `linkPaired` carries the phone's name; the window's own end event
    // for a pairing may arrive first, so give the name a moment.
    if (event is LinkPairingEndedEvent &&
        event.reason == LinkPairingEndReason.paired) {
      _pairedFallback ??= Timer(
        const Duration(seconds: 2),
        () => _close(event),
      );
      return;
    }
    _close(event);
  }

  void _close(LinkPairingEvent? event) {
    // The dialog stays mounted while it animates out, and ending the window
    // makes the server report it ended; a second pop would close the page.
    if (_closed) return;
    _closed = true;
    _ticker?.cancel();
    _pairedFallback?.cancel();
    if (mounted) Navigator.of(context).pop(event);
  }

  @override
  void dispose() {
    unawaited(_events.cancel());
    _ticker?.cancel();
    _pairedFallback?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final theme = Theme.of(context);
    ref.watch(linkHostAddressesProvider);
    ref.listen(linkDesktopHostProvider.select((s) => s.server), (_, server) {
      final window = widget.window;
      final text =
          server != null &&
              server.serverId == window.serverId &&
              server.fingerprint == window.fingerprint
          ? window.scanTextFor(server.urls)
          : null;
      if (text != _scanText) setState(() => _scanText = text);
    });
    final scanText = _scanText;
    final seconds = (_remainingMs / 1000).ceil();
    final countdown =
        '${seconds ~/ 60}:${(seconds % 60).toString().padLeft(2, '0')}';
    return AppAlertDialog(
      title: Text(l10n.linkDesktopPairPhone),
      // Taller than a phone on its side, or with large text.
      content: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(
              widget.phone
                  ? l10n.linkPhoneHostPairInstructions
                  : l10n.linkDesktopPairInstructions,
            ),
            SizedBox(height: context.tokens.gapLg),
            LinkPairingDigits(
              widget.window.pin,
              key: const ValueKey('link-pairing-pin'),
            ),
            SizedBox(height: context.tokens.gapLg),
            Text(
              (widget.phone
                  ? l10n.linkPhoneHostPairCheckCode
                  : l10n.linkDesktopPairCheckCode)(
                linkGroupedCode(
                  linkShortFingerprint(widget.window.fingerprint),
                ),
              ),
            ),
            if (scanText != null) ...[
              SizedBox(height: context.tokens.gapLg),
              Text(l10n.linkDesktopPairScan),
              SizedBox(height: context.tokens.gapMd),
              LinkPairingQr(scanText, key: const ValueKey('link-pairing-qr')),
              SizedBox(height: context.tokens.gapSm),
            ],
            SizedBox(height: context.tokens.gapSm),
            Text(
              l10n.linkDesktopPairExpires(countdown),
              style: theme.textTheme.bodySmall?.copyWith(
                color: theme.colorScheme.onSurfaceVariant,
                fontFeatures: const [FontFeature.tabularFigures()],
              ),
            ),
          ],
        ),
      ),
      actions: [
        AppDialogAction(
          onPressed: () => _close(null),
          child: Text(l10n.dialogCancel),
        ),
      ],
    );
  }
}

/// Shows what a third-party Subsonic app needs: the server address, the
/// username and the new key, each with a copy button.
class _AppKeyDialog extends StatelessWidget {
  const _AppKeyDialog({
    required this.name,
    required this.urls,
    required this.apiKey,
  });

  final String name;
  final List<String> urls;
  final String apiKey;

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    return AppAlertDialog(
      title: Text(l10n.linkDesktopAppKeyTitle(name)),
      content: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(l10n.linkDesktopAppKeyMessage),
          SizedBox(height: context.tokens.gapLg),
          if (urls.isNotEmpty)
            _CopyField(
              label: l10n.linkDesktopServerAddress,
              value: urls.join('\n'),
              copyValue: urls.first,
            ),
          _CopyField(
            label: l10n.linkDesktopUsername,
            value: linkSubsonicUsername,
          ),
          _CopyField(
            key: const ValueKey('link-app-key'),
            label: l10n.linkDesktopApiKey,
            value: apiKey,
          ),
        ],
      ),
      actions: [
        AppDialogAction(
          isDefault: true,
          filled: true,
          onPressed: () => Navigator.pop(context),
          child: Text(MaterialLocalizations.of(context).okButtonLabel),
        ),
      ],
    );
  }
}

/// A labelled, selectable value with a copy button.
class _CopyField extends StatelessWidget {
  const _CopyField({
    super.key,
    required this.label,
    required this.value,
    this.copyValue,
  });

  final String label;
  final String value;
  final String? copyValue;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Padding(
      padding: EdgeInsets.only(bottom: context.tokens.gapXs),
      child: Row(
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  label,
                  style: theme.textTheme.labelMedium?.copyWith(
                    color: theme.colorScheme.onSurfaceVariant,
                  ),
                ),
                SelectableText(value, style: theme.textTheme.bodyLarge),
              ],
            ),
          ),
          _CopyButton(label: label, value: copyValue ?? value),
        ],
      ),
    );
  }
}

class _CopyButton extends StatelessWidget {
  const _CopyButton({required this.label, required this.value});

  final String label;
  final String value;

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    // A fixed box: dialogs measure their content, which the button cannot
    // report.
    return SizedBox.square(
      dimension: 48,
      child: Center(
        child: AppIconButton(
          tooltip: l10n.linkDesktopCopy(label),
          icon: AppIcon.adaptive(Icons.copy, size: 20),
          onPressed: () async {
            await Clipboard.setData(ClipboardData(text: value));
            if (context.mounted) _toast(context, l10n.trackCopiedToClipboard);
          },
        ),
      ),
    );
  }
}
