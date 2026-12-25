import 'dart:async';
import 'dart:io';
import 'dart:math' as math;

import 'package:cupertino_ui/cupertino_ui.dart' show CupertinoIcons;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mornye/controllers/collapsing_header_scroll_mixin.dart';
import 'package:mornye/l10n/l10n.dart';
import 'package:mornye/providers/audiobook_provider.dart';
import 'package:mornye/providers/music_player_provider.dart';
import 'package:mornye/services/media_kind.dart';
import 'package:mornye/services/media_progress.dart';
import 'package:mornye/theme/app_tokens.dart';
import 'package:mornye/theme/cover_palette.dart';
import 'package:mornye/theme/mornye_theme.dart';
import 'package:mornye/utils/adaptive_layout.dart';
import 'package:mornye/utils/desktop_platform.dart';
import 'package:mornye/utils/image_cache_utils.dart';
import 'package:mornye/widgets/album_detail_header.dart';
import 'package:mornye/widgets/animation_utils.dart';
import 'package:mornye/widgets/app_alert_dialog.dart';
import 'package:mornye/widgets/app_icon.dart';
import 'package:mornye/widgets/app_icon_button.dart';
import 'package:mornye/widgets/app_sliver_header.dart';
import 'package:mornye/widgets/app_snack_bar.dart';
import 'package:mornye/widgets/app_text_field.dart';
import 'package:mornye/widgets/audiobooks/audiobook_view_data.dart';
import 'package:mornye/widgets/audiobooks/audiobook_widgets.dart';
import 'package:mornye/widgets/cached_cover_image.dart';
import 'package:mornye/widgets/collection_scaffold.dart';
import 'package:mornye/widgets/desktop/context_menu.dart';
import 'package:mornye/widgets/desktop/desktop_media_row.dart';
import 'package:mornye/widgets/desktop/detail_header.dart';
import 'package:mornye/widgets/desktop/network_desktop_list.dart';
import 'package:mornye/widgets/error_card.dart';
import 'package:mornye/widgets/expressive_button.dart';
import 'package:mornye/widgets/mornye_artist_header.dart';
import 'package:mornye/widgets/radio/radio_common.dart'
    show mediaRowStyle, radioHeadingInset;
import 'package:mornye/widgets/loaded_sliver_fade_in.dart' show fadeLoadedState;
import 'package:mornye/widgets/settings_group.dart';
import 'package:mornye/widgets/track_card.dart';

/// One audiobook, built like an album page: cover, title, author, narrator,
/// length and time left, one wide Start or Continue button, then the
/// chapters across the whole book and the bookmarks.
class AudiobookScreen extends ConsumerStatefulWidget {
  const AudiobookScreen({super.key, required this.bookId});

  final String bookId;

  @override
  ConsumerState<AudiobookScreen> createState() => _AudiobookScreenState();
}

