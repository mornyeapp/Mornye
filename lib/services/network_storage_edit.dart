part of 'network_storage_service.dart';

extension NetworkStorageEdit on NetworkStorageService {
  /// Protocol capability only. Share permissions are checked by the server.
  Future<bool> canEditFile(String source) => canDeleteFile(source);

  Future<bool> editableFileExists(String source) async {
    final location = await _deletionLocation(source);
    if (location == null) {
      throw const FormatException('File editing requires SMB or WebDAV');
    }
    final parent = location.path.substring(
      0,
      location.path.lastIndexOf('/') + 1,
    );
    return (await list(
      location.connection,
      parent,
    )).any((entry) => entry.path == location.path && !entry.directory);
  }

  /// Explicit "Find moved downloads" only. Older cleanup passes toggled
  /// _converted on NAS paths without consulting the server. Inspect a folder
  /// once per page and only relink an exact sibling of the same format.
  Future<Map<String, String>> findRenamedDownloads(
    Iterable<String> sources, {
    required Set<String> unreachable,
  }) async {
    final folders = <({String id, String parent}), Map<String, String>>{};
    for (final source in sources) {
      try {
        final target = _deletionTarget(source);
        if (target == null || virtualFor(target.id) != null) continue;
        final (:id, :path) = target;
        final parent = path.substring(0, path.lastIndexOf('/') + 1);
        final name = path.substring(parent.length);
        if (!NetworkEntry(path, name).audio || name.lastIndexOf('.') <= 0) {
          continue;
        }
        (folders[(id: id, parent: parent)] ??= {})[path] = source;
      } on FormatException {
        // Invalid or virtual paths cannot establish a missing download.
      }
    }

    final repairs = <String, String>{};
    for (final group in folders.entries) {
      final (:id, :parent) = group.key;
      if (unreachable.contains(id)) continue;
      try {
        final location = await _deletionLocation(group.value.values.first);
        if (location == null) continue;
        final c = location.connection;
        final entries = await list(c, parent);
        final present = {for (final item in entries) item.path.toLowerCase()};
        final files = {
          for (final item in entries)
            if (item.audio && item.size != 0) item.path,
        };
        for (final row in group.value.entries) {
          final path = row.key;
          if (present.contains(path.toLowerCase())) continue;
          final dot = path.lastIndexOf('.');
          final base = path.substring(0, dot);
          const suffix = '_converted';
          final other = base.endsWith(suffix)
              ? base.substring(0, base.length - suffix.length)
              : '$base$suffix';
          final candidate = '$other${path.substring(dot)}';
          if (other.length <= parent.length || !files.contains(candidate)) {
            continue;
          }
          // A partial listing or a revoked permission is not proof of
          // absence. A changed connection invalidates the whole listing.
          if (await _confirmedMissing(c, path) &&
              identical(c, await connection(id))) {
            repairs[row.value] = NetworkStorageService.source(id, candidate);
          }
        }
      } on TimeoutException {
        unreachable.add(id);
      } on SocketException {
        unreachable.add(id);
      } catch (_) {
        // A missing folder or a server error leaves this group untouched.
      }
    }
    return repairs;
  }

  Future<bool> _confirmedMissing(NetworkConnection c, String path) async {
    final target = networkTarget(c, path);
    if (c.protocol == NetworkProtocol.smb) {
      final smb = await _smb(c, target, shared: true);
      try {
        await smb.stat().timeout(NetworkStorageService.timeout);
        return false;
      } on Smb2Exception catch (error) {
        return error.isNotFound;
      } finally {
        await smb.close();
      }
    }
    final response = await _request(
      _readClient(c),
      c,
      'PROPFIND',
      target,
      dav: true,
      davDepth: 0,
      directoryListing: true,
    );
    await _discardResponse(response);
    return response.statusCode == HttpStatus.notFound ||
        response.statusCode == HttpStatus.gone;
  }

  Future<void> _moveEditedFile(
    NetworkConnection connection,
    String from,
    String to,
  ) async {
    if (connection.protocol == NetworkProtocol.webdav) {
      await _moveWebDavFile(connection, from, to);
      return;
    }
    final smb = await _smb(connection, networkTarget(connection, from));
    try {
      final destination = networkTarget(
        connection,
        to,
      ).pathSegments.where((segment) => segment.isNotEmpty).skip(1).join('/');
      await smb.rename(smb.path, destination);
    } finally {
      await smb.close();
    }
  }

