import 'package:material_ui/material_ui.dart';
import 'package:mornye/l10n/l10n.dart';
import 'package:mornye/models/unified_library_item.dart';
import 'package:mornye/providers/library_browse_provider.dart';
import 'package:mornye/screens/mornye_library_screen.dart'
    show LibraryBrowseArtwork;
import 'package:mornye/services/library_database.dart';
import 'package:mornye/widgets/app_icon.dart';
import 'package:mornye/utils/artist_utils.dart';
import 'package:mornye/utils/library_artist_name.dart';
import 'package:mornye/widgets/desktop/track_table.dart'
    show TrackTableLayout, albumCompactSeparatorSide;

/// One album on a desktop artist page: the artist's songs on it in disc and
/// track order, and what its heading shows.
class ArtistAlbumSection {
  const ArtistAlbumSection({
    required this.album,
    required this.items,
    required this.latest,
    this.genre,
    this.year,
  });

  /// The album as the Library's album grid lists it, for its cover and page.
  final LibraryBrowseEntry album;
  final List<UnifiedLibraryItem> items;

  /// When the album's newest song came into the Library.
  final DateTime latest;
  final String? genre;
  final int? year;

  /// "Genre · Year", whichever are known.
  String get details => [?genre, ?year?.toString()].join(' · ');
}

/// One artist on the desktop All Artists page: the name its albums credit
/// and those albums.
class ArtistAlbumGroup {
  const ArtistAlbumGroup({required this.name, required this.sections});

  final String name;
  final List<ArtistAlbumSection> sections;

  /// The songs in the order shown.
  List<UnifiedLibraryItem> get items => [
    for (final section in sections) ...section.items,
  ];
}

/// [songs] by album artist (the artist tag when a song has none), A to Z,
/// each artist's albums ordered by the album [sort] mode. A song shows under
/// each artist its album credits: "A & B" under A and under B.
List<ArtistAlbumGroup> artistAlbumGroups(
  List<UnifiedLibraryItem> songs, {
  required String sort,
}) {
  final byArtist = <String, List<UnifiedLibraryItem>>{};
  final names = <String, String>{};
  // A Library has far fewer album artists than songs: split each once.
  final creditsOf = <String, Map<String, String>>{};
  for (final song in songs) {
    final albumArtist =
        song.historyItem?.albumArtist ?? song.localItem?.albumArtist;
    final owner = (albumArtist ?? '').trim().isEmpty
        ? song.artistName
        : albumArtist!;
    final artists = creditsOf[owner] ??= () {
      final label = libraryArtistName(owner);
      final credited = splitArtistNames(label);
      return credited.length <= 1
          ? {libraryAlbumArtistKey(albumArtist, song.artistName): label}
          : {
              for (final name in credited)
                libraryArtistKey(name): libraryArtistName(name),
            };
    }();
    for (final MapEntry(:key, value: name) in artists.entries) {
      if (key.isEmpty) continue;
      byArtist.putIfAbsent(key, () => []).add(song);
      names.putIfAbsent(key, () => name);
    }
  }
  final keys = byArtist.keys.toList()..sort();
  return [
    for (final key in keys)
      ArtistAlbumGroup(
        name: names[key]!,
        sections: artistAlbumSections(byArtist[key]!, sort: sort),
      ),
  ];
}

