import 'package:material_ui/material_ui.dart';
import 'package:mornye/l10n/l10n.dart';
import 'package:mornye/models/extension.dart';
import 'package:mornye/providers/repo_provider.dart';

/// What an extension can bring to the app, in the order of the tabs.
enum ExtensionAbility {
  songs(Icons.download, 0, {
    'download',
    'downloads',
    'downloader',
    'lossless',
    'search',
    'streaming',
    'flac',
    'aac',
  }),
  lyrics(Icons.lyrics, 62, {'lyrics', 'karaoke'}),
  fresh(Icons.trending_up, -78, {
    'homefeed',
    'home-feed',
    'charts',
    'discover',
    'new-releases',
  }),
  names(Icons.sell_outlined, 118, {'metadata', 'covers', 'artwork', 'tagging'}),
  lists(Icons.queue_music, -128, {'playlist', 'playlists'});

  const ExtensionAbility(this.icon, this.hueTurn, this._tags);

  final IconData icon;

  /// How far its picture turns the hue of the theme, in degrees.
  final double hueTurn;

  final Set<String> _tags;

  static const _downloads = {'download', 'downloads', 'downloader', 'lossless'};

  /// What a repository's tags promise.
  static List<ExtensionAbility> offeredBy(RepoExtension offer) {
    final tags = {
      offer.category.trim().toLowerCase(),
      for (final tag in offer.tags) tag.trim().toLowerCase(),
    };
    return [
      for (final ability in values)
        if (ability._tags.any(tags.contains)) ability,
    ];
  }

  /// What the installed [copy] does. Playlists have no capability of their
  /// own, so [offer] tells about them.
  static List<ExtensionAbility> installedIn(
    Extension copy,
    RepoExtension? offer,
  ) {
    final offered = offer == null
        ? const <ExtensionAbility>[]
        : offeredBy(offer);
    final found = [
      if (copy.hasDownloadProvider || copy.hasCustomSearch) songs,
      if (copy.hasLyricsProvider) lyrics,
      if (copy.hasHomeFeed) fresh,
      if (copy.hasMetadataProvider) names,
      if (offered.contains(lists)) lists,
    ];
    return found.isEmpty ? offered : found;
  }

  /// Whether [offer] or its installed [copy] also saves the songs it finds.
  static bool downloads(RepoExtension? offer, Extension? copy) =>
      copy?.hasDownloadProvider ??
      offer != null &&
          (offer.category == RepoCategory.download ||
              offer.tags.any((tag) => _downloads.contains(tag.toLowerCase())));

  String title(AppLocalizations l10n) => switch (this) {
    songs => l10n.shelfTabSongs,
    lyrics => l10n.shelfTabLyrics,
    fresh => l10n.shelfTabNewMusic,
    names => l10n.shelfTabCovers,
    lists => l10n.shelfTabPlaylists,
  };

  /// The line under its picture.
  String caption(AppLocalizations l10n) => switch (this) {
    songs => l10n.shelfSongsLine,
    lyrics => l10n.shelfLyricsLine,
    fresh => l10n.shelfNewMusicLine,
    names => l10n.shelfCoversLine,
    lists => l10n.shelfPlaylistsLine,
  };

  /// The same line while nothing installed brings it.
  String missing(AppLocalizations l10n) => switch (this) {
    songs => l10n.shelfSongsMissing,
    lyrics => l10n.shelfLyricsMissing,
    fresh => l10n.shelfNewMusicMissing,
    names => l10n.shelfCoversMissing,
    lists => l10n.shelfPlaylistsMissing,
  };

  /// What one extension does with it, on that extension's own page.
  String brought(AppLocalizations l10n, {bool downloads = true}) =>
      switch (this) {
        songs => downloads ? l10n.shelfBringsDownloads : l10n.shelfBringsSongs,
        lyrics => l10n.shelfBringsLyrics,
        fresh => l10n.shelfBringsNewMusic,
        names => l10n.shelfBringsCovers,
        lists => l10n.shelfBringsPlaylists,
      };
}
