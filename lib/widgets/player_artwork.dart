import 'dart:async';
import 'dart:math' as math;

import 'package:cached_network_image/cached_network_image.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter/scheduler.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:mornye/providers/settings_provider.dart';
import 'package:mornye/services/cover_cache_manager.dart';
import 'package:mornye/services/cover_store.dart';
import 'package:mornye/theme/app_motion.dart';
import 'package:mornye/theme/material_motion.dart';
import 'package:mornye/utils/cover_art_utils.dart';
import 'package:mornye/widgets/app_icon.dart';
import 'package:mornye/widgets/cached_cover_image.dart';

class PlayerArtwork extends StatelessWidget {
  /// Shared decode for the mini player and the full player's blurred cover.
  static const miniCacheWidth = 132;

  static const _grownFrom = 0.94;

  /// An HTTP(S) URL, file URI, absolute local artwork path, or `network://`
  /// cover reference.
  final String? artUri;
  final String? trackAnimation;
  final ColorScheme colorScheme;
  final int? cacheWidth;
  final double iconSize;

  /// Fades a new cover in over the previous one once the new image has a
  /// frame, so a track change never shows an empty or half-decoded cover.
  /// Null, a zero duration or reduced motion swap the cover at once.
  final AppMotionSpec? crossfade;

  /// With [crossfade], the new cover also grows from 0.94 on this motion
  /// while it fades in.
  final AppMotionSpec? crossfadeScale;

  /// A song file on this device whose own artwork shows when [artUri] is
  /// missing or cannot load. Not read with [crossfade].
  final String? songFile;

  const PlayerArtwork({
    super.key,
    required this.artUri,
    this.trackAnimation,
    required this.colorScheme,
    this.cacheWidth,
    this.iconSize = 40,
    this.crossfade,
    this.crossfadeScale,
    this.songFile,
  });

  // A full-bleed cover is drawn about this tall against the screen's long side.
  static const _fullBleedHeight = 0.66;
  static const _transitionCacheMax = 2048;

  /// Also the largest size covers are stored at: a larger decode reads the
  /// original, often of 3000 pixels, for a barely sharper picture.
  static const _transitionCacheMaxBelowHigh = 1280;

  /// Share one full-size decode while artwork moves between player panels.
  /// A full-bleed cover is scaled to its box's height and cropped at the
  /// sides, so the decode must cover that height, not only the width.
  static int transitionCacheWidth(BuildContext context) {
    final size = MediaQuery.sizeOf(context);
    final side = math.max(
      size.shortestSide,
      size.longestSide * _fullBleedHeight,
    );
    return (side * MediaQuery.devicePixelRatioOf(context)).round().clamp(
      1,
      MaterialMotionScope.of(context).atLeast(MaterialMotionTier.high)
          ? _transitionCacheMax
          : _transitionCacheMaxBelowHigh,
    );
  }

  Widget _placeholder() => Container(
    color: colorScheme.surfaceContainerHighest,
    child: AppIcon(
      Icons.music_note,
      size: iconSize,
      color: colorScheme.onSurfaceVariant,
    ),
  );

  /// The mini player's own small decode of [uri], where it is at hand, to
  /// show until a large cover is decoded. Never fetched for this.
  Widget? _small(String? uri) {
    final width = cacheWidth;
    if (width == null || width <= miniCacheWidth) return null;
    final small = coverImageProvider(uri, cacheWidth: miniCacheWidth);
    // The key of a cover in memory is known at once.
    Object? key;
    unawaited(
      small
          ?.obtainKey(ImageConfiguration.empty)
          .then<void>((value) => key = value),
    );
    final cache = PaintingBinding.instance.imageCache;
    if (key == null || !cache.containsKey(key!)) return null;
    return Image(image: small!, fit: BoxFit.cover);
  }

