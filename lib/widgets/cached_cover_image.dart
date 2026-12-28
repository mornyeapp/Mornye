import 'dart:async';
import 'dart:io';
import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:material_ui/material_ui.dart';
import 'package:cached_network_image/cached_network_image.dart';
import 'package:path/path.dart' as p;
import 'package:mornye/services/cover_cache_manager.dart';
import 'package:mornye/services/cover_store.dart';
import 'package:mornye/services/downloaded_embedded_cover_resolver.dart';
import 'package:mornye/services/song_file_ahead.dart';
import 'package:mornye/theme/app_motion.dart';
import 'package:mornye/theme/cover_palette.dart';
import 'package:mornye/theme/material_motion.dart';
import 'package:mornye/theme/mornye_theme.dart';
import 'package:mornye/utils/android_tv.dart';
import 'package:mornye/utils/cover_art_utils.dart';
import 'package:mornye/utils/desktop_platform.dart';
import 'package:mornye/utils/image_cache_utils.dart';
import 'package:mornye/utils/string_utils.dart';
import 'package:mornye/widgets/expressive_pressable.dart';

class CachedCoverImage extends StatelessWidget {
  static const int _defaultMinCacheExtent = 64;
  static const int _defaultMaxCacheExtent = 512;

  final String imageUrl;
  final double? width;
  final double? height;
  final BoxFit fit;
  final Alignment alignment;
  final int? memCacheWidth;
  final int? memCacheHeight;
  final Widget Function(BuildContext, String, Object)? errorWidget;
  final Widget Function(BuildContext, String)? placeholder;
  final BorderRadius? borderRadius;

  /// How long a cover fades in once it decodes. Null fades it on the fast
  /// effects spring of the app's style, except under reduced motion or
  /// while its list flings. Zero keeps the cut (player artwork).
  /// A cover already in the memory cache never fades: octo_image shows a
  /// synchronous hit at once, so scrolling back does not fade it again.
  final Duration? fadeInDuration;
  final Duration fadeOutDuration;

  static const _fadeIn = AppMotionSpec(
    Duration(milliseconds: 150),
    Curves.easeOut,
  );

  const CachedCoverImage({
    super.key,
    required this.imageUrl,
    this.width,
    this.height,
    this.fit = BoxFit.cover,
    this.alignment = Alignment.center,
    this.memCacheWidth,
    this.memCacheHeight,
    this.errorWidget,
    this.placeholder,
    this.borderRadius,
    this.fadeInDuration,
    this.fadeOutDuration = Duration.zero,
  });

  /// The fade a cover building in [context] gets once it decodes.
  AppMotionSpec _fade(BuildContext context) {
    if (MediaQuery.disableAnimationsOf(context)) {
      return const AppMotionSpec(Duration.zero, Curves.linear);
    }
    final explicit = fadeInDuration;
    if (explicit != null) return AppMotionSpec(explicit, Curves.easeIn);
    return _softFade(context);
  }

  static AppMotionSpec _softFade(BuildContext context) {
    if (MediaQuery.disableAnimationsOf(context)) {
      return const AppMotionSpec(Duration.zero, Curves.linear);
    }
    // A fast fling builds many cells at once; their covers cut in rather
    // than stacking opacity layers into the scroll frames. A shelf scrolls
    // across while the page flings down, so ask the vertical list too.
    if (Scrollable.recommendDeferredLoadingForContext(context) ||
        Scrollable.recommendDeferredLoadingForContext(
          context,
          axis: Axis.vertical,
        )) {
      return const AppMotionSpec(Duration.zero, Curves.linear);
    }
    return AppMotion.effectsFast(context, _fadeIn);
  }

  @override
  Widget build(BuildContext context) {
    if (width != null ||
        height != null ||
        memCacheWidth != null ||
        memCacheHeight != null) {
      return _buildImage(context, const BoxConstraints());
    }
    // Grid cells size their children through constraints rather than explicit
    // width/height. Use those bounds for decoding as well as explicit sizes.
    return settledDecodeLayout(_buildImage);
  }