class _AudiobookScreenState extends ConsumerState<AudiobookScreen>
    with CollapsingHeaderScrollMixin<AudiobookScreen> {
  final _backdrop = CollectionBackdrop();

  Audiobook? get _book => ref.read(audiobookProvider(widget.bookId));

  /// Plays the book from file [partIndex] at [position], or from where
  /// listening stopped.
  Future<void> _play({int? partIndex, Duration? position}) async {
    final book = _book;
    if (book == null) return;
    try {
      if (partIndex != null && position == Duration.zero) {
        await _rewindPart(book, partIndex);
      }
      await playBook(ref, book, partIndex: partIndex, position: position);
    } catch (error) {
      if (mounted) showCannotOpenFileSnackBar(context, error);
    }
  }

  /// The player reads a start at zero as "resume", so a chapter at the
  /// start of its file first sets that file's stored place to zero.
  Future<void> _rewindPart(Audiobook book, int partIndex) async {
    final part = book.partAt(partIndex);
    if (part == null) return;
    try {
      await ref
          .read(audiobookProgressStoreProvider)
          .save(
            mediaId: book.partMediaId(partIndex),
            kind: MediaKind.book,
            collectionId: book.id,
            position: Duration.zero,
            duration: part.duration,
          );
    } catch (_) {
      // Playing on is better than not playing; it resumes instead.
    }
  }

  /// A row of the chapter list or a bookmark: the file playing now seeks,
  /// any other starts there.
  Future<void> _playAt(
    int partIndex,
    Duration? position, {
    required int? playingPart,
    required bool playing,
  }) async {
    final controller = ref.read(musicPlayerControllerProvider);
    if (playingPart == partIndex) {
      if (position == null) return controller.togglePlayPause(playing);
      await controller.seek(position);
      if (!playing) await controller.togglePlayPause(false);
      return;
    }
    await _play(partIndex: partIndex, position: position);
  }

  Future<void> _addBookmark(int partIndex) async {
    final position = ref.read(playbackPositionProvider);
    await ref
        .read(audiobooksProvider.notifier)
        .addBookmark(widget.bookId, partIndex: partIndex, position: position);
    if (mounted) {
      showAppSnackBar(
        context,
        content: Text(context.l10n.audiobookBookmarkAdded),
      );
    }
  }

  Future<void> _startOver(Audiobook book) async {
    final actions = ref.read(audiobookActionsProvider);
    final confirmed = await showAppConfirmDialog(
      context,
      title: context.l10n.audiobookStartOverTitle,
      message: context.l10n.audiobookStartOverMessage,
      confirmLabel: context.l10n.audiobookStartOver,
    );
    if (!confirmed) return;
    try {
      await actions.restart(book);
    } catch (error) {
      if (mounted) showCannotOpenFileSnackBar(context, error);
    }
  }

  List<List<ContextMenuAction>> _menu(Audiobook book, AudiobookProgress? p) {
    final l10n = context.l10n;
    final finished = p?.finished ?? false;
    final actions = ref.read(audiobookActionsProvider);
    return [
      [
        ContextMenuAction(
          icon: finished ? Icons.cancel_outlined : Icons.check_circle_outline,
          kind: MenuKind.markPlayed,
          label: finished
              ? l10n.audiobookMarkNotFinished
              : l10n.audiobookMarkFinished,
          onSelected: () => unawaited(actions.markFinished(book, !finished)),
        ),
        ContextMenuAction(
          icon: Icons.restart_alt,
          label: l10n.audiobookStartOver,
          onSelected: () => unawaited(_startOver(book)),
        ),
      ],
    ];
  }

  @override
  Widget build(BuildContext context) {
    final page = _bookPage(context);
    // Material dissolves the loaded book over its placeholder, as an album
    // page does.
    return materialRefreshedLayout(context) &&
            !MediaQuery.disableAnimationsOf(context)
        ? SkeletonCrossfade(child: page)
        : page;
  }

  Widget _bookPage(BuildContext context) {
    final book = ref.watch(audiobookProvider(widget.bookId));
    if (book == null) {
      final loaded = ref.watch(audiobooksProvider.select((s) => s.isLoaded));
      return Scaffold(
        key: const ValueKey('audiobook-placeholder'),
        body: CustomScrollView(
          slivers: [
            const AppSliverHeader.page(title: ''),
            SliverFillRemaining(
              hasScrollBody: false,
              child: context.isMornye && isDesktopPlatform
                  ? (loaded
                        ? NetworkDesktopNote(
                            message: context.l10n.audiobookBookGone,
                          )
                        : const AlbumTrackListSkeleton(itemCount: 6))
                  : loaded
                  ? EmptyState(
                      icon: audiobookIcon(mornye: context.isMornye),
                      title: context.l10n.audiobookBookGone,
                    )
                  : const TrackListSkeleton(itemCount: 6),
            ),
          ],
        ),
      );
    }
    final cover = book.coverPath;
    if (!context.isMornye) return _buildPage(context, book);
    return MornyeArtistSurface(
      imageSource: cover,
      neutralActions: true,
      child: Builder(builder: (context) => _buildPage(context, book)),
    );
  }

  Widget _buildPage(BuildContext context, Audiobook book) {
    final stored = ref.watch(audiobookStoredProgressProvider(book.id)).value;
    final progress = stored == null ? null : AudiobookProgress.of(book, stored);
    final playingPart = ref.watch(
      currentMediaItemProvider.select(
        (item) => audiobookPlayingPart(item.value, book),
      ),
    );
    final playing = playingPart != null && ref.watch(playbackPlayingProvider);
    final missing =
        ref.watch(audiobookMissingPartsProvider(book.id)).value ?? const {};
    final outline = ref.watch(audiobookOutlineProvider(book.id));
    final rows = outline.value;
    final inset = wideListInset(context);
    final desktop = context.isMornye && isDesktopPlatform;
    // On a computer the lists and titles start at the header's artwork edge.
    final listStart = desktop
        ? desktopMediaListInset(context, detail: true)
        : null;
    return CollectionScaffold(
      scrollController: scrollController,
      isSelectionMode: false,
      onExitSelectionMode: () {},
      appBar: _header(context, book, progress, playingPart, playing),
      slivers: [
        if (missing.isNotEmpty && listStart != null)
          SliverToBoxAdapter(
            child: _DesktopMissingLine(
              start: listStart,
              onRescan: () => unawaited(
                ref
                    .read(audiobooksProvider.notifier)
                    .rescan(folderId: book.folderId),
              ),
            ),
          )
        else if (missing.isNotEmpty)
          SliverToBoxAdapter(
            child: Padding(
              padding: EdgeInsets.only(top: context.tokens.gapMd),
              child: SettingsInfoCard(
                tone: SettingsInfoTone.warning,
                icon: Icons.warning_amber_outlined,
                message: context.l10n.audiobookFilesMissing,
                action: ExpressiveButton(
                  text: true,
                  icon: const AppIcon.adaptive(Icons.refresh),
                  onPressed: () => unawaited(
                    ref
                        .read(audiobooksProvider.notifier)
                        .rescan(folderId: book.folderId),
                  ),
                  child: Text(context.l10n.audiobookRescan),
                ),
              ),
            ),
          ),
        SliverToBoxAdapter(
          child: AudiobookSectionTitle(
            title: context.l10n.audiobookChapters,
            inset: inset,
            start: listStart,
          ),
        ),
        ...fadeLoadedState(
          context,
          loading: rows == null,
          key: const ValueKey('audiobook-chapters-state'),
          [
            if (rows == null)
              SliverToBoxAdapter(
                child: desktop
                    ? AlbumTrackListSkeleton(
                        itemCount: math.min(math.max(book.parts.length, 1), 8),
                      )
                    : TrackListSkeleton(
                        itemCount: math.min(math.max(book.parts.length, 1), 8),
                        underHeader: false,
                      ),
              )
            else
              _ChapterList(
                book: book,
                rows: rows,
                stored: stored ?? const {},
                progress: progress,
                missing: missing,
                playingPart: playingPart,
                playing: playing,
                onPlay: (row) => unawaited(
                  _playAt(
                    row.partIndex,
                    row.isChapter ? row.start : null,
                    playingPart: playingPart,
                    playing: playing,
                  ),
                ),
              ),
          ],
        ),
        SliverToBoxAdapter(
          child: AudiobookSectionTitle(
            title: context.l10n.audiobookBookmarks,
            inset: inset,
            start: listStart,
            trailing: playingPart == null
                ? null
                : desktop
                ? NetworkDesktopCapsule(
                    label: context.l10n.audiobookAddBookmark,
                    onPressed: () => unawaited(_addBookmark(playingPart)),
                  )
                : ExpressiveButton(
                    text: true,
                    icon: const AppIcon.adaptive(Icons.bookmark_outline),
                    onPressed: () => unawaited(_addBookmark(playingPart)),
                    child: Text(context.l10n.audiobookAddBookmark),
                  ),
          ),
        ),
        _BookmarkList(
          book: book,
          rows: rows ?? const [],
          onPlay: (bookmark) => unawaited(
            _playAt(
              bookmark.partIndex,
              bookmark.position,
              playingPart: playingPart,
              playing: playing,
            ),
          ),
        ),
      ],
    );
  }

  Widget _header(
    BuildContext context,
    Audiobook book,
    AudiobookProgress? progress,
    int? playingPart,
    bool playing,
  ) {
    final colorScheme = Theme.of(context).colorScheme;
    final cover = book.coverPath;
    final l10n = context.l10n;
    final cacheWidth = detailHeaderCoverCacheWidth(context);
    // The refreshed look draws the neutral placeholder of the other covers.
    final neutral = materialRefreshedLayout(context);
    final backgroundWidth = context.isMornye
        ? cacheWidth
        : metadataBackdropCacheExtent(context);
    final background = _backdrop.resolve(
      context,
      (cover, backgroundWidth, neutral, colorScheme, context.isMornye),
      () => cover == null
          ? ColoredBox(
              color: neutral
                  ? colorScheme.surfaceContainerHighest
                  : colorScheme.secondaryContainer,
              child: Center(
                child: AppIcon.adaptive(
                  audiobookIcon(mornye: context.isMornye),
                  size: 80,
                  color: neutral
                      ? colorScheme.onSurfaceVariant
                      : colorScheme.onSecondaryContainer,
                ),
              ),
            )
          : LocalOrNetworkCoverImage(
              url: cover,
              localCacheWidth: backgroundWidth,
              placeholder: (_) => ColoredBox(color: colorScheme.surface),
            ),
    );
    final total = book.duration;
    final started = progress?.started ?? false;
    final finished = progress?.finished ?? false;
    final String label;
    final IconData icon;
    if (playingPart != null) {
      label = playing ? l10n.actionPause : l10n.audiobookResume;
      icon = playing ? Icons.pause : Icons.play_arrow;
    } else {
      label = finished
          ? l10n.audiobookListenAgain
          : started
          ? l10n.audiobookResume
          : l10n.audiobookStart;
      icon = finished ? Icons.replay : Icons.play_arrow;
    }
    final mainAction = HeaderFilledButton(
      icon: icon,
      label: label,
      onPressed: book.parts.isEmpty
          ? null
          : playingPart != null
          ? () => unawaited(
              ref.read(musicPlayerControllerProvider).togglePlayPause(playing),
            )
          : () => unawaited(_play()),
    );
    List<List<ContextMenuAction>> menu() => _menu(book, progress);
    return AlbumDetailHeader(
      title: book.title,
      immersive: context.isMornye,
      expandedHeight: calculateExpandedHeight(context),
      showTitleInAppBar: false,
      showTitleListenable: showTitleNotifier,
      background: background,
      paletteSource: cover,
      blurAndScrimBackground: cover != null,
      coverBuilder: (context, size) => cover == null
          ? AudiobookTitleCover(book: book, size: size)
          : Image.file(
              File(cover),
              fit: BoxFit.cover,
              width: size,
              height: size,
              cacheWidth: cacheWidth,
              gaplessPlayback: true,
              errorBuilder: (_, _, _) =>
                  AudiobookTitleCover(book: book, size: size),
            ),
      subtitle: book.author.isEmpty
          ? null
          // Built inside the header, so desktop reads its artwork scheme.
          : Builder(
              builder: (header) => Text(
                book.author,
                style: isDesktopPlatform
                    ? desktopDetailSubtitleStyle(header)
                    // The album page's quiet line under the title.
                    : materialRefreshedLayout(context)
                    ? materialHeaderSubtitleStyle(header)
                    : TextStyle(
                        fontFamily: Theme.of(
                          header,
                        ).textTheme.titleMedium?.fontFamily,
                        color: context.isMornye
                            ? colorScheme.primary
                            : HeaderPalette.of(header).onSurfaceVariant,
                        fontSize: context.tokens.headerSubtitleSize,
                        fontWeight: context.isMornye
                            ? FontWeight.w400
                            : FontWeight.w600,
                      ),
                textAlign: TextAlign.center,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
              ),
            ),
      meta: HeaderMetaRow(
        items: [
          if (book.narrator case final narrator? when narrator.isNotEmpty)
            HeaderMetaItem(l10n.audiobookReadBy(narrator)),
          if (total > Duration.zero)
            HeaderMetaItem(audiobookLength(context, total)),
          if (finished)
            HeaderMetaItem(l10n.audiobookFinished)
          else if (started && progress != null)
            HeaderMetaItem(
              l10n.audiobookTimeLeft(
                audiobookLength(context, progress.remaining),
              ),
            ),
        ],
      ),
      actions: isDesktopPlatform
          ? mainAction
          : Align(
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 480),
                child: SizedBox(width: double.infinity, child: mainAction),
              ),
            ),
      appBarActions: isDesktopPlatform
          ? null
          : [
              HeaderMoreButton(
                groups: menu,
                subject: MenuSubject(
                  title: book.title,
                  subtitle: book.author,
                  art: cover,
                  picture: book.coverPath == null
                      ? AudiobookCover(book: book, size: 84, radius: 0)
                      : null,
                  icon: Icons.menu_book_outlined,
                ),
              ),
            ],
      moreMenu: isDesktopPlatform ? menu : null,
    );
  }
}