  /// What shows when the cover cannot load: the artwork inside [songFile]
  /// when there is one, otherwise the placeholder.
  Widget _unavailable(Widget placeholder) {
    if (songFile == null) return placeholder;
    return EmbeddedCoverFallback(
      key: ValueKey(artUri),
      songFile: songFile,
      placeholder: placeholder,
      builder: (_, preview) => Image(
        image: coverImageProvider(preview, cacheWidth: cacheWidth)!,
        fit: BoxFit.cover,
        gaplessPlayback: true,
        errorBuilder: (_, _, _) => placeholder,
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final animation = trackAnimation;
    if (animation != null &&
        !MaterialMotionScope.reduced(context) &&
        TickerMode.valuesOf(context).enabled) {
      return Consumer(
        builder: (context, ref, _) {
          if (!ref.watch(
            settingsProvider.select((s) => s.motionArtworkEnabled),
          )) {
            return _still(context);
          }
          return Image(
            key: ValueKey(animation),
            image: coverImageProvider(animation, cacheWidth: cacheWidth)!,
            fit: BoxFit.cover,
            errorBuilder: (_, _, _) => _still(context),
          );
        },
      );
    }
    return _still(context);
  }

  Widget _still(BuildContext context) {
    final motion = crossfade;
    if (motion != null &&
        motion.duration > Duration.zero &&
        !MaterialMotionScope.reduced(context)) {
      return _ArtworkCrossfade(
        artUri: artUri,
        motion: motion,
        scale: crossfadeScale,
        builder: _layer,
      );
    }
    final placeholder = _placeholder();

    final uri = artUri;
    if (isHttpCoverUrl(uri)) {
      final fade = _LateCover.fadeOf(context);
      return CachedNetworkImage(
        imageUrl: uri!,
        cacheKey: coverCacheKey(uri, width: cacheWidth),
        fit: BoxFit.cover,
        cacheManager: CoverCacheManager.instance,
        memCacheWidth: cacheWidth,
        fadeInDuration: Duration.zero,
        fadeOutDuration: fade.duration,
        fadeOutCurve: fade.curve,
        useOldImageOnUrlChange: true,
        placeholder: (_, _) => _small(uri) ?? placeholder,
        errorWidget: (_, _, _) => _unavailable(placeholder),
      );
    }
    final image = coverImageProvider(uri, cacheWidth: cacheWidth);
    if (image == null) {
      return CoverStore.fetches(uri)
          ? pendingCover(uri, placeholder: placeholder, builder: build)
          : _unavailable(placeholder);
    }
    return Image(
      image: image,
      fit: BoxFit.cover,
      gaplessPlayback: true,
      // The previous cover stays over it where there is one.
      frameBuilder: (_, child, frame, synchronous) {
        final small = frame == null && !synchronous ? _small(uri) : null;
        return _LateCover(
          shown: frame != null || synchronous,
          waiting: small,
          child: child,
        );
      },
      errorBuilder: (_, _, _) => _unavailable(placeholder),
    );
  }

  /// One cover of a crossfade. [onShown] runs once it shows something final:
  /// its first frame, an error or the placeholder of a cover without image.
  /// The [first] one has no cover to fade over, only its own placeholder.
  Widget _layer(
    BuildContext context,
    String? uri,
    VoidCallback onShown, {
    required bool first,
  }) {
    final placeholder = _placeholder();
    final image = coverImageProvider(uri, cacheWidth: cacheWidth);
    if (image == null) {
      if (!CoverStore.fetches(uri)) onShown();
      return pendingCover(
        uri,
        placeholder: placeholder,
        builder: (context) => _layer(context, uri, onShown, first: first),
      );
    }
    return Image(
      image: image,
      fit: BoxFit.cover,
      gaplessPlayback: true,
      frameBuilder: (_, child, frame, synchronous) {
        final shown = frame != null || synchronous;
        if (shown) onShown();
        final waiting = shown ? null : _small(uri) ?? placeholder;
        if (!first) return waiting ?? child;
        return _LateCover(shown: shown, waiting: waiting, child: child);
      },
      errorBuilder: (_, _, _) {
        onShown();
        return placeholder;
      },
    );
  }
}

/// Fades a cover in when it was not at hand in its first frame, over what
/// stood in for it. Later covers in the same place are not faded.
class _LateCover extends StatefulWidget {
  const _LateCover({
    required this.shown,
    required this.waiting,
    required this.child,
  });

  static AppMotionSpec fadeOf(BuildContext context) {
    if (MaterialMotionScope.reduced(context) ||
        !TickerMode.valuesOf(context).enabled) {
      return const AppMotionSpec(Duration.zero, Curves.linear);
    }
    return AppMotion.effectsFast(
      context,
      const AppMotionSpec(Duration(milliseconds: 150), Curves.easeOut),
    );
  }

  final bool shown;
  final Widget? waiting;
  final Widget child;

  @override
  State<_LateCover> createState() => _LateCoverState();
}

class _LateCoverState extends State<_LateCover>
    with SingleTickerProviderStateMixin {
  // A cover decoded before its first frame never needs a clock.
  late final AnimationController? _fade = widget.shown
      ? null
      : AnimationController(vsync: this);
  late Widget? _waiting = widget.waiting;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final fade = _fade;
    if (fade != null &&
        fade.isAnimating &&
        _LateCover.fadeOf(context).duration == Duration.zero) {
      _waiting = null;
      fade.value = 1;
    }
  }

  @override
  void didUpdateWidget(_LateCover oldWidget) {
    super.didUpdateWidget(oldWidget);
    _waiting = widget.waiting ?? _waiting;
    final fade = _fade;
    if (!widget.shown || fade == null || fade.value > 0 || fade.isAnimating) {
      return;
    }
    final motion = _LateCover.fadeOf(context);
    if (motion.duration == Duration.zero) {
      _waiting = null;
      fade.value = 1;
    } else {
      unawaited(
        fade
            .animateTo(1, duration: motion.duration, curve: motion.curve)
            .orCancel
            .then((_) {
              if (mounted) setState(() => _waiting = null);
            }, onError: (_) {}),
      );
    }
  }

  @override
  void dispose() {
    _fade?.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final fade = _fade;
    final done = fade == null || fade.isCompleted;
    final waiting = widget.waiting ?? (done ? null : _waiting);
    if (done && waiting == null) return widget.child;
    return Stack(
      alignment: Alignment.center,
      fit: StackFit.passthrough,
      children: [
        ?waiting,
        done
            ? widget.child
            : FadeTransition(opacity: fade, child: widget.child),
      ],
    );
  }
}

class _ArtworkLayer {
  _ArtworkLayer(
    this.uri,
    this.opacity, {
    this.swaps = false,
    this.first = false,
  });

