import 'dart:io';

import 'package:connectivity_plus/connectivity_plus.dart';
import 'package:flutter/services.dart';
import 'package:mornye/services/connectivity_monitor.dart';
import 'package:mornye/services/link/client/link_client_session.dart';

/// Android 16 and later report the networks shared by this phone separately
/// from its internet connection. Older releases close the stream immediately.
Stream<bool> linkTetheringChanges() => Platform.isAndroid
    ? const EventChannel(
        'com.zarz.mornye/link_tethering',
      ).receiveBroadcastStream().cast<bool>()
    : const Stream.empty();

// A mobile data connection or VPN can have a private IP too. Only consider
// LAN adapters, including the phone's access point, USB and iOS bridge.
final _localAdapter = RegExp(
  r'^(?:wlan|swlan|wifi|ap|softap|sap|ap_br_(?:wlan|ap)|br[_-]?wlan|bridge|br|'
  r'rndis|usb|ncm|ecm|eth|en|bnep|bt-pan)(?:[0-9_.-]|$)',
  caseSensitive: false,
);

typedef LinkAdapter = ({String name, List<InternetAddress> addresses});

Future<List<LinkAdapter>> _adapters() async => [
  for (final it in await NetworkInterface.list(includeLinkLocal: true))
    (name: it.name, addresses: it.addresses),
];

/// A link can exist without internet access, or alongside cellular data.
/// Enumerating our own interfaces sends no packets and needs no peer list.
Future<bool> linkOnLocalNetwork({
  Future<List<ConnectivityResult>> Function()? connectivity,
  Future<List<LinkAdapter>> Function()? interfaces,
}) async {
  try {
    final results =
        await (connectivity ?? ConnectivityMonitor.instance.check)();
    if (results.contains(ConnectivityResult.wifi) ||
        results.contains(ConnectivityResult.ethernet)) {
      return true;
    }
  } catch (_) {
    // An unknown default connection should not block discovery.
    return true;
  }
  try {
    final adapters = await (interfaces ?? _adapters)();
    return adapters.any(
      (adapter) =>
          _localAdapter.hasMatch(adapter.name) &&
          adapter.addresses.any(
            (ip) =>
                (ip.type == InternetAddressType.IPv4 || !ip.isLinkLocal) &&
                linkLanIpAddress(ip),
          ),
    );
  } on Exception {
    // QR and manual pairing still work when the OS hides the adapters.
    return false;
  }
}
