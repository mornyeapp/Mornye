import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mornye/l10n/l10n.dart';
import 'package:mornye/providers/library_browse_provider.dart';
import 'package:mornye/providers/library_collections_provider.dart';
import 'package:mornye/providers/library_counts_provider.dart';
import 'package:mornye/providers/listening_rewind_provider.dart';
import 'package:mornye/providers/settings_provider.dart';
import 'package:mornye/screens/listening_rewind/rewind_number.dart';
import 'package:mornye/screens/listening_rewind_screen.dart'
    show listeningRewindPeriodLabel, openListeningRewind;
import 'package:mornye/screens/listening_statistics_screen.dart';
import 'package:mornye/screens/onboarding/onboarding_motion.dart';
import 'package:mornye/screens/settings/profile/profile_labels.dart';
import 'package:mornye/screens/settings/profile/profile_motion.dart';
import 'package:mornye/screens/settings/profile/profile_pictures.dart';
import 'package:mornye/services/app_navigation_service.dart';
import 'package:mornye/services/listening_rewind.dart';
import 'package:mornye/services/shell_navigation_service.dart';
import 'package:mornye/widgets/animation_utils.dart' show slidePageRoute;
import 'package:mornye/widgets/expressive_pressable.dart';
import 'package:mornye/widgets/player_artwork.dart';
import 'package:mornye/widgets/settings_group.dart';

/// Covers of the albums that came last, a dozen at most.
final _newestCoversProvider = Provider.autoDispose<List<String>>((ref) {
  const newest = (
    artists: false,
    artist: null,
    search: '',
    sort: 'latest',
    limit: 24,
    completeness: null,
    source: null,
  );
  final albums = ref.watch(libraryBrowseProvider(newest)).value;
  return {
    if (albums != null)
      for (final album in albums.entries) ?album.cover,
  }.take(12).toList();
});

/// Where the profile leads: the Library, the statistics and the Rewind.
class ProfileWays extends ConsumerWidget {
  const ProfileWays({
    super.key,
    required this.motion,
    required this.wide,
    required this.months,
    required this.player,
  });

  final ProfileMotion motion;

  /// Whether they stand in one row.
  final bool wide;

  /// The listening of the last months, oldest first; empty before the first.
  final List<int> months;

  /// Whether this app plays the songs, and so knows what was heard.
  final bool player;

  static const double _gap = 8;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final library = _LibraryWay(motion: motion);
    if (!player) return library;
    final statistics = _StatisticsWay(motion: motion, months: months);
    final stories = months.isEmpty
        ? null
        : ref.watch(listeningRewindPeriodsProvider);
    final period = stories?.value?.lastOrNull;
    // The periods are read once the page is up; whoever has listened almost
    // always has one, so its room is there before it.
    final rewind = _ShareOfRow(
      room: period != null || (stories?.isLoading ?? false),
      gap: _gap,
      columns: wide ? 4 : 2,
      before: [
        if (wide) (columns: 2, child: library),
        (columns: 1, child: statistics),
      ],
      child: ProfileArrival(
        child: period == null
            ? null
            : _RewindWay(motion: motion, period: period),
      ),
    );
    if (wide) return rewind;
    return Column(
      children: [
        library,
        const SizedBox(height: _gap),
        rewind,
      ],
    );
  }
}

/// A row that gives [child] its last column while there is [room] for it;
/// the one before it takes the column otherwise.
class _ShareOfRow extends StatelessWidget {
  const _ShareOfRow({
    required this.room,
    required this.gap,
    required this.columns,
    required this.before,
    required this.child,
  });

  final bool room;
  final double gap;
  final int columns;
  final List<({int columns, Widget child})> before;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final motion = ProfileMotion.shift(context);
    return LayoutBuilder(
      builder: (context, constraints) {
        final width = constraints.maxWidth;
        final column = (width - gap * before.length) / columns;
        return TweenAnimationBuilder<double>(
          tween: Tween(end: room ? 1 : 0),
          duration: motion.duration,
          curve: motion.curve,
          child: SizedBox(
            width: gap + column,
            child: Padding(
              padding: EdgeInsetsDirectional.only(start: gap),
              child: child,
            ),
          ),
          builder: (context, value, child) {
            final share = value.clamp(0.0, 1.0);
            return Row(
              children: [
                for (final (:columns, :child) in before.take(
                  before.length - 1,
                )) ...[
                  SizedBox(width: column * columns, child: child),
                  SizedBox(width: gap),
                ],
                Expanded(child: before.last.child),
                ClipRect(
                  child: Align(
                    alignment: AlignmentDirectional.centerStart,
                    widthFactor: share,
                    heightFactor: 1,
                    child: child,
                  ),
                ),
              ],
            );
          },
        );
      },
    );
  }
}

/// One way: a picture of what is there over its name.
class _Way extends StatelessWidget {
  const _Way({
    required this.motion,
    required this.title,
    required this.note,
    required this.color,
    required this.picture,
    required this.onTap,
  });

  final ProfileMotion motion;
  final String title;
  final String? note;
  final Color color;
  final Widget picture;
  final VoidCallback onTap;

