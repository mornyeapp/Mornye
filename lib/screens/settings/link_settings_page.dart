import 'dart:async';
import 'dart:io' show Platform;

import 'package:cupertino_ui/cupertino_ui.dart';
import 'package:flutter/foundation.dart' show ValueListenable;
import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:mornye/controllers/clickable_metadata.dart';
import 'package:mornye/l10n/l10n.dart';
import 'package:mornye/providers/settings_provider.dart';
import 'package:mornye/screens/link_pairing/link_pairing_flow.dart';
import 'package:mornye/screens/link_pairing/link_pairing_session.dart';
import 'package:mornye/screens/settings/dlna_section.dart';
import 'package:mornye/screens/settings/link_computer_permissions_page.dart';
import 'package:mornye/screens/settings/link_pairing_dialogs.dart';
import 'package:mornye/screens/settings/link_phone_host_section.dart';
import 'package:mornye/services/code_scanner.dart';
import 'package:mornye/services/link/client/link_client_controller.dart';
import 'package:mornye/services/link/client/link_client_discovery.dart';
import 'package:mornye/services/link/client/link_client_pairing.dart';
import 'package:mornye/services/link/client/link_client_session.dart';
import 'package:mornye/services/link/desktop/link_desktop_host.dart';
import 'package:mornye/services/link/features/link_auto_keep.dart';
import 'package:mornye/services/link/features/link_phone_client.dart';
import 'package:mornye/services/link/features/link_phone_options.dart';
import 'package:mornye/services/link/link_client_api.dart';
import 'package:mornye/services/link/link_pairing_code.dart';
import 'package:mornye/services/link/sync/link_app_settings_sync.dart';
import 'package:mornye/services/link/sync/link_profile_sync.dart';
import 'package:mornye/services/link/sync/link_sound_sync_runner.dart';
import 'package:mornye/services/local_network_access.dart';
import 'package:mornye/theme/app_tokens.dart';
import 'package:mornye/theme/mornye_theme.dart';
import 'package:mornye/utils/nav_bar_inset.dart';
import 'package:mornye/widgets/app_action_button.dart';
import 'package:mornye/widgets/app_alert_dialog.dart';
import 'package:mornye/widgets/app_loading_indicator.dart';
import 'package:mornye/widgets/app_progress_indicator.dart';
import 'package:mornye/widgets/app_sliver_header.dart';
import 'package:mornye/widgets/app_snack_bar.dart';
import 'package:mornye/widgets/link/link_devices_hero.dart';
import 'package:mornye/widgets/link/link_metadata_update_page.dart';
import 'package:mornye/widgets/link/link_row_action.dart';
import 'package:mornye/widgets/link/link_transfers_view.dart';
import 'package:mornye/widgets/settings_category_row.dart';
import 'package:mornye/widgets/settings_group.dart';
import 'package:mornye/widgets/settings_page_frame.dart';
import 'package:mornye/widgets/settings_part_scope.dart';
import 'package:mornye/widgets/settings_previews.dart';
import 'package:mornye/widgets/settings_previews_files.dart';
import 'package:mornye/widgets/settings_reveal_group.dart';

/// The part of the Devices page that Material opens from it.
enum LinkSettingsSection { sharing }

/// Mornye on your computer: paired computers (or shared phones) with their
/// connection and the songs copied with them, what this phone shares with
/// them, the hosts found on the network, pairing, and sharing this phone
/// with other phones.
class LinkSettingsPage extends ConsumerStatefulWidget {
  const LinkSettingsPage({super.key, this.section});

  /// Shows this part in place of the page.
  final LinkSettingsSection? section;

  @override
  ConsumerState<LinkSettingsPage> createState() => _LinkSettingsPageState();
}

class _LinkSettingsPageState extends ConsumerState<LinkSettingsPage> {
  VoidCallback? _releaseDiscovery;

  /// Whether a remote has gone into the page, while it is only shown.
  ValueListenable<bool>? _entered;
  var _busy = false;

  LinkClientController get _controller =>
      ref.read(linkClientControllerProvider.notifier);

  @override
  void initState() {
    super.initState();
    // A part lists no nearby hosts, so it does not search for them.
    if (widget.section != null) return;
    final entered = context
        .getInheritedWidgetOfExactType<SettingsPreviewScope>()
        ?.entered;
    if (entered != null && !entered.value) {
      _entered = entered..addListener(_onEntered);
      unawaited(_searchUnasked());
    } else if (context.getInheritedWidgetOfExactType<SettingsPartScope>() ==
        null) {
      _search();
    } else {
      unawaited(_searchUnasked());
    }
  }

