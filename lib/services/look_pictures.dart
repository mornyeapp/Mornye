import 'dart:async';
import 'dart:io';
import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart' show WidgetsBinding;
import 'package:mornye/services/ffmpeg_metadata.dart';
import 'package:mornye/theme/look_colors.dart';
import 'package:mornye/utils/raster_snapshots.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';

/// A picture on a player, with what the player has to know of it: how light
/// it is where, its color, and whether it is cut out.
class LookPicture {
  LookPicture._(this.image, this.light, this.cutOut, this.color);

  final ui.Image image;

  /// The lightness of [grid] by [grid] fields, from the top left.
  final Float32List light;

  /// See-through around its subject.
  final bool cutOut;
  final ui.Color color;

  static const grid = 24;
  static const _thumbnailLimit = 384;

  /// Its height for a width of 1.
  double get tall => image.height / image.width;

  /// The lightness at a place from 0 to 1 across and down.
  double lightAt(double across, double down) =>
      light[(down.clamp(0, .999) * grid).floor() * grid +
          (across.clamp(0, .999) * grid).floor()];

  /// Whether light text reads better on it, even with [fade] of a light page
  /// laid over it.
  bool darkUnder(double fade) => _mean + (1 - _mean) * fade < .6;

  late final double _mean = light.reduce((a, b) => a + b) / light.length;

  static Future<LookPicture> read(
    Uint8List bytes, {
    bool thumbnail = false,
  }) async {
    final image = await _decode(bytes, thumbnail ? _thumbnailLimit : largest);
    try {
      return await _sample(image);
    } catch (_) {
      image.dispose();
      rethrow;
    }
  }

  static Future<ui.Image> _decode(Uint8List bytes, int limit) async {
    final buffer = await ui.ImmutableBuffer.fromUint8List(bytes);
    ui.ImageDescriptor? descriptor;
    ui.Codec? codec;
    try {
      descriptor = await ui.ImageDescriptor.encoded(buffer);
      codec = await _codec(descriptor, limit);
      return (await codec.getNextFrame()).image;
    } finally {
      codec?.dispose();
      descriptor?.dispose();
      buffer.dispose();
    }
  }

  static Future<ui.Codec> _codec(ui.ImageDescriptor descriptor, int limit) {
    final scale = math.min(
      1.0,
      limit / math.max(descriptor.width, descriptor.height),
    );
    return descriptor.instantiateCodec(
      targetWidth: math.max(1, (descriptor.width * scale).round()),
      targetHeight: math.max(1, (descriptor.height * scale).round()),
    );
  }

  static Future<LookPicture> _sample(ui.Image image) async {
    final recorder = ui.PictureRecorder();
    ui.Canvas(recorder).drawImageRect(
      image,
      ui.Offset.zero & ui.Size(image.width + 0.0, image.height + 0.0),
      const ui.Rect.fromLTWH(0, 0, grid + 0.0, grid + 0.0),
      ui.Paint()..filterQuality = ui.FilterQuality.medium,
    );
    final drawing = recorder.endRecording();
    ui.Image? small;
    final ByteData data;
    try {
      small = await drawing.toImage(grid, grid);
      data = (await small.toByteData(
        format: ui.ImageByteFormat.rawStraightRgba,
      ))!;
    } finally {
      small?.dispose();
      drawing.dispose();
    }

    final light = Float32List(grid * grid);
    var holes = 0;
    var a = 0.0, b = 0.0, sum = 0.0;
    for (var i = 0; i < grid * grid; i++) {
      final alpha = data.getUint8(i * 4 + 3) / 255;
      if (alpha < .6) holes++;
      final (l, a1, b1) = oklabOf(
        ui.Color.fromARGB(
          255,
          data.getUint8(i * 4),
          data.getUint8(i * 4 + 1),
          data.getUint8(i * 4 + 2),
        ),
      );
      light[i] = l;
      final chroma2 = a1 * a1 + b1 * b1;
      final weight = alpha * chroma2 * (l > .22 && l < .94 ? 1 : .1);
      a += a1 * weight;
      b += b1 * weight;
      sum += weight;
    }
    final chroma = sum == 0 ? 0.0 : math.sqrt(a * a + b * b) / sum;
    return LookPicture._(
      image,
      light,
      holes > grid * grid * .03,
      oklch(.6, chroma.clamp(.02, .16), math.atan2(b, a)),
    );
  }

