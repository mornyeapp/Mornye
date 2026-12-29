import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mornye/l10n/l10n.dart';
import 'package:mornye/providers/audiobook_provider.dart';
import 'package:mornye/providers/music_player_provider.dart';
import 'package:mornye/services/media_progress.dart';
import 'package:mornye/theme/app_motion.dart';
import 'package:mornye/theme/material_motion.dart';
import 'package:mornye/utils/desktop_platform.dart';
import 'package:mornye/widgets/app_icon.dart';
import 'package:mornye/widgets/app_icon_button.dart';
import 'package:mornye/widgets/audiobooks/audiobook_bookmark_menu.dart';
import 'package:mornye/widgets/audiobooks/audiobook_view_data.dart';
import 'package:mornye/widgets/audiobooks/audiobook_widgets.dart';
import 'package:mornye/widgets/desktop/context_menu.dart';
import 'package:mornye/widgets/now_playing_indicator.dart';
import 'package:mornye/widgets/row_player_face.dart' show TableRowPlayer;
import 'package:mornye/widgets/spoken/spoken_now.dart';
import 'package:mornye/widgets/spoken/spoken_parts.dart';
import 'package:mornye/widgets/spoken/spoken_rows.dart';

/// Before the words of a row: its number, its disc or its glyph.
double get _leading => isDesktopPlatform ? 56 : 62;

EdgeInsetsGeometry get _padding => EdgeInsetsDirectional.only(
  end: isDesktopPlatform ? 20 : 18,
  top: isDesktopPlatform ? 4 : 8,
  bottom: isDesktopPlatform ? 4 : 8,
);

TextStyle _titleStyle(BuildContext context, Color color) {
  final theme = Theme.of(context).textTheme;
  return (isDesktopPlatform ? theme.bodyMedium : theme.bodyLarge)!.copyWith(
    color: color,
    fontWeight: FontWeight.w600,
    letterSpacing: 0,
  );
}

TextStyle _quietStyle(BuildContext context, Color color) => Theme.of(context)
    .textTheme
    .bodyMedium!
    .copyWith(color: color, fontFeatures: const [FontFeature.tabularFigures()]);

/// The chapters of a book. The ones already heard stand folded behind one
/// row, and the one that plays is the player.
class BookChapterRows extends ConsumerStatefulWidget {
  const BookChapterRows({
    super.key,
    required this.book,
    required this.rows,
    required this.stored,
    required this.progress,
    required this.missing,
    required this.playingPart,
    required this.playing,
    required this.speed,
    required this.pointed,
    required this.onPlay,
    required this.onResume,
  });

  final Audiobook book;
  final List<AudiobookOutlineRow> rows;
  final Map<String, MediaProgress> stored;
  final AudiobookProgress? progress;
  final Set<int> missing;

  /// The file the player has, whether or not it plays.
  final int? playingPart;
  final bool playing;
  final double speed;

  /// The chapter under the pointer, here or on the book's line.
  final ValueNotifier<int?> pointed;

  /// Plays a chapter from its start.
  final ValueChanged<AudiobookOutlineRow> onPlay;

  /// Goes on where listening stopped, or pauses.
  final VoidCallback onResume;

  @override
  ConsumerState<BookChapterRows> createState() => _BookChapterRowsState();
}

