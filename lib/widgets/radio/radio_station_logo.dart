import 'dart:async';
import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/foundation.dart';
import 'package:material_color_utilities/hct/hct.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mornye/providers/radio_provider.dart';
import 'package:mornye/theme/app_motion.dart';
import 'package:mornye/theme/app_tokens.dart';
import 'package:mornye/widgets/cached_cover_image.dart';

/// How a station's icon sits on its tile.
@immutable
class RadioLogoLook {
  const RadioLogoLook({
    required this.fill,
    required this.side,
    this.floats = false,
  });

  /// The tile behind the icon: the icon's own background where it has one.
  final Color fill;

  /// The icon's longer side in pixels, at most [RadioLogos.sampleSide].
  final int side;

  /// The icon has no background, so it keeps clear of the tile's edges.
  final bool floats;

  /// Whether the icon is too small to be drawn [pixels] wide: it would be a
  /// blur, so the station's name takes its place.
  bool tooSmallFor(double pixels) =>
      side < math.min(RadioLogos.sampleSide, pixels / 3.5);
}

/// The look of a station icon from its straight RGBA pixels, [width] by
/// [height]. Null when nothing in it is opaque.
RadioLogoLook? radioLogoLookOf(Uint8List pixels, int width, int height) {
  if (width < 1 || height < 1 || pixels.length < width * height * 4) {
    return null;
  }
  final side = math.max(width, height);
  final stride = width * 4;

  // Sample a pixel in from the edge, past its softened outline. A corner
  // counts on both edges, just as it does in the ring length.
  final inset = math.min(width, height) > 8 ? 1 : 0;
  final ring = 2 * (width + height - 4 * inset);
  final solid = _PixelAverage();
  void sample(int at) {
    if (pixels[at + 3] > 230) solid.add(pixels, at);
  }

  for (var x = inset; x < width - inset; x++) {
    sample(inset * stride + x * 4);
    sample((height - 1 - inset) * stride + x * 4);
  }
  for (var y = inset; y < height - inset; y++) {
    sample(y * stride + inset * 4);
    sample(y * stride + (width - 1 - inset) * 4);
  }
  if (solid.count >= ring * 0.95) {
    return RadioLogoLook(fill: solid.color, side: side);
  }

  // Without a background the tile must part from the icon's outline.
  final outline = _PixelAverage();
  final body = _PixelAverage();
  for (var y = 0; y < height; y++) {
    for (var x = 0; x < width; x++) {
      final at = y * stride + x * 4;
      final alpha = at + 3;
      if (pixels[alpha] <= 200) continue;
      body.add(pixels, at);
      final edge =
          x == 0 ||
          y == 0 ||
          x == width - 1 ||
          y == height - 1 ||
          pixels[alpha - 4] <= 200 ||
          pixels[alpha + 4] <= 200 ||
          pixels[alpha - stride] <= 200 ||
          pixels[alpha + stride] <= 200;
      if (edge) outline.add(pixels, at);
    }
  }
  if (body.count == 0) return null;
  final dark = outline.color.computeLuminance() < 0.2;
  final hue = Hct.fromInt(body.color.toARGB32());
  final fill = dark
      ? Hct.from(hue.hue, math.min(hue.chroma, 6), 95)
      : Hct.from(hue.hue, math.min(hue.chroma, 24), 20);
  return RadioLogoLook(fill: Color(fill.toInt()), side: side, floats: true);
}

// Sum as the scan passes, without keeping an index for each opaque pixel.
class _PixelAverage {
  int count = 0;
  int red = 0;
  int green = 0;
  int blue = 0;

  void add(Uint8List pixels, int index) {
    count++;
    red += pixels[index];
    green += pixels[index + 1];
    blue += pixels[index + 2];
  }

  Color get color => Color.fromARGB(
    255,
    (red / count).round(),
    (green / count).round(),
    (blue / count).round(),
  );
}

/// Reads and keeps the [RadioLogoLook] of station icons by address.
abstract final class RadioLogos {
  /// Icons are read at this size, enough to tell a sharp one from a small.
  static const int sampleSide = 128;

  static const _maxLooks = 512;
  static final _looks = <String, RadioLogoLook>{};
  static final _pending = <String, Future<RadioLogoLook?>>{};

  @visibleForTesting
  static void debugSetLook(String url, RadioLogoLook look) =>
      _looks[url] = look;

  @visibleForTesting
  static void debugClear() => _looks.clear();

  static RadioLogoLook? peek(String url) => _looks[url];

  /// Null when the icon cannot be loaded. That is not kept, so the station
  /// is asked again the next time it is shown.
  static Future<RadioLogoLook?> resolve(String url) => _pending.putIfAbsent(
    url,
    // A block, not an arrow: remove returns this very future, and
    // whenComplete would wait for it forever.
    () => _read(url).whenComplete(() {
      _pending.remove(url);
    }),
  );