/// [songs] grouped by album, ordered by the Library's album [sort] mode.
/// Sizes are not known per song, so the size orders fall back to titles.
List<ArtistAlbumSection> artistAlbumSections(
  List<UnifiedLibraryItem> songs, {
  required String sort,
}) {
  final groups = <String, List<UnifiedLibraryItem>>{};
  for (final song in songs) {
    groups.putIfAbsent(_albumKey(song), () => []).add(song);
  }
  final sections = [
    for (final MapEntry(:key, :value) in groups.entries) _section(key, value),
  ];
  int byTitle(ArtistAlbumSection a, ArtistAlbumSection b) =>
      a.album.name.toLowerCase().compareTo(b.album.name.toLowerCase());
  int byYear(ArtistAlbumSection a, ArtistAlbumSection b, bool ascending) {
    final (ay, by) = (a.year, b.year);
    if (ay == by) return byTitle(a, b);
    if (ay == null) return 1;
    if (by == null) return -1;
    return ascending ? ay.compareTo(by) : by.compareTo(ay);
  }

  sections.sort(switch (sort) {
    'latest' => (a, b) => b.latest.compareTo(a.latest),
    'year-asc' => (a, b) => byYear(a, b, true),
    'year-desc' => (a, b) => byYear(a, b, false),
    _ => byTitle,
  });
  return sections;
}

/// The album a song belongs to, as the Library's album keys group them.
String _albumKey(UnifiedLibraryItem song) {
  return LibraryDatabase.albumKeyFor(
    song.albumName,
    song.localItem?.albumArtist ?? song.historyItem?.albumArtist,
    song.artistName,
  );
}

ArtistAlbumSection _section(String key, List<UnifiedLibraryItem> songs) {
  int? disc(UnifiedLibraryItem song) =>
      song.localItem?.discNumber ?? song.historyItem?.discNumber;
  int? track(UnifiedLibraryItem song) =>
      song.localItem?.trackNumber ?? song.historyItem?.trackNumber;
  final items = [...songs]
    ..sort((a, b) {
      final byDisc = (disc(a) ?? 1).compareTo(disc(b) ?? 1);
      if (byDisc != 0) return byDisc;
      final byTrack = (track(a) ?? 1 << 20).compareTo(track(b) ?? 1 << 20);
      if (byTrack != 0) return byTrack;
      return a.trackName.toLowerCase().compareTo(b.trackName.toLowerCase());
    });
  final first = items.first;
  final local = first.localItem;
  final albumArtist =
      (local?.albumArtist ?? first.historyItem?.albumArtist)?.trim() ?? '';
  String? firstOf(String? Function(UnifiedLibraryItem song) value) {
    for (final song in items) {
      final text = value(song)?.trim();
      if (text != null && text.isNotEmpty) return text;
    }
    return null;
  }

  final yearMatch = RegExp(r'\d{4}').firstMatch(
    firstOf(
          (song) =>
              song.localItem?.releaseDate ?? song.historyItem?.releaseDate,
        ) ??
        '',
  );
  final year = yearMatch == null ? null : int.parse(yearMatch.group(0)!);
  return ArtistAlbumSection(
    album: LibraryBrowseEntry(
      source: items.any((song) => song.source != first.source)
          ? 'mixed'
          : local != null
          ? 'local'
          : 'downloaded',
      key: key,
      name: first.albumName,
      artist: albumArtist.isNotEmpty ? albumArtist : first.artistName,
      cover: firstOf((song) => song.localCoverPath ?? song.coverUrl),
      samplePath: first.filePath,
      trackCount: items.length,
      year: year,
    ),
    items: items,
    latest: items
        .map((song) => song.addedAt)
        .reduce((a, b) => a.isAfter(b) ? a : b),
    genre: firstOf((song) => song.localItem?.genre ?? song.historyItem?.genre),
    year: year,
  );
}

/// Geometry of the desktop artist page beside the artist list, measured on
/// the reference app in points from the pane's edges.
abstract final class DesktopArtistLayout {
  // The name and its hairline start 40 in; the glyph buttons end 32 and
  // the hairline 30 before the pane's end.
  static const double headerStart = 40;
  static const double buttonsEnd = 32;
  static const double headerLineEnd = 30;

  // From the toolbar down: the name's line, the hairline under it, the
  // song count's line and the first album.
  static const double nameTop = 24;
  static const double nameSize = 26;
  static const double nameLine = 31;
  static const double nameToLine = 9;
  static const double lineToCount = 8;
  static const double smallSize = 11;
  static const double smallLine = 13;
  static const double countToAlbums = 38;