  /// Whether [bytes] are a picture of a size that a file made by
  /// [LookPictures.copyToShare] can hold. For a new photo, check that its
  /// pixels are readable using the same descriptor as its dimensions.
  static Future<bool> isShared(
    Uint8List bytes, {
    bool checkPixels = false,
  }) async {
    ui.ImmutableBuffer? buffer;
    ui.ImageDescriptor? descriptor;
    ui.Codec? codec;
    try {
      buffer = await ui.ImmutableBuffer.fromUint8List(bytes);
      descriptor = await ui.ImageDescriptor.encoded(buffer);
      if (math.max(descriptor.width, descriptor.height) > largest) return false;
      if (checkPixels) {
        codec = await _codec(descriptor, _thumbnailLimit);
        (await codec.getNextFrame()).image.dispose();
      }
      return true;
    } catch (_) {
      return false;
    } finally {
      codec?.dispose();
      descriptor?.dispose();
      buffer?.dispose();
    }
  }

  /// Whether every part of [image] hides what is behind it.
  static Future<bool> _isSolid(ui.Image image) async {
    final data = await image.toByteData(format: ui.ImageByteFormat.rawRgba);
    if (data == null) return false;
    for (var i = 3; i < data.lengthInBytes; i += 4) {
      if (data.getUint8(i) < 250) return false;
    }
    return true;
  }

  /// Large enough for a window, small enough for a phone's memory.
  static const largest = 1700;

  (int, ui.Image)? _soft;

  /// The picture out of focus, from 0 to 1. Made small, as nothing fine is
  /// left in it.
  ui.Image soft(double blur) {
    final step = (blur * 40).round();
    if (step <= 0) return image;
    if (_soft case (final kept, final soft) when kept == step) return soft;
    final width = math.min(560, image.width);
    final height = math.max(1, (width * tall).round());
    final recorder = ui.PictureRecorder();
    final sigma = step / 40 * width * .055;
    ui.Canvas(recorder).drawImageRect(
      image,
      ui.Offset.zero & ui.Size(image.width + 0.0, image.height + 0.0),
      ui.Offset.zero & ui.Size(width + 0.0, height + 0.0),
      ui.Paint()
        ..filterQuality = ui.FilterQuality.medium
        ..imageFilter = ui.ImageFilter.blur(
          sigmaX: sigma,
          sigmaY: sigma,
          tileMode: ui.TileMode.clamp,
        ),
    );
    final picture = recorder.endRecording();
    final soft = picture.toImageSync(width, height);
    picture.dispose();
    _disposeLater(_soft?.$2);
    _soft = (step, soft);
    return soft;
  }

  /// The frame on the screen may still show it.
  static void _disposeLater(ui.Image? image) {
    if (image == null) return;
    WidgetsBinding.instance.addPostFrameCallback((_) => image.dispose());
  }

  ({ui.Image soft, ui.Color? tint, ui.Color veil, ui.Image image})? _toned;

