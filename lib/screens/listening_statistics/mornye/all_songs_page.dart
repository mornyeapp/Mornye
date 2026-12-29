import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mornye/l10n/l10n.dart';
import 'package:mornye/screens/listening_statistics/listening_words.dart';
import 'package:mornye/screens/listening_statistics/mornye/listening_lists.dart';
import 'package:mornye/screens/listening_statistics/mornye/listening_look.dart';
import 'package:mornye/services/listening_statistics.dart';
import 'package:mornye/utils/nav_bar_inset.dart';
import 'package:mornye/widgets/app_sliver_header.dart';
import 'package:mornye/widgets/played_song_menu.dart';
import 'package:mornye/widgets/played_songs_actions.dart';

/// Every song of what the statistics showed, the one heard longest first.
class ListeningAllSongsPage extends ConsumerStatefulWidget {
  const ListeningAllSongsPage({
    super.key,
    required this.songs,
    required this.period,
    required this.stretch,
    required this.today,
  });

  final List<ListeningTotal> songs;

  /// The name of what they were heard in.
  final String period;
  final ListeningStretch stretch;
  final DateTime today;

  @override
  ConsumerState<ListeningAllSongsPage> createState() =>
      _ListeningAllSongsPageState();
}

class _ListeningAllSongsPageState extends ConsumerState<ListeningAllSongsPage> {
  late List<ListeningTotal> _songs = widget.songs;

  void _drop(ListeningTotal total) {
    if (!mounted) return;
    setState(() {
      _songs = [
        for (final song in _songs)
          if (song.track.key != total.track.key) song,
      ];
    });
  }

  @override
  Widget build(BuildContext context) {
    final title = context.l10n.listeningStatsTopTracks;
    final list = PlayedSongsList.watch(ref, _songs);
    final words = ListeningWords.of(context, widget.today);
    return Scaffold(
      body: LayoutBuilder(
        builder: (context, constraints) {
          final look = ListeningLook.of(context, constraints.maxWidth);
          return CustomScrollView(
            slivers: [
              AppSliverHeader.page(title: title),
              SliverPadding(
                padding: EdgeInsets.fromLTRB(
                  look.edge,
                  look.desk ? 8 : 0,
                  look.edge,
                  8,
                ),
                sliver: SliverToBoxAdapter(
                  child: Row(
                    children: [
                      Expanded(
                        child: Text(
                          widget.period,
                          style: Theme.of(context).textTheme.bodySmall
                              ?.copyWith(fontSize: look.bodySize),
                        ),
                      ),
                      ListeningSongButtons(
                        songs: list,
                        playlist: '$title · ${widget.period}',
                        size: look.buttonSize,
                      ),
                    ],
                  ),
                ),
              ),
              SliverPadding(
                padding: EdgeInsets.symmetric(horizontal: look.edge),
                sliver: SliverFixedExtentList.builder(
                  itemExtent: ListeningSongRow.heightOf(context, look),
                  itemCount: _songs.length,
                  itemBuilder: (context, index) => ListeningSongRow(
                    total: _songs[index],
                    songs: list,
                    stretch: widget.stretch,
                    look: look,
                    words: words,
                    last: index == _songs.length - 1,
                    onRemoved: () => _drop(_songs[index]),
                  ),
                ),
              ),
              const NavBarSliverSpacer(),
            ],
          );
        },
      ),
    );
  }
}
