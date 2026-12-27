import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';
import 'package:mornye/l10n/l10n.dart';
import 'package:mornye/models/settings.dart';
import 'package:mornye/providers/music_player_provider.dart';
import 'package:mornye/providers/settings_provider.dart';
import 'package:mornye/services/playback_deck.dart';
import 'package:mornye/theme/app_tokens.dart';
import 'package:mornye/theme/mornye_theme.dart';
import 'package:mornye/utils/desktop_platform.dart';
import 'package:mornye/widgets/app_bottom_sheet.dart';
import 'package:mornye/widgets/desktop/desktop_page_controls.dart';
import 'package:mornye/widgets/desktop/desktop_sheet_controls.dart';
import 'package:mornye/widgets/app_icon.dart';
import 'package:mornye/widgets/app_slider.dart';
import 'package:mornye/widgets/expressive_button.dart';
import 'package:mornye/widgets/expressive_pressable.dart';
import 'package:mornye/widgets/playback_bpm_controls.dart';
import 'package:mornye/widgets/player_kinds/player_kind_state.dart';
import 'package:mornye/widgets/player_timeline_pill.dart';
import 'package:mornye/widgets/settings_group.dart';
import 'package:mornye/widgets/slider_hold.dart' show SliderHoldScope;
import 'package:mornye/widgets/slider_value_header.dart';

/// The quick speed choices under the speed slider.
const playbackTempoQuickSpeeds = [0.75, 1.0, 1.25, 1.5];

/// Speed slider steps of 0.1x from 0.5x to 2x. Fewer stops keep the track
/// readable; the quick choices add 0.75x and 1.25x between them.
const _speedDivisions = 15;

/// Pitch slider steps of one semitone from -12 to +12.
const _pitchDivisions = 24;

/// [speed] on the 0.05 grid the slider steps and quick choices share. One
/// set in beats a minute lies between them.
double _snapSpeed(double speed) =>
    playbackSpeedFromJson((speed * 20).round() / 20);

/// [semitones] in whole semitones.
double _snapPitch(double semitones) => playbackPitchFromJson(semitones);

/// [speed] with its unit, such as `1.25x`, in the locale's number format.
String playbackSpeedLabel(AppLocalizations l10n, double speed) =>
    l10n.playbackTempoSpeedValue(
      NumberFormat('0.##', l10n.localeName).format(speed),
    );

/// [semitones] with its sign, such as `+2`, `−1` (a real minus sign) or
/// `0`, in the locale's number format.
String playbackPitchLabel(AppLocalizations l10n, double semitones) {
  final number = NumberFormat('0.#', l10n.localeName).format(semitones.abs());
  if (semitones > 0) return '+$number';
  if (semitones < 0) return '−$number';
  return number;
}

/// The `playbackSpeed`, `playbackKeepPitch` and `playbackPitch` settings.
final _tempoSettings = settingsProvider.select(
  (settings) => (
    settings.playbackSpeed,
    settings.playbackKeepPitch,
    settings.playbackPitch,
  ),
);

bool _isDefaultTempo(double speed, bool keepPitch, double pitch) =>
    speed == 1 && keepPitch && pitch == 0;

/// What the speed and pitch settings change, such as `1.25x, +2 semitones`
/// or `Pitch follows speed`; null at the defaults.
String? playbackTempoSummary(
  AppLocalizations l10n, {
  required double speed,
  required bool keepPitch,
  required double pitch,
}) {
  final parts = [
    if (speed != 1) playbackSpeedLabel(l10n, speed),
    if (!keepPitch) l10n.playbackTempoPitchFollows,
    if (pitch != 0)
      l10n.playbackTempoSemitones(pitch.abs(), playbackPitchLabel(l10n, pitch)),
  ];
  return parts.isEmpty ? null : parts.join(', ');
}

/// [playbackTempoSummary] of [settings], or of the [own] tempo the playing
/// song keeps, for menu rows, limited to what an output with [support]
/// applies.
String? playbackTempoSettingsSummary(
  AppLocalizations l10n,
  AppSettings settings, {
  PlaybackTempoSupport support = PlaybackTempoSupport.full,
  SongTempo? own,
}) {
  final tempo = own ?? SongTempo.of(settings);
  final (speed, keepPitch, pitch) = _appliedTempo((
    tempo.speed,
    tempo.keepPitch,
    tempo.pitch,
  ), support);
  return playbackTempoSummary(
    l10n,
    speed: speed,
    keepPitch: keepPitch,
    pitch: pitch,
  );
}