  void _onEntered() {
    if (_entered!.value) _search();
  }

  void _search() => _releaseDiscovery ??= _controller.acquireDiscovery();

  /// Among the parts of Settings the page is only passed by at times, so it
  /// never brings up the system's question about the local network: the
  /// button for a new device does. iOS cannot be asked whether it would.
  Future<void> _searchUnasked() async {
    final granted = Platform.isIOS
        ? ref.read(linkClientControllerProvider).servers.isNotEmpty
        : await LocalNetworkAccess.instance.isGranted();
    if (granted && mounted) _search();
  }

  @override
  void dispose() {
    _entered?.removeListener(_onEntered);
    _releaseDiscovery?.call();
    super.dispose();
  }

  void _showMessage(String message) {
    if (!mounted) return;
    showAppSnackBar(context, content: Text(message));
  }

  Future<void> _showCertificateWarning() => showAppDialog<void>(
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

  /// Reads the computer's `info`, then asks for the PIN and pairs. [typed]
  /// says whether the person typed the address; null keeps what a known
  /// computer had.
  Future<void> _pair(
    String host,
    int port, {
    LinkDiscoveredServer? discovered,
    String? name,
    bool reusePairing = false,
    bool? typed,
  }) async {
    if (_busy) return;
    setState(() => _busy = true);
    final LinkPairingTarget target;
    var reconnected = false;
    try {
      target = discovered == null
          ? await _controller.probe(host, port)
          : await _controller.probeDiscovered(discovered);
      if (reusePairing) {
        reconnected = await _controller.reconnectPaired(
          target,
          typed: typed ?? false,
        );
      }
    } on LinkPairingException catch (error) {
      if (!mounted) return;
      setState(() => _busy = false);
      if (error.error == LinkPairingError.certificateMismatch) {
        await _showCertificateWarning();
      } else {
        _showMessage(linkPairingErrorMessage(context.l10n, error.error));
      }
      return;
    } on Object {
      // Saving the connection failed, such as locked secure storage.
      if (!mounted) return;
      setState(() => _busy = false);
      _showMessage(context.l10n.linkErrorFailed);
      return;
    }
    if (!mounted) return;
    setState(() => _busy = false);
    if (reconnected) return;
    if (!target.canPair) {
      _showMessage(context.l10n.linkErrorHostOutdated);
      return;
    }
    final serverName = target.info.name.isNotEmpty
        ? target.info.name
        : name ?? host;
    // A host that takes requests is asked at once; the PIN stays one tap away.
    if (target.canCompare) {
      final outcome = await showAppDialog<LinkPairRequestOutcome>(
        context: context,
        barrierDismissible: false,
        builder: (_) => LinkPairRequestDialog(
          serverName: serverName,
          onPair:
              ({required cancellation, required onCode, required confirm}) =>
                  _controller.pairWithoutPin(
                    target,
                    cancellation: cancellation,
                    onCode: onCode,
                    confirm: confirm,
                    typed: typed,
                  ),
        ),
      );
      if (!mounted || outcome == null) return;
      if (outcome == LinkPairRequestOutcome.paired) {
        _showPaired(serverName);
        return;
      }
    }
    final paired = await showAppDialog<bool>(
      context: context,
      barrierDismissible: false,
      builder: (_) => LinkPinDialog(
        serverName: serverName,
        shortFingerprint: target.shortFingerprint,
        pairingOpen: target.info.pairing,
        onSubmit: (pin) async {
          try {
            await _controller.pair(target, pin, typed: typed);
            return null;
          } on LinkPairingException catch (error) {
            return error.error;
          } on Object {
            return LinkPairingError.failed;
          }
        },
      ),
    );
    if (paired == true && mounted) _showPaired(serverName);
  }

  void _showPaired(String serverName) => _showMessage(
    ref.read(linkPhoneOptionsProvider).showComputerSongs
        ? context.l10n.linkPaired(serverName)
        : context.l10n.linkPairedWithoutLibrary(serverName),
  );

  Future<void> _pairDiscovered(LinkDiscoveredServer server) => _pair(
    server.host,
    server.port,
    discovered: server,
    name: server.name,
    typed: false,
  );

  /// Pairs a known computer again, at its advertised address when the
  /// network shows it, else at the saved one. A typed address is kept.
  Future<void> _pairAgain(LinkServerRecord record) {
    final inFlow = materialRefreshedLayout(context);
    final found = ref
        .read(linkClientControllerProvider)
        .discoveredServer(record.serverId);
    if (found != null && !record.typedAddress) {
      return inFlow
          ? showLinkPairing(context, place: LinkPairingPlace.found(found))
          : _pairDiscovered(found);
    }
    final address = Uri.parse(record.address);
    return inFlow
        ? showLinkPairing(
            context,
            place: LinkPairingPlace(
              host: address.host,
              port: address.port,
              serverId: record.serverId,
              name: record.name,
              isPhone: record.isPhone,
            ),
          )
        : _pair(address.host, address.port, name: record.name);
  }

  /// Reads the code on the other device's pairing dialog and pairs with it.
  Future<void> _scanCode() async {
    if (_busy) return;
    setState(() => _busy = true);
    try {
      final text = await ref
          .read(codeScannerProvider)
          .scan(
            hint: context.l10n.linkScanHint,
            close: context.l10n.dialogClose,
          );
      if (text == null) return;
      final code = LinkPairingCode.parse(text);
      if (code == null) {
        if (mounted) _showMessage(context.l10n.linkScanUnknown);
        return;
      }
      final record = await _controller.pairWithCode(code);
      if (mounted) _showPaired(record.name);
    } on CodeScannerException catch (error) {
      if (!mounted) return;
      _showMessage(switch (error.error) {
        CodeScannerError.permission => context.l10n.linkScanPermission,
        CodeScannerError.failed => context.l10n.linkScanFailed,
      });
    } on LinkPairingException catch (error) {
      if (!mounted) return;
      if (error.error == LinkPairingError.certificateMismatch) {
        await _showCertificateWarning();
      } else {
        _showMessage(linkPairingErrorMessage(context.l10n, error.error));
      }
    } on Object {
      // Saving the connection failed, such as locked secure storage.
      if (mounted) _showMessage(context.l10n.linkErrorFailed);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _addManually() async {
    final address = await showAppDialog<({String host, int port})>(
      context: context,
      // A stray tap beside the dialog would drop the typed address.
      barrierDismissible: false,
      builder: (_) => const LinkManualAddDialog(),
    );
    if (address == null || !mounted) return;
    await _pair(address.host, address.port, reusePairing: true, typed: true);
  }

  Future<void> _forget(LinkServerRecord record) async {
    final removeLibrary = await showAppDialog<bool>(
      context: context,
      builder: (_) => LinkForgetDialog(name: record.name),
    );
    if (removeLibrary == null || !mounted) return;
    await _controller.forget(record.serverId, removeLibrary: removeLibrary);
    if (mounted) _showMessage(context.l10n.linkForgotten(record.name));
  }

  Future<void> _editPublicAddress(LinkServerRecord record) async {
    final address = await showAppDialog<String>(
      context: context,
      // A stray tap beside the dialog would drop the typed address.
      barrierDismissible: false,
      builder: (_) => LinkPublicUrlDialog(
        currentAddress: record.publicAddress,
        suggestedAddress: record.suggestedPublicAddress,
      ),
    );
    if (address == null || !mounted) return;
    await _controller.setPublicAddress(
      record.serverId,
      address.isEmpty ? null : address,
    );
  }

  Future<void> _allowLocalNetwork() async {
    try {
      await _controller.requestLocalNetworkAccess();
    } on LocalNetworkPermissionException {
      if (mounted) _showMessage(context.l10n.networkErrorLocalPermission);
    }
  }

  String _status(
    LinkClientState state,
    LinkServerRecord record, {
    bool overInternet = false,
  }) {
    final l10n = context.l10n;
    return switch (state.connectionFor(record.serverId)) {
      LinkConnectionState.connected when overInternet =>
        l10n.linkStateConnectedInternet,
      LinkConnectionState.connected => l10n.linkStateConnected,
      LinkConnectionState.connecting => l10n.linkStateConnecting,
      LinkConnectionState.disconnected => l10n.linkStateDisconnected,
    };
  }

  Widget _noticesSliver(LinkClientState state) => SliverToBoxAdapter(
    child: SettingsMovingRows(
      rows: _notices(state),
      builder: (_, cards) => Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: cards,
      ),
    ),
  );

  List<Widget> _notices(LinkClientState state) {
    final l10n = context.l10n;
    final permissionDenied =
        state.discovery == LinkDiscoveryStatus.permissionDenied ||
        state.issue == LinkSessionIssue.localNetworkPermission ||
        state.issues.values.contains(LinkSessionIssue.localNetworkPermission);
    return [
      if (permissionDenied)
        SettingsInfoCard(
          tone: SettingsInfoTone.warning,
          icon: Icons.wifi_off_rounded,
          title: l10n.linkLocalNetworkTitle,
          message: l10n.linkLocalNetworkMessage,
          action: AppActionButton(
            onPressed: _allowLocalNetwork,
            icon: const Icon(Icons.lock_open_outlined),
            label: Text(l10n.linkLocalNetworkAllow),
            tonal: true,
          ),
        )
      else if (!state.localNetworkAvailable)
        SettingsInfoCard(
          tone: SettingsInfoTone.warning,
          icon: Icons.wifi_off_rounded,
          title: l10n.linkWifiOffTitle,
          message: l10n.linkWifiOffMessage,
        ),
      for (final record in state.servers)
        if (record.publicAddressInvalid ||
            state.issueFor(record.serverId) ==
                LinkSessionIssue.identityMismatch)
          // Still works over the home network, so a warning, not an error.
          SettingsInfoCard(
            tone: SettingsInfoTone.warning,
            icon: Icons.public,
            title: l10n.linkPublicIdentityTitle,
            message: l10n.linkPublicIdentityMessage(record.name),
            action: AppActionButton(
              onPressed: _busy ? null : () => _editPublicAddress(record),
              icon: const Icon(Icons.edit_outlined),
              label: Text(l10n.linkPublicUrlChange),
              tonal: true,
            ),
          )
        else if (state.connectionFor(record.serverId) !=
                LinkConnectionState.connected &&
            (state.issueFor(record.serverId) == LinkSessionIssue.certificate ||
                state.certificateChanged(record)))
          SettingsInfoCard(
            tone: SettingsInfoTone.error,
            icon: Icons.gpp_maybe_outlined,
            title: l10n.linkErrorCertificateTitle,
            message: l10n.linkIssueCertificate(record.name),
            action: AppActionButton(
              onPressed: _busy ? null : () => _pairAgain(record),
              icon: const Icon(Icons.link),
              label: Text(l10n.linkPairAgain),
              tonal: true,
            ),
          )
        else if (state.connectionFor(record.serverId) !=
                LinkConnectionState.connected &&
            state.issueFor(record.serverId) == LinkSessionIssue.unauthorized)
          SettingsInfoCard(
            tone: SettingsInfoTone.error,
            icon: Icons.link_off,
            message: l10n.linkIssueUnauthorized(record.name),
            action: AppActionButton(
              onPressed: _busy ? null : () => _pairAgain(record),
              icon: const Icon(Icons.link),
              label: Text(l10n.linkPairAgain),
              tonal: true,
            ),
          )
        else if (state.connectionFor(record.serverId) !=
                LinkConnectionState.connected &&
            state.issueFor(record.serverId) == LinkSessionIssue.incompatible)
          SettingsInfoCard(
            tone: SettingsInfoTone.warning,
            icon: Icons.system_update_outlined,
            message: l10n.linkIssueIncompatible(record.name),
          ),
    ];
  }

  Widget _pairedRow(LinkClientState state, LinkServerRecord record) {
    final l10n = context.l10n;
    final connection = state.connectionFor(record.serverId);
    final issue = state.issueFor(record.serverId);
    final scheme = Theme.of(context).colorScheme;
    // The session says whether it reached the host at its public address.
    final session = ref.watch(linkClientForServerProvider(record.serverId));
    final publicOrigin = switch (session) {
      LinkPublicOriginClient(activeOriginIsPublic: true, :final activeOrigin) =>
        activeOrigin,
      _ => null,
    };
    final host = publicOrigin?.host ?? Uri.parse(record.address).host;
    return SettingsItem(
      icon: record.isPhone ? Icons.phone_android : Icons.computer,
      showIconInMornye: true,
      iconColor: issue != null && issue != LinkSessionIssue.unreachable
          ? scheme.error
          : connection == LinkConnectionState.connected
          ? scheme.primary
          : null,
      title: record.name,
      subtitle:
          '${_status(state, record, overInternet: publicOrigin != null)} · $host',
      onTap: !_busy && connection == LinkConnectionState.disconnected
          ? () => _controller.retryServer(record.serverId)
          : null,
      trailing: LinkRowAction(
        tooltip: l10n.linkForget,
        icon: Icons.link_off,
        cupertinoIcon: CupertinoIcons.minus_circle,
        onPressed: _busy ? null : () => _forget(record),
      ),
    );
  }

  /// The host's public address under its row, as text rather than a button.
  Widget _publicAddressRow(LinkServerRecord record) {
    final l10n = context.l10n;
    return SettingsItem(
      key: ValueKey('link-public-address-${record.serverId}'),
      icon: Icons.public,
      showIconInMornye: true,
      title: l10n.linkPublicUrlTitle,
      subtitle: record.publicAddress ?? l10n.linkPublicUrlNotSet,
      onTap: _busy ? null : () => _editPublicAddress(record),
    );
  }

  List<Widget> _keepDownloadsRows(LinkClientState state) {
    final l10n = context.l10n;
    final kept = ref.watch(linkKeptCollectionsProvider).value;
    return [
      for (final server in state.servers)
        if (!server.isPhone)
          SettingsSwitchItem(
            key: ValueKey('link-keep-downloads-${server.serverId}'),
            icon: Icons.download_for_offline_outlined,
            title: l10n.linkKeepComputerDownloads(server.name),
            subtitle: l10n.linkKeepComputerDownloadsSubtitle,
            value: kept?.contains(linkKeptDownloads(server.serverId)) ?? false,
            onChanged: kept == null
                ? null
                : (value) => ref
                      .read(linkKeptCollectionsProvider.notifier)
                      .setKept(linkKeptDownloads(server.serverId), value),
          ),
    ];
  }

  Widget _showSongsRow({String? subtitle}) {
    final options = ref.watch(linkPhoneOptionsProvider);
    return SettingsSwitchItem(
      icon: Icons.devices_other_outlined,
      title: context.l10n.linkShowComputerSongsTitle,
      subtitle: subtitle ?? context.l10n.linkShowComputerSongsSubtitle,
      value: options.showComputerSongs,
      onChanged: options.loaded
          ? ref.read(linkPhoneOptionsProvider.notifier).setShowComputerSongs
          : null,
    );
  }

  Widget _hideDisconnectedRow() {
    final l10n = context.l10n;
    final options = ref.watch(linkPhoneOptionsProvider);
    return SettingsSwitchItem(
      icon: Icons.visibility_off,
      title: l10n.linkHideDisconnectedTitle,
      subtitle: options.showComputerSongs
          ? l10n.linkHideDisconnectedSubtitle
          : l10n.linkHideDisconnectedNeedsSongs,
      value: ref.watch(
        settingsProvider.select((s) => s.linkHideDisconnectedSongs),
      ),
      onChanged: options.showComputerSongs
          ? ref.read(settingsProvider.notifier).setLinkHideDisconnectedSongs
          : null,
    );
  }

  Widget _shareSongsRow() {
    final options = ref.watch(linkPhoneOptionsProvider);
    return SettingsSwitchItem(
      icon: Icons.library_music_outlined,
      title: context.l10n.linkShareSongsTitle,
      subtitle: context.l10n.linkShareSongsSubtitle,
      value: options.shareSongs,
      onChanged: options.loaded
          ? ref.read(linkPhoneOptionsProvider.notifier).setShareSongs
          : null,
    );
  }

  Widget _compressRow() {
    final options = ref.watch(linkPhoneOptionsProvider);
    return SettingsSwitchItem(
      icon: Icons.compress,
      title: context.l10n.linkCompressUploadsTitle,
      subtitle: context.l10n.linkCompressUploadsSubtitle,
      value: options.compressUploads,
      onChanged: options.loaded
          ? ref.read(linkPhoneOptionsProvider.notifier).setCompressUploads
          : null,
    );
  }

  // Always on, so a row to read, not a switch.
  Widget _syncLibraryRow() => SettingsItem(
    key: const ValueKey('link-sync-library'),
    icon: Icons.sync,
    showIconInMornye: true,
    title: context.l10n.linkSyncLibraryTitle,
    subtitle: context.l10n.linkSyncLibrarySubtitle,
  );

  Widget _syncSoundRow() {
    final soundSync = ref.watch(linkSoundSyncOptionProvider);
    return SettingsSwitchItem(
      icon: Icons.equalizer,
      title: context.l10n.linkSyncSoundTitle,
      subtitle: context.l10n.linkSyncSoundSubtitle,
      value: soundSync.enabled,
      onChanged: soundSync.loaded
          ? ref.read(linkSoundSyncOptionProvider.notifier).setEnabled
          : null,
    );
  }

  Widget _syncProfileRow() {
    final profileSync = ref.watch(linkProfileSyncOptionProvider);
    return SettingsSwitchItem(
      icon: Icons.account_circle_outlined,
      title: context.l10n.linkSyncProfileTitle,
      subtitle: context.l10n.linkSyncProfileSubtitle,
      value: profileSync.enabled,
      onChanged: profileSync.loaded
          ? ref.read(linkProfileSyncOptionProvider.notifier).setEnabled
          : null,
    );
  }

  Widget _syncSettingsRow() {
    final settingsSync = ref.watch(linkAppSettingsSyncOptionProvider);
    return SettingsSwitchItem(
      icon: Icons.tune,
      title: context.l10n.linkSyncSettingsTitle,
      subtitle: context.l10n.linkSyncSettingsSubtitle,
      value: settingsSync.enabled,
      onChanged: settingsSync.loaded
          ? ref.read(linkAppSettingsSyncOptionProvider.notifier).setEnabled
          : null,
    );
  }

  Widget _followRow({bool showDivider = true}) {
    final options = ref.watch(linkPhoneOptionsProvider);
    return SettingsSwitchItem(
      icon: Icons.devices_outlined,
      title: context.l10n.linkFollowDesktopTitle,
      subtitle: context.l10n.linkFollowDesktopSubtitle,
      value: options.followDesktop,
      onChanged: options.loaded
          ? ref.read(linkPhoneOptionsProvider.notifier).setFollowDesktop
          : null,
      showDivider: showDivider,
    );
  }

  /// The hosts on the network that are not paired yet.
  List<LinkDiscoveredServer> _unpaired(LinkClientState state) {
    // A shared phone finds itself on the network; leave it out.
    final ownServerId = ref.watch(
      linkDesktopHostProvider.select((host) => host.server?.serverId),
    );
    return [
      for (final server in state.unpaired)
        if (server.serverId != ownServerId) server,
    ];
  }

  Widget _nearbyRow(
    LinkDiscoveredServer server, {
    bool showDivider = true,
    required VoidCallback? onTap,
  }) => SettingsItem(
    key: ValueKey('link-nearby-${server.serverId}'),
    icon: server.isPhone ? Icons.phone_android : Icons.computer,
    showIconInMornye: true,
    title: server.name,
    subtitle: server.host,
    showDivider: showDivider,
    onTap: onTap,
  );

  /// The hosts found on the network, or a row saying none are.
  List<Widget> _nearbyRows(LinkClientState state) {
    final l10n = context.l10n;
    final unpaired = _unpaired(state);
    final searching = state.discovery == LinkDiscoveryStatus.searching;
    return [
      for (final (i, server) in unpaired.indexed)
        _nearbyRow(
          server,
          showDivider: i < unpaired.length - 1,
          onTap: _busy ? null : () => _pairDiscovered(server),
        ),
      if (unpaired.isEmpty)
        SettingsItem(
          key: const ValueKey('link-nearby-none'),
          icon: Icons.wifi,
          showIconInMornye: true,
          title: searching ? l10n.linkSearching : l10n.linkNoneFoundTitle,
          subtitle: l10n.linkNoneFound,
          showDivider: false,
          trailing: searching
              ? const SizedBox.square(
                  dimension: 24,
                  child: AppLoadingIndicator(size: 20),
                )
              : null,
        ),
    ];
  }

  /// This phone and the active device as one drawing: joined while they
  /// are connected, with the songs each one shows from the other.
  Widget _devicesPreview(LinkClientState state) {
    final options = ref.watch(linkPhoneOptionsProvider);
    final hideDisconnected = ref.watch(
      settingsProvider.select((s) => s.linkHideDisconnectedSongs),
    );
    final active = state.activeServer;
    final paired = state.servers.isNotEmpty;
    final connected =
        active != null && state.connection == LinkConnectionState.connected;
    return SettingsPreviewRow(
      height: LinkDevicesPreview.height,
      child: LinkDevicesPreview(
        paired: paired,
        connected: connected,
        otherIsPhone: (active ?? state.servers.firstOrNull)?.isPhone ?? false,
        phoneGets:
            options.showComputerSongs && (connected || !hideDisconnected),
        otherGets: options.shareSongs,
      ),
    );
  }

  /// Material's part: the paired devices, each with its address under it,
  /// then what they share, and at last the ones to connect.
  List<Widget> _phoneSlivers(LinkClientState state) {
    final l10n = context.l10n;
    // Comparing reads the host's songs, so only while it is connected.
    final metadataUpdate =
        state.connection == LinkConnectionState.connected &&
        ref.watch(linkPhoneClientProvider.select((client) => client != null));
    final paired = state.servers.isNotEmpty;
    final nearby = _unpaired(state);
    return [
      _noticesSliver(state),
      LinkDevicesHero.sliver(onConnect: () => showLinkPairing(context)),
      SliverToBoxAdapter(
        child: SettingsRevealSlot.section(
          visible: paired,
          connected: true,
          title: l10n.linkPairedSection,
          children: [
            for (final record in state.servers) ...[
              KeyedSubtree(
                key: ValueKey('link-paired-${record.serverId}'),
                child: _pairedRow(state, record),
              ),
              // A phone host is reached at home, not at a public name.
              if (!record.isPhone || record.publicAddress != null)
                _publicAddressRow(record),
              // What a computer may do here, under it as its address is.
              if (!record.isPhone) LinkComputerPermissionsItem(server: record),
            ],
            if (metadataUpdate) const LinkMetadataUpdateSettingsItem(),
            const LinkTransfersSettingsItem(),
          ],
        ),
      ),
      SliverToBoxAdapter(
        child: SettingsRevealSlot(
          child: paired
              ? Padding(
                  padding: const EdgeInsets.only(top: 16),
                  child: SettingsGroup(
                    connected: true,
                    children: [
                      SettingsCategoryRow(
                        icon: Icons.sync_alt,
                        title: l10n.linkPartSharing,
                        description: l10n.linkPartSharingHint,
                        onTap: () => pushPage<void>(
                          context,
                          (_) => const LinkSettingsPage(
                            section: LinkSettingsSection.sharing,
                          ),
                        ),
                      ),
                    ],
                  ),
                )
              : null,
        ),
      ),
      // With nothing paired or found, the button of the drawing is enough.
      SliverToBoxAdapter(
        child: SettingsRevealSlot.section(
          visible: paired || nearby.isNotEmpty,
          connected: true,
          title: l10n.linkNearbySection,
          children: [
            for (final server in nearby)
              _nearbyRow(
                server,
                onTap: () => showLinkPairing(
                  context,
                  place: LinkPairingPlace.found(server),
                ),
              ),
            if (paired)
              SettingsItem(
                key: const ValueKey('link-connect-device'),
                icon: Icons.add_link,
                title: l10n.linkConnectDevice,
                subtitle: l10n.linkConnectDeviceSubtitle,
                onTap: () => showLinkPairing(context),
                showDivider: false,
              ),
          ],
        ),
      ),
      if (Platform.isAndroid) const SliverToBoxAdapter(child: DlnaSection()),
      const SliverToBoxAdapter(child: LinkPhoneHostSection()),
      const SliverToBoxAdapter(child: SizedBox(height: 32)),
    ];
  }

  /// The Sharing and sync part: what this phone shows from the other
  /// devices, what it shares with them, and what stays in sync.
  List<Widget> _sharingSlivers(LinkClientState state) {
    final l10n = context.l10n;
    final options = ref.watch(linkPhoneOptionsProvider);
    Widget section(String title) =>
        SliverToBoxAdapter(child: SettingsSectionHeader(title: title));
    return [
      section(l10n.linkPartTheirSongs),
      SliverToBoxAdapter(
        child: SettingsRevealGroup(
          children: [
            // The drawing follows the switches here, as on the page.
            _devicesPreview(state),
            _showSongsRow(subtitle: l10n.linkShowComputerSongsHint),
            SettingsReveal(
              visible: options.showComputerSongs,
              label: l10n.linkHideDisconnectedTitle,
              child: _hideDisconnectedRow(),
            ),
            ..._keepDownloadsRows(state),
          ],
        ),
      ),
      section(l10n.linkPartYourSongs),
      SliverToBoxAdapter(
        child: SettingsRevealGroup(
          children: [
            _shareSongsRow(),
            SettingsReveal(
              visible: options.shareSongs,
              label: l10n.linkCompressUploadsTitle,
              child: _compressRow(),
            ),
          ],
        ),
      ),
      section(l10n.linkPartKeepInSync),
      SliverToBoxAdapter(
        child: SettingsRevealGroup(
          children: [
            _followRow(),
            _syncLibraryRow(),
            _syncSoundRow(),
            _syncProfileRow(),
            _syncSettingsRow(),
          ],
        ),
      ),
      const SliverToBoxAdapter(child: SizedBox(height: 32)),
    ];
  }

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final state = ref.watch(linkClientControllerProvider);
    // Material at every size takes the grouped page; Mornye and a TV keep
    // the long one.
    if (materialRefreshedLayout(context)) {
      if (widget.section == null) {
        // The flow for a new device may have got the permission.
        ref.listen(
          linkClientControllerProvider.select(
            (state) => state.discovery == LinkDiscoveryStatus.searching,
          ),
          (_, searching) {
            if (searching) _search();
          },
        );
      }
      final sharing = widget.section == LinkSettingsSection.sharing;
      return MornyeSettingsTheme(
        child: SettingsPageFrame(
          title: sharing ? l10n.linkPartSharing : l10n.linkPageTitle,
          slivers: [
            if (sharing) ..._sharingSlivers(state) else ..._phoneSlivers(state),
          ],
        ),
      );
    }
    final canScan = ref.watch(codeScannerAvailableProvider).value ?? false;
    // Comparing reads the host's songs, so only while it is connected.
    final metadataUpdate =
        state.connection == LinkConnectionState.connected &&
        ref.watch(linkPhoneClientProvider.select((client) => client != null));
    final theme = Theme.of(context);
    final note = theme.textTheme.bodyMedium?.copyWith(
      color: theme.colorScheme.onSurfaceVariant,
    );
    return MornyeSettingsTheme(
      child: Scaffold(
        body: CustomScrollView(
          slivers: [
            AppSliverHeader.page(title: l10n.linkPageTitle),
            SliverToBoxAdapter(
              child: _LinkInset(
                child: Text(l10n.linkPageDescription, style: note),
              ),
            ),
            SliverToBoxAdapter(
              child: SettingsRevealSlot(
                child: _busy
                    ? const _LinkInset(child: AppProgressIndicator.linear())
                    : null,
              ),
            ),
            _noticesSliver(state),
            SliverToBoxAdapter(
              child: SettingsRevealSlot.section(
                visible: state.servers.isNotEmpty,
                title: l10n.linkPairedSection,
                // The Transfers row is its own widget, so mark the rows.
                connected: true,
                children: [
                  for (final record in state.servers) ...[
                    _pairedRow(state, record),
                    // A phone host is reached at home, not at a public name.
                    if (!record.isPhone || record.publicAddress != null)
                      _publicAddressRow(record),
                  ],
                  if (metadataUpdate) const LinkMetadataUpdateSettingsItem(),
                  const LinkTransfersSettingsItem(),
                ],
              ),
            ),
            SliverToBoxAdapter(
              child: SettingsRevealSlot.section(
                visible: state.servers.isNotEmpty,
                title: l10n.linkPhoneSection,
                children: [
                  for (final server in state.servers)
                    if (!server.isPhone)
                      LinkComputerPermissionsItem(server: server),
                  ..._keepDownloadsRows(state),
                  _showSongsRow(),
                  _hideDisconnectedRow(),
                  _shareSongsRow(),
                  _compressRow(),
                  _syncLibraryRow(),
                  _syncSoundRow(),
                  _syncProfileRow(),
                  _syncSettingsRow(),
                  _followRow(showDivider: false),
                ],
              ),
            ),
            ...settingsSectionSlivers(
              title: l10n.linkNearbySection,
              children: _nearbyRows(state),
            ),
            SliverToBoxAdapter(
              child: _LinkInset(
                child: Align(
                  alignment: AlignmentDirectional.centerStart,
                  child: Wrap(
                    spacing: context.tokens.gapMd,
                    runSpacing: context.tokens.gapSm,
                    children: [
                      if (canScan)
                        AppActionButton(
                          key: const ValueKey('link-scan-code'),
                          onPressed: _busy ? null : _scanCode,
                          icon: const Icon(Icons.qr_code_scanner),
                          label: Text(l10n.linkScanCode),
                          tonal: true,
                        ),
                      AppActionButton(
                        onPressed: _busy ? null : _addManually,
                        icon: const Icon(Icons.add),
                        label: Text(l10n.linkAddManually),
                        tonal: true,
                        // One button leads, the easier way to pair.
                        outlined: canScan,
                      ),
                    ],
                  ),
                ),
              ),
            ),
            if (Platform.isAndroid)
              const SliverToBoxAdapter(child: DlnaSection()),
            const SliverToBoxAdapter(child: LinkPhoneHostSection()),
            const NavBarSliverSpacer(),
          ],
        ),
      ),
    );
  }
}

/// Lines free content up with the settings groups at any width.
class _LinkInset extends StatelessWidget {
  const _LinkInset({required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, constraints) {
      final inset = settingsHorizontalInset(context, constraints.maxWidth);
      return Padding(
        padding: EdgeInsets.fromLTRB(inset + 8, 8, inset + 8, 8),
        child: child,
      );
    },
  );
}
