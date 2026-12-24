import 'dart:async';
import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:material_ui/material_ui.dart';
import 'package:mornye/services/cover_store.dart';
import 'package:mornye/theme/app_motion.dart';
import 'package:mornye/utils/raster_snapshots.dart';
import 'package:mornye/widgets/cached_cover_image.dart';
import 'package:mornye/widgets/mornye_artwork_contrast.dart'
    show mornyeLabelBackgroundLuminance;
import 'package:mornye/widgets/mornye_motion_glow.dart';
import 'package:mornye/widgets/mornye_player_background.dart';
import 'package:mornye/widgets/player_artwork.dart';

/// What a still cover in the Mornye player ends in, the look moving artwork
/// has ([MornyeMotionGlow]): the cover turns softer and softer where it
/// fades, then settles into one colour taken from its lower edge.
///
/// A cover does not change, so both are drawn once into a small image per
/// cover and page size, and no filter runs on the frames after that. Every
/// device shows it for that reason, unlike the video's glow. The one colour
/// is the exact average of the small decode the mini player holds, kept dark
/// enough that the controls' dark layer still clears white labels on a white
/// cover.
///
/// It goes over [MornyePlayerBackground] with the same artwork geometry, and
/// inside the contrast sample, which then reads the colour the labels really
/// sit on. Without a cover image it draws nothing and the page keeps its
/// cover-coloured fade.
class MornyeCoverGlow extends StatefulWidget {
  const MornyeCoverGlow({
    super.key,
    required this.artUri,
    required this.visible,
    this.preload = false,
    this.squareArtwork = true,
    this.artworkAspectRatio,
    this.fadeStart = 0.58,
  });

  /// The still cover that fills the top of the page.
  final String? artUri;

  /// False behind lyrics and the queue, and while the artwork is a video.
  /// The glow then keeps what it last drew until it is back.
  final bool visible;

  /// Read the cover behind lyrics or Up Next so its glow is ready as the
  /// panel closes. Card and video covers never need this readback.
  final bool preload;

  bool get _needsCover => visible || preload;

  final bool squareArtwork;
  final double? artworkAspectRatio;
  final double fadeStart;

  /// The one colour taken from a cover's raw RGBA [pixels] for artwork laid
  /// out at [artwork].
  @visibleForTesting
  static Color lowerEdgeColour(
    ByteData pixels, {
    required int width,
    required int height,
    required Size artwork,
  }) => _MornyeCoverGlowState._lowerEdgeColour(
    pixels,
    width: width,
    height: height,
    artwork: artwork,
  );

  @override
  State<MornyeCoverGlow> createState() => _MornyeCoverGlowState();
}

/// One drawn glow, where on the page it goes and what it was drawn from.
typedef _Glow = ({ui.Image image, double top, double height, Object inputs});

