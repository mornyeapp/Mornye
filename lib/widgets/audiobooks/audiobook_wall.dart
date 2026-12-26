import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/rendering.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mornye/controllers/clickable_metadata.dart';
import 'package:mornye/l10n/l10n.dart';
import 'package:mornye/providers/audiobook_provider.dart';
import 'package:mornye/providers/music_player_provider.dart';
import 'package:mornye/screens/audiobooks/audiobook_screen.dart';
import 'package:mornye/services/media_kind.dart';
import 'package:mornye/theme/mornye_theme.dart';
import 'package:mornye/widgets/app_icon.dart';
import 'package:mornye/widgets/audiobooks/audiobook_view_data.dart';
import 'package:mornye/widgets/audiobooks/audiobook_widgets.dart';
import 'package:mornye/widgets/audiobooks/audiobooks_view.dart'
    show showAudiobookMenu;
import 'package:mornye/widgets/browse_widgets.dart';
import 'package:mornye/widgets/desktop/context_menu.dart';
import 'package:mornye/widgets/error_card.dart';
import 'package:mornye/widgets/loaded_sliver_fade_in.dart' show fadeLoadedState;
import 'package:mornye/widgets/radio/media_wall.dart';
import 'package:mornye/widgets/radio/radio_common.dart' show radioHeadingInset;
import 'package:mornye/widgets/radio/radio_station_cards.dart'
    show RadioOnAirMark;
import 'package:mornye/widgets/spoken/spoken_press.dart';

/// The Audiobooks page on a computer: the started books, all of them and
/// their authors in a column at the start, and what is chosen as a wall of
/// covers beside it.
class AudiobookWall extends ConsumerStatefulWidget {
  const AudiobookWall({
    super.key,
    this.loading = false,
    required this.header,
    required this.status,
    required this.found,
    required this.onLeaveSearch,
  });

  /// Until the books and the started ones among them are there.
  final bool loading;

  /// The slivers over the wall, with the page's title and tools.
  final List<Widget> header;

  /// The scan's progress or trouble, over the covers.
  final Widget status;

  /// The books the typed filter leaves, in the wall's place; null without
  /// one.
  final List<Audiobook>? found;

  /// Clears the filter as a choice of the column is made.
  final VoidCallback onLeaveSearch;

  @override
  ConsumerState<AudiobookWall> createState() => _AudiobookWallState();
}

/// What the wall shows: the started books, or all those of one [author]
/// (of everyone when null).
typedef _Pick = ({bool started, String? author});

const _Pick _allBooks = (started: false, author: null);

class _AudiobookWallState extends ConsumerState<AudiobookWall> {
  final _scroll = ScrollController();
  _Pick _pick = _allBooks;

  @override
  void dispose() {
    _scroll.dispose();
    super.dispose();
  }

