import 'dart:math' as math;

import 'package:cupertino_ui/cupertino_ui.dart' show CupertinoIcons;
import 'package:material_ui/material_ui.dart';
import 'package:mornye/l10n/l10n.dart';
import 'package:mornye/providers/audiobook_provider.dart';
import 'package:mornye/theme/app_tokens.dart';
import 'package:mornye/theme/mornye_theme.dart';
import 'package:mornye/utils/desktop_platform.dart';
import 'package:mornye/widgets/animation_utils.dart';
import 'package:mornye/widgets/app_icon.dart';
import 'package:mornye/widgets/app_progress_indicator.dart';
import 'package:mornye/widgets/cached_cover_image.dart';
import 'package:mornye/widgets/radio/radio_common.dart'
    show MediaSectionHeading;
import 'package:mornye/widgets/radio/radio_station_logo.dart'
    show nameMarkColor;
import 'package:mornye/widgets/settings_group.dart'
    show materialRefreshedLayout;

/// A listening length in words: "3 h 12 min", "3 h", or "42 min" under an
/// hour.
String audiobookLength(BuildContext context, Duration length) {
  final minutes = (length.inSeconds / 60).round();
  if (minutes < 60) return context.l10n.audiobookMinutes(math.max(minutes, 1));
  if (minutes % 60 == 0) return context.l10n.profileHours('${minutes ~/ 60}');
  return context.l10n.audiobookHoursMinutes(minutes ~/ 60, minutes % 60);
}

/// A place inside a file as a clock: "1:02:03", or "2:03" under an hour.
String audiobookClock(Duration position) {
  final seconds = position.inSeconds;
  final hours = seconds ~/ 3600;
  final minutes = (seconds % 3600) ~/ 60;
  final rest = (seconds % 60).toString().padLeft(2, '0');
  if (hours == 0) return '$minutes:$rest';
  return '$hours:${minutes.toString().padLeft(2, '0')}:$rest';
}

/// The glyph of audiobooks, wherever a book has no cover or a page no book.
IconData audiobookIcon({required bool mornye}) =>
    mornye ? CupertinoIcons.book : Icons.auto_stories_outlined;

/// A book's cover, or its title on a colour for a book without one.
class AudiobookCover extends StatelessWidget {
  const AudiobookCover({
    super.key,
    required this.book,
    required this.size,
    this.radius,
  });

  final Audiobook book;
  final double size;

  /// The thumbnail radius when null.
  final double? radius;

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    final cover = book.coverPath;
    return ClipRRect(
      borderRadius: BorderRadius.circular(radius ?? context.tokens.radiusThumb),
      child: SizedBox.square(
        dimension: size,
        child: cover == null
            ? AudiobookTitleCover(book: book, size: size)
            : settledDecodeLayout(
                (context, square) => LocalOrNetworkCoverImage(
                  url: cover,
                  localCacheWidth:
                      (square.maxWidth * MediaQuery.devicePixelRatioOf(context))
                          .round(),
                  placeholder: (_) =>
                      ColoredBox(color: colorScheme.surfaceContainerHighest),
                ),
              ),
      ),
    );
  }
}

/// The cover of a book that has none: its title on a colour of its own, or
/// the book glyph where a title has no room.
class AudiobookTitleCover extends StatelessWidget {
  const AudiobookTitleCover({super.key, required this.book, this.size});

  final Audiobook book;

  /// The side when the parent does not know it; its own width when null.
  final double? size;

  /// A smaller cover stands beside the title already.
  static const _titleFrom = 88.0;

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, constraints) {
      final size = this.size ?? constraints.maxWidth;
      return ColoredBox(
        color: nameMarkColor(book.id),
        child: size < _titleFrom
            ? Center(
                child: AppIcon.adaptive(
                  audiobookIcon(mornye: context.isMornye),
                  size: size * 0.42,
                  color: Colors.white,
                ),
              )
            : Padding(
                padding: EdgeInsets.all(size * 0.1),
                child: Align(
                  alignment: AlignmentDirectional.topStart,
                  child: ExcludeSemantics(
                    child: Text(
                      book.title,
                      maxLines: 4,
                      overflow: TextOverflow.ellipsis,
                      textScaler: TextScaler.noScaling,
                      style: Theme.of(context).textTheme.titleLarge?.copyWith(
                        color: Colors.white,
                        fontSize: (size * 0.12).clamp(13.0, 34.0),
                        height: 1.15,
                        fontWeight: FontWeight.w700,
                        letterSpacing: 0,
                      ),
                    ),
                  ),
                ),
              ),
      );
    },
  );
}

/// The thin line that shows how far a book or file is heard.
class AudiobookProgressLine extends StatelessWidget {
  const AudiobookProgressLine({super.key, required this.fraction});

  final double fraction;

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    final value = fraction.clamp(0.0, 1.0);
    return AppProgressIndicator.linear(
      value: value,
      wavy: false,
      minHeight: 4,
      borderRadius: BorderRadius.circular(2),
      // The refreshed look takes the episode line's neutral track.
      trackColor: context.isMornye || materialRefreshedLayout(context)
          ? colorScheme.onSurface.withValues(alpha: 0.12)
          : colorScheme.secondaryContainer,
      semanticsLabel: context.l10n.audiobookListened((value * 100).round()),
    );
  }
}

