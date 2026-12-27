import 'dart:async';
import 'dart:io';
import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/foundation.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';
import 'package:material_color_utilities/hct/hct.dart';
import 'package:material_color_utilities/quantize/quantizer_celebi.dart';
import 'package:mornye/services/platform_bridge.dart';
import 'package:mornye/theme/mornye_theme.dart';
import 'package:mornye/utils/raster_snapshots.dart';
import 'package:mornye/widgets/cached_cover_image.dart';

Future<List<List<int>>> _quantizePaletteInIsolate(Uint8List bytes) async {
  final result = await QuantizerCelebi().quantize(
    bytes.buffer.asUint32List(bytes.offsetInBytes, bytes.lengthInBytes ~/ 4),
    128,
  );
  return [
    for (final entry in result.colorToCount.entries) [entry.key, entry.value],
  ];
}

/// A cover's palette seed from the native worker's ABGR colour counts.
///
/// Material's Score with one change: a colour too gray to be chosen does
/// not vote for a hue either. Gray's nominal hue is near 209, so a black
/// and white photograph gave its whole weight to any small bluish detail.
int paletteSeedFromColorCounts(List<List<int>> colors) {
  const cutoffChroma = 5.0;
  const targetChroma = 48.0;
  final candidates = <Hct>[];
  final huePopulation = List<int>.filled(360, 0);
  var total = 0;
  for (final pair in colors) {
    final abgr = pair[0];
    final hct = Hct.fromInt(
      (abgr & 0xff00ff00) | ((abgr & 255) << 16) | ((abgr >> 16) & 255),
    );
    total += pair[1];
    if (hct.chroma < cutoffChroma) continue;
    candidates.add(hct);
    huePopulation[hct.hue.floor() % 360] += pair[1];
  }
  // A hue's share counts its neighbours within 15 degrees, as Score does.
  final share = List<double>.filled(360, 0);
  for (var hue = 0; hue < 360; hue++) {
    if (huePopulation[hue] == 0) continue;
    final proportion = huePopulation[hue] / total;
    for (var i = hue - 14; i < hue + 16; i++) {
      share[i % 360] += proportion;
    }
  }
  Hct? seed;
  var best = double.negativeInfinity;
  for (final hct in candidates) {
    final proportion = share[hct.hue.round() % 360];
    if (proportion <= 0.01) continue;
    final chroma = hct.chroma - targetChroma;
    final score = proportion * 70 + chroma * (chroma < 0 ? 0.1 : 0.3);
    if (score > best) {
      best = score;
      seed = hct;
    }
  }
  // Without a candidate, Material's fallback blue, as Score returns.
  return seed?.toInt() ?? 0xff4285F4;
}

/// The palette seed, [coverSourceColor] and schemes of one cover sample, in a
/// single background job: a scheme takes milliseconds, and it often arrives
/// while a page is moving. Without native [colors] the quantizer runs here.
Future<(int, Color?, _CoverSchemes)> _readPalette(
  (List<List<int>>?, Uint8List?, Uint8List?, Brightness) sample,
) async {
  final (colors, premultiplied, straight, brightness) = sample;
  final seed = paletteSeedFromColorCounts(
    colors ?? await _quantizePaletteInIsolate(premultiplied!),
  );
  final source = _sourceColorOf(straight);
  return (seed, source, _schemesOf(seed, source, brightness));
}

/// A cover's tonal scheme, and the neutral one of a near-grayscale cover.
typedef _CoverSchemes = (ColorScheme tonal, ColorScheme? neutral);

_CoverSchemes _schemesOf(int seed, Color? source, Brightness brightness) => (
  ColorScheme.fromSeed(seedColor: Color(seed), brightness: brightness),
  source != null && isNearGrayscaleCover(source)
      ? ColorScheme.fromSeed(
          seedColor: source,
          brightness: brightness,
          dynamicSchemeVariant: DynamicSchemeVariant.monochrome,
        )
      : null,
);

Color? _sourceColorOf(Uint8List? straight) =>
    straight == null ? null : coverSourceColor(ByteData.sublistView(straight));

/// Whether a cover whose [coverSourceColor] is [source] reads as black and
/// white: its HCT chroma is at most 12. The seed would still give it a hue,
/// a small detail's or Material's blue fallback, which tints the whole scheme.
bool isNearGrayscaleCover(Color source) =>
    Hct.fromInt(source.toARGB32()).chroma <= 12;

