import 'dart:async';
import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/foundation.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mornye/services/cover_store.dart';
import 'package:mornye/theme/app_motion.dart';
import 'package:mornye/utils/raster_snapshots.dart';
import 'package:mornye/widgets/cached_cover_image.dart';
import 'package:mornye/widgets/decorative_phase.dart';
import 'package:mornye/widgets/mornye_artwork_contrast.dart'
    show mornyeLabelBackgroundLuminance;
import 'package:mornye/widgets/mornye_player_background.dart';
import 'package:mornye/widgets/player_artwork.dart';

/// The cover's colours drifting behind the Mornye player where no artwork
/// fills the page: a soft copy of the whole cover, and two softer patches
/// of it that circle slowly over that.
///
/// The three are drawn once per cover into small images, so a frame only
/// places them and no filter runs while they move. They move on the shared
/// decoration clock ([DecorativePhase]) and stand still unless [moving].
///
/// It goes over [MornyePlayerBackground], whose gradient shows until the
/// cover is read and wherever this is not [visible]. One shade over the
/// whole keeps the brightest cover dark enough for white labels. The
/// Material player lays its own tint over it instead (not [shaded]).
class MornyeMovingBackdrop extends StatefulWidget {
  const MornyeMovingBackdrop({
    super.key,
    required this.artUri,
    required this.visible,
    required this.moving,
    this.shaded = true,
    this.songChange,
  });

  final String? artUri;

  /// False where artwork fills the page, which then shows in its place.
  final bool visible;

  /// False while nothing plays and on a device kept from decorative motion.
  /// Reduced motion and a page that is not on screen stop it by themselves.
  final bool moving;

  /// Whether the black shade that white labels need lies over the colours.
  final bool shaded;

  /// How one cover's colours give way to the next. Null follows the Mornye
  /// player ([mornyePlayerPanelMotion]).
  final AppMotionSpec? songChange;

  /// One round of the patches. Their turns are whole numbers of it, so the
  /// loop has no seam.
  static const loop = Duration(seconds: 60);

  @override
  State<MornyeMovingBackdrop> createState() => _MornyeMovingBackdropState();
}

/// One cover's soft copy and its two patches.
typedef _Fields = ({ui.Image whole, ui.Image first, ui.Image second});

extension on _Fields {
  void dispose() {
    whole.dispose();
    first.dispose();
    second.dispose();
  }
}

