import 'dart:async';
import 'dart:ui' as ui;

import 'package:material_ui/material_ui.dart';
import 'package:mornye/services/cover_store.dart';
import 'package:mornye/utils/raster_snapshots.dart';
import 'package:mornye/widgets/cached_cover_image.dart';
import 'package:mornye/widgets/cover_poster.dart';
import 'package:mornye/widgets/player_artwork.dart';

/// Keeps a cover decode alive while its effect draws from it. The effect
/// chooses when to request a decode and how to replace its previous frame.
abstract class MornyeCoverEffectState<T extends StatefulWidget> extends State<T>
    with WidgetsBindingObserver {
  String? get coverSource;
  int get coverWidth => PlayerArtwork.miniCacheWidth;

  /// A backdrop keeps one frame per cover. The sharp artwork can play
  /// the same decode independently.
  bool get stillCover => false;

  void coverChanged(ImageInfo? image);
  void surfaceReady({required bool redraw});

  late final _listener = ImageStreamListener(
    _setArt,
    onError: (_, _) => _setArt(null, false),
  );
  ImageStream? _stream;
  CoverPoster? _poster;
  ImageInfo? _art;
  bool _covered = false;
  bool _redrawOnSurface = false;

  ImageInfo? get coverArt => _art;
  bool get coverVisible => !_covered;
  bool get hasCoverStream => _stream != null || _poster?.decoding == true;
  ImageStreamCompleter? get coverDecode => _stream?.completer;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    RasterSnapshots.readiness.addListener(_snapshotsChanged);
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (!stillCover) return;
    final covered = !TickerMode.valuesOf(context).enabled;
    if (_covered == covered) return;
    _covered = covered;
    final poster = _poster;
    if (poster == null) {
      resolveCover();
    } else if (covered) {
      poster.pause();
    } else {
      poster.listen();
    }
    if (!covered && _redrawOnSurface) _snapshotsChanged();
  }

  void _unlisten() {
    _stream?.removeListener(_listener);
    _stream = null;
    _poster?.dispose();
    _poster = null;
  }

  /// A cover still being fetched is requested once more when stored.
  void resolveCover({bool stored = false}) {
    _unlisten();
    _covered =
        stillCover && !TickerMode.getValuesNotifier(context).value.enabled;
    if (_covered) return;
    final source = coverSource;
    final provider = coverImageProvider(source, cacheWidth: coverWidth);
    if (provider != null) {
      if (stillCover) {
        final poster = _poster = CoverPoster(
          provider,
          onImage: _setArt,
          onError: () => _setArt(null, false),
        );
        poster.listen();
      } else {
        final stream = _stream = provider.resolve(ImageConfiguration.empty);
        stream.addListener(_listener);
      }
      return;
    }
    _setArt(null, false);
    if (stored || !CoverStore.fetches(source)) return;
    unawaited(_whenStored(source!));
  }

  Future<void> _whenStored(String source) async {
    try {
      if (await CoverStore.instance.file(source) == null) return;
    } catch (_) {
      return;
    }
    if (mounted && !_covered && coverSource == source) {
      resolveCover(stored: true);
    }
  }

  void _setArt(ImageInfo? art, bool _) {
    if (!mounted || _covered || (art == null && _art == null)) {
      art?.dispose();
      return;
    }
    if (stillCover && _art != null && art != null && art.isCloneOf(_art!)) {
      art.dispose();
      return;
    }
    if (stillCover && RasterSnapshots.ready) _redrawOnSurface = false;
    _art?.dispose();
    _art = art;
    coverChanged(art);
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    // A hidden surface may lose its GPU context. Keep the old frame until
    // the surface can safely draw a replacement.
    if (state != AppLifecycleState.resumed || !mounted) return;
    if (RasterSnapshots.ready && !_covered) {
      surfaceReady(redraw: true);
    } else {
      _redrawOnSurface = true;
    }
  }

  void _snapshotsChanged() {
    if (!RasterSnapshots.ready || !mounted) return;
    if (_covered) {
      _redrawOnSurface = true;
      return;
    }
    final redraw = _redrawOnSurface;
    _redrawOnSurface = false;
    surfaceReady(redraw: redraw);
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    RasterSnapshots.readiness.removeListener(_snapshotsChanged);
    _unlisten();
    _art?.dispose();
    super.dispose();
  }
}

/// Keep the same opacity animation across rebuilds so an unchanged cover
/// does not invalidate a paused painter or reattach its image listener.
class MornyeCoverFade extends AnimationController {
  MornyeCoverFade({required super.vsync}) : super(value: 1);

  Curve? _curve;
  late Animation<double> _progress;

  Animation<double> progress(Curve curve) {
    if (_curve != curve) {
      _curve = curve;
      _progress = drive(CurveTween(curve: curve));
    }
    return _progress;
  }
}

/// Blur the cover and its reflection together, then mask the result so the
/// sharp cover above it still shows through the start of the fade.
void paintCoverBlur(
  Canvas canvas,
  Rect bounds, {
  required double sigmaX,
  required double sigmaY,
  required Shader mask,
  required VoidCallback draw,
}) {
  canvas
    ..saveLayer(bounds, Paint())
    ..clipRect(bounds)
    ..saveLayer(
      bounds,
      Paint()
        ..imageFilter = ui.ImageFilter.blur(
          sigmaX: sigmaX,
          sigmaY: sigmaY,
          tileMode: TileMode.clamp,
        ),
    )
    ..clipRect(bounds);
  draw();
  canvas
    ..restore()
    ..drawRect(
      bounds,
      Paint()
        ..blendMode = BlendMode.dstIn
        ..shader = mask,
    )
    ..restore();
}

ui.Image finishCoverImage(ui.PictureRecorder recorder, int width, int height) {
  final picture = recorder.endRecording();
  try {
    return picture.toImageSync(width, height);
  } finally {
    picture.dispose();
  }
}
