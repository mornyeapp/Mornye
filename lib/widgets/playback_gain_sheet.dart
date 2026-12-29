import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mornye/l10n/l10n.dart';
import 'package:mornye/models/settings.dart';
import 'package:mornye/providers/music_player_provider.dart';
import 'package:mornye/providers/settings_provider.dart';
import 'package:mornye/providers/usb_output_provider.dart';
import 'package:mornye/services/playback_deck.dart';
import 'package:mornye/theme/app_tokens.dart';
import 'package:mornye/theme/mornye_theme.dart';
import 'package:mornye/utils/desktop_platform.dart';
import 'package:mornye/widgets/app_bottom_sheet.dart';
import 'package:mornye/widgets/app_icon.dart';
import 'package:mornye/widgets/app_slider.dart';
import 'package:mornye/widgets/desktop/desktop_page_controls.dart';
import 'package:mornye/widgets/desktop/desktop_sheet_controls.dart';
import 'package:mornye/widgets/expressive_button.dart';
import 'package:mornye/widgets/player_kinds/player_kind_state.dart';
import 'package:mornye/widgets/settings_group.dart';
import 'package:mornye/widgets/slider_hold.dart' show SliderHoldScope;
import 'package:mornye/widgets/slider_value_header.dart';

/// Slider steps of one decibel from -12 to +12.
const _divisions = 24;

/// [db] with its sign and unit, such as `+6 dB`, `−3 dB` (a real minus sign)
/// or `0 dB`, in the locale's number format.
String playbackGainLabel(AppLocalizations l10n, double db) {
  final number = NumberFormat('0.#', l10n.localeName).format(db.abs());
  return '${db > 0
      ? '+'
      : db < 0
      ? '−'
      : ''}$number dB';
}

/// The gain the playing item is set to, for menu rows: [own], else the app's;
/// null at 0 dB and where the output leaves songs unchanged.
String? playbackGainSummary(
  AppLocalizations l10n,
  AppSettings settings, {
  double? own,
}) {
  final gain = own ?? settings.playbackGain;
  return gain == 0 || playbackGainSupport.value == PlaybackGainSupport.none
      ? null
      : playbackGainLabel(l10n, gain);
}

/// Opens the gain: a sheet on phones, a compact dialog on a computer.
Future<void> showPlaybackGainSheet(BuildContext context) =>
    showAppModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      useRootNavigator: true,
      backgroundColor: Theme.of(context).colorScheme.surfaceContainerHigh,
      dialogSize: AppDialogSize.compact,
      builder: (context) => AppBottomSheet(
        title: context.l10n.playbackGainTitle,
        maxHeightFactor: 0.85,
        child: SingleChildScrollView(
          padding: EdgeInsets.only(
            bottom: context.isMornye && isDesktopPlatform ? 0 : 16,
          ),
          child: const PlaybackGainControls(),
        ),
      ),
    );

/// The gain of everything, or of the playing song, show or book while it
/// keeps its own. The slider is heard while it moves and saves on release.
class PlaybackGainControls extends ConsumerStatefulWidget {
  const PlaybackGainControls({super.key});

  @override
  ConsumerState<PlaybackGainControls> createState() =>
      _PlaybackGainControlsState();
}

class _PlaybackGainControlsState extends ConsumerState<PlaybackGainControls> {
  late final _controller = ref.read(musicPlayerControllerProvider);
  double? _draft;

  @override
  void initState() {
    super.initState();
    _controller;
  }

  @override
  void dispose() {
    _controller.previewGain(null);
    super.dispose();
  }

  void _preview(double value) {
    final db = playbackGainFromJson(value);
    if (db == _draft) return;
    _controller.previewGain(db);
    setState(() => _draft = db);
  }

  void _save(double value, {required bool own}) {
    final db = playbackGainFromJson(value);
    if (own) {
      _controller.setOwnGain(db);
    } else {
      ref.read(settingsProvider.notifier).setPlaybackGain(db);
    }
    _controller.previewGain(null);
    setState(() => _draft = null);
  }

  @override
  Widget build(BuildContext context) => ValueListenableBuilder(
    valueListenable: playbackGainSupport,
    builder: (context, support, _) => _build(
      context,
      ref.watch(songsUnchangedProvider) ? PlaybackGainSupport.none : support,
    ),
  );

