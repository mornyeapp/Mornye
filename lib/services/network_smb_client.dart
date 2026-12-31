import 'dart:async';
import 'dart:io';
import 'dart:math';
import 'dart:typed_data';

import 'package:crypto/crypto.dart';
import 'package:dart_smb2/dart_smb2.dart';

/// The calls a [NetworkSmbClient] makes on a connected share: an [Smb2Pool]
/// in the app. Handles are what the open calls return, passed back as is.
abstract interface class NetworkSmbShare {
  Future<List<Smb2DirEntry>> listDirectory(String path);
  Future<Smb2Stat> stat(String path);
  Future<void> mkdir(String path);
  Future<bool> exists(String path);
  Future<void> deleteFile(String path);
  Future<void> rename(String from, String to);
  Future<Object> openFile(String path);
  Future<(Object, int)> openFileWithSize(String path);
  Future<Object> openFileWrite(String path);
  Future<Uint8List> readFromHandle(
    Object handle, {
    required int offset,
    required int length,
  });
  Future<void> writeToHandle(
    Object handle,
    Uint8List data, {
    required int offset,
  });
  Future<void> fsyncHandle(Object handle);
  Future<void> closeHandle(Object handle);
  Future<void> disconnect();
}

/// The server, share and account an SMB session logs on with.
typedef NetworkSmbLogin = ({
  String host,
  String share,
  String username,
  String password,
  String domain,
  // SMB3 encryption for the whole session; servers that require it refuse
  // a session without it.
  bool encrypt,
  Duration timeout,
});

typedef _SmbSessionKey = ({String id, NetworkSmbLogin login, bool playback});

/// SMB2/3 only. Native network and crypto work runs off the UI isolate.
///
/// Calls take no lock: each pool worker owns its libsmb2 context and serves
/// its calls in turn. Read in bounded chunks, never an entire audio stream in
/// one call, so other requests on the worker run between playback chunks.
class NetworkSmbClient {
  NetworkSmbClient._(this._share, this.path, this._release, [this._broken]);

  final NetworkSmbShare _share;
  final String path;
  final FutureOr<void> Function() _release;
  final void Function()? _broken;
  Object? _preparedHandle;
  bool _closed = false;

  static Future<NetworkSmbClient> connect(
    Uri target, {
    required String username,
    required String password,
    required String domain,
    required Duration timeout,
    bool encrypt = false,
  }) async {
    final (:login, :path) = _target(
      target,
      username: username,
      password: password,
      domain: domain,
      encrypt: encrypt,
      timeout: timeout,
    );
    final share = await _connectPool(login);
    return NetworkSmbClient._(share, path, share.disconnect);
  }

  static ({NetworkSmbLogin login, String path}) _target(
    Uri target, {
    required String username,
    required String password,
    required String domain,
    required Duration timeout,
    bool encrypt = false,
  }) {
    final segments = target.pathSegments.where((s) => s.isNotEmpty).toList();
    return (
      login: (
        host: target.hasPort ? target.authority : target.host,
        share: segments.isEmpty ? 'IPC\$' : segments.first,
        username: username,
        password: password,
        domain: domain,
        encrypt: encrypt,
        timeout: timeout,
      ),
      path: segments.skip(1).join('/'),
    );
  }

  /// Runs [action]. A failure that may come from a shared session rather
  /// than the path retires that session. Answers about a path carry it; a
  /// refused reconnect, which the pool repeats for minutes without asking
  /// the server, does not.
  Future<T> _call<T>(Future<T> Function() action) async {
    try {
      return await action();
    } catch (error) {
      if (_breaksSession(error)) _broken?.call();
      rethrow;
    }
  }

  static bool _breaksSession(Object error) =>
      error is! Smb2Exception ||
      error.path == null ||
      switch (error.type) {
        Smb2ErrorType.notFound ||
        Smb2ErrorType.accessDenied ||
        Smb2ErrorType.notADirectory ||
        Smb2ErrorType.isADirectory ||
        Smb2ErrorType.alreadyExists ||
        Smb2ErrorType.notEmpty ||
        Smb2ErrorType.inUse ||
        Smb2ErrorType.diskFull ||
        Smb2ErrorType.invalidParam ||
        Smb2ErrorType.notSupported ||
        Smb2ErrorType.cancelled => false,
        _ => true,
      };

  Future<List<Smb2DirEntry>> list() => _call(() => _share.listDirectory(path));

