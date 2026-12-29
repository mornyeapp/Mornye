import 'package:mornye/services/outside/outside_bridge.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Which new versions the person has heard of or does not want. Android keeps
/// them where its daily check can read them while the app is closed.
abstract final class VersionMemory {
  static const _skippedKey = 'update_skipped_version';
  static const _toldKey = 'update_told_version';

  static Future<bool> skipped(String version) async =>
      version == await OutsideBridge.skippedVersion() ||
      version == await _read(_skippedKey);

  static Future<void> skip(String version) => _write(_skippedKey, version);

  static Future<bool> told(String version) async =>
      version == await _read(_toldKey);

  static Future<void> tell(String version) async {
    await _write(_toldKey, version);
    await OutsideBridge.toldVersion(version);
  }

  static Future<String?> _read(String key) async =>
      (await SharedPreferences.getInstance()).getString(key);

  static Future<void> _write(String key, String version) async {
    await (await SharedPreferences.getInstance()).setString(key, version);
  }
}

/// The first points of a release's [notes], the heading of each or its first
/// sentence, as VersionNotice makes them on Android.
List<String> releaseHighlights(String notes) => [
  for (final line in notes.split('\n').map((line) => line.trim()))
    if (line.startsWith('- ') || line.startsWith('* '))
      _headingOrSentence(line.substring(2)),
].where((line) => line.isNotEmpty).take(3).toList();

final _link = RegExp(r'\[([^\]]+)\]\([^)]*\)');
final _heading = RegExp(r'^\*\*([^*]+?)(?::\*\*|\*\*:)');
final _marks = RegExp('[*`_]{1,3}');

String _headingOrSentence(String line) {
  final point = line.trim().replaceAllMapped(_link, (match) => match[1]!);
  final plain = (_heading.firstMatch(point)?[1] ?? point)
      .replaceAll(_marks, '')
      .split('. ')
      .first;
  return plain.endsWith('.') ? plain.substring(0, plain.length - 1) : plain;
}