  final String? uri;
  final AnimationController opacity;

  /// There was no cover before it.
  final bool first;

  /// Arrived while the crossfade was hidden: shows at once when it can.
  bool swaps;
  final key = UniqueKey();
  bool shown = false;
  // A return can start while the picture is still growing at full opacity.
  double fadeEnd = 0;
}

/// Keeps the previous cover under the new one until the new one has a frame,
/// then fades the new one in over it.
class _ArtworkCrossfade extends StatefulWidget {
  const _ArtworkCrossfade({
    required this.artUri,
    required this.motion,
    required this.scale,
    required this.builder,
  });

  final String? artUri;
  final AppMotionSpec motion;
  final AppMotionSpec? scale;
  final Widget Function(
    BuildContext,
    String?,
    VoidCallback onShown, {
    required bool first,
  })
  builder;

  @override
  State<_ArtworkCrossfade> createState() => _ArtworkCrossfadeState();
}

class _ArtworkCrossfadeState extends State<_ArtworkCrossfade>
    with TickerProviderStateMixin {
  /// Bottom to top. Going back to a visible cover can leave another one
  /// fading out over it. Keep the paint order while the mix reverses.
  late _ArtworkLayer _current = _ArtworkLayer(
    widget.artUri,
    _opacity(1),
    first: true,
  );
  late final _layers = [_current];

  /// Decode at most the opaque base and two covers fading over it.
  /// A fourth request waits without mounting an image.
  static const _maxLayers = 3;

  bool get _waiting => _layers.length > _maxLayers;

  /// One linear timeline per cover: the fade and the growth each run their
  /// own curve over their own share of it.
  Duration get _total {
    final scale = widget.scale?.duration ?? Duration.zero;
    return scale > widget.motion.duration ? scale : widget.motion.duration;
  }

  double _share(AppMotionSpec motion) {
    final total = _total.inMicroseconds;
    return total == 0 ? 1.0 : motion.duration.inMicroseconds / total;
  }

  Animation<double> _part(
    _ArtworkLayer layer,
    AppMotionSpec motion,
    double end,
  ) => layer.opacity.drive(
    CurveTween(curve: Interval(0, end, curve: motion.curve)),
  );

  Animation<double> _fade(_ArtworkLayer layer) => _part(
    layer,
    widget.motion,
    math.max(layer.fadeEnd, _share(widget.motion)),
  );

  AnimationController _opacity(double value) =>
      AnimationController(vsync: this, value: value, duration: _total);

  /// Whether the crossfade showed when it last checked. A cover that comes
  /// while it is hidden, as under the full player, or in the frame it shows
  /// again, swaps instead of fading in late.
  bool _onScreen = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _onScreen = TickerMode.valuesOf(context).enabled;
    // Image stops listening while hidden. The first frame on return can be
    // a decode started before the mini player went under the full player.
    if (!_onScreen) {
      _current.swaps = true;
      if (_current.shown && _layers.length > 1) {
        _settle();
      } else if (_waiting) {
        _makeRoom();
      }
    }
  }

  void _settle() {
    for (final layer in _layers) {
      if (layer != _current) layer.opacity.dispose();
    }
    _layers
      ..clear()
      ..add(_current);
    _current.opacity.value = 1;
  }