  Widget _build(BuildContext context, PlaybackGainSupport support) {
    final l10n = context.l10n;
    final kind = ref.watch(playerMediaKindProvider);
    // A station keeps none, and another device keeps its own.
    final canRemember =
        !kind.isLive &&
        ref.watch(activeRemotePlaybackProvider) == null &&
        ref.watch(
          currentMediaItemProvider.select((state) => state.value != null),
        );
    final own = canRemember ? ref.watch(playerOwnGainProvider) : null;
    final double saved =
        own ?? ref.watch(settingsProvider.select((s) => s.playbackGain));
    final gain = _draft ?? saved;
    final enabled = support != PlaybackGainSupport.none;
    final label = playbackGainLabel(l10n, gain);
    final note = switch (support) {
      PlaybackGainSupport.full => null,
      PlaybackGainSupport.lowerOnly => l10n.playbackGainLowerOnly,
      PlaybackGainSupport.none => l10n.playbackGainUnavailable,
    };
    final rememberTitle = switch (kind) {
      MediaKind.book => l10n.playbackTempoRememberBook,
      MediaKind.episode => l10n.playbackTempoRememberShow,
      _ => l10n.playbackTempoRememberSong,
    };
    void remember(bool value) => _controller.setOwnGain(value ? saved : null);
    final reset = enabled && gain != 0
        ? () => _save(0, own: own != null)
        : null;
    void Function(double)? save = enabled
        ? (value) => _save(value, own: own != null)
        : null;

    if (context.isMornye && isDesktopPlatform) {
      final style = TextStyle(
        fontSize: 11,
        height: 14 / 11,
        color: Theme.of(context).colorScheme.onSurfaceVariant,
      );
      return Padding(
        key: const ValueKey('playback-gain-desktop'),
        padding: const EdgeInsets.fromLTRB(24, 2, 24, 0),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            if (note != null) ...[
              Text(note, style: style),
              const SizedBox(height: 10),
            ],
            if (canRemember) ...[
              DesktopCheckRow(
                key: const ValueKey('playback-gain-remember'),
                title: rememberTitle,
                note: l10n.playbackGainRememberDescription,
                value: own != null,
                onChanged: enabled ? remember : null,
              ),
              const SizedBox(height: 14),
              const DesktopHairline(),
              const SizedBox(height: 14),
            ],
            DesktopValueLabel(
              title: l10n.playbackGainTitle,
              value: label,
              enabled: enabled,
            ),
            const SizedBox(height: 6),
            DesktopSlider(
              key: const ValueKey('playback-gain-slider'),
              value: gain,
              min: -maxPlaybackGain,
              max: maxPlaybackGain,
              divisions: _divisions,
              centered: true,
              semanticLabel: l10n.playbackGainTitle,
              semanticFormatterCallback: (value) =>
                  playbackGainLabel(l10n, playbackGainFromJson(value)),
              onChanged: enabled ? _preview : null,
              onChangeEnd: save,
            ),
            const SizedBox(height: 8),
            Text(l10n.playbackGainPeaksNote, style: style),
            DesktopSheetButtons(
              children: [
                DesktopPushButton(
                  key: const ValueKey('playback-gain-reset'),
                  label: l10n.playbackTempoReset,
                  onPressed: reset,
                ),
              ],
            ),
          ],
        ),
      );
    }

    final tokens = context.tokens;
    final theme = Theme.of(context);
    final small = theme.textTheme.bodySmall?.copyWith(
      color: theme.colorScheme.onSurfaceVariant,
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
                Expanded(child: Text(note, style: small)),
              ],
            ),
          ),
        if (canRemember) ...[
          SettingsGroup(
            connected: true,
            children: [
              SettingsSwitchItem(
                key: const ValueKey('playback-gain-remember'),
                title: rememberTitle,
                subtitle: l10n.playbackGainRememberDescription,
                value: own != null,
                enabled: enabled,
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
              padding: EdgeInsets.symmetric(
                horizontal: tokens.rowPaddingH,
                vertical: tokens.rowPaddingV,
              ),
              child: SliderHoldScope(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    SliderValueHeader(
                      title: l10n.playbackGainTitle,
                      value: label,
                      enabled: enabled,
                    ),
                    AppSlider(
                      key: const ValueKey('playback-gain-slider'),
                      value: gain,
                      min: -maxPlaybackGain,
                      max: maxPlaybackGain,
                      divisions: _divisions,
                      centered: true,
                      detent: 0,
                      label: label,
                      semanticLabel: l10n.playbackGainTitle,
                      semanticFormatterCallback: (value) =>
                          playbackGainLabel(l10n, playbackGainFromJson(value)),
                      onChanged: enabled ? _preview : null,
                      onChangeEnd: save,
                    ),
                    SizedBox(height: tokens.gapXs),
                    Text(l10n.playbackGainPeaksNote, style: small),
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
              onPressed: reset,
              child: Text(l10n.playbackTempoReset),
            ),
          ),
        ),
      ],
    );
  }
}
