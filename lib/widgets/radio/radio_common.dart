import 'dart:math' as math;

import 'package:flutter/foundation.dart' show listEquals;
import 'package:flutter/rendering.dart' show OverflowBoxFit;
import 'package:material_ui/material_ui.dart';
import 'package:mornye/l10n/l10n.dart';
import 'package:mornye/providers/radio_provider.dart';
import 'package:mornye/theme/app_motion.dart';
import 'package:mornye/theme/app_tokens.dart';
import 'package:mornye/theme/mornye_theme.dart';
import 'package:mornye/utils/adaptive_layout.dart';
import 'package:mornye/utils/desktop_platform.dart';
import 'package:mornye/widgets/animation_utils.dart';
import 'package:mornye/widgets/app_icon.dart';
import 'package:mornye/widgets/desktop/desktop_media_row.dart'
    show DesktopMediaRowLayout;
import 'package:mornye/widgets/desktop/desktop_plain_row.dart'
    show DesktopPlainRow, desktopPlainRule;
import 'package:mornye/widgets/error_card.dart';
import 'package:mornye/widgets/expressive_button.dart';
import 'package:mornye/widgets/expressive_pressable.dart';
import 'package:mornye/widgets/settings_group.dart';
import 'package:mornye/widgets/sliver_layout_info_builder.dart';
import 'package:mornye/widgets/track_card.dart';
import 'package:mornye/widgets/tv_navigation.dart';

/// The start inset of a Live radio heading, in line with the row titles. The
/// refreshed Material look sets it at the large title's 24, as Home does.
double radioHeadingInset(BuildContext context) =>
    (materialRefreshedLayout(context)
        ? _phoneHeadingTextInset
        : connectedRunTitleInset) +
    radioPageInset(context);

/// Where a shelf of the Radio tab's pages starts: the page margin in the
/// refreshed Material look, the heading's inset elsewhere.
double radioShelfInset(BuildContext context) => materialRefreshedLayout(context)
    ? context.tokens.gapLg + radioPageInset(context)
    : radioHeadingInset(context);

/// The large title's margin, where a Material phone sets section headings.
const double _phoneHeadingTextInset = 24;

/// Gap above a section heading's text and from it to the content, on a
/// Material phone, as Home sets them.
const double _phoneSectionGap = 32;
const double _phoneHeadingGap = 12;

/// The style of a station, episode or book row: one box of a connected run
/// in the refreshed Material look, the collection row elsewhere.
TrackCardStyle mediaRowStyle(BuildContext context) =>
    materialRefreshedLayout(context)
    ? TrackCardStyle.filled
    : collectionTrackCardStyle(context);

/// The side of a media row's cover: 52 in the refreshed Material look.
double mediaRowCoverSize(BuildContext context) =>
    materialRefreshedLayout(context)
    ? materialRowCoverSize
    : context.tokens.coverList;

/// The corners of a media row's cover: 10 in the refreshed Material look.
BorderRadius mediaRowCoverRadius(BuildContext context) =>
    materialRefreshedLayout(context)
    ? BorderRadius.circular(materialRowCoverRadius)
    : context.tokens.borderRadiusThumb;

/// A page's search row, [row], held to a width you take in at a glance at
/// the start of a refreshed wide pane; elsewhere as it is.
Widget mediaSearchRowWidth(BuildContext context, Widget row) =>
    materialWideLayout(context)
    ? Align(
        alignment: AlignmentDirectional.centerStart,
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 600),
          child: row,
        ),
      )
    : row;

/// The side a pane of [width] needs before a run of media rows splits into
/// two columns side by side.
const double mediaRowColumnsWidth = 840;

/// How many columns of rows a refreshed Material pane of [width] holds.
int mediaRowColumns(BuildContext context, double width) =>
    materialWideLayout(context) && width >= mediaRowColumnsWidth ? 2 : 1;

/// [count] rows of one list as connected runs: one run on a phone or a
/// narrow pane, two runs side by side once the pane is wide. A short list
/// fills the first column before the second, so it still reads down; an
/// [across] list (a long or paged one) is built as it scrolls, two rows at
/// a time.
class MediaRowColumns extends StatelessWidget {
  const MediaRowColumns({
    super.key,
    required this.count,
    required this.itemBuilder,
    this.itemKey,
    this.inset = 0,
    this.across = false,
  });

  final int count;
  final IndexedWidgetBuilder itemBuilder;

  /// Keeps each row's element with its item as the list changes.
  final Key Function(int index)? itemKey;