/// The row of [rows] at [position] in file [partIndex]: the last chapter
/// started by then, or the file's first row.
int? _rowAt(List<AudiobookOutlineRow> rows, int partIndex, Duration position) {
  // The outline follows file order, then chapter start time within a file.
  // Find the first row after the playhead on each position update.
  var low = 0;
  var high = rows.length;
  while (low < high) {
    final middle = low + (high - low) ~/ 2;
    final row = rows[middle];
    if (row.partIndex < partIndex ||
        (row.partIndex == partIndex && row.start <= position)) {
      low = middle + 1;
    } else {
      high = middle;
    }
  }
  if (low > 0 && rows[low - 1].partIndex == partIndex) return low - 1;
  return low < rows.length && rows[low].partIndex == partIndex ? low : null;
}

/// The sides of the chapter and bookmark lists: an album list's on a Mornye
/// computer, lined up with the header's artwork.
EdgeInsetsGeometry _listPadding(BuildContext context) {
  if (!(context.isMornye && isDesktopPlatform)) {
    return EdgeInsets.symmetric(horizontal: wideListInset(context));
  }
  final start = desktopMediaListInset(context, detail: true);
  return EdgeInsetsDirectional.only(start: start, end: start - 8);
}

/// The quiet line on a Mornye computer for files that cannot be found,
/// with a Rescan capsule in place of the warning card.
class _DesktopMissingLine extends StatelessWidget {
  const _DesktopMissingLine({required this.start, required this.onRescan});

