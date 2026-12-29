import 'dart:ui' as ui;

import 'package:material_ui/material_ui.dart';
import 'package:mornye/screens/settings/places/pictures/picture_look.dart';
import 'package:mornye/theme/app_theme.dart';
import 'package:mornye/theme/material_symbols.dart';
import 'package:mornye/utils/raster_snapshots.dart';

/// Words and glyphs laid out once and drawn in any size.
///
/// Everything is laid out [_size] tall and scaled by the canvas, so a word
/// that grows or moves with a spring needs no new layout.
class PictureType {
  static const _size = 40.0;
  static const _most = 420;
  // Measure unpainted words with the same ink as the moving mask.
  static const _maskInk = Color(0xFFFFFFFF);

  final _painters = <Object, TextPainter>{};
  final _widths = <(String, int), double>{};
  PictureWordAtlas? _atlas;
  String? _family;
  TextDirection _direction = TextDirection.ltr;

  @visibleForTesting
  int get cachedParagraphs => _painters.length;

  /// Forgets what was laid out in another font.
  void dress(PictureLook look) {
    if (look.fontFamily == _family && look.textDirection == _direction) return;
    _family = look.fontFamily;
    _direction = look.textDirection;
    clear();
  }

  TextPainter _kept(Object key, TextPainter Function() create) {
    final known = _painters.remove(key);
    if (known != null) return _painters[key] = known;
    if (_painters.length >= _most) {
      _painters.remove(_painters.keys.first)!.dispose();
    }
    return _painters[key] = create();
  }

  // The tile blends colours at floating-point precision. Reuse a paragraph
  // while its actual text colour (eight bits per channel) stays the same.
  TextPainter _word(String text, int weight, Color color, double maxWidth) =>
      _kept((text, weight, color.toARGB32(), maxWidth), () {
        return TextPainter(
          text: TextSpan(
            text: text,
            style: TextStyle(
              fontFamily: _family,
              fontSize: _size,
              fontWeight: FontWeight(weight),
              fontVariations: _family == AppTheme.bundledFontFamily
                  ? const [ui.FontVariation('ROND', AppTheme.brandRoundness)]
                  : null,
              letterSpacing: _size * -.012,
              color: color,
            ),
          ),
          textDirection: _direction,
          textScaler: TextScaler.noScaling,
          maxLines: 1,
          ellipsis: maxWidth.isFinite ? '\u2026' : null,
        )..layout(maxWidth: maxWidth);
      });

  Map<(String, int), double> get _measured {
    if (_widths.length > 600) _widths.clear();
    return _widths;
  }

  /// The width of [text] at [size].
  double widthOf(String text, double size, int weight) {
    final width = _measured[(text, weight)] ??= _word(
      text,
      weight,
      _maskInk,
      double.infinity,
    ).width;
    return width * size / _size;
  }

  /// Starts a frame of moving words. Keep only one small, fixed vocabulary
  /// per Settings view. If a font does not fit, keep drawing paragraphs.
  PictureWordAtlas? movingWords(List<String> lines, int weight) {
    if (!RasterSnapshots.ready) return null;
    if (_atlas?.lines != lines || _atlas?.weight != weight) {
      _atlas?._image?.dispose();
      _atlas = PictureWordAtlas._(this, lines, weight);
    }
    final atlas = _atlas!;
    if (atlas._image == null) return null;
    atlas._reset();
    return atlas;
  }

  /// Draws [text] on the baseline at [y]. [x] is its start, or its middle
  /// with [centered]. Gives back its width.
  double paint(
    Canvas canvas,
    String text,
    double x,
    double y,
    double size,
    int weight,
    Color color, {
    bool centered = false,
    double maxWidth = double.infinity,
  }) {
    if (text.isEmpty || size < 1 || maxWidth <= 0 || color.a <= 0) return 0;
    final scale = size / _size;
    // A label that fits can measure and paint the same paragraph. When a
    // known label is clipped, only lay out the truncated version.
    late final natural = _word(text, weight, color, double.infinity);
    final unscaled = _measured[(text, weight)] ??= natural.width;
    // In steps, so a box that grows does not lay out its text every frame.
    final painter = unscaled * size / _size <= maxWidth
        ? natural
        : _word(
            text,
            weight,
            color,
            (maxWidth / scale / 8).floorToDouble() * 8,
          );
    final width = painter.width * scale;
    canvas
      ..save()
      ..translate(centered ? x - width / 2 : x, y)
      ..scale(scale);
    painter.paint(
      canvas,
      Offset(
        0,
        -painter.computeDistanceToActualBaseline(TextBaseline.alphabetic),
      ),
    );
    canvas.restore();
    return width;
  }

