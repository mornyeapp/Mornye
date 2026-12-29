import 'package:cupertino_ui/cupertino_ui.dart' show CupertinoIcons;
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mornye/l10n/l10n.dart';
import 'package:mornye/providers/music_player_provider.dart';
import 'package:mornye/providers/radio_provider.dart';
import 'package:mornye/services/radio/radio_genres.dart';
import 'package:mornye/theme/mornye_theme.dart';
import 'package:mornye/utils/desktop_platform.dart';
import 'package:mornye/utils/logger.dart';
import 'package:mornye/widgets/app_icon.dart';
import 'package:mornye/widgets/app_icon_button.dart';
import 'package:mornye/widgets/app_snack_bar.dart';
import 'package:mornye/widgets/desktop/context_menu.dart';
import 'package:mornye/widgets/desktop/desktop_media_row.dart';
import 'package:mornye/widgets/desktop/desktop_page_controls.dart'
    show DesktopGlyphButton;
import 'package:mornye/widgets/desktop/hover_play_button.dart'
    show DesktopCoverHover;
import 'package:mornye/widgets/desktop/link_text_input_dialog.dart';
import 'package:mornye/widgets/radio/radio_common.dart';
import 'package:mornye/widgets/radio/radio_services.dart';
import 'package:mornye/widgets/radio/radio_station_logo.dart';
import 'package:mornye/widgets/sheet_pages.dart';
import 'package:mornye/widgets/text_prompt_page.dart';
import 'package:mornye/widgets/track_card.dart';
import 'package:share_plus/share_plus.dart';
import 'package:url_launcher/url_launcher.dart';

final _log = AppLogger('RadioView');

/// Where [station] broadcasts from: its city or state when that is in the
/// listener's own country, else its country. Empty when unknown.
String radioStationPlace(BuildContext context, RadioStation station) {
  final country = station.country.isNotEmpty
      ? station.country
      : station.countryCode;
  if (station.region.isEmpty || station.countryCode.isEmpty) return country;
  final home = ProviderScope.containerOf(
    context,
    listen: false,
  ).read(radioListenerCountryProvider);
  return station.countryCode == home ? station.region : country;
}

/// The quiet line under a station's name: its place, then one or two genres.
/// A link added by hand shows its host.
String radioStationDetails(BuildContext context, RadioStation station) {
  final parts = [
    for (final part in [
      radioStationPlace(context, station),
      radioStationGenres(station).take(2).map(radioTagLabel).join(', '),
    ])
      if (part.isNotEmpty) part,
  ];
  if (parts.isEmpty) {
    return RadioStation.streamUri(station.streamUrl)?.host ?? '';
  }
  return parts.join(' · ');
}

/// One station in any Live radio list: its icon, name and details, the
/// favorite toggle and the playing state. A tap plays it with [among] as
/// the queue, so Next and Previous move through that list; a long press or
/// a secondary click opens its menu.
class RadioStationTile extends ConsumerWidget {
  const RadioStationTile({
    super.key,
    required this.station,
    required this.among,
    this.inRecents = false,
    this.trailing,
  });

  final RadioStation station;

  /// The list the row sits in, which becomes the queue.
  final List<RadioStation> among;

  /// The row is in Recently played, so its menu can take it out.
  final bool inRecents;

