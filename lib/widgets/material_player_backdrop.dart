import 'dart:async';
import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:audio_service/audio_service.dart';
import 'package:flutter/foundation.dart' show ValueListenable;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter/rendering.dart';
import 'package:mornye/providers/music_player_provider.dart'
    show playbackLoadingProvider, playbackPlayingProvider;
import 'package:mornye/providers/runtime_profile_provider.dart'
    show calmAnimationsProvider;
import 'package:mornye/providers/settings_provider.dart' show settingsProvider;
import 'package:mornye/routes/now_playing_route.dart';
import 'package:mornye/routes/player_morph.dart';
import 'package:mornye/theme/app_motion.dart';
import 'package:mornye/theme/material_motion.dart';
import 'package:mornye/theme/player_artwork_theme.dart';
import 'package:mornye/utils/adaptive_layout.dart';
import 'package:mornye/utils/raster_snapshots.dart';
import 'package:mornye/widgets/desktop/desktop_window.dart'
    show desktopSoftwareRenderingFor;
import 'package:mornye/widgets/mornye_cover_effect.dart';
import 'package:mornye/widgets/mornye_moving_backdrop.dart';
import 'package:mornye/widgets/mornye_player_artwork.dart';
import 'package:mornye/widgets/mornye_player_background.dart';
import 'package:mornye/widgets/player_artwork.dart';
import 'package:mornye/widgets/player_title_shade.dart';
import 'package:mornye/widgets/player_track_crossfade.dart';
import 'package:mornye/widgets/up_next/up_next_stage.dart';

/// Full-screen cover style for the Material player: the cover fills the top
/// of the page edge to edge, then fades into a blurred copy of itself.
///
/// The blurred layer is tinted with the surface colour so titles, controls
/// and lyrics keep the same contrast as on the plain surface.
class MaterialPlayerBackdrop extends StatelessWidget {
  const MaterialPlayerBackdrop({
    super.key,
    required this.mediaItem,
    required this.colorScheme,
    required this.showArtwork,
    this.fadeStart = mediumFadeStart,
    this.wholeCover = false,
    this.movingBackground = false,
    this.playsMotionArtwork = false,
    this.videoUrl,
    this.resolvingVideo = false,
    this.onVideoError,
    this.titleTop,
  });

  /// Where the cover starts to fade at the medium Cover fade setting.
  static const mediumFadeStart = 0.72;

  /// How far the shade under the app bar reaches past it.
  static const barShadeTail = 32.0;

  /// A light shade that eases out across a bar of [height] and its tail:
  /// enough for white icons without darkening the top of the cover.
  static LinearGradient barShade(double height) => LinearGradient(
    begin: Alignment.topCenter,
    end: Alignment.bottomCenter,
    stops: [0, height / (height + barShadeTail), 1],
    colors: const [Color(0x40000000), Color(0x14000000), Color(0x00000000)],
  );

  final MediaItem mediaItem;
  final ColorScheme colorScheme;

  /// False behind lyrics, where only the blurred surface remains.
  final bool showArtwork;

  /// The share of the cover's height where it starts to fade into the blur.
  final double fadeStart;

  /// Keeps the cover square, with its sides, so it ends above the title.
  final bool wholeCover;

  /// Lets the cover's colours drift ([MaterialMovingBackdrop]) in place of
  /// the still blur.
  final bool movingBackground;

  /// Plays [videoUrl] in place of the sharp cover, which shows until the
  /// video is ready. The phone player sets it; desktop keeps a still cover.
  final bool playsMotionArtwork;

  /// Motion artwork for [playsMotionArtwork].
  final String? videoUrl;

  /// True while a newer [videoUrl] is still being looked up, so the current
  /// video keeps playing instead of dropping back to the still cover.
  final bool resolvingVideo;

  final VoidCallback? onVideoError;

  /// Where the title starts on the page, for the shade that keeps it
  /// readable on the cover ([PlayerTitleShade]). Null leaves the cover bare.
  final ValueListenable<double?>? titleTop;