  // All Artists stacks each artist under a 24pt name with no song count:
  // the first 13.5 under the toolbar, the rest 48.5 under the album gap,
  // the hairline 14.5 under the name's line and the albums 30 under it.
  static const double allNameSize = 24;
  static const double allNameLine = 29;
  static const double allFirstTop = 13.5;
  static const double allNextTop = 48.5;
  static const double allNameToLine = 14.5;
  static const double allLineToAlbums = 30;

  // An album: the cover, then its title, details and songs from 300 in,
  // the songs ending 60 before the pane's end.
  static const double coverStart = 30;
  static const double cover = 240;
  static const double coverRadius = 6;
  static const double textStart = 300;
  static const double listEnd = 60;
  // Measured live: title capitals 13pt tall, its baseline 18 under the
  // cover's top, the details' 28 under it and the hairline 23 under that.
  static const double titleSize = 18;
  static const double titleLine = 23;
  static const double titleToDetails = 12;
  static const double detailsToLine = 21;
  static const double albumGap = 40;

  // A pane narrower than 780 stacks each album: a 117pt cover, its title
  // 39 under it, and the songs from 30 in to 30 before the pane's end.
  static const double besideMinWidth = 780;
  static const double stackedCover = 117;
  static const double stackedCoverToTitle = 39;

  // The songs' rows reach this far before [textStart], so a marked row's
  // fill starts there.
  static const double rowLead = TrackTableLayout.albumCompactGutter;

  static const double button = 25;
  static const double buttonGap = 11;
}

/// About how tall [section]'s sliver is, for [DesktopLazySliver].
double desktopArtistAlbumEstimate(ArtistAlbumSection section) {
  const heading =
      DesktopArtistLayout.titleLine +
      DesktopArtistLayout.titleToDetails +
      DesktopArtistLayout.smallLine +
      DesktopArtistLayout.detailsToLine +
      1;
  final songs =
      heading + section.items.length * TrackTableLayout.albumCompactRowHeight;
  return (songs > DesktopArtistLayout.cover
          ? songs
          : DesktopArtistLayout.cover) +
      DesktopArtistLayout.albumGap;
}

/// How tall an All Artists name is, [first] or after an album.
double desktopAllArtistsHeaderExtent({required bool first}) =>
    (first ? DesktopArtistLayout.allFirstTop : DesktopArtistLayout.allNextTop) +
    DesktopArtistLayout.allNameLine +
    DesktopArtistLayout.allNameToLine +
    1 +
    DesktopArtistLayout.allLineToAlbums;

/// Builds [builder]'s sliver once it nears the viewport and keeps it; until
/// then it holds [estimate] points, so a long page builds only what is seen.
class DesktopLazySliver extends StatefulWidget {
  const DesktopLazySliver({
    super.key,
    required this.estimate,
    required this.builder,
  });

  final double estimate;
  final WidgetBuilder builder;

  @override
  State<DesktopLazySliver> createState() => _DesktopLazySliverState();
}

class _DesktopLazySliverState extends State<DesktopLazySliver> {
  bool _reached = false;
  Widget? _sliver;

  @override
  void didUpdateWidget(DesktopLazySliver oldWidget) {
    super.didUpdateWidget(oldWidget);
    _sliver = null;
  }

  @override
  Widget build(BuildContext context) => SliverLayoutBuilder(
    builder: (context, constraints) {
      // Reached when its space meets the cache area around the viewport;
      // a jump far down passes over the rest unbuilt.
      _reached =
          _reached ||
          (constraints.remainingCacheExtent > 0 &&
              constraints.scrollOffset + constraints.cacheOrigin <
                  widget.estimate);
      if (!_reached) {
        return SliverToBoxAdapter(child: SizedBox(height: widget.estimate));
      }
      // The same widget each scroll frame, so nothing under it rebuilds.
      return _sliver ??= widget.builder(context);
    },
  );
}

