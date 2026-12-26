import 'dart:async';

import 'package:cupertino_ui/cupertino_ui.dart' show CupertinoIcons;
import 'package:flutter/rendering.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mornye/controllers/clickable_metadata.dart';
import 'package:mornye/l10n/l10n.dart';
import 'package:mornye/providers/radio_provider.dart';
import 'package:mornye/screens/radio/radio_browse_screen.dart';
import 'package:mornye/theme/mornye_theme.dart';
import 'package:mornye/widgets/app_icon.dart';
import 'package:mornye/widgets/browse_widgets.dart';
import 'package:mornye/widgets/error_card.dart';
import 'package:mornye/widgets/expressive_pressable.dart';
import 'package:mornye/widgets/radio/media_wall.dart';
import 'package:mornye/widgets/radio/radio_common.dart';
import 'package:mornye/widgets/radio/radio_country.dart';
import 'package:mornye/widgets/radio/radio_paged_stations.dart';
import 'package:mornye/widgets/radio/radio_services.dart';
import 'package:mornye/widgets/radio/radio_station_cards.dart';
import 'package:mornye/widgets/radio/radio_station_logo.dart';
import 'package:mornye/widgets/radio/radio_station_tile.dart';

/// What the wall shows: the listener's stations, the ones played lately, or
/// the chosen country's popular ones of a genre (all of them when [genre]
/// is empty).
@immutable
class RadioWallPick {
  const RadioWallPick.popular([this.genre = '']) : list = RadioWallList.popular;
  const RadioWallPick.saved() : list = RadioWallList.saved, genre = '';
  const RadioWallPick.recent() : list = RadioWallList.recent, genre = '';

  final RadioWallList list;
  final String genre;

  @override
  bool operator ==(Object other) =>
      other is RadioWallPick && other.list == list && other.genre == genre;

  @override
  int get hashCode => Object.hash(list, genre);
}

enum RadioWallList { saved, recent, popular }

/// The Radio page on a computer: what to show in a column at the start, and
/// the stations' logos as a wall in the rest of the pane. The column holds
/// still while the wall scrolls. A narrow pane sets the column's choices as
/// a row of chips over the wall.
class RadioWall extends ConsumerStatefulWidget {
  const RadioWall({
    super.key,
    required this.header,
    required this.search,
    required this.onLeaveSearch,
  });

  /// The slivers over the wall, with the page's title and tools.
  final List<Widget> header;

  /// The typed search, whose results take the wall's place; empty without.
  final String search;

  /// Clears the search as a choice of the column is made.
  final VoidCallback onLeaveSearch;

  @override
  ConsumerState<RadioWall> createState() => _RadioWallState();
}

class _RadioWallState extends ConsumerState<RadioWall> {
  final _scroll = ScrollController();
  RadioWallPick _pick = const RadioWallPick.popular();

  @override
  void dispose() {
    _scroll.dispose();
    super.dispose();
  }

  void _choose(RadioWallPick pick) {
    widget.onLeaveSearch();
    if (pick == _pick) return;
    setState(() => _pick = pick);
    // Another list starts at its top, with the header as it stands.
    if (_scroll.hasClients) _scroll.jumpTo(0);
  }

  @override
  Widget build(BuildContext context) {
    final searching = widget.search.isNotEmpty;
    final hasRecents = ref.watch(
      radioProvider.select((state) => state.recents.isNotEmpty),
    );
    // Clearing the recents leaves nothing to stay on.
    if (_pick.list == RadioWallList.recent && !hasRecents) {
      _pick = const RadioWallPick.popular();
    }
    final genres = ref.watch(radioPopularGenresProvider);
    final choices = _choicesOf(context, genres: genres, hasRecents: hasRecents);
    final picked = searching ? null : _pick;
    MediaColumnRow row(({String label, RadioWallPick pick}) choice) =>
        MediaColumnRow(
          label: choice.label,
          selected: choice.pick == picked,
          onTap: () => _choose(choice.pick),
        );
    final own = choices.length - genres.length;
    return MediaWallPane(
      storageId: 'radio-view',
      controller: _scroll,
      header: widget.header,
      // Its rows depend on what the listener played.
      column: !ref.watch(radioProvider.select((state) => state.isLoaded))
          ? const []
          : [
              const _CountryButton(),
              const SizedBox(height: 10),
              ...choices.take(own).map(row),
              RadioGenreSwitcher(
                genres: genres,
                child: Column(
                  children: [
                    ...choices.skip(own).map(row),
                    MediaColumnRow(
                      label: context.l10n.radioMoreGenres,
                      onTap: () => pushPage<void>(
                        context,
                        (_) => const RadioGenresScreen(),
                      ),
                    ),
                  ],
                ),
              ),
            ],
      chips: (inset) => ChoiceChipRow(
        inset: inset,
        leading: Semantics(
          hint: context.l10n.radioChangeCountry,
          child: context.isMornye
              ? const _CountryButton(compact: true)
              : RadioCountryPill(
                  label: radioCountryLabel(context, ref),
                  onPressed: () => chooseRadioCountry(context, ref),
                ),
        ),
        labels: [for (final choice in choices) choice.label],
        selected: choices.indexWhere((choice) => choice.pick == picked),
        onSelected: (index) => _choose(choices[index].pick),
      ),
      content: (context, pane) => [
        SliverPadding(
          padding: pane,
          sliver: _content(context, searching: searching),
        ),
      ],
    );
  }