  @override
  void didUpdateWidget(_ArtworkCrossfade oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.artUri == _current.uri) return;
    // A cover that never showed is dropped, so rapid skips fade from the
    // last cover on screen rather than from a placeholder.
    if (!_layers.last.shown && _layers.length > 1) {
      _layers.removeLast().opacity.dispose();
    }
    for (final layer in _layers) {
      if (layer.uri != widget.artUri) continue;
      _current = layer;
      if (!layer.shown) {
        _showWhenUnavailable(layer);
      } else if (!_onScreen) {
        _settle();
      } else {
        _reveal(layer);
      }
      return;
    }
    _current = _ArtworkLayer(widget.artUri, _opacity(0), swaps: !_onScreen);
    _layers.add(_current);
    if (_waiting) {
      _makeRoom();
    } else {
      _showWhenUnavailable(_current);
    }
  }

  // Finish the smallest change first. At most a third of the mix needs
  // to leave before the next image can take its place. Never promote a
  // barely visible image to full opacity just because the stack is full.
  void _makeRoom() {
    final top = _fade(_layers[2]).value;
    final middle = _fade(_layers[1]).value;
    final visibleMiddle = (1 - top) * middle;
    final visibleBase = (1 - top) * (1 - middle);
    final least = math.min(top, math.min(visibleMiddle, visibleBase));
    final duration = _onScreen ? widget.motion.duration * least : Duration.zero;
    if (least == visibleBase) {
      _advance(_layers[1], duration: duration);
    } else {
      _retreat(_layers[least == top ? 2 : 1], duration: duration);
    }
  }

  /// Covers under a fully faded-in one no longer show.
  void _dropBelow(_ArtworkLayer layer) {
    final index = _layers.indexOf(layer);
    if (index <= 0 || index > _layers.indexOf(_current)) return;
    _discard(0, index);
  }

  void _discard(int start, int end) {
    setState(() {
      final wasWaiting = _waiting;
      for (final hidden in _layers.getRange(start, end)) {
        hidden.opacity.dispose();
      }
      _layers.removeRange(start, end);
      if (wasWaiting) _showWhenUnavailable(_current);
    });
  }

  /// A network cover the store cannot fetch never draws a frame: fade its
  /// placeholder in once the fetch fails, so the previous song's cover does
  /// not stay on screen.
  void _showWhenUnavailable(_ArtworkLayer layer) {
    final uri = layer.uri;
    if (!CoverStore.fetches(uri) || coverFilePath(uri) != null) return;
    void show([Object? _]) {
      if (!mounted || !identical(layer, _current)) return;
      _show(layer);
      SchedulerBinding.instance.ensureVisualUpdate();
    }

    unawaited(
      CoverStore.instance.file(uri).then((path) {
        if (path == null) show();
      }, onError: show),
    );
  }

  void _show(_ArtworkLayer layer) {
    if (layer.shown) return;
    layer.shown = true;
    // Runs during build: start the fade once this frame is done.
    SchedulerBinding.instance.addPostFrameCallback((_) {
      if (!mounted || !_layers.contains(layer)) return;
      if (layer == _current && layer.swaps) {
        setState(_settle);
        return;
      }
      _reveal(layer);
    });
  }

  void _reveal(_ArtworkLayer layer) {
    final index = _layers.indexOf(layer);
    if (index > _layers.indexOf(_current)) return;
    if (layer == _current) {
      for (final above in _layers.skip(index + 1)) {
        _retreat(above);
      }
    }
    _advance(layer);
  }

  void _retreat(_ArtworkLayer layer, {Duration? duration}) {
    final progress = layer.opacity.value;
    layer.fadeEnd = math.max(layer.fadeEnd, progress);
    final span = math.max(layer.fadeEnd, _share(widget.motion));
    duration ??= widget.motion.duration * (progress / span);
    layer.opacity.animateBack(0, duration: duration).whenCompleteOrCancel(() {
      if (!mounted || layer == _current) return;
      final index = _layers.indexOf(layer);
      if (index > 0 && layer.opacity.isDismissed) _discard(index, index + 1);
    });
  }

  void _advance(_ArtworkLayer layer, {Duration? duration}) {
    if (layer.opacity.isCompleted) return;
    layer.opacity.animateTo(1, duration: duration).whenCompleteOrCancel(() {
      if (!mounted || !_layers.contains(layer)) return;
      if (layer.opacity.isCompleted) _dropBelow(layer);
    });
  }

  @override
  void dispose() {
    for (final layer in _layers) {
      layer.opacity.dispose();
    }
    super.dispose();
  }

  Widget _build(BuildContext context, _ArtworkLayer layer) {
    Widget child = widget.builder(
      context,
      layer.uri,
      () => _show(layer),
      first: layer.first,
    );
    if (widget.scale case final scale?) {
      child = ScaleTransition(
        scale: _part(
          layer,
          scale,
          _share(scale),
        ).drive(Tween(begin: PlayerArtwork._grownFrom, end: 1.0)),
        child: child,
      );
    }
    return KeyedSubtree(
      key: layer.key,
      child: FadeTransition(opacity: _fade(layer), child: child),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Stack(
      fit: StackFit.expand,
      children: [
        for (final layer in _layers.take(_maxLayers)) _build(context, layer),
      ],
    );
  }
}