  Widget _buildImage(BuildContext context, BoxConstraints constraints) {
    var autoMemCacheWidth =
        memCacheWidth ??
        (memCacheHeight == null
            ? cacheExtentForLogicalSize(context, width)
            : null);
    // ResizeImage stretches the decoded bitmap when both axes are supplied.
    // Keep one decode axis so BoxFit can crop the original proportions.
    var autoMemCacheHeight = autoMemCacheWidth == null
        ? memCacheHeight ?? cacheExtentForLogicalSize(context, height)
        : null;
    if (autoMemCacheWidth == null && autoMemCacheHeight == null) {
      // Infer one axis to preserve the source aspect ratio and respect any
      // explicit decode override used by large artwork/header consumers.
      autoMemCacheWidth = cacheExtentForLogicalSize(
        context,
        constraints.maxWidth,
      );
      if (autoMemCacheWidth == null) {
        autoMemCacheHeight = cacheExtentForLogicalSize(
          context,
          constraints.maxHeight,
        );
      }
    }
    final fade = _fade(context);
    // octo_image stacks the placeholder over the cover. Dissolving the
    // placeholder off the decoded cover avoids fading the cover in over
    // the page, which would flash the page between the two.
    final dissolve = fadeInDuration == null && placeholder != null;
    final image = CachedNetworkImage(
      imageUrl: imageUrl,
      cacheKey: coverCacheKey(
        imageUrl,
        width: autoMemCacheWidth,
        height: autoMemCacheHeight,
      ),
      width: width,
      height: height,
      fit: fit,
      alignment: alignment,
      memCacheWidth: autoMemCacheWidth,
      memCacheHeight: autoMemCacheHeight,
      cacheManager: CoverCacheManager.instance,
      fadeInDuration: dissolve ? Duration.zero : fade.duration,
      fadeInCurve: fade.curve,
      fadeOutDuration: dissolve ? fade.duration : fadeOutDuration,
      fadeOutCurve: dissolve ? fade.curve : Curves.easeOut,
      useOldImageOnUrlChange: true,
      filterQuality: FilterQuality.low,
      errorWidget: errorWidget,
      placeholder: placeholder,
    );

    if (borderRadius != null) {
      return ClipRRect(borderRadius: borderRadius!, child: image);
    }

    return image;
  }

  /// A detail page can use the card's exact decode as its preview.
  static int? cacheExtentForLogicalSize(BuildContext context, double? size) {
    if (size == null || !size.isFinite || size <= 0) return null;
    final dpr = MediaQuery.devicePixelRatioOf(
      context,
    ).clamp(1.0, 3.0).toDouble();
    return (size * dpr)
        .round()
        .clamp(_defaultMinCacheExtent, _defaultMaxCacheExtent)
        .toInt();
  }
}

/// Like the album page, prefer the song's own picture over the one saved
/// at download time. Keep the latter available while reading the file.
class DownloadedAlbumCover extends StatelessWidget {
  const DownloadedAlbumCover({
    super.key,
    required this.songFile,
    required this.storedCover,
    required this.placeholder,
    this.cacheWidth,
    this.localCacheExtent,
  });

  final String? songFile;
  final String? storedCover;
  final WidgetBuilder placeholder;
  final int? cacheWidth;
  final int? localCacheExtent;

  @override
  Widget build(BuildContext context) {
    Widget image(String url, {WidgetBuilder? unavailable}) =>
        LocalOrNetworkCoverImage(
          url: url,
          placeholder: placeholder,
          unavailable: unavailable,
          localCacheWidth: localCacheExtent ?? cacheWidth,
          localCacheHeight: localCacheExtent,
          networkCacheWidth: cacheWidth,
        );

    final stored = storedCover?.trim() ?? '';
    final fallback = stored.isEmpty ? placeholder(context) : image(stored);
    if (!DownloadedEmbeddedCoverResolver.isLocalSource(songFile)) {
      return fallback;
    }
    return EmbeddedCoverFallback(
      songFile: songFile,
      cacheWidth: listCoverSize,
      placeholder: fallback,
      builder: (_, preview) => image(preview, unavailable: (_) => fallback),
    );
  }
}

/// Renders a stored cover string in any form: an http(s) URL as a cached
/// network image, an absolute path or `file://` URI from disk, and other
/// forms as the shared [placeholder], which also serves the local error
/// state, the local not-ready frame, and the network placeholder/error
/// states alike.
class LocalOrNetworkCoverImage extends StatelessWidget {
  final String url;
  final double? width;
  final double? height;
  final BoxFit fit;
  final BorderRadius? borderRadius;
  final int? localCacheWidth;

  /// A known local crop height, in pixels. With a width, fits the original
  /// aspect ratio to both bounds at decode time.
  final int? localCacheHeight;
  final int? networkCacheWidth;
  final Duration? fadeInDuration;
  final Duration fadeOutDuration;
  final String Function(String)? urlTransform;
  final Widget Function(BuildContext) placeholder;

  /// Shows when the cover cannot load, instead of [placeholder].
  final WidgetBuilder? unavailable;

  /// A song file on this device whose own artwork shows when [url] cannot
  /// load, as a web cover that is not cached while offline.
  final String? songFile;

  /// Looks up [songFile] when the cover cannot load and none was given.
  final Future<String?> Function()? findSongFile;

  const LocalOrNetworkCoverImage({
    super.key,
    required this.url,
    this.width,
    this.height,
    this.fit = BoxFit.cover,
    this.borderRadius,
    this.localCacheWidth,
    this.localCacheHeight,
    this.networkCacheWidth,
    this.fadeInDuration,
    this.fadeOutDuration = Duration.zero,
    this.urlTransform,
    required this.placeholder,
    this.unavailable,
    this.songFile,
    this.findSongFile,
  });

