import 'dart:async';
import 'dart:io';
import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/services.dart' show ByteData, rootBundle;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mornye/screens/repo/shelf/shelf_item.dart';
import 'package:mornye/screens/repo/shelf/shelf_letter.dart';
import 'package:mornye/screens/settings/places/pictures/picture_type.dart';
import 'package:mornye/theme/cover_palette.dart'
    show paletteSeedFromColorCounts;
import 'package:mornye/widgets/cached_cover_image.dart'
    show cachedCoverImageProvider;
import 'package:mornye/widgets/extension_icon_image.dart';

/// The icon of one extension as it is drawn now: its own picture, or the
/// letter that stands in for it.
class ShelfIcon {
  ShelfIcon._(this.letter);

  ShelfLetter letter;
  ui.Image? image;

  /// What shows through a picture that does not fill its square.
  Color? plate;

  /// The colour the picture is known by; null for a gray one.
  Color? _pictureSeed;

  /// Whether its picture may still come, for the first moments.
  bool pending = false;

  String? _source;
  ImageStream? _stream;
  ImageStreamListener? _listener;
  Timer? _patience;
  ui.ImageShader? _shader;

  bool get hasPicture => image != null;

  /// The colour of the extension's own page; null keeps the theme's.
  Color? get seed => hasPicture ? _pictureSeed : letter.colors.$1;

  /// The square of the picture that shows, whatever its proportions.
  Rect get crop {
    final image = this.image!;
    final side = math.min(image.width, image.height).toDouble();
    return Rect.fromLTWH(
      (image.width - side) / 2,
      (image.height - side) / 2,
      side,
      side,
    );
  }

  ui.ImageShader get shader => _shader ??= ui.ImageShader(
    image!,
    TileMode.clamp,
    TileMode.clamp,
    Matrix4.identity().storage,
    filterQuality: FilterQuality.medium,
  );

  void _forget() {
    _patience?.cancel();
    _patience = null;
    if (_listener case final listener?) _stream?.removeListener(listener);
    _stream = null;
    _listener = null;
  }

  void _drop() {
    _shader?.dispose();
    _shader = null;
    image?.dispose();
    image = null;
    plate = null;
    _pictureSeed = null;
  }
}

/// The icons of every extension on the page, decoded once and drawn alike in
/// the rows, in the living picture and on their way between the two.
class ShelfIcons extends ChangeNotifier {
  /// The most pixels an icon keeps on each side.
  static const _extent = 256;

  /// How long a row waits for a picture before it shows the letter.
  static const _patience = Duration(milliseconds: 1400);

  final _icons = <String, ShelfIcon>{};

  /// The letters, laid out once for every place they are drawn in.
  final type = PictureType();
  bool _disposed = false;

  ShelfIcon? operator [](String key) => _icons[key];

  /// Takes the letters and the pictures of [items].
  void show(List<ShelfItem> items) {
    final letters = ShelfLetter.assign(items);
    var changed = false;
    for (final item in items) {
      final letter = letters[item.key]!;
      final icon = _icons[item.key] ??= ShelfIcon._(letter);
      if (icon.letter != letter) {
        icon.letter = letter;
        changed = true;
      }
      changed = _load(icon, item) || changed;
    }
    // Told once the frame is built: a build may be what asked.
    if (changed) scheduleMicrotask(_tell);
  }

  bool _load(ShelfIcon icon, ShelfItem item) {
    final file = item.copy?.iconPath?.trim() ?? '';
    final url = item.offer?.iconUrl?.trim() ?? '';
    final sources = <(String, ImageProvider<Object>)>[
      if (file.isNotEmpty) ('$file@${item.version}', FileImage(File(file))),
      if (url.isNotEmpty) (url, cachedCoverImageProvider(url)),
    ];
    final wanted = sources.map((source) => source.$1).join('\n');
    if (icon._source == wanted) return false;
    icon
      .._source = wanted
      .._forget();
    if (sources.isEmpty) {
      icon
        .._drop()
        ..pending = false;
      return true;
    }
    if (!icon.hasPicture) {
      icon
        ..pending = true
        .._patience = Timer(_patience, () {
          icon.pending = false;
          _tell();
        });
    }
    // An update keeps the path of its file, not what is in it.
    if (file.isNotEmpty) unawaited(FileImage(File(file)).evict());
    _ask(icon, wanted, [for (final source in sources) source.$2]);
    return true;
  }

  void _ask(
    ShelfIcon icon,
    String wanted,
    List<ImageProvider<Object>> sources,
  ) {
    if (sources.isEmpty) {
      icon
        .._forget()
        .._drop()
        ..pending = false;
      _tell();
      return;
    }
    final stream = ExtensionIconImage(
      sources.first,
      extent: _extent,
    ).resolve(ImageConfiguration.empty);
    late final ImageStreamListener listener;
    void done() {
      stream.removeListener(listener);
      if (icon._listener == listener) {
        icon
          .._stream = null
          .._listener = null;
      }
    }

    listener = ImageStreamListener(
      (info, _) {
        final image = info.image.clone();
        info.dispose();
        done();
        unawaited(_take(icon, wanted, image));
      },
      onError: (_, _) {
        done();
        if (icon._source == wanted) _ask(icon, wanted, sources.sublist(1));
      },
    );
    icon
      .._stream = stream
      .._listener = listener;
    stream.addListener(listener);
  }

