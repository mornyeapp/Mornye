import 'dart:async';

import 'package:cupertino_ui/cupertino_ui.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:mornye/l10n/l10n.dart';
import 'package:mornye/providers/music_player_provider.dart';
import 'package:mornye/providers/settings_provider.dart';
import 'package:mornye/providers/system_volume_provider.dart';
import 'package:mornye/theme/mornye_theme.dart';
import 'package:mornye/widgets/app_alert_dialog.dart';
import 'package:mornye/widgets/app_icon.dart';
import 'package:mornye/widgets/app_slider.dart';
import 'package:mornye/widgets/desktop/desktop_volume_scroll.dart';
import 'package:mornye/widgets/mornye_player_slider.dart';
import 'package:mornye/widgets/motion/glyph_swap.dart';
import 'package:mornye/utils/logger.dart';
import 'package:mornye/utils/loud_volume_guard.dart';
import 'package:mornye/services/music_playback_deck.dart';
import 'package:mornye/services/playback_output_volume.dart';
import 'package:mornye/services/cast_output.dart';
import 'package:mornye/widgets/playback_route_label.dart'
    show wirelessOutputNameProvider;

export 'package:mornye/providers/system_volume_provider.dart';

/// Volume slider for the player and USB settings.
/// Mornye draws its glass slider between speaker glyphs; Material draws the
/// expressive slider between volume icons.
class PlayerVolumeControl extends ConsumerStatefulWidget {
  const PlayerVolumeControl({
    super.key,
    this.foreground = Colors.white,
    this.compact = false,
    this.trackOnly = false,
    this.levelBelow = false,
    this.upright = false,
    this.dac,
  });

  /// The settings page targets only its DAC, even while another device
  /// plays or before a song opens the USB output.
  final ({UsbVolumeState level, Future<void> Function(double) write})? dac;

  /// Material only: stands and fills from the bottom, in a tall box.
  final bool upright;

  /// Mornye only: the tint of the slider and glyphs over the player artwork.
  final Color foreground;

  /// The desktop player's small form, with one speaker glyph: after the
  /// slider in the Mornye capsule, before it in the Material island.
  final bool compact;

  /// Mornye only: the player bar's volume pill, a bare track; the pill's
  /// speaker is a button of its own.
  final bool trackOnly;

  /// Material only: the level shown while dragging opens under the slider,
  /// as in desktop Now Playing, where the slider sits at the window's top.
  final bool levelBelow;

  @override
  ConsumerState<PlayerVolumeControl> createState() =>
      _PlayerVolumeControlState();
}

class _PlayerVolumeControlState extends ConsumerState<PlayerVolumeControl> {
  double? _preview;
  double? _pendingVolume;
  bool _dragging = false;
  bool _writing = false;
  final _loud = LoudVolumeGuard();

  /// How a finger holds the Mornye track, for the speakers beside it.
  final _touch = ValueNotifier(MornyePlayerSlider.restingTouch);

  /// The value a touch on the Mornye bar began with, until it moves away.
  double? _resting;

  /// The volume the platform last reported, kept by [build].
  double? _volume;
  Object? _gestureRoute;

  @override
  void dispose() {
    _touch.dispose();
    super.dispose();
  }

  Object get _route {
    if (widget.dac case final control?) {
      final level = control.level;
      return (level.deviceId, level.token, level.software);
    }
    final remote = ref.read(soundsBesideRemoteProvider)
        ? null
        : ref.read(activeRemotePlaybackProvider);
    return remote ??
        (
          usbHardwareVolume.value?.token,
          usbHardwareVolume.value?.software,
          useFineVolume,
          usbAudioStatus.value.device,
          CastOutput.instance.deviceId,
          fineVolumeAvailable
              ? ref.read(wirelessOutputNameProvider).value
              : null,
        );
  }

  void _startGesture() {
    _dragging = true;
    _gestureRoute = _route;
    _loud.startGesture();
  }

  void _changeStart(double value) {
    _startGesture();
    _resting = value;
  }