  /// Runs [action], again after each recovery delay while it fails and
  /// [done] cannot confirm the result, as when the server cannot be reached.
  /// Never throws: the edit's own result or error matters more than its
  /// cleanup.
  Future<void> _recoverEdit(
    String what, {
    required Future<void> Function() action,
    required Future<bool> Function() done,
  }) async {
    Object? last;
    for (final delay in [
      Duration.zero,
      ...NetworkStorageService.debugEditRecoveryDelaysOverride ??
          NetworkStorageService.editRecoveryDelays,
    ]) {
      if (delay > Duration.zero) await Future<void>.delayed(delay);
      try {
        await action();
        return;
      } catch (error) {
        last = error;
        try {
          if (await done()) return;
        } catch (_) {
          // Still unreachable.
        }
      }
    }
    NetworkStorageService._log.w('Could not $what: $last');
  }

  /// Uploads completely before moving the original aside. A failed replacement
  /// restores the original; an uncertain rollback keeps its recovery copy.
  /// The original must still match the file downloaded before editing.
  Future<void> replaceFile(
    String source,
    File edited, {
    required File original,
  }) async {
    final location = await _deletionLocation(source);
    if (location == null) {
      throw const FormatException('File editing requires SMB or WebDAV');
    }
    final (:connection, :path) = location;
    final parent = path.substring(0, path.lastIndexOf('/') + 1);
    final entry = (await list(
      connection,
      parent,
    )).where((entry) => entry.path == path && !entry.directory).firstOrNull;
    if (entry == null) throw const FileSystemException('File is unavailable');
    final token = NetworkStorageService.newId();
    // No leading dot, which Samba would keep as a hidden attribute on the
    // song (see publishUpload).
    final staging = '${parent}mornye-edit-$token.mornye-tmp';
    final backup = '${parent}mornye-original-$token.mornye-tmp';
    final stagingSource = NetworkStorageService.source(connection.id, staging);
    final backupSource = NetworkStorageService.source(connection.id, backup);
    final editedLength = await edited.length();
    if (editedLength <= 0) throw StateError('Edited audio file is empty');
    bool movedOriginal = false;
    bool committed = false;

    Future<bool> exists(String name) async => (await list(
      connection,
      parent,
    )).any((entry) => entry.path == name && !entry.directory);

    Future<void> discard(String name) async {
      await deleteFile(NetworkStorageService.source(connection.id, name));
    }

    try {
      await publishUpload(
        stagingSource,
        edited,
        token,
        checkpoint: () {},
        progress: (_, _) {},
      );
      if (!await _matchesUpload(
        source,
        original,
        await original.length(),
        () {},
      )) {
        throw StateError('The network file changed while it was being edited');
      }
      try {
        await _moveEditedFile(connection, path, backup);
        movedOriginal = true;
      } catch (_) {
        // A server can finish a rename before its connection drops.
        movedOriginal = await exists(backup) && !await exists(path);
        if (!movedOriginal) rethrow;
      }
      // Verify what the rename actually moved, since another editor can write
      // after the source check. Roll back instead of deleting that new version.
      if (!await _matchesUpload(
        backupSource,
        original,
        await original.length(),
        () {},
      )) {
        throw StateError('The network file changed while it was being edited');
      }
      try {
        await _moveEditedFile(connection, staging, path);
        committed = true;
      } catch (_) {
        committed = await _matchesUpload(source, edited, editedLength, () {});
        if (!committed) rethrow;
      }
    } finally {
      // A phone that slept mid-save has no connection for a moment. Retry, so
      // the song is put back and no temporary file is left behind.
      if (movedOriginal && !committed) {
        await _recoverEdit(
          'restore network file; recovery copy: $backup',
          action: () async {
            if (!await exists(path)) {
              await _moveEditedFile(connection, backup, path);
            }
          },
          done: () => exists(path),
        );
      }
      for (final name in [staging, if (committed) backup]) {
        await _recoverEdit(
          'clean up a network edit temporary file',
          action: () => discard(name),
          done: () async => !await exists(name),
        );
      }
    }
  }
}