  /// Space on both sides of the runs, past their own margin.
  final double inset;

  /// Two columns read across, row by row, and build lazily.
  final bool across;

  /// How far a column reaches under its neighbour's margin, so the runs
  /// stand the page margin apart, not twice it.
  static const double _columnBleed = 8;

  Widget _row(BuildContext context, int index, int at, int of) =>
      TrackCardSegment.at(
        key: itemKey?.call(index),
        index: at,
        count: of,
        child: itemBuilder(context, index),
      );

  /// Two halves of a [width] pane side by side, each reaching under the
  /// other's margin, so their runs stand the page margin apart.
  static Widget halves(double width, List<Widget> halves) => Row(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      for (final (column, half) in halves.indexed)
        Expanded(
          child: OverflowBox(
            fit: OverflowBoxFit.deferToChild,
            alignment: column == 0
                ? AlignmentDirectional.topStart
                : AlignmentDirectional.topEnd,
            minWidth: width / 2 + _columnBleed,
            maxWidth: width / 2 + _columnBleed,
            child: half,
          ),
        ),
    ],
  );

  @override
  Widget build(BuildContext context) => SliverPadding(
    padding: EdgeInsets.symmetric(horizontal: inset),
    sliver: SliverLayoutInfoBuilder<double>(
      select: (constraints) => constraints.crossAxisExtent,
      builder: (context, width) {
        if (mediaRowColumns(context, width) == 1) {
          return SliverList.builder(
            itemCount: count,
            itemBuilder: (context, index) => _row(context, index, index, count),
          );
        }
        if (across) {
          // Column 0 holds the even rows, column 1 the odd ones.
          final rows = (count + 1) ~/ 2;
          return SliverList.builder(
            itemCount: rows,
            itemBuilder: (context, row) => halves(width, [
              for (var column = 0; column < 2; column++)
                if (row * 2 + column < count)
                  _row(
                    context,
                    row * 2 + column,
                    row,
                    (count - column + 1) ~/ 2,
                  )
                else
                  const SizedBox.shrink(),
            ]),
          );
        }
        final perColumn = (count + 1) ~/ 2;
        return SliverToBoxAdapter(
          child: halves(width, [
            for (var column = 0; column < 2; column++)
              Column(
                children: [
                  for (
                    var index = column * perColumn;
                    index < math.min(count, (column + 1) * perColumn);
                    index++
                  )
                    _row(
                      context,
                      index,
                      index - column * perColumn,
                      math.min(perColumn, count - column * perColumn),
                    ),
                ],
              ),
          ]),
        );
      },
    ),
  );
}

/// A section heading of the Radio tab's pages and the media pages they
/// open. The refreshed Material look sets it as Home does: the large title's
/// margin, 32 above and 12 to the content, and a heading that opens the
/// whole list is a button ending in a chevron. Elsewhere it is a
/// [RadioSectionHeading].
class MediaSectionHeading extends StatelessWidget {
  const MediaSectionHeading({
    super.key,
    required this.title,
    this.onShowAll,
    this.trailing,
    this.inset,
    this.first = false,
  });

  final String title;
  final VoidCallback? onShowAll;
  final Widget? trailing;

  /// See [RadioSectionHeading.inset]; the refreshed look keeps the margin.
  final double? inset;

  /// See [RadioSectionHeading.first].
  final bool first;