class _MornyeCoverGlowState extends State<MornyeCoverGlow>
    with SingleTickerProviderStateMixin, WidgetsBindingObserver {
  /// The lightest the one colour may be: the controls' full dark layer
  /// ([MornyeControlsDim]) brings it down to the lightest background white
  /// labels sit on. Black at an opacity scales the encoded values, so the
  /// luminance falls by about that scale to the power 2.2.
  static final _brightest =
      mornyeLabelBackgroundLuminance /
      math.pow(1 - mornyeControlsDimAlpha, 2.2);

  late final _listener = ImageStreamListener(
    _setArt,
    onError: (_, _) => _setArt(null, false),
  );
  ImageStream? _stream;
  ImageInfo? _art;

  /// The pixels of [_art], read once to take the one colour from.
  ByteData? _pixels;

  /// The glow of [_art], drawn while the glow is visible.
  _Glow? _glow;
  ui.Image? _glowArt;
  Size? _glowPage;
  double? _glowFadeStart;
  double? _glowDpr;
  // The artwork's shape inputs; a change redraws even without a resize.
  (bool, double?)? _glowArtworkShape;
  Timer? _resizeSettle;
  static const _resizeSettleDelay = Duration(milliseconds: 150);

  static bool _stretches(Size drawn, Size current) {
    if (drawn.isEmpty || current.isEmpty) return false;
    final change = current.aspectRatio / drawn.aspectRatio;
    return change > 0.8 && change < 1.25;
  }

  void _settleResize() {
    if (!mounted) return;
    setState(() {
      _glowPage = null;
    });
  }

  /// The previous cover's glow, which gives way to the new one ([_GlowChange]).
  _Glow? _outgoing;
  late final _fade = AnimationController(vsync: this, value: 1)
    ..addStatusListener((status) {
      if (status.isCompleted && _outgoing != null && mounted) {
        setState(_dropOutgoing);
      }
    });
  AppMotionSpec _motion = const AppMotionSpec(Duration.zero, Curves.linear);

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    RasterSnapshots.readiness.addListener(_snapshotsChanged);
    _resolve();
  }

  bool _redrawOnSurface = false;

  void _snapshotsChanged() {
    if (!RasterSnapshots.ready || !mounted) return;
    final redraw = _redrawOnSurface;
    _redrawOnSurface = false;
    setState(redraw ? _dropGlow : () {});
  }

  @override
  void didUpdateWidget(MornyeCoverGlow oldWidget) {
    super.didUpdateWidget(oldWidget);
    // Keep an existing glow through its fade. A skipped cover is requested
    // if the player switches to still full-screen art on the same song.
    if (oldWidget.artUri != widget.artUri ||
        (!oldWidget._needsCover && widget._needsCover && _stream == null)) {
      _resolve();
    }
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    // A hidden surface may lose its GPU context. Draw the glow again, once a
    // surface shows the app; until then the old glow stays.
    if (state != AppLifecycleState.resumed || !mounted) return;
    if (RasterSnapshots.ready) {
      setState(_dropGlow);
    } else {
      _redrawOnSurface = true;
    }
  }

  void _dropGlow() {
    _resizeSettle?.cancel();
    _dropOutgoing();
    _glow?.image.dispose();
    _glow = null;
    _glowArt = null;
    _glowPage = null;
    _glowFadeStart = null;
    _glowDpr = null;
  }

  /// Requests the decode the mini player already holds: the glow shows
  /// nothing finer than a blur. The previous cover's glow stays until the
  /// next cover decodes. A cover that is still being fetched is asked for
  /// once more when it is [stored].
  void _resolve({bool stored = false}) {
    final source = widget._needsCover ? widget.artUri : null;
    final provider = coverImageProvider(
      source,
      cacheWidth: PlayerArtwork.miniCacheWidth,
    );
    _stream?.removeListener(_listener);
    _stream = provider == null
        ? null
        : (provider.resolve(ImageConfiguration.empty)..addListener(_listener));
    if (provider != null) return;
    _setArt(null, false);
    if (stored || !CoverStore.fetches(source)) return;
    unawaited(
      CoverStore.instance.file(source!).then((path) {
        if (path != null && mounted && widget.artUri == source) {
          _resolve(stored: true);
        }
      }),
    );
  }

  /// Keeps the previous glow on screen until the next cover's pixels are
  /// read; a cover that is gone fades its glow out at once.
  void _setArt(ImageInfo? art, bool _) {
    if (!mounted || (art == null && _art == null)) {
      art?.dispose();
      return;
    }
    _art?.dispose();
    _art = art;
    _pixels = null;
    if (art == null) {
      setState(_replaceGlow);
      return;
    }
    final image = art.image.clone();
    unawaited(
      image
          .toByteData(format: ui.ImageByteFormat.rawRgba)
          .then((pixels) {
            if (pixels == null || !mounted || !identical(_art, art)) return;
            setState(() {
              _pixels = pixels;
              _replaceGlow();
            });
          }, onError: (Object _) {})
          .whenComplete(image.dispose),
    );
  }

  /// Makes the shown glow the outgoing one, which the next one replaces.
  void _replaceGlow() {
    _resizeSettle?.cancel();
    final previous = _glow;
    _glow = null;
    _glowArt = null;
    _glowPage = null;
    _glowFadeStart = null;
    _glowDpr = null;
    if (previous == null) return;
    _dropOutgoing();
    // Reduced motion swaps at once.
    if (_motion.duration == Duration.zero) {
      previous.image.dispose();
      _fade.value = 1;
      return;
    }
    _outgoing = previous;
    _fade
      ..duration = _motion.duration
      ..forward(from: 0);
  }

  void _dropOutgoing() {
    _outgoing?.image.dispose();
    _outgoing = null;
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    RasterSnapshots.readiness.removeListener(_snapshotsChanged);
    _resizeSettle?.cancel();
    _stream?.removeListener(_listener);
    _fade.dispose();
    _art?.dispose();
    _glow?.image.dispose();
    _outgoing?.image.dispose();
    super.dispose();
  }

  /// The part of a [width] by [height] cover that fills [artwork].
  static Rect _shownPart(int width, int height, Size artwork) {
    final size = Size(width.toDouble(), height.toDouble());
    return Alignment.center.inscribe(
      applyBoxFit(BoxFit.cover, size, artwork).source,
      Offset.zero & size,
    );
  }

  /// The average of the cover's lower edge as it shows on the page, shaded
  /// as the video's one colour is, and no lighter than [_brightest].
  static Color _lowerEdgeColour(
    ByteData pixels, {
    required int width,
    required int height,
    required Size artwork,
  }) {
    final shown = _shownPart(width, height, artwork);
    final left = shown.left.floor().clamp(0, width);
    final right = shown.right.ceil().clamp(left, width);
    final bottom = shown.bottom.ceil().clamp(0, height);
    final top = (shown.bottom - shown.height * MornyeMotionGlow.colourEdge)
        .floor()
        .clamp(0, bottom);
    // The readback is premultiplied, so the alpha weighs each pixel.
    var red = 0, green = 0, blue = 0, alpha = 0;
    for (var y = top; y < bottom; y++) {
      for (var x = left; x < right; x++) {
        final index = (y * width + x) * 4;
        red += pixels.getUint8(index);
        green += pixels.getUint8(index + 1);
        blue += pixels.getUint8(index + 2);
        alpha += pixels.getUint8(index + 3);
      }
    }
    if (alpha == 0) return const Color(0xff000000);
    var scale = (1 - MornyeMotionGlow.colourShade) / alpha;
    Color colour() => Color.from(
      alpha: 1,
      red: (red * scale).clamp(0.0, 1.0),
      green: (green * scale).clamp(0.0, 1.0),
      blue: (blue * scale).clamp(0.0, 1.0),
    );
    final luminance = colour().computeLuminance();
    if (luminance > _brightest) {
      scale *= math.pow(_brightest / luminance, 1 / 2.2);
    }
    return colour();
  }

  /// The copies of the cover that grow softer down the page: how far each is
  /// blurred, in logical pixels, and where in the fade it comes in over the
  /// one before it. One strong blur over the sharp cover would show as a
  /// band; from copy to copy the change is too small to see.
  static const _copies = [
    (sigma: 3.0, from: 0.0, to: 0.4),
    (sigma: 10.0, from: 0.15, to: 0.65),
    (sigma: 28.0, from: 0.35, to: 0.9),
    (sigma: 80.0, from: 0.6, to: 1.2),
  ];

  /// How far below the cover's edge the copies run into the one colour, as a
  /// share of the fade. The lowest strip of the cover ([_edgeStrip] of its
  /// height) is stretched over it, so nothing of the picture shows twice.
  static const _reach = 0.9;
  static const _edgeStrip = 0.05;

  /// Draws the glow of [art] for a page of [page], from [fadeTop] to the end
  /// of the page, at a quarter of the physical resolution: nothing in it is
  /// finer than the blur. This canvas has no transform, so every length and
  /// the blur take that scale.
  static ui.Image _render(
    ui.Image art, {
    required Color colour,
    required Size page,
    required double artworkHeight,
    required double fadeTop,
    required double dpr,
  }) {
    final scale = dpr / 4;
    final width = math.max(1, (page.width * scale).ceil());
    final height = math.max(1, ((page.height - fadeTop) * scale).ceil());
    final bounds = Offset.zero & Size(width.toDouble(), height.toDouble());
    // Whole pixels: a last row covered in part would show as a line.
    final fade = math.max(
      1.0,
      ((artworkHeight - fadeTop) * scale).roundToDouble(),
    );
    // The cover laid out as the sharp one, which starts above this image.
    final artwork = Rect.fromLTRB(0, -fadeTop * scale, bounds.right, fade);
    final soft = Rect.fromLTRB(
      0,
      0,
      bounds.right,
      math.min(bounds.bottom, (fade * (1 + _reach)).ceilToDouble()),
    );
    Shader eased(Color from, Color to, double start, double end) =>
        mornyeEasedGradient(from, to).createShader(
          Rect.fromLTRB(0, start, bounds.right, math.max(start + 1, end)),
        );
    final recorder = ui.PictureRecorder();
    final canvas = Canvas(recorder);
    final shown = _shownPart(art.width, art.height, artwork.size);
    final paint = Paint()..filterQuality = FilterQuality.low;
    for (final copy in _copies) {
      final sigma = copy.sigma * scale;
      canvas
        ..saveLayer(soft, Paint())
        ..clipRect(soft)
        ..saveLayer(
          soft,
          Paint()
            ..imageFilter = ui.ImageFilter.blur(
              sigmaX: sigma,
              sigmaY: sigma,
              tileMode: TileMode.clamp,
            ),
        )
        ..clipRect(soft)
        ..drawImageRect(art, shown, artwork, paint);
      // Turned over, so the strip goes on from the cover's last row.
      if (soft.bottom > fade) {
        canvas
          ..save()
          ..translate(0, soft.bottom)
          ..scale(1, -1)
          ..drawImageRect(
            art,
            Rect.fromLTRB(
              shown.left,
              shown.bottom - shown.height * _edgeStrip,
              shown.right,
              shown.bottom,
            ),
            Rect.fromLTRB(0, 0, bounds.right, soft.bottom - fade),
            paint,
          )
          ..restore();
      }
      canvas
        ..restore()
        ..drawRect(
          soft,
          Paint()
            ..blendMode = BlendMode.dstIn
            ..shader = eased(
              Colors.white.withValues(alpha: 0),
              Colors.white,
              fade * copy.from,
              fade * copy.to,
            ),
        )
        ..restore();
    }
    // Then the one colour, whole where the copies end.
    canvas.drawRect(
      bounds,
      Paint()
        ..shader = eased(
          colour.withValues(alpha: 0),
          colour,
          fade * MornyeMotionGlow.colourStart,
          soft.bottom,
        ),
    );
    final picture = recorder.endRecording();
    try {
      return picture.toImageSync(width, height);
    } finally {
      picture.dispose();
    }
  }

  static Widget _layer(_Glow glow, [Animation<double>? opacity]) => Positioned(
    left: 0,
    right: 0,
    top: glow.top,
    height: glow.height,
    child: RawImage(
      image: glow.image,
      opacity: opacity,
      fit: BoxFit.fill,
      filterQuality: FilterQuality.low,
    ),
  );

  @override
  Widget build(BuildContext context) {
    _motion = mornyePlayerPanelMotion(context);
    final page = MediaQuery.sizeOf(context);
    final artworkHeight = mornyeArtworkHeight(
      page,
      squareArtwork: widget.squareArtwork,
      aspectRatio: widget.artworkAspectRatio,
    );
    final fadeTop = artworkHeight * widget.fadeStart;
    final art = _art?.image;
    final pixels = _pixels;
    if (art != null &&
        pixels != null &&
        widget.visible &&
        artworkHeight > fadeTop &&
        page.height > fadeTop) {
      final dpr = MediaQuery.devicePixelRatioOf(context);
      final inputs = (art, page, artworkHeight, fadeTop, dpr);
      final drawnPage = _glowPage;
      final artworkShape = (widget.squareArtwork, widget.artworkAspectRatio);
      final needsRender =
          _glow == null ||
          _glowArt != art ||
          _glowFadeStart != widget.fadeStart ||
          _glowDpr != dpr ||
          _glowArtworkShape != artworkShape ||
          drawnPage == null ||
          !_stretches(drawnPage, page);
      if (needsRender && !RasterSnapshots.ready) {
        // Drawn when the surface shows the app again (_snapshotsChanged).
      } else if (needsRender) {
        _resizeSettle?.cancel();
        _glow?.image.dispose();
        _glow = (
          image: _render(
            art,
            colour: _lowerEdgeColour(
              pixels,
              width: art.width,
              height: art.height,
              artwork: Size(page.width, artworkHeight),
            ),
            page: page,
            artworkHeight: artworkHeight,
            fadeTop: fadeTop,
            dpr: dpr,
          ),
          top: fadeTop,
          height: page.height - fadeTop,
          inputs: inputs,
        );
        _glowArt = art;
        _glowPage = page;
        _glowFadeStart = widget.fadeStart;
        _glowDpr = dpr;
        _glowArtworkShape = artworkShape;
      } else if (drawnPage != page) {
        _resizeSettle?.cancel();
        _resizeSettle = Timer(_resizeSettleDelay, _settleResize);
        _glow = (
          image: _glow!.image,
          top: fadeTop,
          height: page.height - fadeTop,
          inputs: _glow!.inputs,
        );
      } else {
        _resizeSettle?.cancel();
      }
    }
    final glow = _glow;
    final outgoing = _outgoing;
    final fade = _fade.drive(CurveTween(curve: _motion.curve));
    return IgnorePointer(
      child: AnimatedOpacity(
        opacity: widget.visible && (glow != null || outgoing != null) ? 1 : 0,
        duration: _motion.duration,
        curve: _motion.curve,
        child: Stack(
          fit: StackFit.expand,
          children: [
            if (outgoing != null && glow != null)
              CustomPaint(painter: _GlowChange(outgoing, glow, fade))
            // With no cover after it, the previous glow leaves on its own.
            else if (outgoing != null)
              _layer(outgoing, ReverseAnimation(fade))
            else if (glow != null)
              _layer(glow, fade),
          ],
        ),
      ),
    );
  }
}