  /// The picture as [soft] has it, in the color [tint] if there is one and
  /// under [veil]. Null for a sharp picture, which would be a second large
  /// one, and for one that shows what is behind it.
  ui.Image? toned(double blur, ui.Color? tint, ui.Color veil) {
    if (cutOut || !RasterSnapshots.ready) return null;
    final soft = this.soft(blur);
    if (identical(soft, image)) return null;
    if (_toned case final kept?
        when identical(kept.soft, soft) &&
            kept.tint == tint &&
            kept.veil == veil) {
      return kept.image;
    }
    final all = ui.Offset.zero & ui.Size(soft.width + 0.0, soft.height + 0.0);
    final recorder = ui.PictureRecorder();
    final canvas = ui.Canvas(recorder)
      ..drawImage(soft, ui.Offset.zero, ui.Paint());
    if (tint != null) {
      canvas.drawRect(
        all,
        ui.Paint()
          ..color = tint
          ..blendMode = ui.BlendMode.color,
      );
    }
    canvas.drawRect(all, ui.Paint()..color = veil);
    final picture = recorder.endRecording();
    final toned = picture.toImageSync(soft.width, soft.height);
    picture.dispose();
    _disposeLater(_toned?.image);
    _toned = (soft: soft, tint: tint, veil: veil, image: toned);
    return toned;
  }

  ui.Image? _rim;

  /// The white rim a sticker is cut with, [rimWidth] wider on every side.
  ui.Image get rim => _rim ??= () {
    final pad = rimWidth;
    final width = image.width + pad * 2;
    final height = image.height + pad * 2;
    final recorder = ui.PictureRecorder();
    final canvas = ui.Canvas(recorder);
    final paint = ui.Paint()
      ..filterQuality = ui.FilterQuality.low
      ..colorFilter = const ui.ColorFilter.mode(
        ui.Color(0xFFFDFCF8),
        ui.BlendMode.srcIn,
      );
    for (final (reach, steps) in [(1.0, 32), (.5, 16)]) {
      for (var i = 0; i < steps; i++) {
        final angle = i / steps * math.pi * 2;
        canvas.drawImage(
          image,
          ui.Offset(
            pad + math.cos(angle) * (pad - 2) * reach,
            pad + math.sin(angle) * (pad - 2) * reach,
          ),
          paint,
        );
      }
    }
    final picture = recorder.endRecording();
    final rim = picture.toImageSync(width, height);
    picture.dispose();
    return rim;
  }();

  int get rimWidth => (math.max(image.width, image.height) * .026).ceil() + 2;
}

/// The pictures players show: the ones that come with the app (`asset:name`)
/// and the ones people add, copied so that a player keeps them.
class LookPictures extends ChangeNotifier {
  LookPictures({Future<Directory> Function()? directory})
    : _directory = directory ?? _support;

  static LookPictures instance = LookPictures();

  final Future<Directory> Function() _directory;
  final _read = <String, LookPicture>{};
  final _reading = <String, Future<LookPicture?>>{};
  final _watching = <String, _PictureEvents>{};

  /// Only the pictures a player uses can change its layout or its colors.
  Listenable changesFor(String? id) => _ForPicture(this, id);

  void _changed(String id) {
    _watching[id]?.changed();
    notifyListeners();
  }

  static Future<Directory> _support() async => Directory(
    p.join((await getApplicationSupportDirectory()).path, 'player_pictures'),
  );

  /// Use the visible tile on the first frame of a selection, then the full
  /// picture as soon as it is ready. Never export or edit the smaller one.
  LookPicture? peek(String id, {bool preview = false}) =>
      _read[id] ?? (preview ? _thumbnails[id]?.picture : null);

  /// Reads [id], or null where it is gone or no picture.
  Future<LookPicture?> load(String id) {
    if (_reading[id] case final reading?) return reading;
    late final Future<LookPicture?> reading;
    reading = _load(id).then((picture) {
      // The chooser may have closed and even opened again during decoding.
      if (!identical(_reading[id], reading)) return picture;
      if (picture == null) {
        _reading.remove(id);
      } else {
        _read[id] = picture;
        _changed(id);
      }
      return picture;
    });
    return _reading[id] = reading;
  }

  // A 72 point tile has room for a crop of a 384 pixel photo. Keep at most
  // 13.5 MiB of these pixels even after browsing hundreds of large originals.
  final _thumbnails =
      <String, ({Future<LookPicture?> ready, LookPicture? picture})>{};
  final _waiting = <String, Completer<LookPicture?>>{};
  int _active = 0;