  /// What shows when the cover cannot load: the song file's artwork when
  /// there is a song file, otherwise [unavailable] or [placeholder].
  Widget _unavailable(BuildContext context) {
    final none = unavailable ?? placeholder;
    if (songFile == null && findSongFile == null) return none(context);
    return EmbeddedCoverFallback(
      key: ValueKey(url),
      songFile: songFile,
      findSongFile: findSongFile,
      placeholder: none(context),
      cacheWidth: localCacheWidth ?? networkCacheWidth,
      builder: (_, preview) => LocalOrNetworkCoverImage(
        url: preview,
        width: width,
        height: height,
        fit: fit,
        localCacheWidth: localCacheWidth ?? networkCacheWidth,
        localCacheHeight: localCacheHeight,
        fadeInDuration: fadeInDuration ?? Duration.zero,
        placeholder: placeholder,
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    if (url.isEmpty) return _clip(_unavailable(context));
    if (isHttpCoverUrl(url)) {
      return CachedCoverImage(
        imageUrl: urlTransform?.call(url) ?? url,
        width: width,
        height: height,
        fit: fit,
        memCacheWidth: networkCacheWidth,
        borderRadius: borderRadius,
        fadeInDuration: fadeInDuration,
        fadeOutDuration: fadeOutDuration,
        placeholder: (_, _) => placeholder(context),
        errorWidget: (_, _, _) => _unavailable(context),
      );
    }

    final path = coverFilePath(url);
    if (path == null) {
      return pendingCover(
        url,
        placeholder: _clip(
          CoverStore.fetches(url)
              ? placeholder(context)
              : (unavailable ?? placeholder)(context),
        ),
        builder: build,
      );
    }
    final file = File(path);
    if (localCacheWidth != null || localCacheHeight != null) {
      return _buildLocalImage(context, file, const BoxConstraints());
    }
    return settledDecodeLayout(
      (context, constraints) => _buildLocalImage(context, file, constraints),
    );
  }

  Widget _clip(Widget child) => borderRadius == null
      ? child
      : ClipRRect(borderRadius: borderRadius!, child: child);

  Widget _buildLocalImage(
    BuildContext context,
    File file,
    BoxConstraints constraints,
  ) {
    final ImageProvider provider;
    if (localCacheWidth != null && localCacheHeight == null) {
      provider = ResizeImage(FileImage(file), width: localCacheWidth);
    } else {
      final decodeWidth =
          localCacheWidth ??
          _localDecodeExtent(
            context,
            constraints.constrainWidth(width ?? double.infinity),
          );
      final decodeHeight =
          localCacheHeight ??
          _localDecodeExtent(
            context,
            constraints.constrainHeight(height ?? double.infinity),
          );
      provider = decodeWidth == null && decodeHeight == null
          ? FileImage(file)
          : _FittedLocalFileImage(
              file,
              width: decodeWidth,
              height: decodeHeight,
              fit: fit,
            );
    }
    final opening = OpeningCovers._of(context);
    // Without a fade of its own it gets a web cover's.
    final fade = fadeInDuration ?? CachedCoverImage._softFade(context).duration;
    return _clip(
      Image(
        // Keep a smaller decode of this file in view while the next one
        // loads. A row recycled for another song starts on its own ground.
        key: ValueKey(file.path),
        image: provider,
        width: width,
        height: height,
        fit: fit,
        gaplessPlayback: true,
        filterQuality: FilterQuality.low,
        frameBuilder: (context, child, frame, synchronous) => _LocalImageFade(
          opening: opening,
          image: provider,
          loaded: frame != null,
          duration: synchronous ? Duration.zero : fade,
          placeholder: opening != null && fadeInDuration == null
              ? OpeningCovers._ground
              : placeholder,
          child: child,
        ),
        errorBuilder: (context, _, _) => _unavailable(context),
      ),
    );
  }

  static int? _localDecodeExtent(BuildContext context, double? size) {
    if (size == null || !size.isFinite || size <= 0) return null;
    return (size * MediaQuery.devicePixelRatioOf(context)).ceil();
  }
}

/// A page that opens with covers. Its entrance waits up to
/// [detailCoverHeadStart] for the first of them, and those that decode later
/// fade in over their ground instead of popping up.
class OpeningCovers extends StatefulWidget {
  const OpeningCovers({super.key, this.loading = false, required this.child});

  /// Whether the songs that name the covers are still being read.
  final bool loading;
  final Widget child;

  static _OpeningCoversState? _of(BuildContext context) =>
      context.getInheritedWidgetOfExactType<_OpeningCoversScope>()?.state;

  /// Completes when the first covers of the page around [context] have
  /// decoded; null outside such a page.
  static Future<void>? decoded(BuildContext context) =>
      _of(context)?._decoded.future;

  static Widget _ground(BuildContext context) =>
      ColoredBox(color: Theme.of(context).colorScheme.surfaceContainerHighest);

  @override
  State<OpeningCovers> createState() => _OpeningCoversState();
}

class _OpeningCoversState extends State<OpeningCovers> {
  final _decoded = Completer<void>();
  bool _started = false;
  bool _laidOut = false;
  final _pending = <ImageProvider, _OpeningDecode>{};

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_started) return;
    _started = true;
    _afterLayout();
    final Object? route = ModalRoute.of(context);
    if (route is! SteadyStartRoute || context.isMornye || isAndroidTv) return;
    route.holdStart(
      _decoded.future.timeout(detailCoverHeadStart(context), onTimeout: () {}),
    );
  }

