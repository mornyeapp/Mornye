import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:share_plus/share_plus.dart';

/// Returns false if the user dismissed the save or share dialog.
Future<bool> exportGeneratedFile(File file, String title) async {
  if (defaultTargetPlatform == TargetPlatform.linux) {
    const channel = MethodChannel('com.zarz.mornye/window');
    return await channel.invokeMethod<bool>('saveExportFile', file.path) ??
        false;
  }
  final result = await SharePlus.instance.share(
    ShareParams(files: [XFile(file.path)], text: title),
  );
  return result.status != ShareResultStatus.dismissed;
}