extension CoverSchemeTones on ColorScheme {
  /// Whether the primary container is light in the dark or dark in the light,
  /// as in a gray cover's scheme. It and its text colour then go with each
  /// other, but not with the page around them.
  bool get turnsContainer =>
      (primaryContainer.computeLuminance() > .4) ==
      (brightness == Brightness.dark);
}

/// Colour scheme derived from cover art, used to theme detail-screen headers
/// and the Material player surfaces (`PlayerArtworkTheme`).
///
/// The generated scheme follows app brightness and supplies contrasting
/// on-colours for the artwork-derived surface.
class CoverPalette {
  const CoverPalette._();

  /// Quantizing an image is not cheap, so results are memoized per
  /// URL+brightness. Bounded because a long library-browsing session would
  /// otherwise keep every visited album's scheme alive.
  static final Map<String, ColorScheme> _cache = <String, ColorScheme>{};
  static final Map<String, Color> _sourceColors = {};
  static final Map<String, Future<ColorScheme?>> _pending = {};
  static final Map<String, String> _sourceKeys = {};
  static final List<String> _cacheOrder = <String>[];
  static const int _maxEntries = 32;

  /// A colour is a few bytes, so far more of them are kept than schemes: a
  /// page opened again on a cover seen this session has its colour at once.
  static const int _maxColours = 512;

  /// The palette seed by versioned source, which brings a dropped scheme back.
  static final Map<String, int> _seeds = {};

  /// [sourceColor] by versioned source, from either resolver. A null value
  /// marks a decoded cover without opaque pixels or a failed pixel readback.
  static final Map<String, Color?> _coverColors = {};
  static final Map<String, String> _coverVersions = {};
  static final Map<String, Future<Color?>> _pendingCoverColors = {};

  /// The neutral scheme of a near-grayscale cover, keyed by its cached tonal
  /// scheme so both leave the cache together.
  static final Expando<ColorScheme> _neutralSchemes = Expando();

  /// Every form of one cover, such as a path and its `file://` URI, shares
  /// the entries of its [coverImageSource].
  static String _source(String source) => coverImageSource(source) ?? source;

  /// Includes the local file version so replacing artwork at the same path
  /// cannot reuse a palette derived from the previous image.
  static Future<String> cacheKeyFor(
    String source,
    Brightness brightness,
  ) async => '${await _versionedSource(_source(source))}|${brightness.name}';

  static Future<String> _versionedSource(String source) async {
    if (!isHttpCoverUrl(source)) {
      try {
        final stat = await File(source).stat();
        if (stat.type != FileSystemEntityType.notFound) {
          return '$source|${stat.modified.microsecondsSinceEpoch}|${stat.size}';
        }
      } catch (_) {
        // Resolution below will return null for inaccessible local files.
      }
    }
    return source;
  }

  /// Cached scheme for [source], or null when it has not been resolved yet.
  ///
  /// With [neutralGrayscale], a near-grayscale cover ([isNearGrayscaleCover])
  /// gets a monochrome scheme instead of a tinted one. Material surfaces opt
  /// in; Mornye derives its own neutral shading from [sourceColor].
  static ColorScheme? peek(
    String source,
    Brightness brightness, {
    bool neutralGrayscale = false,
  }) {
    final scheme = _kept(_source(source), brightness);
    return neutralGrayscale ? _neutralFor(scheme) : scheme;
  }

  /// The scheme of the last known version of [source], made again from its
  /// seed when newer covers took its place.
  static ColorScheme? _kept(String source, Brightness brightness) {
    final key = _sourceKeys['$source|${brightness.name}'];
    if (key == null) return null;
    final version = key.substring(0, key.lastIndexOf('|'));
    final seed = _seeds[version];
    // A gray cover needs its colour as well for its neutral scheme.
    return _cache[key] ??
        (seed == null || !_coverColors.containsKey(version)
            ? null
            : _keepSchemes(
                version,
                brightness,
                _schemesOf(seed, _coverColors[version], brightness),
              ));
  }

  static ColorScheme? _neutralFor(ColorScheme? scheme) =>
      scheme == null ? null : _neutralSchemes[scheme] ?? scheme;

