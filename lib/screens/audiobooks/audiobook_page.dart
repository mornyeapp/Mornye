import 'dart:async';
import 'dart:math' as math;

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mornye/l10n/l10n.dart';
import 'package:mornye/providers/audiobook_provider.dart';
import 'package:mornye/providers/music_player_provider.dart';
import 'package:mornye/services/media_kind.dart';
import 'package:mornye/services/media_progress.dart';
import 'package:mornye/widgets/album_detail_header.dart';
import 'package:mornye/widgets/animation_utils.dart';
import 'package:mornye/widgets/app_icon.dart';
import 'package:mornye/widgets/app_snack_bar.dart';
import 'package:mornye/widgets/audiobooks/audiobook_view_data.dart';
import 'package:mornye/widgets/audiobooks/audiobook_widgets.dart';
import 'package:mornye/widgets/audiobooks/book_line.dart';
import 'package:mornye/widgets/audiobooks/book_rows.dart';
import 'package:mornye/widgets/audiobooks/book_timeline.dart';
import 'package:mornye/widgets/collection_hero/collection_hero.dart';
import 'package:mornye/widgets/collection_hero/hero_buttons.dart';
import 'package:mornye/widgets/collection_hero/hero_scope.dart'
    show collectionListMargin;
import 'package:mornye/widgets/collection_scaffold.dart';
import 'package:mornye/widgets/desktop/context_menu.dart';
import 'package:mornye/widgets/header_toolbar_actions.dart';
import 'package:mornye/widgets/loaded_sliver_fade_in.dart' show fadeLoadedState;
import 'package:mornye/widgets/motion/rolling_count_text.dart';
import 'package:mornye/widgets/playback_tempo_sheet.dart'
    show playbackSpeedLabel;
import 'package:mornye/widgets/spoken/spoken_now.dart';
import 'package:mornye/widgets/spoken/spoken_parts.dart';

/// Plays file [partIndex] of the book at [position], or from where its
/// listening stopped.
typedef PlayBookPart =
    Future<void> Function({int? partIndex, Duration? position, bool paused});

/// One audiobook in the Material style: the time it still takes beside its
/// cover, the whole book on one line, then its chapters or its bookmarks.
class AudiobookPage extends ConsumerStatefulWidget {
  const AudiobookPage({
    super.key,
    required this.book,
    required this.stored,
    required this.rows,
    required this.missing,
    required this.playingPart,
    required this.playing,
    required this.scrollController,
    required this.showTitle,
    required this.background,
    required this.cover,
    required this.menu,
    required this.onPlay,
    required this.missingNote,
  });

  final Audiobook book;
  final Map<String, MediaProgress> stored;

  /// Null while they load.
  final List<AudiobookOutlineRow>? rows;
  final Set<int> missing;

  /// The file the player has, whether or not it plays.
  final int? playingPart;
  final bool playing;

  final ScrollController scrollController;
  final ValueNotifier<bool> showTitle;
  final Widget background;
  final Widget Function(BuildContext context, double side) cover;
  final List<List<ContextMenuAction>> Function(AudiobookProgress progress) menu;
  final PlayBookPart onPlay;

  /// Shown over the rows while files are missing.
  final Widget? missingNote;

  @override
  ConsumerState<AudiobookPage> createState() => _AudiobookPageState();
}

enum _Tab { chapters, bookmarks }

class _AudiobookPageState extends ConsumerState<AudiobookPage> {
  /// Where the listener is in the whole book.
  final _place = ValueNotifier(Duration.zero);
  final _pointed = ValueNotifier<int?>(null);

  /// Where the book was before a long jump, for a few seconds.
  final _back = ValueNotifier<Duration?>(null);
  Timer? _backTimer;

  /// Where a jump went, until the player tells the same.
  Duration? _jumpedTo;
  Timer? _jumpTimer;

  _Tab _tab = _Tab.chapters;
  bool _switched = false;

  /// The line opens once: turning a tablet builds it anew in another place.
  bool _lineOpened = false;

  late AudiobookProgress _progress;
  Audiobook? _timelineBook;
  List<AudiobookOutlineRow>? _timelineRows;
  BookTimeline? _timeline;

  static const _backFor = Duration(seconds: 9);
  static const _longJump = Duration(seconds: 20);

  Audiobook get _book => widget.book;