  @override
  Widget build(BuildContext context) {
    if (!materialRefreshedLayout(context)) {
      return RadioSectionHeading(
        title: title,
        onShowAll: this.onShowAll,
        trailing: trailing,
        inset: inset,
        first: first,
      );
    }
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final tokens = context.tokens;
    final style = theme.textTheme.titleLarge?.copyWith(color: colors.onSurface);
    // How far the 48dp press area reaches past the line of text.
    final line = MediaQuery.textScalerOf(
      context,
    ).scale((style?.fontSize ?? 20) * (style?.height ?? 1.3));
    final slack = math.max(0.0, (tokens.minTouchTarget - line) / 2);
    final edge = tokens.gapLg + radioPageInset(context);
    final pad = _phoneHeadingTextInset - tokens.gapLg;
    final text = Text(
      title,
      maxLines: 1,
      overflow: TextOverflow.ellipsis,
      style: style,
    );
    final onShowAll = this.onShowAll;
    final Widget heading = onShowAll == null
        ? Padding(
            padding: EdgeInsetsDirectional.only(start: pad),
            child: text,
          )
        : ExpressivePressable.builder(
            builder: (context, pressed) => InkWell(
              onTap: onShowAll,
              onHighlightChanged: pressed,
              customBorder: const StadiumBorder(),
              child: ConstrainedBox(
                constraints: BoxConstraints(minHeight: tokens.minTouchTarget),
                child: Padding(
                  padding: EdgeInsetsDirectional.only(start: pad, end: pad / 2),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Flexible(child: text),
                      AppIcon.adaptive(
                        Icons.chevron_right,
                        size: 24,
                        color: colors.onSurfaceVariant,
                      ),
                    ],
                  ),
                ),
              ),
            ),
          );
    return Padding(
      padding: EdgeInsetsDirectional.fromSTEB(
        edge,
        first ? 0 : math.max(0.0, _phoneSectionGap - slack),
        // A trailing control's own target reaches to the page margin.
        trailing == null ? edge : radioPageInset(context) + tokens.gapSm,
        math.max(0.0, _phoneHeadingGap - slack),
      ),
      child: ConstrainedBox(
        constraints: BoxConstraints(minHeight: tokens.minTouchTarget),
        child: Row(
          children: [
            Expanded(
              child: Align(
                alignment: AlignmentDirectional.centerStart,
                child: onShowAll == null
                    ? Semantics(header: true, child: heading)
                    : Semantics(
                        button: true,
                        header: true,
                        label: context.l10n.searchShowAllCategory(title),
                        onTap: onShowAll,
                        excludeSemantics: true,
                        child: heading,
                      ),
              ),
            ),
            ?trailing,
          ],
        ),
      ),
    );
  }
}

/// How far a Mornye computer moves the Radio tab's pages in, lining them up
/// with Home's columns as the reference app does.
double radioDesktopShift(BuildContext context) =>
    context.isMornye && isDesktopPlatform ? 14 : 0;

/// The list inset of the Radio tab's pages.
double radioPageInset(BuildContext context) =>
    wideListInset(context) + radioDesktopShift(context);

/// Fades the genre choices over as the chosen country's own replace the
/// usual ones. Any other change shows at once.
class RadioGenreSwitcher extends StatefulWidget {
  const RadioGenreSwitcher({
    super.key,
    required this.genres,
    required this.child,
  });

  final List<String> genres;
  final Widget child;

  @override
  State<RadioGenreSwitcher> createState() => _RadioGenreSwitcherState();
}

class _RadioGenreSwitcherState extends State<RadioGenreSwitcher> {
  int _changes = 0;

  @override
  void didUpdateWidget(RadioGenreSwitcher oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (!listEquals(oldWidget.genres, widget.genres)) _changes++;
  }

  @override
  Widget build(BuildContext context) {
    final fade = AppMotion.effects(
      context,
      const AppMotionSpec(Duration.zero, Curves.linear),
    );
    return AnimatedSwitcher(
      duration: fade.duration,
      switchInCurve: fade.curve,
      switchOutCurve: fade.leaving,
      layoutBuilder: (current, previous) => Stack(
        alignment: AlignmentDirectional.topStart,
        children: [
          // The leaving choices take no room and no taps.
          for (final leaving in previous)
            Positioned(
              key: leaving.key,
              top: 0,
              left: 0,
              right: 0,
              child: IgnorePointer(child: ExcludeSemantics(child: leaving)),
            ),
          ?current,
        ],
      ),
      child: KeyedSubtree(key: ValueKey(_changes), child: widget.child),
    );
  }
}

/// A section title of the Radio tab's pages. A link to the whole list is the
/// Show all button in Material and a chevron after the title in Mornye, as
/// on the album pages' shelves. [trailing] sits at the end of the row.
class RadioSectionHeading extends StatelessWidget {
  const RadioSectionHeading({
    super.key,
    required this.title,
    this.onShowAll,
    this.trailing,
    this.inset,
    this.first = false,
  });

  final String title;
  final VoidCallback? onShowAll;
  final Widget? trailing;

  /// Null lines the title up with the row titles; Podcasts gives its own.
  final double? inset;

