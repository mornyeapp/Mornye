import 'dart:async';
import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:mornye/l10n/l10n.dart';
import 'package:mornye/providers/download_history_provider.dart';
import 'package:mornye/services/dlna/catalog.dart';
import 'package:mornye/services/dlna/discovery.dart';
import 'package:mornye/services/dlna/server.dart';
import 'package:mornye/services/history_database.dart';
import 'package:mornye/services/local_network_access.dart';
import 'package:mornye/utils/file_access.dart';
import 'package:mornye/utils/logger.dart';

class _Document implements DlnaInput {
  _Document(this.id, this.size);
  final int id;
  @override
  final int size;
  static const _files = MethodChannel('com.zarz.mornye/dlna_files');

  static Future<DlnaInput> open(String source) async {
    if (!isContentUri(source)) return LocalAudioInput.open(source);
    final result = await _files.invokeMapMethod<String, int>('open', {
      'uri': source,
    });
    return _Document(result!['id']!, result['size']!);
  }

  @override
  Future<Uint8List> read(int offset, int count) async =>
      (await _files.invokeMethod<Uint8List>('read', {
        'id': id,
        'offset': offset,
        'count': count,
      }))!;

  @override
  Future<void> close() => _files.invokeMethod<void>('close', {'id': id});
}

enum DlnaPhase { off, starting, sharing, stopping }

class DlnaState {
  const DlnaState(this.phase, {this.count = 0, this.error});
  final DlnaPhase phase;
  final int count;
  final String? error;
}

final dlnaProvider = NotifierProvider<DlnaController, DlnaState>(
  DlnaController.new,
);

final dlnaDownloadsProvider = Provider.autoDispose<int>(
  (ref) =>
      ref.watch(downloadHistoryProvider.select((s) => s.loadedIndexVersion)),
);

class DlnaController extends Notifier<DlnaState> {
  static const _channel = MethodChannel('com.zarz.mornye/dlna');
  final _log = AppLogger('Dlna');
  DlnaServer? _server;
  int _session = 0;
  Timer? _refresh;
  ProviderSubscription<int>? _changes;
  bool _requested = false;

  @override
  DlnaState build() {
    _channel.setMethodCallHandler((call) async {
      if (call.method == 'stopped') await _stop(nativeStopped: true);
    });
    ref.onDispose(() {
      _channel.setMethodCallHandler(null);
      unawaited(_close(false));
    });
    return const DlnaState(DlnaPhase.off);
  }

  Future<DlnaCatalog> _load(AppLocalizations l10n) async {
    final db = await HistoryDatabase.instance.database;
    final songs = <DlnaSong>[];
    final session = _session;
    String? after;
    while (session == _session) {
      final rows = await db.query(
        'history',
        columns: const [
          'id',
          'file_path',
          'saf_file_name',
          'format',
          'track_name',
          'artist_name',
          'album_name',
          'album_artist',
          'duration',
          'track_number',
          'disc_number',
        ],
        where: after == null ? null : 'id > ?',
        whereArgs: after == null ? null : [after],
        orderBy: 'id',
        limit: 500,
      );
      for (final row in rows) {
        final song = DlnaSong.fromHistory(row);
        if (song != null) songs.add(song);
      }
      if (rows.length < 500) break;
      after = rows.last['id'] as String;
    }
    songs.sort((a, b) => a.title.compareTo(b.title));
    return DlnaCatalog(
      songs,
      all: l10n.searchSongs,
      albums: l10n.searchAlbums,
      artists: l10n.searchArtists,
    );
  }

  Future<void> start(AppLocalizations l10n) async {
    if (state.phase != DlnaPhase.off) return;
    state = const DlnaState(DlnaPhase.starting);
    final session = ++_session;
    try {
      await LocalNetworkAccess.instance.ensureGranted();
      if (!ref.mounted || session != _session) return;
      _requested = true;
      final network = await _channel.invokeMapMethod<String, Object?>('start', {
        'message': l10n.dlnaNotification,
        'stop': l10n.actionStop,
      });
      if (!ref.mounted || session != _session) return;
      final wifi = WifiSubnet(
        InternetAddress(network!['address']! as String),
        network['prefix']! as int,
      );
      final version = ref.read(dlnaDownloadsProvider);
      final catalog = await _load(l10n);
      if (session != _session) return;
      final server = DlnaServer(catalog, open: _Document.open);
      _server = server;
      await server.start(wifi, () {
        if (session == _session) unawaited(_stop(error: l10n.dlnaFailed));
      });
      if (session != _session) {
        await server.close();
        return;
      }
      state = DlnaState(DlnaPhase.sharing, count: catalog.resources.length);
      _changes = ref.listen(dlnaDownloadsProvider, (before, next) {
        if (before == null && next == version) return;
        _refresh?.cancel();
        _refresh = Timer(const Duration(seconds: 1), () async {
          try {
            final updated = await _load(l10n);
            if (session != _session ||
                ref.read(dlnaDownloadsProvider) != next) {
              return;
            }
            server.update(updated);
            state = DlnaState(
              DlnaPhase.sharing,
              count: updated.resources.length,
            );
          } on Object {
            if (session == _session) await _stop(error: l10n.dlnaFailed);
          }
        });
      }, fireImmediately: true);
    } on Object catch (error) {
      if (!ref.mounted || session != _session) return;
      _log.w('Could not start media sharing: $error');
      await _stop(
        error: switch (error) {
          LocalNetworkPermissionException() => l10n.networkErrorLocalPermission,
          PlatformException(code: 'wifi') => l10n.dlnaWifi,
          _ => l10n.dlnaFailed,
        },
      );
    }
  }

  Future<void> stop() => _stop();

  Future<void> _stop({bool nativeStopped = false, String? error}) async {
    if (state.phase == DlnaPhase.off || state.phase == DlnaPhase.stopping) {
      return;
    }
    state = const DlnaState(DlnaPhase.stopping);
    await _close(nativeStopped);
    if (ref.mounted) state = DlnaState(DlnaPhase.off, error: error);
  }

  Future<void> _close(bool nativeStopped) async {
    _session++;
    _refresh?.cancel();
    _changes?.close();
    _changes = null;
    final server = _server;
    _server = null;
    final release = _requested && !nativeStopped;
    _requested = false;
    try {
      try {
        await server?.close();
      } finally {
        if (release) await _channel.invokeMethod<void>('stop');
      }
    } on Object catch (error) {
      _log.w('Stopping media sharing: $error');
    }
  }
}