  @override
  void didUpdateWidget(OpeningCovers oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.loading != widget.loading) _afterLayout();
  }

  /// The covers register as they are laid out.
  void _afterLayout() {
    _laidOut = false;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _laidOut = true;
      _check();
    });
  }

  // A whole album can share one file. Observe its first frame only once,
  // and release the wait if the last row goes away before it arrives.
  _OpeningDecode? _wait(ImageProvider image) {
    if (_decoded.isCompleted) return null;
    final shared = _pending[image];
    if (shared != null) {
      shared.users++;
      return shared;
    }
    final waiting = _pending[image] = _OpeningDecode();
    // Local file keys depend on the path and decode dimensions alone.
    final stream = image.resolve(ImageConfiguration.empty);
    final listener = ImageStreamListener(
      (info, _) {
        info.dispose();
        waiting.finish();
      },
      onError: (_, _) => waiting.finish(),
      reportErrors: false,
    );
    waiting.onFinished = () {
      stream.removeListener(listener);
      _pending.remove(image);
      _check();
    };
    stream.addListener(listener);
    return waiting;
  }

  void _check() {
    if (_decoded.isCompleted || !mounted) return;
    if (_laidOut && _pending.isEmpty && !widget.loading) _decoded.complete();
  }

  @override
  Widget build(BuildContext context) =>
      _OpeningCoversScope(state: this, child: widget.child);
}

class _OpeningCoversScope extends InheritedWidget {
  const _OpeningCoversScope({required this.state, required super.child});

  final _OpeningCoversState state;

  @override
  bool updateShouldNotify(_OpeningCoversScope oldWidget) => false;
}

class _OpeningDecode {
  int users = 1;
  VoidCallback? onFinished;

  void release() {
    if (--users == 0) finish();
  }

  void finish() {
    final callback = onFinished;
    onFinished = null;
    callback?.call();
  }
}

/// Fades a decoded local cover in over [placeholder], then drops both the
/// placeholder and [AnimatedOpacity] once settled so finished rows paint the
/// cover alone.
class _LocalImageFade extends StatefulWidget {
  const _LocalImageFade({
    required this.opening,
    required this.image,
    required this.loaded,
    required this.duration,
    required this.placeholder,
    required this.child,
  });

  final _OpeningCoversState? opening;
  final ImageProvider image;
  final bool loaded;
  final Duration duration;
  final WidgetBuilder placeholder;
  final Widget child;

  @override
  State<_LocalImageFade> createState() => _LocalImageFadeState();
}

class _LocalImageFadeState extends State<_LocalImageFade> {
  GlobalKey? _childKey;
  _OpeningDecode? _waiting;
  late bool _ready;
  late bool _settled;

  @override
  void initState() {
    super.initState();
    _ready = _settled = widget.loaded;
    if (!_ready) _waiting = widget.opening?._wait(widget.image);
  }

  @override
  void didUpdateWidget(_LocalImageFade oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.image != oldWidget.image ||
        widget.opening != oldWidget.opening) {
      final before = _waiting;
      _waiting = widget.loaded ? null : widget.opening?._wait(widget.image);
      before?.release();
    }
    // Image retains the last frame of the same file on a resize.
    _ready = _ready || widget.loaded;
    // If fades resume on the first frame, there was no AnimatedOpacity to
    // animate from zero. A new one at full opacity would never call onEnd.
    if (_ready && oldWidget.duration == Duration.zero) _settled = true;
  }

  @override
  void dispose() {
    _waiting?.release();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    if (_ready &&
        (_settled ||
            widget.duration == Duration.zero ||
            MediaQuery.disableAnimationsOf(context) ||
            Scrollable.recommendDeferredLoadingForContext(context) ||
            Scrollable.recommendDeferredLoadingForContext(
              context,
              axis: Axis.vertical,
            ))) {
      _settled = true;
      return _childKey == null
          ? widget.child
          : KeyedSubtree(key: _childKey, child: widget.child);
    }
    final ground = widget.placeholder(context);
    if (widget.duration == Duration.zero) return ground;
    // The image defines the cover's size even when a track row gives its
    // leading widget unbounded constraints.
    return Stack(
      fit: StackFit.passthrough,
      children: [
        Positioned.fill(child: ground),
        AnimatedOpacity(
          opacity: _ready ? 1.0 : 0.0,
          duration: widget.duration,
          curve: Curves.easeOutCubic,
          onEnd: () {
            if (mounted && _ready && !_settled) {
              setState(() => _settled = true);
            }
          },
          child: KeyedSubtree(
            key: _childKey ??= GlobalKey(),
            child: widget.child,
          ),
        ),
      ],
    );
  }
}