  /// Right under the large title, which leaves room enough above it.
  final bool first;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final mornye = context.isMornye;
    final inset = this.inset ?? radioHeadingInset(context);
    final heading = Text(
      title,
      maxLines: 2,
      overflow: TextOverflow.ellipsis,
      // Mornye sets these as Home sets its section titles.
      style: mornye
          ? theme.textTheme.titleMedium?.copyWith(
              color: colors.onSurface,
              fontSize: isDesktopPlatform ? 15 : null,
              fontWeight: FontWeight.w600,
            )
          : theme.textTheme.titleLarge?.copyWith(
              color: colors.onSurface,
              fontWeight: FontWeight.bold,
            ),
    );
    final onShowAll = this.onShowAll;
    Widget lead = Semantics(header: true, child: heading);
    Widget? end = trailing;
    if (onShowAll != null && mornye) {
      lead = Semantics(
        button: true,
        header: true,
        label: title,
        onTap: onShowAll,
        excludeSemantics: true,
        child: MouseRegion(
          cursor: SystemMouseCursors.click,
          child: TvTapTarget(
            behavior: HitTestBehavior.opaque,
            onTap: onShowAll,
            child: ConstrainedBox(
              constraints: const BoxConstraints(minHeight: 44),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                spacing: isDesktopPlatform ? 1 : 4,
                children: [
                  Flexible(child: heading),
                  // On a computer the chevron spans the cap height.
                  AppIcon.adaptive(
                    Icons.chevron_right,
                    size: isDesktopPlatform ? 16 : 15,
                    color: colors.onSurfaceVariant,
                  ),
                ],
              ),
            ),
          ),
        ),
      );
    } else if (onShowAll != null) {
      end = ExpressiveButton(
        text: true,
        onPressed: onShowAll,
        style: TextButton.styleFrom(
          padding: const EdgeInsets.symmetric(horizontal: 8),
        ),
        child: Text(
          context.l10n.searchShowAll,
          semanticsLabel: context.l10n.searchShowAllCategory(title),
        ),
      );
    }
    return Padding(
      padding: EdgeInsetsDirectional.fromSTEB(
        inset,
        first ? 0 : context.tokens.gapXl,
        end == null ? inset : inset - 12,
        context.tokens.gapSm,
      ),
      child: ConstrainedBox(
        constraints: const BoxConstraints(minHeight: 44),
        child: Row(
          children: [
            Expanded(
              child: Align(
                alignment: AlignmentDirectional.centerStart,
                child: lead,
              ),
            ),
            ?end,
          ],
        ),
      ),
    );
  }
}

/// Why the directory could not answer, in the listener's words.
String radioDirectoryErrorText(BuildContext context, Object? error) {
  final l10n = context.l10n;
  final failure = error is RadioDirectoryException ? error.failure : null;
  return switch (failure) {
    RadioDirectoryFailure.offline => l10n.radioErrorOffline,
    RadioDirectoryFailure.timeout => l10n.radioErrorTimeout,
    RadioDirectoryFailure.badAnswer => l10n.radioErrorBadAnswer,
    RadioDirectoryFailure.server || null => l10n.radioErrorServer,
  };
}

/// A failed directory answer with Try again: the [EmptyState] of a page,
/// or with [compact] a short block inside a section.
class RadioDirectoryErrorView extends StatelessWidget {
  const RadioDirectoryErrorView({
    super.key,
    required this.error,
    required this.onRetry,
    this.title,
    this.compact = false,
  });

  final Object? error;
  final VoidCallback onRetry;

  /// Defaults to "Could not load stations".
  final String? title;
  final bool compact;

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final offline =
        error is RadioDirectoryException &&
        (error as RadioDirectoryException).failure ==
            RadioDirectoryFailure.offline;
    final retry = ExpressiveButton(
      text: compact,
      tonal: !compact,
      icon: const Icon(Icons.refresh),
      onPressed: onRetry,
      child: Text(l10n.radioTryAgain),
    );
    final title = this.title ?? l10n.radioLoadFailed;
    final message = radioDirectoryErrorText(context, error);
    if (!compact) {
      return EmptyState(
        icon: offline ? Icons.wifi_off_rounded : Icons.cloud_off_outlined,
        title: title,
        message: message,
        action: retry,
      );
    }
    // The refreshed look says a section's failure in the shared notice, at
    // the rows' margin, with its reason and Retry.
    if (materialRefreshedLayout(context)) {
      return Padding(
        padding: EdgeInsets.symmetric(
          horizontal: context.tokens.gapLg + radioPageInset(context),
        ),
        child: ErrorCard(
          error: message,
          title: title,
          icon: offline ? Icons.wifi_off_rounded : Icons.cloud_off_outlined,
          inline: true,
          colorScheme: Theme.of(context).colorScheme,
          onRetry: onRetry,
        ),
      );
    }
    final theme = Theme.of(context);
    final inset = radioHeadingInset(context);
    return Padding(
      padding: EdgeInsetsDirectional.fromSTEB(inset, 0, inset, 0),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            title,
            style: theme.textTheme.titleSmall?.copyWith(
              fontWeight: FontWeight.w600,
            ),
          ),
          SizedBox(height: context.tokens.gapXs),
          Text(
            message,
            style: theme.textTheme.bodyMedium?.copyWith(
              color: theme.colorScheme.onSurfaceVariant,
            ),
          ),
          Transform.translate(offset: const Offset(-12, 0), child: retry),
        ],
      ),
    );
  }
}

