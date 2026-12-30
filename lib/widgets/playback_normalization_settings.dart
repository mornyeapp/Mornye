import 'package:intl/intl.dart' show NumberFormat;
import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:mornye/l10n/l10n.dart';
import 'package:mornye/providers/automatic_preamp_sync.dart';
import 'package:mornye/providers/settings_provider.dart';
import 'package:mornye/services/automatic_preamp.dart';
import 'package:mornye/theme/mornye_theme.dart';
import 'package:mornye/widgets/app_slider.dart';
import 'package:mornye/widgets/settings_group.dart';
import 'package:mornye/widgets/slider_hold.dart' show SliderHoldScope;
import 'package:mornye/widgets/slider_value_header.dart';

/// Gain mode and pre-amp shown under the volume normalization switch. While
/// the pre-amp is automatic its slider rests and shows what the Library's
/// quietest song decides, and which song that is.
class PlaybackNormalizationSettings extends ConsumerWidget {
  const PlaybackNormalizationSettings({super.key, required this.enabled});

  final bool enabled;

  /// Why the automatic pre-amp is what it is, with [gains] null until the
  /// Library's tags were read.
  static String _reason(
    AppLocalizations l10n,
    LibraryGain? gains,
    ({int done, int total})? reading,
  ) {
    if (gains == null) {
      if (reading == null) {
        return l10n.playbackNormalizationAutomaticDescription;
      }
      final number = NumberFormat.decimalPattern(l10n.localeName);
      return l10n.playbackNormalizationAutomaticReading(
        number.format(reading.done),
        number.format(reading.total),
      );
    }
    if (gains.songs == 0) return l10n.playbackNormalizationAutomaticNoTags;
    final why = gains.atLimit
        ? l10n.playbackNormalizationAutomaticLimit(gains.title, gains.artist)
        : gains.preampDb == 0
        ? l10n.playbackNormalizationAutomaticNoQuietSong
        : l10n.playbackNormalizationAutomaticSong(gains.title, gains.artist);
    return '$why\n${l10n.playbackNormalizationAutomaticUntagged}';
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final mode = ref.watch(
      settingsProvider.select((s) => s.playbackNormalizationMode),
    );
    final automatic = ref.watch(
      settingsProvider.select((s) => s.playbackNormalizationAutomatic),
    );
    final notifier = ref.read(settingsProvider.notifier);
    final l10n = context.l10n;
    final saved = ref.watch(
      settingsProvider.select((s) => s.playbackNormalizationPreamp),
    );
    final boost =
        !automatic &&
        ref.watch(settingsProvider.select((s) => s.playbackNormalizationBoost));
    final theme = Theme.of(context);
    final control = _PreampControl(
      value: saved.roundToDouble(),
      enabled: enabled,
      onCommit: automatic ? null : notifier.setPlaybackNormalizationPreamp,
    );
    Widget hint(String text) => Text(
      text,
      style: theme.textTheme.bodySmall?.copyWith(
        color: theme.colorScheme.onSurfaceVariant,
      ),
    );
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(l10n.playbackNormalizationMode),
          const SizedBox(height: 8),
          SettingsSegmentedChoice<String>(
            selected: mode,
            enabled: enabled,
            onChanged: notifier.setPlaybackNormalizationMode,
            options: [
              SettingsSegmentOption(
                value: 'track',
                label: l10n.playbackNormalizationModeTrack,
              ),
              SettingsSegmentOption(
                value: 'album',
                label: l10n.playbackNormalizationModeAlbum,
              ),
            ],
          ),
          const SizedBox(height: 16),
          if (automatic)
            ValueListenableBuilder(
              valueListenable: ref.watch(automaticPreampProvider),
              // While the library is read, only the count changes.
              child: control,
              builder: (context, state, pending) {
                final gains = mode == 'album'
                    ? state.gains?.album
                    : state.gains?.track;
                return Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    if (gains == null)
                      pending!
                    else
                      _PreampControl(value: gains.preampDb, enabled: enabled),
                    hint(_reason(l10n, gains, state.reading)),
                  ],
                );
              },
            )
          else ...[
            control,
            hint(
              boost
                  ? l10n.playbackNormalizationPreampHintBoost
                  : l10n.playbackNormalizationPreampHint,
            ),
          ],
        ],
      ),
    );
  }
}

/// Keep the finger's preview local to the slider and its value. Switching
/// to automatic removes the manual control, including any unfinished drag.
class _PreampControl extends StatefulWidget {
  const _PreampControl({
    required this.value,
    required this.enabled,
    this.onCommit,
  });

  final double value;
  final bool enabled;
  final ValueChanged<double>? onCommit;

  @override
  State<_PreampControl> createState() => _PreampControlState();
}

class _PreampControlState extends State<_PreampControl> {
  /// ReplayGain 2.0 reference loudness the gain tags are written against.
  static const _referenceLufs = -18;
  double? _preview;

  static String _number(double value) =>
      value.toStringAsFixed(value == value.roundToDouble() ? 0 : 1);

  static String _signed(double value) =>
      value > 0 ? '+${_number(value)}' : _number(value);

  bool get _adjustable => widget.enabled && widget.onCommit != null;

  @override
  void didUpdateWidget(_PreampControl oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (!_adjustable) _preview = null;
  }

  void _change(double value) {
    if (!mounted || !_adjustable) return;
    final next = value.roundToDouble();
    if (next != (_preview ?? widget.value)) setState(() => _preview = next);
  }

  void _commit(double value) {
    if (!mounted || !_adjustable) return;
    widget.onCommit!(value);
    setState(() => _preview = null);
  }

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final preamp = _preview ?? widget.value;
    final value = l10n.playbackNormalizationPreampValue(
      _signed(preamp),
      _number(_referenceLufs + preamp),
    );
    return SliderHoldScope(
      key: ValueKey(_adjustable),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min,
        children: [
          if (context.isMornye)
            Text('${l10n.playbackNormalizationPreamp}: $value')
          else
            SliderValueHeader(
              title: l10n.playbackNormalizationPreamp,
              value: value,
              enabled: widget.enabled,
            ),
          AppSlider(
            value: preamp,
            min: LibraryGain.lowestPreampDb,
            max: 6,
            divisions: 21,
            detent: 0,
            label: '${_signed(preamp)} dB',
            semanticLabel: l10n.playbackNormalizationPreamp,
            onChanged: _adjustable ? _change : null,
            onChangeEnd: _adjustable ? _commit : null,
          ),
        ],
      ),
    );
  }
}