  @override
  Widget build(BuildContext context) {
    final size = MediaQuery.sizeOf(context);
    final artUri = mediaItem.artUri?.toString();
    final background = movingBackground
        ? MaterialMovingBackdrop(
            artUri: artUri,
            surface: colorScheme.surface,
            behindMotionArtwork:
                showArtwork &&
                (playsMotionArtwork && videoUrl != null ||
                    mediaItem.extras?['trackArtworkAnimation'] != null),
          )
        : _BlurredCover(artUri: artUri, colorScheme: colorScheme);
    // Landscape and a foldable's two panes keep the sharp cover and its Hero
    // in the player.
    if (size.width > size.height || playerLandscape(size)) return background;
    final appBarHeight = MediaQuery.paddingOf(context).top + kToolbarHeight;
    // The cover and its shade fade together on the effects spring when the
    // lyrics cover them.
    final motion = AppMotion.effects(
      context,
      const AppMotionSpec(Duration.zero, Curves.linear),
    );
    // A skip fades the next cover in over this one, as the card cover does.
    // It fills the box edge to edge, so it fades without growing.
    final trackChange = playerTrackChangeMotion(context);
    final titleTop = this.titleTop;
    return Stack(
      fit: StackFit.expand,
      children: [
        background,
        Positioned(
          top: 0,
          left: 0,
          right: 0,
          // Taller than wide on phones: the sides are cropped so the cover
          // reaches down to the title, unless the whole cover is asked for.
          height: !wholeCover && size.width < size.height * 0.56
              ? size.height * 0.56
              : size.width.clamp(0.0, size.height * 0.62),
          child: AnimatedOpacity(
            opacity: showArtwork ? 1 : 0,
            duration: motion.duration,
            curve: motion.curve,
            child: Hero(
              tag: playerCoverHeroTag(context),
              createRectTween: NowPlayingRoute.coverFlightOf(context),
              // On the route's own time, as the surface moves.
              curve: Curves.linear,
              transitionOnUserGestures: true,
              placeholderBuilder: NowPlayingRoute.landingCover,
              // The flying cover must keep its fade in the route overlay.
              child: _FadedArtwork(
                shown: showArtwork,
                fadeStart: fadeStart,
                shade: titleTop == null
                    ? null
                    : PlayerTitleShade(
                        titleTop: titleTop,
                        color: colorScheme.surface,
                      ),
                // Stop both custom image animations and video behind lyrics.
                child: TickerMode(
                  enabled: showArtwork,
                  child: !playsMotionArtwork
                      ? PlayerArtwork(
                          artUri: artUri,
                          trackAnimation:
                              mediaItem.extras?['trackArtworkAnimation']
                                  as String?,
                          colorScheme: colorScheme,
                          cacheWidth: PlayerArtwork.transitionCacheWidth(
                            context,
                          ),
                          crossfade: trackChange,
                        )
                      : MornyePlayerArtwork(
                          mediaItem: mediaItem,
                          videoUrl: videoUrl,
                          resolvingVideo: resolvingVideo,
                          squareWhileLoading: false,
                          onError: onVideoError,
                          crossfade: trackChange,
                        ),
                ),
              ),
            ),
          ),
        ),
        // Keeps the status bar and app bar readable over bright covers.
        Positioned(
          top: 0,
          left: 0,
          right: 0,
          height: appBarHeight + MaterialPlayerBackdrop.barShadeTail,
          child: AnimatedOpacity(
            opacity: showArtwork ? 1 : 0,
            duration: motion.duration,
            curve: motion.curve,
            child: DecoratedBox(
              decoration: BoxDecoration(
                gradient: MaterialPlayerBackdrop.barShade(appBarHeight),
              ),
            ),
          ),
        ),
      ],
    );
  }
}

/// The cover whole down to [fadeStart] of its height, then fading out.
LinearGradient _fade(double fadeStart, double strength) => mornyeEasedGradient(
  Colors.white,
  Colors.white.withValues(alpha: 1 - strength),
  start: fadeStart,
);

/// Top of the band [_fade] changes: a whole device pixel at least one pixel
/// above the first faded row, so a row the edge crosses is unfaded on
/// either side of it.
double _fadeTop(double height, double fadeStart, double devicePixelRatio) {
  final row = (height * fadeStart * devicePixelRatio).floorToDouble() - 1;
  return math.max(0.0, row) / devicePixelRatio;
}

/// The cover faded out by [_fade]. Only the faded band goes through an
/// offscreen mask; a second copy of the same artwork, sharing its decode,
/// draws the rows above it directly.
class _FadedArtwork extends StatelessWidget {
  const _FadedArtwork({
    required this.shown,
    required this.fadeStart,
    required this.shade,
    required this.child,
  });

  /// False behind lyrics, where Up next has no cover to fold.
  final bool shown;

