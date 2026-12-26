part of 'home_tab.dart';

/// Loose ends of the collection: songs to fetch, albums with gaps,
/// recognized songs not kept and downloads that failed. Each row shows only
/// while it has something.
class _HomeUnfinishedSection extends ConsumerWidget {
  const _HomeUnfinishedSection({required this.inset, required this.last});

  final double inset;

  /// Shown while the section leaves.
  final HomeUnfinished last;

  static bool hasContent(WidgetRef ref) =>
      !ref.watch(homeUnfinishedProvider).isEmpty;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = context.l10n;
    final now = ref.watch(homeUnfinishedProvider);
    final unfinished = now.isEmpty ? last : now;
    final queueRuns = ref.watch(
      downloadQueueProvider.select((s) => s.isProcessing),
    );
    void open(Widget page) => pushPage<void>(context, (_) => page);
    final rows = unfinished.rows;
    if (_homeDesktop(context)) {
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          _HomeCoversHeading(title: l10n.homeUnfinishedTitle),
          _HomeNoteRows(
            rows: [
              for (final row in rows)
                if (unfinished.countOf(row) case final count)
                  switch (row) {
                    HomeUnfinishedRow.wishlist => _HomeNoteRow(
                      icon: Icons.add_circle_outline,
                      title: l10n.homeUnfinishedWishlist(count),
                      onTap: () => open(
                        const LibraryTracksFolderScreen(
                          mode: LibraryTracksFolderMode.wishlist,
                        ),
                      ),
                    ),
                    HomeUnfinishedRow.incompleteAlbums => _HomeNoteRow(
                      icon: Icons.rule,
                      title: l10n.homeUnfinishedAlbums(count),
                      trailing: AppIconButton(
                        key: const ValueKey('home-unfinished-fill-albums'),
                        onPressed: () => showAlbumGapFill(context, ref),
                        icon: const Icon(Icons.download),
                        tooltip: l10n.albumGapsDownload,
                      ),
                      onTap: () => open(const _HomeIncompleteAlbumsPage()),
                    ),
                    HomeUnfinishedRow.recognized => _HomeNoteRow(
                      icon: Icons.mic,
                      title: l10n.homeUnfinishedRecognized(count),
                      onTap: () => _openRecognition(context),
                    ),
                    HomeUnfinishedRow.failedDownloads => _HomeNoteRow(
                      icon: Icons.error_outline,
                      title: l10n.homeUnfinishedFailed(count),
                      // As in the queue header: no retry while the queue runs.
                      trailing: queueRuns
                          ? null
                          : AppIconButton(
                              key: const ValueKey('home-unfinished-retry'),
                              onPressed: () => ref
                                  .read(downloadQueueProvider.notifier)
                                  .retryAllFailed(),
                              icon: const Icon(Icons.replay_rounded),
                              tooltip: l10n.queueRetryAllFailed(count),
                            ),
                      onTap: () => open(
                        const Scaffold(
                          body: QueueTab(librarySection: 'downloads'),
                        ),
                      ),
                    ),
                  },
            ],
          ),
        ],
      );
    }
    if (_homeMornyeDesktop(context)) {
      return _HomeSection(
        title: l10n.homeUnfinishedTitle,
        inset: inset,
        child: _HomeDesktopRows(
          rows: [
            for (final row in rows)
              if (unfinished.countOf(row) case final count)
                switch (row) {
                  HomeUnfinishedRow.wishlist => _HomeDesktopRow(
                    icon: Icons.add_circle_outline,
                    title: l10n.homeUnfinishedWishlist(count),
                    onTap: () => open(
                      const LibraryTracksFolderScreen(
                        mode: LibraryTracksFolderMode.wishlist,
                      ),
                    ),
                  ),
                  HomeUnfinishedRow.incompleteAlbums => _HomeDesktopRow(
                    icon: Icons.rule,
                    title: l10n.homeUnfinishedAlbums(count),
                    trailing: _HomeDesktopGlyphButton(
                      key: const ValueKey('home-unfinished-fill-albums'),
                      icon: Icons.download,
                      label: l10n.albumGapsDownload,
                      onPressed: () => showAlbumGapFill(context, ref),
                    ),
                    onTap: () => open(const _HomeIncompleteAlbumsPage()),
                  ),
                  HomeUnfinishedRow.recognized => _HomeDesktopRow(
                    icon: Icons.mic,
                    title: l10n.homeUnfinishedRecognized(count),
                    onTap: () => _openRecognition(context),
                  ),
                  HomeUnfinishedRow.failedDownloads => _HomeDesktopRow(
                    icon: Icons.error_outline,
                    title: l10n.homeUnfinishedFailed(count),
                    trailing: queueRuns
                        ? null
                        : _HomeDesktopGlyphButton(
                            key: const ValueKey('home-unfinished-retry'),
                            icon: Icons.replay_rounded,
                            label: l10n.queueRetryAllFailed(count),
                            onPressed: () => ref
                                .read(downloadQueueProvider.notifier)
                                .retryAllFailed(),
                          ),
                    onTap: () => open(
                      const Scaffold(
                        body: QueueTab(librarySection: 'downloads'),
                      ),
                    ),
                  ),
                },
          ],
        ),
      );
    }
    final items = [
      for (final (index, row) in rows.indexed)
        if (unfinished.countOf(row) case final count)
          switch (row) {
            HomeUnfinishedRow.wishlist => SettingsItem(
              icon: Icons.add_circle_outline,
              showIconInMornye: true,
              title: l10n.homeUnfinishedWishlist(count),
              showDivider: index < rows.length - 1,
              onTap: () => open(
                const LibraryTracksFolderScreen(
                  mode: LibraryTracksFolderMode.wishlist,
                ),
              ),
            ),
            HomeUnfinishedRow.incompleteAlbums => SettingsItem(
              icon: Icons.rule,
              showIconInMornye: true,
              title: l10n.homeUnfinishedAlbums(count),
              showDivider: index < rows.length - 1,
              trailing: AppIconButton(
                key: const ValueKey('home-unfinished-fill-albums'),
                onPressed: () => showAlbumGapFill(context, ref),
                icon: const AppIcon.adaptive(Icons.download),
                tooltip: l10n.albumGapsDownload,
              ),
              onTap: () => open(const _HomeIncompleteAlbumsPage()),
            ),
            HomeUnfinishedRow.recognized => SettingsItem(
              icon: Icons.mic,
              showIconInMornye: true,
              title: l10n.homeUnfinishedRecognized(count),
              showDivider: index < rows.length - 1,
              onTap: () => _openRecognition(context),
            ),
            HomeUnfinishedRow.failedDownloads => SettingsItem(
              icon: Icons.error_outline,
              showIconInMornye: true,
              title: l10n.homeUnfinishedFailed(count),
              showDivider: index < rows.length - 1,
              // As in the queue header: no retry while the queue runs.
              trailing: queueRuns
                  ? null
                  : AppIconButton(
                      key: const ValueKey('home-unfinished-retry'),
                      onPressed: () => ref
                          .read(downloadQueueProvider.notifier)
                          .retryAllFailed(),
                      icon: const AppIcon.adaptive(Icons.replay_rounded),
                      tooltip: l10n.queueRetryAllFailed(count),
                    ),
              onTap: () => open(
                const Scaffold(body: QueueTab(librarySection: 'downloads')),
              ),
            ),
          },
    ];
    return _HomeSection(
      title: l10n.homeUnfinishedTitle,
      inset: inset,
      // A list row stays readable width on a wide desktop pane.
      child: Align(
        alignment: AlignmentDirectional.centerStart,
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: _homeWideColumnsMinWidth),
          child: SettingsGroup(
            margin: EdgeInsets.zero,
            connected: true,
            children: items,
          ),
        ),
      ),
    );
  }

  /// The history lists the songs; a result's Search returns its query.
  Future<void> _openRecognition(BuildContext context) async {
    final query = await openMusicRecognition(context, listenOnOpen: false);
    if (query != null && query.trim().isNotEmpty) {
      ShellNavigationService.requestSearch(query: query);
    }
  }
}