  void _choose(_Pick pick) {
    widget.onLeaveSearch();
    if (pick == _pick) return;
    setState(() => _pick = pick);
    // Another list starts at its top, with the header as it stands.
    if (_scroll.hasClients) _scroll.jumpTo(0);
  }

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final sort = ref.watch(audiobookSortProvider);
    final books = ref.watch(audiobooksSortedProvider(sort));
    // Read before the books are there, it would say that none is started.
    final progress = widget.loading
        ? null
        : ref.watch(audiobooksInProgressProvider).value;
    final started = [...?progress?.map((item) => item.book)];
    final authors = ref
        .watch(audiobooksByAuthorProvider)
        .where((group) => group.author.isNotEmpty)
        .toList(growable: false);
    final choices = <({String label, int count, _Pick pick})>[
      if (started.isNotEmpty)
        (
          label: l10n.audiobookContinueShelf,
          count: started.length,
          pick: (started: true, author: null),
        ),
      (label: l10n.audiobookAllBooks, count: books.length, pick: _allBooks),
      // One author would only repeat the choice of all.
      if (authors.length > 1)
        for (final group in authors)
          (
            label: group.author,
            count: group.books.length,
            pick: (started: false, author: group.author),
          ),
    ];
    // The last started book finished, or an author's folder went.
    if (!choices.any((choice) => choice.pick == _pick)) _pick = _allBooks;
    final found = widget.found;
    final picked = found == null ? _pick : null;
    final author = _pick.author?.toLowerCase();
    return MediaWallPane(
      storageId: 'audiobooks',
      controller: _scroll,
      header: widget.header,
      column: [
        if (!widget.loading)
          for (final choice in choices)
            MediaColumnRow(
              label: choice.label,
              count: choice.count,
              selected: choice.pick == picked,
              onTap: () => _choose(choice.pick),
            ),
      ],
      chips: (inset) => ChoiceChipRow(
        inset: inset,
        labels: [for (final choice in choices) choice.label],
        selected: choices.indexWhere((choice) => choice.pick == picked),
        onSelected: (index) => _choose(choices[index].pick),
      ),
      content: (context, pane) => [
        SliverPadding(
          padding: EdgeInsetsDirectional.only(
            // The line brings the headings' own margin.
            start: math.max(0, pane.start - radioHeadingInset(context)),
            end: math.max(0, pane.end - radioHeadingInset(context)),
          ),
          sliver: SliverToBoxAdapter(child: widget.status),
        ),
        ...fadeLoadedState(
          context,
          [
            SliverPadding(
              padding: pane,
              sliver: found != null
                  ? found.isEmpty
                        ? SliverToBoxAdapter(
                            child: EmptyState(
                              icon: Icons.search_off,
                              title: l10n.audiobookSearchEmpty,
                            ),
                          )
                        : AudiobookCoverWall(books: found)
                  // The book to go on with leads, so the wall waits for it.
                  : widget.loading
                  ? const MediaWallSkeleton()
                  : AudiobookCoverWall(
                      key: ValueKey((_pick, sort)),
                      books: _pick.started
                          ? started
                          : author == null
                          ? books
                          : [
                              for (final book in books)
                                if (book.author.toLowerCase() == author) book,
                            ],
                      lead: _pick == _allBooks ? started.firstOrNull : null,
                    ),
            ),
          ],
          loading: widget.loading,
          key: const ValueKey('audiobook-wall-state'),
          delayLoading: true,
        ),
      ],
    );
  }
}

/// Books as a wall of covers, the first one twice as large. With a [lead],
/// that one stands there and the others keep their places as it changes.
class AudiobookCoverWall extends StatefulWidget {
  const AudiobookCoverWall({super.key, required this.books, this.lead});

  final List<Audiobook> books;
  final Audiobook? lead;

  @override
  State<AudiobookCoverWall> createState() => _AudiobookCoverWallState();
}

class _AudiobookCoverWallState extends State<AudiobookCoverWall> {
  List<Audiobook> _order = const [];

  @override
  Widget build(BuildContext context) {
    final lead = widget.lead;
    final order = _order = lead == null
        ? widget.books
        : mediaWallOrder(
            widget.books,
            lead,
            idOf: (book) => book.id,
            before: _order,
          );
    return SliverMediaWall(
      items: order,
      tile: (book, place) => _BookTile(
        key: ValueKey('audiobook:${book.id}'),
        book: book,
        large: place.large,
      ),
    );
  }
}

/// One cover of the wall. The pointer or the keyboard over it shows the
/// title, what is left, and Play; a click opens the book.
class _BookTile extends ConsumerWidget {
  const _BookTile({super.key, required this.book, required this.large});

