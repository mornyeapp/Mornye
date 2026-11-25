import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mornye/l10n/l10n.dart';
import 'package:mornye/providers/radio_provider.dart';
import 'package:mornye/utils/adaptive_layout.dart';
import 'package:mornye/widgets/error_card.dart';
import 'package:mornye/widgets/radio/radio_common.dart';
import 'package:mornye/widgets/radio/radio_station_tile.dart';
import 'package:mornye/widgets/track_card.dart';

/// The directory stations matching [query] as a sliver, a page of
/// [RadioStationQuery.limit] at a time: the next page loads as the list
/// nears its end, until a page comes back with under half the limit.
class RadioPagedStations extends ConsumerStatefulWidget {
  const RadioPagedStations({
    super.key,
    required this.query,
    this.emptyTitle,
    this.emptyMessage,
  });

  /// The first page; later pages move its offset.
  final RadioStationQuery query;

  /// Defaults to "No stations here".
  final String? emptyTitle;
  final String? emptyMessage;

  @override
  ConsumerState<RadioPagedStations> createState() => _RadioPagedStationsState();
}

class _RadioPagedStationsState extends ConsumerState<RadioPagedStations> {
  /// How many pages are asked for.
  int _pages = 1;

  @override
  void didUpdateWidget(RadioPagedStations oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.query != widget.query) _pages = 1;
  }

  RadioStationQuery _page(int index) =>
      widget.query.copyWith(offset: widget.query.offset + index * _limit);

  int get _limit => widget.query.limit;

  void _more(int asked) {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted && _pages == asked) setState(() => _pages = asked + 1);
    });
  }

  @override
  Widget build(BuildContext context) {
    final stations = <RadioStation>[];
    final ids = <String>{};
    var end = false;
    AsyncValue<List<RadioStation>>? pending;
    var pendingPage = 0;
    for (var index = 0; index < _pages; index++) {
      final page = ref.watch(radioSearchProvider(_page(index)));
      final value = page.value;
      if (value == null) {
        pending = page;
        pendingPage = index;
        break;
      }
      if (value.isEmpty) {
        end = true;
        break;
      }
      for (final station in value) {
        if (ids.add(station.id)) stations.add(station);
      }
      // The directory drops repeated streams from a page, so a page a
      // little short is not the end; one under half the limit is.
      if (value.length < _limit / 2) {
        end = true;
        break;
      }
    }
    if (pending != null && pending.hasError && !pending.isLoading) {
      void retry() => ref.invalidate(radioSearchProvider(_page(pendingPage)));
      if (stations.isEmpty) {
        return SliverFillRemaining(
          hasScrollBody: false,
          child: RadioDirectoryErrorView(error: pending.error, onRetry: retry),
        );
      }
      return SliverMainAxisGroup(
        slivers: [
          _list(stations, loadMore: false),
          SliverToBoxAdapter(
            child: Padding(
              padding: const EdgeInsets.only(top: 16),
              child: RadioDirectoryErrorView(
                error: pending.error,
                onRetry: retry,
                compact: true,
              ),
            ),
          ),
        ],
      );
    }
    if (pending != null && stations.isEmpty) {
      return radioStationSkeletonSliver(context);
    }
    if (stations.isEmpty) {
      return SliverFillRemaining(
        hasScrollBody: false,
        child: EmptyState(
          icon: Icons.radio,
          title: widget.emptyTitle ?? context.l10n.radioNoStationsHere,
          message: widget.emptyMessage,
        ),
      );
    }
    return SliverMainAxisGroup(
      slivers: [
        _list(stations, loadMore: !end && pending == null),
        if (pending != null) radioStationSkeletonSliver(context, count: 2),
      ],
    );
  }

  Widget _list(List<RadioStation> stations, {required bool loadMore}) {
    final among = List<RadioStation>.unmodifiable(stations);
    return SliverPadding(
      padding: EdgeInsets.symmetric(horizontal: wideListInset(context)),
      sliver: SliverList.builder(
        itemCount: stations.length,
        itemBuilder: (context, index) {
          if (loadMore && index >= stations.length - 8) _more(_pages);
          return TrackCardSegment.at(
            key: ValueKey(stations[index].id),
            index: index,
            count: stations.length,
            child: RadioStationTile(station: stations[index], among: among),
          );
        },
      ),
    );
  }
}
