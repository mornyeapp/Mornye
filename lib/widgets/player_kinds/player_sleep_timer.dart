import 'package:material_ui/material_ui.dart';
import 'package:mornye/l10n/l10n.dart';
import 'package:mornye/providers/music_player_provider.dart';
import 'package:mornye/theme/mornye_theme.dart';
import 'package:mornye/utils/desktop_platform.dart';
import 'package:mornye/widgets/app_bottom_sheet.dart';
import 'package:mornye/widgets/app_icon.dart';
import 'package:mornye/widgets/app_snack_bar.dart';
import 'package:mornye/widgets/desktop/desktop_sheet_controls.dart';
import 'package:mornye/widgets/player_kinds/player_kind_state.dart';
import 'package:mornye/widgets/settings_group.dart';

/// "End of song", "End of episode" or "End of this part" for [kind].
String _endOfItem(AppLocalizations l10n, MediaKind kind) => switch (kind) {
  MediaKind.episode => l10n.playerSleepEndOfEpisode,
  MediaKind.book => l10n.playerSleepEndOfPart,
  _ => l10n.nowPlayingSleepTimerEndOfSong,
};

/// When a running sleep timer stops playback, or null without one. Songs
/// keep the wording they had.
String? playerSleepTimerSubtitle(
  BuildContext context,
  MusicPlayerController controller, {
  MediaKind kind = MediaKind.song,
}) {
  final l10n = context.l10n;
  if (controller.sleepTimerMode == SleepTimerMode.endOfChapter) {
    return l10n.playerSleepEndOfChapterActive;
  }
  if (controller.sleepAtEndOfSong) {
    return switch (kind) {
      MediaKind.episode => l10n.playerSleepEndOfEpisodeActive,
      MediaKind.book => l10n.playerSleepEndOfPartActive,
      _ => l10n.nowPlayingSleepTimerEndOfSongActive,
    };
  }
  final endsAt = controller.sleepTimerEndsAt;
  if (endsAt == null) return null;
  return l10n.nowPlayingSleepTimerActive(
    MaterialLocalizations.of(
      context,
    ).formatTimeOfDay(TimeOfDay.fromDateTime(endsAt)),
  );
}

