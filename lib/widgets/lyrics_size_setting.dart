import 'dart:async' show unawaited;
import 'dart:ui' show ImageFilter;

import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:mornye/l10n/l10n.dart';
import 'package:mornye/models/theme_settings.dart';
import 'package:mornye/providers/lyrics_output_offset_provider.dart';
import 'package:mornye/providers/song_lyrics_offset_provider.dart';
import 'package:mornye/providers/theme_provider.dart';
import 'package:mornye/services/lyrics_output.dart';
import 'package:mornye/theme/app_tokens.dart';
import 'package:mornye/theme/mornye_theme.dart';
import 'package:mornye/utils/desktop_platform.dart';
import 'package:mornye/widgets/app_bottom_sheet.dart';
import 'package:mornye/widgets/app_icon_button.dart';
import 'package:mornye/widgets/app_slider.dart';
import 'package:mornye/widgets/desktop/desktop_page_controls.dart'
    show DesktopGlyphButton, DesktopHairline;
import 'package:mornye/widgets/desktop/desktop_sheet_controls.dart';
import 'package:mornye/widgets/lyrics_text_scale.dart';
import 'package:mornye/widgets/settings_form.dart';
import 'package:mornye/widgets/settings_group.dart';
import 'package:mornye/widgets/slider_hold.dart' show SliderHoldScope;
import 'package:mornye/widgets/slider_value_header.dart';

/// A slider row's padding; a Material phone keeps the rows' 20 dp edge. In
/// Mornye the reset button and the slider bring most of the height.
EdgeInsetsGeometry _sliderRowPadding(BuildContext context) =>
    settingsRowPadding(
      context,
      materialPhoneLayout(context)
          ? EdgeInsets.symmetric(
              horizontal: context.tokens.rowPaddingH,
              vertical: 16,
            )
          : context.isMornye
          ? const EdgeInsets.fromLTRB(16, 6, 16, 4)
          : const EdgeInsets.all(16),
    );

class LyricsSizeSetting extends ConsumerWidget {
  const LyricsSizeSetting({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final scale = ref.watch(
      themeProvider.select((theme) => theme.lyricsTextScale),
    );
    final notifier = ref.read(themeProvider.notifier);
    final percent = '${(scale * 100).round()}%';
    final reset = AppIconButton(
      tooltip: context.l10n.libraryFilterReset,
      onPressed: scale == 1 ? null : () => notifier.setLyricsTextScale(1),
      icon: const Icon(Icons.restart_alt),
    );
    return Padding(
      padding: _sliderRowPadding(context),
      child: SliderHoldScope(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            SliderValueHeader(
              title: context.l10n.lyricsTextSize,
              value: percent,
              trailing: reset,
            ),
            LyricsTextScale(
              child: Text(
                context.l10n.lyricsTextPreview,
                style: Theme.of(context).textTheme.headlineSmall,
              ),
            ),
            AppSlider(
              value: scale,
              min: 0.8,
              max: 1.4,
              divisions: 12,
              label: percent,
              semanticLabel: context.l10n.lyricsTextSize,
              semanticFormatterCallback: (value) => '${(value * 100).round()}%',
              onChanged: (value) =>
                  notifier.setLyricsTextScale(value, persist: false),
              onChangeEnd: notifier.setLyricsTextScale,
            ),
          ],
        ),
      ),
    );
  }
}

/// A lyrics timing offset as the sliders show it, such as `In sync` or
/// `0.5 s later`.
String lyricsOffsetLabel(AppLocalizations l10n, num value) {
  final ms = value.round();
  if (ms == 0) return l10n.lyricsOffsetNone;
  final seconds = (ms.abs() / 1000).toStringAsFixed(1);
  return ms > 0
      ? l10n.lyricsOffsetLater(seconds)
      : l10n.lyricsOffsetEarlier(seconds);
}

/// What lyrics timing and the equalizer call [output]: its own name, or its
/// kind for the phone's speaker and an output without a name.
String lyricsOutputLabel(AppLocalizations l10n, LyricsOutput output) =>
    output.builtIn || output.name.trim().isEmpty
    ? l10n.audioInfoDeviceType(output.type)
    : output.name.trim();