/// The speed an episode or book plays at now, for menu rows; voices keep
/// their pitch.
String? spokenTempoSummary(
  AppLocalizations l10n, {
  PlaybackTempoSupport support = PlaybackTempoSupport.full,
}) => playbackTempoSummary(
  l10n,
  speed: support == PlaybackTempoSupport.none ? 1 : playbackSpeed.value,
  keepPitch: true,
  pitch: 0,
);

/// The speed, keep pitch and pitch an output with [support] plays [tempo]
/// at: speed only keeps the pitch, and no support plays at normal speed.
(double, bool, double) _appliedTempo(
  (double, bool, double) tempo,
  PlaybackTempoSupport support,
) => switch (support) {
  PlaybackTempoSupport.full => tempo,
  PlaybackTempoSupport.speedOnly => (tempo.$1, true, 0),
  PlaybackTempoSupport.none => (1, true, 0),
};

/// True while an episode or book plays here: it keeps its own speed and
/// its voices their own pitch.
bool _spokenTempo(WidgetRef ref) =>
    ref.watch(playerMediaKindProvider).isSpoken &&
    ref.watch(activeRemotePlaybackProvider) == null;

/// True while a song plays here, which can keep its own speed and pitch.
bool _songTempoScope(WidgetRef ref) =>
    ref.watch(
      currentMediaItemProvider.select((state) => state.value != null),
    ) &&
    ref.watch(playerMediaKindProvider).isSong &&
    ref.watch(activeRemotePlaybackProvider) == null;

/// Opens the Speed and pitch controls: a sheet on phones, a compact dialog
/// on desktop. An episode or book has only a speed, so the title says Speed.
Future<void> showPlaybackTempoSheet(BuildContext context) =>
    showAppModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      useRootNavigator: true,
      backgroundColor: Theme.of(context).colorScheme.surfaceContainerHigh,
      dialogSize: AppDialogSize.compact,
      builder: (_) => Consumer(
        builder: (context, ref, child) => AppBottomSheet(
          title: _spokenTempo(ref)
              ? context.l10n.playbackTempoSpeed
              : context.l10n.playbackTempoTitle,
          maxHeightFactor: 0.85,
          child: child!,
        ),
        // Mornye's computer layout ends in its own button row.
        child: SingleChildScrollView(
          padding: EdgeInsets.only(
            bottom: context.isMornye && isDesktopPlatform ? 0 : 16,
          ),
          child: const PlaybackTempoControls(),
        ),
      ),
    );

/// Speed, Keep pitch and pitch for every song, or for the playing song
/// while it keeps its own (Remember for this song). The sliders preview on
/// the shared [playbackSpeed] and [playbackPitch] while dragging and save
/// on release; [playbackTempoSupport] disables what the output can't do.
class PlaybackTempoControls extends ConsumerStatefulWidget {
  const PlaybackTempoControls({super.key});

  @override
  ConsumerState<PlaybackTempoControls> createState() =>
      _PlaybackTempoControlsState();
}

class _PlaybackTempoControlsState extends ConsumerState<PlaybackTempoControls> {
  double? _speedDraft;
  double? _pitchDraft;

  @override
  Widget build(BuildContext context) {
    // A spoken item's draft holds until the player reports the stored speed.
    ref.listen(playerCollectionSpeedProvider, (_, next) {
      if (next != null && next == _speedDraft) {
        setState(() => _speedDraft = null);
      }
    });
    return ValueListenableBuilder(
      valueListenable: playbackTempoSupport,
      builder: (context, support, _) => _build(context, support),
    );
  }