  static const double _picture = 76;

  void _open() {
    if (motion.browsing) onTap();
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final note = this.note;
    return MergeSemantics(
      child: Semantics(
        button: true,
        child: ExpressivePressable(
          color: color,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(28),
          ),
          pressedShape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(22),
          ),
          onTap: motion.browsing ? _open : null,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              SizedBox(
                height: _picture,
                child: ExcludeSemantics(child: ClipRect(child: picture)),
              ),
              Padding(
                padding: const EdgeInsetsDirectional.fromSTEB(18, 6, 12, 12),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    // Three ways share a row, and some names are long.
                    SizedBox(
                      height: MediaQuery.textScalerOf(context).scale(17) * 1.2,
                      child: FittedBox(
                        fit: BoxFit.scaleDown,
                        alignment: AlignmentDirectional.centerStart,
                        child: Text(
                          title,
                          maxLines: 1,
                          style: theme.textTheme.titleMedium!.copyWith(
                            fontSize: 17,
                            height: 1.2,
                            fontWeight: FontWeight.w700,
                            color: scheme.onSurface,
                          ),
                        ),
                      ),
                    ),
                    // An empty line keeps the ways equally tall.
                    Text(
                      note ?? '',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: theme.textTheme.bodyMedium!.copyWith(
                        fontSize: 13.5,
                        height: 1.35,
                        color: scheme.onSurfaceVariant,
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// The Library, with the covers of its newest albums running by.
class _LibraryWay extends ConsumerWidget {
  const _LibraryWay({required this.motion});

  final ProfileMotion motion;

  void _open() {
    ShellNavigationService.requestTab(ShellTab.library);
    // The profile and the pages under it cover the shell on a phone.
    AppNavigationService.rootNavigatorKey.currentState?.popUntil(
      (route) => route.isFirst,
    );
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = context.l10n;
    final page = settingsGroupColor(context);
    final covers = ProfilePictures.readyOf(context)
        ? ref.watch(_newestCoversProvider)
        : const <String>[];
    final counts = ref
        .watch(
          libraryCountsProvider(
            LibraryCountsRequest.all(
              localLibraryEnabled: ref.watch(
                settingsProvider.select((s) => s.localLibraryEnabled),
              ),
            ),
          ),
        )
        .value;
    final playlists = ref.watch(
      libraryCollectionsProvider.select((s) => s.playlistCount),
    );
    return _Way(
      motion: motion,
      title: l10n.tutorialLibraryTitle,
      note: counts == null
          ? null
          : [
              l10n.upNextSongCount(counts.allTrackCount),
              if (counts.albumCount > 0)
                l10n.queueAlbumCount(counts.albumCount),
              if (playlists > 0) l10n.playlistsCount(playlists),
            ].join(', '),
      color: page,
      onTap: _open,
      picture: Stack(
        fit: StackFit.expand,
        children: [
          if (covers.isNotEmpty)
            LayoutBuilder(
              builder: (context, constraints) {
                const step = _RunningCovers.size + _RunningCovers.gap;
                final count = math.max(
                  covers.length,
                  (constraints.maxWidth / step).ceil() + 1,
                );
                return Flow(
                  delegate: _RunningCovers(motion),
                  children: [
                    for (var i = 0; i < count; i++)
                      ClipRRect(
                        borderRadius: BorderRadius.circular(12),
                        child: PlayerArtwork(
                          artUri: covers[i % covers.length],
                          colorScheme: Theme.of(context).colorScheme,
                          cacheWidth:
                              (_RunningCovers.size *
                                      MediaQuery.devicePixelRatioOf(context))
                                  .ceil(),
                          iconSize: 22,
                        ),
                      ),
                  ],
                );
              },
            ),
          Align(
            alignment: AlignmentDirectional.centerStart,
            child: FractionallySizedBox(
              widthFactor: .4,
              heightFactor: 1,
              child: DecoratedBox(
                decoration: BoxDecoration(
                  gradient: LinearGradient(
                    begin: AlignmentDirectional.centerStart,
                    end: AlignmentDirectional.centerEnd,
                    colors: [page, page.withValues(alpha: 0)],
                  ),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// Runs a row of covers by, without an end.
class _RunningCovers extends FlowDelegate {
  _RunningCovers(this.motion)
    : super(repaint: motion.framesFor(ProfilePart.ways));

  final ProfileMotion motion;

  static const double size = 54;
  static const double gap = 7;
  static const double _pace = 7;

  @override
  BoxConstraints getConstraintsForChild(int i, BoxConstraints constraints) =>
      const BoxConstraints.tightFor(width: size, height: size);

  @override
  void paintChildren(FlowPaintingContext context) {
    const step = size + gap;
    final length = context.childCount * step;
    final run = motion.time * _pace;
    for (var i = 0; i < context.childCount; i++) {
      final x = (i * step + run) % length - step;
      if (x > context.size.width) continue;
      context.paintChild(i, transform: Matrix4.translationValues(x, 16, 0));
    }
  }

  @override
  bool shouldRepaint(_RunningCovers oldDelegate) =>
      oldDelegate.motion != motion;
}

/// The statistics, with the last months as bars.
class _StatisticsWay extends StatelessWidget {
  const _StatisticsWay({required this.motion, required this.months});

  final ProfileMotion motion;
  final List<int> months;

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final scheme = Theme.of(context).colorScheme;
    final page = settingsGroupColor(context);
    return _Way(
      motion: motion,
      title: l10n.listeningStats,
      note: months.isEmpty ? null : l10n.profileLast12Months,
      color: page,
      onTap: () => Navigator.of(
        context,
      ).push(slidePageRoute<void>(page: const ListeningStatisticsScreen())),
      picture: CustomPaint(
        painter: _MonthBars(
          motion: motion,
          months: months.isEmpty
              ? List.filled(12, 0)
              : months.skip(math.max(0, months.length - 12)).toList(),
          color: Color.lerp(page, scheme.primary, .36)!,
          most: scheme.primary,
          rtl: Directionality.of(context) == TextDirection.rtl,
        ),
      ),
    );
  }
}

class _MonthBars extends CustomPainter {
  _MonthBars({
    required this.motion,
    required this.months,
    required this.color,
    required this.most,
    required this.rtl,
  }) : super(repaint: motion.barsIn);

  final ProfileMotion motion;
  final List<int> months;
  final Color color;
  final Color most;
  final bool rtl;

  @override
  void paint(Canvas canvas, Size size) {
    final longest = months.fold(1, math.max);
    final step = (size.width - 36) / months.length;
    final since = motion.since(ProfilePart.ways);
    const top = 16.0;
    final room = size.height - top;
    for (final (i, time) in months.indexed) {
      final up = since >= 1.4
          ? 1.0
          : springAt(since - .1 - i * .03, stiffness: 190, damping: .7);
      final height = math.max(6.0, room * time / longest) * up;
      if (height < 1) continue;
      final place = rtl ? months.length - 1 - i : i;
      canvas.drawRRect(
        RRect.fromRectAndRadius(
          Rect.fromLTWH(
            18 + place * step + step * .18,
            size.height - height,
            step * .64,
            height,
          ),
          Radius.circular(math.min(5, step * .32)),
        ),
        Paint()..color = time == longest ? most : color,
      );
    }
  }

  @override
  bool shouldRepaint(_MonthBars oldDelegate) =>
      oldDelegate.color != color ||
      oldDelegate.most != most ||
      oldDelegate.months != months;
}

/// The longest Rewind there is, with its number.
class _RewindWay extends StatelessWidget {
  const _RewindWay({required this.motion, required this.period});

  final ProfileMotion motion;
  final ListeningRewindPeriod period;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    return _Way(
      motion: motion,
      title: context.l10n.listeningRewind,
      note: listeningRewindPeriodLabel(context, period),
      color: scheme.tertiaryContainer,
      onTap: () => unawaited(openListeningRewind(context, period)),
      picture: CustomPaint(
        painter: _Digits(
          motion: motion,
          digits: RewindLook.digitsOf(period, DateTime.now()),
          style: theme.textTheme.displayLarge!.copyWith(
            height: 1,
            letterSpacing: 0,
            fontWeight: FontWeight.w800,
          ),
          inks: [scheme.tertiary, scheme.primary],
        ),
      ),
    );
  }
}

/// Large digits that bob a little.
class _Digits extends ProfileLabelPainter {
  _Digits({
    required this.motion,
    required this.digits,
    required this.style,
    required this.inks,
  }) : super(repaint: motion.framesFor(ProfilePart.ways));

  final ProfileMotion motion;
  final String digits;
  final TextStyle style;
  final List<Color> inks;

  @override
  void paint(Canvas canvas, Size size) {
    final since = motion.since(ProfilePart.ways);
    final height = math.min(
      62.0,
      size.width / math.max(3.4, digits.length * 1.02) * 1.5,
    );
    final step = height * .62;
    for (var i = 0; i < digits.length; i++) {
      final up = since >= 1.4
          ? 1.0
          : springAt(since - .15 - i * .06, stiffness: 210, damping: .6);
      if (up <= .01) continue;
      final line = lineAt(
        i,
        height,
        () => TextPainter(
          text: TextSpan(
            text: digits[i],
            style: style.copyWith(
              fontSize: height,
              color: inks[i % inks.length],
            ),
          ),
          // Digits read from left to right in every language.
          textDirection: TextDirection.ltr,
        )..layout(),
      );
      final x = size.width / 2 + (i - (digits.length - 1) / 2) * step;
      final y = size.height / 2 + 7 + math.sin(motion.time * 1.2 + i * .9) * 2;
      canvas
        ..save()
        ..translate(x, y)
        ..scale(up);
      line.paint(canvas, Offset(-line.width / 2, -line.height / 2));
      canvas.restore();
    }
  }

  @override
  bool shouldRepaint(_Digits oldDelegate) =>
      oldDelegate.digits != digits ||
      oldDelegate.style != style ||
      !listEquals(oldDelegate.inks, inks);
}