  final double start;
  final VoidCallback onRescan;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Padding(
      padding: EdgeInsetsDirectional.fromSTEB(start, 18, start - 8, 0),
      child: Row(
        children: [
          AppIcon.adaptive(
            Icons.warning_amber_outlined,
            size: 15,
            color: theme.colorScheme.error,
          ),
          const SizedBox(width: 8),
          Expanded(
            child: Text(
              context.l10n.audiobookFilesMissing,
              style: theme.textTheme.bodyMedium?.copyWith(
                fontSize: 13,
                color: theme.colorScheme.onSurfaceVariant,
              ),
            ),
          ),
          const SizedBox(width: 12),
          NetworkDesktopCapsule(
            label: context.l10n.audiobookRescan,
            onPressed: onRescan,
          ),
        ],
      ),
    );
  }
}

/// The chapters across the whole book, the one playing marked, else the one
/// where listening stopped.
class _ChapterList extends ConsumerWidget {
  const _ChapterList({
    required this.book,
    required this.rows,
    required this.stored,
    required this.progress,
    required this.missing,
    required this.playingPart,
    required this.playing,
    required this.onPlay,
  });

  final Audiobook book;
  final List<AudiobookOutlineRow> rows;
  final Map<String, MediaProgress> stored;
  final AudiobookProgress? progress;
  final Set<int> missing;
  final int? playingPart;
  final bool playing;
  final ValueChanged<AudiobookOutlineRow> onPlay;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final part = playingPart;
    // Only a change of chapter rebuilds the list, not each position tick.
    final current = part == null
        ? null
        : ref.watch(
            playbackPositionProvider.select(
              (position) => _rowAt(rows, part, position),
            ),
          );
    final progress = this.progress;
    final stoppedAt = part == null && progress != null && progress.inProgress
        ? _rowAt(rows, progress.currentPart, progress.position)
        : null;
    return SliverPadding(
      padding: _listPadding(context),
      sliver: SliverList.builder(
        itemCount: rows.length,
        itemBuilder: (context, index) {
          final row = rows[index];
          final file = stored[book.partMediaId(row.partIndex)];
          return TrackCardSegment.at(
            key: ValueKey('audiobook-row:${row.partIndex}:${row.chapterIndex}'),
            index: index,
            count: rows.length,
            child: _ChapterRow(
              row: row,
              file: file,
              missing: missing.contains(row.partIndex),
              current: current == index,
              playing: playing,
              stoppedHere: stoppedAt == index,
              onTap: () => onPlay(row),
            ),
          );
        },
      ),
    );
  }
}