/// Builds a cover with the constraints it decodes for. On desktop a pane
/// resizes across many frames, so a cover keeps its decode while its cell
/// shrinks or grows a little and decodes again once the size settles.
/// Its box must be tight: the constraints may lag behind the cell.
Widget settledDecodeLayout(
  Widget Function(BuildContext context, BoxConstraints constraints) builder,
) => isDesktopPlatform
    ? _SettledDecodeLayout(builder: builder)
    : LayoutBuilder(builder: builder);

class _SettledDecodeLayout extends StatefulWidget {
  const _SettledDecodeLayout({required this.builder});

  final Widget Function(BuildContext context, BoxConstraints constraints)
  builder;

  @override
  State<_SettledDecodeLayout> createState() => _SettledDecodeLayoutState();
}

class _SettledDecodeLayoutState extends State<_SettledDecodeLayout> {
  static const _settleAfter = Duration(milliseconds: 150);

  /// Growth past this decodes at once, so a cover is never shown blurred
  /// by more than a quarter.
  static const _maxUpscale = 1.25;

  BoxConstraints? _decoded;
  Timer? _settle;

  static double _growth(double from, double to) {
    if (from == to) return 1;
    if (!from.isFinite || !to.isFinite || from <= 0) return double.infinity;
    return to / from;
  }

  @override
  void dispose() {
    _settle?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, constraints) {
      final decoded = _decoded;
      if (decoded == constraints) {
        _settle?.cancel();
      } else if (decoded == null ||
          _growth(decoded.maxWidth, constraints.maxWidth) > _maxUpscale ||
          _growth(decoded.maxHeight, constraints.maxHeight) > _maxUpscale) {
        _settle?.cancel();
        _decoded = constraints;
      } else {
        _settle?.cancel();
        _settle = Timer(_settleAfter, () {
          if (mounted) setState(() => _decoded = null);
        });
      }
      return widget.builder(context, _decoded!);
    },
  );
}

/// The artwork inside a song file on this device, for a cover whose own
/// image cannot load. [placeholder] shows until it is read, and when the
/// file has none or is not on this device.
class EmbeddedCoverFallback extends StatefulWidget {
  const EmbeddedCoverFallback({
    super.key,
    this.songFile,
    this.findSongFile,
    required this.placeholder,
    required this.builder,
    this.cacheWidth,
  });

  /// The song file; [findSongFile] looks it up once when this is null.
  final String? songFile;
  final Future<String?> Function()? findSongFile;
  final Widget placeholder;

  /// The width in pixels [builder] decodes the artwork at, when it is known.
  final int? cacheWidth;

  /// Shows the artwork read from the song, a file at [preview].
  final Widget Function(BuildContext context, String preview) builder;

  @override
  State<EmbeddedCoverFallback> createState() => _EmbeddedCoverFallbackState();
}

class _EmbeddedCoverFallbackState extends State<EmbeddedCoverFallback> {
  String? _found;

  @override
  void initState() {
    super.initState();
    DownloadedEmbeddedCoverResolver.previewsCleared.addListener(_changed);
    unawaited(_find());
  }

  @override
  void dispose() {
    DownloadedEmbeddedCoverResolver.previewsCleared.removeListener(_changed);
    super.dispose();
  }

  Future<void> _find() async {
    final find = widget.findSongFile;
    if (widget.songFile != null || find == null) return;
    String? found;
    try {
      found = await find();
    } catch (_) {}
    if (found != null && mounted) setState(() => _found = found);
  }

  void _changed() {
    if (mounted) setState(() {});
  }

  @override
  Widget build(BuildContext context) {
    final file = widget.songFile ?? _found;
    final preview = DownloadedEmbeddedCoverResolver.isLocalSource(file)
        ? DownloadedEmbeddedCoverResolver.resolve(
            file,
            onChanged: _changed,
            width: widget.cacheWidth,
          )
        : null;
    return preview == null
        ? widget.placeholder
        : widget.builder(context, preview);
  }
}

/// Lets Flutter read intrinsic dimensions before choosing the decode size.
/// FileImage still owns file loading, codec creation and image lifecycle.
class _FittedLocalFileImage extends FileImage {
  final int? width;
  final int? height;
  final BoxFit fit;

  const _FittedLocalFileImage(
    super.file, {
    required this.width,
    required this.height,
    required this.fit,
  });