/// The sleep timer choices for [kind]: timed stops for every kind, the end
/// of the item where the player can stop there (not a station), and the end
/// of the chapter when the item has [chapters]. The active choice is marked.
Future<void> showPlayerSleepTimerSheet(
  BuildContext context,
  MusicPlayerController controller,
  ColorScheme colorScheme, {
  MediaKind kind = MediaKind.song,
  bool chapters = false,
}) async {
  const durations = [15, 30, 45, 60];
  final mode = controller.sleepTimerMode;
  final endOfChapter = mode == SleepTimerMode.endOfChapter;
  final endOfItem = controller.sleepAtEndOfSong && !endOfChapter;
  final isActive = controller.sleepTimerEndsAt != null || endOfItem;
  final offersItemEnd = !kind.isLive && controller.canSleepAtItemEnd;
  final offersChapterEnd = kind.isSpoken && chapters;
  final active = isActive || endOfChapter;
  final selection = await showAppBottomSheet<String>(
    context: context,
    useRootNavigator: true,
    backgroundColor: colorScheme.surfaceContainerHigh,
    title: context.l10n.nowPlayingSleepTimer,
    subtitle: playerSleepTimerSubtitle(context, controller, kind: kind),
    maxHeightFactor: 0.85,
    builder: (sheetContext) {
      final l10n = sheetContext.l10n;
      if (sheetContext.isMornye && isDesktopPlatform) {
        // A computer lists the choices as small ruled rows with gray glyphs.
        final gray = Theme.of(sheetContext).colorScheme.onSurfaceVariant;
        Widget glyph(IconData icon) =>
            AppIcon.adaptive(icon, size: 16, color: gray);
        void choose(String value) => Navigator.of(sheetContext).pop(value);
        return SingleChildScrollView(
          padding: const EdgeInsets.fromLTRB(24, 0, 24, 16),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              for (final minutes in durations)
                DesktopSheetChoiceRow.action(
                  key: ValueKey('sleep-timer-$minutes'),
                  label: l10n.nowPlayingSleepTimerMinutes(minutes),
                  leading: glyph(Icons.timer_outlined),
                  rule:
                      offersItemEnd ||
                      offersChapterEnd ||
                      active ||
                      minutes != durations.last,
                  onTap: () => choose('$minutes'),
                ),
              if (offersItemEnd)
                DesktopSheetChoiceRow(
                  key: const ValueKey('sleep-timer-item-end'),
                  label: _endOfItem(l10n, kind),
                  leading: glyph(
                    kind.isSong
                        ? Icons.music_note_outlined
                        : Icons.bedtime_outlined,
                  ),
                  selected: endOfItem,
                  rule: offersChapterEnd || active,
                  onTap: () => choose('endOfSong'),
                ),
              if (offersChapterEnd)
                DesktopSheetChoiceRow(
                  key: const ValueKey('sleep-timer-chapter-end'),
                  label: l10n.playerSleepEndOfChapter,
                  leading: glyph(Icons.format_list_numbered),
                  selected: endOfChapter,
                  rule: active,
                  onTap: () => choose('endOfChapter'),
                ),
              if (active)
                DesktopSheetChoiceRow.action(
                  key: const ValueKey('sleep-timer-off'),
                  label: l10n.nowPlayingSleepTimerOff,
                  leading: glyph(Icons.timer_off_outlined),
                  rule: false,
                  onTap: () => choose('off'),
                ),
            ],
          ),
        );
      }
      return SingleChildScrollView(
        padding: const EdgeInsets.only(bottom: 16),
        child: SettingsGroup(
          children: [
            for (final minutes in durations)
              SettingsItem(
                icon: Icons.timer_outlined,
                title: l10n.nowPlayingSleepTimerMinutes(minutes),
                trailing: const SettingsChoiceMark(selected: false),
                showDivider:
                    offersItemEnd ||
                    offersChapterEnd ||
                    active ||
                    minutes != durations.last,
                onTap: () => Navigator.of(sheetContext).pop('$minutes'),
              ),
            if (offersItemEnd)
              SettingsItem(
                icon: kind.isSong
                    ? Icons.music_note_outlined
                    : Icons.bedtime_outlined,
                title: _endOfItem(l10n, kind),
                selected: endOfItem,
                trailing: SettingsChoiceMark(selected: endOfItem),
                showDivider: offersChapterEnd || active,
                onTap: () => Navigator.of(sheetContext).pop('endOfSong'),
              ),
            if (offersChapterEnd)
              SettingsItem(
                icon: Icons.format_list_numbered,
                title: l10n.playerSleepEndOfChapter,
                selected: endOfChapter,
                trailing: SettingsChoiceMark(selected: endOfChapter),
                showDivider: active,
                onTap: () => Navigator.of(sheetContext).pop('endOfChapter'),
              ),
            if (active)
              SettingsItem(
                icon: Icons.timer_off_outlined,
                title: l10n.nowPlayingSleepTimerOff,
                // An action that closes the sheet, not a page.
                trailing: const SizedBox.shrink(),
                showDivider: false,
                onTap: () => Navigator.of(sheetContext).pop('off'),
              ),
          ],
        ),
      );
    },
  );
  if (!context.mounted || selection == null) return;
  final l10n = context.l10n;
  void confirm(String text) => showAppSnackBar(context, content: Text(text));

  switch (selection) {
    case 'off':
      controller.cancelSleepTimer();
      confirm(l10n.nowPlayingSleepTimerCancelled);
    case 'endOfSong':
      controller.setSleepTimerEndOfSong();
      confirm(switch (kind) {
        MediaKind.episode => l10n.playerSleepEndOfEpisodeSet,
        MediaKind.book => l10n.playerSleepEndOfPartSet,
        _ => l10n.nowPlayingSleepTimerEndOfSongSet,
      });
    case 'endOfChapter':
      controller.setSleepTimerEndOfChapter();
      confirm(l10n.playerSleepEndOfChapterSet);
    default:
      final minutes = int.tryParse(selection);
      if (minutes == null) return;
      controller.setSleepTimer(Duration(minutes: minutes));
      confirm(
        l10n.nowPlayingSleepTimerSet(l10n.nowPlayingSleepTimerMinutes(minutes)),
      );
  }
}
