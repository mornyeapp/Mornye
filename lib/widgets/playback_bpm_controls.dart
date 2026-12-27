import 'package:cupertino_ui/cupertino_ui.dart' show CupertinoTextField;
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mornye/l10n/l10n.dart';
import 'package:mornye/models/settings.dart';
import 'package:mornye/providers/song_bpm_provider.dart';
import 'package:mornye/services/song_bpm.dart';
import 'package:mornye/theme/app_tokens.dart';
import 'package:mornye/theme/mornye_theme.dart';
import 'package:mornye/utils/beat_taps.dart';
import 'package:mornye/utils/desktop_platform.dart';
import 'package:mornye/widgets/app_icon.dart';
import 'package:mornye/widgets/app_icon_button.dart';
import 'package:mornye/widgets/desktop/desktop_page_controls.dart';
import 'package:mornye/widgets/desktop/desktop_push_button.dart';
import 'package:mornye/widgets/expressive_button.dart';

/// Reads the time of a tap; a test sets its own.
@visibleForTesting
Duration Function()? debugBeatTapClock;

/// The playing song's tempo in beats a minute, typed or stepped. It sets the
/// speed that brings the song there: [onSpeed] saves it.
///
/// Under it the listener taps along, halves or doubles the song's own tempo
/// where the measured one is wrong. That changes no speed.
class PlaybackBpmControls extends ConsumerStatefulWidget {
  const PlaybackBpmControls({
    super.key,
    required this.speed,
    required this.enabled,
    required this.onSpeed,
  });

  /// The speed the song plays at now.
  final double speed;
  final bool enabled;
  final ValueChanged<double> onSpeed;

  @override
  ConsumerState<PlaybackBpmControls> createState() =>
      _PlaybackBpmControlsState();
}

class _PlaybackBpmControlsState extends ConsumerState<PlaybackBpmControls> {
  final _field = TextEditingController();
  final _focus = FocusNode();
  final _clock = Stopwatch()..start();
  final _taps = BeatTaps();

  /// A typed tempo was past what the speed allows.
  bool _pastRange = false;

  int? _bpm;
  int? get _target => switch (_bpm) {
    final bpm? => (bpm * widget.speed).round(),
    null => null,
  };

  @override
  void initState() {
    super.initState();
    _focus.addListener(_focusChanged);
  }

  @override
  void didUpdateWidget(PlaybackBpmControls oldWidget) {
    super.didUpdateWidget(oldWidget);
    _showTarget();
  }

  @override
  void dispose() {
    _focus.dispose();
    _field.dispose();
    super.dispose();
  }

  void _focusChanged() {
    if (_focus.hasFocus) {
      _field.selection = TextSelection(
        baseOffset: 0,
        extentOffset: _field.text.length,
      );
    } else {
      _submit();
    }
  }

  /// Follows the speed, but never what is being typed.
  void _showTarget() {
    if (_focus.hasFocus) return;
    final text = _target?.toString() ?? '';
    if (_field.text != text) _field.text = text;
  }

  static int _slowest(int bpm) => (bpm * minPlaybackSpeed).ceil();
  static int _fastest(int bpm) => (bpm * maxPlaybackSpeed).floor();

  void _submit() {
    final typed = int.tryParse(_field.text);
    if (typed == null || typed == _target) {
      _showTarget();
      return;
    }
    _play(typed);
  }

  /// Plays the song at [target] beats a minute, or as near as it gets.
  void _play(int target) {
    final bpm = _bpm;
    if (bpm == null || !widget.enabled) return;
    final reached = target.clamp(_slowest(bpm), _fastest(bpm));
    setState(() => _pastRange = reached != target);
    widget.onSpeed(reached / bpm);
    // The speed may be the same as before, which rebuilds nothing.
    if (!_focus.hasFocus) _field.text = '$reached';
  }

  void _correct(double bpm) {
    final key = ref.read(playingSongBpmKeyProvider);
    if (key == null) return;
    final settled = settledBpm(
      bpm,
      measured: _ofThisSong(ref.read(measuredSongBpmProvider)),
    );
    if (settled < minSongBpm || settled > maxSongBpm) return;
    _pastRange = false;
    ref.read(songBpmStoreProvider).save(key, settled);
  }

