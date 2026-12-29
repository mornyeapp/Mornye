import 'dart:async';
import 'dart:io';
import 'dart:math' as math;

import 'package:audio_service/audio_service.dart' show MediaItem;
import 'package:flutter/physics.dart';
import 'package:flutter/rendering.dart' show RenderClipRRect;
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:path/path.dart' as p;
import 'package:share_plus/share_plus.dart';
import 'package:mornye/l10n/l10n.dart';
import 'package:mornye/providers/settings_provider.dart';
import 'package:mornye/services/cover_cache_manager.dart';
import 'package:mornye/services/cover_download_service.dart';
import 'package:mornye/services/full_size_cover.dart';
import 'package:mornye/theme/app_motion.dart';
import 'package:mornye/theme/cover_palette.dart';
import 'package:mornye/theme/mornye_theme.dart';
import 'package:mornye/utils/adaptive_layout.dart';
import 'package:mornye/utils/desktop_platform.dart';
import 'package:mornye/utils/image_cache_utils.dart';
import 'package:mornye/widgets/album_detail_header.dart';
import 'package:mornye/widgets/app_icon.dart';
import 'package:mornye/widgets/app_snack_bar.dart';
import 'package:mornye/widgets/cached_cover_image.dart';
import 'package:mornye/widgets/collection_hero/hero_flight.dart';
import 'package:mornye/widgets/collection_hero/hero_sliver.dart'
    show RenderHeroSliver;
import 'package:mornye/widgets/cross_extension_share_sheet.dart'
    show shareOriginOf;
import 'package:mornye/widgets/desktop/desktop_commands.dart';
import 'package:mornye/widgets/desktop/desktop_top_row.dart';
import 'package:mornye/widgets/expressive_pressable.dart' show PhonePressGive;
import 'package:mornye/widgets/header_toolbar_actions.dart';
import 'package:mornye/widgets/settings_group.dart'
    show materialRefreshedLayout;
import 'package:mornye/widgets/top_bar_frost.dart';

/// The longest side a cover is decoded at: larger pictures cost memory
/// without showing more on any screen the app runs on.
const _maxDecodeSide = 4096;
const _doubleTapScale = 2.5;
const _maxScale = 8.0;
bool _opening = false;

/// Opens [cover] full screen, at the largest size the app can get (see
/// [resolveFullSizeCover]); [songFile] is a song on this device whose own
/// picture wins. [origin] finds the tapped cover, which [onAway] takes off its
/// page while the viewer has it.
Future<void> openCoverViewer(
  BuildContext context, {
  String? cover,
  String? songFile,
  required String title,
  String? artist,
  CoverOrigin? Function()? origin,
  ValueChanged<bool>? onAway,
}) async {
  // A second tap while the cover decodes opens nothing more.
  if (_opening) return;
  final navigator = Navigator.of(context, rootNavigator: true);
  final reduceMotion = MediaQuery.disableAnimationsOf(context);
  const fade = AppMotionSpec(Duration(milliseconds: 150), Curves.linear);
  final enter = reduceMotion ? fade : AppMotion.spatialSlow(context, fade);
  final exit = reduceMotion ? fade : AppMotion.spatial(context, fade);
  final label = context.l10n.coverViewerOpen;
  // The cover the page shows, decoded before the viewer flies it.
  final preview = coverImageProvider(
    cover?.trim(),
    cacheWidth: detailHeaderCoverCacheWidth(context),
  );
  var ready = preview != null;
  if (preview != null) {
    _opening = true;
    try {
      await precacheImage(
        preview,
        context,
        onError: (_, _) => ready = false,
      ).timeout(
        const Duration(milliseconds: 250),
        onTimeout: () => ready = false,
      );
    } finally {
      _opening = false;
    }
  }
  if (!navigator.mounted) return;
  // The tapped cover can leave the screen while its preview decodes.
  // A player menu may itself close as it hands off to the viewer.
  if (origin != null &&
      (!context.mounted ||
          ModalRoute.isCurrentOf(context) == false ||
          !TickerMode.getValuesNotifier(context).value.enabled)) {
    return;
  }
  final from = context.mounted ? origin?.call() : null;
  final lifts = ready && !reduceMotion && from != null;
  final route = _CoverViewerRoute(
    label: label,
    enter: enter,
    exit: exit,
    builder: (_) => DesktopTopRowPage(
      color: Colors.black,
      child: CoverViewer(
        cover: cover,
        songFile: songFile,
        preview: preview,
        title: title,
        artist: artist,
        origin: from,
        findOrigin: origin,
        onLeft: lifts ? () => onAway?.call(false) : null,
        enter: enter,
        exit: exit,
      ),
    ),
  );
  if (lifts) {
    onAway?.call(true);
    unawaited(route.completed.whenComplete(() => onAway?.call(false)));
  }
  await navigator.push(route);
}