  Widget _build(BuildContext context, PlaybackTempoSupport support) {
    final (appSpeed, appKeepPitch, appPitch) = ref.watch(_tempoSettings);
    final notifier = ref.read(settingsProvider.notifier);
    // An episode or book keeps its own speed, which the player stores for
    // its show or book; the app's speed stays for everything else.
    final spoken = _spokenTempo(ref);
    final collectionSpeed = spoken
        ? ref.watch(playerCollectionSpeedProvider)
        : null;
    // A song may keep its own speed and pitch, which these controls edit.
    final songScope = !spoken && _songTempoScope(ref);
    final own = songScope ? ref.watch(playerSongTempoProvider) : null;
    final savedSpeed = own?.speed ?? collectionSpeed ?? appSpeed;
    final keepPitch = own?.keepPitch ?? appKeepPitch;
    final savedPitch = own?.pitch ?? appPitch;
    final controller = ref.read(musicPlayerControllerProvider);
    void saveSpeed(double value) {
      if (own != null) {
        controller.setSongTempo(own.copyWith(speed: value));
        setState(() => _speedDraft = null);
        return;
      }
      if (!spoken) {
        notifier.setPlaybackSpeed(value);
        setState(() => _speedDraft = null);
        return;
      }
      // Held until the player reports the stored speed back.
      setState(() => _speedDraft = value);
      controller.setCollectionSpeed(value);
    }

    final l10n = context.l10n;
    final tokens = context.tokens;
    final theme = Theme.of(context);
    final speedEnabled = support != PlaybackTempoSupport.none;
    final pitchEnabled = support == PlaybackTempoSupport.full;
    final speed = playbackSpeedFromJson(_speedDraft ?? savedSpeed);
    final pitch = _snapPitch(_pitchDraft ?? savedPitch);
    final speedLabel = playbackSpeedLabel(l10n, speed);
    final pitchLabel = playbackPitchLabel(l10n, pitch);
    final note = switch (support) {
      PlaybackTempoSupport.full => null,
      PlaybackTempoSupport.speedOnly => l10n.playbackTempoSpeedOnly,
      PlaybackTempoSupport.none => l10n.playbackTempoUnavailable,
    };
    final rowPadding = EdgeInsets.symmetric(
      horizontal: tokens.rowPaddingH,
      vertical: tokens.rowPaddingV,
    );
    void previewSpeed(double value) {
      final snapped = _snapSpeed(value);
      playbackSpeed.value = snapped;
      setState(() => _speedDraft = snapped);
    }

    void previewPitch(double value) {
      final snapped = _snapPitch(value);
      playbackPitch.value = PlaybackPitch(
        semitones: snapped,
        followsRate: !keepPitch,
      );
      setState(() => _pitchDraft = snapped);
    }

    void savePitch(double value) {
      final snapped = _snapPitch(value);
      if (own != null) {
        controller.setSongTempo(own.copyWith(pitch: snapped));
      } else {
        notifier.setPlaybackPitch(snapped);
      }
      setState(() => _pitchDraft = null);
    }

    void setKeepPitch(bool value) {
      if (own != null) {
        controller.setSongTempo(own.copyWith(keepPitch: value));
      } else {
        notifier.setPlaybackKeepPitch(value);
      }
    }

    // On keeps the values shown for the song, show or book; off forgets
    // them, so it plays at the app's again.
    void remember(bool value) {
      setState(() {
        _speedDraft = null;
        _pitchDraft = null;
      });
      if (spoken) {
        controller.setCollectionSpeed(value ? savedSpeed : null);
        return;
      }
      controller.setSongTempo(
        value
            ? SongTempo(
                speed: savedSpeed,
                keepPitch: keepPitch,
                pitch: savedPitch,
              )
            : null,
      );
    }

    void reset() {
      setState(() {
        _speedDraft = null;
        _pitchDraft = null;
      });
      if (own != null) {
        controller.setSongTempo(const SongTempo());
      } else {
        notifier.resetPlaybackTempo();
      }
    }

    final kind = ref.watch(playerMediaKindProvider);
    final speedTitle = !spoken
        ? l10n.playbackTempoSpeed
        : kind == MediaKind.book
        ? l10n.playerSpeedForBook
        : l10n.playerSpeedForShow;
    final canRemember = spoken || songScope;
    final remembered = spoken ? collectionSpeed != null : own != null;
    final rememberTitle = !spoken
        ? l10n.playbackTempoRememberSong
        : kind == MediaKind.book
        ? l10n.playbackTempoRememberBook
        : l10n.playbackTempoRememberShow;
    final rememberNote = spoken
        ? l10n.playbackTempoRememberSpokenDescription(
            playbackSpeedLabel(l10n, appSpeed),
          )
        : l10n.playbackTempoRememberSongDescription;
    final canReset = speedEnabled && !_isDefaultTempo(speed, keepPitch, pitch);
    final bpmControls = songScope
        ? PlaybackBpmControls(
            speed: speed,
            enabled: speedEnabled,
            onSpeed: saveSpeed,
          )
        : null;
    if (context.isMornye && isDesktopPlatform) {
      // A small panel: thin sliders, a compact segmented control, a
      // checkbox and push buttons at the bottom end, with no cards.
      return Padding(
        key: const ValueKey('playback-tempo-desktop'),
        padding: const EdgeInsets.fromLTRB(24, 2, 24, 0),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            if (note != null) ...[
              Text(
                note,
                style: TextStyle(
                  fontSize: 11,
                  height: 14 / 11,
                  color: theme.colorScheme.onSurfaceVariant,
                ),
              ),
              const SizedBox(height: 10),
            ],
            if (canRemember) ...[
              DesktopCheckRow(
                key: const ValueKey('playback-tempo-remember'),
                title: rememberTitle,
                note: rememberNote,
                value: remembered,
                onChanged: speedEnabled ? remember : null,
              ),
              const SizedBox(height: 14),
              const DesktopHairline(),
              const SizedBox(height: 14),
            ],
            DesktopValueLabel(
              title: speedTitle,
              value: speedLabel,
              enabled: speedEnabled,
            ),
            const SizedBox(height: 6),
            DesktopSlider(
              key: const ValueKey('playback-speed-slider'),
              value: speed,
              min: minPlaybackSpeed,
              max: maxPlaybackSpeed,
              divisions: _speedDivisions,
              semanticLabel: l10n.playbackTempoSpeed,
              semanticFormatterCallback: (value) =>
                  playbackSpeedLabel(l10n, _snapSpeed(value)),
              onChanged: speedEnabled ? previewSpeed : null,
              onChangeEnd: speedEnabled
                  ? (value) => saveSpeed(_snapSpeed(value))
                  : null,
            ),
            const SizedBox(height: 10),
            Align(
              alignment: AlignmentDirectional.centerStart,
              child: DesktopSegmentedControl<double>(
                semanticLabel: l10n.playbackTempoSpeed,
                selected: speed,
                onChanged: speedEnabled ? saveSpeed : null,
                options: [
                  for (final value in playbackTempoQuickSpeeds)
                    (value, playbackSpeedLabel(l10n, value)),
                ],
              ),
            ),
            if (bpmControls != null) ...[
              const SizedBox(height: 14),
              bpmControls,
            ],
            // An episode or book plays voices at their own pitch.
            if (!spoken) ...[
              const SizedBox(height: 14),
              const DesktopHairline(),
              const SizedBox(height: 14),
              DesktopCheckRow(
                key: const ValueKey('playback-keep-pitch'),
                title: l10n.playbackTempoKeepPitch,
                note: l10n.playbackTempoKeepPitchDescription,
                value: keepPitch,
                onChanged: pitchEnabled ? setKeepPitch : null,
              ),
              const SizedBox(height: 14),
              DesktopValueLabel(
                title: l10n.playbackTempoPitch,
                value: pitchLabel,
                enabled: pitchEnabled,
              ),
              const SizedBox(height: 6),
              DesktopSlider(
                key: const ValueKey('playback-pitch-slider'),
                value: pitch,
                min: -maxPlaybackPitch,
                max: maxPlaybackPitch,
                divisions: _pitchDivisions,
                centered: true,
                semanticLabel: l10n.playbackTempoPitch,
                semanticFormatterCallback: (value) =>
                    playbackPitchLabel(l10n, _snapPitch(value)),
                onChanged: pitchEnabled ? previewPitch : null,
                onChangeEnd: pitchEnabled ? savePitch : null,
              ),
              DesktopSheetButtons(
                children: [
                  DesktopPushButton(
                    key: const ValueKey('playback-tempo-reset'),
                    label: l10n.playbackTempoReset,
                    onPressed: canReset ? reset : null,
                  ),
                ],
              ),
            ] else
              const SizedBox(height: 16),
          ],
        ),
      );
    }
    final quickChoices = SettingsSegmentedChoice<double>(
      selected: speed,
      enabled: speedEnabled,
      semanticLabel: l10n.playbackTempoSpeed,
      onChanged: saveSpeed,
      options: [
        for (final value in playbackTempoQuickSpeeds)
          SettingsSegmentOption(
            value: value,
            label: playbackSpeedLabel(l10n, value),
          ),
      ],
    );
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (note != null)
          Padding(
            padding: EdgeInsetsDirectional.fromSTEB(
              tokens.gapXl,
              0,
              tokens.gapXl,
              tokens.gapSm,
            ),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                AppIcon.adaptive(
                  Icons.info_outline,
                  size: 18,
                  color: theme.colorScheme.onSurfaceVariant,
                ),
                SizedBox(width: tokens.gapSm),
                Expanded(
                  child: Text(
                    note,
                    style: theme.textTheme.bodySmall?.copyWith(
                      color: theme.colorScheme.onSurfaceVariant,
                    ),
                  ),
                ),
              ],
            ),
          ),
        if (canRemember) ...[
          SettingsGroup(
            connected: true,
            children: [
              SettingsSwitchItem(
                key: const ValueKey('playback-tempo-remember'),
                title: rememberTitle,
                subtitle: rememberNote,
                value: remembered,
                enabled: speedEnabled,
                onChanged: remember,
              ),
            ],
          ),
          SizedBox(height: tokens.gapSm),
        ],
        SettingsGroup(
          connected: true,
          children: [
            Padding(
              padding: rowPadding,
              child: SliderHoldScope(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    SliderValueHeader(
                      title: speedTitle,
                      value: speedLabel,
                      enabled: speedEnabled,
                    ),
                    AppSlider(
                      key: const ValueKey('playback-speed-slider'),
                      value: speed,
                      min: minPlaybackSpeed,
                      max: maxPlaybackSpeed,
                      divisions: _speedDivisions,
                      detent: 1,
                      label: speedLabel,
                      semanticLabel: l10n.playbackTempoSpeed,
                      semanticFormatterCallback: (value) =>
                          playbackSpeedLabel(l10n, _snapSpeed(value)),
                      onChanged: speedEnabled ? previewSpeed : null,
                      onChangeEnd: speedEnabled
                          ? (value) => saveSpeed(_snapSpeed(value))
                          : null,
                    ),
                    SizedBox(height: tokens.gapSm),
                    quickChoices,
                  ],
                ),
              ),
            ),
            if (bpmControls != null)
              Padding(padding: rowPadding, child: bpmControls),
          ],
        ),
        // An episode or book plays voices at their own pitch.
        if (!spoken) ...[
          SizedBox(height: tokens.gapSm),
          SettingsGroup(
            connected: true,
            children: [
              SettingsSwitchItem(
                title: l10n.playbackTempoKeepPitch,
                subtitle: l10n.playbackTempoKeepPitchDescription,
                value: keepPitch,
                enabled: pitchEnabled,
                onChanged: setKeepPitch,
              ),
              Padding(
                padding: rowPadding,
                child: SliderHoldScope(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      SliderValueHeader(
                        title: l10n.playbackTempoPitch,
                        value: pitchLabel,
                        enabled: pitchEnabled,
                      ),
                      AppSlider(
                        key: const ValueKey('playback-pitch-slider'),
                        value: pitch,
                        min: -maxPlaybackPitch,
                        max: maxPlaybackPitch,
                        divisions: _pitchDivisions,
                        centered: true,
                        label: pitchLabel,
                        semanticLabel: l10n.playbackTempoPitch,
                        semanticFormatterCallback: (value) =>
                            playbackPitchLabel(l10n, _snapPitch(value)),
                        onChanged: pitchEnabled ? previewPitch : null,
                        onChangeEnd: pitchEnabled ? savePitch : null,
                      ),
                    ],
                  ),
                ),
              ),
            ],
          ),
          Padding(
            padding: EdgeInsetsDirectional.fromSTEB(
              tokens.gapXl,
              tokens.gapSm,
              tokens.gapXl,
              0,
            ),
            child: Align(
              alignment: AlignmentDirectional.centerEnd,
              child: ExpressiveButton(
                text: true,
                icon: const AppIcon(Icons.restart_alt),
                onPressed: canReset ? reset : null,
                child: Text(l10n.playbackTempoReset),
              ),
            ),
          ),
        ],
      ],
    );
  }
}

