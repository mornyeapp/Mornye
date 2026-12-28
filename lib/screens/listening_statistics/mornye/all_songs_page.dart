import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mornye/l10n/l10n.dart';
import 'package:mornye/screens/listening_statistics/listening_words.dart';
import 'package:mornye/screens/listening_statistics/mornye/listening_lists.dart';
import 'package:mornye/screens/listening_statistics/mornye/listening_look.dart';
import 'package:mornye/services/listening_statistics.dart';
import 'package:mornye/utils/nav_bar_inset.dart';
import 'package:mornye/widgets/app_sliver_header.dart';
import 'package:mornye/widgets/played_songs_actions.dart';

/// Every song of what the statistics showed, the one heard longest first.
class ListeningAllSongsPage extends ConsumerWidget {
  const ListeningAllSongsPage({
    super.key,
    required this.songs,
    required this.period,
    required this.today,
  });

  final List<ListeningTotal> songs;

  /// The name of what they were heard in.
  final String period;
  final DateTime today;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final title = context.l10n.listeningStatsTopTracks;
    final list = PlayedSongsList.watch(ref, songs);
    final words = ListeningWords.of(context, today);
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
                          period,
                          style: Theme.of(context).textTheme.bodySmall
                              ?.copyWith(fontSize: look.bodySize),
                        ),
                      ),
                      ListeningSongButtons(
                        songs: list,
                        playlist: '$title · $period',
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
                  itemCount: songs.length,
                  itemBuilder: (context, index) => ListeningSongRow(
                    total: songs[index],
                    look: look,
                    words: words,
                    last: index == songs.length - 1,
                    onTap: list.playFrom(songs[index].track),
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