/// Opens the cover of [item], the song a player menu belongs to.
Future<void> openPlayingCoverViewer(BuildContext context, MediaItem item) =>
    openCoverViewer(
      context,
      cover: item.artUri?.toString(),
      songFile: item.extras?['source']?.toString(),
      title: item.title,
      artist: item.artist,
    );

typedef _CutCover = ({Rect rect, BorderRadius corners});

/// Where a page shows a cover, the corners it cuts it with, and the header
/// whose buttons stand on it.
typedef CoverOrigin = ({
  Rect rect,
  BorderRadius corners,
  RenderHeroSliver? header,
});

/// The place of [context]'s box in the root overlay, where the viewer
/// draws, so its flight starts on the tapped cover at any interface size.
CoverOrigin? coverViewerOriginOf(BuildContext context) {
  if (!context.mounted) return null;
  final box = context.findRenderObject();
  final overlay = Navigator.maybeOf(
    context,
    rootNavigator: true,
  )?.overlay?.context.findRenderObject();
  if (box is! RenderBox || !box.hasSize || overlay is! RenderBox) return null;
  if (!box.attached || box.size.isEmpty) return null;
  final rect = MatrixUtils.transformRect(
    box.getTransformTo(overlay),
    Offset.zero & box.size,
  );
  // What clips the cover to its own size gives it its corners.
  final size = box.size;
  RenderObject? around = box;
  while (around is RenderBox &&
      around.hasSize &&
      (around.size.width - size.width).abs() < 1 &&
      (around.size.height - size.height).abs() < 1) {
    if (around is RenderClipRRect) {
      final corners = around.borderRadius.resolve(around.textDirection);
      return (
        rect: rect,
        corners: corners * (rect.width / size.width),
        header: null,
      );
    }
    around = around.parent;
  }
  final header = around is RenderHeroSliver ? around : null;
  return (
    rect: rect,
    corners: header?.pictureCorners ?? BorderRadius.zero,
    header: header,
  );
}

/// A header cover that opens the cover viewer on a tap or click.
class CoverViewerTap extends StatefulWidget {
  const CoverViewerTap({
    super.key,
    required this.cover,
    this.songFile,
    required this.title,
    this.artist,
    this.enabled = true,
    required this.child,
  });

  final String? cover;
  final String? songFile;
  final String title;
  final String? artist;
  final bool enabled;
  final Widget child;

  @override
  State<CoverViewerTap> createState() => _CoverViewerTapState();
}

class _CoverViewerTapState extends State<CoverViewerTap> {
  /// Whether the viewer has the cover; the page leaves its place empty.
  bool _away = false;

  void _onAway(bool away) {
    if (mounted && away != _away) setState(() => _away = away);
  }

  @override
  Widget build(BuildContext context) {
    final CoverViewerTap(:cover, :songFile, :title, :artist, :child) = widget;
    final hasCover =
        (cover?.trim().isNotEmpty ?? false) ||
        (songFile?.trim().isNotEmpty ?? false);
    if (!widget.enabled || !hasCover) return child;
    void open() => unawaited(
      openCoverViewer(
        context,
        cover: cover,
        songFile: songFile,
        title: title,
        artist: artist,
        origin: () => coverViewerOriginOf(context),
        onAway: _onAway,
      ),
    );
    return Semantics(
      button: true,
      label: context.l10n.coverViewerOpen,
      onTap: open,
      child: MouseRegion(
        cursor: SystemMouseCursors.zoomIn,
        // The cover gives under the finger; the viewer opening out of it
        // takes over a quick tap.
        child: PhonePressGive(
          tapBounce: false,
          child: GestureDetector(
            behavior: HitTestBehavior.opaque,
            excludeFromSemantics: true,
            onTap: open,
            child: Opacity(opacity: _away ? 0 : 1, child: child),
          ),
        ),
      ),
    );
  }
}