  /// The slider first repeats the value it has, which is not a change.
  void _change(double value) {
    if (value == _resting) return;
    _resting = null;
    _request(value);
  }

  /// Ends a touch that leaves the volume where it is.
  void _letGo() {
    if (!_dragging) return;
    _dragging = false;
    if (!_writing && mounted) setState(() => _preview = null);
  }

  /// A change made on the bar, including one it sends to a paired device.
  /// With Confirm loud volume on, a move past the level stops there and
  /// asks. Volume buttons and commands from a paired device never come
  /// through here.
  void _request(double value) {
    if (_gestureRoute != null && _gestureRoute != _route) return;
    final remote =
        widget.dac == null &&
        !ref.read(soundsBesideRemoteProvider) &&
        ref.read(activeRemotePlaybackProvider) != null;
    final usb = widget.dac?.level ?? usbHardwareVolume.value;
    if (!remote) {
      if (usb != null) {
        value = usb.snap(value);
      } else if (useFineVolume) {
        value = (value * 100).round() / 100;
      }
    }
    final settings = ref.read(settingsProvider);
    final level = settings.confirmLoudVolume
        ? settings.loudVolumeLevel / 100
        : null;
    final step = _loud.request(
      from: _preview ?? _volume ?? value,
      to: value,
      level: level,
    );
    final intervals = remote ? null : usb?.intervals;
    final limited = step.value < value && intervals != null
        ? (step.value * intervals).floor() / intervals
        : step.value;
    _setVolume(limited);
    if (step.ask) unawaited(_confirmLoud(level!));
  }

  /// The end of a touch repeats a value the bar already had: the last one it
  /// reported, or on the expressive slider the one it was given, which can
  /// be a frame old. While asking, the guard already holds the finger's.
  void _end(double value) {
    if (!_loud.asking) _request(value);
  }

  void _changeEnd(double value) {
    _dragging = false;
    _end(value);
  }

  Future<void> _confirmLoud(double level) async {
    final route = _route;
    final l10n = context.l10n;
    final confirmed = await showAppConfirmDialog(
      context,
      title: l10n.confirmLoudVolumeTitle,
      message: l10n.confirmLoudVolumeMessage('${(level * 100).round()}%'),
      confirmLabel: l10n.confirmLoudVolumeContinue,
      cancelIsDefault: true,
      filled: false,
    );
    final target = _loud.answer(confirmed: confirmed);
    if (target != null && mounted && route == _route) _setVolume(target);
  }

  void _setVolume(double value) {
    setState(() => _preview = value);
    _pendingVolume = value;
    if (!_writing) unawaited(_flushVolume());
  }

  Future<void> _flushVolume() async {
    _writing = true;
    final remote = ref.read(soundsBesideRemoteProvider)
        ? null
        : ref.read(activeRemotePlaybackProvider);
    final Future<void> Function(double) write =
        widget.dac?.write ??
        remote?.setVolume ??
        (useFineVolume
            ? (double value) =>
                  FinePlayerVolume.instance.setPercent((value * 100).round())
            : ref.read(systemVolumeWriterProvider));
    final route = _route;
    try {
      // Send changes during the gesture. If the platform is still processing
      // a write, keep only the newest value instead of queuing stale positions.
      while (mounted && _pendingVolume != null) {
        if (_route != route) {
          _pendingVolume = null;
          break;
        }
        final value = _pendingVolume!;
        _pendingVolume = null;
        try {
          await write(value);
        } catch (error) {
          AppLogger('PlayerVolume').w('Could not set volume: $error');
        }
      }
    } finally {
      _writing = false;
      if (mounted && !_dragging) setState(() => _preview = null);
    }
  }