  @override
  ImageStreamCompleter loadImage(FileImage key, ImageDecoderCallback decode) {
    return super.loadImage(key, (buffer, {getTargetSize}) {
      return decode(
        buffer,
        getTargetSize: (intrinsicWidth, intrinsicHeight) {
          final double ratio;
          if (width != null && height != null) {
            final fitted = applyBoxFit(
              fit,
              Size(intrinsicWidth.toDouble(), intrinsicHeight.toDouble()),
              Size(width!.toDouble(), height!.toDouble()),
            );
            ratio = math.max(
              fitted.destination.width / fitted.source.width,
              fitted.destination.height / fitted.source.height,
            );
          } else if (fit == BoxFit.none) {
            ratio = 1;
          } else {
            ratio = width != null
                ? width! / intrinsicWidth
                : height! / intrinsicHeight;
          }
          // Never enlarge the decoded source. Cover uses the cropped source
          // dimensions above, retaining enough pixels along both display axes.
          final scale = ratio.clamp(0.0, 1.0);
          return ui.TargetImageSize(
            width: (intrinsicWidth * scale).ceil().clamp(1, intrinsicWidth),
            height: (intrinsicHeight * scale).ceil().clamp(1, intrinsicHeight),
          );
        },
      );
    });
  }

  @override
  bool operator ==(Object other) =>
      other is _FittedLocalFileImage &&
      super == other &&
      width == other.width &&
      height == other.height &&
      fit == other.fit;

  @override
  int get hashCode => Object.hash(super.hashCode, width, height, fit);
}

/// The web cover [url] for a decode of [width] or [height] pixels, in full
/// without either.
CachedNetworkImageProvider cachedCoverImageProvider(
  String url, {
  int? width,
  int? height,
}) {
  return CachedNetworkImageProvider(
    url,
    cacheKey: coverCacheKey(url, width: width, height: height),
    cacheManager: CoverCacheManager.instance,
  );
}

/// Whether a stored cover string is an http(s) URL, which loads through
/// [CoverCacheManager].
bool isHttpCoverUrl(String? source) =>
    source != null &&
    (source.startsWith('http://') || source.startsWith('https://'));

/// The local file a stored cover string names: an absolute path, a
/// `file://` URI, or a `network://` cover the cover store holds. Null for
/// URLs, `content://` URIs and other forms.
String? coverFilePath(String? source) {
  if (source == null || source.isEmpty) return null;
  if (source.startsWith('file://')) {
    try {
      return Uri.parse(source).toFilePath();
    } on FormatException {
      return null;
    } on UnsupportedError {
      return null;
    }
  }
  // Widgets and palettes call this during build, so a `network://` cover
  // reads only the store's in-memory index, without file IO.
  if (CoverStore.fetches(source)) {
    return CoverStore.instance.indexedFile(source);
  }
  return p.isAbsolute(source) ? source : null;
}

/// [placeholder] for a cover string without an image, and for a `network://`
/// cover the store ([covers], the shared one by default) does not hold yet,
/// which it fetches: [builder] builds again once the cover is stored.
Widget pendingCover(
  String? source, {
  required Widget placeholder,
  required WidgetBuilder builder,
  CoverStore? covers,
}) => CoverStore.fetches(source)
    ? _PendingCover(
        source: source!,
        covers: covers ?? CoverStore.instance,
        placeholder: placeholder,
        builder: builder,
      )
    : placeholder;

class _PendingCover extends StatefulWidget {
  const _PendingCover({
    required this.source,
    required this.covers,
    required this.placeholder,
    required this.builder,
  });

  final String source;
  final CoverStore covers;
  final Widget placeholder;
  final WidgetBuilder builder;

  @override
  State<_PendingCover> createState() => _PendingCoverState();
}

class _PendingCoverState extends State<_PendingCover> {
  bool _stored = false;

  @override
  void initState() {
    super.initState();
    _fetch();
  }

  @override
  void didUpdateWidget(covariant _PendingCover oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.source != widget.source) {
      _stored = false;
      _fetch();
    }
  }

  void _fetch() {
    final source = widget.source;
    unawaited(
      widget.covers.file(source).then((path) {
        if (path != null && mounted && widget.source == source) {
          setState(() => _stored = true);
        }
      }),
    );
  }

  @override
  Widget build(BuildContext context) =>
      _stored ? widget.builder(context) : widget.placeholder;
}

/// What the cover widgets, precaching and palettes decode for a stored cover
/// string: an http(s) URL as it is, a local file as its path, so every form
/// of one cover shares its cache entries. Null when the form has no image.
String? coverImageSource(String? source) =>
    isHttpCoverUrl(source) ? source : coverFilePath(source);

/// The image of a stored cover string in any form, keyed like the cover
/// widgets' own decode and resized as `Image.file` does with [cacheWidth]
/// and [cacheHeight]. Null when the form has no image.
ImageProvider<Object>? coverImageProvider(
  String? source, {
  int? cacheWidth,
  int? cacheHeight,
}) {
  final ImageProvider<Object> provider;
  if (isHttpCoverUrl(source)) {
    provider = cachedCoverImageProvider(
      source!,
      width: cacheWidth,
      height: cacheHeight,
    );
  } else {
    final path = coverFilePath(source);
    if (path == null) return null;
    provider = FileImage(File(path));
  }
  return ResizeImage.resizeIfNeeded(cacheWidth, cacheHeight, provider);
}