class _CoverViewerRoute extends PopupRoute<void> with SteadyStartRoute<void> {
  _CoverViewerRoute({
    required this.label,
    required this.enter,
    required this.exit,
    required this.builder,
  });

  final String label;
  final AppMotionSpec enter;
  final AppMotionSpec exit;
  final WidgetBuilder builder;

  // The viewer draws its own backdrop, which fades as it is dragged away.
  @override
  Color? get barrierColor => null;

  // Escape and the system's dismiss close it.
  @override
  bool get barrierDismissible => true;

  @override
  String? get barrierLabel => label;

  @override
  Duration get transitionDuration => enter.duration;

  @override
  Duration get reverseTransitionDuration => exit.duration;

  @override
  Widget buildPage(
    BuildContext context,
    Animation<double> animation,
    Animation<double> secondaryAnimation,
  ) => builder(context);

  // The viewer moves its parts itself from [animation].
  @override
  Widget buildTransitions(
    BuildContext context,
    Animation<double> animation,
    Animation<double> secondaryAnimation,
    Widget child,
  ) => child;
}

/// A cover full screen over a dark backdrop: pinch, double tap or the
/// mouse wheel zoom it, a drag pans it while zoomed, and a drag down
/// closes it on phones. Save and Share act on the picture shown.
class CoverViewer extends ConsumerStatefulWidget {
  const CoverViewer({
    super.key,
    this.cover,
    this.songFile,
    this.preview,
    required this.title,
    this.artist,
    this.origin,
    this.findOrigin,
    this.onLeft,
    this.enter = const AppMotionSpec(Duration.zero, Curves.linear),
    this.exit = const AppMotionSpec(Duration.zero, Curves.linear),
    this.resolve = resolveFullSizeCover,
  });

  final String? cover;
  final String? songFile;

  /// The cover as the page showed it, shown until the full picture is in.
  final ImageProvider? preview;
  final String title;
  final String? artist;
  final CoverOrigin? origin;

  /// Finds the cover again for the way back, as the page may have turned.
  final CoverOrigin? Function()? findOrigin;

  /// Called when the viewer closes without flying back to its cover.
  final VoidCallback? onLeft;
  final AppMotionSpec enter;
  final AppMotionSpec exit;
  final Future<String?> Function({String? cover, String? songFile}) resolve;

  @override
  ConsumerState<CoverViewer> createState() => _CoverViewerState();
}