  /// The small strip of choices has a separate cache. Only a picture the
  /// player actually shows needs a full-size decode.
  Future<LookPicture?> thumbnail(String id) {
    if (_reading[id] case final full?) return full;
    if (_thumbnails.remove(id) case final cached?) {
      _thumbnails[id] = cached;
      return cached.ready;
    }
    if (_thumbnails.length >= 24) _discardThumbnail(_thumbnails.keys.first);
    final next = _waiting[id] = Completer<LookPicture?>();
    _thumbnails[id] = (ready: next.future, picture: null);
    if (_active < 2) unawaited(_readStrip());
    return next.future;
  }

  Future<void> _readStrip() async {
    _active++;
    try {
      while (_waiting.isNotEmpty) {
        final id = _waiting.keys.first;
        final next = _waiting.remove(id)!;
        final picture = await _load(id, thumbnail: true);
        if (!identical(_thumbnails[id]?.ready, next.future)) {
          picture?.image.dispose();
          next.complete(null);
          continue;
        }
        if (picture == null) {
          _thumbnails.remove(id);
        } else {
          _thumbnails[id] = (
            ready: SynchronousFuture(picture),
            picture: picture,
          );
        }
        next.complete(picture);
      }
    } finally {
      _active--;
    }
  }

  void _discardThumbnail(String id) {
    _thumbnails.remove(id);
    _waiting.remove(id)?.complete(null);
  }

  void _clearStrip() {
    _thumbnails.clear();
    for (final waiting in _waiting.values) {
      waiting.complete(null);
    }
    _waiting.clear();
  }

  Future<LookPicture?> _load(String id, {bool thumbnail = false}) async {
    try {
      final Uint8List bytes;
      if (id.startsWith('asset:')) {
        final data = await rootBundle.load(
          'assets/player/${id.substring(6)}.webp',
        );
        bytes = data.buffer.asUint8List(data.offsetInBytes, data.lengthInBytes);
      } else {
        final directory = await _directory();
        bytes = await File(
          p.join(directory.path, p.basename(id)),
        ).readAsBytes();
      }
      return await LookPicture.read(bytes, thumbnail: thumbnail);
    } catch (error) {
      debugPrint('LookPictures: $error');
      return null;
    }
  }

  /// The largest file that is read.
  static const largestFile = 40 * 1024 * 1024;

  /// Copies [bytes] and gives its id. Throws for what is no picture.
  Future<String> add(Uint8List bytes) async {
    if (bytes.length > largestFile) throw const FormatException('Too large');
    final picture = await LookPicture.read(bytes);
    final String id;
    try {
      final directory = await _directory();
      await directory.create(recursive: true);
      id = await _write(directory, bytes);
    } catch (_) {
      picture.image.dispose();
      rethrow;
    }
    _read[id] = picture;
    _reading[id] = SynchronousFuture(picture);
    _changed(id);
    return id;
  }

  Future<String> _write(Directory directory, Uint8List bytes) async {
    final id = 'p${DateTime.now().microsecondsSinceEpoch}';
    final file = File(p.join(directory.path, id));
    final part = File('${file.path}.part');
    await part.create(exclusive: true);
    try {
      if (await file.exists()) {
        throw const FileSystemException('Picture already exists');
      }
      await part.writeAsBytes(bytes, flush: true);
      await part.rename(file.path);
    } on FileSystemException {
      try {
        await part.delete();
      } on FileSystemException catch (_) {}
      rethrow;
    }
    return id;
  }

  Future<void>? _importing;

  /// Reads the directory once per player. A picture can occur in several
  /// players or under several names in this one, but needs only one copy.
  Future<Map<String, String>> addShared(Map<String, Uint8List> pictures) async {
    if (pictures.isEmpty) return const {};
    // A second file must not adopt a picture the first may still roll back.
    final previous = _importing;
    final done = Completer<void>();
    _importing = done.future;
    try {
      if (previous != null) await previous;
      return await _importPictures(pictures);
    } finally {
      if (identical(_importing, done.future)) _importing = null;
      done.complete();
    }
  }