  Widget _content(BuildContext context, {required bool searching}) {
    final l10n = context.l10n;
    if (!searching && _pick.list != RadioWallList.popular) {
      final saved = _pick.list == RadioWallList.saved;
      final stations = ref.watch(
        radioProvider.select(
          (state) => saved ? state.favorites : state.recents,
        ),
      );
      if (stations.isEmpty) {
        return SliverFillRemaining(
          hasScrollBody: false,
          child: EmptyState(
            icon: Icons.favorite_border,
            title: l10n.radioYourStationsEmptyTitle,
            message: l10n.radioYourStationsEmptyMessage,
          ),
        );
      }
      return RadioLogoWall(
        key: ValueKey(_pick),
        stations: stations,
        inRecents: !saved,
      );
    }
    final code = ref.watch(radioPopularCountryCodeProvider);
    final query = searching
        ? RadioStationQuery(name: widget.search)
        : _pick.genre.isEmpty
        ? radioPopularQuery(code)
        : RadioStationQuery(countryCode: code, tag: _pick.genre);
    final lead = !searching && _pick.genre.isEmpty;
    return RadioPagedStations(
      key: ValueKey(query),
      query: query,
      emptyTitle: searching ? l10n.radioNoResults : null,
      emptyMessage: searching ? l10n.radioNoResultsMessage : null,
      loadingBuilder: (_) => const MediaWallSkeleton(),
      builder: (context, stations, onReached) => RadioLogoWall(
        stations: stations,
        followsPlayer: lead,
        onReached: onReached,
      ),
    );
  }
}

/// The stations as a wall of logos, the first one twice as large. When it
/// [followsPlayer], that one is the station on air, else the one played
/// last.
class RadioLogoWall extends ConsumerStatefulWidget {
  const RadioLogoWall({
    super.key,
    required this.stations,
    this.followsPlayer = false,
    this.inRecents = false,
    this.onReached,
  });

  final List<RadioStation> stations;
  final bool followsPlayer;
  final bool inRecents;

  /// Told the index of each tile as it is built.
  final ValueChanged<int>? onReached;

  @override
  ConsumerState<RadioLogoWall> createState() => _RadioLogoWallState();
}

class _RadioLogoWallState extends ConsumerState<RadioLogoWall> {
  List<RadioStation> _order = const [];

  @override
  Widget build(BuildContext context) {
    final lead = widget.followsPlayer
        ? ref.watch(radioLeadStationProvider)
        : null;
    final order = _order = mediaWallOrder(
      widget.stations,
      lead,
      idOf: (station) => station.id,
      before: _order,
    );
    final inRecents = widget.inRecents;
    return SliverMediaWall(
      key: ValueKey(inRecents),
      items: order,
      // Stations are equal by id; an edited one is another object.
      isSame: identical,
      onReached: widget.onReached,
      tile: (station, place) => _WallTile(
        // The large tile keeps its place as its station changes.
        key: place.lead
            ? const ValueKey('radio-wall-lead')
            : ValueKey(station.id),
        station: station,
        among: () => _order,
        large: place.large,
        inRecents: inRecents,
      ),
    );
  }
}

/// One logo of the wall. The pointer or the keyboard over it shows its
/// name, where it is from, and Play and the heart; a click tunes in.
class _WallTile extends ConsumerWidget {
  const _WallTile({
    super.key,
    required this.station,
    required this.among,
    required this.large,
    required this.inRecents,
  });

  final RadioStation station;