class _CoverViewerState extends ConsumerState<CoverViewer>
    with TickerProviderStateMixin {
  final _transform = TransformationController();
  late final AnimationController _zoom = AnimationController(vsync: this);
  late final AnimationController _settle = AnimationController.unbounded(
    vsync: this,
  );
  final _drag = ValueNotifier<Offset>(Offset.zero);
  final _shareButton = GlobalKey();
  Animation<Matrix4>? _zoomTween;
  CurvedAnimation? _progress;

  /// At 1 where the page has the cover.
  Animation<double> _home = kAlwaysDismissedAnimation;
  Animation<double>? _route;
  Offset _settleFrom = Offset.zero;
  Offset? _doubleTapAt;
  bool _dragging = false;

  /// Whether this drag has passed [_noReturn] and ticked for it.
  bool _armed = false;
  bool _zoomed = false;
  bool _chrome = true;
  bool _busy = false;
  bool _flyBack = true;

  late CoverOrigin? _origin = widget.origin;
  String? _full;
  ImageProvider? _fullImage;
  double _aspect = 1;
  Rect _imageRect = Rect.zero;
  Size _viewport = Size.zero;
  final _aspectStreams = <ImageStream, ImageStreamListener>{};
  ImageConfiguration? _previewConfiguration;

  bool get _dragDismisses => !isDesktopPlatform;

  @override
  void initState() {
    super.initState();
    _transform.addListener(_onTransform);
    _zoom.addListener(() {
      final tween = _zoomTween;
      if (tween != null) _transform.value = tween.value;
    });
    _settle.addListener(() {
      _drag.value = _settleFrom * _settle.value;
    });
    unawaited(_resolve());
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final route = ModalRoute.of(context)?.animation;
    if (route != null && !identical(route, _route)) {
      _route = route;
      _progress?.dispose();
      _progress = CurvedAnimation(
        parent: route,
        curve: widget.enter.curve,
        reverseCurve: widget.exit.leaving,
      );
      _home = ReverseAnimation(_progress!);
    }
    final preview = widget.preview;
    if (preview != null && _fullImage == null) {
      final config = createLocalImageConfiguration(context);
      if (config != _previewConfiguration) {
        _previewConfiguration = config;
        _stopWatchingSizes();
        _watchAspect(preview.resolve(config));
      }
    }
  }

  Future<void> _resolve() async {
    String? full;
    try {
      full = await widget.resolve(
        cover: widget.cover,
        songFile: widget.songFile,
      );
    } catch (_) {}
    if (!mounted || full == null) return;
    final image = coverImageProvider(full);
    if (image == null) return;
    final capped = ResizeImage(
      image,
      width: _maxDecodeSide,
      height: _maxDecodeSide,
      policy: ResizeImagePolicy.fit,
    );
    setState(() {
      _full = full;
      _fullImage = capped;
    });
    _watchAspect(
      capped.resolve(createLocalImageConfiguration(context)),
      full: true,
    );
  }

  void _stopWatchingSizes() {
    for (final entry in _aspectStreams.entries) {
      entry.key.removeListener(entry.value);
    }
    _aspectStreams.clear();
  }

  void _watchAspect(ImageStream stream, {bool full = false}) {
    late final ImageStreamListener listener;
    void stop() {
      if (_aspectStreams.remove(stream) != null) {
        stream.removeListener(listener);
      }
    }

    listener = ImageStreamListener((info, _) {
      final ratio = info.image.width / math.max(1, info.image.height);
      info.dispose();
      if (!_aspectStreams.containsKey(stream)) return;
      // Only the display needs subsequent frames. Once the full image
      // arrives, a slower thumbnail must not change the flight geometry.
      stop();
      if (full) _stopWatchingSizes();
      if (mounted && ratio.isFinite && ratio > 0 && ratio != _aspect) {
        setState(() => _aspect = ratio);
      }
    }, onError: (_, _) => stop());
    _aspectStreams[stream] = listener;
    stream.addListener(listener);
  }

  void _onTransform() {
    final zoomed = _transform.value.getMaxScaleOnAxis() > 1.01;
    if (zoomed != _zoomed) setState(() => _zoomed = zoomed);
  }

  @override
  void dispose() {
    _stopWatchingSizes();
    _progress?.dispose();
    _transform.dispose();
    _zoom.dispose();
    _settle.dispose();
    _drag.dispose();
    super.dispose();
  }

  bool get _reduceMotion => MediaQuery.disableAnimationsOf(context);

  void _close() => Navigator.of(context).maybePop();

  // Double tap: zoom into the tapped point, or back out when zoomed.
  void _toggleZoom() {
    final at = _doubleTapAt ?? _imageRect.center;
    final target = _zoomed
        ? Matrix4.identity()
        : (Matrix4.identity()
            ..translateByDouble(
              -at.dx * (_doubleTapScale - 1),
              -at.dy * (_doubleTapScale - 1),
              0,
              1,
            )
            ..scaleByDouble(_doubleTapScale, _doubleTapScale, 1, 1));
    final motion = AppMotion.spatial(
      context,
      const AppMotionSpec(Duration.zero, Curves.linear),
    );
    if (motion.duration == Duration.zero) {
      _transform.value = target;
      return;
    }
    _zoomTween = Matrix4Tween(
      begin: _transform.value,
      end: target,
    ).chain(CurveTween(curve: motion.curve)).animate(_zoom);
    _zoom
      ..duration = motion.duration
      ..forward(from: 0);
  }

  void _onTapUp(TapUpDetails details) {
    final shown = MatrixUtils.transformRect(_transform.value, _imageRect);
    // A computer closes on a click beside the picture; a phone shows or
    // hides the buttons on any tap.
    if (isDesktopPlatform) {
      if (!shown.contains(details.localPosition)) _close();
    } else {
      setState(() => _chrome = !_chrome);
    }
  }

  void _onInteractionStart(ScaleStartDetails details) {
    _settle.stop();
    _dragging = _dragDismisses && !_zoomed && details.pointerCount == 1;
    _armed = false;
  }

  void _onInteractionUpdate(ScaleUpdateDetails details) {
    if (!_dragging) return;
    if (details.pointerCount > 1 || _zoomed) {
      _dragging = false;
      _armed = false;
      _settleBack(Offset.zero);
      return;
    }
    _drag.value += details.focalPointDelta;
    // Material ticks where letting go starts to close, not on the release.
    if (materialRefreshedLayout(context)) {
      final armed = _far(_drag.value);
      if (armed && !_armed) HapticFeedback.lightImpact();
      _armed = armed;
    }
  }

  /// Past here, letting go closes the viewer.
  double get _noReturn => math.min(120.0, _viewport.height * 0.15);

  bool _far(Offset offset) => offset.dy.abs() > _noReturn;

  void _onInteractionEnd(ScaleEndDetails details) {
    if (!_dragging) return;
    _dragging = false;
    final offset = _drag.value;
    final velocity = details.velocity.pixelsPerSecond;
    final far = _far(offset);
    final flung = velocity.dy.abs() > 700 && velocity.dy.sign == offset.dy.sign;
    if (far || flung) {
      if (!_armed) HapticFeedback.lightImpact();
      _armed = false;
      _close();
    } else {
      _settleBack(velocity);
    }
  }

  // Back to rest from where the finger left it, at the finger's speed.
  void _settleBack(Offset velocity) {
    final from = _drag.value;
    if (from == Offset.zero) return;
    if (_reduceMotion) {
      _drag.value = Offset.zero;
      return;
    }
    _settleFrom = from;
    // The finger's speed along the way back, in drags per second.
    final distance = from.distance;
    final speed =
        (velocity.dx * from.dx + velocity.dy * from.dy) / (distance * distance);
    _settle.animateWith(
      SpringSimulation(
        context.isMornye
            ? MornyeMotion.standardSpring
            : MotionPace.spring(Springs.expressiveDefaultSpatial),
        1,
        0,
        speed.clamp(-20.0, 20.0),
      ),
    );
  }

  String get _baseName {
    final artist = widget.artist?.trim() ?? '';
    return artist.isEmpty ? widget.title : '$artist - ${widget.title}';
  }

  /// The full picture's file on this device, fetched for a web cover.
  Future<File?> _fullFile() async {
    final source = _full;
    if (source == null) return null;
    if (isHttpCoverUrl(source)) {
      return CoverCacheManager.instance.getSingleFile(source);
    }
    final path = coverFilePath(source);
    return path == null ? null : File(path);
  }

  Future<void> _save() async {
    final source = _full;
    if (_busy || source == null) return;
    final l10n = context.l10n;
    final settings = ref.read(settingsProvider);
    setState(() => _busy = true);
    try {
      final SavedCoverResult saved;
      if (isHttpCoverUrl(source)) {
        saved = await CoverDownloadService.saveRemoteCover(
          coverUrl: source,
          baseName: _baseName,
          settings: settings,
        );
      } else {
        final file = await _fullFile();
        if (file == null) throw StateError(l10n.trackCoverNoSource);
        saved = await CoverDownloadService.saveCoverFile(
          path: file.path,
          baseName: _baseName,
          settings: settings,
        );
      }
      if (mounted) {
        showAppSnackBar(
          context,
          content: Text(l10n.trackCoverSaved(saved.fileName)),
        );
      }
    } catch (error) {
      if (mounted) {
        showAppSnackBar(
          context,
          content: Text(l10n.trackSaveFailed(context.friendlyError(error))),
        );
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _share() async {
    if (_busy || _full == null) return;
    final l10n = context.l10n;
    final origin = shareOriginOf(_shareButton.currentContext ?? context);
    setState(() => _busy = true);
    Directory? staging;
    try {
      final file = await _fullFile();
      if (file == null || !await file.exists()) {
        throw StateError(l10n.trackCoverNoSource);
      }
      // Shared under the song's name, not the cache's.
      final format = await CoverDownloadService.detectCoverFileFormat(file);
      final name = _baseName
          .replaceAll(RegExp(r'[\\/:*?"<>|\x00-\x1f]'), '_')
          .trim();
      staging = await Directory.systemTemp.createTemp('share_cover_');
      final copy = await file.copy(
        p.join(
          staging.path,
          '${name.isEmpty ? 'cover' : name}.${format.extension}',
        ),
      );
      await SharePlus.instance.share(
        ShareParams(
          files: [XFile(copy.path, mimeType: format.mimeType)],
          text: _baseName,
          sharePositionOrigin: origin,
        ),
      );
    } catch (_) {
      if (mounted) {
        showAppSnackBar(context, content: Text(l10n.coverViewerShareFailed));
      }
    } finally {
      if (mounted) setState(() => _busy = false);
      try {
        await staging?.delete(recursive: true);
      } catch (_) {}
    }
  }

  ThemeData _darkTheme(BuildContext context) {
    if (context.isMornye) {
      return MornyeTheme.fromContext(context, brightness: Brightness.dark);
    }
    final theme = Theme.of(context);
    if (theme.brightness == Brightness.dark) return theme;
    return theme.copyWith(
      colorScheme: ColorScheme.fromSeed(
        seedColor: theme.colorScheme.primary,
        brightness: Brightness.dark,
      ),
    );
  }

  Rect _fit(Rect area) {
    if (area.isEmpty) return area;
    final width = math.min(area.width, area.height * _aspect);
    final height = width / _aspect;
    return Rect.fromCenter(center: area.center, width: width, height: height);
  }

  /// The picture's corner at the point of no return.
  static const _dragCorner = 28.0;

  /// Material rounds the picture's corners as a drag takes it toward
  /// closing, fully where letting go would close it.
  double get _draggedCorner =>
      !materialRefreshedLayout(context) || !_dragDismisses || _noReturn <= 0
      ? 0
      : _dragCorner * (_drag.value.dy.abs() / _noReturn).clamp(0.0, 1.0);

  /// Cuts the picture as its page does where it leaves and lands. One tree
  /// throughout.
  Widget _cut(Widget picture) {
    final cut = _cutCorners(picture);
    final header = widget.origin?.header;
    if (header == null || _reduceMotion) return cut;
    // The header's buttons show through as it leaves and lands.
    return HeroCoverFlight(
      header: header,
      along: _home,
      corners: const AlwaysStoppedAnimation(null),
      leaving: true,
      child: cut,
    );
  }

  Widget _cutCorners(Widget picture) => AnimatedBuilder(
    animation: Listenable.merge([_progress, _drag]),
    child: picture,
    builder: (context, picture) {
      final rest = _imageRect.size;
      if (rest.isEmpty) {
        return ClipRRect(clipBehavior: Clip.none, child: picture);
      }
      final (:rect, :corners) = _place;
      final scale = _scaleIn(rect);
      final size = rect.size / scale;
      final whole =
          corners == BorderRadius.zero &&
          (size.width - rest.width).abs() < 0.01 &&
          (size.height - rest.height).abs() < 0.01;
      return ClipRRect(
        clipper: _PictureCut(
          (corners / scale).toRRect(
            Rect.fromCenter(
              center: rest.center(Offset.zero),
              width: size.width,
              height: size.height,
            ),
          ),
        ),
        clipBehavior: whole ? Clip.none : Clip.antiAlias,
        child: picture,
      );
    },
  );

  /// How far a drag has taken the picture toward closing, 0 to 1.
  double get _dragFraction => _viewport.height <= 0
      ? 0
      : (_drag.value.dy.abs() / (_viewport.height * 0.5)).clamp(0.0, 1.0);

  bool get _closing => _route?.status == AnimationStatus.reverse;

  /// Whether the picture moves between its page and its rest now.
  bool get _flies =>
      !_reduceMotion && _origin != null && (!_closing || _flyBack);

  /// The picture's place now, between the page's cover and its rest.
  _CutCover get _place {
    final rest = _imageRect;
    final t = _progress?.value ?? 1;
    final shrink = 1 - 0.25 * _dragFraction;
    final resting = Rect.fromCenter(
      center: rest.center + _drag.value,
      width: rest.width * shrink,
      height: rest.height * shrink,
    );
    final dragged = BorderRadius.circular(_draggedCorner * shrink);
    if (_flies) {
      final (rect: from, corners: cut, header: _) = _origin!;
      return (
        rect: Rect.lerp(from, resting, t)!,
        corners: BorderRadius.lerp(cut, dragged, t.clamp(0.0, 1.0))!,
      );
    }
    final scale = _reduceMotion ? 1.0 : 0.92 + 0.08 * t;
    return (
      rect: Rect.fromCenter(
        center: resting.center,
        width: resting.width * scale,
        height: resting.height * scale,
      ),
      corners: dragged * scale,
    );
  }

  /// How large the picture is in [rect], which it fills without stretching.
  double _scaleIn(Rect rect) =>
      math.max(rect.width / _imageRect.width, rect.height / _imageRect.height);

  /// [_place] as a transform of the picture's resting box.
  Matrix4 _flight() {
    final rest = _imageRect;
    if (rest.isEmpty) return Matrix4.identity();
    final rect = _place.rect;
    final scale = _scaleIn(rect);
    final corner = rect.center - rest.center * scale;
    return Matrix4.identity()
      ..translateByDouble(corner.dx, corner.dy, 0, 1)
      ..scaleByDouble(scale, scale, 1, 1);
  }

  Widget _picture(ColorScheme scheme) {
    final preview = widget.preview;
    final full = _fullImage;
    final fade = AppMotion.effects(
      context,
      const AppMotionSpec(Duration.zero, Curves.linear),
    );
    Widget placeholder() => ColoredBox(
      color: scheme.surfaceContainerHighest,
      child: Center(
        child: AppIcon.adaptive(
          Icons.music_note,
          size: 64,
          color: scheme.onSurfaceVariant,
        ),
      ),
    );
    return Stack(
      fit: StackFit.expand,
      children: [
        if (preview != null)
          Image(
            image: preview,
            fit: BoxFit.contain,
            gaplessPlayback: true,
            errorBuilder: (_, _, _) =>
                full == null ? placeholder() : const SizedBox.shrink(),
          )
        else if (full == null && _full == null)
          placeholder(),
        if (full != null)
          Image(
            key: ValueKey(_full),
            image: full,
            fit: BoxFit.contain,
            gaplessPlayback: true,
            filterQuality: FilterQuality.medium,
            frameBuilder: (_, child, frame, synchronous) => AnimatedOpacity(
              opacity: frame == null ? 0 : 1,
              duration: synchronous ? Duration.zero : fade.duration,
              curve: fade.curve,
              child: child,
            ),
            errorBuilder: (_, _, _) =>
                preview == null ? placeholder() : const SizedBox.shrink(),
          ),
      ],
    );
  }

  Widget _chromeBar(BuildContext context) {
    final l10n = context.l10n;
    final canAct = _full != null && !_busy;
    final share = !Platform.isLinux;
    final edge = detailHeaderEdgeInset(context);
    final bar = SafeArea(
      bottom: false,
      child: Padding(
        padding: EdgeInsetsDirectional.fromSTEB(
          math.max(edge + 4, DesktopWindowButtonRoom.leadingOf(context)),
          8,
          math.max(edge + 4, DesktopWindowButtonRoom.trailingOf(context)),
          16,
        ),
        child: Row(
          children: [
            HeaderCircleButton(
              icon: Icons.close,
              tooltip: desktopTooltip(
                context,
                MaterialLocalizations.of(context).closeButtonTooltip,
                DesktopCommand.dismiss,
              ),
              onPressed: _close,
            ),
            const Spacer(),
            HeaderToolbarGroup(
              children: [
                if (share)
                  HeaderCircleButton(
                    key: _shareButton,
                    icon: Icons.share,
                    tooltip: l10n.trackMetadataShare,
                    onPressed: canAct ? _share : null,
                  ),
                HeaderCircleButton(
                  icon: Icons.save_alt,
                  tooltip: l10n.coverViewerSave,
                  onPressed: canAct ? _save : null,
                ),
              ],
            ),
          ],
        ),
      ),
    );
    // A page's bar frost, there only while a zoomed picture runs under it.
    // The bar keeps its presses from the picture behind it.
    return Listener(
      behavior: HitTestBehavior.opaque,
      child: Stack(
        children: [
          Positioned.fill(
            child: AnimatedOpacity(
              opacity: _zoomed ? 1 : 0,
              duration: AppMotion.effectsFast(
                context,
                const AppMotionSpec(Duration.zero, Curves.linear),
              ).duration,
              child: const TopBarFrost(),
            ),
          ),
          bar,
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final theme = _darkTheme(context);
    final progress = _progress ?? kAlwaysCompleteAnimation;
    return PopScope(
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) return;
        final find = widget.findOrigin;
        if (find != null) _origin = find();
        // A zoomed picture would shrink as a cut-out: it fades instead.
        _flyBack = !_zoomed && _origin != null;
        if (!_flyBack) widget.onLeft?.call();
      },
      child: AnnotatedRegion<SystemUiOverlayStyle>(
        value: SystemUiOverlayStyle.light,
        child: Theme(
          data: theme,
          child: HeaderPalette(
            scheme: theme.colorScheme,
            child: Scaffold(
              backgroundColor: Colors.transparent,
              body: LayoutBuilder(
                builder: (context, constraints) {
                  _viewport = constraints.biggest;
                  final padding = MediaQuery.paddingOf(context);
                  // A computer leaves room around the picture to click.
                  final area = isDesktopPlatform
                      ? EdgeInsets.fromLTRB(
                          48,
                          padding.top + 80,
                          48,
                          padding.bottom + 48,
                        ).deflateRect(Offset.zero & _viewport)
                      : padding.deflateRect(Offset.zero & _viewport);
                  _imageRect = _fit(area);
                  final picture = GestureDetector(
                    behavior: HitTestBehavior.opaque,
                    onDoubleTapDown: (details) =>
                        _doubleTapAt = details.localPosition,
                    onDoubleTap: _toggleZoom,
                    onTapUp: _onTapUp,
                    child: InteractiveViewer(
                      transformationController: _transform,
                      minScale: 1,
                      maxScale: _maxScale,
                      clipBehavior: Clip.none,
                      onInteractionStart: _onInteractionStart,
                      onInteractionUpdate: _onInteractionUpdate,
                      onInteractionEnd: _onInteractionEnd,
                      child: SizedBox.fromSize(
                        size: _viewport,
                        child: Stack(
                          children: [
                            Positioned.fromRect(
                              rect: _imageRect,
                              child: Semantics(
                                image: true,
                                label: _baseName,
                                // Move and round the picture without painting
                                // it again until a decoded frame changes.
                                child: _cut(
                                  RepaintBoundary(
                                    child: _picture(theme.colorScheme),
                                  ),
                                ),
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  );
                  return AnimatedBuilder(
                    animation: Listenable.merge([progress, _drag]),
                    child: AnimatedOpacity(
                      opacity: _chrome ? 1 : 0,
                      duration: AppMotion.effectsFast(
                        context,
                        const AppMotionSpec(Duration.zero, Curves.linear),
                      ).duration,
                      child: _chromeBar(context),
                    ),
                    builder: (context, toolbar) {
                      final shown = progress.value.clamp(0.0, 1.0);
                      final dragged = 1 - _dragFraction;
                      return Stack(
                        fit: StackFit.expand,
                        children: [
                          ColoredBox(
                            color: Colors.black.withValues(
                              alpha: shown * dragged,
                            ),
                          ),
                          Opacity(
                            opacity: _flies ? 1 : shown,
                            child: Transform(
                              transform: _flight(),
                              child: picture,
                            ),
                          ),
                          PositionedDirectional(
                            top: 0,
                            start: 0,
                            end: 0,
                            child: IgnorePointer(
                              ignoring: !_chrome || _closing,
                              child: Opacity(
                                opacity: shown * dragged,
                                child: toolbar,
                              ),
                            ),
                          ),
                        ],
                      );
                    },
                  );
                },
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// Cuts a picture to [cut] of its own box.
class _PictureCut extends CustomClipper<RRect> {
  const _PictureCut(this.cut);

  final RRect cut;

  @override
  RRect getClip(Size size) => cut;

  @override
  bool shouldReclip(_PictureCut oldClipper) => cut != oldClipper.cut;
}
