import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:mornye/utils/desktop_platform.dart';
import 'package:mornye/utils/seasonal_decoration.dart';

/// Whether a computer can show the holiday icon: in the Dock on macOS, on the
/// window and taskbar on Windows, only while the app is open. Linux desktops
/// take the icon from an installed file.
bool get desktopHolidayIconOffered =>
    isDesktopPlatform && defaultTargetPlatform != TargetPlatform.linux;

/// Puts the holiday icon on in its season while its switch is on.
final desktopHolidayIconProvider = Provider<void>((ref) {
  ref.listen(holidayDecorationProvider, (before, holiday) {
    if (holiday || before == true) unawaited(_show(holiday));
  }, fireImmediately: true);
});

Future<void> _show(bool holiday) async {
  try {
    await const MethodChannel(
      'com.zarz.mornye/window',
    ).invokeMethod<void>('setHolidayIcon', holiday);
  } on MissingPluginException {
    // A runner without the icon keeps the usual one.
  }
}
