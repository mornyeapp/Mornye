import 'dart:io';
import 'dart:typed_data';

import 'package:mornye/utils/logger.dart';

final _log = AppLogger('DolbyAudio');

const _rawDolbyExtensions = {'ec3', 'eac3', 'ac4'};
const _isoBmffExtensions = {'m4a', 'mp4', 'm4b', 'mov'};
const _matroskaExtensions = {'mkv', 'mka'};

bool hasRawDolbyExtension(String location, {bool includeAc3 = false}) {
  final extension = _extensionOf(location);
  return _rawDolbyExtensions.contains(extension) ||
      (includeAc3 && extension == 'ac3');
}

String _extensionOf(String location) {
  // Only a link is read as one: in a file's path "#" and "?" are part of
  // the name, and a drive letter is not a scheme.
  final uri = Uri.tryParse(location);
  final link = uri != null && const {'http', 'https'}.contains(uri.scheme);
  final path = link ? uri.path : location;
  final name = path.split(RegExp(r'[\\/]')).last;
  final dot = name.lastIndexOf('.');
  return dot <= 0 ? '' : name.substring(dot + 1).toLowerCase();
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

/// Whether [path] holds Dolby Digital Plus (E-AC-3, the format of Dolby
/// Atmos music) or AC-4 audio. MP4 files are recognized by a track's sample
/// entry (`ec-3`, `ac-4`), wherever the `moov` box sits; Matroska files by
/// their codec ID near the start. Android SAF descriptor paths have no suffix.
Future<bool> isDolbyAudioFile(String path, {bool includeAc3 = false}) async {
  final extension = _extensionOf(path);
  if (hasRawDolbyExtension(path, includeAc3: includeAc3)) return true;
  final iso = _isoBmffExtensions.contains(extension);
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
          (includeAc3 && _contains(head, 'A_AC3'.codeUnits));
    }
    // Awaited here: the file closes when this function leaves.
    final entries = await _mp4SampleEntries(input, await input.length());
    return entries.any(
      (entry) =>
          const {'ec-3', 'ac-4'}.contains(entry.type) ||
          (includeAc3 && entry.type == 'ac-3'),
    );
  } catch (error) {
    _log.w('Could not check the audio format: $error');
    return false;
  } finally {
    await input?.close();
  }
}
