import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:mornye/l10n/l10n.dart';
import 'package:mornye/screens/settings/link_pairing_dialogs.dart'
    show linkPairingErrorMessage;
import 'package:mornye/services/link/client/link_client_controller.dart';
import 'package:mornye/services/link/client/link_client_discovery.dart';
import 'package:mornye/services/link/client/link_client_pairing.dart';
import 'package:mornye/services/link/link_client_api.dart';
import 'package:mornye/services/link/link_pairing_code.dart';

/// Where another device can be reached, and what is known about it.
@immutable
class LinkPairingPlace {
  const LinkPairingPlace({
    required this.host,
    required this.port,
    this.serverId,
    this.name = '',
    this.isPhone = false,
    this.discovered,
    this.typed,
    this.reusePairing = false,
  });

  LinkPairingPlace.found(LinkDiscoveredServer server)
    : this(
        host: server.host,
        port: server.port,
        serverId: server.serverId,
        name: server.name,
        isPhone: server.isPhone,
        discovered: server,
        typed: false,
      );

  final String host;
  final int port;
  final String? serverId;
  final String name;
  final bool isPhone;

  /// The announced addresses and certificate, if discovery found it.
  final LinkDiscoveredServer? discovered;

  /// Whether the person typed the address; null keeps what a known device
  /// had.
  final bool? typed;

  /// A device that is paired already only takes this address.
  final bool reusePairing;

  String get id => serverId ?? host;
}

enum LinkPairingPhase {
  /// Looking for devices.
  look,

  /// A device was chosen and has not answered yet.
  reach,

  /// The other device was asked and has shown no code yet.
  ask,

  /// Both screens show the code.
  compare,

  /// The person here agreed, the one there has not.
  wait,

  /// The other device let this one in without a code.
  uncompared,

  /// The PIN of the other device is typed here.
  pin,

  /// The PIN is on its way.
  check,

  /// It ended without a pairing, see [LinkPairingSession.error].
  failed,

  /// The person here saw another code.
  differs,
  connected,
}

typedef LinkText = String Function(AppLocalizations l10n);

/// Pairs this phone with one other device, from choosing it to its record.
/// Nothing is saved before the person here agreed or typed the PIN.
class LinkPairingSession extends ChangeNotifier {
  LinkPairingSession(this._link, this._servers);

  final LinkClientController _link;

  /// The devices that are paired by now.
  final List<LinkServerRecord> Function() _servers;

  LinkPairingPhase _phase = LinkPairingPhase.look;
  LinkPairingPhase get phase => _phase;

  /// The chosen device.
  LinkPairingPlace? place;
  LinkPairingTarget? _target;

  /// Why the last device could not be reached, until another is chosen.
  ({LinkText? title, LinkText message})? problem;
  LinkPairingError? error;

  /// The code to compare, once the other device shows it.
  String? code;
  String pin = '';

  /// The last PIN was wrong.
  bool wrongPin = false;
  bool _usesPin = false;

  /// The other person agreed as well; only saving is left.
  bool approved = false;
  LinkServerRecord? record;

  LinkPairingCancellation? _cancellation;
  Completer<bool>? _confirming;
  bool _agreed = false;

  /// Answers to anything older than this are ignored.
  int _run = 0;

  String get name => record?.name.isNotEmpty ?? false
      ? record!.name
      : _target?.info.name.isNotEmpty ?? false
      ? _target!.info.name
      : place?.name.isNotEmpty ?? false
      ? place!.name
      : place?.host ?? '';

  bool get isPhone => switch (_target?.info.platform ?? '') {
    'android' || 'ios' => true,
    '' => place?.isPhone ?? false,
    _ => false,
  };

  /// The code the other device shows beside its PIN.
  String get shortFingerprint => _target?.shortFingerprint ?? '';

  /// Whether the other device said that it shows a PIN.
  bool get pinOpen => _target?.info.pairing ?? false;

  /// Whether the PIN can take over from the code.
  bool get canUsePin => switch (_phase) {
    LinkPairingPhase.ask ||
    LinkPairingPhase.compare ||
    LinkPairingPhase.wait ||
    LinkPairingPhase.uncompared => !approved,
    LinkPairingPhase.failed => !_usesPin,
    _ => false,
  };

  void _to(LinkPairingPhase phase) {
    _phase = phase;
    notifyListeners();
  }

  @override
  void dispose() {
    // An approval that comes later must not pair this phone unseen.
    _stop();
    super.dispose();
  }

  void _stop() {
    _run++;
    _cancellation?.cancel();
    _cancellation = null;
    _answer(false);
  }

  void _answer(bool agreed) {
    final confirming = _confirming;
    _confirming = null;
    confirming?.complete(agreed);
  }

  /// Ends what is under way and looks for devices again.
  void leave() {
    _stop();
    problem = null;
    error = null;
    _target = null;
    _to(LinkPairingPhase.look);
  }

  void _failToReach(LinkText message, {LinkText? title}) {
    problem = (title: title, message: message);
    _target = null;
    _to(LinkPairingPhase.look);
  }

  void _failToReachWith(LinkPairingError error) => _failToReach(
    (l10n) => linkPairingErrorMessage(l10n, error),
    title: error == LinkPairingError.certificateMismatch
        ? (l10n) => l10n.linkErrorCertificateTitle
        : null,
  );

  /// Says why nothing was chosen, as when the scanner did not open.
  void report(LinkText message) => _failToReach(message);