class _MornyeMovingBackdropState extends State<MornyeMovingBackdrop>
    with SingleTickerProviderStateMixin, WidgetsBindingObserver {
  /// The side of each drawn image: nothing in one is finer than its blur.
  static const _extent = 192;

  /// Brings colour back that the blur and the shade take out. The rows keep
  /// each pixel's lightness (Rec. 709 weights).
  static final _vivid = _saturation(1.8);

  late final _listener = ImageStreamListener(
    _setArt,
    onError: (_, _) => _setArt(null, false),
  );
  ImageStream? _stream;
  ImageInfo? _art;
  _Fields? _fields;

  /// The previous cover's fields, which give way to the new ones.
  _Fields? _outgoing;
  late final _fade = AnimationController(vsync: this, value: 1)
    ..addStatusListener((status) {
      if (status.isCompleted && _outgoing != null && mounted) {
        setState(_dropOutgoing);
      }
    });
  final _drift = DecorativePhase(MornyeMovingBackdrop.loop);
  AppMotionSpec _motion = const AppMotionSpec(Duration.zero, Curves.linear);
  bool _mayMove = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    RasterSnapshots.readiness.addListener(_snapshotsChanged);
    _resolve();
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _motion = widget.songChange ?? mornyePlayerPanelMotion(context);
    _mayMove =
        !MediaQuery.disableAnimationsOf(context) &&
        TickerMode.valuesOf(context).enabled;
    _syncDrift();
  }

  @override
  void didUpdateWidget(MornyeMovingBackdrop oldWidget) {
    super.didUpdateWidget(oldWidget);
    _motion = widget.songChange ?? mornyePlayerPanelMotion(context);
    if (oldWidget.artUri != widget.artUri) _resolve();
    _syncDrift();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    // A hidden surface may lose its GPU context. Draw the fields again, once
    // a surface shows the app; until then the old fields stay.
    if (state != AppLifecycleState.resumed || !mounted) return;
    if (RasterSnapshots.ready) {
      setState(_redraw);
    } else {
      _redrawOnSurface = true;
    }
  }

  void _redraw() {
    final art = _art;
    _dropOutgoing();
    _fade.value = 1;
    _fields?.dispose();
    _fields = art == null ? null : _draw(art.image);
  }

  // Draws that wait for a surface that shows the app.
  bool _artOnSurface = false;
  bool _redrawOnSurface = false;

  void _snapshotsChanged() {
    if (!RasterSnapshots.ready || !mounted) return;
    final redraw = _redrawOnSurface;
    _redrawOnSurface = false;
    if (_artOnSurface) {
      _showArt();
    } else if (redraw) {
      setState(_redraw);
    }
  }

  void _syncDrift() {
    final moves =
        widget.moving && widget.visible && _mayMove && _fields != null;
    moves ? _drift.start() : _drift.stop();
  }

  /// Requests the decode the mini player already holds. A cover that is
  /// still being fetched is asked for once more when it is [stored].
  void _resolve({bool stored = false}) {
    final source = widget.artUri;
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

  /// The previous cover's fields stay until the next cover is decoded; a
  /// cover that is gone fades them out.
  void _setArt(ImageInfo? art, bool _) {
    if (!mounted || (art == null && _art == null)) {
      art?.dispose();
      return;
    }
    _art?.dispose();
    _art = art;
    // A cover decoded while no surface shows the app waits for one.
    if (art != null && !RasterSnapshots.ready) {
      _artOnSurface = true;
      return;
    }
    _showArt();
  }

  void _showArt() {
    _artOnSurface = false;
    final art = _art;
    setState(() {
      final previous = _fields;
      _fields = art == null ? null : _draw(art.image);
      _dropOutgoing();
      // Reduced motion swaps at once.
      if (_motion.duration == Duration.zero) {
        previous?.dispose();
        _fade.value = 1;
      } else {
        _outgoing = previous;
        _fade
          ..duration = _motion.duration
          ..forward(from: 0);
      }
    });
    _syncDrift();
  }

  void _dropOutgoing() {
    _outgoing?.dispose();
    _outgoing = null;
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    RasterSnapshots.readiness.removeListener(_snapshotsChanged);
    _stream?.removeListener(_listener);
    _fade.dispose();
    _drift.dispose();
    _art?.dispose();
    _fields?.dispose();
    _outgoing?.dispose();
    super.dispose();
  }

  static ColorFilter _saturation(double amount) {
    const red = 0.2126, green = 0.7152, blue = 0.0722;
    final rest = 1 - amount;
    return ColorFilter.matrix([
      red * rest + amount, green * rest, blue * rest, 0, 0, //
      red * rest, green * rest + amount, blue * rest, 0, 0, //
      red * rest, green * rest, blue * rest + amount, 0, 0, //
      0, 0, 0, 1, 0, //
    ]);
  }

  static _Fields _draw(ui.Image art) {
    final width = art.width.toDouble(), height = art.height.toDouble();
    return (
      whole: _drawWhole(art, Rect.fromLTWH(0, 0, width, height)),
      first: _drawPatch(art, Rect.fromLTWH(0, 0, width / 2, height / 2)),
      second: _drawPatch(
        art,
        Rect.fromLTWH(width / 2, height / 2, width / 2, height / 2),
      ),
    );
  }

  static ui.Image _image(void Function(Canvas canvas, Rect bounds) draw) {
    final recorder = ui.PictureRecorder();
    final bounds = Rect.fromLTWH(0, 0, _extent.toDouble(), _extent.toDouble());
    draw(Canvas(recorder, bounds), bounds);
    final picture = recorder.endRecording();
    try {
      return picture.toImageSync(_extent, _extent);
    } finally {
      picture.dispose();
    }
  }

  /// The whole cover, soft enough that no shape of it is left.
  static ui.Image _drawWhole(ui.Image art, Rect source) => _image(
    (canvas, bounds) => canvas.drawImageRect(
      art,
      source,
      // Past the edges, so the blur has cover to read at the border.
      bounds.inflate(12),
      Paint()
        ..filterQuality = FilterQuality.medium
        ..colorFilter = _vivid
        ..imageFilter = ui.ImageFilter.blur(
          sigmaX: 30,
          sigmaY: 30,
          tileMode: TileMode.clamp,
        ),
    ),
  );

  /// One quarter of the cover as a round patch that ends in nothing, so it
  /// can turn over the whole without showing an edge.
  static ui.Image _drawPatch(ui.Image art, Rect source) =>
      _image((canvas, bounds) {
        final round = bounds.deflate(40);
        canvas
          ..saveLayer(bounds, Paint())
          ..saveLayer(
            bounds,
            Paint()
              ..imageFilter = ui.ImageFilter.blur(
                sigmaX: 24,
                sigmaY: 24,
                tileMode: TileMode.decal,
              ),
          )
          ..clipPath(Path()..addOval(round))
          ..drawImageRect(
            art,
            source,
            round,
            Paint()
              ..filterQuality = FilterQuality.medium
              ..colorFilter = _vivid,
          )
          ..restore()
          ..drawRect(
            bounds,
            Paint()
              ..blendMode = BlendMode.dstIn
              ..shader = ui.Gradient.radial(
                bounds.center,
                bounds.width * 0.48,
                const [Color(0xffffffff), Color(0xffffffff), Color(0x00ffffff)],
                const [0, 0.62, 1],
              ),
          )
          ..restore();
      });

  @override
  Widget build(BuildContext context) {
    final fields = _fields, outgoing = _outgoing;
    return IgnorePointer(
      child: AnimatedOpacity(
        opacity: widget.visible && (fields != null || outgoing != null) ? 1 : 0,
        duration: _motion.duration,
        curve: _motion.curve,
        child: RepaintBoundary(
          child: CustomPaint(
            painter: _Drift(
              fields,
              outgoing,
              _fade.drive(CurveTween(curve: _motion.curve)),
              _drift,
              shaded: widget.shaded,
            ),
            child: const SizedBox.expand(),
          ),
        ),
      ),
    );
  }
}