  @override
  Widget build(BuildContext context) {
    if (widget.dac == null && fineVolumeAvailable) {
      ref.watch(wirelessOutputNameProvider);
    }
    // While another device plays in this one's place, the slider sets its
    // volume. While this one sounds too, it sets this one's.
    final remote =
        widget.dac == null &&
        ref.watch(activeRemotePlaybackProvider) != null &&
        !ref.watch(soundsBesideRemoteProvider);
    final usb = remote
        ? null
        : widget.dac?.level ??
              ref.watch(usbVolumeProvider).value ??
              usbHardwareVolume.value;
    final fine = !remote && usb == null && fineVolumeAvailable
        ? ref.watch(fineVolumeProvider).value
        : null;
    final volume = remote
        ? ref.watch(activeRemoteVolumeProvider).value
        : fine != null
        ? fine / 100
        : usb == null
        ? ref.watch(systemVolumeProvider).value
        : usb.available
        ? usb.fraction
        : null;
    _volume = volume;
    final value =
        ((_gestureRoute == null || _gestureRoute == _route ? _preview : null) ??
                volume ??
                0)
            .clamp(0.0, 1.0);
    final delta = usb?.intervals != null
        ? 1 / usb!.intervals!
        : fine != null
        ? 0.01
        : 0.05;
    String percentage(double volume) => usb == null
        ? '${(volume * 100).round()}%'
        : usb.dbLabel(usb.minDb + usb.snap(volume) * (usb.maxDb - usb.minDb));
    final control = Semantics(
      label: usb == null
          ? fine == null
                ? context.l10n.nowPlayingVolume
                : context.l10n.precisePlayerVolume
          : usb.software
          ? context.l10n.usbSoftwareVolume
          : context.l10n.usbHardwareVolume,
      slider: true,
      enabled: volume != null,
      excludeSemantics: true,
      value: volume == null ? null : percentage(value),
      increasedValue: volume == null
          ? null
          : percentage((value + delta).clamp(0, 1)),
      decreasedValue: volume == null
          ? null
          : percentage((value - delta).clamp(0, 1)),
      onIncrease: volume == null
          ? null
          : () {
              _loud.startGesture();
              _gestureRoute = _route;
              _request((value + delta).clamp(0, 1));
            },
      onDecrease: volume == null
          ? null
          : () {
              _loud.startGesture();
              _gestureRoute = _route;
              _request((value - delta).clamp(0, 1));
            },
      child: Padding(
        // The compact track starts 12 pt in; the speaker ends 12.5 pt in.
        padding: widget.trackOnly || (widget.compact && !context.isMornye)
            ? EdgeInsets.zero
            : widget.compact
            ? const EdgeInsetsDirectional.fromSTEB(12, 0, 12.5, 0)
            : const EdgeInsets.symmetric(horizontal: 28),
        child: !context.isMornye
            ? _materialSlider(
                context,
                value,
                enabled: volume != null,
                level: percentage(value),
              )
            : widget.trackOnly
            ? IgnorePointer(
                ignoring: volume == null,
                // An 8 pt white track with no knob, as the reference app's
                // player bar pill; muted, the whole track is dim.
                child: MornyePlayerSlider(
                  label: fine != null || usb != null ? percentage(value) : null,
                  value: value,
                  height: 24,
                  inset: 0,
                  trackHeight: 8,
                  activeColor: widget.foreground,
                  inactiveColor: widget.foreground.withValues(alpha: 0.33),
                  onChangeStart: _changeStart,
                  onChanged: _change,
                  onChangeEnd: _changeEnd,
                  onChangeCancel: _letGo,
                ),
              )
            : Row(
                children: [
                  if (!widget.compact) ...[
                    _VolumeSpeaker(
                      touch: _touch,
                      left: Directionality.of(context) == TextDirection.ltr,
                      icon: Icon(
                        CupertinoIcons.speaker_fill,
                        size: 16,
                        color: widget.foreground,
                      ),
                    ),
                    const SizedBox(width: 10),
                  ],
                  Expanded(
                    child: LayoutBuilder(
                      builder: (context, constraints) => IgnorePointer(
                        ignoring: volume == null,
                        child: Opacity(
                          opacity: volume == null ? 0.4 : 1,
                          // Compact: the capsule's 35 pt, a 6 pt track and a
                          // 24 by 13 pt white knob, as the reference app's.
                          child: MornyePlayerSlider(
                            label: fine != null || usb != null
                                ? percentage(value)
                                : null,
                            value: value,
                            height: widget.compact ? 35 : 44,
                            inset: widget.compact
                                ? 0
                                : MornyePlayerSlider.horizontalInset,
                            knob: widget.compact ? const Size(24, 13) : null,
                            activeColor: widget.foreground.withValues(
                              alpha: widget.compact ? 0.85 : 0.70,
                            ),
                            inactiveColor: widget.foreground.withValues(
                              alpha: 0.12,
                            ),
                            touch: _touch,
                            onChangeStart: _changeStart,
                            onChanged: _change,
                            onChangeEnd: _changeEnd,
                            onChangeCancel: _letGo,
                          ),
                        ),
                      ),
                    ),
                  ),
                  SizedBox(width: widget.compact ? 13 : 10),
                  if (widget.compact)
                    Icon(
                      CupertinoIcons.speaker_3_fill,
                      size: 22,
                      color: widget.foreground.withValues(alpha: 0.9),
                    )
                  else
                    _VolumeSpeaker(
                      touch: _touch,
                      left: Directionality.of(context) == TextDirection.rtl,
                      icon: Icon(
                        CupertinoIcons.speaker_3_fill,
                        size: 16,
                        color: widget.foreground,
                      ),
                    ),
                ],
              ),
      ),
    );
    return DesktopVolumeScroll(
      child: widget.upright && !context.isMornye
          ? RotatedBox(quarterTurns: 3, child: control)
          : control,
    );
  }