  static Future<List<Smb2ShareInfo>> shares(
    Uri target, {
    required String username,
    required String password,
    required String domain,
    required Duration timeout,
  }) => Smb2Pool.listSharesOn(
    host: target.hasPort ? target.authority : target.host,
    user: username,
    password: password,
    domain: domain,
    timeout: timeout,
  );

  Future<Smb2Stat> stat() => _call(() => _share.stat(path));

  /// Get the size from the same open handle that [read] will use. A HEAD
  /// request only needs a stat and should never hold a file open.
  Future<int> readSize({bool head = false}) async {
    if (head) {
      final file = await stat();
      if (!file.isFile) throw const HttpException('File unavailable');
      return file.size;
    }
    final (handle, size) = await _call(() => _share.openFileWithSize(path));
    if (_closed || _preparedHandle != null) {
      await _call(() => _share.closeHandle(handle));
      throw StateError('SMB reader is unavailable');
    }
    _preparedHandle = handle;
    return size;
  }

  Future<void> mkdir(String relative) => _call(() => _share.mkdir(relative));

  Future<bool> exists(String relative) => _call(() => _share.exists(relative));

  Future<void> delete(String relative) =>
      _call(() => _share.deleteFile(relative));

  Future<void> rename(String from, String to) =>
      _call(() => _share.rename(from, to));

  Future<void> upload(
    String relative,
    File file, {
    required void Function() checkpoint,
    required void Function(int) progress,
  }) async {
    final handle = await _call(() => _share.openFileWrite(relative));
    try {
      var offset = 0;
      await for (final chunk in file.openRead()) {
        checkpoint();
        await _call(
          () => _share.writeToHandle(
            handle,
            Uint8List.fromList(chunk),
            offset: offset,
          ),
        );
        offset += chunk.length;
        progress(offset);
      }
      checkpoint();
      await _call(() => _share.fsyncHandle(handle));
    } finally {
      await _call(() => _share.closeHandle(handle));
    }
  }

  /// Path metadata can lag behind writes on a NAS. Confirm the open file's
  /// length and bytes before accepting an upload with a different stat size.
  Future<bool> matchesFile(
    File file,
    int length, {
    required void Function() checkpoint,
  }) async {
    checkpoint();
    final (handle, remoteLength) = await _call(
      () => _share.openFileWithSize(path),
    );
    try {
      if (remoteLength != length) return false;
      var received = 0;
      final remote = await sha256
          .bind(
            _readHandle(handle, 0, length).map((chunk) {
              checkpoint();
              received += chunk.length;
              return chunk;
            }),
          )
          .first;
      final local = await sha256
          .bind(
            file.openRead().map((chunk) {
              checkpoint();
              return chunk;
            }),
          )
          .first;
      checkpoint();
      return received == length && remote == local;
    } finally {
      await _call(() => _share.closeHandle(handle));
    }
  }

  /// End is exclusive. Keep one handle and obey downstream backpressure.
  Stream<Uint8List> read(int start, int end) async* {
    final handle =
        _preparedHandle ?? await _call<Object>(() => _share.openFile(path));
    _preparedHandle = null;
    try {
      yield* _readHandle(handle, start, end);
    } finally {
      await _call(() => _share.closeHandle(handle));
    }
  }

  Stream<Uint8List> _readHandle(Object handle, int start, int end) async* {
    var offset = start;
    // Keep small tag ranges in one call. Start long streams promptly, then
    // amortize round trips on fast links without queuing speculative reads.
    var chunkSize = end - start <= 256 * 1024 ? 256 * 1024 : 64 * 1024;
    final elapsed = Stopwatch();
    while (offset < end && !_closed) {
      elapsed
        ..reset()
        ..start();
      final bytes = await _call(
        () => _share.readFromHandle(
          handle,
          offset: offset,
          length: min(chunkSize, end - offset),
        ),
      );
      elapsed.stop();
      if (bytes.isEmpty) {
        throw StateError('SMB file ended before requested range');
      }
      if (elapsed.elapsedMilliseconds < 250) {
        chunkSize = min(1024 * 1024, chunkSize * 2);
      } else if (elapsed.elapsedMilliseconds > 500) {
        chunkSize = max(64 * 1024, chunkSize ~/ 2);
      }
      offset += bytes.length;
      yield bytes;
    }
  }

