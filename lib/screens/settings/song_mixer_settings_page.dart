import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mornye/l10n/l10n.dart';
import 'package:mornye/providers/settings_provider.dart';
import 'package:mornye/providers/song_parts_model_provider.dart';
import 'package:mornye/services/song_parts_model.dart';
import 'package:mornye/theme/app_motion.dart';
import 'package:mornye/theme/app_tokens.dart';
import 'package:mornye/utils/string_utils.dart';
import 'package:mornye/widgets/app_alert_dialog.dart';
import 'package:mornye/widgets/app_icon.dart';
import 'package:mornye/widgets/app_icon_button.dart';
import 'package:mornye/widgets/app_progress_indicator.dart';
import 'package:mornye/widgets/app_snack_bar.dart';
import 'package:mornye/widgets/settings_group.dart';
import 'package:mornye/widgets/settings_page_frame.dart';
import 'package:mornye/widgets/settings_previews.dart';
import 'package:mornye/widgets/song_mixer/mixer_picture.dart';
import 'package:mornye/widgets/song_mixer/song_parts_sheet.dart'
    show songPartsProblemText;

/// The mixer of the lyrics menu and what takes songs apart for it: the
/// system itself, where it can, or a model that is downloaded once.
class SongMixerSettingsPage extends ConsumerStatefulWidget {
  const SongMixerSettingsPage({super.key});

  @override
  ConsumerState<SongMixerSettingsPage> createState() =>
      _SongMixerSettingsPageState();
}

class _SongMixerSettingsPageState extends ConsumerState<SongMixerSettingsPage> {
  SongPartsModel get _model => ref.read(songPartsModelProvider.notifier);

  Future<void> _download() async {
    try {
      await _model.download();
    } catch (error) {
      if (!mounted) return;
      showAppSnackBar(
        context,
        content: Text(songPartsProblemText(context.l10n, error)),
      );
    }
  }

  Future<void> _delete() async {
    final l10n = context.l10n;
    final yes = await showAppConfirmDialog(
      context,
      title: l10n.songPartsDelete,
      message: l10n.songPartsDeleteInfo,
      confirmLabel: l10n.dialogDelete,
      destructive: true,
    );
    if (yes) await _model.remove();
  }