  @override
  void dispose() {
    _backTimer?.cancel();
    _jumpTimer?.cancel();
    _place.dispose();
    _pointed.dispose();
    _back.dispose();
    super.dispose();
  }

  void _syncTimeline() {
    final rows = widget.rows;
    if (identical(_timelineBook, _book) && identical(_timelineRows, rows)) {
      return;
    }
    _timelineBook = _book;
    _timelineRows = rows;
    _timeline = BookTimeline.of(
      _book,
      rows ??
          // Its files until the chapters are read, which keep its length.
          [
            for (final part in _book.parts)
              AudiobookOutlineRow(
                number: part.index + 1,
                partIndex: part.index,
                title: part.title,
                length: part.duration,
              ),
          ],
    );
  }

  /// Follows the player while it has the book, else the kept place.
  void _syncPlace() {
    final timeline = _timeline;
    final playingPart = widget.playingPart;
    final Duration to;
    if (timeline == null) {
      return;
    } else if (playingPart != null) {
      to = timeline.placeOf(playingPart, ref.read(playbackPositionProvider));
    } else if (_progress.finished) {
      to = timeline.total;
    } else if (_progress.started) {
      to = timeline.placeOf(_progress.currentPart, _progress.position);
    } else {
      to = Duration.zero;
    }
    final jumped = _jumpedTo;
    if (jumped != null) {
      if ((to - jumped).abs() > const Duration(seconds: 3)) return;
      _jumpedTo = null;
    }
    _place.value = to;
  }

  bool get _atStart =>
      widget.playingPart == null && !_progress.started && !_progress.finished;

  bool get _finished => widget.playingPart == null && _progress.finished;

  /// Moves the book to [place]. It only plays on if it [plays] already.
  void _jump(Duration place, {bool? plays}) {
    final timeline = _timeline;
    if (timeline == null) return;
    final from = _place.value;
    if ((place - from).abs() > _longJump && from > Duration.zero) {
      _back.value = _finished ? null : from;
      _backTimer?.cancel();
      _backTimer = Timer(_backFor, () => _back.value = null);
    } else {
      _back.value = null;
    }
    final (:part, :position) = timeline.fileAt(place);
    _place.value = _jumpedTo = place;
    _jumpTimer?.cancel();
    _jumpTimer = Timer(const Duration(seconds: 2), () {
      _jumpedTo = null;
      _syncPlace();
    });
    unawaited(_go(part, position, plays: plays));
  }

  Future<void> _go(int part, Duration position, {bool? plays}) async {
    final controller = ref.read(musicPlayerControllerProvider);
    final playingPart = widget.playingPart;
    if (playingPart == part) {
      await controller.seek(position);
      if ((plays ?? false) && !widget.playing) {
        await controller.togglePlayPause(false);
      }
      return;
    }
    if (widget.playing || (plays ?? false)) {
      await widget.onPlay(partIndex: part, position: position);
      return;
    }
    // A paused player takes the other file and stays paused.
    if (playingPart != null) {
      await widget.onPlay(partIndex: part, position: position, paused: true);
    }
    // Nothing of the book plays: only its place moves.
    try {
      await ref
          .read(audiobookProgressStoreProvider)
          .save(
            mediaId: _book.partMediaId(part),
            kind: MediaKind.book,
            collectionId: _book.id,
            position: position,
            duration: _book.partAt(part)?.duration,
          );
    } catch (error) {
      if (mounted) showCannotOpenFileSnackBar(context, error);
    }
  }

  void _togglePlay() {
    if (widget.playingPart == null) {
      unawaited(widget.onPlay());
      return;
    }
    unawaited(
      ref.read(musicPlayerControllerProvider).togglePlayPause(widget.playing),
    );
  }

  /// Plays file [part] from [position], through the line when the book has
  /// one, so the way back is offered.
  void _playFrom(int part, Duration position) {
    final timeline = _timeline;
    if (timeline == null) {
      unawaited(_go(part, position, plays: true));
    } else {
      _jump(timeline.placeOf(part, position), plays: true);
    }
  }

  /// Where listening stopped inside file [part], or its start.
  Duration _keptIn(int part) {
    final kept = widget.stored[_book.partMediaId(part)];
    return kept == null || kept.finished ? Duration.zero : kept.position;
  }

  void _select(_Tab tab) {
    if (tab == _tab) return;
    setState(() {
      _tab = tab;
      _switched = true;
    });
  }

