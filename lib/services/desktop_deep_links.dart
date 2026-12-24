import 'dart:async';

import 'package:app_links/app_links.dart';
import 'package:mornye/services/platform_bridge.dart';
import 'package:mornye/services/shell_navigation_service.dart';
import 'package:mornye/utils/logger.dart';

final _log = AppLogger('DeepLinks');

/// Receives Search links on every platform. Mobile handles authentication
/// natively. Desktop gets the launch URL and later ones through app_links
/// (Apple events on macOS, the single-instance forwarding in the Windows and
/// Linux runners). Extension callbacks go to the backend inbox, which then
/// raises `extensionAuthCallbackReceived` like the mobile hosts do.
class DesktopDeepLinks {
  DesktopDeepLinks({
    Stream<Uri>? links,
    Future<bool> Function(String url)? queueCallback,
    this.handleCallbacks = true,
  }) : _links = links,
       _queueCallback =
           queueCallback ?? PlatformBridge.queueExtensionCallbackUrl;

  final Stream<Uri>? _links;
  final bool handleCallbacks;
  final Future<bool> Function(String url) _queueCallback;
  StreamSubscription<Uri>? _subscription;

  static bool isAppLink(Uri uri) => uri.scheme.toLowerCase() == 'mornye';

  /// The URL without its query, which carries one time codes and grants.
  static String describe(Uri uri) =>
      '${uri.scheme}://${uri.host}${uri.path}${uri.hasQuery ? '?...' : ''}';

  /// Starts listening; app_links replays the launch URL to the first
  /// listener.
  void start() {
    _subscription ??= (_links ?? AppLinks().uriLinkStream).listen(
      (uri) => unawaited(handle(uri)),
      onError: (Object _) => _log.w('Deep link stream failed'),
    );
  }

  /// Accept a single text query. Never forward a malformed search to the
  /// callback inbox or pass a nested URL to the metadata entry point.
  static String? searchQuery(Uri uri) {
    if (!isAppLink(uri) ||
        uri.host != 'search' ||
        uri.userInfo.isNotEmpty ||
        uri.hasPort ||
        uri.hasFragment ||
        (uri.path.isNotEmpty && uri.path != '/') ||
        uri.query.length > 6144) {
      return null;
    }
    try {
      final fields = uri.queryParametersAll;
      final values = fields['q'];
      if (fields.length != 1 || values == null || values.length != 1) {
        return null;
      }
      final query = values.single.trim();
      if (query.length < 2 ||
          query.length > 512 ||
          RegExp(r'[\x00-\x1f\x7f]').hasMatch(query) ||
          query.contains('://') ||
          query.toLowerCase().startsWith('spotify:')) {
        return null;
      }
      return query;
    } on FormatException {
      return null;
    }
  }

  Future<bool> handle(Uri uri) async {
    if (!isAppLink(uri)) return false;
    if (uri.host == 'search') {
      final query = searchQuery(uri);
      if (query == null) return false;
      ShellNavigationService.requestSearch(query: query);
      return true;
    }
    if (!handleCallbacks) return false;
    _log.i('Received deep link ${describe(uri)}');
    try {
      final queued = await _queueCallback(uri.toString());
      if (!queued) _log.d('Deep link is not an extension callback');
      return queued;
    } catch (_) {
      _log.w('Could not hand the deep link to the backend');
      return false;
    }
  }

  Future<void> dispose() async {
    await _subscription?.cancel();
    _subscription = null;
  }
}