  Widget _modelRow({required bool builtIn, required bool used}) {
    final l10n = context.l10n;
    final state = ref.watch(songPartsModelProvider);
    final size = formatBytes(songPartsModelFile.size);
    final here = state.isHere;
    final Widget action;
    if (state.isOnItsWay) {
      action = AppIconButton(
        tooltip: l10n.dialogCancel,
        icon: const AppIcon(Icons.close),
        onPressed: state.checking ? null : _model.cancel,
      );
    } else if (here) {
      action = AppIconButton(
        key: const ValueKey('song-parts-delete'),
        tooltip: l10n.songPartsDelete,
        icon: const AppIcon(Icons.delete_outline),
        onPressed: () => unawaited(_delete()),
      );
    } else {
      action = AppIconButton(
        key: const ValueKey('song-parts-download'),
        tooltip: l10n.dialogDownload,
        icon: const AppIcon(Icons.download_outlined),
        onPressed: () => unawaited(_download()),
      );
    }
    return SettingsItem(
      key: const ValueKey('song-parts-model'),
      icon: Icons.tune_rounded,
      title: l10n.songPartsAll,
      subtitle: state.checking
          ? l10n.songPartsChecking
          : state.isOnItsWay
          ? l10n.wordTimingDownloading(((state.progress ?? 0) * 100).floor())
          : here
          ? l10n.wordTimingOnDevice(size)
          : l10n.songPartsNeedsModel(size),
      footer: state.isOnItsWay
          ? Padding(
              padding: EdgeInsets.only(top: context.tokens.gapSm),
              child: AppProgressIndicator.linear(
                value: state.progress,
                wavy: false,
              ),
            )
          : null,
      selected: builtIn ? used : null,
      showChevron: false,
      onTap: !builtIn || state.isOnItsWay
          ? null
          : here
          ? () => ref.read(settingsProvider.notifier).setSongMixerModel(true)
          : () => unawaited(_download()),
      trailing: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          action,
          if (builtIn && here) SettingsChoiceMark(selected: used),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final builtIn = ref.watch(songPartsBuiltInProvider);
    final (fits, here) = ref.watch(
      songPartsModelProvider.select((s) => (s.fits, s.isHere)),
    );
    final (mixer, prefersModel, upright) = ref.watch(
      settingsProvider.select(
        (s) => (s.songMixer, s.songMixerModel, s.songMixerUpright),
      ),
    );
    final settings = ref.read(settingsProvider.notifier);
    final usesModel = here && (!builtIn || prefersModel);
    return SettingsPageFrame(
      title: l10n.songMixerTitle,
      slivers: [
        SliverToBoxAdapter(
          child: SettingsGroup(
            connected: true,
            children: [
              _PictureRow(split: usesModel || !builtIn, upright: upright),
              SettingsSwitchItem(
                key: const ValueKey('song-mixer-setting'),
                icon: Icons.mic,
                title: l10n.songMixerSetting,
                subtitle: l10n.songMixerSettingHint,
                value: mixer,
                onChanged: settings.setSongMixer,
              ),
              SettingsSegmentedRow(
                key: const ValueKey('song-mixer-direction'),
                icon: upright ? Icons.swap_vert : Icons.swap_horiz,
                title: l10n.songMixerDirection,
                labels: {
                  'horizontal': l10n.songMixerHorizontal,
                  'vertical': l10n.songMixerVertical,
                },
                selected: upright ? 'vertical' : 'horizontal',
                enabled: mixer,
                onChanged: (id) =>
                    settings.setSongMixerUpright(id == 'vertical'),
              ),
            ],
          ),
        ),
        // The system alone leaves nothing to choose.
        if (fits) ..._parts(builtIn: builtIn, usesModel: usesModel),
      ],
    );
  }

  List<Widget> _parts({required bool builtIn, required bool usesModel}) {
    final l10n = context.l10n;
    return [
      SliverToBoxAdapter(
        child: SettingsSectionHeader(title: l10n.songPartsHeader),
      ),
      SliverToBoxAdapter(
        child: SettingsGroup(
          connected: true,
          children: [
            if (builtIn)
              SettingsItem.choice(
                key: const ValueKey('song-parts-built-in'),
                icon: Icons.mic,
                title: l10n.songPartsBuiltIn,
                subtitle: l10n.songPartsBuiltInInfo,
                selected: !usesModel,
                onTap: () => ref
                    .read(settingsProvider.notifier)
                    .setSongMixerModel(false),
              ),
            _modelRow(builtIn: builtIn, used: usesModel),
          ],
        ),
      ),
      SliverToBoxAdapter(
        child: Padding(
          padding: EdgeInsets.fromLTRB(
            context.tokens.gapXl,
            context.tokens.gapMd,
            context.tokens.gapXl,
            context.tokens.gapXl,
          ),
          child: Text(
            l10n.songPartsNote,
            style: Theme.of(context).textTheme.bodySmall?.copyWith(
              color: Theme.of(context).colorScheme.onSurfaceVariant,
            ),
          ),
        ),
      ),
    ];
  }
}

class _PictureRow extends StatelessWidget with SettingsDrawing {
  const _PictureRow({required this.split, required this.upright});

  final bool split;
  final bool upright;

  @override
  Widget build(BuildContext context) => Padding(
    padding: EdgeInsets.symmetric(
      horizontal: context.tokens.rowPaddingH,
      vertical: context.tokens.gapXl,
    ),
    child: Center(
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: settingsDrawingMaxWidth),
        child: AnimatedSwitcher(
          duration: MediaQuery.disableAnimationsOf(context)
              ? Duration.zero
              : MotionPace.duration(const Duration(milliseconds: 260)),
          child: MixerPicture(
            key: ValueKey(upright),
            split: split,
            upright: upright,
          ),
        ),
      ),
    ),
  );
}
