import 'dart:io' show Platform;

import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:mornye/utils/android_tv.dart';

final lyricsAccessibilityServiceProvider = StreamProvider.autoDispose<bool>(
  (ref) => _accessibilityService(),
);

Stream<bool> _accessibilityService() {
  if (!Platform.isAndroid || isAndroidTv) return const Stream.empty();
  return const EventChannel(
    'com.zarz.mornye/lyrics_accessibility',
  ).receiveBroadcastStream().map((event) => event != false);
}

/// A semantics query can leave Android reporting accessible navigation
/// after the query ends. Only relax the lyrics timeout guard on a confirmed
/// inactive signal. Leave MediaQuery and other accessibility features alone.
class LyricsAccessibility extends ConsumerWidget {
  const LyricsAccessibility({super.key, required this.child});

  final Widget child;

  static bool accessibleNavigationOf(BuildContext context) {
    if (!MediaQuery.accessibleNavigationOf(context)) return false;
    final status = context
        .dependOnInheritedWidgetOfExactType<_LyricsNavigation>();
    return status?.serviceInactive != true;
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final serviceInactive =
        MediaQuery.accessibleNavigationOf(context) &&
        ref.watch(lyricsAccessibilityServiceProvider).asData?.value == false;
    return _LyricsNavigation(serviceInactive: serviceInactive, child: child);
  }
}

class _LyricsNavigation extends InheritedWidget {
  const _LyricsNavigation({
    required this.serviceInactive,
    required super.child,
  });

  final bool serviceInactive;

  @override
  bool updateShouldNotify(_LyricsNavigation oldWidget) =>
      serviceInactive != oldWidget.serviceInactive;
}