/// A section with nothing in it yet, in the refreshed Material look: one
/// boxed row with a glyph, a short title and how to fill it.
class MediaEmptyNote extends StatelessWidget {
  const MediaEmptyNote({
    super.key,
    required this.icon,
    required this.title,
    required this.message,
  });

  final IconData icon;
  final String title;
  final String message;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    final radius = BorderRadius.circular(materialRowCoverRadius);
    return Padding(
      padding: EdgeInsets.symmetric(horizontal: radioPageInset(context)),
      child: TrackCardSegment.at(
        index: 0,
        count: 1,
        child: TrackCard(
          style: TrackCardStyle.filled,
          leading: ClipRRect(
            borderRadius: radius,
            child: SizedBox.square(
              dimension: materialRowCoverSize,
              child: ColoredBox(
                color: colors.surfaceContainerHighest,
                child: Center(
                  child: AppIcon.adaptive(icon, color: colors.onSurfaceVariant),
                ),
              ),
            ),
          ),
          leadingWidth: materialRowCoverSize,
          leadingRadius: radius,
          title: title,
          subtitle: Text(message),
        ),
      ),
    );
  }
}

/// Station rows that are loading, in the geometry of [RadioStationTile]:
/// artwork, two lines and the favorite button.
class RadioStationSkeleton extends StatelessWidget {
  const RadioStationSkeleton({
    super.key,
    required this.index,
    required this.count,
  });

  final int index;
  final int count;