const LibraryBrowseRequest _homeIncompleteAlbumsRequest = (
  artists: false,
  artist: null,
  search: '',
  sort: 'a-z',
  limit: 40,
  completeness: incompleteAlbumFilter,
  source: null,
);

/// The Library's incomplete albums, as its Incomplete albums filter finds
/// them, with how many of their songs are kept.
class _HomeIncompleteAlbumsPage extends ConsumerWidget {
  const _HomeIncompleteAlbumsPage();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = context.l10n;
    final inset = 16 + wideListInset(context);
    final albums = ref.watch(
      libraryBrowseProvider(_homeIncompleteAlbumsRequest),
    );
    final entries = albums.value?.entries ?? const <LibraryBrowseEntry>[];
    // A Mornye computer lists them as the Library's album grid on the window
    // background, with short gray lines for the other states.
    final desktop = _homeMornyeDesktop(context);
    final desktopEdge = wideListInset(context) + DesktopAlbumGrid.edge;
    Widget note(String text, {Widget? action}) => SliverFillRemaining(
      hasScrollBody: false,
      child: Center(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(32, 0, 32, 64),
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 420),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  text,
                  textAlign: TextAlign.center,
                  style: TextStyle(
                    fontSize: 13,
                    height: 18 / 13,
                    color: Theme.of(context).colorScheme.onSurfaceVariant,
                  ),
                ),
                if (action != null) ...[const SizedBox(height: 8), action],
              ],
            ),
          ),
        ),
      ),
    );
    void retry() =>
        ref.invalidate(libraryBrowseProvider(_homeIncompleteAlbumsRequest));
    final Widget body;
    if (!albums.hasValue && !albums.isLoading && albums.hasError) {
      body = desktop
          ? note(
              context.friendlyError(albums.error),
              action: DesktopTextAction(
                label: l10n.dialogRetry,
                onPressed: retry,
              ),
            )
          : SliverPadding(
              padding: EdgeInsets.symmetric(horizontal: inset),
              sliver: SliverToBoxAdapter(
                child: ErrorCard(
                  title: l10n.libraryAlbumsLoadFailed,
                  error: context.friendlyError(albums.error),
                  colorScheme: Theme.of(context).colorScheme,
                  onRetry: retry,
                ),
              ),
            );
    } else if (!albums.hasValue) {
      body = const SliverFillRemaining(
        hasScrollBody: false,
        child: Center(child: AppLoadingIndicator()),
      );
    } else if (entries.isEmpty) {
      body = desktop
          ? note(l10n.homeUnfinishedAlbumsNone)
          : SliverFillRemaining(
              hasScrollBody: false,
              child: EmptyState(
                icon: Icons.rule,
                title: l10n.homeUnfinishedAlbumsNone,
              ),
            );
    } else if (desktop) {
      body = SliverPadding(
        padding: EdgeInsets.fromLTRB(desktopEdge, 22, desktopEdge, 48),
        sliver: SliverDesktopAlbumGrid(
          itemCount: entries.length,
          itemBuilder: (context, index) =>
              _HomeIncompleteAlbumTile(album: entries[index]),
        ),
      );
    } else {
      body = SliverSettingsGroup(
        margin: EdgeInsets.symmetric(horizontal: inset),
        itemCount: entries.length,
        itemBuilder: (context, index) =>
            _HomeIncompleteAlbumRow(album: entries[index]),
      );
    }
    final page = Scaffold(
      body: NotificationListener<ScrollNotification>(
        onNotification: (notification) {
          if (notification.metrics.extentAfter < 500 &&
              (albums.value?.hasMore ?? false)) {
            unawaited(
              ref
                  .read(
                    libraryBrowseProvider(
                      _homeIncompleteAlbumsRequest,
                    ).notifier,
                  )
                  .loadMore(),
            );
          }
          return false;
        },
        child: CustomScrollView(
          slivers: [
            AppSliverHeader.page(
              title: l10n.libraryFilterIncompleteAlbums,
              actions: [
                if (entries.isNotEmpty)
                  HeaderToolbarActions(
                    actions: (context, ref) => [
                      ContextMenuAction(
                        icon: Icons.download,
                        label: l10n.albumGapsDownload,
                        onSelected: () => showAlbumGapFill(context, ref),
                      ),
                    ],
                  ),
              ],
            ),
            if (!desktop) const SliverToBoxAdapter(child: SizedBox(height: 8)),
            body,
            const NavBarSliverSpacer(),
          ],
        ),
      ),
    );
    return desktop ? page : MornyeSettingsTheme(child: page);
  }
}