  Future<void> _addBookmark(List<AudiobookBookmark> bookmarks) async {
    final playingPart = widget.playingPart;
    final part = playingPart ?? _progress.currentPart;
    final position = playingPart != null
        ? ref.read(playbackPositionProvider)
        : _progress.position;
    final marked = bookmarks.any(
      (bookmark) =>
          bookmark.partIndex == part &&
          (bookmark.position - position).abs() < const Duration(seconds: 8),
    );
    if (!marked) {
      await ref
          .read(audiobooksProvider.notifier)
          .addBookmark(_book.id, partIndex: part, position: position);
    }
    if (!mounted) return;
    showAppSnackBar(
      context,
      content: Text(
        marked
            ? context.l10n.audiobookAlreadyMarked
            : context.l10n.audiobookBookmarkAdded,
      ),
    );
  }

  static const _speeds = [0.8, 1.0, 1.1, 1.2, 1.3, 1.5, 1.7, 2.0, 2.5, 3.0];

  void _askSpeed(BuildContext button, double speed) {
    final l10n = context.l10n;
    final speeds = {..._speeds, speed}.toList()..sort();
    unawaited(
      showHeaderMenu(
        button,
        choiceTitle: l10n.playbackTempoSpeed,
        groups: [
          [
            for (final choice in speeds)
              ContextMenuAction(
                icon: Icons.speed_rounded,
                label: playbackSpeedLabel(l10n, choice),
                checked: choice == speed,
                onSelected: () =>
                    unawaited(setSpokenSpeed(ref, _book.id, choice)),
              ),
          ],
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    _progress = AudiobookProgress.of(_book, widget.stored);
    _syncTimeline();
    if (widget.playingPart != null) {
      ref.listen(
        playbackPositionProvider.select((position) => position.inSeconds),
        (_, _) => _syncPlace(),
      );
    }
    _syncPlace();
    final speed = ref.watch(spokenSpeedProvider(_book.id));
    final bookmarks =
        ref.watch(audiobookBookmarksProvider(_book.id)).value ??
        const <AudiobookBookmark>[];
    final rows = widget.rows;
    final pane = collectionFormOf(context) == CollectionForm.pane;
    final margin = EdgeInsets.symmetric(horizontal: collectionListMargin);
    final line = _line(context, bookmarks, tall: !_onPhone(context));
    final chips = SpokenChips<_Tab>(
      selected: _tab,
      onSelected: _select,
      chips: [
        (
          value: _Tab.chapters,
          label: context.l10n.audiobookChapters,
          count: null,
        ),
        (
          value: _Tab.bookmarks,
          label: context.l10n.audiobookBookmarks,
          count: bookmarks.length,
        ),
      ],
    );
    return CollectionScaffold(
      scrollController: widget.scrollController,
      isSelectionMode: false,
      onExitSelectionMode: () {},
      rowsHoldPlayer: true,
      appBar: _header(context, speed, bookmarks, pane: pane),
      slivers: [
        if (widget.missingNote case final note?)
          SliverToBoxAdapter(
            child: Padding(
              padding: const EdgeInsets.only(bottom: 12),
              child: note,
            ),
          ),
        if (pane)
          SpokenPaneHead(
            key: const ValueKey('audiobook-head'),
            child: Padding(
              padding: margin,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Row(
                    spacing: 16,
                    children: [
                      Expanded(child: _figure(speed, size: 32)),
                      chips,
                    ],
                  ),
                  const SizedBox(height: 6),
                  ...line,
                ],
              ),
            ),
          )
        else
          SliverToBoxAdapter(
            key: const ValueKey('audiobook-head'),
            child: Padding(
              padding: margin,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  ...line,
                  const SizedBox(height: 12),
                  chips,
                  const SizedBox(height: 12),
                ],
              ),
            ),
          ),
        if (pane)
          const SliverToBoxAdapter(
            child: SizedBox(height: SpokenPaneHead.fade),
          ),
        ...fadeLoadedState(
          context,
          loading: rows == null,
          key: const ValueKey('audiobook-chapters-state'),
          [
            if (rows == null)
              SliverToBoxAdapter(
                child: TrackListSkeleton(
                  itemCount: math.min(math.max(_book.parts.length, 1), 8),
                  underHeader: false,
                ),
              )
            else
              SpokenFade(
                key: ValueKey(_tab),
                fades: _switched,
                sliver: switch (_tab) {
                  _Tab.chapters => BookChapterRows(
                    book: _book,
                    rows: rows,
                    stored: widget.stored,
                    progress: _progress,
                    missing: widget.missing,
                    playingPart: widget.playingPart,
                    playing: widget.playing,
                    speed: speed,
                    pointed: _pointed,
                    onPlay: (row) => _playFrom(
                      row.partIndex,
                      row.isChapter ? row.start : _keptIn(row.partIndex),
                    ),
                    onResume: _togglePlay,
                  ),
                  _Tab.bookmarks => BookmarkRows(
                    book: _book,
                    rows: rows,
                    bookmarks: bookmarks,
                    onPlay: (bookmark) {
                      _playFrom(bookmark.partIndex, bookmark.position);
                      _select(_Tab.chapters);
                    },
                  ),
                },
              ),
          ],
        ),
      ],
    );
  }

  bool _onPhone(BuildContext context) =>
      collectionFormOf(context) == CollectionForm.over;

  /// The book on one line, with the chapter and the length under it.
  List<Widget> _line(
    BuildContext context,
    List<AudiobookBookmark> bookmarks, {
    required bool tall,
  }) {
    final l10n = context.l10n;
    final height = tall ? 44.0 : 36.0;
    final timeline = _timeline;
    final rows = widget.rows;
    final opens = !_lineOpened;
    if (timeline != null && rows != null) _lineOpened = true;
    return [
      if (timeline != null)
        if (rows == null)
          SizedBox(height: BookLine.over + height + BookLine.under)
        else
          BookLine(
            timeline: timeline,
            place: _place,
            height: height,
            opens: opens,
            bookmarks: {
              for (final bookmark in bookmarks)
                bookmark.id: timeline.placeOf(
                  bookmark.partIndex,
                  bookmark.position,
                ),
            },
            titleOf: (row) => rows[row].title.isEmpty
                ? l10n.audiobookChapterNumber(rows[row].number)
                : rows[row].title,
            onJump: _jump,
            pointed: _pointed,
          ),
      _Caption(
        back: _back,
        onBack: () {
          final to = _back.value;
          if (to == null) return;
          _jump(to);
          _back.value = null;
        },
        length: timeline == null
            ? null
            : l10n.audiobookTimeInAll(audiobookLength(context, timeline.total)),
        chapter: ValueListenableBuilder(
          valueListenable: _place,
          builder: (context, place, _) {
            final style = _Caption.styleOf(context);
            if (rows == null) return Text('', style: style);
            final at = _atStart
                ? null
                : timeline != null
                ? timeline.rowAt(place)
                : audiobookRowAt(
                    rows,
                    widget.playingPart ?? _progress.currentPart,
                    widget.playingPart == null
                        ? _progress.position
                        : ref.read(playbackPositionProvider),
                  );
            return RollingCountText(
              _finished
                  ? l10n.audiobookFinished
                  : at == null
                  ? l10n.audiobookChapterCount(rows.length)
                  : l10n.audiobookChapterOf(at + 1, rows.length),
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: style,
            );
          },
        ),
      ),
    ];
  }

  /// The time the book still takes at its speed, or its whole length before
  /// it is begun and after it is heard.
  Widget _figure(double speed, {double size = 34}) => ValueListenableBuilder(
    valueListenable: _place,
    builder: (context, place, _) {
      final l10n = context.l10n;
      final timeline = _timeline;
      if (timeline == null) {
        final count = splitCount(
          l10n.audiobookChapterCount(widget.rows?.length ?? _book.parts.length),
        );
        return SpokenFigure(
          before: count.before,
          value: [count.number],
          after: count.after,
          size: size,
          phoneSize: 56,
        );
      }
      final whole = _atStart || _finished;
      final minutes = spokenMinutes(
        whole ? timeline.total : timeline.total - place,
        speed,
      ).inMinutes;
      final (before, after) = wordsAround(
        whole ? l10n.audiobookTimeLong : l10n.audiobookTimeLeft,
      );
      return SpokenFigure(
        before: before,
        value: [
          if (minutes >= 60) l10n.profileHours('${minutes ~/ 60}'),
          if (minutes < 60 || minutes % 60 > 0)
            l10n.audiobookMinutes(minutes % 60),
        ],
        after: after,
        size: size,
      );
    },
  );

  AlbumDetailHeader _header(
    BuildContext context,
    double speed,
    List<AudiobookBookmark> bookmarks, {
    required bool pane,
  }) {
    final book = _book;
    final l10n = context.l10n;
    final current = widget.playingPart != null;
    final playing = widget.playing;
    final narrator = book.narrator ?? '';
    final author = book.author;
    final byline = narrator.isEmpty
        ? author
        : author.isEmpty
        ? l10n.audiobookReadBy(narrator)
        : narrator.toLowerCase() == author.toLowerCase()
        ? l10n.audiobookAuthorReads(author)
        : l10n.audiobookAuthorReadBy(author, narrator);
    final about = book.description ?? '';
    List<List<ContextMenuAction>> menu() => widget.menu(_progress);
    return AlbumDetailHeader(
      title: book.title,
      hero: HeroPictureKind.cover,
      heroFigure: _figure(speed),
      columnNames: pane,
      expandedHeight: 0,
      showTitleInAppBar: false,
      showTitleListenable: widget.showTitle,
      background: widget.background,
      paletteSource: book.coverPath,
      blurAndScrimBackground: book.coverPath != null,
      coverBuilder: widget.cover,
      subtitle: byline.isEmpty
          ? null
          : Builder(
              builder: (header) => Text(
                byline,
                style: materialHeaderSubtitleStyle(header),
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
              ),
            ),
      meta: about.trim().isEmpty
          ? null
          : SpokenAbout(title: book.title, text: about),
      actions: book.parts.isEmpty
          ? null
          : Builder(
              builder: (context) {
                if (HeroScope.placeOf(context) == HeroPlace.corner) {
                  return HeroMainButton(
                    icon: playing
                        ? Icons.pause
                        : _finished
                        ? Icons.replay
                        : Icons.play_arrow,
                    label: playing
                        ? l10n.actionPause
                        : _finished
                        ? l10n.audiobookListenAgain
                        : current || _progress.started
                        ? l10n.audiobookResume
                        : l10n.audiobookStart,
                    playing: playing,
                    onPressed: _togglePlay,
                  );
                }
                return SpokenTools(
                  width: 72,
                  children: [
                    Builder(
                      builder: (button) => SpokenPill(
                        key: const ValueKey('audiobook-speed'),
                        label:
                            '${l10n.playbackTempoSpeed}: '
                            '${playbackSpeedLabel(l10n, speed)}',
                        onPressed: () => _askSpeed(button, speed),
                        child: Text(playbackSpeedLabel(l10n, speed)),
                      ),
                    ),
                    SpokenPill(
                      key: const ValueKey('audiobook-add-bookmark'),
                      label: l10n.audiobookAddBookmark,
                      onPressed: current || _progress.inProgress
                          ? () => unawaited(_addBookmark(bookmarks))
                          : null,
                      child: const AppIcon(Icons.bookmark_add_outlined),
                    ),
                  ],
                );
              },
            ),
      appBarActions: [
        HeaderMoreButton(
          groups: menu,
          subject: MenuSubject(
            title: book.title,
            subtitle: author,
            art: book.coverPath,
            picture: book.coverPath == null
                ? AudiobookCover(book: book, size: 84, radius: 0)
                : null,
            icon: Icons.menu_book_outlined,
          ),
        ),
      ],
    );
  }
}

/// The words under a book's line. After a long jump the way back stands in
/// place of the chapter.
class _Caption extends StatelessWidget {
  const _Caption({
    required this.back,
    required this.onBack,
    required this.chapter,
    required this.length,
  });

  final ValueNotifier<Duration?> back;
  final VoidCallback onBack;
  final Widget chapter;
  final String? length;

  static TextStyle? styleOf(BuildContext context) {
    final theme = Theme.of(context);
    return theme.textTheme.bodyMedium?.copyWith(
      color: theme.colorScheme.onSurfaceVariant,
      fontWeight: FontWeight.w600,
      fontFeatures: const [FontFeature.tabularFigures()],
    );
  }

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.symmetric(horizontal: 2),
    child: ConstrainedBox(
      constraints: const BoxConstraints(minHeight: 40),
      child: Row(
        spacing: 12,
        children: [
          Expanded(
            child: SpokenReturn(
              to: back,
              label: (to) => context.l10n.audiobookBackTo(audiobookClock(to)),
              onReturn: onBack,
              child: chapter,
            ),
          ),
          if (length case final length?) Text(length, style: styleOf(context)),
        ],
      ),
    ),
  );
}