  /// Disconnects a client of its own; a lease hands its session back.
  Future<void> close() async {
    if (_closed) return;
    _closed = true;
    // An invalid range, an empty file or a rejected response never starts
    // the stream, so its finally block cannot release the handle.
    final handle = _preparedHandle;
    _preparedHandle = null;
    try {
      if (handle != null) await _call(() => _share.closeHandle(handle));
    } finally {
      await _release();
    }
  }
}

/// SMB read sessions shared by connection and login, so listings and byte
/// range reads stop spawning a worker and logging on for every call.
///
/// A session closes [idle] after its last lease ends, after [retire] names
/// its connection, or after a call on it fails in a way the session may have
/// caused; leases still holding it finish first. Its own worker reconnects a
/// dropped connection and repeats the call once, as a new session would.
///
/// Playback gets one reusable worker so a seek never queues behind a scan
/// or a whole-file analysis. Other reads share the multi-worker pool.
class NetworkSmbSessions {
  NetworkSmbSessions({
    Future<NetworkSmbShare> Function(NetworkSmbLogin login)? open,
    this.idle = const Duration(seconds: 20),
  }) : _open = open ?? _connectPool,
       _openShared = open ?? _connectReadPool;

  final Future<NetworkSmbShare> Function(NetworkSmbLogin login) _open;
  final Future<NetworkSmbShare> Function(NetworkSmbLogin login) _openShared;
  final Duration idle;
  final _current = <_SmbSessionKey, _SmbSession>{};
  final _live = <_SmbSession>{};

  /// A dedicated session for writes, using the same transport as read leases.
  Future<NetworkSmbClient> connect(
    Uri target, {
    required String username,
    required String password,
    required String domain,
    required Duration timeout,
    bool encrypt = false,
  }) async {
    final (:login, :path) = NetworkSmbClient._target(
      target,
      username: username,
      password: password,
      domain: domain,
      encrypt: encrypt,
      timeout: timeout,
    );
    final share = await _open(login);
    return NetworkSmbClient._(share, path, share.disconnect);
  }

  /// A client for [target] on the session for [id], login and read purpose.
  /// Close it to hand it back.
  Future<NetworkSmbClient> lease(
    String id,
    Uri target, {
    required String username,
    required String password,
    required String domain,
    required Duration timeout,
    bool encrypt = false,
    bool playback = false,
  }) async {
    final (:login, :path) = NetworkSmbClient._target(
      target,
      username: username,
      password: password,
      domain: domain,
      encrypt: encrypt,
      timeout: timeout,
    );
    final key = (id: id, login: login, playback: playback);
    final other = _current[(id: id, login: login, playback: !playback)];
    if (other != null && other.atCapacity) return _borrow(other, path);
    try {
      return await _borrow(_current[key] ??= _start(key), path);
    } on Smb2Exception catch (error) {
      // A NAS may limit logons per account. Reuse the live session for
      // this login until it retires instead of retrying on every range.
      if (error.type != Smb2ErrorType.inUse || other == null || other.retired) {
        rethrow;
      }
      other.atCapacity = true;
      return _borrow(other, path);
    }
  }

  Future<NetworkSmbClient> _borrow(_SmbSession session, String path) async {
    session.idle?.cancel();
    session.leases++;
    final NetworkSmbShare share;
    try {
      share = await session.share;
    } catch (_) {
      _retire(session);
      _release(session);
      rethrow;
    }
    return NetworkSmbClient._(
      share,
      path,
      () => _release(session),
      () => _retire(session),
    );
  }

  /// Closes the sessions of connection [id] once their leases end, so the
  /// next read logs on with what was saved.
  void retire(String id) {
    for (final session in [..._current.values]) {
      if (session.key.id == id) _retire(session);
    }
  }

  /// Closes every session now, leased or not.
  Future<void> close() async {
    final sessions = [..._live];
    _current.clear();
    for (final session in sessions) {
      session.retired = true;
      session.idle?.cancel();
    }
    await Future.wait(sessions.map(_disconnect));
  }

  _SmbSession _start(_SmbSessionKey key) {
    final open = key.playback ? _open : _openShared;
    final session = _SmbSession(key, Future.sync(() => open(key.login)));
    _live.add(session);
    return session;
  }

  void _release(_SmbSession session) {
    if (--session.leases > 0) return;
    if (session.retired) {
      unawaited(_disconnect(session));
    } else {
      session.idle = Timer(idle, () => _retire(session));
    }
  }