  /// The expressive slider has no drag-start callback, so the pointer marks
  /// the drag that keeps system-volume echoes from resetting the thumb.
  /// [level] is the percentage its bubble shows while held.
  Widget _materialSlider(
    BuildContext context,
    double value, {
    required bool enabled,
    required String level,
  }) {
    final colors = Theme.of(context).colorScheme;
    return Row(
      children: [
        // The speaker pops to muted and back as the level reaches zero.
        RotatedBox(
          quarterTurns: widget.upright ? 1 : 0,
          child: GlyphSwap(
            value: value <= 0,
            child: AppIcon(
              value <= 0
                  ? Icons.volume_mute_rounded
                  : Icons.volume_down_rounded,
              size: 20,
              color: colors.onSurfaceVariant,
            ),
          ),
        ),
        const SizedBox(width: 8),
        Expanded(
          child: IgnorePointer(
            ignoring: !enabled,
            child: Opacity(
              opacity: enabled ? 1 : 0.4,
              child: Listener(
                onPointerDown: (_) => _startGesture(),
                onPointerUp: (_) => _letGo(),
                onPointerCancel: (_) => _letGo(),
                child: AppSlider(
                  // As thin as the seek bar above it, with a shorter handle,
                  // so volume stays secondary to it.
                  trackThickness: 4,
                  thumbLength: 20,
                  value: value,
                  // A bubble would lie on its side beside a standing one.
                  label: widget.upright ? null : level,
                  valueIndicatorBelow: widget.levelBelow,
                  onChanged: enabled ? _request : null,
                  onChangeEnd: _end,
                ),
              ),
            ),
          ),
        ),
        if (!widget.compact) ...[
          const SizedBox(width: 8),
          AppIcon(
            Icons.volume_up_rounded,
            size: 20,
            color: colors.onSurfaceVariant,
          ),
        ],
      ],
    );
  }
}

/// A speaker at the [left] or right end of the Mornye volume track. It
/// brightens with the held track and moves aside when its end is pulled.
class _VolumeSpeaker extends StatelessWidget {
  const _VolumeSpeaker({
    required this.touch,
    required this.left,
    required this.icon,
  });

  final ValueNotifier<MornyeSliderTouch> touch;
  final bool left;
  final Widget icon;

  @override
  Widget build(BuildContext context) => ValueListenableBuilder(
    valueListenable: touch,
    child: icon,
    builder: (context, touch, icon) {
      final (:held, :pull) = touch;
      return Transform.translate(
        offset: Offset(left == pull < 0 ? pull : 0, 0),
        child: Opacity(opacity: 0.54 + 0.46 * held.clamp(0, 1), child: icon),
      );
    },
  );
}
