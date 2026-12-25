import 'package:material_ui/material_ui.dart';
import 'package:mornye/theme/app_tokens.dart';
import 'package:mornye/widgets/app_bottom_sheet.dart';
import 'package:mornye/widgets/app_icon.dart';
import 'package:mornye/widgets/audio_quality_badges.dart';
import 'package:mornye/widgets/cached_cover_image.dart';
import 'package:mornye/widgets/settings_group.dart';
import 'package:mornye/widgets/track_card.dart' show connectedRunTitleInset;

/// The song a refreshed Material sheet acts on: a 52dp cover, the title on
/// up to two lines with its explicit mark, and the artist under it.
class SongSheetHeader extends StatelessWidget {
  const SongSheetHeader({
    super.key,
    required this.title,
    this.artist,
    this.coverUrl,
    this.explicit = false,
    this.wrapCover,
  });

  static const double coverSize = 52;

  final String title;

  /// The line under the title; plain text takes the supporting style.
  final Widget? artist;
  final String? coverUrl;
  final bool explicit;

  /// Wraps the cover, for a long press that saves it.
  final Widget Function(Widget cover)? wrapCover;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;
    final url = coverUrl;
    final placeholder = Container(
      width: coverSize,
      height: coverSize,
      color: colorScheme.surfaceContainerHighest,
      child: AppIcon(Icons.music_note, color: colorScheme.onSurfaceVariant),
    );
    final cover = ClipRRect(
      borderRadius: BorderRadius.circular(10),
      child: url != null && url.isNotEmpty
          ? CachedCoverImage(
              imageUrl: url,
              width: coverSize,
              height: coverSize,
              errorWidget: (_, _, _) => placeholder,
            )
          : placeholder,
    );
    final artist = this.artist;
    return Padding(
      padding: const EdgeInsets.fromLTRB(
        connectedRunTitleInset,
        8,
        connectedRunTitleInset,
        12,
      ),
      child: Row(
        children: [
          wrapCover?.call(cover) ?? cover,
          const SizedBox(width: 14),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                ExplicitTrackTitle(
                  title: title,
                  explicit: explicit,
                  style: theme.textTheme.titleMedium?.copyWith(
                    fontWeight: FontWeight.w700,
                  ),
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                ),
                if (artist != null) ...[
                  const SizedBox(height: 2),
                  DefaultTextStyle.merge(
                    style: theme.textTheme.bodyMedium?.copyWith(
                      color: colorScheme.onSurfaceVariant,
                    ),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    child: artist,
                  ),
                ],
              ],
            ),
          ),
        ],
      ),
    );
  }
}

/// Insets [child] as the sheet's connected groups are, for a box that is not
/// a group, such as an inline empty state.
class SheetGroupInset extends StatelessWidget {
  const SheetGroupInset({super.key, required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, constraints) => Padding(
      padding: EdgeInsets.symmetric(
        horizontal: settingsHorizontalInset(context, constraints.maxWidth),
      ),
      child: child,
    ),
  );
}

/// A refreshed Material sheet of actions on one song: the handle, [header]
/// held in place, then [groups] of rows, each a connected group, scrolling
/// under it with [scrollController].
class SongActionSheet extends StatelessWidget {
  const SongActionSheet({
    super.key,
    required this.header,
    required this.groups,
    this.lead = const [],
    this.scrollController,
  });

  final Widget header;

  /// What stands over the groups and scrolls with them, such as buttons.
  final List<Widget> lead;
  final List<List<Widget>> groups;
  final ScrollController? scrollController;

  @override
  Widget build(BuildContext context) {
    final tokens = context.tokens;
    return SafeArea(
      top: false,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          const AppSheetHandle(),
          header,
          Flexible(
            child: SingleChildScrollView(
              controller: scrollController,
              padding: EdgeInsets.only(bottom: tokens.gapLg),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  ...lead,
                  for (final (index, rows) in groups.indexed) ...[
                    if (index > 0) SizedBox(height: tokens.gapSm),
                    SettingsGroup(connected: true, children: rows),
                  ],
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}
