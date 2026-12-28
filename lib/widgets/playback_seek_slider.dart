import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mornye/l10n/l10n.dart';
import 'package:mornye/providers/music_player_provider.dart';
import 'package:mornye/theme/mornye_theme.dart';
import 'package:mornye/utils/desktop_platform.dart';
import 'package:mornye/utils/playback_seek_preview.dart';
import 'package:mornye/widgets/expressive_seek_track.dart';
import 'package:mornye/widgets/motion/place_glide.dart';
import 'package:mornye/widgets/mornye_player_slider.dart';

/// Keep position reports inside the slider, below the bar's layout, theme
/// and any opening animation. A hidden player reads once until it returns.
Widget playerSeekSlider({
  required String? mediaId,
  required Duration duration,
  PlaybackSeekPreview? preview,
  bool hairline = false,
  bool edgeAligned = false,
  bool bare = false,
}) => _PlayerSeekSlider(
  mediaId: mediaId,
  duration: duration,
  preview: preview,
  hairline: hairline,
  edgeAligned: edgeAligned,
  bare: bare,
);

/// Keeps the handle's place from one song to the next, so it travels to the
/// start of the new one.
class _PlayerSeekSlider extends ConsumerStatefulWidget {
  const _PlayerSeekSlider({
    required this.mediaId,
    required this.duration,
    required this.preview,
    required this.hairline,
    required this.edgeAligned,
    required this.bare,
  });

  final String? mediaId;
  final Duration duration;
  final PlaybackSeekPreview? preview;
  final bool hairline;
  final bool edgeAligned;
  final bool bare;

  @override
  ConsumerState<_PlayerSeekSlider> createState() => _PlayerSeekSliderState();
}

class _PlayerSeekSliderState extends ConsumerState<_PlayerSeekSlider>
    with SingleTickerProviderStateMixin {
  late final PlaceGlide _place;

  @override
  void initState() {
    super.initState();
    _place = PlaceGlide(this);
  }

  @override
  void dispose() {
    _place.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final _PlayerSeekSlider(
      :mediaId,
      :duration,
      :preview,
      :hairline,
      :edgeAligned,
      :bare,
    ) = widget;
    final follow = TickerMode.valuesOf(context).enabled ? ref.watch : ref.read;
    final position = mediaId == null
        ? Duration.zero
        : follow(playbackPositionProvider);
    _place.follow(
      context,
      media: mediaId,
      position: position,
      duration: duration,
    );
    // A song can change before the next frame, even before a tap wins its
    // gesture. Its old controls may also still be fading into the lyrics.
    final track = preview?.trackGeneration;
    final slider = PlaybackSeekSlider(
      key: ValueKey((mediaId, track)),
      position: position,
      duration: duration,
      place: _place,
      playing:
          !bare &&
          follow(playbackPlayingProvider) &&
          !follow(playbackLoadingProvider),
      onSeek: (target) async {
        // The desktop bars can receive pointer up before their new item builds.
        if (ref.read(currentMediaItemProvider).value?.id != mediaId) return;
        await ref.read(musicPlayerControllerProvider).seek(target);
      },
      preview: preview,
      trackGeneration: track,
      hairline: hairline,
      edgeAligned: edgeAligned,
      bare: bare,
    );
    if (!context.isMornye || isDesktopPlatform) return slider;
    // A drag starts at the song's place, not at the last one reported.
    return Listener(
      onPointerDown: (_) => ref.invalidate(playbackPositionProvider),
      child: slider,
    );
  }
}

/// Previews scrubbing locally and seeks once when the gesture ends.
class PlaybackSeekSlider extends StatefulWidget {
  final Duration position;
  final Duration duration;
  final Future<void> Function(Duration) onSeek;
  final PlaybackSeekPreview? preview;
  final bool playing;

  /// The song these controls were built for in the shared [preview].
  final int? trackGeneration;

  /// Material only: where the handle is while it glides to a new
  /// [position]; without it the handle is there at once.
  final PlaceGlide? place;

  /// Mornye only: a hairline track with no side inset, for the desktop
  /// player capsule.
  final bool hairline;

  /// The track reaches both ends of the slider instead of leaving room for
  /// the thumb, to line up with the artwork above it.
  final bool edgeAligned;

  /// Material only: a plain slider that fills its box and takes its whole
  /// look from the [SliderTheme], for the desktop player's edge.
  final bool bare;

  const PlaybackSeekSlider({
    super.key,
    required this.position,
    required this.duration,
    required this.onSeek,
    this.preview,
    this.trackGeneration,
    this.playing = false,
    this.place,
    this.hairline = false,
    this.edgeAligned = false,
    this.bare = false,
  });

  @override
  State<PlaybackSeekSlider> createState() => _PlaybackSeekSliderState();
}

class _PlaybackSeekSliderState extends State<PlaybackSeekSlider> {
  double? _previewMs;
  int _gestureGeneration = 0;
  Object? _previewSession;

  bool get _stale =>
      widget.trackGeneration != null &&
      widget.trackGeneration != widget.preview?.trackGeneration;