  static Future<RadioLogoLook?> _read(String url) async {
    final known = _looks[url];
    if (known != null) return known;
    final image = await _load(
      ResizeImage(
        cachedCoverImageProvider(url, width: sampleSide),
        width: sampleSide,
        height: sampleSide,
        policy: ResizeImagePolicy.fit,
      ),
    );
    if (image == null) return null;
    try {
      final data = await image.toByteData(
        format: ui.ImageByteFormat.rawStraightRgba,
      );
      if (data == null) return null;
      final look = radioLogoLookOf(
        data.buffer.asUint8List(data.offsetInBytes, data.lengthInBytes),
        image.width,
        image.height,
      );
      if (look == null) return null;
      _looks[url] = look;
      if (_looks.length > _maxLooks) _looks.remove(_looks.keys.first);
      return look;
    } catch (_) {
      // A hidden surface cannot be read back; the next showing tries again.
      return null;
    } finally {
      image.dispose();
    }
  }

  static Future<ui.Image?> _load(ImageProvider provider) {
    final result = Completer<ui.Image?>();
    final stream = provider.resolve(ImageConfiguration.empty);
    late final ImageStreamListener listener;
    listener = ImageStreamListener(
      (info, _) {
        stream.removeListener(listener);
        if (!result.isCompleted) result.complete(info.image.clone());
        info.dispose();
      },
      onError: (_, _) {
        stream.removeListener(listener);
        if (!result.isCompleted) result.complete(null);
      },
    );
    stream.addListener(listener);
    return result.future;
  }
}

/// The words of [name] that tell a station from another, for a tile without
/// an icon: "Radio Paradise Main Mix (EU) 320k AAC" gives Paradise, Main.
/// The words of its [place] go too, unless nothing else is left.
List<String> radioStationMark(String name, {String place = '', int words = 2}) {
  final places = place.toLowerCase().split(_placeBreak).toSet();
  final plain = name.replaceAll(_brackets, ' ');
  final all = [
    for (final word in plain.split(_wordBreak))
      if (_letterOrNumber.hasMatch(word)) word,
  ];
  final telling = [
    for (final word in all)
      if (!_plainWord.hasMatch(word) && !places.contains(word.toLowerCase()))
        word,
  ];
  final picked = (telling.isEmpty ? all : telling).take(words);
  return [for (final word in picked) _calmCase(word)];
}

final _placeBreak = RegExp(r'[\s,]+');
final _brackets = RegExp(r'[\(\[\{][^\)\]\}]*[\)\]\}]');
final _wordBreak = RegExp(r'[\s_|/,:~•·]+');
final _letterOrNumber = RegExp(r'[\p{L}\p{N}]', unicode: true);

/// Words any station may carry, frequencies and bit rates.
final _plainWord = RegExp(
  r'^(the|radio|fm|am|dab\+?|live|online|web|hd|hq|mp3|aac\+?|ogg'
  r'|\d+([.,]\d+)?(fm|k|kbps|mhz)?)$',
  caseSensitive: false,
);

/// A shouted word in title case, unless it is short enough to be initials.
String _calmCase(String word) {
  if (word.length <= 4 || word != word.toUpperCase()) return word;
  if (word == word.toLowerCase()) return word;
  return word[0] + word.substring(1).toLowerCase();
}

/// Calm fills for names in a picture's place, dark enough for white type.
const _markHues = [
  5.0,
  28.0,
  55.0,
  85.0,
  125.0,
  160.0,
  190.0,
  225.0,
  255.0,
  280.0,
  310.0,
  345.0,
];
final _markColors = [
  for (final hue in _markHues) Color(Hct.from(hue, 26, 33).toInt()),
];

/// The fill behind the name of a station or book without a picture, always
/// the same for one [id].
Color nameMarkColor(String id) {
  // Dart does not promise a string's hashCode across versions.
  var hash = 0x811c9dc5;
  for (final unit in id.codeUnits) {
    hash = ((hash ^ unit) * 0x01000193) & 0xffffffff;
  }
  hash ^= hash >> 15;
  return _markColors[(hash ^ (hash >> 7)) % _markColors.length];
}

/// A station's icon on a tile of the icon's own colour, or its name on a
/// colour when it has none, a tiny one or one that fails to load. Only https
/// icons are fetched: plain http is blocked by the platforms' transport
/// rules.
class RadioStationArtwork extends StatefulWidget {
  const RadioStationArtwork({
    super.key,
    required this.station,
    this.size,
    this.borderRadius,
  });

  final RadioStation station;
  final double? size;

  /// Defaults to the thumbnail corners of a row.
  final BorderRadius? borderRadius;

  @override
  State<RadioStationArtwork> createState() => _RadioStationArtworkState();
}

class _RadioStationArtworkState extends State<RadioStationArtwork> {
  /// How long a tile stays blank before the name stands in for its icon.
  static const _patience = Duration(milliseconds: 1200);

  RadioLogoLook? _look;

  /// Whether the tile was seen blank, so what fills it fades in.
  bool _late = false;

  /// No icon came, or none so far.
  bool _failed = false;
  Timer? _waiting;

  /// The icon's address, or null when it has none the app may fetch.
  String? _url;