  /// Average cover colour before Material's accent selection or tonal mapping.
  /// Near-monochrome covers stay neutral instead of acquiring a seed hue.
  static Color? sourceColor(String source, Brightness brightness) =>
      _sourceColors[_sourceKeys['${_source(source)}|${brightness.name}']];

  /// [sourceColor] of the last resolved version of [source], from either
  /// [resolve] or [resolveSourceColor], whatever the brightness.
  static Color? peekSourceColor(String source) =>
      _coverColors[_coverVersions[_source(source)]];

  /// Resolves the scheme for [source], a cover string in any form
  /// [coverImageSource] reads. Returns null when the image cannot be
  /// decoded. [neutralGrayscale] works as in [peek] and shares the same
  /// palette job.
  static Future<ColorScheme?> resolve(
    String source,
    Brightness brightness, {
    bool neutralGrayscale = false,
  }) {
    final scheme = _resolveTonal(_source(source), brightness);
    return neutralGrayscale ? scheme.then(_neutralFor) : scheme;
  }

  static Future<ColorScheme?> _resolveTonal(
    String source,
    Brightness brightness,
  ) {
    final sourceKey = '$source|${brightness.name}';
    return _pending.putIfAbsent(
      sourceKey,
      () =>
          (() async {
            final version = await _versionedSource(source);
            final key = '$version|${brightness.name}';
            final previous = _sourceKeys.remove(sourceKey);
            final replaced = previous != null && previous != key;
            if (!_seeds.containsKey(version) || replaced) {
              await _evictSample(source, replaced: replaced);
            }
            _sourceKeys[sourceKey] = key;
            while (_sourceKeys.length > _maxColours) {
              _sourceKeys.remove(_sourceKeys.keys.first);
            }
            _trackVersion(source, version);
            return _kept(source, brightness) ??
                await _resolve(source, brightness, version);
          })().whenComplete(() {
            _pending.remove(sourceKey);
          }),
    );
  }

  /// Resolves only [sourceColor], without generating a colour scheme, for
  /// surfaces that shade themselves from the cover. Shares the decoded sample
  /// and the colour cache with [resolve].
  static Future<Color?> resolveSourceColor(String source) =>
      _resolveSourceColor(_source(source));

  static Future<Color?> _resolveSourceColor(String source) =>
      _pendingCoverColors.putIfAbsent(
        source,
        () =>
            (() async {
              final version = await _versionedSource(source);
              final previous = _trackVersion(source, version);
              if (_coverColors.containsKey(version)) {
                return _coverColors[version];
              }
              await _evictSample(
                source,
                replaced: previous != null && previous != version,
              );
              final sample = await _coverSample(source);
              // Not stored: a cover that could not be read is read again.
              if (sample == null) return null;
              try {
                final (_, straight) = await _readSample(
                  sample,
                  premultiplied: false,
                );
                return _storeSourceColor(version, _sourceColorOf(straight));
              } catch (_) {
                return null;
              }
            })().whenComplete(() {
              _pendingCoverColors.remove(source);
            }),
      );

  /// Records [version] as the current one of [source] and returns the
  /// previous one.
  static String? _trackVersion(String source, String version) {
    final previous = _coverVersions.remove(source);
    _coverVersions[source] = version;
    if (_coverVersions.length > _maxColours) {
      _coverVersions.remove(_coverVersions.keys.first);
    }
    return previous;
  }

  static Color? _storeSourceColor(String version, Color? color) {
    _coverColors[version] = color;
    if (_coverColors.length > _maxColours) {
      _coverColors.remove(_coverColors.keys.first);
    }
    return color;
  }

  /// FileImage keys contain the path, not its modification time. A new palette
  /// key also needs a fresh decode after an in-place cover edit.
  static Future<void> _evictSample(
    String source, {
    required bool replaced,
  }) async {
    if (isHttpCoverUrl(source)) return;
    if (replaced) await _evictDecodedImage(FileImage(File(source)));
    await _evictDecodedImage(_sample(FileImage(File(source))));
  }

  static Future<void> _evictDecodedImage(ImageProvider provider) async {
    final key = await provider.obtainKey(ImageConfiguration.empty);
    // A first palette request can overlap the header's initial precache. Do
    // not cancel that pending decode while removing an older retained bitmap.
    if (!PaintingBinding.instance.imageCache.statusForKey(key).pending) {
      await provider.evict();
    }
  }