  /// The wall's stations now, which Next and Previous go through.
  final ValueGetter<List<RadioStation>> among;
  final bool large;
  final bool inRecents;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = context.l10n;
    final playback = ref.watch(radioStationPlaybackProvider(station.id));
    final current = playback.isCurrent;
    final favorite = ref.watch(
      radioProvider.select((state) => state.isFavorite(station.id)),
    );
    final heart = favorite ? l10n.radioRemoveFavorite : l10n.radioAddFavorite;
    void toggle() => toggleRadioFavorite(context, ref, station);
    void play() => playOrToggleRadioStation(
      context,
      ref,
      station,
      among: among(),
      current: current,
    );
    void menu(Offset position) => unawaited(
      showRadioStationMenu(
        context,
        ref,
        station,
        position: position,
        inRecents: inRecents,
      ),
    );
    return Semantics(
      button: true,
      selected: current,
      label: '${station.name}, ${radioStationDetails(context, station)}',
      onTap: play,
      customSemanticsActions: {CustomSemanticsAction(label: heart): toggle},
      excludeSemantics: true,
      child: RadioStationMenuRegion(
        menu: menu,
        child: MediaWallTile(
          large: large,
          onTap: play,
          onMenu: menu,
          artwork: LayoutBuilder(
            key: ValueKey(station.id),
            builder: (context, square) => RadioStationArtwork(
              station: station,
              size: square.maxWidth,
              borderRadius: mediaWallRadius(context, large: large),
            ),
          ),
          mark: large
              ? MediaLeadPill(
                  label: station.name,
                  current: current,
                  playing: playback.isPlaying,
                )
              : current
              ? RadioOnAirMark(playing: playback.isPlaying)
              : null,
          detail: (context) => MediaWallDetail(
            title: station.name,
            line: radioStationDetails(context, station),
            large: large,
            lines: large ? 2 : 1,
            controls: [
              MediaPlayMark(
                playing: current && playback.isPlaying,
                loading: current && playback.isLoading,
              ),
              const Spacer(),
              IconButton(
                tooltip: heart,
                constraints: BoxConstraints.tight(
                  Size.square(MediaPlayMark.sizeOf(context)),
                ),
                padding: EdgeInsets.zero,
                style: const ButtonStyle(
                  tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                ),
                icon: AppIcon.adaptive(
                  favorite ? Icons.favorite : Icons.favorite_border,
                  size: 20,
                  color: Colors.white,
                ),
                onPressed: toggle,
              ),
            ],
          ),
        ),
      ),
    );
  }
}

List<({String label, RadioWallPick pick})> _choicesOf(
  BuildContext context, {
  required List<String> genres,
  required bool hasRecents,
}) {
  final l10n = context.l10n;
  return [
    (label: l10n.radioYourStations, pick: const RadioWallPick.saved()),
    if (hasRecents)
      (label: l10n.radioRecentlyPlayed, pick: const RadioWallPick.recent()),
    (label: l10n.historyFilterAll, pick: const RadioWallPick.popular()),
    for (final genre in genres)
      (label: radioTagLabel(genre), pick: RadioWallPick.popular(genre)),
  ];
}

/// The country the popular stations are from. It opens the picker.
class _CountryButton extends ConsumerWidget {
  const _CountryButton({this.compact = false});

  /// As wide as its label, before a row of chips.
  final bool compact;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final mornye = context.isMornye;
    void choose() => unawaited(chooseRadioCountry(context, ref));
    final label = Text(
      radioCountryLabel(context, ref),
      maxLines: 1,
      overflow: TextOverflow.ellipsis,
      style: theme.textTheme.labelLarge?.copyWith(
        fontSize: mornye ? 13 : 14,
        fontWeight: FontWeight.w500,
        color: colors.onSurface,
      ),
    );
    final content = Padding(
      padding: EdgeInsetsDirectional.only(
        start: mornye ? 10 : 16,
        end: mornye ? 9 : 12,
      ),
      child: ConstrainedBox(
        constraints: BoxConstraints(minHeight: mornye ? 30 : 44),
        child: Row(
          mainAxisSize: compact ? MainAxisSize.min : MainAxisSize.max,
          children: [
            if (compact) Flexible(child: label) else Expanded(child: label),
            const SizedBox(width: 8),
            if (mornye)
              Icon(
                CupertinoIcons.chevron_up_chevron_down,
                size: 11,
                color: colors.onSurfaceVariant,
              )
            else
              AppIcon.adaptive(
                Icons.expand_more,
                size: 20,
                color: colors.onSurfaceVariant,
              ),
          ],
        ),
      ),
    );
    return Semantics(
      button: true,
      hint: context.l10n.radioChangeCountry,
      child: mornye
          ? MornyeRowSurface(
              fill: MornyeTheme.controlFill(context),
              onTap: choose,
              child: content,
            )
          : ExpressivePressable(
              color: colors.surfaceContainerLow,
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(16),
              ),
              onTap: choose,
              child: content,
            ),
    );
  }
}
