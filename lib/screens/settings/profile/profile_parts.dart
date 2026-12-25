import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart' hide TextDirection;
import 'package:material_ui/material_ui.dart';
import 'package:mornye/l10n/l10n.dart';
import 'package:mornye/providers/profile_overview_provider.dart';
import 'package:mornye/screens/settings/profile/profile_artists.dart';
import 'package:mornye/screens/settings/profile/profile_figures.dart';
import 'package:mornye/screens/settings/profile/profile_goals.dart';
import 'package:mornye/screens/settings/profile/profile_motion.dart';
import 'package:mornye/screens/settings/profile/profile_songs.dart';
import 'package:mornye/screens/settings/profile/profile_stage.dart';
import 'package:mornye/screens/settings/profile/profile_ways.dart';
import 'package:mornye/screens/settings/profile_share_screen.dart'
    show profileDuration;
import 'package:mornye/services/listening_statistics.dart';
import 'package:mornye/widgets/played_songs_actions.dart';
import 'package:mornye/widgets/settings_group.dart';

/// What follows the ring: how far the listener has come, who and what they
/// return to, and the ways on from here.
class ProfileParts extends ConsumerWidget {
  const ProfileParts({
    super.key,
    required this.motion,
    required this.opening,
    required this.scrolled,
    required this.overview,
    required this.player,
    required this.goals,
    required this.known,
    required this.beside,
  });

  final ProfileMotion motion;
  final Animation<double> opening;
  final ValueNotifier<double> scrolled;

  /// Null while nothing was heard or the record is off.
  final ProfileOverview? overview;

  /// Whether this app plays the songs.
  final bool player;

  /// Whether there are goals: not while nothing is kept.
  final bool goals;

  /// Whether the goals are read; they keep their room until then.
  final bool known;

  /// Whether they stand beside the ring, where editing only dims them.
  final bool beside;

  /// From here on the artists stand beside the songs.
  static const double _twoColumns = 560;

  static const double _songRow = 66;

  @override
  Widget build(BuildContext context, WidgetRef ref) => LayoutBuilder(
    builder: (context, constraints) {
      final l10n = context.l10n;
      final wide = constraints.maxWidth > _twoColumns;
      final phone = materialPhoneLayout(context);
      final overview = this.overview;
      final artists = overview == null ? null : _artists(context, overview);
      final heard = overview?.summary.tracks ?? const <ListeningTotal>[];
      final songs = heard.isEmpty
          ? null
          : PlayedSongsList.watch(ref, _returnedTo(heard));

      Widget section(
        ProfilePart part, {
        String? title,
        Widget? trailing,
        required Widget Function(bool arrived) child,
      }) => _Section(
        key: ValueKey(part),
        part: part,
        motion: motion,
        opening: opening,
        scrolled: scrolled,
        dimmed: beside ? .28 : 0,
        title: title,
        // Two of them share a row on a wide page.
        titleSize: phone ? 22 : (part == ProfilePart.goals ? 20 : 18),
        trailing: trailing,
        builder: child,
      );

      final crowd = artists == null
          ? null
          : section(
              ProfilePart.artists,
              title: artists.halves
                  ? l10n.profileHalfArtists(artists.crowd.length)
                  : l10n.listeningStatsTopArtists,
              child: (_) => ProfileArtists(
                motion: motion,
                artists: artists.crowd,
                height: phone ? 232 : 256,
              ),
            );
      final list = songs == null
          ? null
          : section(
              ProfilePart.songs,
              title: l10n.profileReturnTo,
              trailing: songs.offered ? ProfileSongActions(songs: songs) : null,
              child: (arrived) => ProfileSongs(
                songs: songs,
                arrived: arrived,
                rowHeight: wide ? 62 : _songRow,
              ),
            );
      const between = SizedBox(height: 30);
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (goals) ...[
            Visibility(
              visible: known,
              maintainSize: true,
              maintainAnimation: true,
              maintainState: true,
              child: section(
                ProfilePart.goals,
                title: overview == null
                    ? l10n.profileFirstSteps
                    : l10n.profileAllTime,
                child: (_) => ProfileGoals(
                  motion: motion,
                  facts: ProfileGoalFact.of(overview),
                  columns: wide ? 6 : 3,
                  largest: phone ? 49 : 48,
                ),
              ),
            ),
            between,
          ],
          if (wide && crowd != null && list != null) ...[
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Expanded(child: crowd),
                const SizedBox(width: 32),
                Expanded(child: list),
              ],
            ),
            between,
          ] else ...[
            if (crowd != null) ...[crowd, between],
            if (list != null) ...[list, between],
          ],
          section(
            ProfilePart.ways,
            child: (_) => ProfileWays(
              motion: motion,
              wide: wide,
              player: player,
              months: overview?.habits.months ?? const [],
            ),
          ),
        ],
      );
    },
  );

  /// The five songs that were played most often.
  static List<ListeningTotal> _returnedTo(List<ListeningTotal> heard) {
    final sorted = [...heard]
      ..sort(
        (a, b) => switch (b.plays.compareTo(a.plays)) {
          0 => b.milliseconds.compareTo(a.milliseconds),
          final plays => plays,
        },
      );
    return sorted.take(5).toList();
  }

  /// The fewest artists that take half of the listening, while they make a
  /// crowd that fits; the first ones otherwise. Null under three.
  static ({List<CrowdArtist> crowd, bool halves})? _artists(
    BuildContext context,
    ProfileOverview overview,
  ) {
    final top = overview.allTime.topArtists;
    if (top.isEmpty) return null;
    final half = profileArtistsForHalf(top);
    final halves = half >= 3 && half <= 8;
    final total = top.fold(0, (sum, artist) => sum + artist.value);
    final artwork = overview.summary.artistArtwork;
    final percent = NumberFormat.percentPattern(
      Localizations.localeOf(context).toLanguageTag(),
    );
    return (
      halves: halves,
      crowd: [
        for (final artist in top.take(halves ? half : 6))
          (
            name: artist.key,
            time: artist.value,
            artwork: artwork[artist.key],
            note: context.l10n.profilePart(
              profileDuration(context, artist.value),
              percent.format(total == 0 ? 0 : artist.value / total),
            ),
          ),
      ],
    );
  }
}