  void _tap() {
    HapticFeedback.selectionClick();
    final tapped = _taps.add(debugBeatTapClock?.call() ?? _clock.elapsed);
    // The listener hears the song at its present speed.
    if (tapped != null) _correct(tapped / widget.speed);
    setState(() {});
  }

  /// After a song change the last song's tempo stays in [tempo] a while.
  static int? _ofThisSong(AsyncValue<int?> tempo) =>
      tempo.isReloading ? null : tempo.value;

  @override
  Widget build(BuildContext context) {
    ref.listen(playingSongBpmKeyProvider, (_, _) {
      _taps.clear();
      _pastRange = false;
    });
    final song = ref.watch(playingSongBpmProvider);
    final bpm = _bpm = _ofThisSong(song);
    _showTarget();
    final l10n = context.l10n;
    final target = _target;
    final tapping = _taps.count > 0 && _taps.count < BeatTaps.needed;
    final stopped =
        _pastRange &&
        bpm != null &&
        (target == _slowest(bpm) || target == _fastest(bpm));
    final status = stopped
        ? l10n.playbackBpmRange(_slowest(bpm), _fastest(bpm))
        : bpm != null
        ? l10n.playbackBpmSong(bpm)
        : song.isLoading
        ? l10n.playbackBpmFinding
        : l10n.playbackBpmUnknown;
    final known = widget.enabled && bpm != null;
    final slower = known && target! > _slowest(bpm)
        ? () => _play(_target! - 1)
        : null;
    final faster = known && target! < _fastest(bpm)
        ? () => _play(_target! + 1)
        : null;
    final tapLabel = tapping
        ? l10n.playbackBpmKeepTapping
        : l10n.playbackBpmTap;
    final tap = widget.enabled ? _tap : null;
    final halve = known && bpm / 2 >= minSongBpm
        ? () => _correct(bpm / 2)
        : null;
    final twice = known && bpm * 2 <= maxSongBpm
        ? () => _correct(bpm * 2)
        : null;
    final small = context.isMornye && isDesktopPlatform;
    final field = _numberField(context, enabled: known, small: small);
    final theme = Theme.of(context);
    final colors = theme.colorScheme;

    if (small) {
      return Column(
        key: const ValueKey('playback-bpm'),
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Expanded(
                child: Opacity(
                  opacity: widget.enabled ? 1 : 0.45,
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        l10n.songTempo,
                        style: TextStyle(
                          fontSize: 13,
                          height: 16 / 13,
                          color: colors.onSurface,
                        ),
                      ),
                      Text(
                        status,
                        style: TextStyle(
                          fontSize: 11,
                          height: 14 / 11,
                          color: colors.onSurfaceVariant,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
              DesktopGlyphButton(
                key: const ValueKey('playback-bpm-slower'),
                icon: Icons.remove,
                label: l10n.playbackBpmSlower,
                onPressed: slower,
              ),
              const SizedBox(width: 4),
              field,
              const SizedBox(width: 4),
              DesktopGlyphButton(
                key: const ValueKey('playback-bpm-faster'),
                icon: Icons.add,
                label: l10n.playbackBpmFaster,
                onPressed: faster,
              ),
            ],
          ),
          const SizedBox(height: 10),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              DesktopPushButton(
                key: const ValueKey('playback-bpm-tap'),
                label: tapLabel,
                onPressed: tap,
              ),
              Tooltip(
                message: l10n.playbackBpmHalve,
                child: DesktopPushButton(
                  key: const ValueKey('playback-bpm-halve'),
                  label: '÷2',
                  onPressed: halve,
                ),
              ),
              Tooltip(
                message: l10n.playbackBpmDouble,
                child: DesktopPushButton(
                  key: const ValueKey('playback-bpm-double'),
                  label: '×2',
                  onPressed: twice,
                ),
              ),
            ],
          ),
        ],
      );
    }

    final tokens = context.tokens;
    final dim = colors.onSurface.withValues(alpha: 0.38);
    Widget share(String key, String label, String hint, VoidCallback? action) =>
        Tooltip(
          message: hint,
          child: Semantics(
            label: hint,
            child: ExpressiveButton(
              key: ValueKey(key),
              text: true,
              onPressed: action,
              child: ExcludeSemantics(child: Text(label)),
            ),
          ),
        );
    return Column(
      key: const ValueKey('playback-bpm'),
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          children: [
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    l10n.songTempo,
                    style: theme.textTheme.bodyLarge?.copyWith(
                      color: widget.enabled ? null : dim,
                    ),
                  ),
                  Text(
                    status,
                    style: theme.textTheme.bodySmall?.copyWith(
                      color: widget.enabled ? colors.onSurfaceVariant : dim,
                    ),
                  ),
                ],
              ),
            ),
            SizedBox(width: tokens.gapSm),
            AppIconButton.filledTonal(
              key: const ValueKey('playback-bpm-slower'),
              tooltip: l10n.playbackBpmSlower,
              icon: const AppIcon.adaptive(Icons.remove),
              onPressed: slower,
            ),
            SizedBox(width: tokens.gapXs),
            field,
            SizedBox(width: tokens.gapXs),
            AppIconButton.filledTonal(
              key: const ValueKey('playback-bpm-faster'),
              tooltip: l10n.playbackBpmFaster,
              icon: const AppIcon.adaptive(Icons.add),
              onPressed: faster,
            ),
          ],
        ),
        SizedBox(height: tokens.gapSm),
        Row(
          children: [
            Expanded(
              child: ExpressiveButton(
                key: const ValueKey('playback-bpm-tap'),
                tonal: true,
                onPressed: tap,
                child: Text(tapLabel, textAlign: TextAlign.center),
              ),
            ),
            SizedBox(width: tokens.gapXs),
            share('playback-bpm-halve', '÷2', l10n.playbackBpmHalve, halve),
            SizedBox(width: tokens.gapXs),
            share('playback-bpm-double', '×2', l10n.playbackBpmDouble, twice),
          ],
        ),
      ],
    );
  }

  Widget _numberField(
    BuildContext context, {
    required bool enabled,
    required bool small,
  }) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final style =
        (small ? theme.textTheme.bodyMedium : theme.textTheme.titleLarge)
            ?.copyWith(
              fontSize: small ? 13 : null,
              fontFeatures: const [FontFeature.tabularFigures()],
              color: enabled ? colors.onSurface : colors.onSurfaceVariant,
            );
    const key = ValueKey('playback-bpm-field');
    final formatters = [
      FilteringTextInputFormatter.digitsOnly,
      LengthLimitingTextInputFormatter(3),
    ];
    void done(String _) => _focus.unfocus();
    void leave(PointerDownEvent _) => _focus.unfocus();
    OutlineInputBorder outline(Color color, double width) => OutlineInputBorder(
      borderRadius: BorderRadius.circular(context.tokens.radiusControl),
      borderSide: BorderSide(color: color, width: width),
    );
    final width = MediaQuery.textScalerOf(context).scale(small ? 44 : 64);
    return Semantics(
      label: '${context.l10n.songTempo}, BPM',
      child: SizedBox(
        width: width,
        child: context.isMornye
            ? CupertinoTextField(
                key: key,
                controller: _field,
                focusNode: _focus,
                enabled: enabled,
                placeholder: '–',
                textAlign: TextAlign.center,
                keyboardType: TextInputType.number,
                textInputAction: TextInputAction.done,
                inputFormatters: formatters,
                style: style,
                decoration: BoxDecoration(
                  color: colors.onSurface.withValues(alpha: 0.08),
                  borderRadius: BorderRadius.circular(small ? 6 : 10),
                ),
                padding: EdgeInsets.symmetric(vertical: small ? 4 : 10),
                onSubmitted: done,
                onTapOutside: leave,
              )
            : TextField(
                key: key,
                controller: _field,
                focusNode: _focus,
                enabled: enabled,
                textAlign: TextAlign.center,
                keyboardType: TextInputType.number,
                textInputAction: TextInputAction.done,
                inputFormatters: formatters,
                style: style,
                decoration: InputDecoration(
                  hintText: '–',
                  filled: false,
                  isDense: true,
                  enabledBorder: outline(colors.outline, 1),
                  disabledBorder: outline(
                    colors.onSurface.withValues(alpha: 0.12),
                    1,
                  ),
                  focusedBorder: outline(colors.primary, 2),
                  contentPadding: const EdgeInsets.symmetric(vertical: 10),
                ),
                onSubmitted: done,
                onTapOutside: leave,
              ),
      ),
    );
  }
}