  static Future<ColorScheme?> _resolve(
    String source,
    Brightness brightness,
    String version,
  ) async {
    final sample = await _coverSample(source);
    if (sample == null) return null;

    try {
      final (premultiplied, straight) = await _readSample(
        sample,
        premultiplied: true,
      );
      List<List<int>>? colors;
      try {
        final response = await PlatformBridge.runNativeDataJob({
          'operation': 'palette',
        }, bytes: premultiplied);
        colors = [
          for (final pair in response['colors'] as List)
            [for (final value in pair as List) (value as num).toInt()],
        ];
      } on MissingPluginException {
        // Desktop tests and unsupported hosts retain exact Material output,
        // with the same expensive quantizer moved off the UI isolate.
      }
      final (seed, sourceColor, schemes) = await compute(_readPalette, (
        colors,
        colors == null ? premultiplied : null,
        straight,
        brightness,
      ));
      _storeSourceColor(version, sourceColor);
      _seeds[version] = seed;
      if (_seeds.length > _maxColours) {
        _seeds.remove(_seeds.keys.first);
      }
      return _keepSchemes(version, brightness, schemes);
    } catch (_) {
      // Unreachable URL, unsupported format, decode failure: callers fall back
      // to the app scheme.
      return null;
    }
  }

  static ColorScheme _keepSchemes(
    String version,
    Brightness brightness,
    _CoverSchemes schemes,
  ) {
    final (scheme, neutral) = schemes;
    final key = '$version|${brightness.name}';
    final sourceColor = _coverColors[version];
    if (sourceColor != null) {
      _sourceColors[key] = sourceColor;
    }
    if (neutral != null) _neutralSchemes[scheme] = neutral;
    _cache[key] = scheme;
    _cacheOrder.add(key);
    while (_cacheOrder.length > _maxEntries) {
      final oldest = _cacheOrder.removeAt(0);
      _cache.remove(oldest);
      _sourceColors.remove(oldest);
    }
    return scheme;
  }

  static const _sampleSide = 112;

  /// Both resolvers share this bounded decode through Flutter's image cache.
  static ImageProvider _sample(ImageProvider provider) => ResizeImage(
    provider,
    width: _sampleSide,
    height: _sampleSide,
    policy: ResizeImagePolicy.fit,
  );

  static Future<ImageProvider?> _coverSample(String source) async {
    if (isHttpCoverUrl(source)) {
      return _sample(cachedCoverImageProvider(source, width: _sampleSide));
    }
    final file = File(source);
    return await file.exists() ? _sample(FileImage(file)) : null;
  }

  /// Decodes [sample] and reads back its straight RGBA pixels, or null when
  /// that readback fails, and with [premultiplied] also Flutter's
  /// image-to-palette canvas for the quantizer.
  static Future<(Uint8List?, Uint8List?)> _readSample(
    ImageProvider sample, {
    required bool premultiplied,
  }) {
    final result = Completer<(Uint8List?, Uint8List?)>();
    // A decode can finish after Android has hidden the surface. Release the
    // image and resolve it again on return, without caching a failed colour.
    bool deferIfHidden() {
      if (RasterSnapshots.ready) return false;
      void resume() {
        if (!RasterSnapshots.ready) return;
        RasterSnapshots.readiness.removeListener(resume);
        result.complete(_readSample(sample, premultiplied: premultiplied));
      }

      RasterSnapshots.readiness.addListener(resume);
      return true;
    }

    if (deferIfHidden()) return result.future;
    final stream = sample.resolve(
      const ImageConfiguration(size: Size(112, 112)),
    );
    late ImageStreamListener listener;
    late Timer loadFailureTimeout;
    listener = ImageStreamListener(
      (info, _) async {
        loadFailureTimeout.cancel();
        stream.removeListener(listener);
        try {
          if (deferIfHidden()) return;
          final source = info.image;
          Uint8List? straight;
          try {
            final data = await source.toByteData(
              format: ui.ImageByteFormat.rawStraightRgba,
            );
            straight = data?.buffer.asUint8List(
              data.offsetInBytes,
              data.lengthInBytes,
            );
          } catch (_) {
            // The scheme does not depend on the source colour.
          }
          if (straight == null && deferIfHidden()) return;
          if (!premultiplied) {
            result.complete((null, straight));
            return;
          }
          if (straight != null) {
            // Premultiplied from the one straight readback, avoiding a second
            // GPU sync; an opaque cover's buffer is the same either way.
            var hasTransparency = false;
            for (var i = 3; i < straight.length; i += 4) {
              if (straight[i] != 255) {
                hasTransparency = true;
                break;
              }
            }
            if (!hasTransparency) {
              result.complete((straight, straight));
              return;
            }
            final premul = Uint8List(straight.length);
            for (var i = 0; i + 3 < straight.length; i += 4) {
              final a = straight[i + 3];
              if (a == 255) {
                premul[i] = straight[i];
                premul[i + 1] = straight[i + 1];
                premul[i + 2] = straight[i + 2];
                premul[i + 3] = 255;
              } else if (a > 0) {
                premul[i] = (straight[i] * a + 127) ~/ 255;
                premul[i + 1] = (straight[i + 1] * a + 127) ~/ 255;
                premul[i + 2] = (straight[i + 2] * a + 127) ~/ 255;
                premul[i + 3] = a;
              }
            }
            result.complete((premul, straight));
            return;
          }
          // Fallback only if straight readback failed on the host renderer.
          final data = await source.toByteData();
          if (data == null) throw StateError('Palette readback failed');
          result.complete((
            data.buffer.asUint8List(data.offsetInBytes, data.lengthInBytes),
            straight,
          ));
        } catch (error, stack) {
          result.completeError(error, stack);
        } finally {
          info.dispose();
        }
      },
      onError: (Object error, StackTrace? stack) {
        loadFailureTimeout.cancel();
        stream.removeListener(listener);
        result.completeError(error, stack);
      },
    );
    loadFailureTimeout = Timer(const Duration(seconds: 5), () {
      stream.removeListener(listener);
      result.completeError(TimeoutException('Palette image loading timed out'));
    });
    stream.addListener(listener);
    return result.future;
  }
}

