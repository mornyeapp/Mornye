import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/foundation.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mornye/utils/desktop_platform.dart';

const mornyeLockupAsset =
    'assets/brand/logo/png/mornye-lockup-horizontal-white@1x.png';

/// The colors of one banner: the two tones of its folds, the light they
/// catch and their shade.
class _BannerPalette {
  const _BannerPalette(this.start, this.end, this.glow, this.depth);

  final Color start;
  final Color end;
  final Color glow;
  final Color depth;
}

const _palettes = [
  // Amber.
  _BannerPalette(
    Color(0xfff7a823),
    Color(0xffdf5f12),
    Color(0xffffdc55),
    Color(0xffb8320c),
  ),
  // Rose.
  _BannerPalette(
    Color(0xfff0507a),
    Color(0xffae1450),
    Color(0xffffa08f),
    Color(0xff6b1258),
  ),
  // Violet.
  _BannerPalette(
    Color(0xff7a5cf0),
    Color(0xff3a219e),
    Color(0xffc993ff),
    Color(0xff1f1566),
  ),
  // Ocean.
  _BannerPalette(
    Color(0xff1f9fe0),
    Color(0xff0d50b4),
    Color(0xff82e4f2),
    Color(0xff0b2e7c),
  ),
  // Teal, near the brand's own.
  _BannerPalette(
    Color(0xff1cae9c),
    Color(0xff0f6569),
    Color(0xff58d6c0),
    Color(0xff1e4e4f),
  ),
  // Ember.
  _BannerPalette(
    Color(0xffee4a3a),
    Color(0xff9c1d22),
    Color(0xffffa45c),
    Color(0xff5e1030),
  ),
];

/// A stable number for [key]: `String.hashCode` is free to change between
/// runs, and a mix should keep its banner from one day to the next.
int mornyeBannerSeed(String key) {
  var hash = 0x811c9dc5;
  for (final unit in key.codeUnits) {
    hash = ((hash ^ unit) * 0x01000193) & 0xffffffff;
  }
  return hash;
}

/// The seeds for a shelf of [keys]: each keeps its own unless the banner beside
/// it landed on the same palette, so neighbors never match.
List<int> mornyeBannerSeeds(Iterable<String> keys) {
  final seeds = <int>[];
  for (final key in keys) {
    var seed = mornyeBannerSeed(key);
    if (seeds.isNotEmpty &&
        seed % _palettes.length == seeds.last % _palettes.length) {
      seed++;
    }
    seeds.add(seed);
  }
  return seeds;
}

final _mornyeBannerWhitespace = RegExp(r'\s+');

/// The title's size for a banner [width]: as large as the longest word allows
/// on one line, so a line never breaks inside a word, and the whole title in
/// its three lines, words wrapping short of each line's end.
double mornyeBannerTitleSize(String title, double width) {
  final longest = title
      .split(_mornyeBannerWhitespace)
      .fold<int>(1, (length, word) => math.max(length, word.length));
  final line = (width - 40) / 0.58;
  return math.max(
    11.0,
    [width * 0.17, line / longest, line * 2.4 / title.length].reduce(math.min),
  );
}

/// The art of a Top Pick: a soft color field, the mix's name set large, and
/// the Mornye lockup in the top trailing corner.
class MornyeMixBanner extends StatelessWidget {
  const MornyeMixBanner({
    super.key,
    required this.seed,
    required this.title,
    required this.eyebrow,
    required this.subtitle,
    required this.width,
    this.drift,
  });

  /// Picks the palette and where its blooms sit; see [mornyeBannerSeed].
  final int seed;
  final String title;
  final String eyebrow;
  final String subtitle;
  final double width;

  /// A looping phase in `[0, 1)` the field flows through: its folds travel
  /// and curl. Without one the field is still.
  final ValueListenable<double>? drift;

  static const aspectRatio = 3 / 4;