/// An incomplete album on a Mornye computer: the Library's album tile with
/// how many of its songs are kept after the artist.
class _HomeIncompleteAlbumTile extends StatelessWidget {
  const _HomeIncompleteAlbumTile({required this.album});

  final LibraryBrowseEntry album;

  @override
  Widget build(BuildContext context) {
    final progress = _homeIncompleteAlbumProgress(context.l10n, album);
    return DesktopAlbumTile(
      cover: LibraryBrowseArtwork(entry: album),
      title: album.name,
      subtitle: album.artist.isEmpty ? progress : '${album.artist} · $progress',
      onTap: () => _openHomeLibraryAlbum(context, album),
    );
  }
}

/// "7 of 12 songs", or the kept count when the full length is unknown.
String _homeIncompleteAlbumProgress(
  AppLocalizations l10n,
  LibraryBrowseEntry album,
) {
  final completeness = album.completeness;
  final expected = completeness?.expected;
  final present = completeness?.present ?? album.trackCount;
  return expected == null
      ? l10n.homeUnfinishedAlbumSomeMissing(present)
      : l10n.homeUnfinishedAlbumProgress(present, expected);
}

class _HomeIncompleteAlbumRow extends StatelessWidget {
  const _HomeIncompleteAlbumRow({required this.album});

