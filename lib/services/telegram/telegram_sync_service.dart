import 'dart:async';
import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:mornye/services/backend/backend_channel.dart';
import 'package:mornye/services/platform_bridge.dart';
import 'package:mornye/services/secure_storage_options.dart';
import 'package:mornye/services/telegram/telegram_mobile_channel.dart';
import 'package:mornye/utils/desktop_platform.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';

/// What the sync does with the chosen folder.
enum TelegramSyncMode { upload, download, both }

/// The account's sign-in state as the backend reports it.
class TelegramStatus {
  const TelegramStatus({
    required this.configured,
    required this.signedIn,
    required this.syncing,
  });

  final bool configured;
  final bool signedIn;
  final bool syncing;
}

/// A step of the second login stage.
enum TelegramLoginStep { signedIn, passwordRequired }

class TelegramLoginResult {
  const TelegramLoginResult(this.step, {this.hint});
  final TelegramLoginStep step;

  /// The password hint set in the user's Telegram account, if any.
  final String? hint;
}

/// One progress message from a running sync.
sealed class TelegramSyncEvent {
  const TelegramSyncEvent();

  /// Null for a message this version does not know.
  static TelegramSyncEvent? parse(Object? raw) {
    if (raw is! Map) return null;
    int number(String key) => (raw[key] as num?)?.toInt() ?? 0;
    String text(String key) => raw[key]?.toString() ?? '';
    switch (raw['type']) {
      case 'scanned':
        return TelegramScanned(
          local: number('local'),
          remote: number('remote'),
        );
      case 'planned':
        return TelegramPlanned(
          uploads: number('uploads'),
          downloads: number('downloads'),
        );
      case 'uploaded':
        return TelegramFileDone(path: text('path'), upload: true);
      case 'downloaded':
        return TelegramFileDone(path: text('path'), upload: false);
      case 'failed':
        return TelegramFileFailed(path: text('path'), reason: text('reason'));
      case 'done':
        return TelegramSyncDone(
          uploaded: number('uploaded'),
          downloaded: number('downloaded'),
          failed: number('failed'),
          cancelled: raw['cancelled'] == true,
        );
      case 'error':
        return TelegramSyncError(reason: text('reason'));
    }
    return null;
  }
}

class TelegramScanned extends TelegramSyncEvent {
  const TelegramScanned({required this.local, required this.remote});
  final int local;
  final int remote;
}

class TelegramPlanned extends TelegramSyncEvent {
  const TelegramPlanned({required this.uploads, required this.downloads});
  final int uploads;
  final int downloads;
}

class TelegramFileDone extends TelegramSyncEvent {
  const TelegramFileDone({required this.path, required this.upload});
  final String path;
  final bool upload;
}

class TelegramFileFailed extends TelegramSyncEvent {
  const TelegramFileFailed({required this.path, required this.reason});
  final String path;
  final String reason;
}

class TelegramSyncDone extends TelegramSyncEvent {
  const TelegramSyncDone({
    required this.uploaded,
    required this.downloaded,
    required this.failed,
    required this.cancelled,
  });
  final int uploaded;
  final int downloaded;
  final int failed;
  final bool cancelled;
}

class TelegramSyncError extends TelegramSyncEvent {
  const TelegramSyncError({required this.reason});
  final String reason;
}

/// The API ID and hash a user creates at my.telegram.org.
class TelegramCredentials {
  const TelegramCredentials({required this.apiId, required this.apiHash});
  final int apiId;
  final String apiHash;
}

/// Library sync through the user's own Telegram account. All network work
/// happens in the Rust backend (`crates/telegram`); this class holds the
/// credentials in the platform secure store and turns calls into backend
/// methods.
class TelegramSyncService {
  TelegramSyncService({
    BackendChannel? channel,
    Future<String?> Function(String key)? read,
    Future<void> Function(String key, String? value)? write,
    Future<String> Function()? sessionPath,
    Stream<Object?> Function()? eventSource,
  }) : _channel = channel ?? _defaultChannel(),
       _eventSource = eventSource ?? _defaultEvents,
       _read = read ?? ((key) => _storage.read(key: key)),
       _write =
           write ??
           ((key, value) => value == null
               ? _storage.delete(key: key)
               : _storage.write(key: key, value: value)),
       _sessionPath = sessionPath ?? _defaultSessionPath;

