import 'dart:io';

import 'package:flutter/foundation.dart' show ValueListenable;
import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:mornye/providers/settings_provider.dart';
import 'package:mornye/theme/app_motion.dart';
import 'package:mornye/widgets/player_underlay.dart';
import 'package:video_player/video_player.dart';
import 'package:mornye/utils/logger.dart';
import 'package:mornye/services/music_player_service.dart';

final _log = AppLogger('MotionHeaderBanner');

class MotionHeaderBanner extends ConsumerStatefulWidget {
  final String videoUrl;
  final Widget fallback;
  final ValueChanged<double>? onAspectRatioChanged;
  final VoidCallback? onError;
  final VideoPlayerController? controller;

  /// How long the video dissolves in over [fallback]. Null dissolves on the
  /// effects spring of the app's style, and over 400 ms with reduced
  /// motion. Zero cuts it in.
  final Duration? fadeDuration;

  /// False lets an underlay hold this video still in its picture while a
  /// route moves over it, as a cover the size of a thumbnail may be.
  final bool keepsUnderlayLive;

  const MotionHeaderBanner({
    super.key,
    required this.videoUrl,
    required this.fallback,
    this.onAspectRatioChanged,
    this.onError,
    this.controller,
    this.fadeDuration,
    this.keepsUnderlayLive = true,
  });

  /// Number of banners actively playing video on screen. Underlays skip
  /// snapshotting while a video banner is playing so motion artwork stays live.
  static final ValueNotifier<int> activeVideoCount = ValueNotifier<int>(0);

  /// True while any [MotionHeaderBanner] is actively playing video.
  static bool get hasActiveVideo => activeVideoCount.value > 0;

  @override
  ConsumerState<MotionHeaderBanner> createState() => _MotionHeaderBannerState();
}

