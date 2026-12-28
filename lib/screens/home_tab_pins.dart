part of 'home_tab.dart';

IconData _homePinIcon(HomePinKind kind) => switch (kind) {
  HomePinKind.album => Icons.album_outlined,
  HomePinKind.playlist => Icons.queue_music_rounded,
  HomePinKind.loved => Icons.favorite_border,
  HomePinKind.artist => Icons.person_outline,
  HomePinKind.genre => Icons.sell_outlined,
  HomePinKind.folder => Icons.folder_outlined,
};

/// [pin] as Home shows it now: a playlist under its current name and cover,
/// Loved in the current language.
HomePin _homePinShown(BuildContext context, WidgetRef ref, HomePin pin) {
  switch (pin.kind) {
    case HomePinKind.loved:
      return HomePin(
        kind: pin.kind,
        id: pin.id,
        title: context.l10n.collectionLoved,
      );
    case HomePinKind.playlist:
      final playlist = ref.watch(
        libraryCollectionsProvider.select(
          (s) => s.playlists.where((p) => p.id == pin.id).firstOrNull,
        ),
      );
      if (playlist == null) return pin;
      return HomePin.playlist(
        id: pin.id,
        name: playlist.name,
        cover:
            watchPlaylistCover(ref, playlist) ??
            (playlist.trackCount == 0 ? null : pin.cover),
      );
    case HomePinKind.album ||
        HomePinKind.artist ||
        HomePinKind.genre ||
        HomePinKind.folder:
      return pin;
  }
}

/// The kind of [pin], under its name on the Mornye shelf.
String _homePinSubtitle(AppLocalizations l10n, HomePin pin) =>
    switch (pin.kind) {
      HomePinKind.album => pin.subtitle,
      HomePinKind.playlist || HomePinKind.loved => l10n.collectionPlaylist,
      HomePinKind.artist => l10n.trackArtist,
      HomePinKind.genre => l10n.trackGenre,
      HomePinKind.folder => l10n.homePinFolder,
    };

/// The artwork of [pin] filling a square of [size], or [fallback] when it
/// has none.
Widget _homePinArtwork(
  BuildContext context,
  HomePin pin,
  double size, {
  required Widget fallback,
}) {
  final colorScheme = Theme.of(context).colorScheme;
  final cacheWidth = (size * MediaQuery.devicePixelRatioOf(context)).round();
  final iconSize = math.min(size * 0.4, 32.0);
  if (pin.source == 'downloaded') {
    return _DownloadedOrRemoteCover(
      downloadedFilePath: pin.coverFile,
      imageUrl: pin.cover,
      width: size,
      height: size,
      borderRadius: BorderRadius.zero,
      fallbackIcon: _homePinIcon(pin.kind),
      fallbackIconSize: iconSize,
      colorScheme: colorScheme,
    );
  }
  if (pin.source == 'local') {
    return LocalLibraryArtworkBuilder(
      coverPath: pin.cover,
      filePath: pin.coverFile,
      builder: (context, cover) => cover == null
          ? fallback
          : PlayerArtwork(
              artUri: cover,
              colorScheme: colorScheme,
              cacheWidth: cacheWidth,
              iconSize: iconSize,
            ),
    );
  }
  final cover = pin.cover;
  if (cover == null) return fallback;
  return PlayerArtwork(
    artUri: cover,
    colorScheme: colorScheme,
    cacheWidth: cacheWidth,
    iconSize: iconSize,
    songFile: pin.coverFile,
  );
}

/// Starts the page of [pin] early under a resting finger. An album and a
/// folder open without a collage.
Widget _homePinPress(HomePin pin, Widget child) => switch (pin.kind) {
  HomePinKind.artist => CollectionPress.artist(pin.title, child: child),
  HomePinKind.genre => CollectionPress.genre(pin.id, child: child),
  HomePinKind.playlist => CollectionPress.playlist(pin.id, child: child),
  HomePinKind.loved => CollectionPress.loved(child: child),
  HomePinKind.album || HomePinKind.folder => child,
};