/// A part with its heading. It comes up when it is first on the screen.
class _Section extends StatefulWidget {
  const _Section({
    super.key,
    required this.part,
    required this.motion,
    required this.opening,
    required this.scrolled,
    required this.dimmed,
    required this.title,
    required this.titleSize,
    required this.trailing,
    required this.builder,
  });

  final ProfilePart part;
  final ProfileMotion motion;
  final Animation<double> opening;
  final ValueNotifier<double> scrolled;
  final double dimmed;
  final String? title;
  final double titleSize;
  final Widget? trailing;
  final Widget Function(bool arrived) builder;

  @override
  State<_Section> createState() => _SectionState();
}

class _SectionState extends State<_Section> {
  bool _arrived = false;

  @override
  void initState() {
    super.initState();
    widget.scrolled.addListener(_look);
    widget.opening.addListener(_look);
    WidgetsBinding.instance.addPostFrameCallback((_) => _look());
  }

  @override
  void didUpdateWidget(_Section oldWidget) {
    super.didUpdateWidget(oldWidget);
    WidgetsBinding.instance.addPostFrameCallback((_) => _look());
  }

  @override
  void dispose() {
    widget.scrolled.removeListener(_look);
    widget.opening.removeListener(_look);
    // A part that goes is no longer on the screen.
    widget.motion.see(widget.part, seen: false);
    super.dispose();
  }

  void _look() {
    if (!mounted || widget.opening.value < .6) return;
    final box = context.findRenderObject();
    final page = Scrollable.maybeOf(context)?.context.findRenderObject();
    if (box is! RenderBox || !box.hasSize || page is! RenderBox) return;
    final top = box.localToGlobal(Offset.zero, ancestor: page).dy;
    final seen = top < page.size.height - 60 && top + box.size.height > 60;
    widget.motion.see(widget.part, seen: seen);
    if (seen && !_arrived) setState(() => _arrived = true);
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final title = widget.title;
    final content = widget.builder(_arrived);
    return ProfileRise(
      opening: widget.opening,
      edited: widget.motion.edited,
      order: 3,
      dimmed: widget.dimmed,
      child: title == null
          ? content
          : Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                ConstrainedBox(
                  constraints: const BoxConstraints(minHeight: 48),
                  child: Row(
                    children: [
                      const SizedBox(width: 6),
                      Expanded(
                        child: Semantics(
                          header: true,
                          child: Text(
                            title,
                            style: theme.textTheme.titleLarge!.copyWith(
                              fontSize: widget.titleSize,
                              height: 1.2,
                              letterSpacing: -.3,
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                        ),
                      ),
                      ?widget.trailing,
                    ],
                  ),
                ),
                const SizedBox(height: 4),
                content,
              ],
            ),
    );
  }
}