class _BookChapterRowsState extends ConsumerState<BookChapterRows>
    with SingleTickerProviderStateMixin {
  late final _fold = AnimationController(vsync: this)
    ..addStatusListener((status) {
      if (status.isDismissed) setState(() {});
    });
  bool _open = false;

  int _counted = 0;
  Duration _time = Duration.zero;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_fold.isAnimating &&
        (MediaQuery.disableAnimationsOf(context) ||
            !TickerMode.valuesOf(context).enabled)) {
      _fold.value = _open ? 1 : 0;
    }
  }

  @override
  void didUpdateWidget(BookChapterRows oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (!identical(oldWidget.rows, widget.rows)) {
      _counted = 0;
      _time = Duration.zero;
    }
  }

  @override
  void dispose() {
    _fold.dispose();
    super.dispose();
  }

  /// A fold lays out all of its chapters on each frame.
  bool _slides(int heard) {
    if (MediaQuery.disableAnimationsOf(context) ||
        !TickerMode.valuesOf(context).enabled) {
      return false;
    }
    final limit = switch (MaterialMotionScope.of(context)) {
      MaterialMotionTier.low => 4,
      MaterialMotionTier.mid => 10,
      MaterialMotionTier.high || MaterialMotionTier.flagship => 30,
    };
    return heard <= limit;
  }

  void _toggle(bool slides) {
    setState(() => _open = !_open);
    if (!slides) {
      _fold.value = _open ? 1 : 0;
      return;
    }
    final motion = AppMotion.spatial(
      context,
      const AppMotionSpec(Duration.zero, Curves.linear),
    );
    final duration = motion.duration * .7;
    const curve = Curves.easeOutCubic;
    // Only [AnimationController.animateBack] ends as dismissed.
    _open
        ? _fold.animateTo(1, duration: duration, curve: curve)
        : _fold.animateBack(0, duration: duration, curve: curve);
  }

  @override
  Widget build(BuildContext context) {
    final rows = widget.rows;
    final part = widget.playingPart;
    final progress = widget.progress;
    // Only a change of chapter rebuilds the list, not each position tick.
    final now = part != null
        ? ref.watch(
            playbackPositionProvider.select(
              (position) => audiobookRowAt(rows, part, position),
            ),
          )
        : progress != null && progress.inProgress
        ? audiobookRowAt(rows, progress.currentPart, progress.position)
        : null;
    final finished = part == null && (progress?.finished ?? false);
    final heard = now ?? 0;
    final folds = heard >= 2;
    final slides = folds && _slides(heard);
    final hides = folds && !_open && (!slides || _fold.isDismissed);
    final count = !folds
        ? rows.length
        : hides
        ? rows.length - heard + 1
        : rows.length + 1;
    final chapters = SpokenRows(
      count: count,
      itemBuilder: (context, index) {
        final place = (first: index == 0, last: index == count - 1);
        if (folds && index == 0) {
          return _FoldRow(
            key: const ValueKey('audiobook-heard'),
            place: place,
            heard: heard,
            time: _timeOf(heard),
            open: _open,
            onTap: () => _toggle(slides),
          );
        }
        final at = !folds
            ? index
            : hides
            ? heard + index - 1
            : index - 1;
        final row = rows[at];
        final chapter = _ChapterRow(
          key: ValueKey('audiobook-row:${row.partIndex}:${row.chapterIndex}'),
          place: place,
          row: row,
          heard:
              finished ||
              at < heard ||
              at != now &&
                  (widget
                          .stored[widget.book.partMediaId(row.partIndex)]
                          ?.finished ??
                      false),
          missing: widget.missing.contains(row.partIndex),
          current: part != null && at == now,
          playing: widget.playing,
          left: part == null && at == now ? _leftOf(row) : null,
          speed: widget.speed,
          onPointed: (on) {
            if (on) {
              widget.pointed.value = at;
            } else if (widget.pointed.value == at) {
              widget.pointed.value = null;
            }
          },
          index: at,
          onTap: at == now ? widget.onResume : () => widget.onPlay(row),
        );
        if (!slides || at >= heard) return chapter;
        return SizeTransition(
          sizeFactor: _fold,
          alignment: Alignment.topCenter,
          child: FadeTransition(opacity: _fold, child: chapter),
        );
      },
    );
    if (isDesktopPlatform) return chapters;
    return ValueListenableBuilder(
      valueListenable: widget.pointed,
      builder: (context, row, child) => _PointedChapter(row, child: child!),
      child: chapters,
    );
  }

  /// Keep the total through the last fold and add or subtract the chapters
  /// crossed since. A long book can have hundreds of rows behind the fold.
  Duration _timeOf(int count) {
    while (_counted < count) {
      _time += widget.rows[_counted++].length ?? Duration.zero;
    }
    while (_counted > count) {
      _time -= widget.rows[--_counted].length ?? Duration.zero;
    }
    return _time;
  }

  /// What is left of the chapter listening stopped in, and its share.
  ({Duration time, double share})? _leftOf(AudiobookOutlineRow row) {
    final progress = widget.progress;
    final length = row.length;
    if (progress == null || length == null || length <= Duration.zero) {
      return (time: Duration.zero, share: 1);
    }
    final left = row.start + length - progress.position;
    return (
      time: left < Duration.zero ? Duration.zero : left,
      share: (left.inMilliseconds / length.inMilliseconds).clamp(0.0, 1.0),
    );
  }
}

/// The chapters already heard, as one row.
class _FoldRow extends StatelessWidget {
  const _FoldRow({
    super.key,
    required this.place,
    required this.heard,
    required this.time,
    required this.open,
    required this.onTap,
  });