/// Chooses one artwork source for both the Metadata foreground cover and its
/// blurred backdrop. Embedded file artwork is authoritative for downloaded
/// tracks; local scan artwork is next, with remote metadata only as fallback.
String? resolveMetadataArtworkSource({
  String? embeddedCoverPath,
  String? localCoverPath,
  String? remoteCoverUrl,
}) {
  for (final candidate in [embeddedCoverPath, localCoverPath, remoteCoverUrl]) {
    final normalized = candidate?.trim();
    if (normalized != null && normalized.isNotEmpty) return normalized;
  }
  return null;
}

/// Decode size of a collection header's blurred backdrop and its prewarm.
/// The backdrop is heavily blurred, so a modest bitmap is sufficient and
/// avoids allocating a second full-viewport image beside the Hero cover.
int metadataBackdropCacheExtent(BuildContext context) {
  final dpr = MediaQuery.devicePixelRatioOf(context).clamp(1.0, 3.0);
  final logicalWidth = MediaQuery.sizeOf(context).width;
  return (logicalWidth * dpr * 0.35).round().clamp(192, 384).toInt();
}

/// The header and its prewarm must use the same display URL for both
/// decoded sizes and the cover palette.
String? metadataRemoteCoverUrl(String? url) =>
    highResCoverUrl(normalizeRemoteHttpUrl(url));

/// Warms the cover of a downloaded song after the embedded
/// artwork lookup, while the opener checks the file's modification time.
Future<void> precacheDownloadedTrackDetailsCover(
  BuildContext context, {
  required String? embeddedCoverPath,
  required String? coverUrl,
}) {
  if (context.isMornye) return Future<void>.value();
  return precacheMetadataCover(
    context,
    embeddedCoverPath ?? metadataRemoteCoverUrl(coverUrl) ?? coverUrl,
  );
}

/// Warms the one decode Track Metadata shows as its cover and, where it has
/// one, its blurred backdrop, and the colours taken from the cover.
/// Navigation waits for the common memory/disk-cache path, but a bounded budget
/// prevents a cold network request from delaying the route for too long.
Future<void> precacheMetadataCover(
  BuildContext context,
  String? source, {
  bool waitForLocalCover = false,
}) async {
  final normalized = source?.trim();
  if (normalized == null || normalized.isEmpty) return;

  final network = isHttpCoverUrl(normalized);
  final provider = coverImageProvider(
    normalized,
    cacheWidth: detailHeaderCoverCacheWidth(context),
  );
  if (provider == null) return;
  final ready = precacheImage(provider, context, onError: (_, _) {});
  // The header takes its colours from the cover as well. Worked out before
  // the page shows, it opens in them; left to the page, it opens in the
  // app's colours and changes to the cover's a moment later, the first time
  // a cover is seen.
  final paletteSource = network ? normalized : coverFilePath(normalized);
  final brightness = Theme.of(context).brightness;
  final neutral = !context.isMornye;
  try {
    await Future.wait([
      // The row flies in while a file decodes. Only an already visible
      // header waits for the new picture before replacing its old one.
      if (network || waitForLocalCover)
        ready.timeout(
          Duration(milliseconds: network ? 200 : 400),
          onTimeout: () {},
        ),
      if (paletteSource != null)
        CoverPalette.resolve(
          paletteSource,
          brightness,
          neutralGrayscale: neutral,
        ).timeout(const Duration(milliseconds: 300), onTimeout: () => null),
    ]);
  } catch (_) {}
}

/// Two frames for a cached cover. A slower decode can finish while the
/// Material page opens. Keep the existing allowance for other layouts.
Duration detailCoverHeadStart(BuildContext context) =>
    context.isMornye || isAndroidTv
    ? const Duration(milliseconds: 80)
    : SteadyStartTicks.frameFor(context) * 2;

/// Give the file, the backdrop, its colours and the file's tags a single short
/// head start.
/// On a slow read the page uses the row's cover and joins the extraction
/// already in progress. Never start another warmup after the deadline.
Future<void> prepareTrackDetailsCover(
  BuildContext context,
  String filePath, {
  String? fallback,
  bool downloaded = false,
}) async {
  var expired = false;
  Future<void> warm() async {
    final said = SongFileAhead.read(filePath);
    String? embedded;
    if (!filePath.startsWith('network://')) {
      try {
        embedded = await DownloadedEmbeddedCoverResolver.resolveOrExtract(
          filePath,
        );
      } catch (_) {
        // A failed read still leaves the row's picture available.
      }
    }
    if (expired || !context.mounted) return;
    if (downloaded) {
      await precacheDownloadedTrackDetailsCover(
        context,
        embeddedCoverPath: embedded,
        coverUrl: fallback,
      );
    } else if (context.isMornye) {
      precacheCoverImage(
        context,
        embedded ?? fallback,
        cacheWidth: detailHeaderCoverCacheWidth(context),
      );
    } else {
      await precacheMetadataCover(context, embedded ?? fallback);
    }
    await said;
  }

  final budget = detailCoverHeadStart(context);
  await warm().timeout(budget, onTimeout: () => expired = true);
}