/// The hairline under the artist's name and over an album's songs.
Color desktopArtistLineColor(ColorScheme scheme) =>
    albumCompactSeparatorSide(scheme).color;

/// A glyph on a faint round fill, as beside the artist's name and an
/// album's title.
class DesktopArtistGlyphButton extends StatelessWidget {
  const DesktopArtistGlyphButton({
    super.key,
    required this.icon,
    required this.tooltip,
    required this.onPressed,
  });

  final IconData icon;
  final String tooltip;
  final VoidCallback? onPressed;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return IconButton(
      tooltip: tooltip,
      onPressed: onPressed,
      icon: AppIcon.adaptive(icon),
      style:
          IconButton.styleFrom(
            fixedSize: const Size.square(DesktopArtistLayout.button),
            minimumSize: const Size.square(DesktopArtistLayout.button),
            padding: EdgeInsets.zero,
            iconSize: 15,
            foregroundColor: scheme.onSurface,
            tapTargetSize: MaterialTapTargetSize.shrinkWrap,
            splashFactory: NoSplash.splashFactory,
            animationDuration: Duration.zero,
          ).copyWith(
            // A gray 45 disc on the gray 35 page; hover lifts it a step.
            overlayColor: const WidgetStatePropertyAll(Colors.transparent),
            backgroundColor: WidgetStateProperty.resolveWith(
              (states) => scheme.onSurface.withValues(
                alpha:
                    states.contains(WidgetState.hovered) ||
                        states.contains(WidgetState.pressed)
                    ? 0.1
                    : 0.045,
              ),
            ),
          ),
    );
  }
}

/// [buttons] in a row, [DesktopArtistLayout.buttonGap] apart.
Widget _buttonRow(List<Widget> buttons) => Row(
  mainAxisSize: MainAxisSize.min,
  children: [
    for (final (index, button) in buttons.indexed) ...[
      if (index > 0) const SizedBox(width: DesktopArtistLayout.buttonGap),
      button,
    ],
  ],
);

/// The artist's name with [buttons] at the end of its line, a hairline, and
/// [count] under it.
class DesktopArtistHeader extends StatelessWidget {
  const DesktopArtistHeader({
    super.key,
    required this.name,
    required this.count,
    required this.buttons,
  }) : stacked = false,
       first = true;

  /// One artist of the All Artists page: a smaller name and no count.
  /// [first] is the page's top artist; the others follow an album.
  const DesktopArtistHeader.stacked({
    super.key,
    required this.name,
    required this.buttons,
    required this.first,
  }) : count = null,
       stacked = true;

  final String name;

