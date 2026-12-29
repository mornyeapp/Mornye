import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/foundation.dart' show ValueListenable;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mornye/l10n/l10n.dart';
import 'package:mornye/providers/music_player_provider.dart';
import 'package:mornye/providers/podcast_provider.dart';
import 'package:mornye/screens/onboarding/onboarding_motion.dart' show segment;
import 'package:mornye/services/playable_media.dart';
import 'package:mornye/theme/app_motion.dart';
import 'package:mornye/utils/desktop_platform.dart';
import 'package:mornye/utils/editorial_notes.dart' show editorialNotesLine;
import 'package:mornye/widgets/animation_utils.dart';
import 'package:mornye/widgets/app_icon.dart';
import 'package:mornye/widgets/desktop/context_menu.dart';
import 'package:mornye/widgets/desktop/desktop_selection.dart';
import 'package:mornye/widgets/now_playing_indicator.dart';
import 'package:mornye/widgets/podcasts/podcast_common.dart';
import 'package:mornye/widgets/podcasts/podcast_episode_details.dart';
import 'package:mornye/widgets/podcasts/podcast_episode_row.dart';
import 'package:mornye/widgets/queue_swipe.dart';
import 'package:mornye/widgets/row_player_face.dart' show TableRowPlayer;
import 'package:mornye/widgets/spoken/spoken_now.dart';
import 'package:mornye/widgets/spoken/spoken_parts.dart';
import 'package:mornye/widgets/spoken/spoken_rows.dart';

/// The episodes of a show under the months they came out in. A tap on one
/// opens its notes in place, one at a time; its disc plays it.
class ShowEpisodeRows extends StatefulWidget {
  const ShowEpisodeRows({
    super.key,
    required this.views,
    required this.newIds,
    required this.canDownload,
    required this.speed,
    required this.selectionOf,
    required this.wrap,
    this.linkedId,
  });

  final List<PodcastEpisodeView> views;
  final Set<String> newIds;

  /// False for a show not followed yet.
  final bool canDownload;
  final double speed;
  final PodcastEpisodeSelection Function(String id) selectionOf;

  /// Marks a row for a finger that slides over the list to select.
  final Widget Function(String id, Widget row) wrap;

  /// The episode the page was opened for, which stands first and alone.
  final String? linkedId;

  @override
  State<ShowEpisodeRows> createState() => _ShowEpisodeRowsState();
}

/// A heading, or the episode at [index] with its place in its month.
typedef _Entry = ({String? month, int index, bool first, bool last});

class _ShowEpisodeRowsState extends State<ShowEpisodeRows> {
  List<PodcastEpisodeView>? _of;
  String? _locale;
  List<_Entry> _entries = const [];

  String? _openId;
  final _notesKey = GlobalKey();

  void _sync() {
    final locale = Localizations.localeOf(context).toLanguageTag();
    if (identical(_of, widget.views) && _locale == locale) return;
    _of = widget.views;
    _locale = locale;
    final views = widget.views;
    final month = DateFormat.MMMM(locale);
    final older = DateFormat.yMMMM(locale);
    final thisYear = DateTime.now().year;
    // The month of an episode, or null for one that stands without a heading.
    DateTime? of(int index) {
      if (index == 0 && views[0].id == widget.linkedId) return null;
      final date = views[index].episode.published?.toLocal();
      return date == null ? null : DateTime(date.year, date.month);
    }

    final entries = <_Entry>[];
    var from = 0;
    while (from < views.length) {
      final run = of(from);
      var to = from + 1;
      while (to < views.length && of(to) == run) {
        to++;
      }
      if (run != null) {
        entries.add((
          month: (run.year == thisYear ? month : older).format(run),
          index: -1,
          first: false,
          last: false,
        ));
      }
      for (var index = from; index < to; index++) {
        entries.add((
          month: null,
          index: index,
          first: index == from,
          last: index == to - 1,
        ));
      }
      from = to;
    }
    _entries = entries;
  }

  void _toggle(String id, BuildContext row) {
    final opens = _openId != id;
    final before = _notesKey.currentContext?.findRenderObject();
    // What closes over this row takes it up with it.
    final gone =
        before is RenderBox &&
            before.attached &&
            _topOf(before) < _topOf(row.findRenderObject())
        ? before.size.height
        : 0.0;
    setState(() => _openId = opens ? id : null);
    if (opens) {
      WidgetsBinding.instance.addPostFrameCallback((_) => _reveal(row, gone));
    }
  }

