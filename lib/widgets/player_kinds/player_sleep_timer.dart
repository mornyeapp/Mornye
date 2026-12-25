import 'package:material_ui/material_ui.dart';
import 'package:mornye/l10n/l10n.dart';
import 'package:mornye/providers/music_player_provider.dart';
import 'package:mornye/theme/app_tokens.dart';
import 'package:mornye/theme/mornye_theme.dart';
import 'package:mornye/utils/desktop_platform.dart';
import 'package:mornye/widgets/app_bottom_sheet.dart';
import 'package:mornye/widgets/app_icon.dart';
import 'package:mornye/widgets/app_snack_bar.dart';
import 'package:mornye/widgets/desktop/desktop_sheet_controls.dart';
import 'package:mornye/widgets/player_kinds/player_kind_state.dart';
import 'package:mornye/widgets/settings_group.dart';
import 'package:mornye/widgets/sheet_choice_settle.dart';
import 'package:mornye/widgets/sleep_timer/sleep_flower.dart';
import 'package:mornye/widgets/sleep_timer/sleep_timer_sheet.dart';

/// "End of song", "End of episode" or "End of this part" for [kind].
String playerSleepEndOfItem(AppLocalizations l10n, MediaKind kind) =>
    switch (kind) {
      MediaKind.episode => l10n.playerSleepEndOfEpisode,
      MediaKind.book => l10n.playerSleepEndOfPart,
      _ => l10n.nowPlayingSleepTimerEndOfSong,
    };

/// "Playback pauses when this song ends", in [kind]'s words.
String playerSleepItemEndSet(AppLocalizations l10n, MediaKind kind) =>
    switch (kind) {
      MediaKind.episode => l10n.playerSleepEndOfEpisodeSet,
      MediaKind.book => l10n.playerSleepEndOfPartSet,
      _ => l10n.nowPlayingSleepTimerEndOfSongSet,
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
    MaterialLocalizations.of(context).formatTimeOfDay(
      TimeOfDay.fromDateTime(endsAt),
      alwaysUse24HourFormat: MediaQuery.alwaysUse24HourFormatOf(context),
    ),
  );
}

/// The sleep timer choices for [kind]: timed stops for every kind, the end
/// of the item where the player can stop there (not a station), and the end
/// of the chapter when the item has [chapters]. The active choice is marked.
/// Material phones and tablets show them around a flower
/// ([showSleepFlowerSheet]), everything else as a list.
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
  if (sleepFlowerLayout(context)) {
    return showSleepFlowerSheet(
      context,
      controller,
      colorScheme,
      kind: kind,
      offersItemEnd: offersItemEnd,
      offersChapterEnd: offersChapterEnd,
    );
  }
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
                  label: playerSleepEndOfItem(l10n, kind),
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
      return _SleepTimerChoices(
        durations: durations,
        kind: kind,
        offersItemEnd: offersItemEnd,
        offersChapterEnd: offersChapterEnd,
        active: active,
        chosen: endOfItem
            ? 'endOfSong'
            : endOfChapter
            ? 'endOfChapter'
            : null,
        onChosen: (value) => Navigator.of(sheetContext).pop(value),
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
      confirm(playerSleepItemEndSet(l10n, kind));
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

/// The sheet's rows. In the Material style the chosen row takes the check
/// before the sheet closes, and turning the timer off stands in its own box.
class _SleepTimerChoices extends StatefulWidget {
  const _SleepTimerChoices({
    required this.durations,
    required this.kind,
    required this.offersItemEnd,
    required this.offersChapterEnd,
    required this.active,
    required this.chosen,
    required this.onChosen,
  });

  final List<int> durations;
  final MediaKind kind;
  final bool offersItemEnd;
  final bool offersChapterEnd;
  final bool active;

  /// The running choice: 'endOfSong', 'endOfChapter' or null.
  final String? chosen;
  final ValueChanged<String> onChosen;

  @override
  State<_SleepTimerChoices> createState() => _SleepTimerChoicesState();
}

class _SleepTimerChoicesState extends State<_SleepTimerChoices>
    with SingleTickerProviderStateMixin, SheetChoiceSettle {
  late String? _chosen = widget.chosen;

  void _choose(String value) => settleThen(
    () => widget.onChosen(value),
    show: () => _chosen = value == 'off' ? null : value,
  );

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final kind = widget.kind;
    final durations = widget.durations;
    final offersItemEnd = widget.offersItemEnd;
    final offersChapterEnd = widget.offersChapterEnd;
    final active = widget.active;
    final endOfItem = _chosen == 'endOfSong';
    final endOfChapter = _chosen == 'endOfChapter';
    final refreshed = materialRefreshedLayout(context);
    final off = SettingsItem(
      icon: Icons.timer_off_outlined,
      title: l10n.nowPlayingSleepTimerOff,
      // An action that closes the sheet, not a page.
      trailing: const SizedBox.shrink(),
      showDivider: false,
      onTap: () => _choose('off'),
    );
    final choices = SettingsGroup(
      children: [
        for (final minutes in durations)
          SettingsItem(
            icon: Icons.timer_outlined,
            title: l10n.nowPlayingSleepTimerMinutes(minutes),
            selected: refreshed ? _chosen == '$minutes' : null,
            trailing: SettingsChoiceMark(selected: _chosen == '$minutes'),
            showDivider:
                offersItemEnd ||
                offersChapterEnd ||
                active ||
                minutes != durations.last,
            onTap: () => _choose('$minutes'),
          ),
        if (offersItemEnd)
          SettingsItem(
            icon: kind.isSong
                ? Icons.music_note_outlined
                : Icons.bedtime_outlined,
            title: playerSleepEndOfItem(l10n, kind),
            selected: endOfItem,
            trailing: SettingsChoiceMark(selected: endOfItem),
            showDivider: offersChapterEnd || active,
            onTap: () => _choose('endOfSong'),
          ),
        if (offersChapterEnd)
          SettingsItem(
            icon: Icons.format_list_numbered,
            title: l10n.playerSleepEndOfChapter,
            selected: endOfChapter,
            trailing: SettingsChoiceMark(selected: endOfChapter),
            showDivider: active,
            onTap: () => _choose('endOfChapter'),
          ),
        if (active && !refreshed) off,
      ],
    );
    return SingleChildScrollView(
      padding: const EdgeInsets.only(bottom: 16),
      child: !refreshed || !active
          ? choices
          : Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                choices,
                SizedBox(height: context.tokens.gapSm),
                SettingsGroup(children: [off]),
              ],
            ),
    );
  }
}