  Future<Map<String, String>> _importPictures(
    Map<String, Uint8List> pictures,
  ) async {
    final directory = await _directory();
    await directory.create(recursive: true);
    final existing = (await added()).iterator;
    final sizes = <int, List<File>>{};
    Future<String?> find(Uint8List bytes) async {
      for (final file in sizes[bytes.length] ?? const <File>[]) {
        if (await _matches(file, bytes)) return p.basename(file.path);
      }
      // Stop at the first match. The next picture continues where this one
      // stopped, reusing the sizes of all files encountered so far.
      while (existing.moveNext()) {
        final file = File(p.join(directory.path, existing.current));
        final int length;
        try {
          length = await file.length();
        } on FileSystemException {
          continue;
        }
        (sizes[length] ??= []).add(file);
        if (length == bytes.length && await _matches(file, bytes)) {
          return existing.current;
        }
      }
      return null;
    }

    final names = <String, String>{};
    final addedHere = <String>[];
    try {
      for (final MapEntry(key: key, value: bytes) in pictures.entries) {
        if (bytes.length > largestFile) {
          throw const FormatException('Too large');
        }
        final match = await find(bytes);
        if (!await LookPicture.isShared(bytes, checkPixels: match == null)) {
          throw const FormatException('No picture');
        }
        if (match != null) {
          names[key] = match;
          continue;
        }
        // A player may have stickers on several screens. Leave the full size
        // pictures on disk until a screen actually needs them.
        final id = await _write(directory, bytes);
        addedHere.add(id);
        names[key] = id;
        (sizes[bytes.length] ??= []).insert(
          0,
          File(p.join(directory.path, id)),
        );
      }
    } catch (_) {
      for (final id in addedHere) {
        await remove(id);
      }
      rethrow;
    }
    if (addedHere.isNotEmpty) notifyListeners();
    return names;
  }

  /// Even two pictures of equal length must match byte for byte. Keep
  /// comparison work and memory bounded by a file read, not a whole photo.
  static Future<bool> _matches(File file, Uint8List bytes) async {
    var offset = 0;
    try {
      await for (final part in file.openRead()) {
        final end = offset + part.length;
        if (end > bytes.length ||
            !listEquals(part, Uint8List.sublistView(bytes, offset, end))) {
          return false;
        }
        offset = end;
      }
      return offset == bytes.length;
    } on FileSystemException {
      return false;
    }
  }

  /// The picture [id] as other people get it: written anew from what is
  /// drawn, as the file itself can say where and when a photo was taken.
  /// Null where it is gone.
  Future<Uint8List?> copyToShare(String id) async {
    final kept = _read[id];
    final picture = kept ?? await _load(id);
    if (picture == null) return null;
    try {
      final data = await picture.image.toByteData(
        format: ui.ImageByteFormat.png,
      );
      if (data == null) return null;
      final png = data.buffer.asUint8List(
        data.offsetInBytes,
        data.lengthInBytes,
      );
      if (picture.cutOut || !await LookPicture._isSolid(picture.image)) {
        return png;
      }
      final jpeg = await _asJpeg(
        png,
        math.max(picture.image.width, picture.image.height),
      );
      return jpeg != null && jpeg.length < png.length ? jpeg : png;
    } finally {
      if (kept == null) picture.image.dispose();
    }
  }

  /// [png], [longest] pixels on its longer side, in about a tenth of the
  /// bytes. Null where it cannot be written.
  static Future<Uint8List?> _asJpeg(Uint8List png, int longest) async {
    Directory? folder;
    try {
      folder = await (await getTemporaryDirectory()).createTemp('look_');
      final input = File(p.join(folder.path, 'in.png'));
      final output = File(p.join(folder.path, 'out.jpg'));
      await input.writeAsBytes(png);
      final written = await FFmpegMetadata.resizeCoverArt(
        inputPath: input.path,
        outputPath: output.path,
        maxDimension: longest,
      );
      return written ? await output.readAsBytes() : null;
    } catch (error) {
      debugPrint('LookPictures: $error');
      return null;
    } finally {
      try {
        await folder?.delete(recursive: true);
      } on FileSystemException catch (_) {}
    }
  }

