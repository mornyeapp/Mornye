import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mornye/l10n/l10n.dart';
import 'package:mornye/models/unified_library_item.dart';
import 'package:mornye/providers/playback_provider.dart';
import 'package:mornye/providers/played_songs_provider.dart';
import 'package:mornye/services/listening_statistics.dart';
import 'package:mornye/services/playable_media.dart';
import 'package:mornye/theme/mornye_theme.dart';
import 'package:mornye/widgets/app_action_button.dart';
import 'package:mornye/widgets/desktop/desktop_page_controls.dart';
import 'package:mornye/widgets/playlist_picker_sheet.dart';

/// What a list of the listening record can do with [shown]: play it from a
/// song on, or save it as a playlist. Songs no longer in the Library are
/// left out.
class PlayedSongsList {
  PlayedSongsList.watch(WidgetRef ref, this.shown)
    : _ref = ref,
      _found = ref.watch(shownSongsInLibraryProvider(ShownSongs(shown)));

  PlayedSongsList._(this._ref, this.shown, List<PlayedSong> found)
    : _found = AsyncData(found);

  /// The list for a menu, which looks its songs up only once it is asked.
  static Future<PlayedSongsList> find(
    WidgetRef ref,
    List<ListeningTotal> shown,
  ) async {
    final provider = shownSongsInLibraryProvider(ShownSongs(shown));
    // Without a listener the provider would go before it has answered.
    final kept = ref.listenManual(provider, (_, _) {});
    try {
      return PlayedSongsList._(ref, shown, await ref.read(provider.future));
    } finally {
      kept.close();
    }
  }

  final WidgetRef _ref;
  final List<ListeningTotal> shown;
  final AsyncValue<List<PlayedSong>> _found;

  List<PlayedSong> get _songs => _found.value ?? const [];

  /// False only once it is known that none of the songs can play, so the
  /// buttons do not push the list down when the answer comes.
  bool get offered => shown.isNotEmpty && (_found.isLoading || ready);

  bool get ready => _songs.isNotEmpty;

  /// Plays the list from [track], or null when it is not in the Library.
  Future<void> Function()? playFrom(ListeningTrack track) {
    final index = _songs.indexWhere((song) => song.track.key == track.key);
    return index < 0 ? null : () => _play(index);
  }

  /// The Library entry of [track], or null.
  UnifiedLibraryItem? itemOf(ListeningTrack track) =>
      _songs.where((song) => song.track.key == track.key).firstOrNull?.item;

  Future<void> playAll() => _play(0);

  Future<void> _play(int index) {
    final songs = _songs;
    return _ref
        .read(playbackProvider.notifier)
        .playMappedQueue(
          songs,
          (song) => playableFromLibrary(song.item!),
          startIndex: index,
          externalPath: songs[index].item!.filePath,
        );
  }

  Future<void> save(BuildContext context, String name) =>
      showAddTracksToPlaylistSheet(context, _ref, [
        for (final song in _songs) song.item!.toTrack(),
      ], playlistNamePrefill: name);
}

/// Play and Save as playlist for [songs], under the list's heading.
class PlayedSongsButtons extends StatelessWidget {
  const PlayedSongsButtons({
    super.key,
    required this.songs,
    required this.playlistName,
  });

  final PlayedSongsList songs;
  final String playlistName;

  @override
  Widget build(BuildContext context) => Wrap(
    spacing: 8,
    runSpacing: 8,
    children: [
      AppActionButton(
        tonal: true,
        outlined: context.isMornye,
        onPressed: songs.ready ? songs.playAll : null,
        icon: const Icon(Icons.play_arrow),
        label: Text(context.l10n.tooltipPlay),
      ),
      AppActionButton(
        tonal: true,
        outlined: context.isMornye,
        onPressed: songs.ready ? () => songs.save(context, playlistName) : null,
        icon: const Icon(Icons.playlist_add),
        label: Text(context.l10n.homeMixSaveAsPlaylist),
      ),
    ],
  );
}

/// The same two at the end of a Mornye computer's section heading.
class DesktopPlayedSongsActions extends StatelessWidget {
  const DesktopPlayedSongsActions({
    super.key,
    required this.songs,
    required this.playlistName,
  });

  final PlayedSongsList songs;
  final String playlistName;

  @override
  Widget build(BuildContext context) => Row(
    mainAxisSize: MainAxisSize.min,
    children: [
      DesktopTextAction(
        label: context.l10n.tooltipPlay,
        onPressed: songs.ready ? songs.playAll : null,
      ),
      const SizedBox(width: 16),
      DesktopTextAction(
        label: context.l10n.homeMixSaveAsPlaylist,
        onPressed: songs.ready ? () => songs.save(context, playlistName) : null,
      ),
    ],
  );
}
