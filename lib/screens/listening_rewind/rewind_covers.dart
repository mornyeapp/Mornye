import 'dart:async';
import 'dart:ui' as ui;

import 'package:flutter/widgets.dart';
import 'package:material_color_utilities/hct/hct.dart';
import 'package:mornye/services/cover_store.dart';
import 'package:mornye/theme/cover_palette.dart';
import 'package:mornye/widgets/cached_cover_image.dart';
import 'package:mornye/widgets/cover_poster.dart';

/// The hue a page takes from the cover it talks about.
@immutable
class CoverHue {
  const CoverHue(this.hue, this.chroma);

  factory CoverHue.of(Color color) {
    final hct = Hct.fromInt(color.toARGB32());
    return CoverHue(hct.hue, hct.chroma);
  }

  final double hue;
  final double chroma;

  // Only numeric palette inputs are kept. Multiple pages use the same
  // tones on every frame, including when a cover replaces its fallback.
  static final _tones = <(double, double, double), Color>{};

  /// This hue at [tone], 0 black to 100 white. A gray cover stays gray.
  Color at(double tone, {double chroma = 48, double turn = 0}) {
    final h = (hue + turn) % 360;
    final c = this.chroma < 8 ? 4.0 : chroma;
    final key = (h, c, tone);
    if (_tones[key] case final color?) return color;
    if (_tones.length >= 128) _tones.clear();
    return _tones[key] = Color(Hct.from(h, c, tone).toInt());
  }
}

/// The covers of a Rewind as pictures a painter can draw, and their hues.
class RewindCovers extends ChangeNotifier {
  final _covers = <(String, int), _Cover>{};
  final _waiting = <_Cover>{};
  bool _painting = false;
  final _hues = <String, CoverHue?>{};
  final _alike = <(String, Color), bool>{};
  bool _disposed = false;

  /// The width of a cover that fills a page, and of all the others.
  static const large = 960;
  static const small = 360;

  /// The width of a cover in one of the large digits of the first page.
  static const digit = 640;

  /// [uri]'s cover at [width] pixels; null while it loads or without one.
  ui.Image? of(String? uri, [int width = small]) {
    if (uri == null) return null;
    final cover = _covers[(uri, width)] ??= _Cover(uri, width, _changed);
    if (_painting && !cover.settled.isCompleted) _waiting.add(cover);
    return cover.picture;
  }

  /// Loading ahead for other pages must not delay sharing this one.
  void beginPaint() {
    _waiting.clear();
    _painting = true;
  }

  void endPaint() => _painting = false;

  /// Let already requested posters paint before capturing a static image.
  /// A disconnected device must never keep the share sheet waiting forever.
  Future<void> waitForPictures() async {
    final pending = [
      for (final cover in _waiting)
        if (!cover.settled.isCompleted) cover.settled.future,
    ];
    if (pending.isEmpty) return;
    await Future.wait(
      pending,
    ).timeout(const Duration(milliseconds: 1600), onTimeout: () => []);
  }

  /// Look around one digit without starting a load for every unseen cover.
  /// A card may ask for one more on a turn. The story has its own preloader.
  int? nextReady(
    List<String?> choices,
    int current,
    int width, {
    bool prepare = false,
  }) {
    for (var step = 1; step < choices.length; step++) {
      final slot = (current + step) % choices.length;
      final uri = choices[slot];
      if (uri == null) continue;
      final key = (uri, width);
      if (prepare && !_covers.containsKey(key)) {
        of(uri, width);
        prepare = false;
      }
      if (_covers[key]?.picture != null) return slot;
    }
    return null;
  }

  /// [uri]'s cover, blurred until only its colours are left.
  ui.Image? blurred(String? uri) {
    if (uri == null || of(uri) == null) return null;
    return _covers[(uri, small)]!.blurred;
  }

  /// The strongest hue of [uri]'s cover, or null until it is known.
  CoverHue? hueOf(String? uri) {
    if (uri == null) return null;
    if (_hues.containsKey(uri)) return _hues[uri];
    _hues[uri] = null;
    unawaited(_readHue(uri));
    return null;
  }

  Future<void> _readHue(String uri) async {
    final path = CoverStore.fetches(uri) && coverFilePath(uri) == null
        ? await CoverStore.instance.file(uri)
        : uri;
    if (path == null || _disposed) return;
    final scheme = await CoverPalette.resolve(
      path,
      Brightness.dark,
      neutralGrayscale: true,
    );
    if (scheme == null || _disposed) return;
    _hues[uri] = CoverHue.of(scheme.primary);
    notifyListeners();
  }