  static double _topOf(RenderObject? box) =>
      box is RenderBox && box.attached ? box.localToGlobal(Offset.zero).dy : 0;

  /// Scrolls the notes that just opened clear of the player.
  void _reveal(BuildContext row, double gone) {
    final notes = _notesKey.currentContext?.findRenderObject();
    if (!mounted || !row.mounted || notes is! RenderBox) return;
    final box = row.findRenderObject();
    final position = Scrollable.maybeOf(row)?.position;
    if (box is! RenderBox || position == null) return;
    final foot = _topOf(box) + box.size.height + notes.size.height - gone;
    final room =
        MediaQuery.sizeOf(context).height -
        math.max(MediaQuery.paddingOf(context).bottom, 96) -
        16;
    if (foot <= room) return;
    final motion = AppMotion.spatial(
      context,
      const AppMotionSpec(Duration(milliseconds: 300), Curves.easeOutCubic),
    );
    // The list only grows as the notes open, so the way is taken with them.
    final to = position.pixels + foot - room;
    if (motion.duration == Duration.zero) {
      position.jumpTo(math.min(to, position.maxScrollExtent));
      return;
    }
    unawaited(
      position.animateTo(
        to,
        duration: motion.duration,
        curve: Curves.easeOutCubic,
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    _sync();
    return SpokenRows(
      count: _entries.length,
      itemBuilder: (context, at) {
        final entry = _entries[at];
        final month = entry.month;
        if (month != null) {
          return SpokenHeading(key: ValueKey('month:$month'), month);
        }
        final view = widget.views[entry.index];
        final id = view.id;
        final selection = widget.selectionOf(id);
        final open = _openId == id && !selection.active;
        return KeyedSubtree(
          key: ValueKey(id),
          child: widget.wrap(
            id,
            ShowEpisodeRow(
              view: view,
              queue: widget.views,
              index: entry.index,
              place: (first: entry.first, last: entry.last),
              canDownload: widget.canDownload,
              isNew: widget.newIds.contains(id),
              speed: widget.speed,
              selection: selection,
              open: open,
              notesKey: open ? _notesKey : null,
              onOpen: (row) => _toggle(id, row),
            ),
          ),
        );
      },
    );
  }
}

/// One episode on its show's page: the disc that plays it, with the minutes
/// it takes, its title and date, its download, and its notes while [open].
class ShowEpisodeRow extends ConsumerWidget {
  const ShowEpisodeRow({
    super.key,
    required this.view,
    required this.queue,
    required this.index,
    required this.place,
    required this.canDownload,
    required this.isNew,
    required this.speed,
    required this.selection,
    required this.open,
    required this.notesKey,
    required this.onOpen,
  });

  final PodcastEpisodeView view;
  final List<PodcastEpisodeView> queue;
  final int index;
  final SpokenRowPlace place;
  final bool canDownload;
  final bool isNew;
  final double speed;
  final PodcastEpisodeSelection selection;
  final bool open;
  final Key? notesKey;
  final ValueChanged<BuildContext> onOpen;

  static final _lines = <String, String>{};

  /// The notes as one line, kept so a rebuild does not parse them again.
  static String _notesOf(PodcastEpisode episode) {
    if (_lines.length > 300) _lines.clear();
    return _lines[episode.id] ??= editorialNotesLine(episode.description);
  }

  HeardState get _state => view.isPlayed
      ? HeardState.heard
      : view.isInProgress
      ? HeardState.partly
      : isNew
      ? HeardState.fresh
      : HeardState.unheard;

  /// What is still to hear at the show's speed; null without a length.
  Duration? get _left {
    final progress = view.progress;
    final started =
        view.isInProgress &&
        progress != null &&
        progress.duration > Duration.zero;
    final left = started ? progress.remaining : view.episode.duration;
    return left == null || left <= Duration.zero
        ? null
        : spokenMinutes(left, speed);
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final current = ref.watch(
      currentMediaItemProvider.select((item) => item.value?.id == view.id),
    );
    final playing = current && ref.watch(playbackPlayingProvider);
    final selecting = selection.active;
    void play() => ignorePodcastFuture(
      current
          ? ref.read(musicPlayerControllerProvider).togglePlayPause(playing)
          : ref.read(podcastEpisodePlayerProvider).play(queue, index),
    );
    void open() => onOpen(context);
    void tap() {
      if (selecting) return selection.onTap();
      final act = current ? play : open;
      if (!isDesktopPlatform) return act();
      handleDesktopRowClick(
        view.id,
        select: selection.onModifierClick,
        activate: act,
      );
    }

    void menu(Offset position) => showPodcastEpisodeMenu(
      context,
      ref,
      view,
      position: position,
      canDownload: canDownload,
      onSelect: selecting ? null : selection.onStart,
    );
    return Semantics(
      expanded: selecting || current ? null : this.open,
      child: SpokenRow(
        place: place,
        height: isDesktopPlatform ? 54 : 74,
        current: current,
        selected: selecting && selection.selected,
        open: this.open && !current,
        onTap: tap,
        onLongPress: selecting
            ? selection.onHold
            : () => menu(contextMenuOriginOf(context) ?? Offset.zero),
        onMenu: menu,
        queueSwipe: mediaQueueSwipe(ref, () async => [playable]),
        swipes: !selecting,
        player: selecting
            ? null
            : (context, hovered) => TableRowPlayer(
                title: view.episode.title,
                artist: null,
                color: Theme.of(context).colorScheme.onPrimaryContainer,
                hovered: hovered,
                isLive: () =>
                    context.mounted &&
                    ref.read(currentMediaItemProvider).value?.id == view.id,
                trailing: 24,
              ),
        builder: (context, hovered) => Column(
          mainAxisSize: MainAxisSize.min,
          mainAxisAlignment: MainAxisAlignment.center,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            _face(context, hovered, current: current, playing: playing, play),
            _Unfold(
              open: this.open && !current,
              child: _Notes(
                key: notesKey,
                text: _notesOf(view.episode),
                started: view.isInProgress,
                onPlay: play,
                onNext: ref.watch(playerUiEnabledProvider)
                    ? () => unawaited(
                        ref
                            .read(musicPlayerControllerProvider)
                            .playNext(playable)
                            .then((_) {
                              if (context.mounted) {
                                showPodcastMessage(
                                  context,
                                  context.l10n.snackbarPlayingNext,
                                );
                              }
                            }),
                      )
                    : null,
                onDetails: () =>
                    unawaited(showPodcastEpisodeDetails(context, view)),
              ),
            ),
          ],
        ),
      ),
    );
  }

  PlayableMedia get playable => episodePlayable(
    view.episode,
    view.show,
    downloadedPath: view.downloadedPath,
  );

  Widget _face(
    BuildContext context,
    ValueListenable<bool> hovered,
    VoidCallback play, {
    required bool current,
    required bool playing,
  }) {
    final l10n = context.l10n;
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final selecting = selection.active;
    final state = _state;
    final left = _left;
    final date = view.episode.published;
    final day = date == null ? null : podcastDateLabel(context, date);
    final status = switch (state) {
      HeardState.partly when left != null => l10n.podcastTimeLeft(
        podcastLengthLabel(context, left),
      ),
      HeardState.heard => l10n.podcastPlayed,
      _ => null,
    };
    final ink = selecting && selection.selected
        ? scheme.onSecondaryContainer
        : current
        ? scheme.onPrimaryContainer
        : state == HeardState.heard
        ? scheme.onSurfaceVariant
        : scheme.onSurface;
    final quiet = theme.textTheme.bodyMedium?.copyWith(
      color: current || selecting && selection.selected
          ? ink
          : scheme.onSurfaceVariant,
      fontFeatures: const [FontFeature.tabularFigures()],
    );
    final notes = isDesktopPlatform ? _notesOf(view.episode) : '';
    final under = [
      if (!isDesktopPlatform) ?day,
      ?status,
      if (notes.isNotEmpty) notes,
    ].join(' · ');
    final Widget mark;
    if (selecting) {
      mark = Semantics(
        checked: selection.selected,
        child: AnimatedSelectionCheckbox(
          selected: selection.selected,
          colorScheme: scheme,
          size: 24,
        ),
      );
    } else if (current) {
      mark = NowPlayingIndicator(playing: playing, color: ink);
    } else {
      mark = ValueListenableBuilder(
        valueListenable: hovered,
        builder: (context, hovered, _) => MinutesDisc(
          state: state,
          minutes: left?.inMinutes,
          left: view.progress == null ? 1 : 1 - view.progress!.fraction,
          hovered: hovered,
          label:
              '${state == HeardState.partly ? l10n.actionResume : l10n.tooltipPlay}'
              ', ${view.episode.title}',
          onTap: play,
        ),
      );
    }
    final side = MinutesDisc.sideOnPage;
    final pad = isDesktopPlatform ? 9.0 : 10.0;
    return Padding(
      padding: EdgeInsetsDirectional.fromSTEB(
        isDesktopPlatform ? 14 : 12,
        pad,
        isDesktopPlatform ? 12 : 10,
        pad,
      ),
      child: Row(
        children: [
          SizedBox.square(
            dimension: side,
            child: Center(child: mark),
          ),
          SizedBox(width: isDesktopPlatform ? 14 : 12),
          Expanded(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  view.episode.title,
                  maxLines: isDesktopPlatform ? 1 : 2,
                  overflow: TextOverflow.ellipsis,
                  style:
                      (isDesktopPlatform
                              ? theme.textTheme.bodyMedium
                              : theme.textTheme.bodyLarge)
                          ?.copyWith(
                            color: ink,
                            fontWeight: FontWeight.w600,
                            letterSpacing: 0,
                            height: 1.2,
                          ),
                ),
                if (under.isNotEmpty || state == HeardState.fresh)
                  Padding(
                    padding: const EdgeInsets.only(top: 2),
                    child: Text.rich(
                      TextSpan(
                        children: [
                          if (state == HeardState.fresh)
                            TextSpan(
                              text: '${l10n.podcastNew}  ',
                              style: TextStyle(
                                color: current ? ink : scheme.primary,
                                fontWeight: FontWeight.w700,
                              ),
                            ),
                          TextSpan(text: under),
                        ],
                      ),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: quiet,
                    ),
                  ),
              ],
            ),
          ),
          const SizedBox(width: 8),
          if (isDesktopPlatform && day != null) ...[
            Text(day, style: quiet),
            const SizedBox(width: 8),
          ],
          PodcastDownloadControl(view: view, canDownload: canDownload),
        ],
      ),
    );
  }
}

