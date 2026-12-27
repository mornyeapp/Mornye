import 'dart:io';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:permission_handler/permission_handler.dart';

/// Asks for the notification permission; true once notices may show.
/// Desktops and Android before 13 need no request.
final notificationPermissionRequestProvider = Provider<Future<bool> Function()>(
  (ref) => () async {
    if (!Platform.isAndroid && !Platform.isIOS) return true;
    final status = await Permission.notification.request();
    return status.isGranted || status.isProvisional;
  },
);