  /// Such as "12 tracks"; null while the songs load.
  final String? count;
  final List<Widget> buttons;
  final bool stacked;
  final bool first;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final nameSize = stacked
        ? DesktopArtistLayout.allNameSize
        : DesktopArtistLayout.nameSize;
    final nameLine = stacked
        ? DesktopArtistLayout.allNameLine
        : DesktopArtistLayout.nameLine;
    return Padding(
      padding: EdgeInsets.only(
        top: !stacked
            ? DesktopArtistLayout.nameTop
            : first
            ? DesktopArtistLayout.allFirstTop
            : DesktopArtistLayout.allNextTop,
        bottom: stacked
            ? DesktopArtistLayout.allLineToAlbums
            : DesktopArtistLayout.countToAlbums,
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Padding(
            padding: const EdgeInsetsDirectional.only(
              start: DesktopArtistLayout.headerStart,
              end: DesktopArtistLayout.buttonsEnd,
            ),
            child: Row(
              children: [
                Expanded(
                  child: Semantics(
                    header: true,
                    child: Text(
                      name,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: theme.textTheme.headlineSmall?.copyWith(
                        fontSize: nameSize,
                        height: nameLine / nameSize,
                        fontWeight: FontWeight.w700,
                        color: scheme.onSurface,
                      ),
                    ),
                  ),
                ),
                const SizedBox(width: 16),
                // Sets the discs' centers 1.5pt under the name line's middle,
                // or on it on All Artists.
                Padding(
                  padding: EdgeInsets.only(top: stacked ? 0 : 3),
                  child: _buttonRow(buttons),
                ),
              ],
            ),
          ),
          SizedBox(
            height: stacked
                ? DesktopArtistLayout.allNameToLine
                : DesktopArtistLayout.nameToLine,
          ),
          Padding(
            padding: const EdgeInsetsDirectional.only(
              start: DesktopArtistLayout.headerStart,
              end: DesktopArtistLayout.headerLineEnd,
            ),
            child: SizedBox(
              height: 1,
              child: ColoredBox(color: desktopArtistLineColor(scheme)),
            ),
          ),
          if (!stacked) ...[
            const SizedBox(height: DesktopArtistLayout.lineToCount),
            Padding(
              padding: const EdgeInsetsDirectional.only(
                start: DesktopArtistLayout.headerStart,
              ),
              child: Text(
                count ?? '',
                maxLines: 1,
                style: desktopArtistSmallStyle(theme),
              ),
            ),
          ],
        ],
      ),
    );
  }
}

/// The song count and an album's genre and year: 11pt in the secondary
/// color.
TextStyle? desktopArtistSmallStyle(ThemeData theme) =>
    theme.textTheme.bodySmall?.copyWith(
      fontSize: DesktopArtistLayout.smallSize,
      height: DesktopArtistLayout.smallLine / DesktopArtistLayout.smallSize,
      fontWeight: FontWeight.w500,
      color: theme.colorScheme.onSurfaceVariant,
    );

/// One album of the artist page as a sliver: the cover at the start, its
/// title, details and [buttons] beside it, then [songs] (a sliver) under a
/// hairline. A pane narrower than [DesktopArtistLayout.besideMinWidth]
/// puts a smaller cover over them. A click on the cover or the title runs
/// [onOpen].
class DesktopArtistAlbumSection extends StatefulWidget {
  const DesktopArtistAlbumSection({
    super.key,
    required this.section,
    required this.songs,
    required this.buttons,
    required this.onOpen,
  });

  final ArtistAlbumSection section;
  final Widget songs;
  final List<Widget> buttons;
  final VoidCallback onOpen;

  @override
  State<DesktopArtistAlbumSection> createState() =>
      _DesktopArtistAlbumSectionState();
}

class _DesktopArtistAlbumSectionState extends State<DesktopArtistAlbumSection> {
  bool? _stacked;
  Widget? _sliver;

  @override
  void didUpdateWidget(DesktopArtistAlbumSection oldWidget) {
    super.didUpdateWidget(oldWidget);
    _sliver = null;
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _sliver = null;
  }

  // Every scroll frame lays this out again; the same sliver comes back
  // until the pane's width crosses the stacking width.
  @override
  Widget build(BuildContext context) => SliverLayoutBuilder(
    builder: (_, constraints) {
      final stacked =
          constraints.crossAxisExtent < DesktopArtistLayout.besideMinWidth;
      if (stacked != _stacked) {
        _stacked = stacked;
        _sliver = null;
      }
      return _sliver ??= _section(stacked: stacked);
    },
  );