  @override
  Widget build(BuildContext context) {
    final textTheme = Theme.of(context).textTheme;
    final pixelRatio = MediaQuery.devicePixelRatioOf(context);
    final logoWidth = width * 0.3;
    // One small size for both lines; pointer layouts go one smaller.
    final captionSize = isDesktopPlatform ? 12.0 : 13.0;
    return RepaintBoundary(
      child: MediaQuery.withClampedTextScaling(
        maxScaleFactor: 1.2,
        child: SizedBox(
          width: width,
          height: width / aspectRatio,
          child: Stack(
            children: [
              // A layer of its own: the drift repaints the field, not the
              // text over it.
              Positioned.fill(
                child: MornyeBannerField(seed: seed, drift: drift),
              ),
              PositionedDirectional(
                top: 16,
                end: 16,
                child: ExcludeSemantics(
                  child: Image.asset(
                    mornyeLockupAsset,
                    width: logoWidth,
                    cacheWidth: (logoWidth * pixelRatio).round(),
                    filterQuality: FilterQuality.medium,
                  ),
                ),
              ),
              Positioned.fill(
                child: Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 20),
                  child: Center(
                    child: Text(
                      title,
                      maxLines: 3,
                      overflow: TextOverflow.ellipsis,
                      textAlign: TextAlign.center,
                      style: textTheme.displaySmall?.copyWith(
                        color: Colors.white,
                        fontSize: mornyeBannerTitleSize(title, width),
                        fontWeight: FontWeight.w700,
                        height: 1.04,
                        letterSpacing: -0.6,
                      ),
                    ),
                  ),
                ),
              ),
              PositionedDirectional(
                start: 16,
                end: 16,
                bottom: 16,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(
                      eyebrow,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: textTheme.bodySmall?.copyWith(
                        color: Colors.white.withValues(alpha: 0.82),
                        fontSize: captionSize,
                        fontWeight: FontWeight.w500,
                      ),
                    ),
                    if (subtitle.isNotEmpty)
                      Text(
                        subtitle,
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: textTheme.bodyMedium?.copyWith(
                          color: Colors.white,
                          fontSize: captionSize,
                          fontWeight: FontWeight.w500,
                        ),
                      ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// A color of [seed]'s field, between the two ends of its wash, for edges
/// drawn over it.
Color mornyeBannerFieldColor(int seed) {
  final palette = _palettes[seed % _palettes.length];
  return Color.lerp(palette.start, palette.end, 0.5)!;
}

const _silkAsset = 'assets/shaders/mornye_banner_silk.frag';
Future<ui.FragmentProgram?>? _silkLoad;
ui.FragmentProgram? _silkProgram;

Future<ui.FragmentProgram?> _loadSilk() => _silkLoad ??= () async {
  try {
    return _silkProgram = await ui.FragmentProgram.fromAsset(_silkAsset);
  } catch (error) {
    debugPrint('Mornye banner field unavailable: $error');
    return null;
  }
}();

/// Loads what draws the banners' fields. Called ahead of the first banner,
/// none shows its plain wash for a frame.
Future<void> warmMornyeBannerField() => _loadSilk();

/// A banner's color field alone, for a card that draws its own art over it:
/// soft folds of the palette, like silk. It flows through [drift] as
/// [MornyeMixBanner]'s does.
class MornyeBannerField extends StatefulWidget {
  const MornyeBannerField({super.key, required this.seed, this.drift});

  final int seed;
  final ValueListenable<double>? drift;

  @override
  State<MornyeBannerField> createState() => _MornyeBannerFieldState();
}

class _MornyeBannerFieldState extends State<MornyeBannerField> {
  ui.FragmentShader? _silk;

  @override
  void initState() {
    super.initState();
    final program = _silkProgram;
    if (program != null) {
      _silk = program.fragmentShader();
    } else {
      _awaitSilk();
    }
  }

  Future<void> _awaitSilk() async {
    final program = await _loadSilk();
    if (program == null || !mounted) return;
    setState(() => _silk = program.fragmentShader());
  }

  @override
  void dispose() {
    _silk?.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => RepaintBoundary(
    child: CustomPaint(
      painter: _BannerPainter(widget.seed, widget.drift, _silk),
    ),
  );
}

class _BannerPainter extends CustomPainter {
  _BannerPainter(this.seed, this.phase, this.silk)
    : super(repaint: silk == null ? null : phase);

  final int seed;
  final ValueListenable<double>? phase;

  /// Draws the folds. Without it the field is its plain wash, and still.
  final ui.FragmentShader? silk;

  static void _setColor(ui.FragmentShader shader, int slot, Color color) {
    shader
      ..setFloat(slot, color.r)
      ..setFloat(slot + 1, color.g)
      ..setFloat(slot + 2, color.b);
  }

  final _paint = Paint();
  Size? _configuredSize;
  static final _captionGradient = LinearGradient(
    begin: Alignment.topCenter,
    end: Alignment.bottomCenter,
    colors: [
      Colors.black.withValues(alpha: 0),
      Colors.black.withValues(alpha: 0.26),
    ],
  );

  @override
  void paint(Canvas canvas, Size size) {
    final rect = Offset.zero & size;
    final silk = this.silk;
    final palette = _palettes[seed % _palettes.length];
    if (silk != null) {
      // Only the phase changes during the loop. Each field owns its shader.
      if (_configuredSize != size) {
        silk
          ..setFloat(0, size.width)
          ..setFloat(2, (seed >> 3).isEven ? 1 : -1)
          ..setFloat(3, ((seed >> 8) & 0xff) / 255)
          ..setFloat(4, ((seed >> 16) & 0xff) / 255)
          ..setFloat(17, size.height);
        _setColor(silk, 5, palette.start);
        _setColor(silk, 8, palette.end);
        _setColor(silk, 11, palette.glow);
        _setColor(silk, 14, palette.depth);
        _paint.shader = silk;
        _configuredSize = size;
      }
      silk.setFloat(1, phase?.value ?? 0);
      canvas.drawRect(rect, _paint);
      return;
    }

    _paint.shader = LinearGradient(
      begin: Alignment.topLeft,
      end: Alignment.bottomRight,
      colors: [palette.start, palette.end],
    ).createShader(rect);
    canvas.drawRect(rect, _paint);
    // Match the caption shading in the silk shader while it is unavailable.
    final caption = Rect.fromLTRB(
      0,
      size.height * 0.68,
      size.width,
      size.height,
    );
    _paint.shader = _captionGradient.createShader(caption);
    canvas.drawRect(caption, _paint);
  }

  @override
  bool shouldRepaint(_BannerPainter oldDelegate) =>
      oldDelegate.seed != seed ||
      oldDelegate.phase != phase ||
      oldDelegate.silk != silk;
}
