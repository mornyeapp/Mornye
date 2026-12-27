import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mornye/l10n/l10n.dart';
import 'package:mornye/providers/music_player_provider.dart';
import 'package:mornye/theme/mornye_theme.dart';
import 'package:mornye/utils/desktop_platform.dart';
import 'package:mornye/widgets/app_bottom_sheet.dart';
import 'package:mornye/widgets/desktop/desktop_sheet_controls.dart'
    show DesktopSheetChoiceRow;
import 'package:mornye/widgets/player_kinds/player_kind_state.dart';
import 'package:mornye/widgets/settings_group.dart';
import 'package:mornye/widgets/sheet_choice_settle.dart';

/// [chapter]'s title, or "Chapter n" when it has none.
String playerChapterTitle(
  AppLocalizations l10n,
  MediaChapter chapter,
  int index,
) {
  final title = chapter.title.trim();
  return title.isEmpty ? l10n.playerChapterNumber(index + 1) : title;
}

/// Opens the chapters of the playing episode or audiobook file: each with
/// its start time, the playing one marked; a tap jumps there.
Future<void> showPlayerChaptersSheet(BuildContext context) =>
    showAppScrollableBottomSheet<void>(
      context: context,
      title: context.l10n.playerChapters,
      builder: (sheetContext, controller) => PlayerChaptersList(
        controller: controller,
        // As a page of a menu too it closes the whole sheet.
        onJumped: () => Navigator.of(sheetContext).pop(),
        // A computer's rows line up with the panel's title.
        padding: sheetContext.isMornye && isDesktopPlatform
            ? const EdgeInsets.fromLTRB(24, 0, 24, 16)
            : const EdgeInsets.fromLTRB(16, 0, 16, 16),
      ),
    );

/// The chapter list of the sheet, also the desktop Now Playing side panel.
class PlayerChaptersList extends ConsumerStatefulWidget {
  const PlayerChaptersList({
    super.key,
    this.controller,
    this.onJumped,
    this.padding = const EdgeInsets.fromLTRB(16, 0, 16, 16),
  });

  final ScrollController? controller;

  /// Called after a tap moved playback, as to close the sheet.
  final VoidCallback? onJumped;
  final EdgeInsetsGeometry padding;

  @override
  ConsumerState<PlayerChaptersList> createState() => _PlayerChaptersListState();
}

class _PlayerChaptersListState extends ConsumerState<PlayerChaptersList>
    with SingleTickerProviderStateMixin, SheetChoiceSettle {
  /// The chapter tapped, checked until playback reports a chapter.
  int? _chosen;

  /// Jumps to [index]. In Material its check moves at once and the sheet
  /// closes once it has settled and playback has moved.
  void _jump(int index) {
    if (choiceSettling) return;
    final skip = ref.read(musicPlayerControllerProvider).skipToChapter(index);
    settleThen(() async {
      await skip;
      if (mounted) widget.onJumped?.call();
    }, show: () => _chosen = index);
  }

  @override
  Widget build(BuildContext context) {
    final controller = widget.controller;
    final padding = widget.padding;
    final chapters = ref.watch(playerChaptersProvider);
    ref.listen(playerChapterIndexProvider, (_, _) {
      if (_chosen != null) setState(() => _chosen = null);
    });
    final current = _chosen ?? ref.watch(playerChapterIndexProvider);
    final l10n = context.l10n;
    if (context.isMornye && isDesktopPlatform) {
      // A computer lists chapters as small rows: title, time, a check.
      return ListView.builder(
        key: const ValueKey('player-chapters-list'),
        controller: controller,
        shrinkWrap: true,
        padding: padding,
        itemCount: chapters.length,
        itemBuilder: (context, index) {
          final chapter = chapters[index];
          return DesktopSheetChoiceRow(
            key: ValueKey('player-chapter-$index'),
            label: playerChapterTitle(l10n, chapter, index),
            selected: index == current,
            rule: index < chapters.length - 1,
            trailing: Text(
              formatPlayerClock(chapter.start.inSeconds),
              style: TextStyle(
                fontSize: 11,
                color: Theme.of(context).colorScheme.onSurfaceVariant,
                fontFeatures: const [FontFeature.tabularFigures()],
              ),
            ),
            onTap: () => _jump(index),
          );
        },
      );
    }
    return CustomScrollView(
      key: const ValueKey('player-chapters-list'),
      controller: controller,
      shrinkWrap: true,
      slivers: [
        SliverSettingsGroup(
          margin: padding,
          itemCount: chapters.length,
          itemBuilder: (context, index) {
            final chapter = chapters[index];
            final playing = index == current;
            return SettingsItem(
              key: ValueKey('player-chapter-$index'),
              title: playerChapterTitle(l10n, chapter, index),
              subtitle: formatPlayerClock(chapter.start.inSeconds),
              selected: playing,
              trailing: SettingsChoiceMark(selected: playing),
              showDivider: index < chapters.length - 1,
              onTap: () => _jump(index),
            );
          },
        ),
      ],
    );
  }
}