  /// Asks the device at [place] who it is, then for its code or its PIN.
  Future<void> reach(LinkPairingPlace place) async {
    if (_phase != LinkPairingPhase.look) return;
    _stop();
    final run = _run;
    this.place = place;
    problem = null;
    error = null;
    record = null;
    code = null;
    _to(LinkPairingPhase.reach);
    final LinkPairingTarget target;
    var known = false;
    try {
      final server = place.discovered;
      target = server == null
          ? await _link.probe(place.host, place.port)
          : await _link.probeDiscovered(server);
      if (run != _run) return;
      if (place.reusePairing) {
        known = await _link.reconnectPaired(
          target,
          typed: place.typed ?? false,
        );
      }
    } on LinkPairingException catch (error) {
      if (run == _run) _failToReachWith(error.error);
      return;
    } on Object {
      // Saving the connection failed, such as locked secure storage.
      if (run == _run) _failToReachWith(LinkPairingError.failed);
      return;
    }
    if (run != _run) return;
    _target = target;
    if (known) {
      _connect(
        _servers()
            .where((server) => server.serverId == target.info.serverId)
            .firstOrNull,
      );
    } else if (!target.canPair) {
      _failToReachWith(LinkPairingError.hostOutdated);
    } else if (target.canCompare) {
      unawaited(_ask(target));
    } else {
      usePin();
    }
  }

  /// Pairs with the device whose code was scanned.
  Future<void> reachScanned(String text) async {
    final code = LinkPairingCode.parse(text);
    if (code == null) return report((l10n) => l10n.linkScanUnknown);
    _stop();
    final run = _run;
    place = LinkPairingPlace(
      host: code.hosts.first,
      port: code.port,
      serverId: code.serverId,
    );
    problem = null;
    this.code = null;
    _to(LinkPairingPhase.reach);
    try {
      final record = await _link.pairWithCode(code);
      if (run == _run) _connect(record);
    } on LinkPairingException catch (error) {
      if (run == _run) _failToReachWith(error.error);
    } on Object {
      if (run == _run) _failToReachWith(LinkPairingError.failed);
    }
  }

  Future<void> _ask(LinkPairingTarget target) async {
    _stop();
    final cancellation = _cancellation = LinkPairingCancellation();
    code = null;
    error = null;
    approved = false;
    _agreed = false;
    _usesPin = false;
    _to(LinkPairingPhase.ask);
    try {
      final record = await _link.pairWithoutPin(
        target,
        cancellation: cancellation,
        typed: place?.typed,
        onCode: (code) {
          if (cancellation.isCancelled) return;
          this.code = code;
          _to(LinkPairingPhase.compare);
        },
        confirm: ({required compared}) async {
          if (cancellation.isCancelled) return false;
          approved = compared;
          if (compared && _agreed) {
            notifyListeners();
            return true;
          }
          final confirming = _confirming = Completer<bool>();
          if (!compared) {
            _agreed = false;
            _to(LinkPairingPhase.uncompared);
          }
          return confirming.future;
        },
      );
      if (!cancellation.isCancelled) _connect(record);
    } on LinkPairingException catch (error) {
      if (!cancellation.isCancelled) _fail(error.error);
    } on Object {
      if (!cancellation.isCancelled) _fail(LinkPairingError.failed);
    }
  }

  void _fail(LinkPairingError error) {
    this.error = error;
    _to(LinkPairingPhase.failed);
  }

  void _connect(LinkServerRecord? record) {
    this.record = record;
    _to(LinkPairingPhase.connected);
  }

  /// The person here saw the same code, or takes a device that showed none.
  void agree() {
    if (_agreed) return;
    _agreed = true;
    if (_confirming != null) approved = true;
    _to(LinkPairingPhase.wait);
    _answer(true);
  }

  /// The person here saw another code.
  void refuse() {
    _stop();
    _to(LinkPairingPhase.differs);
  }

  void usePin() {
    _stop();
    _usesPin = true;
    pin = '';
    wrongPin = false;
    error = null;
    _to(LinkPairingPhase.pin);
  }

  void type(int digit) {
    if (_phase != LinkPairingPhase.pin || pin.length >= 6) return;
    pin += '$digit';
    wrongPin = false;
    notifyListeners();
    if (pin.length == 6) unawaited(_sendPin());
  }

  void erase() {
    if (_phase != LinkPairingPhase.pin || pin.isEmpty) return;
    pin = pin.substring(0, pin.length - 1);
    notifyListeners();
  }

  Future<void> _sendPin() async {
    final target = _target;
    if (target == null) return;
    final run = _run;
    // The last digit takes its place first.
    await Future<void>.delayed(const Duration(milliseconds: 350));
    if (run != _run) return;
    _to(LinkPairingPhase.check);
    try {
      final record = await _link.pair(target, pin, typed: place?.typed);
      if (run == _run) _connect(record);
    } on LinkPairingException catch (error) {
      if (run != _run) return;
      if (error.error != LinkPairingError.badPin) return _fail(error.error);
      wrongPin = true;
      _to(LinkPairingPhase.pin);
      await Future<void>.delayed(const Duration(milliseconds: 600));
      if (run != _run || !wrongPin) return;
      pin = '';
      notifyListeners();
    } on Object {
      if (run == _run) _fail(LinkPairingError.failed);
    }
  }

  void retry() {
    final target = _target;
    if (_phase == LinkPairingPhase.differs || target == null) return leave();
    if (_usesPin) return usePin();
    unawaited(_ask(target));
  }
}