  void _start(double value) {
    if (_stale) return;
    _gestureGeneration++;
    widget.place?.held = true;
    _previewSession = widget.preview?.begin(
      Duration(milliseconds: value.round()),
    );
  }

  void _preview(double value) {
    if (_stale) return;
    setState(() => _previewMs = value);
    final session = _previewSession;
    if (session != null) {
      widget.preview?.update(session, Duration(milliseconds: value.round()));
    }
  }

  /// Whether a finger holds the Material track, which answers it.
  bool _held = false;

  void _hold(double value) {
    setState(() => _held = true);
    _start(value);
  }

  Future<void> _letGo(double value) {
    setState(() => _held = false);
    return _commit(value);
  }

  Future<void> _adjust(double value) {
    _start(value);
    _preview(value);
    return _commit(value);
  }

  Future<void> _commit(double value) async {
    final generation = _gestureGeneration;
    final preview = widget.preview;
    final session = _previewSession;
    try {
      if (_stale) return;
      await widget.onSeek(Duration(milliseconds: value.round()));
    } finally {
      preview?.end(session);
      if (mounted && generation == _gestureGeneration) {
        widget.place?.held = false;
        setState(() => _previewMs = null);
      }
    }
  }

  /// Nothing was chosen, so the song goes on where it is.
  void _cancel() {
    widget.preview?.end(_previewSession);
    widget.place?.held = false;
    setState(() => _previewMs = null);
  }

  @override
  void dispose() {
    final preview = widget.preview;
    final session = _previewSession;
    // The next song's line follows again, though this one's finger stayed.
    if (_previewMs != null || _held) widget.place?.held = false;
    // Rotation or track replacement can remove this slider during layout.
    // Notify surviving lyrics/time labels after that frame has finished.
    WidgetsBinding.instance.addPostFrameCallback((_) => preview?.end(session));
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final durationMs = widget.duration.inMilliseconds;
    final enabled = durationMs > 0;
    final maxMs = enabled ? durationMs.toDouble() : 1.0;
    if (context.isMornye) {
      final currentMs = (_previewMs ?? widget.position.inMilliseconds)
          .clamp(0, maxMs)
          .toDouble();
      String percentage(double milliseconds) =>
          '${(milliseconds / maxMs * 100).clamp(0, 100).round()}%';
      return Semantics(
        label: context.l10n.playbackSeekBar,
        slider: true,
        enabled: enabled,
        excludeSemantics: true,
        value: percentage(currentMs),
        increasedValue: enabled
            ? percentage((currentMs + 5000).clamp(0, maxMs).toDouble())
            : null,
        decreasedValue: enabled
            ? percentage((currentMs - 5000).clamp(0, maxMs).toDouble())
            : null,
        onIncrease: enabled
            ? () => _adjust((currentMs + 5000).clamp(0, maxMs).toDouble())
            : null,
        onDecrease: enabled
            ? () => _adjust((currentMs - 5000).clamp(0, maxMs).toDouble())
            : null,
        child: IgnorePointer(
          ignoring: !enabled,
          child: MornyePlayerSlider(
            activeColor:
                SliderTheme.of(context).activeTrackColor ?? Colors.white,
            inactiveColor:
                SliderTheme.of(context).inactiveTrackColor ?? Colors.white12,
            value: enabled ? currentMs : 0,
            max: maxMs,
            trackHeight: widget.hairline ? 2 : 6,
            height: widget.hairline ? 10 : 44,
            inset: widget.hairline || widget.edgeAligned
                ? 0
                : MornyePlayerSlider.horizontalInset,
            onChangeStart: _start,
            onChanged: _preview,
            onChangeEnd: _commit,
            onChangeCancel: _cancel,
          ),
        ),
      );
    }
    final place = widget.place;
    final previewMs = _previewMs;
    Widget handle(double milliseconds) => Slider(
      value: enabled ? milliseconds.clamp(0, maxMs) : 0,
      max: maxMs,
      // Edge aligned keeps the default 48dp height around the 20dp thumb.
      padding: widget.bare
          ? EdgeInsets.zero
          : widget.edgeAligned
          ? const EdgeInsets.symmetric(vertical: 14)
          : null,
      onChangeStart: enabled ? _hold : null,
      onChanged: enabled ? _preview : null,
      onChangeEnd: enabled ? _letGo : null,
    );
    final slider = MergeSemantics(
      child: Semantics(
        label: context.l10n.playbackSeekBar,
        child: ListenableBuilder(
          listenable: place ?? kAlwaysCompleteAnimation,
          builder: (context, _) => handle(
            previewMs ??
                (place == null
                    ? widget.position.inMilliseconds.toDouble()
                    : place.value * maxMs),
          ),
        ),
      ),
    );
    if (widget.bare) return slider;
    return ExpressiveSeekTrack(
      playing:
          widget.playing &&
          enabled &&
          widget.position < widget.duration &&
          _previewMs == null,
      held: _held,
      child: slider,
    );
  }
}
