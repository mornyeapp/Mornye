import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:mornye/services/telegram/telegram_sync_service.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Where the sign-in stands.
enum TelegramPhase {
  loading,

  /// This build has no Telegram support in its backend.
  unavailable,
  needsCredentials,
  needsPhone,
  needsCode,
  needsPassword,
  ready,
}

class TelegramSyncState {
  const TelegramSyncState({
    this.phase = TelegramPhase.loading,
    this.busy = false,
    this.error,
    this.passwordHint,
    this.folder = '',
    this.mode = TelegramSyncMode.both,
    this.syncing = false,
    this.plannedUploads = 0,
    this.plannedDownloads = 0,
    this.uploaded = 0,
    this.downloaded = 0,
    this.failed = 0,
    this.current = '',
    this.finished = false,
    this.cancelled = false,
    this.failures = const [],
  });

  final TelegramPhase phase;

  /// A sign-in call is in flight.
  final bool busy;
  final String? error;
  final String? passwordHint;
  final String folder;
  final TelegramSyncMode mode;
  final bool syncing;
  final int plannedUploads;
  final int plannedDownloads;
  final int uploaded;
  final int downloaded;
  final int failed;

  /// The file most recently finished, for the progress line.
  final String current;

  /// A run ended since the last start, so the summary is shown.
  final bool finished;
  final bool cancelled;
  final List<String> failures;

  int get plannedTotal => plannedUploads + plannedDownloads;
  int get doneTotal => uploaded + downloaded + failed;

  TelegramSyncState copyWith({
    TelegramPhase? phase,
    bool? busy,
    Object? error = _keep,
    Object? passwordHint = _keep,
    String? folder,
    TelegramSyncMode? mode,
    bool? syncing,
    int? plannedUploads,
    int? plannedDownloads,
    int? uploaded,
    int? downloaded,
    int? failed,
    String? current,
    bool? finished,
    bool? cancelled,
    List<String>? failures,
  }) => TelegramSyncState(
    phase: phase ?? this.phase,
    busy: busy ?? this.busy,
    error: identical(error, _keep) ? this.error : error as String?,
    passwordHint: identical(passwordHint, _keep)
        ? this.passwordHint
        : passwordHint as String?,
    folder: folder ?? this.folder,
    mode: mode ?? this.mode,
    syncing: syncing ?? this.syncing,
    plannedUploads: plannedUploads ?? this.plannedUploads,
    plannedDownloads: plannedDownloads ?? this.plannedDownloads,
    uploaded: uploaded ?? this.uploaded,
    downloaded: downloaded ?? this.downloaded,
    failed: failed ?? this.failed,
    current: current ?? this.current,
    finished: finished ?? this.finished,
    cancelled: cancelled ?? this.cancelled,
    failures: failures ?? this.failures,
  );

  static const _keep = Object();

  /// Folds one backend progress message into the state.
  TelegramSyncState apply(TelegramSyncEvent event) => switch (event) {
    TelegramScanned() => this,
    TelegramPlanned(:final uploads, :final downloads) => copyWith(
      plannedUploads: uploads,
      plannedDownloads: downloads,
    ),
    TelegramFileDone(:final path, :final upload) => copyWith(
      uploaded: uploaded + (upload ? 1 : 0),
      downloaded: downloaded + (upload ? 0 : 1),
      current: path,
    ),
    TelegramFileFailed(:final path, :final reason) => copyWith(
      failed: failed + 1,
      current: path,
      // Keep the list short: a bad network fails every file the same way.
      failures: failures.length < 20 ? [...failures, '$path: $reason'] : null,
    ),
    TelegramSyncDone(:final cancelled) => copyWith(
      syncing: false,
      finished: true,
      cancelled: cancelled,
      current: '',
    ),
    TelegramSyncError(:final reason) => copyWith(
      syncing: false,
      finished: true,
      error: reason,
      current: '',
    ),
  };
}

final telegramSyncServiceProvider = Provider<TelegramSyncService>(
  (ref) => TelegramSyncService.instance,
);

final telegramSyncProvider =
    NotifierProvider<TelegramSyncController, TelegramSyncState>(
      TelegramSyncController.new,
    );

class TelegramSyncController extends Notifier<TelegramSyncState> {
  static const _folderKey = 'telegram_sync_folder';
  static const _modeKey = 'telegram_sync_mode';

  StreamSubscription<TelegramSyncEvent>? _events;

  TelegramSyncService get _service => ref.read(telegramSyncServiceProvider);

