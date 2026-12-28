import 'package:material_ui/material_ui.dart';
import 'package:mornye/controllers/clickable_metadata.dart';
import 'package:mornye/l10n/l10n.dart';
import 'package:mornye/screens/library_mix_screen.dart';
import 'package:mornye/screens/mornye_library_artist_page.dart';
import 'package:mornye/screens/mornye_library_screen.dart';
import 'package:mornye/theme/app_motion.dart';
import 'package:mornye/utils/adaptive_layout.dart';
import 'package:mornye/utils/android_tv.dart';
import 'package:mornye/widgets/expressive_button.dart';
import 'package:mornye/widgets/library_view_toggle.dart';
import 'package:mornye/widgets/settings_group.dart'
    show materialRefreshedLayout;

/// A Library artist: one page of their albums and songs in each style, and
/// on a television a switch between the two.
class LibraryArtistScreen extends StatelessWidget {
  const LibraryArtistScreen({super.key, required this.artist});

  final String artist;

  @override
  Widget build(BuildContext context) => materialRefreshedLayout(context)
      ? LibraryMixScreen.artist(artist: artist)
      : isAndroidTv
      ? _TvArtistScreen(artist: artist)
      : MornyeLibraryArtistPage(artist: artist);
}

class _TvArtistScreen extends StatefulWidget {
  const _TvArtistScreen({required this.artist});

  final String artist;

  @override
  State<_TvArtistScreen> createState() => _TvArtistScreenState();
}

class _TvArtistScreenState extends State<_TvArtistScreen> {
  bool _songs = false;

  @override
  Widget build(BuildContext context) {
    final artist = widget.artist;
    final toolbar = _ArtistToolbar(
      artist: artist,
      songs: _songs,
      onChanged: (songs) => setState(() => _songs = songs),
    );
    final motion = AppMotion.effects(
      context,
      const AppMotionSpec(Duration(milliseconds: 200), Curves.easeOut),
    );
    return AnimatedSwitcher(
      duration: motion.duration,
      switchInCurve: motion.curve,
      switchOutCurve: motion.leaving,
      child: _songs
          ? LibraryMixScreen.artist(
              key: const ValueKey('library-artist-songs'),
              artist: artist,
              toolbar: toolbar,
            )
          : Scaffold(
              key: const ValueKey('library-artist-albums'),
              body: MornyeLibraryScreen(
                page: MornyeLibraryPage.albums,
                artist: artist,
                toolbar: toolbar,
                onOpenSection: (_) {},
              ),
            ),
    );
  }
}

/// The Albums | Songs switch of an artist on a television, with the link to
/// the artist's page.
class _ArtistToolbar extends StatelessWidget {
  const _ArtistToolbar({
    required this.artist,
    required this.songs,
    required this.onChanged,
  });

  final String artist;
  final bool songs;
  final ValueChanged<bool> onChanged;

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final inset = 16 + wideListInset(context);
    return Padding(
      padding: EdgeInsets.fromLTRB(inset, 8, inset, 8),
      child: Row(
        children: [
          LibraryViewToggle(
            labels: [l10n.searchAlbums, l10n.searchSongs],
            selected: songs ? 1 : 0,
            onChanged: (index) => onChanged(index == 1),
          ),
          Expanded(
            child: Align(
              alignment: AlignmentDirectional.centerEnd,
              child: ExpressiveButton(
                text: true,
                // This page is the offline fallback: it never opens itself.
                onPressed: () => navigateToArtist(
                  context,
                  artistName: artist,
                  libraryFallback: false,
                ),
                child: Text(
                  l10n.libraryArtistPage,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}