  /// Draws [icon] around the origin of [canvas], [size] wide.
  void paintGlyph(Canvas canvas, IconData icon, double size, Color color) {
    if (size < .5 || color.a <= 0) return;
    final painter = _kept((icon, color.toARGB32()), () {
      final glyph = materialSymbolFor(icon)?.icon ?? icon;
      return TextPainter(
        text: TextSpan(
          text: String.fromCharCode(glyph.codePoint),
          style: TextStyle(
            fontFamily: glyph.fontFamily,
            package: glyph.fontPackage,
            fontSize: _size,
            fontVariations: const [ui.FontVariation('FILL', 1)],
            color: color,
            height: 1,
          ),
        ),
        textDirection: TextDirection.ltr,
        textScaler: TextScaler.noScaling,
      )..layout();
    });
    canvas
      ..save()
      ..scale(size / _size);
    painter.paint(canvas, Offset(-painter.width / 2, -painter.height / 2));
    canvas.restore();
  }

  void clear() {
    _widths.clear();
    _atlas?._image?.dispose();
    _atlas = null;
    for (final painter in _painters.values) {
      painter.dispose();
    }
    _painters.clear();
  }

  void dispose() => clear();
}

/// Rasterizing the same glyphs at dozens of fractional sizes stalls a
/// growing tile. Draw its words once in white, then position and tint each
/// independently. The masks are bounded to 4 MiB and never contain user text.
class PictureWordAtlas {
  PictureWordAtlas._(PictureType type, this.lines, this.weight) {
    final recorder = ui.PictureRecorder();
    final canvas = Canvas(recorder);
    var x = 0;
    var y = 0;
    var rowHeight = 0;
    var width = 0;
    for (final text in lines.expand((line) => line.split(' ')).toSet()) {
      final painter = type._word(
        text,
        weight,
        PictureType._maskInk,
        double.infinity,
      );
      final w = (painter.width * _zoom).ceil() + _pad * 2;
      final h = (painter.height * _zoom).ceil() + _pad * 2;
      if (x + w > _limit) {
        x = 0;
        y += rowHeight;
        rowHeight = 0;
      }
      if (w > _limit || y + h > _limit) {
        recorder.endRecording().dispose();
        return;
      }
      canvas
        ..save()
        ..translate((x + _pad).toDouble(), (y + _pad).toDouble())
        ..scale(_zoom);
      painter.paint(canvas, Offset.zero);
      canvas.restore();
      _words[text] = (
        rect: Rect.fromLTWH(
          x.toDouble(),
          y.toDouble(),
          w.toDouble(),
          h.toDouble(),
        ),
        base:
            _pad +
            painter.computeDistanceToActualBaseline(TextBaseline.alphabetic) *
                _zoom,
      );
      x += w;
      if (x > width) width = x;
      if (h > rowHeight) rowHeight = h;
    }
    final picture = recorder.endRecording();
    try {
      if (width > 0 && rowHeight > 0) {
        _image = picture.toImageSync(width, y + rowHeight);
      }
    } finally {
      picture.dispose();
    }
  }

  static const _limit = 1024;
  static const _zoom = 2.0;
  // Leave space for overhangs and the filter at the edge of each word.
  static const _pad = 7;
  final List<String> lines;
  final int weight;
  ui.Image? _image;
  final _words = <String, ({Rect rect, double base})>{};
  final _transforms = <ui.RSTransform>[];
  final _sources = <Rect>[];
  final _colors = <Color>[];
  final _paint = Paint()..filterQuality = FilterQuality.low;

  void _reset() {
    _sources.clear();
    _transforms.clear();
    _colors.clear();
  }

  void add(String text, double x, double y, double size, Color ink) {
    if (ink.a <= 0) return;
    final word = _words[text]!;
    final scale = size / (PictureType._size * _zoom);
    _transforms.add(
      ui.RSTransform(scale, 0, x - _pad * scale, y - word.base * scale),
    );
    _sources.add(word.rect);
    _colors.add(ink);
  }

  void paint(Canvas canvas) {
    if (_sources.isEmpty) return;
    canvas.drawAtlas(
      _image!,
      _transforms,
      _sources,
      _colors,
      BlendMode.modulate,
      null,
      _paint,
    );
  }
}