  final double fadeStart;
  final PlayerTitleShade? shade;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final devicePixelRatio = MediaQuery.devicePixelRatioOf(context);
    final shade = this.shade;
    final child = shade == null
        ? this.child
        : PlayerTitleShaded(
            shade: shade,
            fadeStart: fadeStart,
            child: this.child,
          );
    final cover = Stack(
      fit: StackFit.passthrough,
      children: [
        ClipRect(
          clipper: _AboveFade(fadeStart, devicePixelRatio),
          child: child,
        ),
        ExcludeSemantics(
          child: _FadeBand(
            fadeStart: fadeStart,
            devicePixelRatio: devicePixelRatio,
            child: child,
          ),
        ),
      ],
    );
    // The phone player moves and clips the cover every frame. Keep its
    // fade inside that transform so only changes to the artwork repaint it.
    return UpNextPart(
      role: UpNextPartRole.cover,
      shown: shown,
      fadeStart: fadeStart,
      shade: shade,
      pictureWidth: PlayerArtwork.transitionCacheWidth(context),
      child: PlayerMorphPart(
        role: PlayerMorphRole.cover,
        child: playerGrowsByParts(context)
            ? RepaintBoundary(child: cover)
            : cover,
      ),
    );
  }
}

class _AboveFade extends CustomClipper<Rect> {
  const _AboveFade(this.fadeStart, this.devicePixelRatio);

  final double fadeStart;
  final double devicePixelRatio;

  @override
  Rect getClip(Size size) => Rect.fromLTRB(
    0,
    0,
    size.width,
    _fadeTop(size.height, fadeStart, devicePixelRatio),
  );

  @override
  bool shouldReclip(_AboveFade oldClipper) =>
      oldClipper.fadeStart != fadeStart ||
      oldClipper.devicePixelRatio != devicePixelRatio;
}

class _FadeBand extends SingleChildRenderObjectWidget {
  const _FadeBand({
    required this.fadeStart,
    required this.devicePixelRatio,
    required super.child,
  });

  final double fadeStart;
  final double devicePixelRatio;

  /// The mini player's cover has no fade: it comes and goes on the way.
  static double _strengthOf(BuildContext context) =>
      (PlayerCoverFlight.toPlayerOf(context) ?? 1).clamp(0.0, 1.0);

  @override
  RenderObject createRenderObject(BuildContext context) =>
      _RenderFadeBand(fadeStart, devicePixelRatio, _strengthOf(context));

  @override
  void updateRenderObject(BuildContext context, _RenderFadeBand renderObject) =>
      renderObject
        ..fadeStart = fadeStart
        ..devicePixelRatio = devicePixelRatio
        ..strength = _strengthOf(context);
}

/// Paints its child from [_fadeTop] down, masked by [_fade] laid over the
/// whole box, so the mask's offscreen layer spans only that band.
class _RenderFadeBand extends RenderProxyBox {
  _RenderFadeBand(this._fadeStart, this._devicePixelRatio, this._strength);

  double _fadeStart;
  set fadeStart(double value) {
    if (value == _fadeStart) return;
    _fadeStart = value;
    markNeedsPaint();
  }

  double _strength;
  set strength(double value) {
    if (value == _strength) return;
    _strength = value;
    markNeedsPaint();
  }

  double _devicePixelRatio;
  set devicePixelRatio(double value) {
    if (value == _devicePixelRatio) return;
    _devicePixelRatio = value;
    markNeedsPaint();
  }

  final _clip = LayerHandle<ClipRectLayer>();

  @override
  ShaderMaskLayer? get layer => super.layer as ShaderMaskLayer?;

  @override
  bool get alwaysNeedsCompositing => child != null;

  @override
  void paint(PaintingContext context, Offset offset) {
    final child = this.child;
    if (child == null) {
      layer = null;
      _clip.layer = null;
      return;
    }
    final top = _fadeTop(size.height, _fadeStart, _devicePixelRatio);
    final band = Rect.fromLTRB(0, top, size.width, size.height);
    // A hard clip can keep the last row while an antialiased mask ending
    // at the same fractional pixel leaves part of the video showing.
    // Extend only the transparent end of the mask past the clip.
    final mask = Rect.fromLTRB(
      0,
      top,
      size.width,
      size.height + 1 / _devicePixelRatio,
    );
    // The layer draws the shader from the band's corner, so the gradient's
    // box starts above it, where the cover's box starts.
    layer = (layer ?? ShaderMaskLayer())
      ..shader = _fade(
        _fadeStart,
        _strength,
      ).createShader(Rect.fromLTWH(0, -top, size.width, size.height))
      ..maskRect = mask.shift(offset)
      ..blendMode = BlendMode.dstIn;
    context.pushLayer(layer!, (context, offset) {
      _clip.layer = context.pushClipRect(
        child.needsCompositing,
        offset,
        band,
        super.paint,
        oldLayer: _clip.layer,
      );
    }, offset);
  }

  @override
  void dispose() {
    _clip.layer = null;
    super.dispose();
  }
}