  final Audiobook book;
  final bool large;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = context.l10n;
    final progress = ref.watch(audiobookProgressProvider(book.id)).value;
    final current = ref.watch(
      currentMediaItemProvider.select(
        (item) => mediaCollectionOf(item.value) == book.id,
      ),
    );
    final playing = current && ref.watch(playbackPlayingProvider);
    final started = progress?.inProgress ?? false;
    final finished = progress?.finished ?? false;
    final length = started
        ? l10n.audiobookTimeLeft(audiobookLength(context, progress!.remaining))
        : finished
        ? l10n.audiobookFinished
        : book.duration > Duration.zero
        ? audiobookLength(context, book.duration)
        : '';
    final line = [
      if (book.author.isNotEmpty) book.author,
      if (length.isNotEmpty) length,
    ].join(' · ');
    final playLabel = started || current
        ? l10n.audiobookResume
        : finished
        ? l10n.audiobookListenAgain
        : l10n.audiobookStart;
    void open() =>
        pushPage<void>(context, (_) => AudiobookScreen(bookId: book.id));
    void play() => unawaited(
      current
          ? ref.read(musicPlayerControllerProvider).togglePlayPause(playing)
          : ref.read(audiobookActionsProvider).play(book),
    );
    void menu(Offset position) =>
        unawaited(showAudiobookMenu(context, ref, book, position));
    final radius = mediaWallRadius(context, large: large);
    return Semantics(
      button: true,
      selected: current,
      label: [book.title, if (line.isNotEmpty) line].join(', '),
      onTap: open,
      customSemanticsActions: {CustomSemanticsAction(label: playLabel): play},
      excludeSemantics: true,
      child: DesktopContextMenuRegion(
        onContextMenu: menu,
        child: SpokenPress(
          cover: book.coverPath,
          reads: () => audiobookPageReads(book.id),
          child: MediaWallTile(
            large: large,
            onTap: open,
            onMenu: menu,
            artwork: LayoutBuilder(
              builder: (context, square) => AudiobookCover(
                book: book,
                size: square.maxWidth,
                radius: radius.topLeft.x,
              ),
            ),
            mark: _mark(
              context,
              fraction: started ? progress!.fraction : null,
              left: started ? length : null,
              finished: finished,
              current: current,
              playing: playing,
            ),
            detail: (context) => MediaWallDetail(
              title: book.title,
              // A small tile has room for one line above its button.
              line: large || length.isEmpty ? line : length,
              large: large,
              lines: large ? 2 : 1,
              controls: [
                IconButton(
                  tooltip: playing ? l10n.actionPause : playLabel,
                  constraints: BoxConstraints.tight(
                    Size.square(MediaPlayMark.sizeOf(context)),
                  ),
                  padding: EdgeInsets.zero,
                  style: const ButtonStyle(
                    tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                  ),
                  icon: MediaPlayMark(playing: playing),
                  onPressed: play,
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  /// The moving bars while the book plays, over how far it is heard. The
  /// large tile says how much of a started book is left.
  Widget? _mark(
    BuildContext context, {
    required double? fraction,
    required String? left,
    required bool finished,
    required bool current,
    required bool playing,
  }) {
    if (!current && fraction == null && !finished) return null;
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.start,
      spacing: 6,
      children: [
        if (large && left != null)
          MediaLeadPill(label: left, current: current, playing: playing)
        else if (current)
          RadioOnAirMark(playing: playing)
        else if (finished)
          const _FinishedMark(),
        if (fraction != null) _HeardLine(fraction: fraction),
      ],
    );
  }
}

/// How far a book is heard, as a line along the foot of its cover.
class _HeardLine extends StatelessWidget {
  const _HeardLine({required this.fraction});

  final double fraction;

  @override
  Widget build(BuildContext context) => Container(
    // Clear of the tile's round corners.
    margin: EdgeInsets.symmetric(horizontal: context.isMornye ? 0 : 4),
    padding: const EdgeInsets.all(3),
    decoration: BoxDecoration(
      color: mediaMarkShade,
      borderRadius: BorderRadius.circular(5),
    ),
    child: DecoratedBox(
      decoration: ShapeDecoration(
        shape: const StadiumBorder(),
        color: Colors.white.withValues(alpha: 0.24),
      ),
      child: FractionallySizedBox(
        alignment: AlignmentDirectional.centerStart,
        // A book barely begun still shows a dot.
        widthFactor: fraction.clamp(0.04, 1.0),
        child: const DecoratedBox(
          decoration: ShapeDecoration(
            shape: StadiumBorder(),
            color: Colors.white,
          ),
          child: SizedBox(height: 4),
        ),
      ),
    ),
  );
}

class _FinishedMark extends StatelessWidget {
  const _FinishedMark();

  @override
  Widget build(BuildContext context) => DecoratedBox(
    decoration: BoxDecoration(
      color: mediaMarkShade,
      borderRadius: BorderRadius.circular(context.isMornye ? 6 : 10),
    ),
    child: const Padding(
      padding: EdgeInsets.all(5),
      child: AppIcon.adaptive(Icons.check, size: 15, color: Colors.white),
    ),
  );
}