/// One touch that rested on a [RestedPress], and what it holds for the page
/// it may open.
class RestedTouch {
  final _held = <VoidCallback>[];
  bool _over = false;

  /// Whether the touch was taken back, or its page has long taken over.
  bool get isOver => _over;

  /// Calls [release] once the touch is over.
  void hold(VoidCallback release) => _over ? release() : _held.add(release);

  void _end() {
    if (_over) return;
    _over = true;
    for (final release in _held) {
      release();
    }
    _held.clear();
  }
}

/// Lets the page behind [child] start early, once the finger has rested on it
/// briefly. A fling, a cancelled touch or a recycled cell should never queue
/// more artwork. A quick tap still opens through the page's ordinary path, as
/// everything does in Mornye and on a television.
class RestedPress extends StatefulWidget {
  const RestedPress({
    super.key,
    required this.subject,
    required this.onRest,
    this.enabled = true,
    required this.child,
  });

  /// What [child] opens: another one takes the touch back.
  final Object subject;
  final void Function(BuildContext context, RestedTouch touch) onRest;
  final bool enabled;
  final Widget child;

  @override
  State<RestedPress> createState() => _RestedPressState();
}

class _RestedPressState extends State<RestedPress> {
  /// How long the page has to take over what the touch holds.
  static const _handOver = Duration(seconds: 2);

  Timer? _timer;
  RestedTouch? _touch;

  void _pressed(bool down) {
    _timer?.cancel();
    if (!down) {
      if (_touch case final touch?) _timer = Timer(_handOver, touch._end);
      return;
    }
    _touch?._end();
    _touch = null;
    if (context.isMornye || isAndroidTv) return;
    _timer = Timer(const Duration(milliseconds: 36), () {
      if (context.isMornye || !TickerMode.valuesOf(context).enabled) return;
      widget.onRest(context, _touch = RestedTouch());
    });
  }

  void _takeBack() {
    _timer?.cancel();
    _touch?._end();
    _touch = null;
  }

  @override
  void didUpdateWidget(RestedPress oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.subject != widget.subject) _takeBack();
  }

  @override
  void dispose() {
    _takeBack();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => PressTracker(
    enabled: widget.enabled,
    onHighlightChanged: _pressed,
    onTakenBack: _takeBack,
    child: widget.child,
  );
}

/// Decodes the [covers] a page opens with and works out its [colours]. On
/// devices with less headroom the pictures come first.
void decodeCoversAhead(
  BuildContext context,
  List<ImageProvider> covers,
  VoidCallback colours,
) {
  final decoded = Future.wait([
    for (final cover in covers)
      precacheImage(cover, context, onError: (_, _) {}),
  ]);
  if (MaterialMotionScope.deviceOf(context).atLeast(MaterialMotionTier.high)) {
    colours();
  } else {
    decoded.whenComplete(colours);
  }
}

/// Starts the large local cover of an album's page and then its colours.
class AlbumCoverPress extends StatelessWidget {
  const AlbumCoverPress({
    super.key,
    required this.source,
    this.embeddedFile,
    required this.child,
  });

  final String? source;
  final String? embeddedFile;
  final Widget child;

  void _start(BuildContext context, RestedTouch touch) {
    final path =
        DownloadedEmbeddedCoverResolver.peekOriginal(embeddedFile) ??
        coverFilePath(source);
    if (path == null) return;
    final brightness = Theme.of(context).brightness;
    decodeCoversAhead(
      context,
      [
        coverImageProvider(
          path,
          cacheWidth: detailHeaderCoverCacheWidth(context),
        )!,
      ],
      () {
        if (touch.isOver) return;
        if (CoverPalette.peek(path, brightness, neutralGrayscale: true) !=
            null) {
          return;
        }
        CoverPalette.resolve(path, brightness, neutralGrayscale: true).ignore();
      },
    );
  }

  @override
  Widget build(BuildContext context) => RestedPress(
    subject: (source, embeddedFile),
    enabled:
        (source != null && !isHttpCoverUrl(source)) ||
        embeddedFile?.isNotEmpty == true,
    onRest: _start,
    child: child,
  );
}

/// Pre-warms the cover cache at the metadata-screen display size so the hero
/// transition doesn't pop in a low-res frame. Grid callers can supply their
/// own decode extent to share the cell's cache entry and error handling.
void precacheCoverImage(
  BuildContext context,
  String? url, {
  int? cacheWidth,
  int? cacheHeight,
}) {
  if (url == null || url.isEmpty) return;
  final provider = coverImageProvider(
    url,
    cacheWidth:
        cacheWidth ??
        (cacheHeight == null ? coverCacheWidthForViewport(context) : null),
    cacheHeight: cacheHeight,
  );
  if (provider == null) return;
  // A stale local path is common and its placeholder already covers it; only
  // a failed download still reaches the app's error handler.
  precacheImage(
    provider,
    context,
    onError: isHttpCoverUrl(url) ? null : (_, _) {},
  );
}
