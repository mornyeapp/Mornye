import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:mornye/providers/settings_provider.dart';
import 'package:mornye/services/platform_bridge.dart';

/// The download folder as a person knows it, such as `Music/Mornye`: without
/// the path of the storage it is on, and read from its address where no name
/// was saved.
String downloadFolderName(String directory) {
  var name = directory;
  if (name.startsWith('content://')) {
    final segments = Uri.tryParse(name)?.pathSegments ?? const [];
    name = segments.lastOrNull ?? '';
    name = name.substring(name.indexOf(':') + 1);
  }
  name = name.replaceFirst(RegExp(r'^/storage/(emulated/\d+|[^/]+)(/|$)'), '');
  return name.replaceAll(RegExp(r'^/+|/+$'), '');
}

/// Opens the Android SAF tree picker and stores the chosen tree as the
/// download folder. Returns true when a folder was saved. When
/// [setStorageModeFirst] is true the storage mode is switched to 'saf' before
/// the tree URI is stored.
Future<bool> pickAndStoreSafDownloadTree(
  WidgetRef ref, {
  bool setStorageModeFirst = true,
}) async {
  final result = await PlatformBridge.pickSafTree();
  if (result == null) return false;
  final treeUri = result['tree_uri'] as String? ?? '';
  final displayName = result['display_name'] as String? ?? '';
  if (treeUri.isEmpty) return false;
  final notifier = ref.read(settingsProvider.notifier);
  if (setStorageModeFirst) notifier.setStorageMode('saf');
  notifier.setDownloadTreeUri(
    treeUri,
    displayName: displayName.isNotEmpty ? displayName : treeUri,
  );
  return true;
}