/// The speed and pitch in Now Playing while either differs from normal, or
/// the song keeps its own (marked with a pin), beside the audio format and
/// in Material's compact player; a tap opens [showPlaybackTempoSheet].
class PlaybackTempoBadge extends ConsumerWidget {
  const PlaybackTempoBadge({super.key, required this.colorScheme});

  final ColorScheme colorScheme;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final own = ref.watch(playerSongTempoProvider);
    final tempo = own == null
        ? ref.watch(_tempoSettings)
        : (own.speed, own.keepPitch, own.pitch);
    // Shows only what the current output applies (none while casting).
    return ValueListenableBuilder(
      valueListenable: playbackTempoSupport,
      builder: (context, support, _) => _build(
        context,
        _appliedTempo(tempo, support),
        remembered: own != null && support != PlaybackTempoSupport.none,
      ),
    );
  }

  Widget _build(
    BuildContext context,
    (double, bool, double) tempo, {
    required bool remembered,
  }) {
    final (speed, keepPitch, pitch) = tempo;
    if (speed == 1 && pitch == 0 && !remembered) {
      return const SizedBox.shrink();
    }
    final l10n = context.l10n;
    final text = [
      // A song kept at normal speed still names its speed.
      if (speed != 1 || pitch == 0) playbackSpeedLabel(l10n, speed),
      if (pitch != 0) playbackPitchLabel(l10n, pitch),
    ].join(' · ');
    final label = [
      l10n.playbackTempoTitle,
      if (remembered) l10n.playbackTempoRemembered,
      ?playbackTempoSummary(
        l10n,
        speed: speed,
        keepPitch: keepPitch,
        pitch: pitch,
      ),
    ].join(', ');
    // Styled like the audio format label beside it.
    final mornye = context.isMornye;
    final radius = BorderRadius.circular(20);
    final pill = Container(
      padding: EdgeInsets.symmetric(
        horizontal: mornye ? 8 : 10,
        vertical: mornye ? 2 : 5,
      ),
      decoration: mornye
          ? null
          : BoxDecoration(
              color: colorScheme.surfaceContainerHigh,
              borderRadius: radius,
            ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          AppIcon.adaptive(
            Icons.speed,
            size: mornye ? 12 : 14,
            color: colorScheme.onSurfaceVariant,
          ),
          SizedBox(width: mornye ? 5 : 6),
          Flexible(
            child: Text(
              text,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: Theme.of(context).textTheme.labelSmall?.copyWith(
                fontSize: mornye ? 11 : 12,
                color: colorScheme.onSurfaceVariant,
                letterSpacing: 0.2,
              ),
            ),
          ),
          if (remembered) ...[
            SizedBox(width: mornye ? 4 : 5),
            AppIcon.adaptive(
              Icons.push_pin_outlined,
              key: const ValueKey('playback-tempo-remembered'),
              size: mornye ? 11 : 13,
              color: colorScheme.onSurfaceVariant,
            ),
          ],
        ],
      ),
    );
    Widget badge(ValueChanged<bool>? onHighlightChanged) => Material(
      key: const ValueKey('playback-tempo-badge'),
      type: MaterialType.transparency,
      child: InkWell(
        borderRadius: radius,
        onTap: () => showPlaybackTempoSheet(context),
        onHighlightChanged: onHighlightChanged,
        child: PlayerTimelinePillBox(child: pill),
      ),
    );
    return Padding(
      padding: const EdgeInsetsDirectional.only(start: 4),
      child: Semantics(
        button: true,
        label: label,
        child: Tooltip(
          message: label,
          excludeFromSemantics: true,
          // The Material pill gives under a press, as the chips beside it.
          child: materialRefreshedLayout(context)
              ? ExpressivePressable.builder(
                  builder: (context, onHighlightChanged) =>
                      badge(onHighlightChanged),
                )
              : badge(null),
        ),
      ),
    );
  }
}