  /// The pictures people added, the newest first.
  Future<List<String>> added() async {
    try {
      final directory = await _directory();
      if (!await directory.exists()) return const [];
      final ids = [
        await for (final entry in directory.list())
          if (entry is File)
            if (p.basename(entry.path) case final id when isOwn(id)) id,
      ];
      return ids..sort((a, b) => b.compareTo(a));
    } on FileSystemException {
      return const [];
    }
  }

  // As [add] names them.
  static final _ownId = RegExp(r'^p\d{1,20}$');

  static bool isOwn(String id) => _ownId.hasMatch(id);

  /// Where the pictures people added are by their ids, for a backup: [first]
  /// before the others, and the newest of those first.
  Future<Map<String, String>> files({Iterable<String> first = const []}) async {
    final kept = await added();
    if (kept.isEmpty) return const {};
    final directory = (await _directory()).path;
    return {
      for (final id in first.where(kept.contains).followedBy(kept))
        id: p.join(directory, id),
    };
  }

  /// Copies the pictures of a backup back, from the paths by their ids. One
  /// that is still here stays as it is.
  Future<void> restore(Map<String, String> files) async {
    if (files.isEmpty) return;
    final directory = await _directory();
    await directory.create(recursive: true);
    final restored = <String>[];
    for (final MapEntry(key: id, value: path) in files.entries) {
      if (!isOwn(id)) continue;
      final target = File(p.join(directory.path, id));
      if (await target.exists()) continue;
      // Under another name until it is whole.
      final part = File('${target.path}.part');
      try {
        await File(path).copy(part.path);
        await part.rename(target.path);
        restored.add(id);
      } on FileSystemException catch (error) {
        debugPrint('LookPictures: $error');
        try {
          await part.delete();
        } on FileSystemException catch (_) {}
      }
    }
    if (restored.isEmpty) return;
    notifyListeners();
    // A visible sticker may already have tried reading the missing file.
    // Leave the other restored files on disk until they are needed.
    for (final id in restored) {
      if (_watching.containsKey(id) && !_read.containsKey(id)) {
        _reading.remove(id);
        await load(id);
      }
    }
  }

  /// Lets go of every picture but [ids], as when the chooser closes.
  void keepOnly(Set<String> ids) {
    _clearStrip();
    _read.removeWhere((id, _) => !ids.contains(id));
    _reading.removeWhere((id, _) => !ids.contains(id));
  }

  Future<void> remove(String id) async {
    if (id.startsWith('asset:')) return;
    try {
      final directory = await _directory();
      await File(p.join(directory.path, p.basename(id))).delete();
    } on FileSystemException catch (error) {
      debugPrint('LookPictures: $error');
    }
    _read.remove(id);
    _reading.remove(id);
    _discardThumbnail(id);
    _changed(id);
  }

  @override
  void dispose() {
    _clearStrip();
    _reading.clear();
    _read.clear();
    _watching.clear();
    super.dispose();
  }
}

class _PictureEvents extends ChangeNotifier {
  bool get watched => hasListeners;
  void changed() => notifyListeners();
}

/// Register on attachment. A preview can stay cached between visits without
/// keeping any listeners or pictures in the store.
class _ForPicture implements Listenable {
  const _ForPicture(this.store, this.id);

  final LookPictures store;
  final String? id;

  @override
  void addListener(VoidCallback listener) {
    if (id case final key?) {
      store._watching
          .putIfAbsent(key, _PictureEvents.new)
          .addListener(listener);
    }
  }

  @override
  void removeListener(VoidCallback listener) {
    final events = store._watching[id];
    if (events == null) return;
    events.removeListener(listener);
    if (!events.watched) store._watching.remove(id);
  }
}