  @override
  void initState() {
    super.initState();
    _read();
  }

  @override
  void didUpdateWidget(RadioStationArtwork oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.station.artUrl != widget.station.artUrl) _read();
  }

  @override
  void dispose() {
    _waiting?.cancel();
    super.dispose();
  }

  void _read() {
    final art = Uri.tryParse(widget.station.artUrl);
    final url = _url =
        art != null && art.scheme == 'https' && art.host.isNotEmpty
        ? widget.station.artUrl
        : null;
    _waiting?.cancel();
    _failed = false;
    _look = url == null ? null : RadioLogos.peek(url);
    _late = url != null && _look == null;
    if (url == null || _look != null) return;
    _waiting = Timer(_patience, () => setState(() => _failed = true));
    unawaited(
      RadioLogos.resolve(url).then((look) {
        if (!mounted || _url != url) return;
        _waiting?.cancel();
        setState(() {
          _look = look;
          _failed = look == null;
        });
      }),
    );
  }

  @override
  Widget build(BuildContext context) {
    final tokens = context.tokens;
    final dimension = widget.size ?? tokens.coverList;
    final look = _look;
    final url = _url;
    final mark = _StationMark(station: widget.station, size: dimension);
    final Widget child;
    if (url == null ||
        _failed ||
        (look?.tooSmallFor(
              dimension * MediaQuery.devicePixelRatioOf(context),
            ) ??
            false)) {
      child = mark;
    } else if (look == null) {
      child = ColoredBox(
        color: Theme.of(context).colorScheme.surfaceContainerHighest,
      );
    } else {
      final inset = look.floats ? dimension * 0.11 : 0.0;
      child = ColoredBox(
        color: look.fill,
        child: Padding(
          padding: EdgeInsets.all(inset),
          // Station icons are logos of any shape; none is cropped. The tile
          // gives the size, so a resize does not decode at every width.
          child: CachedCoverImage(
            imageUrl: url,
            fit: BoxFit.contain,
            placeholder: (_, _) => ColoredBox(color: look.fill),
            errorWidget: (_, _, _) => mark,
          ),
        ),
      );
    }
    final fade = AppMotion.effectsFast(
      context,
      const AppMotionSpec(Duration(milliseconds: 150), Curves.easeOut),
    );
    final radius = widget.borderRadius ?? tokens.borderRadiusThumb;
    final tile = ClipRRect(
      borderRadius: radius,
      child: SizedBox.square(
        dimension: dimension,
        child: !_late
            ? child
            // The blank tile stays whole under what fills it.
            : AnimatedSwitcher(
                duration: fade.duration,
                switchInCurve: fade.curve,
                switchOutCurve: const Threshold(0),
                layoutBuilder: (current, previous) => Stack(
                  fit: StackFit.expand,
                  children: [...previous, ?current],
                ),
                child: KeyedSubtree(
                  key: ValueKey(look != null || _failed),
                  child: child,
                ),
              ),
      ),
    );
    if (look == null || child == mark) return tile;
    final colors = Theme.of(context).colorScheme;
    if (!_blends(look.fill, colors.surface)) return tile;
    // A white icon on a white page, or a black one on black, needs an edge.
    return DecoratedBox(
      position: DecorationPosition.foreground,
      decoration: BoxDecoration(
        borderRadius: radius,
        border: Border.all(color: colors.onSurface.withValues(alpha: 0.12)),
      ),
      child: tile,
    );
  }

  static bool _blends(Color fill, Color page) {
    final a = fill.computeLuminance() + 0.05;
    final b = page.computeLuminance() + 0.05;
    return math.max(a, b) / math.min(a, b) < 1.15;
  }
}

/// A station's name as its picture.
class _StationMark extends StatelessWidget {
  const _StationMark({required this.station, required this.size});

  final RadioStation station;
  final double size;

  /// Under this a tile has room for one line.
  static const _twoLines = 88.0;

  @override
  Widget build(BuildContext context) {
    final words = radioStationMark(
      station.name,
      place: '${station.country} ${station.region}',
    );
    final small = size < _twoLines;
    // A long word would shrink out of sight on a row's tile, so its initials
    // stand for it there.
    final lines = !small
        ? words
        : words.isNotEmpty && words.first.length > 8
        ? [
            [
              for (final word in words) word.substring(0, 1),
            ].join().toUpperCase(),
          ]
        : words.take(1).toList();
    return ColoredBox(
      color: nameMarkColor(station.id),
      child: Padding(
        padding: EdgeInsets.all(size * 0.1),
        child: Center(
          child: FittedBox(
            fit: BoxFit.scaleDown,
            child: ExcludeSemantics(
              child: Text(
                lines.join('\n'),
                textAlign: TextAlign.center,
                textScaler: TextScaler.noScaling,
                style: Theme.of(context).textTheme.titleLarge?.copyWith(
                  color: Colors.white,
                  fontSize: size * (lines.length > 1 ? 0.24 : 0.32),
                  height: 1.05,
                  fontWeight: FontWeight.w800,
                  letterSpacing: -0.02 * size * 0.3,
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