/// The colour a cover reads as, from straight RGBA pixels.
///
/// A plain average turns a dark cover with one clear colour into gray: black
/// pixels outweigh a pale avocado strip covering a third of the art. When at
/// least [minimumCoverage] of the pixels share a visible hue, that hue's
/// average wins, weighted by colourfulness. Otherwise the average is used,
/// and near-monochrome art stays neutral instead of acquiring a seed hue.
@visibleForTesting
Color? coverSourceColor(ByteData data, {double minimumCoverage = 0.12}) {
  const bins = 24;
  final binWeight = List<double>.filled(bins, 0);
  final binRed = List<double>.filled(bins, 0);
  final binGreen = List<double>.filled(bins, 0);
  final binBlue = List<double>.filled(bins, 0);
  var red = 0.0;
  var green = 0.0;
  var blue = 0.0;
  var weight = 0.0;
  var chromatic = 0.0;
  for (var index = 0; index + 3 < data.lengthInBytes; index += 4) {
    final alpha = data.getUint8(index + 3) / 255;
    if (alpha == 0) continue;
    final r = data.getUint8(index);
    final g = data.getUint8(index + 1);
    final b = data.getUint8(index + 2);
    red += r * alpha;
    green += g * alpha;
    blue += b * alpha;
    weight += alpha;
    final high = math.max(r, math.max(g, b));
    final low = math.min(r, math.min(g, b));
    final chroma = high - low;
    // Dark pixels have unstable hues, as in the navy-black case below.
    if (chroma < 20 || high < 48) continue;
    chromatic += alpha;
    final double hue;
    if (high == r) {
      hue = 60.0 * (((g - b) / chroma) % 6);
    } else if (high == g) {
      hue = 60.0 * ((b - r) / chroma + 2);
    } else {
      hue = 60.0 * ((r - g) / chroma + 4);
    }
    final normalizedHue = hue < 0 ? hue + 360.0 : hue;
    final bin = (normalizedHue / (360 / bins)).floor() % bins;
    final w = alpha * chroma;
    binWeight[bin] += w;
    binRed[bin] += r * w;
    binGreen[bin] += g * w;
    binBlue[bin] += b * w;
  }
  if (weight == 0) return null;
  if (chromatic / weight >= minimumCoverage) {
    var best = 0;
    var bestWeight = -1.0;
    for (var bin = 0; bin < bins; bin++) {
      final total =
          binWeight[(bin + bins - 1) % bins] +
          binWeight[bin] +
          binWeight[(bin + 1) % bins];
      if (total > bestWeight) {
        best = bin;
        bestWeight = total;
      }
    }
    var r = 0.0, g = 0.0, b = 0.0, w = 0.0;
    for (final bin in [(best + bins - 1) % bins, best, (best + 1) % bins]) {
      r += binRed[bin];
      g += binGreen[bin];
      b += binBlue[bin];
      w += binWeight[bin];
    }
    return Color.fromARGB(
      255,
      (r / w).round(),
      (g / w).round(),
      (b / w).round(),
    );
  }
  red /= weight;
  green /= weight;
  blue /= weight;
  // A very dark navy pixel can have high HSL saturation despite being
  // visually black. Compare channel differences before using its hue.
  final spread =
      math.max(red, math.max(green, blue)) -
      math.min(red, math.min(green, blue));
  if (spread < 16) {
    final gray = (red * 0.2126 + green * 0.7152 + blue * 0.0722).round();
    return Color.fromARGB(255, gray, gray, gray);
  }
  return Color.fromARGB(255, red.round(), green.round(), blue.round());
}