/// Opens [child] under a row and closes it, and leaves nothing while closed.
class _Unfold extends StatelessWidget {
  const _Unfold({required this.open, required this.child});

  final bool open;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final motion = AppMotion.spatial(
      context,
      const AppMotionSpec(Duration(milliseconds: 260), Curves.easeOutCubic),
    );
    return TweenAnimationBuilder<double>(
      tween: Tween(begin: 0, end: open ? 1 : 0),
      duration: motion.duration,
      curve: motion.curve,
      // Its full size is known from the first frame it opens in.
      builder: (context, along, child) => along <= 0 && !open
          ? const SizedBox(width: double.infinity)
          : ClipRect(
              child: Align(
                alignment: Alignment.topCenter,
                heightFactor: math.max(0, along),
                child: Opacity(opacity: segment(along, .2, .9), child: child),
              ),
            ),
      child: child,
    );
  }
}

/// What an episode is about, with what can be done with it.
class _Notes extends StatelessWidget {
  const _Notes({
    super.key,
    required this.text,
    required this.started,
    required this.onPlay,
    required this.onNext,
    required this.onDetails,
  });

  final String text;
  final bool started;
  final VoidCallback onPlay;

  /// Null while nothing here queues.
  final VoidCallback? onNext;
  final VoidCallback onDetails;

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    Widget button(
      IconData icon,
      String label,
      VoidCallback onPressed, {
      bool main = false,
    }) => SpokenPill(
      label: label,
      height: isDesktopPlatform ? 36 : 44,
      fill: main ? scheme.primary : scheme.secondaryContainer,
      ink: main ? scheme.onPrimary : scheme.onSecondaryContainer,
      onPressed: onPressed,
      child: Padding(
        padding: const EdgeInsetsDirectional.only(start: 12, end: 16),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          spacing: 6,
          children: [AppIcon(icon, size: 20), Text(label)],
        ),
      ),
    );
    return Padding(
      padding: EdgeInsetsDirectional.fromSTEB(
        isDesktopPlatform ? 14 + MinutesDisc.sideOnPage + 14 : 18,
        isDesktopPlatform ? 0 : 4,
        18,
        isDesktopPlatform ? 14 : 16,
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        spacing: 12,
        children: [
          if (text.isNotEmpty)
            Text(
              text,
              maxLines: 6,
              overflow: TextOverflow.ellipsis,
              style: theme.textTheme.bodyMedium?.copyWith(
                color: scheme.onSurface,
                height: 1.42,
              ),
            ),
          Wrap(
            spacing: 6,
            runSpacing: 6,
            children: [
              button(
                Icons.play_arrow_rounded,
                started ? l10n.actionResume : l10n.tooltipPlay,
                onPlay,
                main: true,
              ),
              if (onNext case final onNext?)
                button(Icons.playlist_play, l10n.trackPlayNext, onNext),
              button(Icons.notes_rounded, l10n.podcastShowNotes, onDetails),
            ],
          ),
        ],
      ),
    );
  }
}