/// [pin] as a row outside Home shows it: its name now and its cover, [size]
/// wide and round for an artist.
({String title, Widget cover}) homePinRow(
  BuildContext context,
  WidgetRef ref,
  HomePin pin,
  double size,
) {
  final colorScheme = Theme.of(context).colorScheme;
  final shown = _homePinShown(context, ref, pin);
  final fallback = ColoredBox(
    color: colorScheme.surfaceContainerHighest,
    child: Center(
      child: AppIcon.adaptive(
        _homePinIcon(pin.kind),
        size: size * 0.55,
        color: colorScheme.onSurfaceVariant,
      ),
    ),
  );
  return (
    title: shown.title,
    cover: ClipRRect(
      borderRadius: BorderRadius.circular(
        pin.kind == HomePinKind.artist ? size / 2 : 5,
      ),
      child: SizedBox.square(
        dimension: size,
        child: shown.cover == null && shown.coverFile == null
            ? fallback
            : _homePinArtwork(context, shown, size, fallback: fallback),
      ),
    ),
  );
}

/// The page of the pinned album, playlist, artist, genre or folder. A target
/// that is gone gives none, says so and offers to unpin.
Future<Widget?> homePinPage(BuildContext context, HomePin pin) async {
  final providers = ProviderScope.containerOf(context, listen: false);
  final l10n = context.l10n;
  final pins = providers.read(homePinsProvider.notifier);
  final exists = await providers.read(homePinTargetExistsProvider)(pin);
  if (!context.mounted) return null;
  if (!exists) {
    showAppSnackBar(
      context,
      content: Text(l10n.homePinMissing),
      action: SnackBarAction(
        label: l10n.homePinUnpin,
        onPressed: () => pins.remove(pin.key),
      ),
    );
    return null;
  }
  final Widget screen;
  switch (pin.kind) {
    case HomePinKind.album when pin.source == 'mixed':
      screen = LibraryMixScreen.album(
        album: LibraryBrowseEntry(
          source: 'mixed',
          key: pin.id,
          name: pin.title,
          artist: pin.subtitle,
          cover: pin.cover,
          samplePath: pin.coverFile ?? '',
          trackCount: 0,
        ),
      );
    case HomePinKind.album when pin.source == 'local':
      screen = LocalAlbumScreen(
        albumName: pin.title,
        artistName: pin.subtitle,
        coverPath: pin.cover,
        loadTracks: () async => [
          for (final row
              in await LibraryDatabase.instance.getQueueLocalAlbumTracksByKey(
                pin.id,
              ))
            LocalLibraryItem.fromJson(row),
        ],
      );
    case HomePinKind.album:
      screen = DownloadedAlbumScreen(
        albumName: pin.title,
        artistName: pin.subtitle,
        coverUrl: pin.cover,
        sampleFile: pin.coverFile,
      );
    case HomePinKind.playlist:
      screen = LibraryTracksFolderScreen(
        mode: LibraryTracksFolderMode.playlist,
        playlistId: pin.id,
      );
    case HomePinKind.loved:
      screen = const LibraryTracksFolderScreen(
        mode: LibraryTracksFolderMode.loved,
      );
    case HomePinKind.artist:
      screen = LibraryArtistScreen(artist: pin.title);
    case HomePinKind.genre:
      // The genre's own entry counts its songs while they load.
      final genres = await providers
          .read(libraryGenresProvider.future)
          .catchError((Object _) => const <LibraryBrowseEntry>[]);
      if (!context.mounted) return null;
      screen = LibraryMixScreen.genre(
        genre:
            genres.where((genre) => genre.key == pin.id).firstOrNull ??
            LibraryBrowseEntry(
              source: pin.source ?? '',
              key: pin.id,
              name: pin.title,
              artist: '',
              cover: pin.cover,
              samplePath: pin.coverFile ?? '',
              trackCount: 0,
            ),
      );
    case HomePinKind.folder:
      screen = LibraryDirectoryScreen(folderKey: pin.id);
  }
  return screen;
}

