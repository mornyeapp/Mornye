import 'dart:async';

import 'package:mornye/services/link/client/link_client_bonsoir.dart';
import 'package:mornye/services/link/client/link_client_discovery.dart';
import 'package:mornye/utils/logger.dart';

/// On iOS the system browses the two declared BluOS services. Only the
/// resolved addresses go to the Cast sender, which owns the device list.
class BluosBonjour {
  BluosBonjour({LinkServiceBrowser Function(String type)? browser})
    : _create =
          browser ?? ((type) => BonsoirLinkServiceBrowser(serviceType: type));

  final LinkServiceBrowser Function(String type) _create;
  final _running = <LinkServiceBrowser>{};
  int _generation = 0;

  void start(Future<void> Function(Map<String, Object?>) publish) {
    stop();
    for (final type in const ['_musc._tcp', '_musp._tcp']) {
      unawaited(_browse(type, _generation, publish));
    }
  }

  Future<void> _browse(
    String type,
    int generation,
    Future<void> Function(Map<String, Object?>) publish,
  ) async {
    final browser = _create(type);
    var started = false;
    try {
      final events = await browser.start();
      if (generation != _generation) return;
      _running.add(browser);
      started = true;
      await for (final event in events) {
        if (generation != _generation) break;
        await publish({
          'type': type,
          'name': event.name,
          if (event is LinkServiceResolved) ...{
            'port': event.port,
            'addresses': event.addresses,
          },
        });
      }
    } on Object {
      if (generation == _generation) {
        AppLogger('Cast').w('Could not browse BluOS players with Bonjour');
      }
    } finally {
      // A sheet can close while the native browser is initializing.
      if (!started || _running.remove(browser)) await _stop(browser);
    }
  }

  Future<void> _stop(LinkServiceBrowser browser) async {
    try {
      await browser.stop();
    } on Object {
      AppLogger('Cast').w('Could not close a Bonjour browser');
    }
  }

  void stop() {
    _generation++;
    for (final browser in _running) {
      unawaited(_stop(browser));
    }
    _running.clear();
  }
}