  Widget _section({required bool stacked}) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final section = widget.section;
    final album = section.album;
    final coverSize = stacked
        ? DesktopArtistLayout.stackedCover
        : DesktopArtistLayout.cover;
    final cacheWidth = (coverSize * MediaQuery.devicePixelRatioOf(context))
        .round();
    Widget opens(Widget child) => MouseRegion(
      cursor: SystemMouseCursors.click,
      child: GestureDetector(onTap: widget.onOpen, child: child),
    );
    final cover = Semantics(
      button: true,
      label: context.l10n.a11yOpenAlbum(album.name),
      child: opens(
        ClipRRect(
          borderRadius: BorderRadius.circular(DesktopArtistLayout.coverRadius),
          child: SizedBox.square(
            dimension: coverSize,
            child: LibraryBrowseArtwork(entry: album, cacheWidth: cacheWidth),
          ),
        ),
      ),
    );
    final listEnd = stacked
        ? DesktopArtistLayout.headerLineEnd
        : DesktopArtistLayout.listEnd;
    final heading = Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Padding(
          padding: const EdgeInsetsDirectional.only(
            start: DesktopArtistLayout.rowLead,
            end: DesktopArtistLayout.buttonsEnd,
          ),
          child: Row(
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    opens(
                      Text(
                        album.name,
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: theme.textTheme.titleMedium?.copyWith(
                          fontSize: DesktopArtistLayout.titleSize,
                          height:
                              DesktopArtistLayout.titleLine /
                              DesktopArtistLayout.titleSize,
                          fontWeight: FontWeight.w700,
                          color: scheme.onSurface,
                        ),
                      ),
                    ),
                    const SizedBox(height: DesktopArtistLayout.titleToDetails),
                    Text(
                      section.details,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: desktopArtistSmallStyle(theme),
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 16),
              _buttonRow(widget.buttons),
            ],
          ),
        ),
        const SizedBox(height: DesktopArtistLayout.detailsToLine),
        // The first row starts right under the hairline.
        Padding(
          padding: EdgeInsetsDirectional.only(
            start: DesktopArtistLayout.rowLead,
            end: listEnd,
          ),
          child: SizedBox(
            height: 1,
            child: ColoredBox(color: desktopArtistLineColor(scheme)),
          ),
        ),
      ],
    );
    if (stacked) {
      return SliverPadding(
        padding: const EdgeInsets.only(bottom: DesktopArtistLayout.albumGap),
        sliver: SliverMainAxisGroup(
          slivers: [
            SliverToBoxAdapter(
              child: Padding(
                padding: const EdgeInsetsDirectional.only(
                  start: DesktopArtistLayout.coverStart,
                  bottom: DesktopArtistLayout.stackedCoverToTitle,
                ),
                child: Align(
                  alignment: AlignmentDirectional.topStart,
                  child: cover,
                ),
              ),
            ),
            SliverPadding(
              padding: const EdgeInsetsDirectional.only(
                start:
                    DesktopArtistLayout.coverStart -
                    DesktopArtistLayout.rowLead,
              ),
              sliver: SliverMainAxisGroup(
                slivers: [
                  SliverToBoxAdapter(child: heading),
                  SliverPadding(
                    padding: EdgeInsetsDirectional.only(end: listEnd),
                    sliver: widget.songs,
                  ),
                ],
              ),
            ),
          ],
        ),
      );
    }
    return SliverPadding(
      padding: const EdgeInsets.only(bottom: DesktopArtistLayout.albumGap),
      sliver: SliverCrossAxisGroup(
        slivers: [
          SliverConstrainedCrossAxis(
            maxExtent:
                DesktopArtistLayout.textStart - DesktopArtistLayout.rowLead,
            sliver: SliverToBoxAdapter(
              child: Padding(
                padding: const EdgeInsetsDirectional.only(
                  start: DesktopArtistLayout.coverStart,
                ),
                child: Align(
                  alignment: AlignmentDirectional.topStart,
                  child: cover,
                ),
              ),
            ),
          ),
          SliverCrossAxisExpanded(
            flex: 1,
            sliver: SliverMainAxisGroup(
              slivers: [
                SliverToBoxAdapter(child: heading),
                SliverPadding(
                  padding: EdgeInsetsDirectional.only(end: listEnd),
                  sliver: widget.songs,
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}
