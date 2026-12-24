import 'dart:io';

/// What the code on a device's pairing dialog holds: where the device is,
/// its certificate, and the secret of its open pairing window. A phone reads
/// it with the scanner in the app only. It is no link, so nothing outside
/// the app can start a pairing with it.
class LinkPairingCode {
  const LinkPairingCode({
    required this.fingerprint,
    required this.secret,
    required this.serverId,
    required this.port,
    required this.hosts,
  });

  /// Reads a scanned [text], or null when it is no such code.
  static LinkPairingCode? parse(String text) {
    final parts = text.trim().toLowerCase().split('/');
    if (parts.length != 6 || parts.first != _version) return null;
    final [_, fingerprint, secret, serverId, port, hosts] = parts;
    final code = LinkPairingCode(
      fingerprint: fingerprint,
      secret: secret,
      serverId: serverId,
      port: RegExp(r'^\d{1,5}$').hasMatch(port) ? int.parse(port) : 0,
      hosts: hosts.split('+'),
    );
    return code._isValid ? code : null;
  }

  static const _version = 'mornye1';

  /// More addresses would only make the drawing finer.
  static const maxHosts = 6;

  /// Lowercase hex SHA-256 of the certificate.
  final String fingerprint;

  /// 128 random bits in lowercase hex, valid while the window is open.
  final String secret;
  final String serverId;
  final int port;

  /// IP addresses the device can be reached at.
  final List<String> hosts;

  bool get _isValid =>
      RegExp(r'^[0-9a-f]{64}$').hasMatch(fingerprint) &&
      RegExp(r'^[0-9a-f]{32}$').hasMatch(secret) &&
      RegExp(r'^[0-9a-z-]{1,64}$').hasMatch(serverId) &&
      port > 0 &&
      port <= 65535 &&
      hosts.isNotEmpty &&
      hosts.length <= maxHosts &&
      hosts.every((host) => InternetAddress.tryParse(host) != null);

  /// The text to draw, or null when a part does not fit the format. Capitals,
  /// digits and `/ + - . :` only, which a QR code stores compactly.
  String? encode() => _isValid
      ? [
          _version,
          fingerprint,
          secret,
          serverId,
          port,
          hosts.join('+'),
        ].join('/').toUpperCase()
      : null;
}