  Future<void> _take(ShelfIcon icon, String wanted, ui.Image image) async {
    final bytes = await image
        .toByteData(format: ui.ImageByteFormat.rawStraightRgba)
        .catchError((Object _) => null);
    if (_disposed || icon._source != wanted) {
      image.dispose();
      return;
    }
    icon
      .._forget()
      .._drop()
      ..image = image
      ..pending = false;
    if (bytes != null) {
      final sample = IconSample(bytes, image.width, image.height);
      icon
        ..plate = sample.plate
        .._pictureSeed = sample.seed;
    }
    _tell();
  }

  void _tell() {
    if (!_disposed) notifyListeners();
  }

  @override
  void dispose() {
    _disposed = true;
    for (final icon in _icons.values) {
      icon
        .._forget()
        .._drop();
    }
    type.dispose();
    super.dispose();
  }
}

/// What the pixels of an icon say about it.
class IconSample {
  IconSample(this._bytes, this._width, this._height);

  final ByteData _bytes;
  final int _width;
  final int _height;

  static const _solid = 236;

  int get _side => math.min(_width, _height);

  /// The pixel at [x] and [y], from -1 to 1 across the square that shows.
  (int r, int g, int b, int a) _at(double x, double y) {
    final reach = (_side - 1) / 2;
    final column = ((_width - 1) / 2 + x * reach).round().clamp(0, _width - 1);
    final row = ((_height - 1) / 2 + y * reach).round().clamp(0, _height - 1);
    final at = (row * _width + column) * 4;
    return (
      _bytes.getUint8(at),
      _bytes.getUint8(at + 1),
      _bytes.getUint8(at + 2),
      _bytes.getUint8(at + 3),
    );
  }

  /// The colour that finishes a picture whose corners are clear: the colour
  /// of its own edge for a disc or a rounded square, a plain light or dark
  /// one for a mark that stands free. Null for a picture that fills its
  /// square.
  late final Color? plate = () {
    const near = .97;
    final full = [
      _at(-near, -near),
      _at(near, -near),
      _at(-near, near),
      _at(near, near),
    ].every((pixel) => pixel.$4 >= _solid);
    if (full) return null;
    const rays = 48;
    var reached = 0, r = 0, g = 0, b = 0, found = 0;
    for (var i = 0; i < rays; i++) {
      final angle = i / rays * 2 * math.pi;
      final x = math.cos(angle), y = math.sin(angle);
      for (var out = 1.0; out > .1; out -= .02) {
        final pixel = _at(x * out, y * out);
        if (pixel.$4 < _solid) continue;
        final inner = _at(x * (out - .03), y * (out - .03));
        r += inner.$1;
        g += inner.$2;
        b += inner.$3;
        found++;
        if (out > .84) reached++;
        break;
      }
    }
    if (found == 0) return const Color(0xFFF4F4F7);
    final edge = Color.fromARGB(255, r ~/ found, g ~/ found, b ~/ found);
    if (reached > rays * .8) return edge;
    return edge.computeLuminance() > .55
        ? const Color(0xFF23252D)
        : const Color(0xFFF4F4F7);
  }();

  /// The strongest colour of the picture, or null where it has none.
  late final Color? seed = () {
    const across = 40;
    final counts = <int, int>{};
    var seen = 0, colored = 0;
    for (var row = 0; row < across; row++) {
      for (var column = 0; column < across; column++) {
        final (r, g, b, a) = _at(
          (column + .5) / across * 2 - 1,
          (row + .5) / across * 2 - 1,
        );
        if (a < 128) continue;
        seen++;
        if (math.max(r, math.max(g, b)) - math.min(r, math.min(g, b)) > 40) {
          colored++;
        }
        final bucket =
            (b & 0xF8 | 4) << 16 | (g & 0xF8 | 4) << 8 | (r & 0xF8 | 4);
        final abgr = 0xFF000000 | bucket;
        counts[abgr] = (counts[abgr] ?? 0) + 1;
      }
    }
    if (seen == 0 || colored < seen * .03) return null;
    return Color(
      paletteSeedFromColorCounts([
        for (final MapEntry(:key, :value) in counts.entries) [key, value],
      ]),
    );
  }();
}

final shelfIconsProvider = Provider.autoDispose<ShelfIcons>((ref) {
  final icons = ShelfIcons();
  ref
    ..listen(
      shelfItemsProvider,
      (_, items) => icons.show(items),
      fireImmediately: true,
    )
    ..onDispose(icons.dispose);
  return icons;
});

/// The sample covers of the living picture, in one image.
class ShelfCovers {
  static const count = 10;
  static const _columns = 5;
  static const _side = 420.0;

  ui.Image? _image;
  ui.ImageShader? shader;
  bool _disposed = false;

  Future<void> load() async {
    final data = await rootBundle.load('assets/images/extension_covers.webp');
    final codec = await ui.instantiateImageCodec(data.buffer.asUint8List());
    final frame = await codec.getNextFrame();
    codec.dispose();
    if (_disposed) {
      frame.image.dispose();
      return;
    }
    _image = frame.image;
    shader = ui.ImageShader(
      frame.image,
      TileMode.clamp,
      TileMode.clamp,
      Matrix4.identity().storage,
      filterQuality: FilterQuality.medium,
    );
  }

  /// Where cover [index] is in the image, without the line it shares with
  /// the ones beside it.
  Rect cell(int index) => Rect.fromLTWH(
    index % _columns * _side,
    index ~/ _columns * _side,
    _side,
    _side,
  ).deflate(1.5);

  void dispose() {
    _disposed = true;
    shader?.dispose();
    _image?.dispose();
  }
}
