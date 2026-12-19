import 'dart:io';
import 'dart:typed_data';

import 'package:mornye/utils/audio_format_utils.dart';
import 'package:mornye/utils/logger.dart';

final _log = AppLogger('DolbyAudio');

const _rawDolbyExtensions = {'ec3', 'eac3', 'ac4'};
const _matroskaExtensions = {'mkv', 'mka'};

bool hasRawDolbyExtension(String location, {bool includeAc3 = false}) {
  final extension = fileExtension(location);
  return _rawDolbyExtensions.contains(extension) ||
      (includeAc3 && extension == 'ac3');
}

/// Media3 can inspect an untagged MP4 stream itself without opening a second
/// connection just to distinguish ALAC from AAC.
bool media3StreamFormat(String location, {required bool unknownCodec}) {
  final extension = fileExtension(location);
  return _rawDolbyExtensions.contains(extension) ||
      extension == 'ac3' ||
      extension == 'alac' ||
      (unknownCodec && mp4AudioContainerExtensions.contains(extension));
}

/// One box of an MP4 file: its type and where its body starts and ends.
typedef _Mp4Box = ({String type, int start, int end});

/// The boxes between [start] and [end] of [input], by their headers alone.
/// A box that claims to run past [end] ends the list.
Future<List<_Mp4Box>> _mp4Boxes(
  RandomAccessFile input,
  int start,
  int end,
) async {
  final boxes = <_Mp4Box>[];
  var offset = start;
  while (boxes.length < 256 && offset + 8 <= end) {
    await input.setPosition(offset);
    final header = await input.read(16);
    if (header.length < 8) break;
    var size = header.take(4).fold(0, (value, byte) => value << 8 | byte);
    var headerSize = 8;
    if (size == 1 && header.length == 16) {
      size = header.skip(8).fold(0, (value, byte) => value << 8 | byte);
      headerSize = 16;
    } else if (size == 0) {
      size = end - offset;
    }
    if (size < headerSize || offset + size > end) break;
    boxes.add((
      type: String.fromCharCodes(header.sublist(4, 8)),
      start: offset + headerSize,
      end: offset + size,
    ));
    offset += size;
  }
  return boxes;
}

/// Sample entries in the tracks of the MP4 file [input].
/// It follows moov, trak, mdia, minf, stbl to stsd and reads the entries'
/// types there, so tags and an embedded cover are never searched.
Future<List<_Mp4Box>> _mp4SampleEntries(
  RandomAccessFile input,
  int length,
) async {
  var level = [(type: '', start: 0, end: length)];
  for (final type in ['moov', 'trak', 'mdia', 'minf', 'stbl', 'stsd']) {
    final next = <_Mp4Box>[];
    for (final box in level) {
      final children = await _mp4Boxes(input, box.start, box.end);
      next.addAll(children.where((child) => child.type == type));
    }
    if (next.isEmpty) return [];
    level = next;
  }
  return [
    for (final stsd in level)
      ...await _mp4Boxes(input, stsd.start + 8, stsd.end),
  ];
}

/// The unprotected sample description for a single encrypted AC-4 track.
/// Preserve its exact Dolby configuration and strip the protection box.
Future<Uint8List?> clearAc4SampleEntry(String path) async {
  RandomAccessFile? input;
  try {
    input = await File(path).open();
    final entries = await _mp4SampleEntries(input, await input.length());
    if (entries.length != 1 || entries.single.type != 'enca') return null;
    final entry = entries.single;
    if (entry.end - entry.start < 28 || entry.end - entry.start > 65536) {
      return null;
    }
    await input.setPosition(entry.start);
    final header = await input.read(28);
    if (header.length != 28 || header[8] != 0 || header[9] != 0) return null;
    final children = await _mp4Boxes(input, entry.start + 28, entry.end);
    if (!children.any((box) => box.type == 'dac4' && box.end > box.start)) {
      return null;
    }
    final protection = children.where((box) => box.type == 'sinf').singleOrNull;
    if (protection == null) return null;
    final fields = await _mp4Boxes(input, protection.start, protection.end);
    final original = fields.where((box) => box.type == 'frma').singleOrNull;
    if (original == null || original.end - original.start != 4) return null;
    await input.setPosition(original.start);
    if (String.fromCharCodes(await input.read(4)) != 'ac-4') return null;
    final body = BytesBuilder()..add(header);
    for (final box in children.where((box) => box.type != 'sinf')) {
      await input.setPosition(box.start);
      final data = await input.read(box.end - box.start);
      body.add(_box(box.type, data));
    }
    return _box('ac-4', body.takeBytes());
  } on FileSystemException {
    return null;
  } finally {
    await input?.close();
  }
}

Uint8List _box(String type, Uint8List body) {
  final data = Uint8List(8 + body.length);
  ByteData.sublistView(data).setUint32(0, data.length);
  data.setRange(4, 8, type.codeUnits);
  data.setAll(8, body);
  return data;
}

bool _contains(Uint8List bytes, List<int> pattern) {
  final last = bytes.length - pattern.length;
  outer:
  for (var i = 0; i <= last; i++) {
    for (var j = 0; j < pattern.length; j++) {
      if (bytes[i + j] != pattern[j]) continue outer;
    }
    return true;
  }
  return false;
}

