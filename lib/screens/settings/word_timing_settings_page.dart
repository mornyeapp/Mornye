import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mornye/controllers/clickable_metadata.dart';
import 'package:mornye/l10n/l10n.dart';
import 'package:mornye/providers/settings_provider.dart';
import 'package:mornye/providers/word_timing_provider.dart';
import 'package:mornye/services/word_timing/word_timing_pack.dart';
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
import 'package:mornye/widgets/word_timing/word_timing_picture.dart';

/// Whether songs are timed word by word as they play, and the languages
/// that takes. None is downloaded unasked.
class WordTimingSettingsPage extends ConsumerStatefulWidget {
  const WordTimingSettingsPage({super.key, this.everyLanguage = false});

  /// Only the languages, all of them.
  final bool everyLanguage;

  @override
  ConsumerState<WordTimingSettingsPage> createState() =>
      _WordTimingSettingsPageState();
}

class _WordTimingSettingsPageState
    extends ConsumerState<WordTimingSettingsPage> {
  /// The languages listed first; one that comes or goes keeps its place.
  static const _first = 5;

  WordTimingPacks get _packs => ref.read(wordTimingPacksProvider.notifier);

  Future<void> _download(WordTimingPack pack) async {
    try {
      await _packs.download(pack);
    } catch (_) {
      if (!mounted) return;
      showAppSnackBar(
        context,
        content: Text(context.l10n.wordTimingDownloadFailed),
      );
    }
  }

  Future<void> _delete(WordTimingPack pack) async {
    final l10n = context.l10n;
    final yes = await showAppConfirmDialog(
      context,
      title: l10n.wordTimingDeleteLanguage(pack.names),
      message: l10n.wordTimingDeleteInfo,
      confirmLabel: l10n.dialogDelete,
      destructive: true,
    );
    if (yes) await _packs.remove(pack);
  }

  Widget _row(WordTimingPack pack, WordTimingPacksState state) {
    final l10n = context.l10n;
    final loading = state.loading.containsKey(pack.id);
    final room = state.installed?[pack.id];
    final percent = state.percentOf(pack);
    return SettingsItem(
      key: ValueKey('word-timing-pack-${pack.id}'),
      icon: Icons.language_rounded,
      title: pack.names,
      subtitle: loading
          ? l10n.wordTimingDownloading(percent)
          : room != null
          ? l10n.wordTimingOnDevice(formatBytes(room))
          : formatBytes(pack.size),
      footer: loading
          ? Padding(
              padding: EdgeInsets.only(top: context.tokens.gapSm),
              child: AppProgressIndicator.linear(
                value: percent / 100,
                wavy: false,
              ),
            )
          : null,
      trailing: loading
          ? AppIconButton(
              tooltip: l10n.dialogCancel,
              icon: const AppIcon(Icons.close),
              onPressed: () => _packs.cancel(pack),
            )
          : room != null
          ? AppIconButton(
              tooltip: l10n.wordTimingDeleteLanguage(pack.names),
              icon: const AppIcon(Icons.delete_outline),
              onPressed: () => unawaited(_delete(pack)),
            )
          : AppIconButton(
              tooltip: l10n.wordTimingDownloadLanguage(pack.names),
              icon: const AppIcon(Icons.download_outlined),
              onPressed: () => unawaited(_download(pack)),
            ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final state = ref.watch(wordTimingPacksProvider);
    if (widget.everyLanguage) {
      return SettingsPageFrame(
        title: l10n.wordTimingLanguages,
        slivers: [
          SliverToBoxAdapter(
            child: SettingsGroup(
              connected: true,
              children: [for (final pack in wordTimingPacks) _row(pack, state)],
            ),
          ),
        ],
      );
    }
    final shown = [
      for (final (index, pack) in wordTimingPacks.indexed)
        if (index < _first ||
            state.has(pack) ||
            state.loading.containsKey(pack.id))
          pack,
    ];
    return SettingsPageFrame(
      title: l10n.wordTimingTitle,
      slivers: [
        SliverToBoxAdapter(
          child: SettingsGroup(
            connected: true,
            children: [
              const _PictureRow(),
              SettingsSwitchItem(
                key: const ValueKey('word-timing-automatic'),
                icon: Icons.graphic_eq,
                title: l10n.wordTimingAuto,
                subtitle: l10n.wordTimingAutoInfo,
                value: ref.watch(
                  settingsProvider.select((s) => s.lyricsTimeWords),
                ),
                onChanged: ref
                    .read(settingsProvider.notifier)
                    .setLyricsTimeWords,
              ),
            ],
          ),
        ),
        SliverToBoxAdapter(
          child: SettingsSectionHeader(title: l10n.wordTimingLanguages),
        ),
        SliverToBoxAdapter(
          child: SettingsGroup(
            connected: true,
            children: [
              for (final pack in shown) _row(pack, state),
              SettingsItem(
                key: const ValueKey('word-timing-more-languages'),
                icon: Icons.more_horiz,
                title: l10n.wordTimingMoreLanguages,
                onTap: () => pushPage<void>(
                  context,
                  (_) => const WordTimingSettingsPage(everyLanguage: true),
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }
}

class _PictureRow extends StatelessWidget with SettingsDrawing {
  const _PictureRow();

  @override
  Widget build(BuildContext context) => Padding(
    padding: EdgeInsets.symmetric(
      horizontal: context.tokens.rowPaddingH,
      vertical: context.tokens.gapXl,
    ),
    child: Center(
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: settingsDrawingMaxWidth),
        child: const WordTimingPicture(),
      ),
    ),
  );
}
