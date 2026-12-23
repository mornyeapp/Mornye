import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mornye/l10n/l10n.dart';
import 'package:mornye/providers/radio_provider.dart';
import 'package:mornye/widgets/error_card.dart';
import 'package:mornye/widgets/loaded_sliver_fade_in.dart';
import 'package:mornye/widgets/radio/radio_common.dart';
import 'package:mornye/widgets/radio/radio_station_tile.dart';
import 'package:mornye/widgets/settings_group.dart'
    show materialRefreshedLayout;

/// The directory stations matching [query] as a sliver, a page of
/// [RadioStationQuery.limit] at a time: the next page loads as the list
/// nears its end, until a page comes back with under half the limit.
class RadioPagedStations extends ConsumerStatefulWidget {
  const RadioPagedStations({
    super.key,
    required this.query,
    this.emptyTitle,
    this.emptyMessage,
    this.builder,
    this.loadingBuilder,
  });

  /// The first page; later pages move its offset.
  final RadioStationQuery query;

  /// Defaults to "No stations here".
  final String? emptyTitle;
  final String? emptyMessage;

  /// Draws the stations another way than as rows. It reports each index it
  /// builds, so the next page can load.
  final Widget Function(
    BuildContext context,
    List<RadioStation> stations,
    ValueChanged<int> onReached,
  )?
  builder;

  /// The placeholder of the first page, for a [builder].
  final WidgetBuilder? loadingBuilder;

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
    if (!materialRefreshedLayout(context)) return _content(context);
    // Material fades the first page in over its skeleton, as pages do.
    final first = ref.watch(radioSearchProvider(_page(0)));
    return LoadedSliverFadeIn(
      loading: !first.hasValue && !(first.hasError && !first.isLoading),
      sliver: _content(context),
    );
  }

  Widget _content(BuildContext context) {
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
      return widget.loadingBuilder?.call(context) ??
          radioStationSkeletonSliver(context, across: true);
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
        if (pending != null && widget.builder == null)
          radioStationSkeletonSliver(context, count: 2, across: true),
      ],
    );
  }

  /// The stations, two to a row on a wide pane.
  Widget _list(List<RadioStation> stations, {required bool loadMore}) {
    final among = List<RadioStation>.unmodifiable(stations);
    void reached(int index) {
      if (loadMore && index >= stations.length - 8) _more(_pages);
    }

    final builder = widget.builder;
    if (builder != null) return builder(context, among, reached);
    return MediaRowColumns(
      inset: radioPageInset(context),
      count: stations.length,
      across: true,
      itemKey: (index) => ValueKey(stations[index].id),
      itemBuilder: (context, index) {
        reached(index);
        return RadioStationTile(station: stations[index], among: among);
      },
    );
  }
}