/// One glow giving way to the next. A glow is clear where its cover shows
/// through, so the old one left whole under the new one would keep its upper
/// edge to the end and then cut: the two are mixed pixel by pixel instead.
class _GlowChange extends CustomPainter {
  _GlowChange(this.from, this.to, this.progress) : super(repaint: progress);

  final _Glow from;
  final _Glow to;
  final Animation<double> progress;

  @override
  void paint(Canvas canvas, Size size) {
    final change = progress.value.clamp(0.0, 1.0);
    void draw(_Glow glow, double opacity, BlendMode blendMode) {
      final image = glow.image;
      canvas.drawImageRect(
        image,
        Offset.zero & Size(image.width.toDouble(), image.height.toDouble()),
        Rect.fromLTWH(0, glow.top, size.width, glow.height),
        Paint()
          ..color = Color.fromRGBO(0, 0, 0, opacity)
          ..blendMode = blendMode
          ..filterQuality = FilterQuality.low,
      );
    }

    final top = math.min(from.top, to.top);
    canvas.saveLayer(Rect.fromLTRB(0, top, size.width, size.height), Paint());
    draw(from, 1 - change, BlendMode.srcOver);
    // Adds up to the weighted mix of the two, colour and coverage alike.
    draw(to, change, BlendMode.plus);
    canvas.restore();
  }

  @override
  bool shouldRepaint(_GlowChange oldDelegate) =>
      oldDelegate.from != from ||
      oldDelegate.to != to ||
      oldDelegate.progress != progress;
}
