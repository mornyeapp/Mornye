import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mornye/l10n/l10n.dart';
import 'package:mornye/providers/music_player_provider.dart';
import 'package:mornye/widgets/app_bottom_sheet.dart';
import 'package:mornye/widgets/player_kinds/player_kind_state.dart';
import 'package:mornye/widgets/settings_group.dart';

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
        onJumped: () => Navigator.of(sheetContext).maybePop(),
      ),
    );

/// The chapter list of the sheet, also the desktop Now Playing side panel.
class PlayerChaptersList extends ConsumerWidget {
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
  Widget build(BuildContext context, WidgetRef ref) {
    final chapters = ref.watch(playerChaptersProvider);
    final current = ref.watch(playerChapterIndexProvider);
    final l10n = context.l10n;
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
              onTap: () async {
                await ref
                    .read(musicPlayerControllerProvider)
                    .skipToChapter(index);
                onJumped?.call();
              },
            );
          },
        ),
      ],
    );
  }
}