  /// Replaces the favorite toggle and turns taps off, for a row being
  /// reordered.
  final Widget? trailing;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = context.l10n;
    final playback = ref.watch(radioStationPlaybackProvider(station.id));
    final favorite = ref.watch(
      radioProvider.select((state) => state.isFavorite(station.id)),
    );
    final details = radioStationDetails(context, station);
    final editing = trailing != null;
    if (context.isMornye && isDesktopPlatform) {
      // A computer's list row: a 34 pt icon, 13 pt name, 11 pt gray line.
      final colors = Theme.of(context).colorScheme;
      final label = favorite ? l10n.radioRemoveFavorite : l10n.radioAddFavorite;
      return DesktopMediaRow(
        title: station.name,
        mark: playback.isCurrent
            ? DesktopMediaSpeaker(playing: playback.isPlaying)
            : null,
        cover: RadioStationArtwork(
          station: station,
          size: DesktopMediaRowLayout.cover,
          borderRadius: BorderRadius.zero,
        ),
        subtitle: details.isEmpty ? null : Text(details),
        rule:
            !(context
                    .dependOnInheritedWidgetOfExactType<TrackCardSegment>()
                    ?.last ??
                false),
        actions: (_) => [
          trailing ??
              Tooltip(
                message: label,
                child: DesktopGlyphButton(
                  icon: favorite
                      ? CupertinoIcons.heart_fill
                      : CupertinoIcons.heart,
                  label: label,
                  color: favorite ? colors.primary : null,
                  onPressed: () => toggleRadioFavorite(context, ref, station),
                ),
              ),
        ],
        onTap: editing
            ? null
            : () => playOrToggleRadioStation(
                context,
                ref,
                station,
                among: among,
                current: playback.isCurrent,
              ),
        onMenu: editing
            ? null
            : (position) => showRadioStationMenu(
                context,
                ref,
                station,
                position: position,
                inRecents: inRecents,
              ),
      );
    }
    void play() => playOrToggleRadioStation(
      context,
      ref,
      station,
      among: among,
      current: playback.isCurrent,
    );
    final artwork = RadioStationArtwork(
      station: station,
      size: mediaRowCoverSize(context),
      borderRadius: mediaRowCoverRadius(context),
    );
    return TrackCard(
      style: mediaRowStyle(context),
      // A Material computer's pointer finds Play over the cover, as on the
      // song rows.
      leading: materialWideLayout(context) && isDesktopPlatform && !editing
          ? Stack(
              children: [
                artwork,
                DesktopCoverHover(
                  borderRadius: mediaRowCoverRadius(context),
                  playTooltip: l10n.tooltipPlay,
                  onPlay: playback.isCurrent ? null : play,
                ),
              ],
            )
          : artwork,
      leadingArtwork: true,
      leadingRadius: mediaRowCoverRadius(context),
      title: station.name,
      subtitle: details.isEmpty
          ? null
          : Text(details, maxLines: 1, overflow: TextOverflow.ellipsis),
      isCurrent: playback.isCurrent,
      isPlaying: playback.isPlaying,
      trailing:
          trailing ??
          AppIconButton(
            tooltip: favorite
                ? l10n.radioRemoveFavorite
                : l10n.radioAddFavorite,
            isSelected: favorite,
            icon: AppIcon.adaptive(Icons.favorite_border),
            selectedIcon: AppIcon.adaptive(Icons.favorite),
            // The heart pops in past its size and settles back when emptied.
            selectedSwap: GlyphSwapKind.love,
            onPressed: () => toggleRadioFavorite(context, ref, station),
          ),
      onTap: editing ? null : play,
      onLongPress: editing
          ? null
          : () => showRadioStationMenu(
              context,
              ref,
              station,
              position: contextMenuOriginOf(context) ?? Offset.zero,
              inRecents: inRecents,
            ),
      onContextMenu: editing
          ? null
          : (position) => showRadioStationMenu(
              context,
              ref,
              station,
              position: position,
              inRecents: inRecents,
            ),
    );
  }
}

/// A tap on a station: the one on air pauses or goes on, another starts
/// with [among] as the queue.
Future<void> playOrToggleRadioStation(
  BuildContext context,
  WidgetRef ref,
  RadioStation station, {
  required List<RadioStation> among,
  required bool current,
}) async {
  if (current) {
    final playing = ref.read(playbackPlayingProvider);
    await ref.read(musicPlayerControllerProvider).togglePlayPause(playing);
    return;
  }
  final failed = context.l10n.radioPlayFailed;
  try {
    await playStation(ref, station, among: among);
  } catch (error, stack) {
    _log.e('Could not play station', error, stack);
    if (context.mounted) showAppSnackBar(context, content: Text(failed));
  }
}

/// Saves or unsaves [station]. Unsaving offers Undo, which puts the
/// station back in its place.
Future<void> toggleRadioFavorite(
  BuildContext context,
  WidgetRef ref,
  RadioStation station,
) async {
  final l10n = context.l10n;
  // Undo runs after this row may be gone, so it keeps the container.
  final container = ProviderScope.containerOf(context, listen: false);
  final index = ref
      .read(radioProvider)
      .favorites
      .indexWhere((saved) => saved.id == station.id);
  final saved = await ref.read(radioProvider.notifier).toggleFavorite(station);
  if (saved || index < 0 || !context.mounted) return;
  showAppSnackBar(
    context,
    content: Text(l10n.radioRemoved(station.name)),
    action: SnackBarAction(
      label: l10n.radioUndo,
      onPressed: () async {
        final notifier = container.read(radioProvider.notifier);
        if (container.read(radioProvider).isFavorite(station.id)) return;
        await notifier.toggleFavorite(station);
        final count = container.read(radioProvider).favorites.length;
        await notifier.reorderFavorites(count - 1, index);
      },
    ),
  );
}