/// How much of the surface colour lies over the cover's colours, so labels in
/// the scheme keep their contrast on any cover.
const _tint = 0.72;

/// The Moving background setting in the Material player: the cover's colours
/// drift under the surface tint while music plays, with either cover style.
/// A song without a cover leaves the plain surface.
class MaterialMovingBackdrop extends ConsumerWidget {
  const MaterialMovingBackdrop({
    super.key,
    required this.artUri,
    required this.surface,
    this.behindMotionArtwork = false,
  });

  final String? artUri;

  /// A video or animated cover takes priority over the extra drift.
  final bool behindMotionArtwork;

  /// The scheme's surface, which the page background follows.
  final Color surface;

  @override
  Widget build(BuildContext context, WidgetRef ref) => Stack(
    fit: StackFit.expand,
    children: [
      PlayerArtworkSurface(surface: surface),
      MornyeMovingBackdrop(
        artUri: artUri,
        visible: true,
        moving:
            artUri != null &&
            MaterialMotionScope.allows(
              context,
              behindMotionArtwork &&
                      ref.watch(
                        settingsProvider.select((s) => s.motionArtworkEnabled),
                      )
                  ? MaterialMotionTier.flagship
                  : MaterialMotionTier.high,
            ) &&
            !desktopSoftwareRenderingFor(context) &&
            !ref.watch(calmAnimationsProvider(MotionArea.player)) &&
            ref.watch(playbackPlayingProvider) &&
            !ref.watch(playbackLoadingProvider),
        shaded: false,
        songChange: playerTrackChangeMotion(context),
      ),
      PlayerArtworkSurface(surface: surface, opacity: _tint),
    ],
  );
}

/// The blurred cover, drawn once into an image so a playing track does not
/// blur the whole screen again on every frame. The surface under it and the
/// tint over it stay live layers, so the artwork scheme moving to the next
/// track's colours never draws the blur again. A new cover's blur fades in
/// over the previous one with the track change. While a window resize goes
/// on, the previous blur stretches over the box until the size settles.
class _BlurredCover extends StatefulWidget {
  const _BlurredCover({required this.artUri, required this.colorScheme});

  final String? artUri;
  final ColorScheme colorScheme;

  @override
  State<_BlurredCover> createState() => _BlurredCoverState();
}