class _ChapterRow extends StatelessWidget {
  const _ChapterRow({
    required this.row,
    required this.file,
    required this.missing,
    required this.current,
    required this.playing,
    required this.stoppedHere,
    required this.onTap,
  });

  final AudiobookOutlineRow row;

  /// The stored progress of the row's file.
  final MediaProgress? file;
  final bool missing;
  final bool current;
  final bool playing;
  final bool stoppedHere;
  final VoidCallback onTap;

  /// Whether the row was heard: its file to the end, or past the chapter.
  bool get _played {
    final file = this.file;
    if (file == null) return false;
    if (file.finished) return true;
    final length = row.length;
    return row.isChapter &&
        length != null &&
        file.position >= row.start + length;
  }

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final title = row.title.isEmpty
        ? l10n.audiobookChapterNumber(row.number)
        : row.title;
    final length = row.length;
    final file = this.file;
    final played = _played;
    // A whole file shows how far it got; a chapter shows where it starts.
    final partway =
        !row.isChapter &&
        !played &&
        file != null &&
        file.position > Duration.zero &&
        length != null &&
        length > Duration.zero;
    final details = <String>[
      if (missing)
        l10n.audiobookFileMissing
      else ...[
        if (stoppedHere) l10n.audiobookStoppedHere,
        if (row.isChapter) audiobookClock(row.start),
        if (partway)
          l10n.audiobookTimeLeft(
            audiobookLength(context, length - file.position),
          )
        else if (length != null && length > Duration.zero)
          audiobookLength(context, length),
        if (played) l10n.audiobookPlayed,
      ],
    ];
    if (context.isMornye && isDesktopPlatform) {
      return Opacity(
        opacity: missing ? 0.5 : 1,
        child: _desktop(context, title, partway: partway, played: played),
      );
    }
    return Opacity(
      opacity: missing ? 0.5 : 1,
      child: TrackCard(
        style: mediaRowStyle(context),
        leadingWidth: 28,
        leading: SizedBox(
          width: 28,
          // Takes the row's supporting colour, which follows a current fill.
          child: Text(
            '${row.number}',
            style: const TextStyle(fontWeight: FontWeight.w500),
            textAlign: TextAlign.center,
          ),
        ),
        title: title,
        subtitle: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(
              details.join(' · '),
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
            ),
            if (partway) ...[
              const SizedBox(height: 6),
              AudiobookProgressLine(
                fraction: file.position.inMilliseconds / length.inMilliseconds,
              ),
            ],
          ],
        ),
        trailing: played
            ? Padding(
                padding: const EdgeInsetsDirectional.only(end: 12),
                child: AppIcon.adaptive(
                  Icons.check_circle_outline,
                  size: 20,
                  semanticLabel: l10n.audiobookPlayed,
                ),
              )
            : null,
        isCurrent: current,
        isPlaying: current && playing,
        onTap: missing ? null : onTap,
      ),
    );
  }

  /// An album page row: the number or speaker, the title over a gray line
  /// of where it starts and whether it was heard, and the length at the end.
  /// A started file shows a short bar and the time left instead.
  Widget _desktop(
    BuildContext context,
    String title, {
    required bool partway,
    required bool played,
  }) {
    final l10n = context.l10n;
    final scheme = Theme.of(context).colorScheme;
    final length = row.length;
    final file = this.file;
    final segment = context
        .dependOnInheritedWidgetOfExactType<TrackCardSegment>();
    final details = [
      if (missing)
        l10n.audiobookFileMissing
      else ...[
        if (stoppedHere) l10n.audiobookStoppedHere,
        if (row.isChapter) audiobookClock(row.start),
      ],
    ].join(' · ');
    final heard = played && !missing;
    return DesktopMediaRow(
      title: title,
      mark: current
          ? DesktopMediaSpeaker(playing: playing)
          : Text(
              '${row.number}',
              style: TextStyle(
                fontFamily: Theme.of(context).textTheme.bodyMedium?.fontFamily,
                fontSize: 13,
                color: scheme.onSurfaceVariant,
                fontFeatures: const [FontFeature.tabularFigures()],
              ),
            ),
      subtitle: details.isEmpty && !heard
          ? null
          : Text.rich(
              TextSpan(
                children: [
                  if (heard) ...[
                    WidgetSpan(
                      alignment: PlaceholderAlignment.middle,
                      child: Padding(
                        padding: const EdgeInsetsDirectional.only(end: 3),
                        child: AppIcon.adaptive(
                          Icons.check_circle,
                          size: 11,
                          color: scheme.outline,
                        ),
                      ),
                    ),
                    TextSpan(text: l10n.audiobookPlayed),
                    if (details.isNotEmpty) const TextSpan(text: ' · '),
                  ],
                  TextSpan(text: details),
                ],
              ),
            ),
      figure: partway && file != null && length != null
          ? DesktopMediaProgress(
              fraction: file.position.inMilliseconds / length.inMilliseconds,
              label: l10n.audiobookTimeLeft(
                audiobookLength(context, length - file.position),
              ),
            )
          : length != null && length > Duration.zero && !missing
          // Words, so a length never reads as the start clock beside it.
          ? Text(audiobookLength(context, length))
          : null,
      rule: !(segment?.last ?? false),
      onTap: missing ? null : onTap,
    );
  }
}