/// Places a cover's fields for the clock's phase; the [outgoing] cover's
/// give way to them as [change] runs.
class _Drift extends CustomPainter {
  _Drift(
    this.fields,
    this.outgoing,
    this.change,
    this.phase, {
    required this.shaded,
  }) : super(repaint: Listenable.merge([change, phase]));

  final _Fields? fields;
  final _Fields? outgoing;
  final Animation<double> change;
  final ValueListenable<double> phase;
  final bool shaded;

  /// Black over the fields: a white cover then ends at the lightest
  /// background white labels sit on. An opacity scales the encoded values,
  /// so the luminance falls by about that scale to the power 2.2.
  static final _shade =
      1 - math.pow(mornyeLabelBackgroundLuminance, 1 / 2.2).toDouble();

  static final _source = Rect.fromLTWH(
    0,
    0,
    _MornyeMovingBackdropState._extent.toDouble(),
    _MornyeMovingBackdropState._extent.toDouble(),
  );

  @override
  void paint(Canvas canvas, Size size) {
    if (size.isEmpty) return;
    // The fields reach past the page, which may be sliding over another.
    canvas.clipRect(Offset.zero & size);
    final change = this.change.value.clamp(0.0, 1.0);
    final fields = this.fields, outgoing = this.outgoing;
    if (fields == null) {
      if (outgoing != null) _fieldsAt(canvas, size, outgoing, 1 - change);
      return;
    }
    if (outgoing != null && change < 1) _fieldsAt(canvas, size, outgoing, 1);
    _fieldsAt(canvas, size, fields, change);
  }

  void _fieldsAt(Canvas canvas, Size size, _Fields fields, double opacity) {
    if (opacity <= 0) return;
    final bounds = Offset.zero & size;
    final fading = opacity < 1;
    if (fading) {
      canvas.saveLayer(
        bounds,
        Paint()..color = Color.fromRGBO(0, 0, 0, opacity),
      );
    }
    final paint = Paint()..filterQuality = FilterQuality.low;
    canvas.drawImageRect(
      fields.whole,
      _source,
      Rect.fromCenter(
        center: bounds.center,
        width: size.width * 1.25,
        height: size.height * 1.25,
      ),
      paint,
    );
    // The patches sit either side of the centre and go round it once a
    // loop. One keeps its side up; the other turns once on the way.
    final turn = 2 * math.pi * phase.value;
    final side = size.longestSide * 1.38;
    final patch = Paint()
      ..filterQuality = FilterQuality.low
      ..color = const Color.fromRGBO(0, 0, 0, 0.92);
    canvas
      ..save()
      ..translate(bounds.center.dx, bounds.center.dy)
      ..rotate(-turn)
      ..save()
      ..translate(side * 0.16, side * 0.16)
      ..rotate(turn)
      ..drawImageRect(
        fields.second,
        _source,
        Rect.fromCenter(
          center: Offset.zero,
          width: side * 0.96,
          height: side * 0.96,
        ),
        patch,
      )
      ..restore()
      ..translate(-side * 0.16, -side * 0.16)
      ..rotate(2 * turn)
      ..drawImageRect(
        fields.first,
        _source,
        Rect.fromCenter(
          center: Offset.zero,
          width: side * 0.9,
          height: side * 0.9,
        ),
        patch,
      )
      ..restore();
    if (shaded) {
      canvas.drawRect(bounds, Paint()..color = Color.fromRGBO(0, 0, 0, _shade));
    }
    if (fading) canvas.restore();
  }

  @override
  bool shouldRepaint(_Drift oldDelegate) =>
      oldDelegate.fields != fields ||
      oldDelegate.outgoing != outgoing ||
      oldDelegate.shaded != shaded ||
      oldDelegate.change != change ||
      oldDelegate.phase != phase;
}