/// The quiet mark of a finished book: a check and the word.
class AudiobookFinishedMark extends StatelessWidget {
  const AudiobookFinishedMark({super.key});

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final color = theme.colorScheme.onSurfaceVariant;
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        AppIcon.adaptive(Icons.check_circle_outline, size: 14, color: color),
        const SizedBox(width: 4),
        Flexible(
          child: Text(
            context.l10n.audiobookFinished,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: theme.textTheme.bodySmall?.copyWith(color: color),
          ),
        ),
      ],
    );
  }
}

/// A section title over a list of the audiobook pages, set where the
/// Library sets its titles above a run of rows.
class AudiobookSectionTitle extends StatelessWidget {
  const AudiobookSectionTitle({
    super.key,
    required this.title,
    required this.inset,
    this.trailing,
    this.start,
  });

  final String title;

  /// The page's own side inset ([wideListInset]).
  final double inset;
  final Widget? trailing;

  /// The title's start edge on a Mornye computer, when not set by [inset].
  final double? start;

  @override
  Widget build(BuildContext context) {
    final tokens = context.tokens;
    if (context.isMornye && isDesktopPlatform) return _desktop(context);
    // The refreshed look sets it as the Radio tab's other headings.
    if (materialRefreshedLayout(context)) {
      return MediaSectionHeading(title: title, trailing: trailing);
    }
    final start = (context.isMornye ? 20.0 : tokens.gapLg + 4) + inset;
    return Padding(
      padding: EdgeInsetsDirectional.fromSTEB(
        start,
        tokens.gapLg,
        (trailing == null ? start : tokens.gapSm + inset),
        tokens.gapSm,
      ),
      child: Row(
        children: [
          Expanded(
            child: Semantics(
              header: true,
              child: Text(
                title,
                style: Theme.of(
                  context,
                ).textTheme.titleLarge?.copyWith(fontWeight: FontWeight.bold),
              ),
            ),
          ),
          ?trailing,
        ],
      ),
    );
  }

  /// A 15 pt heading as the shelves' on a computer.
  Widget _desktop(BuildContext context) {
    final theme = Theme.of(context);
    final start = this.start ?? 20 + inset;
    return Padding(
      padding: EdgeInsetsDirectional.fromSTEB(start, 26, start, 8),
      child: Row(
        children: [
          Expanded(
            child: Semantics(
              header: true,
              child: Text(
                title,
                style: theme.textTheme.titleMedium?.copyWith(
                  fontSize: 15,
                  fontWeight: FontWeight.w600,
                  color: theme.colorScheme.onSurface,
                ),
              ),
            ),
          ),
          ?trailing,
        ],
      ),
    );
  }
}

/// The cell size of the book grid in [width]: covers of up to about 180,
/// two across at least, as in the Library album grid.
({int columns, double extent, double spacing}) audiobookGridGeometry(
  BuildContext context,
  double width,
) {
  final spacing = context.isMornye ? 20.0 : 12.0;
  final columns = math.max(2, (width / (180 + spacing)).ceil());
  final extent = (width - spacing * (columns - 1)) / columns;
  return (columns: columns, extent: extent, spacing: spacing);
}

/// The corners of a cover in the book grid: 16 in the refreshed Material
/// look, as the other shelf and grid covers there.
double audiobookGridRadius(BuildContext context) => context.isMornye
    ? 8
    : materialRefreshedLayout(context)
    ? 16
    : context.tokens.radiusCover;

/// The height of a grid cell's text under its cover: title, author and the
/// progress line or finished mark.
double audiobookGridTextHeight(BuildContext context) {
  final scaler = MediaQuery.textScalerOf(context);
  if (context.isMornye && isDesktopPlatform) {
    // Two 12 pt caption lines on 15 pt, as under the shelf covers.
    return 7 + scaler.scale(15) * 2 + 6 + scaler.scale(18);
  }
  return 8 + scaler.scale(24) + scaler.scale(20) + 6 + scaler.scale(18);
}

/// The book grid while the books load: covers with their two lines.
class AudiobookGridSkeleton extends StatelessWidget {
  const AudiobookGridSkeleton({super.key, required this.gutter, this.rows = 2});

  final double gutter;
  final int rows;

  @override
  Widget build(BuildContext context) {
    final scaler = MediaQuery.textScalerOf(context);
    return ExcludeSemantics(
      child: Padding(
        padding: EdgeInsets.symmetric(horizontal: gutter),
        child: LayoutBuilder(
          builder: (context, constraints) {
            final grid = audiobookGridGeometry(context, constraints.maxWidth);
            final radius = audiobookGridRadius(context);
            return ShimmerLoading(
              child: Column(
                children: [
                  for (var row = 0; row < rows; row++)
                    Padding(
                      padding: const EdgeInsets.only(bottom: 16),
                      child: Row(
                        spacing: grid.spacing,
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          for (var column = 0; column < grid.columns; column++)
                            Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                SkeletonBox(
                                  width: grid.extent,
                                  height: grid.extent,
                                  borderRadius: radius,
                                ),
                                const SizedBox(height: 10),
                                SkeletonBox(
                                  width:
                                      grid.extent * (0.6 + (column % 3) * 0.1),
                                  height: scaler.scale(14),
                                  borderRadius: 4,
                                ),
                                const SizedBox(height: 6),
                                SkeletonBox(
                                  width: grid.extent * 0.4,
                                  height: scaler.scale(12),
                                  borderRadius: 4,
                                ),
                              ],
                            ),
                        ],
                      ),
                    ),
                ],
              ),
            );
          },
        ),
      ),
    );
  }
}
