import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:mornye/l10n/l10n.dart';
import 'package:mornye/models/automix_options.dart';
import 'package:mornye/providers/settings_provider.dart';
import 'package:mornye/providers/usb_output_provider.dart';
import 'package:mornye/theme/mornye_theme.dart';
import 'package:mornye/widgets/app_bottom_sheet.dart';
import 'package:mornye/widgets/app_slider.dart';
import 'package:mornye/widgets/settings_choice_item.dart';
import 'package:mornye/widgets/settings_form.dart';
import 'package:mornye/widgets/settings_group.dart';
import 'package:mornye/widgets/settings_reveal_group.dart';
import 'package:mornye/widgets/slider_hold.dart' show SliderHoldScope;
import 'package:mornye/widgets/slider_value_header.dart';

class AutoMixSettings extends ConsumerStatefulWidget {
  const AutoMixSettings({super.key});

  @override
  ConsumerState<AutoMixSettings> createState() => _AutoMixSettingsState();
}

class _AutoMixSettingsState extends ConsumerState<AutoMixSettings> {
  double? _duration;
  double? _pitch;
  double? _speed;

  static IconData _effectIcon(AutoMixEffect effect) => switch (effect) {
    AutoMixEffect.auto => Icons.auto_awesome,
    AutoMixEffect.crossfade => Icons.compare_arrows,
    AutoMixEffect.muffled => Icons.graphic_eq,
    AutoMixEffect.echo => Icons.surround_sound,
    AutoMixEffect.pitch => Icons.music_note,
    AutoMixEffect.custom => Icons.tune,
  };