IconData lyricsOutputIcon(String type) => switch (type) {
  'bluetooth' || 'bluetooth_le' => Icons.bluetooth,
  'wired_headphones' ||
  'wired_headset' ||
  'usb_headset' => Icons.headphones_outlined,
  'usb' => Icons.usb,
  'car' => Icons.directions_car,
  'cast' || 'airplay' => Icons.cast,
  'hdmi' => Icons.tv,
  'hearing_aid' => Icons.hearing,
  _ => Icons.speaker_outlined,
};

/// How much later (or earlier) synced lyrics follow playback, for audio that
/// reaches the listener late, such as over Bluetooth. It applies to every
/// song and never syncs. On a phone each audio output keeps its own, named
/// below the title: [brief] names only the output, as the player's sheet
/// does beside This song's title. [title] defaults to the settings page's.
class LyricsOffsetSetting extends ConsumerWidget {
  const LyricsOffsetSetting({super.key, this.title, this.brief = false});

  final String? title;
  final bool brief;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = context.l10n;
    final output = ref.watch(lyricsOutputProvider);
    final offsetMs = ref.watch(lyricsOutputOffsetMsProvider);
    final name = output == null ? null : lyricsOutputLabel(l10n, output);
    return _LyricsOffsetSlider(
      key: const ValueKey('lyrics-offset-all-songs'),
      title: title ?? l10n.lyricsOffset,
      subtitle: switch (name) {
        null => l10n.lyricsOffsetSubtitle,
        _ when brief => l10n.lyricsOffsetOutput(name),
        _ => l10n.lyricsOffsetOutputSubtitle(name),
      },
      offsetMs: offsetMs,
      onChanged: (value, {required persist}) => output == null
          ? ref
                .read(themeProvider.notifier)
                .setLyricsOffsetMs(value, persist: persist)
          : ref
                .read(lyricsOutputOffsetsProvider.notifier)
                .setOffsetMs(output, value, persist: persist),
    );
  }
}

/// An audio output's own lyrics timing in Settings: the output, its timing,
/// and a button that forgets it, so the output follows the app-wide timing
/// again.
class LyricsOutputOffsetItem extends ConsumerWidget {
  const LyricsOutputOffsetItem({super.key, required this.entry});

  final LyricsOutputOffset entry;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = context.l10n;
    final output = entry.output;
    return SettingsItem(
      key: ValueKey('lyrics-output-${output.key}'),
      icon: lyricsOutputIcon(output.type),
      title: lyricsOutputLabel(l10n, output),
      subtitle: lyricsOffsetLabel(l10n, entry.offsetMs),
      trailing: AppIconButton(
        tooltip: l10n.dialogRemove,
        onPressed: () =>
            ref.read(lyricsOutputOffsetsProvider.notifier).forget(output.key),
        icon: const Icon(Icons.close),
      ),
    );
  }
}

/// The app-wide lyrics timing in the per-output list: the timing of every
/// output without its own, with a reset button.
class LyricsOtherOutputsItem extends ConsumerWidget {
  const LyricsOtherOutputsItem({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = context.l10n;
    final offsetMs = ref.watch(
      themeProvider.select((theme) => theme.lyricsOffsetMs),
    );
    return SettingsItem(
      key: const ValueKey('lyrics-output-other'),
      icon: Icons.speaker_group_outlined,
      title: l10n.lyricsOffsetOtherOutputs,
      subtitle: lyricsOffsetLabel(l10n, offsetMs),
      trailing: AppIconButton(
        tooltip: l10n.libraryFilterReset,
        onPressed: offsetMs == 0
            ? null
            : () => ref.read(themeProvider.notifier).setLyricsOffsetMs(0),
        icon: const Icon(Icons.restart_alt),
      ),
    );
  }
}

/// The playing song's own lyrics timing, for lyrics that are early or late
/// on that song whatever plays it. Added to [LyricsOffsetSetting]'s.
class SongLyricsOffsetSetting extends ConsumerWidget {
  const SongLyricsOffsetSetting({
    super.key,
    required this.songKey,
    this.subtitle,
    this.title,
  });

  final String? title;

  /// The song's [songLyricsOffsetKey].
  final String songKey;

  /// The song's title, so it reads which song this is.
  final String? subtitle;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final offsetMs = ref.watch(songLyricsOffsetMsProvider(songKey));
    final notifier = ref.read(songLyricsOffsetsProvider.notifier);
    return _LyricsOffsetSlider(
      key: const ValueKey('lyrics-offset-this-song'),
      title: title ?? context.l10n.lyricsOffsetThisSong,
      subtitle: subtitle,
      offsetMs: offsetMs,
      onChanged: (value, {required persist}) =>
          notifier.setOffsetMs(songKey, value, persist: persist),
    );
  }
}