/// Exposes the header's effective [ColorScheme] to descendants.
///
/// Header sub-widgets (meta rows, circle buttons, play actions) live in the
/// screens' own build methods, so they cannot be handed the palette directly;
/// they read it from here and fall back to the app scheme when absent.
class HeaderPalette extends InheritedWidget {
  const HeaderPalette({super.key, required this.scheme, required super.child});

  final ColorScheme scheme;

  static ColorScheme of(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<HeaderPalette>()?.scheme ??
      Theme.of(context).colorScheme;

  @override
  bool updateShouldNotify(HeaderPalette oldWidget) =>
      scheme != oldWidget.scheme;
}

/// Resolves [imageSource] into a [ColorScheme] and rebuilds when it arrives.
class CoverPaletteBuilder extends StatefulWidget {
  const CoverPaletteBuilder({
    super.key,
    required this.imageSource,
    this.previewSource,
    required this.builder,
  });

  /// A cover string in any form [coverImageSource] reads. Null disables
  /// palette extraction.
  final String? imageSource;

  /// Reuse an already visible preview's scheme without starting another decode.
  final String? previewSource;

  final Widget Function(BuildContext context, ColorScheme scheme) builder;

  @override
  State<CoverPaletteBuilder> createState() => _CoverPaletteBuilderState();
}

class _CoverPaletteBuilderState extends State<CoverPaletteBuilder> {
  static const _localStatThrottle = Duration(seconds: 2);

  ColorScheme? _scheme;
  String? _resolvedSource;
  Brightness? _resolvedBrightness;
  bool? _resolvedNeutral;
  DateTime? _lastLocalCheck;
  Timer? _recheck;
  int _resolveGeneration = 0;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _maybeResolve();
  }

  @override
  void didUpdateWidget(CoverPaletteBuilder oldWidget) {
    super.didUpdateWidget(oldWidget);
    final source = widget.imageSource;
    // An unchanged remote URL keeps its palette (a failed one retries on the
    // next remount); local files re-check after a short cooldown so ordinary
    // parent rebuilds do not re-stat disk on every frame.
    if (oldWidget.imageSource == source && source != null) {
      if (isHttpCoverUrl(source)) return;
      final checkedAt = _lastLocalCheck;
      if (checkedAt != null) {
        final wait = _localStatThrottle - DateTime.now().difference(checkedAt);
        if (wait > Duration.zero) {
          // An edit made meanwhile is still seen once the cooldown ends.
          _recheck ??= Timer(wait, () {
            _recheck = null;
            if (mounted) _maybeResolve();
          });
          return;
        }
      }
    }
    _maybeResolve();
  }

  @override
  void dispose() {
    _recheck?.cancel();
    super.dispose();
  }