  void _showEffectPicker(
    BuildContext context,
    AutoMixEffect current,
    Map<AutoMixEffect, String> names,
  ) {
    final notifier = ref.read(settingsProvider.notifier);
    showAppBottomSheet<void>(
      context: context,
      useRootNavigator: true,
      title: context.l10n.autoMixEffect,
      maxHeightFactor: 0.85,
      builder: (sheetContext) => SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            AppSheetOptions(
              children: [
                for (final effect in AutoMixEffect.values)
                  Semantics(
                    selected: effect == current,
                    child: AppSheetOption(
                      leading: Icon(_effectIcon(effect)),
                      title: Text(names[effect]!),
                      selected: effect == current,
                      trailing: effect == current
                          ? Icon(
                              Icons.check,
                              color: Theme.of(sheetContext).colorScheme.primary,
                            )
                          : null,
                      onTap: () {
                        notifier.setAutoMixEffect(effect);
                        Navigator.pop(sheetContext);
                      },
                    ),
                  ),
              ],
            ),
            const SizedBox(height: 8),
          ],
        ),
      ),
    );
  }

  List<AppChoice<AutoMixMatching>> _matchingChoices(
    BuildContext context,
    Map<AutoMixMatching, String> names,
  ) {
    final l10n = context.l10n;
    return [
      for (final matching in AutoMixMatching.values)
        AppChoice(
          matching,
          switch (matching) {
            AutoMixMatching.standard => Icons.looks_one_outlined,
            AutoMixMatching.more => Icons.looks_two_outlined,
            AutoMixMatching.most => Icons.looks_3_outlined,
          },
          names[matching]!,
          subtitle: switch (matching) {
            AutoMixMatching.standard => l10n.autoMixMatchingStandardHint,
            AutoMixMatching.more => l10n.autoMixMatchingMoreHint,
            AutoMixMatching.most => l10n.autoMixMatchingMostHint,
          },
        ),
    ];
  }

  @override
  Widget build(BuildContext context) {
    final settings = ref.watch(settingsProvider);
    final notifier = ref.read(settingsProvider.notifier);
    final enabled = settings.autoMix && !ref.watch(songsUnchangedProvider);
    final l10n = context.l10n;
    final names = {
      AutoMixEffect.auto: l10n.autoMixEffectAuto,
      AutoMixEffect.crossfade: l10n.autoMixEffectCrossfade,
      AutoMixEffect.muffled: l10n.autoMixEffectMuffled,
      AutoMixEffect.echo: l10n.autoMixEffectEcho,
      AutoMixEffect.pitch: l10n.autoMixEffectPitch,
      AutoMixEffect.custom: l10n.autoMixEffectCustom,
    };
    final matchingNames = {
      AutoMixMatching.standard: l10n.autoMixMatchingStandard,
      AutoMixMatching.more: l10n.autoMixMatchingMore,
      AutoMixMatching.most: l10n.autoMixMatchingMost,
    };
    Widget slider(
      String label,
      String valueLabel,
      double value,
      double min,
      double max,
      int? divisions,
      ValueChanged<double> draft,
      ValueChanged<double> save,
    ) {
      return Padding(
        padding: settingsRowPadding(
          context,
          const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
        ),
        child: SliderHoldScope(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              if (context.isMornye)
                Text('$label: $valueLabel')
              else
                SliderValueHeader(
                  title: label,
                  value: valueLabel,
                  enabled: enabled,
                ),
              AppSlider(
                value: value.clamp(min, max),
                min: min,
                max: max,
                divisions: divisions,
                label: valueLabel,
                semanticLabel: '$label: $valueLabel',
                onChanged: enabled ? draft : null,
                onChangeEnd: enabled ? save : null,
              ),
            ],
          ),
        ),
      );
    }

    return SettingsMovingGroup(
      connected: true,
      children: [
        SettingsSwitchItem(
          icon: Icons.album_outlined,
          title: l10n.autoMixAlbumsStraight,
          subtitle: l10n.autoMixAlbumsStraightDescription,
          value: settings.autoMixAlbumsStraight,
          enabled: enabled,
          onChanged: notifier.setAutoMixAlbumsStraight,
        ),
        SettingsSwitchItem(
          icon: Icons.timer_outlined,
          title: l10n.autoMixAutomaticDuration,
          value: settings.autoMixDuration == 0,
          enabled: enabled,
          onChanged: (automatic) =>
              notifier.setAutoMixDuration(automatic ? 0 : 5),
        ),
        if (settings.autoMixDuration != 0)
          slider(
            l10n.autoMixDuration,
            l10n.spokenSeconds(
              (_duration ?? settings.autoMixDuration.toDouble()).round(),
            ),
            _duration ?? settings.autoMixDuration.toDouble(),
            3,
            60,
            null,
            (value) => setState(() => _duration = value.roundToDouble()),
            (value) {
              notifier.setAutoMixDuration(value.round());
              setState(() => _duration = null);
            },
          ),
        // A Crossfade transition never mixes on the beat.
        SettingsChoiceItem<AutoMixMatching>(
          icon: Icons.join_inner,
          title: l10n.autoMixMatching,
          selected: settings.autoMixMatching,
          choices: _matchingChoices(context, matchingNames),
          enabled: enabled && settings.autoMixEffect != AutoMixEffect.crossfade,
          onSelected: notifier.setAutoMixMatching,
        ),
        // The form picks the effect from a pop-up and Material from the
        // shared choice sheet; Mornye phones and television keep theirs.
        if (MornyeSettingsForm.of(context) || materialRefreshedLayout(context))
          SettingsChoiceItem<AutoMixEffect>(
            icon: Icons.tune,
            title: l10n.autoMixEffect,
            selected: settings.autoMixEffect,
            choices: [
              for (final effect in AutoMixEffect.values)
                AppChoice(effect, _effectIcon(effect), names[effect]!),
            ],
            enabled: enabled,
            onSelected: notifier.setAutoMixEffect,
          )
        else
          SettingsItem(
            icon: Icons.tune,
            title: l10n.autoMixEffect,
            subtitle: names[settings.autoMixEffect],
            onTap: enabled
                ? () =>
                      _showEffectPicker(context, settings.autoMixEffect, names)
                : null,
          ),
        if (settings.autoMixEffect == AutoMixEffect.pitch ||
            settings.autoMixEffect == AutoMixEffect.custom)
          slider(
            l10n.autoMixPitch,
            (_pitch ?? settings.autoMixPitch).toStringAsFixed(1),
            _pitch ?? settings.autoMixPitch,
            -6,
            6,
            24,
            (value) => setState(() => _pitch = value),
            (value) {
              notifier.setAutoMixPitch(value);
              setState(() => _pitch = null);
            },
          ),
        if (settings.autoMixEffect == AutoMixEffect.custom) ...[
          slider(
            l10n.autoMixSpeed,
            '${(_speed ?? settings.autoMixSpeed).toStringAsFixed(2)}×',
            _speed ?? settings.autoMixSpeed,
            0.8,
            1.2,
            null,
            (value) => setState(() => _speed = (value * 100).round() / 100),
            (value) {
              notifier.setAutoMixSpeed((value * 100).round() / 100);
              setState(() => _speed = null);
            },
          ),
          SettingsSwitchItem(
            icon: Icons.surround_sound,
            title: l10n.autoMixEcho,
            value: settings.autoMixEcho,
            enabled: enabled,
            onChanged: notifier.setAutoMixEcho,
          ),
          SettingsSwitchItem(
            icon: Icons.graphic_eq,
            title: l10n.autoMixLowPass,
            value: settings.autoMixLowPass,
            enabled: enabled,
            onChanged: notifier.setAutoMixLowPass,
          ),
        ],
        Padding(
          padding: settingsRowPadding(context, const EdgeInsets.all(16)),
          child: Text(
            l10n.autoMixEffectsHelp,
            style: Theme.of(context).textTheme.bodySmall,
          ),
        ),
      ],
    );
  }
}