  void _retire(_SmbSession session) {
    session.retired = true;
    session.idle?.cancel();
    if (identical(_current[session.key], session)) {
      _current.remove(session.key);
    }
    if (session.leases == 0) unawaited(_disconnect(session));
  }

  Future<void> _disconnect(_SmbSession session) =>
      session.closing ??= () async {
        try {
          final share = await session.share;
          await share.disconnect();
        } catch (_) {
          // A session that never opened has nothing to close.
        } finally {
          _live.remove(session);
        }
      }();
}

class _SmbSession {
  _SmbSession(this.key, this.share);

  final _SmbSessionKey key;
  final Future<NetworkSmbShare> share;
  int leases = 0;
  bool retired = false;
  bool atCapacity = false;
  Timer? idle;
  Future<void>? closing;
}

Future<Smb2Pool> _pool(NetworkSmbLogin login, {int workers = 1}) =>
    Smb2Pool.connect(
      host: login.host,
      share: login.share,
      user: login.username,
      password: login.password,
      domain: login.domain,
      workers: workers,
      timeout: login.timeout,
      // The sessions here open a lost connection again, so fail at once.
      resumeWithin: Duration.zero,
      // Encryption exists only in SMB 3.x, so never fall back to 2.x with it.
      seal: login.encrypt,
      version: login.encrypt ? Smb2Version.any3 : Smb2Version.any,
    );

Future<NetworkSmbShare> _connectPool(NetworkSmbLogin login) async =>
    _PoolShare(await _pool(login));

/// One connection proves the login before two more open for file reads, so
/// a refused password is tried once and not on every connection.
Future<NetworkSmbShare> _connectReadPool(NetworkSmbLogin login) async =>
    _PoolShare(await _pool(login), _pool(login, workers: 2));

typedef _PoolHandle = ({Smb2Pool pool, Smb2PoolHandle handle});

/// One pool for every call. With [files], that pool takes the file reads
/// once it is connected; before that, or when the server refuses it, they
/// stay on the first.
final class _PoolShare implements NetworkSmbShare {
  _PoolShare(this._pool, [Future<Smb2Pool>? files]) {
    _opening = files?.then<Smb2Pool?>(
      (pool) => _files = pool,
      onError: (Object _) => null,
    );
  }

  final Smb2Pool _pool;
  Smb2Pool? _files;
  Future<Smb2Pool?>? _opening;

  @override
  Future<List<Smb2DirEntry>> listDirectory(String path) =>
      _pool.listDirectory(path);

  @override
  Future<Smb2Stat> stat(String path) => _pool.stat(path);

  @override
  Future<void> mkdir(String path) => _pool.mkdir(path);

  @override
  Future<bool> exists(String path) => _pool.exists(path);

  @override
  Future<void> deleteFile(String path) => _pool.deleteFile(path);

  @override
  Future<void> rename(String from, String to) => _pool.rename(from, to);

  @override
  Future<Object> openFile(String path) async {
    final pool = _files ?? _pool;
    return (pool: pool, handle: await pool.openFile(path));
  }

  @override
  Future<(Object, int)> openFileWithSize(String path) async {
    final pool = _files ?? _pool;
    final (handle, size) = await pool.openFileWithSize(path);
    return ((pool: pool, handle: handle), size);
  }

  @override
  Future<Object> openFileWrite(String path) async =>
      (pool: _pool, handle: await _pool.openFileWrite(path));

  @override
  Future<Uint8List> readFromHandle(
    Object handle, {
    required int offset,
    required int length,
  }) {
    final (:pool, handle: file) = handle as _PoolHandle;
    return pool.readFromHandle(file, offset: offset, length: length);
  }

  @override
  Future<void> writeToHandle(
    Object handle,
    Uint8List data, {
    required int offset,
  }) {
    final (:pool, handle: file) = handle as _PoolHandle;
    return pool.writeToHandle(file, data, offset: offset);
  }

  @override
  Future<void> fsyncHandle(Object handle) {
    final (:pool, handle: file) = handle as _PoolHandle;
    return pool.fsyncHandle(file);
  }

  @override
  Future<void> closeHandle(Object handle) {
    final (:pool, handle: file) = handle as _PoolHandle;
    return pool.closeHandle(file);
  }

  @override
  Future<void> disconnect() async {
    try {
      await _pool.disconnect();
    } finally {
      await (await _opening)?.disconnect();
    }
  }
}