/// One lyrics timing slider: the title row with the value and a reset
/// button, a description, and the slider, which previews while dragging and
/// saves on release.
class _LyricsOffsetSlider extends StatelessWidget {
  const _LyricsOffsetSlider({
    super.key,
    required this.title,
    required this.subtitle,
    required this.offsetMs,
    required this.onChanged,
  });

  final String title;
  final String? subtitle;
  final int offsetMs;
  final void Function(int value, {required bool persist}) onChanged;

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    String format(double value) => lyricsOffsetLabel(l10n, value);
    final value = format(offsetMs.toDouble());
    final reset = AppIconButton(
      tooltip: l10n.libraryFilterReset,
      onPressed: offsetMs == 0 ? null : () => onChanged(0, persist: true),
      icon: const Icon(Icons.restart_alt),
    );
    // "This song" alone does not say what it adjusts.
    final semanticLabel = title == l10n.lyricsOffset
        ? title
        : '${l10n.lyricsOffset}, $title';
    if (context.isMornye && isDesktopPlatform) {
      return _desktop(context, value, semanticLabel, format);
    }
    return Padding(
      padding: _sliderRowPadding(context),
      child: SliderHoldScope(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            SliderValueHeader(title: title, value: value, trailing: reset),
            if (subtitle != null)
              Text(
                subtitle!,
                style: Theme.of(context).textTheme.bodySmall?.copyWith(
                  color: Theme.of(context).colorScheme.onSurfaceVariant,
                ),
              ),
            AppSlider(
              value: offsetMs.toDouble(),
              min: -kMaxLyricsOffsetMs.toDouble(),
              max: kMaxLyricsOffsetMs.toDouble(),
              centered: true,
              label: value,
              semanticLabel: semanticLabel,
              semanticFormatterCallback: format,
              onChanged: (value) =>
                  onChanged((value / 100).round() * 100, persist: false),
              onChangeEnd: (value) =>
                  onChanged((value / 100).round() * 100, persist: true),
            ),
          ],
        ),
      ),
    );
  }

  /// A computer panel's row: a 13 pt title with its value in gray and a
  /// small reset glyph, an 11 pt gray note and a thin centered slider.
  Widget _desktop(
    BuildContext context,
    String value,
    String semanticLabel,
    String Function(double) format,
  ) {
    final colors = Theme.of(context).colorScheme;
    return Padding(
      // In Settings the row starts where the rows around it do.
      padding: EdgeInsets.symmetric(
        vertical: 12,
        horizontal: MornyeSettingsTheme.desktopList(context)
            ? context.tokens.rowPaddingH
            : 0,
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Expanded(
                child: DesktopValueLabel(title: title, value: value),
              ),
              const SizedBox(width: 4),
              DesktopGlyphButton(
                icon: Icons.restart_alt,
                label: context.l10n.libraryFilterReset,
                size: 22,
                onPressed: offsetMs == 0
                    ? null
                    : () => onChanged(0, persist: true),
              ),
            ],
          ),
          if (subtitle != null)
            Text(
              subtitle!,
              style: TextStyle(
                fontSize: 11,
                height: 14 / 11,
                color: colors.onSurfaceVariant,
              ),
            ),
          const SizedBox(height: 8),
          DesktopSlider(
            value: offsetMs.toDouble(),
            min: -kMaxLyricsOffsetMs.toDouble(),
            max: kMaxLyricsOffsetMs.toDouble(),
            centered: true,
            semanticLabel: semanticLabel,
            semanticFormatterCallback: format,
            onChanged: (value) =>
                onChanged((value / 100).round() * 100, persist: false),
            onChangeEnd: (value) =>
                onChanged((value / 100).round() * 100, persist: true),
          ),
        ],
      ),
    );
  }
}