  final LibraryBrowseEntry album;

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final colorScheme = Theme.of(context).colorScheme;
    // A phone takes the Library's 52dp row cover at radius 10.
    final phone = materialPhoneLayout(context);
    final coverSize = phone ? materialRowCoverSize : 48.0;
    final radius = BorderRadius.circular(
      phone ? materialRowCoverRadius : context.tokens.radiusThumb,
    );
    final progress = _homeIncompleteAlbumProgress(l10n, album);
    final cacheWidth = (coverSize * MediaQuery.devicePixelRatioOf(context))
        .round();
    return ListTile(
      leading: ClipRRect(
        borderRadius: radius,
        child: SizedBox.square(
          dimension: coverSize,
          child: album.source == 'local'
              ? LocalLibraryArtworkBuilder(
                  coverPath: album.cover,
                  filePath: album.samplePath,
                  builder: (context, cover) => PlayerArtwork(
                    artUri: cover,
                    colorScheme: colorScheme,
                    cacheWidth: cacheWidth,
                    iconSize: 20,
                  ),
                )
              : _DownloadedOrRemoteCover(
                  downloadedFilePath: album.samplePath,
                  imageUrl: album.cover,
                  width: coverSize,
                  height: coverSize,
                  borderRadius: BorderRadius.zero,
                  fallbackIcon: Icons.album_outlined,
                  fallbackIconSize: 20,
                  colorScheme: colorScheme,
                ),
        ),
      ),
      title: Text(album.name, maxLines: 1, overflow: TextOverflow.ellipsis),
      subtitle: Text(
        album.artist.isEmpty ? progress : '${album.artist} · $progress',
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
      ),
      onTap: () => _openHomeLibraryAlbum(context, album),
    );
  }
}
