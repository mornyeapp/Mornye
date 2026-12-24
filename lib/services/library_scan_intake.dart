import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:mornye/utils/logger.dart';

final _log = AppLogger('LibraryScanIntake');

/// Stores the songs of a folder's first scan while the scan still writes
/// them, so a large folder shows and plays before all of it is read. The
/// scan's own import at the end stays the one that counts.
class LibraryScanIntake {
  LibraryScanIntake({
    required this.store,
    required this.onStored,
    this.firstStep = 16,
    this.headStart = const Duration(milliseconds: 800),
  }) : _next = firstStep;

  /// Writes a batch of scan rows to the Library.
  final Future<void> Function(List<Map<String, dynamic>> rows) store;

  /// Called after a step, once its songs can be read back.
  final Future<void> Function() onStored;

  /// The songs of the first step. Each step waits for twice the songs of the
  /// one before, so a large folder costs few refreshes.
  final int firstStep;

  /// A scan done within this stores nothing early.
  final Duration headStart;

  /// How much of the output is read and decoded at a time.
  static const _chunkBytes = 128 * 1024;

  final _clock = Stopwatch()..start();
  int _next;
  int _offset = 0;
  bool _closed = false;
  Future<void>? _running;

  /// Takes a progress report: [scanned] files so far, written to [output].
  void follow(String output, int scanned) {
    if (_closed ||
        _running != null ||
        output.isEmpty ||
        scanned < _next ||
        _clock.elapsed < headStart) {
      return;
    }
    _running = _take(File(output), scanned).whenComplete(() => _running = null);
  }

  /// Starts no further step and waits for the one under way.
  Future<void> close() async {
    _closed = true;
    await _running;
  }

  Future<void> _take(File output, int scanned) async {
    var stored = false;
    try {
      while (!_closed) {
        final rows = await _read(output);
        if (rows.isEmpty || _closed) break;
        await store(rows);
        stored = true;
      }
      // Rows still in the scan's own buffer are looked for again.
      if (!stored) return;
      _next = math.max(2 * _next, 2 * scanned);
      await onStored();
    } catch (error) {
      // Only a head start: the scan's own import still brings every song.
      _closed = true;
      _log.w('Could not store songs during the scan: $error');
    }
  }

  /// The complete rows of the next stretch, empty while none is written.
  Future<List<Map<String, dynamic>>> _read(File output) async {
    final Uint8List bytes;
    final file = await output.open();
    try {
      // A resumed scan can cut a torn last row off its output.
      if (await file.length() < _offset) _offset = 0;
      await file.setPosition(_offset);
      bytes = await file.read(_chunkBytes);
    } finally {
      await file.close();
    }
    final end = bytes.lastIndexOf(0x0A) + 1;
    if (end == 0) return const [];
    _offset += end;
    return [
      for (final line in const LineSplitter().convert(
        utf8.decode(Uint8List.sublistView(bytes, 0, end)),
      ))
        if (line.trim().isNotEmpty)
          Map<String, dynamic>.from(jsonDecode(line) as Map),
    ];
  }
}