/// The station's menu at [position]: favorite, share, website and copy, a
/// new name once it is saved or played, and in Recently played taking it out.
Future<void> showRadioStationMenu(
  BuildContext context,
  WidgetRef ref,
  RadioStation station, {
  required Offset position,
  bool inRecents = false,
}) {
  final l10n = context.l10n;
  // Material's menu stays open for the heart, whose own ref outlives a tile
  // that leaves the favorites.
  final stays = materialRefreshedLayout(context);
  ContextMenuAction favoriteAction(bool favorite, [WidgetRef? menu]) =>
      ContextMenuAction(
        icon: favorite ? Icons.favorite : Icons.favorite_border,
        label: favorite ? l10n.radioRemoveFavorite : l10n.radioAddFavorite,
        checked: favorite,
        kind: MenuKind.love,
        stays: stays,
        live: !stays
            ? null
            : (menu) => favoriteAction(
                menu.watch(
                  radioProvider.select((radio) => radio.isFavorite(station.id)),
                ),
                menu,
              ),
        onSelected: () => menu == null
            ? toggleRadioFavorite(context, ref, station)
            : menu.read(radioProvider.notifier).toggleFavorite(station),
      );
  final website = Uri.tryParse(station.homepage.trim());
  final hasWebsite =
      website != null &&
      (website.scheme == 'http' || website.scheme == 'https') &&
      website.host.isNotEmpty;
  return showContextMenu(
    context,
    position: position,
    origin: position,
    title: station.name,
    subject: MenuSubject(
      title: station.name,
      picture: RadioStationArtwork(
        station: station,
        size: 84,
        borderRadius: BorderRadius.zero,
      ),
    ),
    groups: [
      [
        favoriteAction(ref.read(radioProvider).isFavorite(station.id)),
        if (ref.read(radioProvider).stationById(station.id) != null)
          ContextMenuAction(
            icon: Icons.edit_outlined,
            label: l10n.radioRenameStation,
            kind: MenuKind.rename,
            hosted: true,
            onSelected: () => _renameStation(context, ref, station),
          ),
      ],
      [
        ContextMenuAction(
          icon: Icons.ios_share,
          label: l10n.radioShareStation,
          kind: MenuKind.share,
          onSelected: () => SharePlus.instance.share(
            ShareParams(
              text: '${station.name}\n${station.streamUrl}',
              subject: station.name,
              sharePositionOrigin: Rect.fromCenter(
                center: position,
                width: 1,
                height: 1,
              ),
            ),
          ),
        ),
        if (hasWebsite)
          ContextMenuAction(
            icon: Icons.open_in_new,
            label: l10n.radioOpenWebsite,
            kind: MenuKind.website,
            onSelected: () => _openWebsite(context, website),
          ),
        ContextMenuAction(
          icon: Icons.link,
          label: l10n.radioCopyStreamLink,
          onSelected: () async {
            await Clipboard.setData(ClipboardData(text: station.streamUrl));
            if (context.mounted) {
              showAppSnackBar(
                context,
                content: Text(l10n.radioStreamLinkCopied),
                duration: const Duration(seconds: 2),
              );
            }
          },
        ),
      ],
      if (inRecents)
        [
          ContextMenuAction(
            icon: Icons.history,
            label: l10n.radioRemoveFromRecents,
            destructive: true,
            onSelected: () =>
                ref.read(radioProvider.notifier).removeRecent(station.id),
          ),
        ],
    ],
  ).then((_) {});
}

Future<void> _renameStation(
  BuildContext context,
  WidgetRef ref,
  RadioStation station,
) async {
  if (!context.mounted) return;
  final l10n = context.l10n;
  final notifier = ref.read(radioProvider.notifier);
  final old = ref.read(radioProvider).stationById(station.id)?.name ?? '';
  final name =
      await (SheetPagesController.takeOver<String>(
            (_) => TextPromptPage(
              title: l10n.radioRenameStation,
              confirmLabel: l10n.dialogSave,
              initialText: old,
              validator: (value) => (value ?? '').trim().isEmpty
                  ? l10n.extensionAccountRequiredValue
                  : null,
            ),
          ) ??
          showLinkTextInputDialog(
            context,
            title: l10n.radioRenameStation,
            label: l10n.networkConnectionName,
            confirmLabel: l10n.dialogSave,
            initialValue: old,
          ));
  if (name != null) await notifier.rename(station.id, name);
}

Future<void> _openWebsite(BuildContext context, Uri website) async {
  final failed = context.l10n.radioWebsiteFailed;
  var opened = false;
  try {
    opened = await launchUrl(website, mode: LaunchMode.externalApplication);
  } catch (error) {
    _log.w('Could not open a station website: $error');
  }
  if (!opened && context.mounted) {
    showAppSnackBar(context, content: Text(failed));
  }
}