/// Opens [pin] as the Library does.
Future<void> _openHomePin(BuildContext tile, HomePin pin) async {
  // A lookup may outlive the tile when its shelf scrolls off screen.
  // Keep the navigation and feedback tied to the Home page.
  final context = Scaffold.of(tile).context;
  final card = takeTappedCard();
  final screen = await homePinPage(context, pin);
  if (screen == null || !context.mounted) return;
  // Albums and playlists open out of their card.
  if (pin.kind == HomePinKind.album || pin.kind == HomePinKind.playlist) {
    await pushCardPage<void>(context, (_) => screen, card: card);
  } else {
    await pushPage<void>(context, (_) => screen);
  }
}

/// A pin's menu on Home and in a tablet's sidebar: Move to front and Unpin,
/// then [more] in a group of its own. Done once the menu closes.
Future<void> showHomePinMenu(
  BuildContext context,
  WidgetRef ref,
  HomePin pin,
  Offset position, {
  List<ContextMenuAction> more = const [],
}) {
  final l10n = context.l10n;
  // Read up front: unpinning removes the tile that opened the menu.
  final pins = ref.read(homePinsProvider.notifier);
  final first = ref.read(homePinsProvider).firstOrNull == pin;
  return showContextMenu(
    context,
    position: position,
    title: pin.title,
    subject: MenuSubject(
      title: pin.title,
      art: pin.cover,
      songFile: pin.coverFile,
      round: pin.kind == HomePinKind.artist,
      icon: Icons.push_pin_outlined,
    ),
    groups: [
      [
        ContextMenuAction(
          icon: Icons.vertical_align_top,
          label: l10n.homePinMoveToFront,
          onSelected: first ? null : () => pins.moveToFront(pin.key),
        ),
        ContextMenuAction(
          icon: Icons.push_pin,
          label: l10n.homePinUnpin,
          onSelected: () => pins.remove(pin.key),
        ),
      ],
      if (more.isNotEmpty) more,
    ],
  );
}

/// A pin among the Material Home's shortcuts: the same tile, with the
/// pin's cover where a shortcut has its icon.
class _HomePinShortcutTile extends ConsumerWidget {
  const _HomePinShortcutTile({
    required this.pin,
    required this.layout,
    this.more,
  });

  final HomePin pin;
  final _HomeShortcutsLayout layout;

  /// Menu rows beyond the pin's own, read when the menu opens.
  final List<ContextMenuAction> Function()? more;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final shown = _homePinShown(context, ref, pin);
    return _homePinPress(
      pin,
      layout == _HomeShortcutsLayout.pills
          ? _pill(context, ref, shown)
          : _tile(context, ref, shown),
    );
  }

  Widget _tile(BuildContext context, WidgetRef ref, HomePin shown) {
    final colorScheme = Theme.of(context).colorScheme;
    final badge = _HomeIconBadge(
      icon: _homePinIcon(pin.kind),
      color: colorScheme.secondaryContainer,
      onColor: colorScheme.onSecondaryContainer,
    );
    final artwork = SizedBox.square(
      dimension: 40,
      child: _homePinArtwork(context, shown, 40, fallback: badge),
    );
    return _HomeShortcutTile(
      label: shown.title,
      icon: _homePinIcon(pin.kind),
      leading: shown.cover == null && shown.coverFile == null
          ? badge
          : pin.kind == HomePinKind.artist
          ? ClipOval(child: artwork)
          : ClipRRect(borderRadius: BorderRadius.circular(10), child: artwork),
      container: colorScheme.surfaceContainerHigh,
      onContainer: colorScheme.onSurface,
      badge: colorScheme.secondaryContainer,
      onBadge: colorScheme.onSecondaryContainer,
      onTap: () => _openHomePin(context, pin),
      onMenu: (position) => showHomePinMenu(
        context,
        ref,
        pin,
        position,
        more: more?.call() ?? const [],
      ),
    );
  }

  /// The pin among a Material phone's pills: its small cover, round for an
  /// artist, or its kind's plain glyph when it has none.
  Widget _pill(BuildContext context, WidgetRef ref, HomePin shown) {
    const size = _HomeShortcutPill.thumbnailSize;
    final icon = _homePinIcon(pin.kind);
    final Widget? leading;
    if (shown.cover == null && shown.coverFile == null) {
      leading = null;
    } else {
      final artwork = SizedBox.square(
        dimension: size,
        child: _homePinArtwork(
          context,
          shown,
          size,
          fallback: ColoredBox(
            color: Theme.of(context).colorScheme.surfaceContainerHighest,
            child: Center(
              child: Icon(
                context.adaptiveIcon(icon),
                size: 18,
                color: Theme.of(context).colorScheme.onSurfaceVariant,
              ),
            ),
          ),
        ),
      );
      leading = pin.kind == HomePinKind.artist
          ? ClipOval(child: artwork)
          : ClipRRect(
              borderRadius: BorderRadius.circular(context.tokens.radiusThumb),
              child: artwork,
            );
    }
    return _HomeShortcutPill(
      label: shown.title,
      icon: icon,
      leading: leading,
      onTap: () => _openHomePin(context, pin),
      onMenu: (position) => showHomePinMenu(
        context,
        ref,
        pin,
        position,
        more: more?.call() ?? const [],
      ),
    );
  }
}

