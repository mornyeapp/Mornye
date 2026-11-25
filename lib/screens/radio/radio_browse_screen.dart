import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mornye/controllers/clickable_metadata.dart';
import 'package:mornye/l10n/l10n.dart';
import 'package:mornye/providers/radio_provider.dart';
import 'package:mornye/screens/radio/radio_station_list_screen.dart';
import 'package:mornye/theme/app_tokens.dart';
import 'package:mornye/utils/adaptive_layout.dart';
import 'package:mornye/utils/nav_bar_inset.dart';
import 'package:mornye/widgets/app_icon.dart';
import 'package:mornye/widgets/app_search_field.dart';
import 'package:mornye/widgets/app_sliver_header.dart';
import 'package:mornye/widgets/error_card.dart';
import 'package:mornye/widgets/radio/radio_common.dart';
import 'package:mornye/widgets/track_card.dart';

/// The station genres, most used first; each opens its stations.
class RadioGenresScreen extends ConsumerWidget {
  const RadioGenresScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = context.l10n;
    final tags = ref.watch(radioTagsProvider);
    return _RadioBrowsePage(
      title: l10n.radioGenres,
      filterHint: l10n.radioSearchGenres,
      icon: Icons.sell_outlined,
      entries: tags.whenData(
        (list) => [
          for (final tag in list)
            (
              key: tag.name,
              label: radioTagLabel(tag.name),
              count: tag.stationCount,
            ),
        ],
      ),
      onRetry: () => ref.invalidate(radioTagsProvider),
      onOpen: (entry) => pushPage<void>(
        context,
        (_) => RadioStationListScreen(
          title: entry.label,
          query: RadioStationQuery(tag: entry.key),
        ),
      ),
    );
  }
}

/// Every country with stations, largest first; each opens its stations.
class RadioCountriesScreen extends ConsumerWidget {
  const RadioCountriesScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = context.l10n;
    final countries = ref.watch(radioCountriesProvider);
    return _RadioBrowsePage(
      title: l10n.radioCountries,
      filterHint: l10n.radioSearchCountries,
      icon: Icons.public,
      entries: countries.whenData(
        (list) => [
          for (final country in list)
            (
              key: country.code,
              label: country.name,
              count: country.stationCount,
            ),
        ],
      ),
      onRetry: () => ref.invalidate(radioCountriesProvider),
      onOpen: (entry) => pushPage<void>(
        context,
        (_) => RadioStationListScreen(
          title: entry.label,
          query: RadioStationQuery(countryCode: entry.key),
        ),
      ),
    );
  }
}

typedef _BrowseEntry = ({String key, String label, int count});

/// A filterable list of genres or countries.
class _RadioBrowsePage extends StatefulWidget {
  const _RadioBrowsePage({
    required this.title,
    required this.filterHint,
    required this.icon,
    required this.entries,
    required this.onRetry,
    required this.onOpen,
  });

  final String title;
  final String filterHint;
  final IconData icon;
  final AsyncValue<List<_BrowseEntry>> entries;
  final VoidCallback onRetry;
  final ValueChanged<_BrowseEntry> onOpen;

  @override
  State<_RadioBrowsePage> createState() => _RadioBrowsePageState();
}

class _RadioBrowsePageState extends State<_RadioBrowsePage> {
  final _filter = TextEditingController();

  @override
  void dispose() {
    _filter.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final tokens = context.tokens;
    final entries = widget.entries;
    final query = _filter.text.trim().toLowerCase();
    final shown = [
      for (final entry in entries.value ?? const <_BrowseEntry>[])
        if (query.isEmpty || entry.label.toLowerCase().contains(query)) entry,
    ];
    final Widget body;
    if (entries.hasValue) {
      body = shown.isEmpty
          ? SliverFillRemaining(
              hasScrollBody: false,
              child: EmptyState(icon: widget.icon, title: l10n.radioNoResults),
            )
          : SliverPadding(
              padding: EdgeInsets.symmetric(horizontal: wideListInset(context)),
              sliver: SliverList.builder(
                itemCount: shown.length,
                itemBuilder: (context, index) => TrackCardSegment.at(
                  key: ValueKey(shown[index].key),
                  index: index,
                  count: shown.length,
                  child: _row(context, shown[index]),
                ),
              ),
            );
    } else if (entries.hasError) {
      body = SliverFillRemaining(
        hasScrollBody: false,
        child: RadioDirectoryErrorView(
          error: entries.error,
          title: l10n.radioListLoadFailed,
          onRetry: widget.onRetry,
        ),
      );
    } else {
      body = radioStationSkeletonSliver(context, count: 10);
    }
    return Scaffold(
      body: CustomScrollView(
        slivers: [
          AppSliverHeader.page(title: widget.title),
          SliverPadding(
            padding: EdgeInsets.symmetric(horizontal: wideListInset(context)),
            sliver: SliverToBoxAdapter(
              child: Padding(
                padding: EdgeInsets.all(tokens.gapLg),
                child: AppSearchField(
                  controller: _filter,
                  hintText: widget.filterHint,
                  clearTooltip: l10n.dialogClear,
                  samplesBackdrop: false,
                  onChanged: (_) => setState(() {}),
                  onClear: () => setState(_filter.clear),
                ),
              ),
            ),
          ),
          body,
          const NavBarSliverSpacer(),
        ],
      ),
    );
  }

  Widget _row(BuildContext context, _BrowseEntry entry) {
    final tokens = context.tokens;
    final colors = Theme.of(context).colorScheme;
    return TrackCard(
      style: collectionTrackCardStyle(context),
      leading: ClipRRect(
        borderRadius: tokens.borderRadiusThumb,
        child: SizedBox.square(
          dimension: tokens.coverList,
          child: ColoredBox(
            color: colors.surfaceContainerHighest,
            child: Center(
              child: AppIcon.adaptive(
                widget.icon,
                size: tokens.coverList * 0.45,
                color: colors.onSurfaceVariant,
              ),
            ),
          ),
        ),
      ),
      title: entry.label,
      subtitle: Text(
        context.l10n.radioStationCount(entry.count),
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
      ),
      trailing: const AppIcon.adaptive(Icons.chevron_right),
      onTap: () => widget.onOpen(entry),
    );
  }
}