  static final instance = TelegramSyncService();

  static const _storage = FlutterSecureStorage(
    aOptions: secureStorageAndroidOptions,
    mOptions: secureStorageMacOsOptions,
  );
  static const _apiIdKey = 'telegram_sync_api_id';
  static const _apiHashKey = 'telegram_sync_api_hash';

  final BackendChannel _channel;
  final Future<String?> Function(String key) _read;
  final Future<void> Function(String key, String? value) _write;
  final Future<String> Function() _sessionPath;
  final Stream<Object?> Function() _eventSource;

  /// Desktop calls the Rust library through the backend channel; Android
  /// reaches it through the Telegram host plugin.
  static BackendChannel _defaultChannel() =>
      isDesktopPlatform ? backendChannel : TelegramMobileChannel.shared;

  static Stream<Object?> _defaultEvents() => isDesktopPlatform
      ? PlatformBridge.telegramEvents()
      : TelegramMobileChannel.shared.telegramEvents();

  static Future<String> _defaultSessionPath() async {
    final dir = await getApplicationSupportDirectory();
    return p.join(dir.path, 'telegram', 'session.json');
  }

  /// Live progress of a running sync.
  Stream<TelegramSyncEvent> events() => _eventSource()
      .map(TelegramSyncEvent.parse)
      .where((event) => event != null)
      .cast<TelegramSyncEvent>();

  /// Whether this build's backend can run Telegram sync at all. A backend
  /// without it answers [MissingPluginException].
  Future<bool> isAvailable() async {
    try {
      await _channel.invokeMethod<Object>('telegramStatus');
      return true;
    } on MissingPluginException {
      return false;
    }
  }

  Future<TelegramCredentials?> credentials() async {
    final id = int.tryParse(await _read(_apiIdKey) ?? '');
    final hash = await _read(_apiHashKey);
    if (id == null || hash == null || hash.isEmpty) return null;
    return TelegramCredentials(apiId: id, apiHash: hash);
  }

  Future<void> saveCredentials(TelegramCredentials value) async {
    await _write(_apiIdKey, value.apiId.toString());
    await _write(_apiHashKey, value.apiHash);
  }

  Future<void> forgetCredentials() async {
    await _write(_apiIdKey, null);
    await _write(_apiHashKey, null);
  }

  Future<Map<Object?, Object?>> _call(
    String method, [
    Map<String, Object?>? arguments,
  ]) async {
    final result = await _channel.invokeMethod<Map<Object?, Object?>>(
      method,
      arguments,
    );
    return result ?? const {};
  }

  Future<TelegramStatus> status() async {
    final r = await _call('telegramStatus');
    return TelegramStatus(
      configured: r['configured'] == true,
      signedIn: r['signedIn'] == true,
      syncing: r['syncing'] == true,
    );
  }

  /// Opens the session with the saved credentials. Returns whether the
  /// account is already signed in.
  Future<bool> connect(TelegramCredentials credentials) async {
    final r = await _call('telegramConnect', {
      'apiId': credentials.apiId,
      'apiHash': credentials.apiHash,
      'sessionPath': await _sessionPath(),
    });
    return r['signedIn'] == true;
  }

  Future<void> requestCode(String phone) =>
      _call('telegramRequestCode', {'phone': phone.trim()});

  Future<TelegramLoginResult> submitCode(String code) async {
    final r = await _call('telegramSubmitCode', {'code': code.trim()});
    return r['status'] == 'passwordRequired'
        ? TelegramLoginResult(
            TelegramLoginStep.passwordRequired,
            hint: r['hint'] as String?,
          )
        : const TelegramLoginResult(TelegramLoginStep.signedIn);
  }

  Future<void> submitPassword(String password) =>
      _call('telegramSubmitPassword', {'password': password});

  /// Signs out of Telegram and removes the session file.
  Future<void> signOut() async {
    await _call('telegramSignOut');
    try {
      await File(await _sessionPath()).delete();
    } on FileSystemException {
      // Already gone.
    }
  }

  Future<void> startSync({
    required String folder,
    required TelegramSyncMode mode,
  }) => _call('telegramStartSync', {'root': folder, 'mode': mode.name});

  Future<void> cancelSync() => _call('telegramCancelSync');
}