/// A pin on the Mornye shelf: its cover, name and kind.
class _HomePinShelfTile extends ConsumerWidget {
  const _HomePinShelfTile({required this.pin, required this.size});

  final HomePin pin;
  final double size;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final colorScheme = Theme.of(context).colorScheme;
    final shown = _homePinShown(context, ref, pin);
    final subtitle = _homePinSubtitle(context.l10n, shown);
    final artwork = _homePinArtwork(
      context,
      shown,
      size,
      fallback: ColoredBox(
        color: colorScheme.surfaceContainerHighest,
        child: Center(
          child: AppIcon.adaptive(
            _homePinIcon(pin.kind),
            size: math.min(size * 0.3, 48),
            color: colorScheme.onSurfaceVariant,
          ),
        ),
      ),
    );
    void showMenu(Offset position) =>
        showHomePinMenu(context, ref, pin, position);
    return DesktopContextMenuRegion(
      onContextMenu: showMenu,
      child: _HomeShelfTile(
        size: size,
        title: shown.title,
        subtitle: subtitle,
        semanticLabel: subtitle.isEmpty
            ? shown.title
            : '${shown.title}, $subtitle',
        cover: pin.kind == HomePinKind.artist
            ? ClipOval(child: artwork)
            : artwork,
        onTap: () => _openHomePin(context, pin),
        onLongPress: () {
          final origin = contextMenuOriginOf(context);
          if (origin != null) showMenu(origin);
        },
      ),
    );
  }
}

/// What the person pinned: a shelf on Mornye, and pills that wrap on a wide
/// Material tablet, whose Shortcuts may sit beside the player. A Material
/// computer has [_HomePinCovers].
class _HomePinsSection extends ConsumerWidget {
  const _HomePinsSection({required this.inset});

  final double inset;

  static bool hasContent(WidgetRef ref) =>
      ref.watch(homePinsProvider.select((pins) => pins.isNotEmpty));

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final pins = ref.watch(homePinsProvider);
    if (!context.isMornye) {
      final gap = context.tokens.gapSm;
      return _HomeSection(
        title: context.l10n.homePinned,
        inset: inset,
        child: Wrap(
          spacing: gap,
          runSpacing: gap,
          children: [
            for (final pin in pins)
              _HomePinShortcutTile(
                pin: pin,
                layout: _HomeShortcutsLayout.pills,
              ),
          ],
        ),
      );
    }
    final shelfInset = inset + 8;
    return _HomeSection(
      title: context.l10n.homePinned,
      inset: inset,
      shelf: true,
      child: _HomeShelfSize(
        inset: shelfInset,
        builder: (context, coverSize) => _HomeShelf(
          inset: shelfInset,
          coverSize: coverSize,
          itemCount: pins.length,
          itemBuilder: (context, index) =>
              _HomePinShelfTile(pin: pins[index], size: coverSize),
        ),
      ),
    );
  }
}