/// The Dolby formats Windows decodes itself.
enum DolbyCodec {
  /// Dolby Digital Plus (E-AC-3), the format of most Dolby Atmos music.
  eac3,

  /// AC-4.
  ac4,
}

/// Whether [location] has an extension Dolby audio comes in: raw E-AC-3 or
/// AC-4, MP4 or Matroska. Only [dolbyCodecOf] tells for sure.
bool mayHoldDolbyAudio(String location) {
  final extension = fileExtension(location);
  return _rawDolbyExtensions.contains(extension) ||
      mp4AudioContainerExtensions.contains(extension) ||
      _matroskaExtensions.contains(extension);
}

/// The Dolby format a raw Dolby file's extension names (`.ec3`, `.eac3`,
/// `.ac4`), null for any other.
DolbyCodec? dolbyCodecOfExtension(String location) =>
    switch (fileExtension(location)) {
      'ec3' || 'eac3' => DolbyCodec.eac3,
      'ac4' => DolbyCodec.ac4,
      _ => null,
    };

/// The Dolby format [path] holds: Dolby Digital Plus (E-AC-3, the format of
/// Dolby Atmos music) or AC-4, null for neither. It reads what
/// [isDolbyAudioFile] reads: a raw file's extension, an MP4 track's sample
/// entry, a Matroska file's codec ID. Any read failure answers null, which
/// keeps the song on libmpv.
Future<DolbyCodec?> dolbyCodecOf(String path) async {
  final raw = dolbyCodecOfExtension(path);
  if (raw != null) return raw;
  final extension = fileExtension(path);
  final iso = mp4AudioContainerExtensions.contains(extension);
  final matroska = _matroskaExtensions.contains(extension);
  if (!iso && !matroska) return null;
  RandomAccessFile? input;
  try {
    input = await File(path).open();
    if (matroska) {
      final head = await input.read(1 << 20);
      if (_contains(head, 'A_EAC3'.codeUnits)) return DolbyCodec.eac3;
      return _contains(head, 'A_AC4'.codeUnits) ? DolbyCodec.ac4 : null;
    }
    // Awaited here: the file closes when this function leaves.
    final entries = await _mp4SampleEntries(input, await input.length());
    for (final entry in entries) {
      if (entry.type == 'ec-3') return DolbyCodec.eac3;
      if (entry.type == 'ac-4') return DolbyCodec.ac4;
    }
    return null;
  } catch (error) {
    _log.w('Could not check the audio format: $error');
    return null;
  } finally {
    await input?.close();
  }
}

/// Whether [path] holds Dolby Digital Plus (E-AC-3, the format of Dolby
/// Atmos music) or AC-4 audio. MP4 files are recognized by a track's sample
/// entry (`ec-3`, `ac-4`), wherever the `moov` box sits; Matroska files by
/// their codec ID near the start. Android SAF descriptor paths have no suffix.
Future<bool> isDolbyAudioFile(String path, {bool includeAc3 = false}) =>
    _matchesAudioFile(path, includeAc3: includeAc3);

/// Android's renderer also bundles AC-3 and Apple Lossless.
Future<bool> isMedia3AudioFile(String path) =>
    _matchesAudioFile(path, includeAc3: true, includeAlac: true);

Future<bool> _matchesAudioFile(
  String path, {
  required bool includeAc3,
  bool includeAlac = false,
}) async {
  final extension = fileExtension(path);
  if (hasRawDolbyExtension(path, includeAc3: includeAc3) ||
      (includeAlac && extension == 'alac')) {
    return true;
  }
  final iso = mp4AudioContainerExtensions.contains(extension);
  final matroska = _matroskaExtensions.contains(extension);
  final descriptor = path.startsWith('/proc/self/fd/');
  if (!iso && !matroska && !descriptor) return false;
  RandomAccessFile? input;
  try {
    input = await File(path).open();
    if (descriptor) {
      final head = await input.read(8);
      if (head.length < 8) return false;
      if (head[0] == 0xac && (head[1] == 0x40 || head[1] == 0x41)) return true;
      if (head[0] == 0x0b && head[1] == 0x77) {
        return includeAc3 || head[5] >> 3 > 10;
      }
      if (String.fromCharCodes(head.sublist(4)) != 'ftyp') return false;
    }
    if (matroska) {
      final head = await input.read(1 << 20);
      return _contains(head, 'A_EAC3'.codeUnits) ||
          _contains(head, 'A_AC4'.codeUnits) ||
          (includeAc3 && _contains(head, 'A_AC3'.codeUnits)) ||
          (includeAlac && _contains(head, 'A_ALAC'.codeUnits));
    }
    // Awaited here: the file closes when this function leaves.
    final entries = await _mp4SampleEntries(input, await input.length());
    return entries.any(
      (entry) =>
          const {'ec-3', 'ac-4'}.contains(entry.type) ||
          (includeAc3 && entry.type == 'ac-3') ||
          (includeAlac && entry.type == 'alac'),
    );
  } catch (error) {
    _log.w('Could not check the audio format: $error');
    return false;
  } finally {
    await input?.close();
  }
}
