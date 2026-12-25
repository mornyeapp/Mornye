import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mornye/controllers/clickable_metadata.dart';
import 'package:mornye/l10n/l10n.dart';
import 'package:mornye/providers/settings_provider.dart';
import 'package:mornye/screens/library_mix_screen.dart';
import 'package:mornye/screens/mornye_library_screen.dart';
import 'package:mornye/theme/app_motion.dart';
import 'package:mornye/theme/mornye_theme.dart';
import 'package:mornye/utils/adaptive_layout.dart';
import 'package:mornye/utils/desktop_platform.dart';
import 'package:mornye/widgets/desktop/context_menu.dart';
import 'package:mornye/widgets/expressive_button.dart';
import 'package:mornye/widgets/expressive_pressable.dart' show PhonePressGive;
import 'package:mornye/widgets/library_view_toggle.dart';
import 'package:mornye/widgets/settings_group.dart'
    show materialPhoneLayout, materialRefreshedLayout;

/// A Library artist: their albums, or every song of theirs, whichever view
/// was chosen last on an artist. A Material phone has the albums and the
/// songs on one page.
class LibraryArtistScreen extends ConsumerWidget {
  const LibraryArtistScreen({
    super.key,
    required this.artist,
    this.embedded = false,
    this.toolbarSearch,
  });

  final String artist;

  /// Shown beside the desktop artist list rather than as its own page.
  final bool embedded;

  /// The artist list's search field, at the end of an [embedded] page's
  /// toolbar.
  final Widget? toolbarSearch;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    // A Material phone shows both on one page.
    if (materialPhoneLayout(context)) {
      return LibraryMixScreen.artist(artist: artist);
    }
    final songs = ref.watch(
      settingsProvider.select((s) => s.libraryArtistShowsSongs),
    );
    final toolbar = _ArtistToolbar(artist: artist, songs: songs);
    final motion = AppMotion.effects(
      context,
      const AppMotionSpec(Duration(milliseconds: 200), Curves.easeOut),
    );
    // Beside the Mornye desktop artist list, the albums view lists each
    // album with its songs; the switch and the link move to its More menu.
    final albumSections = embedded && isDesktopPlatform && context.isMornye;
    final l10n = context.l10n;
    return AnimatedSwitcher(
      duration: motion.duration,
      switchInCurve: motion.curve,
      switchOutCurve: motion.leaving,
      child: songs
          ? LibraryMixScreen.artist(
              key: const ValueKey('library-artist-songs'),
              artist: artist,
              toolbar: toolbar,
            )
          : albumSections
          ? LibraryMixScreen.artist(
              key: const ValueKey('library-artist-albums'),
              artist: artist,
              albumSections: true,
              toolbarSearch: toolbarSearch,
              artistActions: [
                ContextMenuAction(
                  icon: Icons.album_outlined,
                  label: l10n.searchAlbums,
                  checked: true,
                  onSelected: () {},
                ),
                ContextMenuAction(
                  icon: Icons.music_note_outlined,
                  label: l10n.searchSongs,
                  onSelected: () => ref
                      .read(settingsProvider.notifier)
                      .setLibraryArtistShowsSongs(true),
                ),
                ContextMenuAction(
                  icon: Icons.person_outline,
                  label: l10n.libraryArtistPage,
                  // This page is the offline fallback: it never opens itself.
                  onSelected: () => navigateToArtist(
                    context,
                    artistName: artist,
                    libraryFallback: false,
                  ),
                ),
              ],
            )
          : Scaffold(
              key: const ValueKey('library-artist-albums'),
              body: MornyeLibraryScreen(
                page: MornyeLibraryPage.albums,
                artist: artist,
                toolbar: toolbar,
                embedded: embedded,
                toolbarSearch: toolbarSearch,
                onOpenSection: (_) {},
              ),
            ),
    );
  }
}

/// One view of a Material phone's Albums | Songs switch: the selected
/// container while chosen, a quiet pill otherwise.
class _ViewPill extends StatelessWidget {
  const _ViewPill({
    required this.label,
    required this.selected,
    required this.onPressed,
  });

  final String label;
  final bool selected;
  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Semantics(
      selected: selected,
      inMutuallyExclusiveGroup: true,
      // The pill gives under the finger, as the Library's chips do.
      child: PhonePressGive(
        enabled: !selected,
        child: TextButton(
          onPressed: selected ? () {} : onPressed,
          style: TextButton.styleFrom(
            backgroundColor: selected
                ? scheme.secondaryContainer
                : scheme.surfaceContainerLow,
            foregroundColor: selected
                ? scheme.onSecondaryContainer
                : scheme.onSurface,
            shape: const StadiumBorder(),
            minimumSize: const Size(64, 40),
            padding: const EdgeInsets.symmetric(horizontal: 18),
            tapTargetSize: MaterialTapTargetSize.padded,
            textStyle: Theme.of(
              context,
            ).textTheme.labelLarge?.copyWith(fontWeight: FontWeight.w600),
          ),
          child: Text(label),
        ),
      ),
    );
  }
}

/// The Albums | Songs switch of a Library artist, with the link to the
/// artist's page.
class _ArtistToolbar extends ConsumerWidget {
  const _ArtistToolbar({required this.artist, required this.songs});

  final String artist;
  final bool songs;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = context.l10n;
    final inset = 16 + wideListInset(context);
    final labels = [l10n.searchAlbums, l10n.searchSongs];
    void choose(int index) => ref
        .read(settingsProvider.notifier)
        .setLibraryArtistShowsSongs(index == 1);
    // Material's toggle is pills, which carry 4dp of their gap at the start.
    final pills = materialRefreshedLayout(context) && isDesktopPlatform;
    return Padding(
      padding: EdgeInsets.fromLTRB(pills ? inset - 4 : inset, 8, inset, 8),
      child: Row(
        children: [
          // A Material phone switches with the page's pills.
          if (!context.isMornye && !isDesktopPlatform)
            Row(
              spacing: 8,
              children: [
                for (final (index, label) in labels.indexed)
                  _ViewPill(
                    label: label,
                    selected: (songs ? 1 : 0) == index,
                    onPressed: () => choose(index),
                  ),
              ],
            )
          else
            LibraryViewToggle(
              labels: labels,
              selected: songs ? 1 : 0,
              onChanged: choose,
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
