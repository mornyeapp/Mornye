import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:mornye/services/link/client/link_client_controller.dart';
import 'package:mornye/services/link/features/link_phone_client.dart';
import 'package:mornye/services/link/link_client_api.dart';
import 'package:mornye/services/link/link_protocol.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Whether [server] can run downloads for the phone: a computer that
/// announces [LinkHostFeatures.downloads] (an older one, with no feature
/// list, has it). A phone host keeps no download queue for other phones.
bool linkHostsDownloads(LinkServerRecord server) =>
    !server.isPhone && server.supports(LinkHostFeatures.downloads);

/// The paired computers that can run downloads, in pairing order.
List<LinkServerRecord> linkDownloadHosts(Iterable<LinkServerRecord> servers) =>
    [
      for (final server in servers)
        if (linkHostsDownloads(server)) server,
    ];

/// The serverId of the host that runs the phone's downloads, out of the
/// paired [servers]:
///
/// 1. the one the person picked ([saved]), while it is still paired and
///    still downloads;
/// 2. the only paired host that downloads;
/// 3. with several, the one that plays ([activeServerId]) when it
///    downloads, else the first paired one.
///
/// Hosts do not announce whether they run headless or serve a shared NAS
/// library in a way that sets one apart (every computer with a library
/// sends a `libraryId`), so no host is preferred for that.
///
/// Null when no paired host downloads.
String? linkPickDownloadHost(
  List<LinkServerRecord> servers, {
  String? activeServerId,
  String? saved,
}) {
  final hosts = linkDownloadHosts(servers);
  if (hosts.isEmpty) return null;
  if (saved != null && hosts.any((s) => s.serverId == saved)) return saved;
  if (hosts.length == 1) return hosts.single.serverId;
  if (activeServerId != null &&
      hosts.any((s) => s.serverId == activeServerId)) {
    return activeServerId;
  }
  return hosts.first.serverId;
}

/// The host the person picked under Settings → Mornye Link → "Server for
/// downloads", kept in shared preferences. Null until loaded or when none
/// was picked.
class LinkDownloadHostChoice extends Notifier<String?> {
  static const preferenceKey = 'link_download_host';

  var _changed = false;

  @override
  String? build() {
    unawaited(_load());
    return null;
  }

  Future<void> _load() async {
    final saved = (await SharedPreferences.getInstance()).getString(
      preferenceKey,
    );
    // A choice made while loading wins over the stored one.
    if (ref.mounted && !_changed) state = saved;
  }

  /// Makes [serverId] run the downloads, or goes back to the automatic
  /// choice with null.
  Future<void> set(String? serverId) async {
    _changed = true;
    state = serverId;
    final preferences = await SharedPreferences.getInstance();
    if (serverId == null) {
      await preferences.remove(preferenceKey);
    } else {
      await preferences.setString(preferenceKey, serverId);
    }
  }
}

final linkDownloadHostChoiceProvider =
    NotifierProvider<LinkDownloadHostChoice, String?>(
      LinkDownloadHostChoice.new,
    );

/// The serverId of the host that runs downloads ([linkPickDownloadHost]).
/// Once the person picked one, or only one downloads, it does not follow
/// the host that plays: playing on a Mac leaves the downloads on the NAS.
final linkDownloadHostIdProvider = Provider<String?>((ref) {
  final state = ref.watch(linkClientControllerProvider);
  final picked = linkPickDownloadHost(
    state.servers,
    activeServerId: state.activeServerId,
    saved: ref.watch(linkDownloadHostChoiceProvider),
  );
  if (picked != null || state.servers.isNotEmpty) return picked;
  // Without a paired list (a session set on its own), the host that plays.
  final active = ref.watch(linkPhoneClientProvider)?.server;
  return active != null && linkHostsDownloads(active) ? active.serverId : null;
});

/// The live session of the host that runs the phone's downloads, or null
/// when no paired host downloads or this is the desktop app. Independent of
/// the host that plays: it is that one's session only when they are the
/// same.
final linkDownloadHostProvider = Provider<LinkClientApi?>((ref) {
  final serverId = ref.watch(linkDownloadHostIdProvider);
  return serverId == null
      ? null
      : ref.watch(linkDownloadClientProvider(serverId));
});

/// The live session of the paired host [serverId], preferring the session
/// the phone plays through when it is that host.
final linkDownloadClientProvider = Provider.family<LinkClientApi?, String>((
  ref,
  serverId,
) {
  if (!isLinkPhonePlatform) return null;
  final active = ref.watch(linkPhoneClientProvider);
  if (active?.server.serverId == serverId) return active;
  return ref.watch(linkClientForServerProvider(serverId));
});