/// Opens the lyrics timing of the playing song from the player: "This song"
/// (the song under [songKey], titled [songTitle]) above "All songs" (the
/// playing output's offset, or the app-wide one on a computer). Without a
/// [songKey] only the second shows. A sheet on phones, a compact dialog on
/// desktop.
Future<void> showLyricsTimingSheet(
  BuildContext context, {
  required String songKey,
  String? songTitle,
}) {
  final l10n = context.l10n;
  // The output may have changed without a device coming or going.
  unawaited(LyricsOutputWatcher.instance.refresh());
  return showAppBottomSheet<void>(
    context: context,
    useRootNavigator: true,
    backgroundColor: Theme.of(context).colorScheme.surfaceContainerHigh,
    title: l10n.lyricsOffset,
    maxHeightFactor: 0.85,
    dialogSize: AppDialogSize.compact,
    builder: (sheetContext) => sheetContext.isMornye && isDesktopPlatform
        ? _DesktopLyricsTiming(songKey: songKey, songTitle: songTitle)
        : SingleChildScrollView(
            padding: const EdgeInsets.only(bottom: 16),
            child: SettingsGroup(
              connected: true,
              children: [
                if (songKey.isNotEmpty)
                  SongLyricsOffsetSetting(
                    songKey: songKey,
                    subtitle: songTitle?.trim().isEmpty ?? true
                        ? null
                        : songTitle,
                  ),
                LyricsOffsetSetting(
                  title: l10n.lyricsOffsetAllSongs,
                  brief: true,
                ),
              ],
            ),
          ),
  );
}

/// The lyrics timing on a computer panel: the two sliders on the panel with
/// a hairline between them and a Done push button at the bottom end.
class _DesktopLyricsTiming extends StatelessWidget {
  const _DesktopLyricsTiming({required this.songKey, this.songTitle});

  final String songKey;
  final String? songTitle;

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    return SingleChildScrollView(
      key: const ValueKey('lyrics-timing-desktop'),
      padding: const EdgeInsets.symmetric(horizontal: 24),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (songKey.isNotEmpty) ...[
            SongLyricsOffsetSetting(
              songKey: songKey,
              subtitle: songTitle?.trim().isEmpty ?? true ? null : songTitle,
            ),
            const DesktopHairline(),
          ],
          LyricsOffsetSetting(title: l10n.lyricsOffsetAllSongs, brief: true),
          DesktopSheetButtons(
            children: [
              DesktopPushButton(
                label: l10n.dialogDone,
                accent: true,
                onPressed: () => Navigator.maybePop(context),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

/// How strongly Mornye blurs the lyric lines around the current one. The
/// preview's second line blurs as much as the line next to the current one.
class LyricsBlurSetting extends ConsumerWidget {
  const LyricsBlurSetting({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final strength = ref.watch(
      themeProvider.select((theme) => theme.lyricsBlur),
    );
    final notifier = ref.read(themeProvider.notifier);
    String format(double value) =>
        value == 0 ? context.l10n.lyricsBlurOff : '${(value * 100).round()}%';
    final style = Theme.of(context).textTheme.headlineSmall;
    final sigma = strength * 2.4;
    return Padding(
      padding: _sliderRowPadding(context),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SliderValueHeader(
            title: context.l10n.lyricsBlur,
            value: format(strength),
            trailing: AppIconButton(
              tooltip: context.l10n.libraryFilterReset,
              onPressed: strength == 1 ? null : () => notifier.setLyricsBlur(1),
              icon: const Icon(Icons.restart_alt),
            ),
          ),
          Text(
            context.l10n.lyricsBlurSubtitle,
            style: Theme.of(context).textTheme.bodySmall?.copyWith(
              color: Theme.of(context).colorScheme.onSurfaceVariant,
            ),
          ),
          const SizedBox(height: 8),
          ExcludeSemantics(
            child: LyricsTextScale(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(context.l10n.lyricsTextPreview, style: style),
                  ImageFiltered(
                    enabled: sigma > 0,
                    imageFilter: ImageFilter.blur(sigmaX: sigma, sigmaY: sigma),
                    child: Text(
                      context.l10n.lyricsTextPreview,
                      style: style?.copyWith(
                        color: Theme.of(
                          context,
                        ).colorScheme.onSurface.withValues(alpha: 0.5),
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
          AppSlider(
            value: strength,
            max: 1.5,
            divisions: 6,
            label: format(strength),
            semanticLabel: context.l10n.lyricsBlur,
            semanticFormatterCallback: format,
            onChanged: (value) => notifier.setLyricsBlur(value, persist: false),
            onChangeEnd: notifier.setLyricsBlur,
          ),
        ],
      ),
    );
  }
}