  void _maybeResolve() {
    final source = widget.imageSource;
    final brightness = Theme.of(context).brightness;
    // Material headers give black and white covers a neutral scheme. Mornye
    // keeps the tonal one and shades neutral covers from the source colour.
    final neutral = !context.isMornye;
    if (source == null || source.isEmpty) {
      _resolveGeneration++;
      _resolvedSource = null;
      _resolvedBrightness = null;
      _resolvedNeutral = null;
      _lastLocalCheck = null;
      _scheme = null;
      return;
    }
    if (!isHttpCoverUrl(source)) {
      _lastLocalCheck = DateTime.now();
    }
    final requestGeneration = ++_resolveGeneration;
    if (_resolvedSource != source ||
        _resolvedBrightness != brightness ||
        _resolvedNeutral != neutral) {
      // Another cover in the same look keeps the scheme on screen until its
      // own arrives, so the header does not blink through the app's colours.
      final held =
          _resolvedBrightness == brightness && _resolvedNeutral == neutral
          ? _scheme
          : null;
      _resolvedSource = source;
      _resolvedBrightness = brightness;
      _resolvedNeutral = neutral;
      _scheme =
          CoverPalette.peek(source, brightness, neutralGrayscale: neutral) ??
          held;
    }

    final resolved = CoverPalette.resolve(
      source,
      brightness,
      neutralGrayscale: neutral,
    );
    resolved.then((scheme) {
      if (!mounted) return;
      if (_resolveGeneration != requestGeneration) {
        return;
      }
      if (_scheme != scheme) setState(() => _scheme = scheme);
    });
  }

  @override
  Widget build(BuildContext context) {
    final preview = widget.previewSource;
    final scheme =
        _scheme ??
        (preview == null
            ? null
            : CoverPalette.peek(
                preview,
                Theme.of(context).brightness,
                neutralGrayscale: !context.isMornye,
              )) ??
        Theme.of(context).colorScheme;
    return HeaderPalette(
      scheme: scheme,
      child: widget.builder(context, scheme),
    );
  }
}

/// Resolves only the [CoverPalette.resolveSourceColor] of [imageSource] and
/// rebuilds when it arrives, for surfaces that never use a colour scheme.
class CoverSourceColorBuilder extends StatefulWidget {
  const CoverSourceColorBuilder({
    super.key,
    required this.imageSource,
    required this.builder,
    this.keepsLast = false,
  });

  /// A cover string in any form [coverImageSource] reads. Null disables
  /// extraction.
  final String? imageSource;

  /// Receives null until the colour is known, or when there is none.
  final Widget Function(BuildContext context, Color? sourceColor) builder;

  /// Shows the last cover's colour until the next one's is known, so a
  /// player goes from one to the other without a stop at null.
  final bool keepsLast;

  @override
  State<CoverSourceColorBuilder> createState() =>
      _CoverSourceColorBuilderState();
}

class _CoverSourceColorBuilderState extends State<CoverSourceColorBuilder> {
  static const _localStatThrottle = Duration(seconds: 2);

  Color? _built;
  DateTime? _lastLocalCheck;
  Timer? _recheck;
  int _resolveGeneration = 0;

  /// The [CoverSourceColorBuilder.imageSource] whose colour was looked up.
  String? _known;

  @override
  void initState() {
    super.initState();
    _resolve();
  }

  @override
  void didUpdateWidget(CoverSourceColorBuilder oldWidget) {
    super.didUpdateWidget(oldWidget);
    final source = widget.imageSource;
    if (oldWidget.imageSource == source && source != null) {
      if (isHttpCoverUrl(source)) return;
      final checkedAt = _lastLocalCheck;
      if (checkedAt != null) {
        final wait = _localStatThrottle - DateTime.now().difference(checkedAt);
        if (wait > Duration.zero) {
          // An edit made meanwhile is still seen once the cooldown ends.
          _recheck ??= Timer(wait, () {
            _recheck = null;
            if (mounted) _resolve();
          });
          return;
        }
      }
    }
    _resolve();
  }

  @override
  void dispose() {
    _recheck?.cancel();
    super.dispose();
  }

  void _resolve() {
    final source = widget.imageSource;
    final requestGeneration = ++_resolveGeneration;
    if (source == null || source.isEmpty) {
      _lastLocalCheck = null;
      return;
    }
    if (!isHttpCoverUrl(source)) {
      _lastLocalCheck = DateTime.now();
    }
    CoverPalette.resolveSourceColor(source).then((color) {
      if (!mounted || _resolveGeneration != requestGeneration) return;
      _known = source;
      if (_built != color) setState(() {});
    });
  }

  @override
  Widget build(BuildContext context) {
    final source = widget.imageSource;
    if (source == null || source.isEmpty) {
      _built = null;
    } else {
      final color = CoverPalette.peekSourceColor(source);
      if (color != null || !widget.keepsLast || _known == source) {
        _built = color;
      }
    }
    return widget.builder(context, _built);
  }
}