class _BlurredCoverState extends MornyeCoverEffectState<_BlurredCover>
    with SingleTickerProviderStateMixin {
  static const _sigma = 48.0;

  @override
  String? get coverSource => widget.artUri;

  @override
  bool get stillCover => true;

  ui.Image? _blur;
  Object? _blurInputs;

  /// The size [_blur] was drawn for. Null draws it again at the next layout.
  Size? _blurSize;

  /// Draws [_blur] again once a resize has settled; until then the previous
  /// blur is stretched over the box.
  Timer? _resizeSettle;
  static const _resizeSettleDelay = Duration(milliseconds: 150);

  /// The previous cover's blur, kept under the new one while it fades in.
  ui.Image? _outgoing;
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
    resolveCover();
  }

  @override
  void surfaceReady({required bool redraw}) {
    setState(() {
      if (redraw) _blurSize = null;
    });
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _motion = playerTrackChangeMotion(context);
    if (!coverVisible) _resizeSettle?.cancel();
    if (!coverVisible || _motion.duration == Duration.zero) {
      _finishFade();
    }
  }

  @override
  void didUpdateWidget(_BlurredCover oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.artUri != widget.artUri) resolveCover();
  }

  @override
  void coverChanged(ImageInfo? art) {
    setState(() {
      if (art == null) {
        _finishFade();
        _blur?.dispose();
        _blur = _blurInputs = null;
        return;
      }
      // The first cover, and any cover under reduced motion, swaps at once.
      final previous = _blur;
      if (previous == null || _motion.duration == Duration.zero) return;
      _outgoing?.dispose();
      _outgoing = previous;
      _blur = _blurInputs = null;
      _fade
        ..duration = _motion.duration
        ..forward(from: 0);
    });
  }

  void _dropOutgoing() {
    _outgoing?.dispose();
    _outgoing = null;
  }

  void _finishFade() {
    if (_outgoing == null) return;
    _dropOutgoing();
    _fade.value = 1;
  }

  @override
  void dispose() {
    _resizeSettle?.cancel();
    _fade.dispose();
    _blur?.dispose();
    _outgoing?.dispose();
    super.dispose();
  }

  /// Scale the blur and the buffer together so the radius remains 48 dp.
  static ui.Image _render(ui.Image art, Size size, double scale) {
    final width = math.max(1, (size.width * scale).ceil());
    final height = math.max(1, (size.height * scale).ceil());
    final rect = Rect.fromLTWH(0, 0, width.toDouble(), height.toDouble());
    final sigma = _sigma * scale;
    final recorder = ui.PictureRecorder();
    final canvas = Canvas(recorder)
      ..saveLayer(
        rect,
        Paint()
          ..imageFilter = ui.ImageFilter.blur(sigmaX: sigma, sigmaY: sigma),
      );
    paintImage(
      canvas: canvas,
      rect: rect,
      image: art,
      fit: BoxFit.cover,
      filterQuality: FilterQuality.low,
    );
    canvas.restore();
    final picture = recorder.endRecording();
    try {
      return picture.toImageSync(width, height);
    } finally {
      picture.dispose();
    }
  }

  /// Whether the blur drawn for [drawn] can stand in for [size] while a
  /// window resize goes on: the box keeps about its shape.
  static bool _stretches(Size drawn, Size size) {
    if (drawn.isEmpty || size.isEmpty) return false;
    final change = size.aspectRatio / drawn.aspectRatio;
    return change > 0.8 && change < 1.25;
  }

  void _settleResize() {
    if (mounted) setState(() => _blurSize = null);
  }

  static final _liveBlur = ui.ImageFilter.blur(sigmaX: _sigma, sigmaY: _sigma);

  Widget _liveCover() => ImageFiltered(
    imageFilter: _liveBlur,
    child: PlayerArtwork(
      artUri: widget.artUri,
      colorScheme: widget.colorScheme,
      cacheWidth: coverWidth,
    ),
  );

  static const _artOpacity = AlwaysStoppedAnimation<double>(1 - _tint);

  static Widget _image(ui.Image? image, {Animation<double>? opacity}) =>
      RawImage(
        image: image,
        opacity: opacity,
        fit: BoxFit.fill,
        filterQuality: FilterQuality.low,
      );

  @override
  Widget build(BuildContext context) {
    final surface = widget.colorScheme.surface;
    final art = coverArt?.image;
    final opaque = PlayerArtworkSurface.staysOpaque(context, surface);
    Widget tinted(Widget layer) => Stack(
      fit: StackFit.expand,
      children: [
        PlayerArtworkSurface(surface: surface),
        layer,
        PlayerArtworkSurface(surface: surface, opacity: _tint),
      ],
    );
    if (art == null) {
      if (!coverVisible || !hasCoverStream) {
        final background = PlayerArtworkSurface(surface: surface);
        return opaque ? background : tinted(background);
      }
      return tinted(_liveCover());
    }
    // At most a quarter of the physical resolution. The lower caps keep
    // both buffers small during a crossfade on a dense display.
    final quarter = MediaQuery.devicePixelRatioOf(context) / 4;
    final scale = switch (MaterialMotionScope.deviceOf(context)) {
      MaterialMotionTier.low => math.min(quarter, .375),
      MaterialMotionTier.mid => math.min(quarter, .5),
      _ => quarter,
    };
    return LayoutBuilder(
      builder: (context, constraints) {
        final size = constraints.biggest;
        final inputs = (art, scale);
        final drawn = _blurSize;
        final stale =
            inputs != _blurInputs || drawn == null || !_stretches(drawn, size);
        if (stale && (!coverVisible || !RasterSnapshots.ready)) {
          // Drawn once the surface shows the app.
          if (_blur == null) {
            return coverVisible
                ? tinted(_liveCover())
                : PlayerArtworkSurface(surface: surface);
          }
        } else if (stale) {
          _resizeSettle?.cancel();
          _blur?.dispose();
          _blur = _render(art, size, scale);
          _blurInputs = inputs;
          _blurSize = size;
        } else {
          _resizeSettle?.cancel();
          if (coverVisible && size != drawn) {
            _resizeSettle = Timer(_resizeSettleDelay, _settleResize);
          }
        }
        final outgoing = _outgoing;
        // The opaque surface and the tint are the same color. Drawing the
        // blur at the remaining opacity gives the same blend, including at
        // transparent edges, without painting over the whole screen again.
        if (outgoing == null && opaque) {
          return PlayerArtworkSurface(
            surface: surface,
            child: _image(_blur, opacity: _artOpacity),
          );
        }
        // While two covers mix, tint the result once, after the crossfade.
        if (outgoing == null) return tinted(_image(_blur));
        return tinted(
          Stack(
            fit: StackFit.expand,
            children: [
              _image(outgoing),
              FadeTransition(
                opacity: _fade.drive(CurveTween(curve: _motion.curve)),
                child: _image(_blur),
              ),
            ],
          ),
        );
      },
    );
  }
}