  final SpokenRowPlace place;
  final int heard;
  final Duration time;
  final bool open;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final scheme = Theme.of(context).colorScheme;
    final turn = AppMotion.spatialFast(
      context,
      const AppMotionSpec(Duration.zero, Curves.linear),
    );
    final facts = [
      l10n.audiobookPlayed,
      if (time > Duration.zero) audiobookLength(context, time),
    ].join(' · ');
    final quiet = _quietStyle(context, scheme.onSurfaceVariant);
    final side = isDesktopPlatform ? 26.0 : 34.0;
    return Semantics(
      expanded: open,
      child: SpokenRow(
        place: place,
        height: isDesktopPlatform ? 46 : 62,
        onTap: onTap,
        builder: (context, _) => Padding(
          padding: _padding,
          child: Row(
            children: [
              SizedBox(
                width: _leading,
                child: Center(
                  child: Container(
                    width: side,
                    height: side,
                    decoration: BoxDecoration(
                      color: scheme.surfaceContainerHighest,
                      shape: BoxShape.circle,
                    ),
                    child: AppIcon(
                      Icons.check_rounded,
                      size: side * .55,
                      color: scheme.onSurfaceVariant,
                    ),
                  ),
                ),
              ),
              Expanded(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      l10n.audiobookChaptersTo(heard),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: _titleStyle(context, scheme.onSurfaceVariant),
                    ),
                    if (!isDesktopPlatform)
                      Text(
                        facts,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: quiet,
                      ),
                  ],
                ),
              ),
              if (isDesktopPlatform) Text(facts, style: quiet),
              const SizedBox(width: 10),
              AnimatedRotation(
                turns: open ? .5 : 0,
                duration: turn.duration,
                curve: turn.curve,
                child: AppIcon(
                  Icons.expand_more_rounded,
                  color: scheme.onSurfaceVariant,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// When the finger crosses a boundary only two chapter backgrounds change.
class _PointedChapter extends InheritedModel<int> {
  const _PointedChapter(this.row, {required super.child});

  final int? row;

  static bool isAt(BuildContext context, int index) =>
      InheritedModel.inheritFrom<_PointedChapter>(
        context,
        aspect: index,
      )?.row ==
      index;

  @override
  bool updateShouldNotify(_PointedChapter oldWidget) => row != oldWidget.row;

  @override
  bool updateShouldNotifyDependent(_PointedChapter oldWidget, Set<int> rows) =>
      rows.contains(row) || rows.contains(oldWidget.row);
}

class _ChapterRow extends StatelessWidget {
  const _ChapterRow({
    super.key,
    required this.place,
    required this.row,
    required this.index,
    required this.heard,
    required this.missing,
    required this.current,
    required this.playing,
    required this.left,
    required this.speed,
    required this.onPointed,
    required this.onTap,
  });

  final SpokenRowPlace place;
  final AudiobookOutlineRow row;
  final int index;
  final bool heard;
  final bool missing;

  /// The player has it.
  final bool current;
  final bool playing;

  /// Set where listening stopped.
  final ({Duration time, double share})? left;
  final double speed;
  final ValueChanged<bool> onPointed;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final title = row.title.isEmpty
        ? context.l10n.audiobookChapterNumber(row.number)
        : row.title;
    final stopped = left != null;
    return Opacity(
      opacity: missing ? .5 : 1,
      child: SpokenRow(
        place: place,
        height: isDesktopPlatform ? 46 : (stopped ? 72 : 62),
        current: current,
        onTap: missing ? null : onTap,
        onPointed: isDesktopPlatform ? onPointed : null,
        player: (context, hovered) => TableRowPlayer(
          title: title,
          artist: null,
          color: Theme.of(context).colorScheme.onPrimaryContainer,
          hovered: hovered,
          isLive: () => context.mounted && current,
          trailing: 24,
        ),
        builder: (context, _) {
          final face = _face(context, title);
          if (isDesktopPlatform) return face;
          return Builder(
            builder: (context) => ColoredBox(
              color: Theme.of(context).colorScheme.primary.withValues(
                alpha: _PointedChapter.isAt(context, index) ? .1 : 0,
              ),
              child: face,
            ),
          );
        },
      ),
    );
  }

  Widget _face(BuildContext context, String title) {
    final l10n = context.l10n;
    final scheme = Theme.of(context).colorScheme;
    final left = this.left;
    final ink = current
        ? scheme.onPrimaryContainer
        : heard
        ? scheme.onSurfaceVariant
        : scheme.onSurface;
    final quietInk = current ? ink : scheme.onSurfaceVariant;
    final quiet = _quietStyle(context, quietInk);
    final length = row.length;
    final known = length != null && length > Duration.zero;
    final leftTime = left == null || left.time <= Duration.zero
        ? null
        : l10n.audiobookTimeLeft(
            audiobookLength(context, spokenMinutes(left.time, speed)),
          );
    final under = [
      if (missing) l10n.audiobookFileMissing,
      if (!missing && left != null) l10n.audiobookStoppedHere,
      if (!missing && !isDesktopPlatform) ?leftTime,
    ].join(' · ');
    final Widget mark;
    if (current) {
      mark = NowPlayingIndicator(playing: playing, color: ink);
    } else if (left != null) {
      mark = ExcludeSemantics(
        child: IgnorePointer(
          child: MinutesDisc(
            state: HeardState.partly,
            minutes: leftTime == null
                ? null
                : spokenMinutes(left.time, speed).inMinutes,
            left: left.share,
            label: '',
            onTap: null,
            radius: isDesktopPlatform ? 15 : 19,
          ),
        ),
      );
    } else {
      mark = Text(
        '${row.number}',
        style: quiet.copyWith(fontWeight: FontWeight.w500),
      );
    }
    return Semantics(
      value: heard && !current ? l10n.audiobookPlayed : null,
      child: Padding(
        padding: _padding,
        child: Row(
          children: [
            SizedBox(
              width: _leading,
              child: Center(child: mark),
            ),
            Expanded(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    title,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: _titleStyle(context, ink),
                  ),
                  if (under.isNotEmpty && !isDesktopPlatform)
                    Text(
                      under,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: quiet,
                    ),
                ],
              ),
            ),
            const SizedBox(width: 12),
            if (isDesktopPlatform) ...[
              if (under.isNotEmpty) ...[
                Text(under, style: quiet.copyWith(color: scheme.primary)),
                const SizedBox(width: 20),
              ],
              if (row.isChapter)
                SizedBox(
                  width: 72,
                  child: Text(
                    audiobookClock(row.start),
                    textAlign: TextAlign.end,
                    style: quiet,
                  ),
                ),
              ConstrainedBox(
                constraints: const BoxConstraints(minWidth: 88),
                child: Text(
                  leftTime ?? (known ? audiobookLength(context, length) : ''),
                  textAlign: TextAlign.end,
                  style: quiet,
                ),
              ),
            ] else if (known && left == null)
              Text(audiobookLength(context, length), style: quiet),
          ],
        ),
      ),
    );
  }
}

/// The places the listener kept in the book.
class BookmarkRows extends ConsumerWidget {
  const BookmarkRows({
    super.key,
    required this.book,
    required this.rows,
    required this.bookmarks,
    required this.onPlay,
  });

