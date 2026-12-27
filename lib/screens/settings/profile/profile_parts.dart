import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart' hide TextDirection;
import 'package:material_ui/material_ui.dart';
import 'package:mornye/l10n/l10n.dart';
import 'package:mornye/providers/profile_overview_provider.dart';
import 'package:mornye/screens/settings/profile/profile_artists.dart';
import 'package:mornye/screens/settings/profile/profile_figures.dart';
import 'package:mornye/screens/settings/profile/profile_goals.dart';
import 'package:mornye/screens/settings/profile/profile_motion.dart';
import 'package:mornye/screens/settings/profile/profile_pictures.dart';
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
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = context.l10n;
    final phone = materialPhoneLayout(context);
    final overview = this.overview;
    final artists = overview == null ? null : _artists(context, overview);
    final songs = overview == null || overview.summary.tracks.isEmpty
        ? null
        : PlayedSongsList.watch(ref, _returnedTo(overview.summary));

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

    Widget parts(bool wide) {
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
              trailing: songs.offered
                  ? ProfileSongActions(songs: songs, motion: motion)
                  : null,
              child: (arrived) => ProfileSongs(
                songs: songs,
                motion: motion,
                arrived: arrived,
                rowHeight: wide ? 62 : _songRow,
              ),
            );
      const between = SliverToBoxAdapter(child: SizedBox(height: 30));
      return SliverMainAxisGroup(
        slivers: [
          if (goals) ...[
            SliverToBoxAdapter(
              child: Visibility(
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
            ),
            between,
          ],
          if (wide && crowd != null && list != null) ...[
            ProfilePictures(
              key: const ValueKey(ProfilePart.artists),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Expanded(child: crowd),
                  const SizedBox(width: 32),
                  Expanded(child: list),
                ],
              ),
            ),
            between,
          ] else ...[
            if (crowd != null) ...[
              ProfilePictures(
                key: const ValueKey(ProfilePart.artists),
                child: crowd,
              ),
              between,
            ],
            if (list != null) ...[
              ProfilePictures(
                key: const ValueKey(ProfilePart.songs),
                child: list,
              ),
              between,
            ],
          ],
          ProfilePictures(
            key: const ValueKey(ProfilePart.ways),
            awaitingOverview: goals && !known,
            child: section(
              ProfilePart.ways,
              child: (_) => ProfileWays(
                motion: motion,
                wide: wide,
                player: player,
                months: overview?.habits.months ?? const [],
              ),
            ),
          ),
        ],
      );
    }

    // A scroll changes the sliver constraints, not the listening record.
    late final columns = parts(true);
    late final single = parts(false);
    return SliverLayoutBuilder(
      builder: (_, constraints) =>
          constraints.crossAxisExtent > _twoColumns ? columns : single,
    );
  }

  static final _mostPlayed = Expando<List<ListeningTotal>>();

  /// Keep only five candidates as the history passes by. The immutable
  /// summary can be laid out many times as the keyboard or window moves.
  static List<ListeningTotal> _returnedTo(ListeningSummary summary) {
    final cached = _mostPlayed[summary];
    if (cached != null) return cached;
    final top = <ListeningTotal>[];
    for (final song in summary.tracks) {
      var at = top.length;
      while (at > 0) {
        final other = top[at - 1];
        if (song.plays < other.plays ||
            song.plays == other.plays &&
                song.milliseconds <= other.milliseconds) {
          break;
        }
        at--;
      }
      if (at == 5) continue;
      if (top.length == 5) top.removeLast();
      top.insert(at, song);
    }
    return _mostPlayed[summary] = List.unmodifiable(top);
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
  bool _pending = false;

  @override
  void initState() {
    super.initState();
    widget.scrolled.addListener(_scheduleLook);
    widget.opening.addListener(_scheduleLook);
    _scheduleLook();
  }

  @override
  void didUpdateWidget(_Section oldWidget) {
    super.didUpdateWidget(oldWidget);
    _scheduleLook();
  }

  @override
  void dispose() {
    widget.scrolled.removeListener(_scheduleLook);
    widget.opening.removeListener(_scheduleLook);
    // A part that goes is no longer on the screen.
    widget.motion.see(widget.part, seen: false);
    super.dispose();
  }

  // A jump changes the scroll offset before slivers have their new positions.
  // Inspect the final layout once, even if both the route and scroll moved.
  void _scheduleLook() {
    if (_pending || widget.opening.value < .6) return;
    _pending = true;
    WidgetsBinding.instance.addPostFrameCallback(_look);
  }

  void _look(Duration _) {
    _pending = false;
    if (!mounted || widget.opening.value < .6) return;
    final box = context.findRenderObject();
    final page = Scrollable.maybeOf(context)?.context.findRenderObject();
    if (box is! RenderBox ||
        !box.hasSize ||
        page is! RenderBox ||
        !page.hasSize) {
      return;
    }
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
