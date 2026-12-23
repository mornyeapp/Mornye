import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math';
import 'dart:typed_data';

import 'package:mornye/services/dlna/upnp.dart';

class WifiSubnet {
  WifiSubnet(this.address, this.prefix) {
    if (address.type != InternetAddressType.IPv4 || prefix < 1 || prefix > 32) {
      throw ArgumentError('Expected an IPv4 subnet');
    }
  }
  final InternetAddress address;
  final int prefix;

  bool contains(InternetAddress peer) {
    if (peer.type != InternetAddressType.IPv4 || peer.isMulticast) return false;
    final mask = (0xffffffff << (32 - prefix)) & 0xffffffff;
    int ip(InternetAddress value) =>
        ByteData.sublistView(value.rawAddress).getUint32(0);
    return (ip(address) & mask) == (ip(peer) & mask);
  }
}

class DlnaDiscovery {
  DlnaDiscovery(this.uuid, this.location);

  static const _port = 1900;
  static const _group = '239.255.255.250';
  static const _server = 'Android/1.0 UPnP/1.0 Mornye/1.0';
  final String uuid;
  final String location;
  final _random = Random();
  RawDatagramSocket? _socket;
  Timer? _heartbeat;
  final _pending = <Timer>{};
  late final _targets = [
    'upnp:rootdevice',
    uuid,
    mediaServerType,
    contentDirectory,
    connectionManager,
  ];

  String _usn(String target) => target == uuid ? uuid : '$uuid::$target';

  Iterable<String> answers(String message) sync* {
    final lines = const LineSplitter().convert(message);
    if (lines.isEmpty || lines.first.trim() != 'M-SEARCH * HTTP/1.1') return;
    final fields = <String, String>{};
    for (final line in lines.skip(1)) {
      final colon = line.indexOf(':');
      if (colon > 0) {
        fields[line.substring(0, colon).trim().toLowerCase()] = line
            .substring(colon + 1)
            .trim();
      }
    }
    if (fields['man']?.toLowerCase() != '"ssdp:discover"') return;
    final search = fields['st']?.toLowerCase();
    for (final target in _targets) {
      if (search != 'ssdp:all' && search != target.toLowerCase()) continue;
      yield 'HTTP/1.1 200 OK\r\nCACHE-CONTROL: max-age=180\r\n'
          'DATE: ${HttpDate.format(DateTime.now())}\r\nEXT:\r\nLOCATION: $location\r\n'
          'SERVER: $_server\r\nST: $target\r\nUSN: ${_usn(target)}\r\n\r\n';
    }
  }

  Future<void> start(WifiSubnet wifi, void Function() onLost) async {
    final interfaces = await NetworkInterface.list(
      type: InternetAddressType.IPv4,
    );
    final local = interfaces.firstWhere(
      (it) => it.addresses.any((a) => a.address == wifi.address.address),
    );
    final socket = await RawDatagramSocket.bind(
      InternetAddress.anyIPv4,
      _port,
      reuseAddress: true,
    );
    _socket = socket;
    try {
      socket
        ..writeEventsEnabled = false
        ..multicastHops = 2
        ..joinMulticast(InternetAddress(_group), local);
      socket.listen(
        (event) {
          if (event != RawSocketEvent.read) return;
          final packet = socket.receive();
          if (packet == null ||
              packet.data.length > 4096 ||
              packet.port < 1024 ||
              !wifi.contains(packet.address) ||
              _pending.length >= 32) {
            return;
          }
          final replies = answers(
            ascii.decode(packet.data, allowInvalid: true),
          ).toList();
          if (replies.isEmpty) return;
          late final Timer timer;
          timer = Timer(Duration(milliseconds: _random.nextInt(300)), () {
            _pending.remove(timer);
            for (final reply in replies) {
              _send(reply, packet.address, packet.port);
            }
          });
          _pending.add(timer);
        },
        onError: (Object _) => onLost(),
        onDone: () {
          if (_socket != null) onLost();
        },
      );
      _announce(true);
      _heartbeat = Timer.periodic(
        const Duration(seconds: 80),
        (_) => _announce(true),
      );
    } on Object {
      _socket = null;
      socket.close();
      rethrow;
    }
  }

  void _send(String data, InternetAddress address, int port) {
    try {
      _socket?.send(ascii.encode(data), address, port);
    } on SocketException {
      // The Wi-Fi link can disappear before Android reports the loss.
    }
  }

  void _announce(bool alive) {
    final info = alive
        ? 'CACHE-CONTROL: max-age=180\r\nLOCATION: $location\r\nSERVER: $_server\r\n'
        : '';
    for (final target in _targets) {
      _send(
        'NOTIFY * HTTP/1.1\r\nHOST: $_group:$_port\r\n${info}NT: $target\r\n'
        'NTS: ssdp:${alive ? "alive" : "byebye"}\r\nUSN: ${_usn(target)}\r\n\r\n',
        InternetAddress(_group),
        _port,
      );
    }
  }

  void close() {
    _heartbeat?.cancel();
    for (final timer in _pending) {
      timer.cancel();
    }
    _pending.clear();
    _announce(false);
    final socket = _socket;
    _socket = null;
    socket?.close();
  }
}