  @override
  Widget build(BuildContext context) {
    final tokens = context.tokens;
    final mornye = context.isMornye;
    final fill = mornye
        ? Theme.of(context).scaffoldBackgroundColor
        : settingsGroupColor(context);
    if (mornye && isDesktopPlatform) {
      // The measures of a computer's station row, so the list does not
      // jump when it loads.
      final textStart = DesktopMediaRowLayout.textStart(cover: true);
      return SizedBox(
        height: DesktopMediaRowLayout.coverHeight,
        child: Stack(
          children: [
            Positioned.fill(
              child: ShimmerLoading(
                surface: fill,
                child: Row(
                  children: [
                    const SizedBox(width: DesktopMediaRowLayout.coverMark),
                    const SkeletonBox(
                      width: DesktopMediaRowLayout.cover,
                      height: DesktopMediaRowLayout.cover,
                      borderRadius: 4,
                    ),
                    const SizedBox(width: DesktopMediaRowLayout.coverGap),
                    Expanded(
                      child: Column(
                        mainAxisAlignment: MainAxisAlignment.center,
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          FractionallySizedBox(
                            alignment: AlignmentDirectional.centerStart,
                            widthFactor: 0.2 + (index % 3) * 0.06,
                            child: const SkeletonBox(
                              width: double.infinity,
                              height: 11,
                              borderRadius: 3,
                            ),
                          ),
                          const SizedBox(height: 6),
                          FractionallySizedBox(
                            alignment: AlignmentDirectional.centerStart,
                            widthFactor: 0.3 + (index % 2) * 0.08,
                            child: const SkeletonBox(
                              width: double.infinity,
                              height: 9,
                              borderRadius: 3,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
            ),
            if (index != count - 1)
              PositionedDirectional(
                start: textStart,
                end: 0,
                bottom: 0,
                height: 0.5,
                child: ColoredBox(
                  color: desktopPlainRule(Theme.of(context).colorScheme),
                ),
              ),
          ],
        ),
      );
    }
    final cover = mediaRowCoverSize(context);
    final row = ShimmerLoading(
      surface: fill,
      child: Row(
        children: [
          SkeletonBox(
            width: cover,
            height: cover,
            borderRadius: mediaRowCoverRadius(context).topLeft.x,
          ),
          SizedBox(width: tokens.gapMd),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                FractionallySizedBox(
                  alignment: AlignmentDirectional.centerStart,
                  widthFactor: 0.4 + (index % 3) * 0.12,
                  child: const SkeletonBox(
                    width: double.infinity,
                    height: 16,
                    borderRadius: 4,
                  ),
                ),
                const SizedBox(height: 8),
                FractionallySizedBox(
                  alignment: AlignmentDirectional.centerStart,
                  widthFactor: 0.55 + (index % 2) * 0.15,
                  child: const SkeletonBox(
                    width: double.infinity,
                    height: 13,
                    borderRadius: 4,
                  ),
                ),
              ],
            ),
          ),
          SizedBox(width: tokens.gapSm),
          const SizedBox(
            width: 48,
            child: Center(
              child: SkeletonBox(width: 24, height: 24, borderRadius: 12),
            ),
          ),
        ],
      ),
    );
    if (mornye) {
      return Padding(
        padding: EdgeInsets.symmetric(horizontal: tokens.gapSm, vertical: 2),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Padding(
              padding: EdgeInsetsDirectional.fromSTEB(
                tokens.gapMd,
                tokens.gapMd,
                6,
                tokens.gapMd,
              ),
              child: row,
            ),
            Padding(
              padding: EdgeInsetsDirectional.only(
                start: tokens.gapSm + 2 * tokens.gapMd + tokens.coverList,
                end: 20,
              ),
              child: Divider(
                color: Theme.of(
                  context,
                ).colorScheme.onSurface.withValues(alpha: 0.16),
              ),
            ),
          ],
        ),
      );
    }
    final first = index == 0;
    final last = index == count - 1;
    return Container(
      // The margin, fill and corners of a [TrackCardSegment] row, of the
      // run it sits in when it is one.
      margin:
          TrackCardSegment.marginOf(context) ??
          EdgeInsets.fromLTRB(
            tokens.gapLg,
            first ? tokens.gapXs : 1,
            tokens.gapLg,
            last ? tokens.gapXs : 1,
          ),
      padding: EdgeInsets.all(tokens.gapMd),
      decoration: BoxDecoration(
        color: fill,
        borderRadius:
            TrackCardSegment.radiusOf(context) ??
            connectedRowRadius(context, first: first, last: last),
      ),
      child: row,
    );
  }
}

/// [count] loading station rows as a sliver, in the columns of the rows
/// they stand for: [across] as a long list's.
Widget radioStationSkeletonSliver(
  BuildContext context, {
  int count = 6,
  bool across = false,
}) => MediaRowColumns(
  inset: radioPageInset(context),
  count: count,
  across: across,
  itemBuilder: (context, index) =>
      RadioStationSkeleton(index: index, count: count),
);

/// A loading genre or country row of a Mornye computer, in the measures of
/// its plain row: 44 pt, a 16 pt glyph, two lines and a hairline.
class RadioPlainRowSkeleton extends StatelessWidget {
  const RadioPlainRowSkeleton({
    super.key,
    required this.index,
    required this.count,
  });

  final int index;
  final int count;

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      height: DesktopPlainRow.minHeight,
      child: Stack(
        children: [
          Positioned.fill(
            child: ShimmerLoading(
              surface: Theme.of(context).scaffoldBackgroundColor,
              child: Row(
                children: [
                  const SizedBox(width: 2),
                  const SkeletonBox(width: 16, height: 16, borderRadius: 4),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      mainAxisAlignment: MainAxisAlignment.center,
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        FractionallySizedBox(
                          alignment: AlignmentDirectional.centerStart,
                          widthFactor: 0.16 + (index % 3) * 0.05,
                          child: const SkeletonBox(
                            width: double.infinity,
                            height: 11,
                            borderRadius: 3,
                          ),
                        ),
                        const SizedBox(height: 6),
                        const SkeletonBox(
                          width: 64,
                          height: 9,
                          borderRadius: 3,
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
          ),
          if (index != count - 1)
            PositionedDirectional(
              start: 30,
              end: 0,
              bottom: 0,
              height: 1,
              child: ColoredBox(
                color: desktopPlainRule(Theme.of(context).colorScheme),
              ),
            ),
        ],
      ),
    );
  }
}

/// A directory tag as a label: "jazz" reads "Jazz".
String radioTagLabel(String tag) {
  final trimmed = tag.trim();
  if (trimmed.isEmpty) return trimmed;
  return trimmed[0].toUpperCase() + trimmed.substring(1);
}