/// The bookmarks of the book in listening order.
class _BookmarkList extends ConsumerWidget {
  const _BookmarkList({
    required this.book,
    required this.rows,
    required this.onPlay,
  });

  final Audiobook book;
  final List<AudiobookOutlineRow> rows;
  final ValueChanged<AudiobookBookmark> onPlay;

  /// Where [bookmark] is: its chapter, else its file, by name.
  String _place(BuildContext context, AudiobookBookmark bookmark) {
    final index = _rowAt(rows, bookmark.partIndex, bookmark.position);
    if (index != null) {
      final row = rows[index];
      return row.title.isEmpty
          ? context.l10n.audiobookChapterNumber(row.number)
          : row.title;
    }
    final part = book.partAt(bookmark.partIndex);
    return part == null || part.title.isEmpty
        ? context.l10n.audiobookChapterNumber(bookmark.partIndex + 1)
        : part.title;
  }

  Future<void> _editNote(
    BuildContext context,
    WidgetRef ref,
    AudiobookBookmark bookmark,
  ) async {
    final notifier = ref.read(audiobooksProvider.notifier);
    final note = await showAppDialog<String>(
      context: context,
      barrierDismissible: false,
      builder: (_) => _NoteDialog(initial: bookmark.note),
    );
    if (note == null) return;
    await notifier.editBookmarkNote(bookmark, note);
  }