  final Audiobook book;
  final List<AudiobookOutlineRow> rows;
  final List<AudiobookBookmark> bookmarks;
  final ValueChanged<AudiobookBookmark> onPlay;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    if (bookmarks.isEmpty) {
      return SliverToBoxAdapter(
        child: SpokenEmpty(
          icon: Icons.bookmark_add_outlined,
          text: context.l10n.audiobookBookmarksHint,
        ),
      );
    }
    return SpokenRows(
      count: bookmarks.length,
      itemBuilder: (context, index) => _row(context, ref, index),
    );
  }

  Widget _row(BuildContext context, WidgetRef ref, int index) {
    final scheme = Theme.of(context).colorScheme;
    final bookmark = bookmarks[index];
    final place = audiobookBookmarkPlace(context, book, rows, bookmark);
    final clock = audiobookClock(bookmark.position);
    final noted = bookmark.note.isNotEmpty;
    final quiet = _quietStyle(context, scheme.onSurfaceVariant);
    void menu(Offset position) => unawaited(
      showAudiobookBookmarkMenu(
        context,
        ref,
        bookmark,
        position: position,
        place: place,
      ),
    );
    return SpokenRow(
      key: ValueKey('audiobook-bookmark:${bookmark.id}'),
      place: (first: index == 0, last: index == bookmarks.length - 1),
      height: isDesktopPlatform ? 54 : 68,
      onTap: () => onPlay(bookmark),
      onLongPress: () => menu(contextMenuOriginOf(context) ?? Offset.zero),
      onMenu: menu,
      builder: (context, _) => Padding(
        padding: _padding.add(const EdgeInsetsDirectional.only(end: -10)),
        child: Row(
          children: [
            SizedBox(
              width: _leading,
              child: AppIcon(
                Icons.bookmark_rounded,
                size: isDesktopPlatform ? 20 : 24,
                color: scheme.primary,
              ),
            ),
            Expanded(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    noted ? bookmark.note : place,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: _titleStyle(context, scheme.onSurface),
                  ),
                  Text(
                    noted ? '$place · $clock' : clock,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: quiet,
                  ),
                ],
              ),
            ),
            Builder(
              builder: (button) => AppIconButton(
                tooltip: MaterialLocalizations.of(context).showMenuTooltip,
                icon: const AppIcon(Icons.more_horiz),
                onPressed: () => menu(
                  contextMenuPositionBelow(button) ??
                      contextMenuOriginOf(button) ??
                      Offset.zero,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