  @override
  TelegramSyncState build() {
    ref.onDispose(() => _events?.cancel());
    unawaited(_load());
    return const TelegramSyncState();
  }

  String _message(Object error) {
    final text = error.toString();
    return text.startsWith('PlatformException(')
        ? text.replaceFirst(RegExp(r'^PlatformException\([^,]*, '), '')
        : text;
  }

  Future<void> _load() async {
    try {
      if (!await _service.isAvailable()) {
        state = state.copyWith(phase: TelegramPhase.unavailable);
        return;
      }
      final prefs = await SharedPreferences.getInstance();
      final mode = TelegramSyncMode.values
          .asNameMap()[prefs.getString(_modeKey)];
      state = state.copyWith(
        folder: prefs.getString(_folderKey) ?? '',
        mode: mode ?? TelegramSyncMode.both,
      );
      _events ??= _service.events().listen(_onEvent);
      final saved = await _service.credentials();
      if (saved == null) {
        state = state.copyWith(phase: TelegramPhase.needsCredentials);
        return;
      }
      await _open(saved);
    } catch (e) {
      state = state.copyWith(
        phase: TelegramPhase.needsCredentials,
        error: _message(e),
      );
    }
  }

  Future<void> _open(TelegramCredentials credentials) async {
    final signedIn = await _service.connect(credentials);
    final status = await _service.status();
    state = state.copyWith(
      phase: signedIn ? TelegramPhase.ready : TelegramPhase.needsPhone,
      syncing: status.syncing,
      error: null,
    );
  }

  void _onEvent(TelegramSyncEvent event) => state = state.apply(event);

  Future<void> _guard(Future<void> Function() body) async {
    state = state.copyWith(busy: true, error: null);
    try {
      await body();
    } catch (e) {
      state = state.copyWith(error: _message(e));
    } finally {
      state = state.copyWith(busy: false);
    }
  }

  Future<void> saveCredentials(int apiId, String apiHash) => _guard(() async {
    final credentials = TelegramCredentials(
      apiId: apiId,
      apiHash: apiHash.trim(),
    );
    await _service.saveCredentials(credentials);
    await _open(credentials);
  });

  Future<void> requestCode(String phone) => _guard(() async {
    await _service.requestCode(phone);
    state = state.copyWith(phase: TelegramPhase.needsCode);
  });

  Future<void> submitCode(String code) => _guard(() async {
    final result = await _service.submitCode(code);
    state = result.step == TelegramLoginStep.signedIn
        ? state.copyWith(phase: TelegramPhase.ready)
        : state.copyWith(
            phase: TelegramPhase.needsPassword,
            passwordHint: result.hint,
          );
  });

  Future<void> submitPassword(String password) => _guard(() async {
    await _service.submitPassword(password);
    state = state.copyWith(phase: TelegramPhase.ready, passwordHint: null);
  });

  /// Back to the phone step, for a wrong number or an expired code.
  void restartLogin() =>
      state = state.copyWith(phase: TelegramPhase.needsPhone, error: null);

  Future<void> signOut() => _guard(() async {
    await _service.signOut();
    state = state.copyWith(phase: TelegramPhase.needsPhone);
  });

  Future<void> forgetCredentials() => _guard(() async {
    try {
      await _service.signOut();
    } catch (_) {
      // Not signed in; the saved keys are removed either way.
    }
    await _service.forgetCredentials();
    state = state.copyWith(phase: TelegramPhase.needsCredentials);
  });

  Future<void> setFolder(String folder) async {
    state = state.copyWith(folder: folder);
    (await SharedPreferences.getInstance()).setString(_folderKey, folder);
  }

  Future<void> setMode(TelegramSyncMode mode) async {
    state = state.copyWith(mode: mode);
    (await SharedPreferences.getInstance()).setString(_modeKey, mode.name);
  }

  Future<void> startSync() async {
    if (state.syncing || state.folder.isEmpty) return;
    state = state.copyWith(
      syncing: true,
      finished: false,
      cancelled: false,
      error: null,
      plannedUploads: 0,
      plannedDownloads: 0,
      uploaded: 0,
      downloaded: 0,
      failed: 0,
      current: '',
      failures: const [],
    );
    try {
      await _service.startSync(folder: state.folder, mode: state.mode);
    } catch (e) {
      state = state.copyWith(syncing: false, error: _message(e));
    }
  }

  Future<void> cancelSync() => _service.cancelSync();
}