  Future<void> _delete(
    BuildContext context,
    WidgetRef ref,
    AudiobookBookmark bookmark,
  ) async {
    await ref.read(audiobooksProvider.notifier).deleteBookmark(bookmark);
    if (context.mounted) {
      showAppSnackBar(
        context,
        content: Text(context.l10n.audiobookBookmarkDeleted),
      );
    }
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final bookmarks =
        ref.watch(audiobookBookmarksProvider(book.id)).value ?? const [];
    final theme = Theme.of(context);
    final desktop = context.isMornye && isDesktopPlatform;
    if (bookmarks.isEmpty && desktop) {
      final start = desktopMediaListInset(context, detail: true);
      return SliverToBoxAdapter(
        child: Padding(
          padding: EdgeInsetsDirectional.fromSTEB(start, 0, start, 24),
          child: Text(
            context.l10n.audiobookBookmarksEmpty,
            style: theme.textTheme.bodyMedium?.copyWith(
              fontSize: 13,
              color: theme.colorScheme.onSurfaceVariant,
            ),
          ),
        ),
      );
    }
    if (bookmarks.isEmpty) {
      // Under the heading's text: the title's 24 in the refreshed look.
      final edge = materialRefreshedLayout(context)
          ? radioHeadingInset(context)
          : (context.isMornye ? 20.0 : context.tokens.gapLg + 4) +
                wideListInset(context);
      return SliverToBoxAdapter(
        child: Padding(
          padding: EdgeInsets.fromLTRB(edge, 0, edge, context.tokens.gapLg),
          child: Text(
            context.l10n.audiobookBookmarksEmpty,
            style: theme.textTheme.bodyMedium?.copyWith(
              color: theme.colorScheme.onSurfaceVariant,
            ),
          ),
        ),
      );
    }
    return SliverPadding(
      padding: _listPadding(context),
      sliver: SliverList.builder(
        itemCount: bookmarks.length,
        itemBuilder: (context, index) {
          final bookmark = bookmarks[index];
          final place = _place(context, bookmark);
          final at = audiobookClock(bookmark.position);
          void menu(Offset position) => unawaited(
            showContextMenu(
              context,
              position: position,
              title: bookmark.note.isEmpty ? place : bookmark.note,
              subtitle: at,
              groups: [
                [
                  ContextMenuAction(
                    icon: Icons.edit_outlined,
                    label: context.l10n.audiobookEditNote,
                    onSelected: () =>
                        unawaited(_editNote(context, ref, bookmark)),
                  ),
                ],
                [
                  ContextMenuAction(
                    icon: Icons.delete_outline,
                    label: context.l10n.audiobookDeleteBookmark,
                    destructive: true,
                    onSelected: () =>
                        unawaited(_delete(context, ref, bookmark)),
                  ),
                ],
              ],
            ),
          );
          if (desktop) {
            // A bookmark glyph in the number column and its clock at the end.
            return DesktopMediaRow(
              key: ValueKey('audiobook-bookmark:${bookmark.id}'),
              title: bookmark.note.isEmpty ? place : bookmark.note,
              mark: Icon(
                CupertinoIcons.bookmark,
                size: 13,
                color: theme.colorScheme.onSurfaceVariant,
              ),
              subtitle: bookmark.note.isEmpty ? null : Text(place),
              figure: Text(at),
              rule: index < bookmarks.length - 1,
              onTap: () => onPlay(bookmark),
              onLongPress: () =>
                  menu(contextMenuOriginOf(context) ?? Offset.zero),
              onMenu: menu,
            );
          }
          return TrackCardSegment.at(
            key: ValueKey('audiobook-bookmark:${bookmark.id}'),
            index: index,
            count: bookmarks.length,
            child: TrackCard(
              style: mediaRowStyle(context),
              leadingWidth: 28,
              leading: const SizedBox(
                width: 28,
                child: AppIcon.adaptive(Icons.bookmark_outline, size: 20),
              ),
              title: bookmark.note.isEmpty ? place : bookmark.note,
              subtitle: Text(
                bookmark.note.isEmpty ? at : '$place · $at',
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
              ),
              trailing: Builder(
                builder: (button) => AppIconButton(
                  tooltip: MaterialLocalizations.of(context).showMenuTooltip,
                  icon: const AppIcon.adaptive(Icons.more_horiz),
                  onPressed: () => menu(
                    contextMenuPositionBelow(button) ??
                        contextMenuOriginOf(button) ??
                        Offset.zero,
                  ),
                ),
              ),
              onTap: () => onPlay(bookmark),
              onContextMenu: menu,
            ),
          );
        },
      ),
    );
  }
}

/// Asks for a bookmark's note; an empty note is allowed and clears it.
class _NoteDialog extends StatefulWidget {
  const _NoteDialog({required this.initial});

  final String initial;

  @override
  State<_NoteDialog> createState() => _NoteDialogState();
}

class _NoteDialogState extends State<_NoteDialog> {
  late final _controller = TextEditingController(text: widget.initial);

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  void _save() => Navigator.pop(context, _controller.text.trim());

  @override
  Widget build(BuildContext context) => AppAlertDialog(
    title: Text(context.l10n.audiobookEditNote),
    content: AppTextField(
      controller: _controller,
      label: context.l10n.audiobookNote,
      hint: context.l10n.audiobookNoteHint,
      maxLines: 3,
      autofocus: true,
      textInputAction: TextInputAction.done,
      onSubmitted: (_) => _save(),
    ),
    actions: [
      AppDialogAction(
        onPressed: () => Navigator.pop(context),
        child: Text(context.l10n.dialogCancel),
      ),
      AppDialogAction(
        filled: true,
        onPressed: _save,
        child: Text(context.l10n.dialogSave),
      ),
    ],
  );
}
