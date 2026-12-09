import 'dart:io';

import 'package:connectivity_plus/connectivity_plus.dart';
import 'package:mornye/services/connectivity_monitor.dart';

/// The streaming qualities a Subsonic connection offers, in kb/s; 0 plays
/// songs as they are stored. As on a Jellyfin client, Wi-Fi and mobile
/// data each have their own (NetworkConnection.streamWifiKbps and
/// streamMobileKbps).
const networkStreamBitrates = <int>[0, 320, 256, 192, 128, 96];

/// Lossy files every engine opens: within the limit the server sends them
/// as they are, and over it converts them to the same codec, so the file
/// type the player was told stays right.
const _lossyFamilies = <String, String>{
  'mp3': 'mp3',
  'aac': 'aac',
  'm4a': 'aac',
  'mp4': 'aac',
  'opus': 'opus',
  'ogg': 'opus',
  'oga': 'opus',
};

/// The codec this device asks a lossless song in, as a Jellyfin device
/// profile does: MP3 for AVPlayer (iOS and macOS), which does not always
/// open Ogg Opus and plays a constant-rate MP3 still being converted with
/// an exact length; Opus elsewhere, the best sound for its size.
String networkStreamCodec({bool? apple}) =>
    (apple ?? (Platform.isIOS || Platform.isMacOS)) ? 'mp3' : 'opus';

/// The Subsonic `stream` arguments for a song of [suffix] at [kbps] (0 for
/// the file as stored). The server decides (Mornye-Python and the Mornye
/// desktop server share the rules): a lossy song within [kbps] goes as it
/// is, anything else is converted at [kbps] at most.
Map<String, String> subsonicStreamArguments({
  required int kbps,
  required String suffix,
  bool? apple,
}) {
  if (kbps <= 0) return const {'format': 'raw'};
  final family = _lossyFamilies[suffix.toLowerCase()];
  return {
    'format': family ?? networkStreamCodec(apple: apple),
    'maxBitRate': '$kbps',
  };
}

/// The file type the player is told for a song of [suffix] streamed at
/// [kbps]: the converted codec for a lossless song.
String networkStreamSuffix({
  required int kbps,
  required String suffix,
  bool? apple,
}) {
  final lower = suffix.toLowerCase();
  if (kbps <= 0 || _lossyFamilies.containsKey(lower)) return lower;
  return networkStreamCodec(apple: apple);
}

/// Whether this device is on mobile data now: a mobile link with no Wi-Fi
/// or Ethernet beside it. Unknown counts as Wi-Fi.
Future<bool> onMobileData() async {
  try {
    final results = await ConnectivityMonitor.instance.check();
    return results.contains(ConnectivityResult.mobile) &&
        !results.contains(ConnectivityResult.wifi) &&
        !results.contains(ConnectivityResult.ethernet);
  } catch (_) {
    return false;
  }
}
