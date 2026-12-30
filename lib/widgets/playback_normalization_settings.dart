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
class PlaybackNormalizationSettings extends ConsumerStatefulWidget {
  const PlaybackNormalizationSettings({super.key, required this.enabled});

  final bool enabled;

  @override
  ConsumerState<PlaybackNormalizationSettings> createState() =>
      _PlaybackNormalizationSettingsState();
}

class _PlaybackNormalizationSettingsState
    extends ConsumerState<PlaybackNormalizationSettings> {
  /// ReplayGain 2.0 reference loudness the gain tags are written against.
  static const _referenceLufs = -18;

  double? _preamp;

  static String _number(double value) =>
      value.toStringAsFixed(value == value.roundToDouble() ? 0 : 1);

  static String _signed(double value) =>
      value > 0 ? '+${_number(value)}' : _number(value);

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
  Widget build(BuildContext context) {
    final mode = ref.watch(
      settingsProvider.select((s) => s.playbackNormalizationMode),
    );
    final automatic = ref.watch(
      settingsProvider.select((s) => s.playbackNormalizationAutomatic),
    );
    final notifier = ref.read(settingsProvider.notifier);
    final l10n = context.l10n;

    final settings = Padding(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(l10n.playbackNormalizationMode),
          const SizedBox(height: 8),
          SettingsSegmentedChoice<String>(
            selected: mode,
            enabled: widget.enabled,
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
              builder: (context, state, _) {
                final gains = mode == 'album'
                    ? state.gains?.album
                    : state.gains?.track;
                return _preampRows(
                  gains?.preampDb,
                  _reason(l10n, gains, state.reading),
                );
              },
            )
          else
            _preampRows(null, null),
        ],
      ),
    );
    return SliderHoldScope(child: settings);
  }

  /// The slider at [automatic], or at the listener's own value, over
  /// [reason] or what the slider does.
  Widget _preampRows(double? automatic, String? reason) {
    final saved = ref.watch(
      settingsProvider.select((s) => s.playbackNormalizationPreamp),
    );
    final boost = ref.watch(
      settingsProvider.select((s) => s.playbackNormalizationBoost),
    );
    final l10n = context.l10n;
    final theme = Theme.of(context);
    final preamp = automatic ?? (_preamp ?? saved).roundToDouble();
    final value = l10n.playbackNormalizationPreampValue(
      _signed(preamp),
      _number(_referenceLufs + preamp),
    );
    final adjustable = widget.enabled && reason == null;
    return Column(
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
          onChanged: adjustable
              ? (value) => setState(() => _preamp = value)
              : null,
          onChangeEnd: adjustable
              ? (value) {
                  ref
                      .read(settingsProvider.notifier)
                      .setPlaybackNormalizationPreamp(value);
                  setState(() => _preamp = null);
                }
              : null,
        ),
        Text(
          reason ??
              (boost
                  ? l10n.playbackNormalizationPreampHintBoost
                  : l10n.playbackNormalizationPreampHint),
          style: theme.textTheme.bodySmall?.copyWith(
            color: theme.colorScheme.onSurfaceVariant,
          ),
        ),
      ],
    );
  }
}