  /// Whether a good part of [uri]'s cover has about this [color], so it could
  /// not be told from it. False until that is known.
  bool looksLike(String? uri, Color color) {
    final cover = of(uri);
    if (uri == null || cover == null) return false;
    final known = _alike[(uri, color)];
    if (known == null) {
      _alike[(uri, color)] = false;
      unawaited(_compare(uri, color, cover));
    }
    return known ?? false;
  }

  Future<void> _compare(String uri, Color color, ui.Image cover) async {
    const side = 24;
    final recorder = ui.PictureRecorder();
    Canvas(recorder).drawImageRect(
      cover,
      Rect.fromLTWH(0, 0, cover.width.toDouble(), cover.height.toDouble()),
      Rect.fromLTWH(0, 0, side.toDouble(), side.toDouble()),
      Paint()..filterQuality = FilterQuality.medium,
    );
    final drawn = recorder.endRecording();
    final small = drawn.toImageSync(side, side);
    drawn.dispose();
    final pixels = await small.toByteData();
    small.dispose();
    if (pixels == null || _disposed) return;
    var near = 0;
    for (var i = 0; i < pixels.lengthInBytes; i += 4) {
      final r = pixels.getUint8(i) - color.r * 255;
      final g = pixels.getUint8(i + 1) - color.g * 255;
      final b = pixels.getUint8(i + 2) - color.b * 255;
      if (r * r + g * g + b * b < 48 * 48) near++;
    }
    if (near < side * side * .3) return;
    _alike[(uri, color)] = true;
    notifyListeners();
  }

  void _changed() {
    if (!_disposed) notifyListeners();
  }

  @override
  void dispose() {
    _disposed = true;
    for (final cover in _covers.values) {
      cover.dispose();
    }
    _covers.clear();
    _waiting.clear();
    super.dispose();
  }
}

class _Cover {
  _Cover(this.uri, this.width, this.changed) {
    if (coverImageProvider(uri, cacheWidth: width) case final provider?) {
      _show(provider);
    } else if (CoverStore.fetches(uri)) {
      unawaited(_fetch());
    } else {
      _settle();
    }
  }

  final String uri;
  final int width;
  final VoidCallback changed;
  final settled = Completer<void>();

  void _settle() {
    if (!settled.isCompleted) settled.complete();
  }

  CoverPoster? _poster;
  ImageInfo? _info;
  ui.Image? _blurred;
  bool _disposed = false;

  ui.Image? get picture => _info?.image;

  /// A few pixels wide: drawn over a whole page it stays soft.
  ui.Image? get blurred {
    if (_blurred != null) return _blurred;
    final cover = picture;
    if (cover == null) return null;
    const side = 48.0;
    final recorder = ui.PictureRecorder();
    Canvas(recorder).drawImageRect(
      cover,
      Rect.fromLTWH(0, 0, cover.width.toDouble(), cover.height.toDouble()),
      const Rect.fromLTWH(-6, -6, side + 12, side + 12),
      Paint()
        ..filterQuality = FilterQuality.medium
        ..imageFilter = ui.ImageFilter.blur(
          sigmaX: 7,
          sigmaY: 7,
          tileMode: TileMode.clamp,
        ),
    );
    final drawn = recorder.endRecording();
    _blurred = drawn.toImageSync(side.toInt(), side.toInt());
    drawn.dispose();
    return _blurred;
  }

  Future<void> _fetch() async {
    try {
      final path = await CoverStore.instance.file(uri);
      if (path == null || _disposed) return _settle();
      if (coverImageProvider(path, cacheWidth: width) case final provider?) {
        _show(provider, fetched: true);
      } else {
        _settle();
      }
    } on Object {
      _settle();
    }
  }

  // A looping cover must not repaint the stage between turns or while
  // hidden. Keep its poster and blur until a new file replaces it.
  void _show(ImageProvider<Object> provider, {bool fetched = false}) {
    final poster = _poster = CoverPoster(
      provider,
      onImage: (info, atOnce) {
        _info?.dispose();
        _blurred?.dispose();
        _blurred = null;
        _info = info;
        _settle();
        // A memory hit during paint is drawn by the caller. After a fetch
        // even a cached image arrives too late for that paint.
        if (!atOnce || fetched) changed();
      },
      onError: _settle,
    );
    poster.listen();
  }

  void dispose() {
    _disposed = true;
    _settle();
    _poster?.dispose();
    _info?.dispose();
    _info = null;
    _blurred?.dispose();
    _blurred = null;
  }
}