class _MotionHeaderBannerState extends ConsumerState<MotionHeaderBanner>
    with WidgetsBindingObserver {
  /// Banners showing each borrowed controller. It plays while any of them is
  /// visible, so an outgoing copy (a cover fading out as the player rotates)
  /// cannot pause the video the incoming one shows.
  static final _borrowers =
      <VideoPlayerController, Set<_MotionHeaderBannerState>>{};

  VideoPlayerController? _controller;
  bool _ownsController = true;
  bool _ready = false;
  bool _failed = false;
  bool _headerVisible = true;
  bool _reduceMotion = false;
  bool _initializedOnce = false;
  bool _countedActive = false;
  bool _inUnderlay = false;
  ValueListenable<TickerModeData>? _tickerMode;

  void _setActiveVideo(bool playing) {
    // A video above the underlay, such as the full player's own cover, is
    // not in its picture and must not keep it live.
    final active = playing && _inUnderlay && widget.keepsUnderlayLive;
    if (_countedActive == active) return;
    _countedActive = active;
    final next = MotionHeaderBanner.activeVideoCount.value + (active ? 1 : -1);
    MotionHeaderBanner.activeVideoCount.value = next < 0 ? 0 : next;
  }

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    ref.listenManual(settingsProvider.select((s) => s.motionArtworkEnabled), (
      _,
      enabled,
    ) {
      _disposeController();
      _ready = false;
      _failed = false;
      if (enabled && !_reduceMotion) _initialize();
    });
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _inUnderlay = PlayerUnderlay.holds(context);
    final header = context
        .dependOnInheritedWidgetOfExactType<FlexibleSpaceBarSettings>();
    // A collapsed FlexibleSpaceBar hides its background with opacity only;
    // its TickerMode remains enabled while the pinned toolbar is visible.
    _headerVisible = header == null || header.currentExtent > header.minExtent;
    final reduceMotion = MediaQuery.disableAnimationsOf(context);
    final reduceChanged = reduceMotion != _reduceMotion;
    _reduceMotion = reduceMotion;
    // TickerMode is off while this subtree is hidden: covered by an opaque
    // route (Navigator offstages it) or on an inactive shell tab. Follow it
    // so the decoder doesn't keep running behind other screens.
    final notifier = TickerMode.getValuesNotifier(context);
    if (!identical(notifier, _tickerMode)) {
      _tickerMode?.removeListener(_syncPlayback);
      _tickerMode = notifier;
      notifier.addListener(_syncPlayback);
    }
    if (reduceMotion) {
      if (_controller != null) {
        _disposeController();
        _ready = false;
        _failed = false;
      }
      _initializedOnce = true;
      return;
    }
    if (!_initializedOnce || reduceChanged) {
      _initializedOnce = true;
      _initialize();
    } else {
      _syncPlayback();
    }
  }

  bool get _visible {
    final lifecycle = WidgetsBinding.instance.lifecycleState;
    final appVisible =
        lifecycle == null || lifecycle == AppLifecycleState.resumed;
    return !_reduceMotion &&
        appVisible &&
        _headerVisible &&
        (_tickerMode?.value.enabled ?? true);
  }

  void _syncPlayback() {
    final controller = _controller;
    if (controller == null || !_ready) {
      _setActiveVideo(false);
      return;
    }
    final shouldPlay = _ownsController
        ? _visible
        : _borrowers[controller]?.any((banner) => banner._visible) ?? false;
    _setActiveVideo(shouldPlay);
    if (controller.value.isPlaying == shouldPlay) return;
    if (shouldPlay) {
      controller.play();
    } else {
      controller.pause();
    }
  }

  @override
  void didUpdateWidget(MotionHeaderBanner oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.videoUrl != widget.videoUrl ||
        oldWidget.controller != widget.controller) {
      _disposeController();
      _ready = false;
      _failed = false;
      _initialize();
    }
  }

  Future<void> _initialize() async {
    if (_reduceMotion || !ref.read(settingsProvider).motionArtworkEnabled) {
      return;
    }
    final prepared = widget.controller;
    if (prepared != null && prepared.value.isInitialized) {
      _ownsController = false;
      _controller = prepared;
      _borrowers.putIfAbsent(prepared, () => {}).add(this);
      _ready = true;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted || !identical(prepared, _controller)) return;
        widget.onAspectRatioChanged?.call(prepared.value.aspectRatio);
        _syncPlayback();
      });
      return;
    }
    _ownsController = true;
    final url = widget.videoUrl.trim();
    if (url.isEmpty) {
      setState(() => _failed = true);
      return;
    }

    final uri = Uri.tryParse(url);
    final options = VideoPlayerOptions(mixWithOthers: true);
    final controller = uri?.scheme == 'file' || url.startsWith('/')
        ? VideoPlayerController.file(
            uri?.scheme == 'file' ? File.fromUri(uri!) : File(url),
            videoPlayerOptions: options,
          )
        : VideoPlayerController.networkUrl(
            Uri.parse(url),
            formatHint: uri?.path.toLowerCase().endsWith('.m3u8') == true
                ? VideoFormat.hls
                : null,
            videoPlayerOptions: options,
          );
    _controller = controller;
    try {
      await controller.initialize();
      if (!mounted || !identical(controller, _controller)) return;
      await controller.setVolume(0);
      await controller.setLooping(true);
      if (!mounted || !identical(controller, _controller)) return;
      setState(() => _ready = true);
      widget.onAspectRatioChanged?.call(controller.value.aspectRatio);
      _syncPlayback();
    } catch (e) {
      _log.w('Failed to play motion banner: $e');
      if (!mounted || !identical(controller, _controller)) return;
      _disposeController();
      setState(() => _failed = true);
      widget.onError?.call();
    } finally {
      await restoreMusicAudioSessionAfterVideo();
    }
  }

  void _disposeController() {
    _setActiveVideo(false);
    final controller = _controller;
    _controller = null;
    if (controller == null) return;
    if (_ownsController) {
      controller.dispose();
      return;
    }
    final borrowers = _borrowers[controller]?..remove(this);
    if (borrowers == null || borrowers.isEmpty) {
      _borrowers.remove(controller);
      controller.pause();
    } else {
      borrowers.first._syncPlayback();
    }
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    _syncPlayback();
  }

  @override
  void dispose() {
    _tickerMode?.removeListener(_syncPlayback);
    WidgetsBinding.instance.removeObserver(this);
    _disposeController();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final reduceMotion = MediaQuery.disableAnimationsOf(context);
    if (reduceMotion ||
        !ref.watch(settingsProvider.select((s) => s.motionArtworkEnabled))) {
      return widget.fallback;
    }
    final controller = _controller;
    final showVideo = _ready && !_failed && controller != null;
    final explicit = widget.fadeDuration;
    final fade = explicit != null
        ? AppMotionSpec(MotionPace.duration(explicit), Curves.linear)
        : AppMotion.effects(
            context,
            const AppMotionSpec(Duration(milliseconds: 400), Curves.linear),
          );

    return Stack(
      fit: StackFit.expand,
      children: [
        widget.fallback,
        AnimatedOpacity(
          opacity: showVideo ? 1.0 : 0.0,
          duration: fade.duration,
          curve: fade.curve,
          child: showVideo
              ? FittedBox(
                  fit: BoxFit.cover,
                  alignment: Alignment.topCenter,
                  clipBehavior: Clip.hardEdge,
                  child: SizedBox(
                    width: controller.value.size.width,
                    height: controller.value.size.height,
                    child: VideoPlayer(controller),
                  ),
                )
              : const SizedBox.shrink(),
        ),
      ],
    );
  }
}
