import 'package:audio_service/audio_service.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mornye/controllers/player_metadata_controller.dart';
import 'package:mornye/l10n/l10n.dart';
import 'package:mornye/theme/app_tokens.dart';
import 'package:mornye/theme/mornye_theme.dart';
import 'package:mornye/utils/desktop_platform.dart';
import 'package:mornye/utils/isrc_utils.dart';
import 'package:mornye/widgets/app_bottom_sheet.dart';
import 'package:mornye/widgets/mornye_player_details_sheet.dart';
import 'package:mornye/widgets/settings_group.dart';

Future<void> showPlayerDetailsSheet(
  BuildContext context,
  ColorScheme colorScheme, {
  required PlayerMetadataController metadata,
  required MediaItem? mediaItem,
}) {
  final fallback = metadata.detailsSnapshot(mediaItem);
  final metadataFuture = metadata.readDetails(mediaItem);
  Widget details(ScrollController scrollController) =>
      FutureBuilder<Map<String, dynamic>>(
        future: metadataFuture,
        initialData: fallback,
        builder: (context, snapshot) => _MetadataList(
          meta: snapshot.data ?? fallback,
          colorScheme: colorScheme,
          scrollController: scrollController,
          mediaItem: mediaItem,
        ),
      );
  if (!context.isMornye) {
    // The shared sheet supplies the handle, shape and header on phones, and
    // opens as a desktop dialog.
    final item = mediaItem;
    final subtitle = [
      item?.title,
      item?.artist,
    ].whereType<String>().where((part) => part.trim().isNotEmpty).join(' · ');
    return showAppScrollableBottomSheet<void>(
      context: context,
      title: context.l10n.nowPlayingDetails,
      subtitle: subtitle.isEmpty ? null : subtitle,
      builder: (context, scrollController) => details(scrollController),
    );
  }
  // A computer's Mornye details draw their own panel.
  return showAppModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    useRootNavigator: true,
    mornyeGlass: !isDesktopPlatform,
    // As tall as its rows; the desktop dialog brings its own cap.
    builder: (context) => AppScrollableSheet(
      initialSize: isDesktopPlatform ? 1 : 0.75,
      maxSize: isDesktopPlatform ? 1 : 0.9,
      builder: (context, scrollController) => details(scrollController),
    ),
  );
}

class _MetadataList extends StatelessWidget {
  final Map<String, dynamic> meta;
  final ColorScheme colorScheme;
  final ScrollController scrollController;
  final MediaItem? mediaItem;

  const _MetadataList({
    required this.meta,
    required this.colorScheme,
    required this.scrollController,
    this.mediaItem,
  });

  @override
  Widget build(BuildContext context) {
    String s(Object? v) => (v ?? '').toString();
    final l10n = context.l10n;
    List<(String, String)> shown(List<(String, String)> rows) =>
        rows.where((r) => r.$2.trim().isNotEmpty && r.$2 != '0').toList();
    // The song's tags, its release and its audio, as on the song page.
    final sections = [
      (
        l10n.trackMetadata,
        shown([
          (l10n.editMetadataFieldTitle, s(meta['title'])),
          (l10n.editMetadataFieldArtist, s(meta['artist'])),
          (l10n.editMetadataFieldAlbum, s(meta['album'])),
          (l10n.editMetadataFieldAlbumArtist, s(meta['album_artist'])),
          (l10n.editMetadataFieldGenre, s(meta['genre'])),
          (l10n.editMetadataFieldComposer, s(meta['composer'])),
        ]),
      ),
      (
        l10n.trackSectionRelease,
        shown([
          (l10n.editMetadataFieldDate, s(meta['date'])),
          (l10n.editMetadataFieldTrackNum, s(meta['track_number'])),
          (l10n.editMetadataFieldDiscNum, s(meta['disc_number'])),
          (l10n.editMetadataFieldIsrc, formatIsrcForDisplay(s(meta['isrc']))),
          (l10n.editMetadataFieldLabel, s(meta['label'])),
          (l10n.editMetadataFieldCopyright, s(meta['copyright'])),
        ]),
      ),
      (
        l10n.trackSectionAudio,
        shown([
          (l10n.libraryFilterFormat, s(meta['format']).toUpperCase()),
          (l10n.audioAnalysisCodec, s(meta['audio_codec'])),
          (
            l10n.audioAnalysisSampleRate,
            meta['sample_rate'] != null &&
                    (meta['sample_rate'] as num? ?? 0) > 0
                ? '${((meta['sample_rate'] as num) / 1000).toStringAsFixed(1)} kHz'
                : '',
          ),
          (
            l10n.audioAnalysisBitDepth,
            (meta['bit_depth'] as num? ?? 0) > 0
                ? '${meta['bit_depth']}-bit'
                : '',
          ),
        ]),
      ),
    ];

    if (context.isMornye) {
      return MornyePlayerDetailsSheet(
        sections: sections,
        scrollController: scrollController,
        mediaItem: mediaItem,
      );
    }

    final rows = [for (final (_, rows) in sections) ...rows];

    final textTheme = Theme.of(context).textTheme;
    final tokens = context.tokens;
    Widget row((String, String) fact) => Padding(
      padding: EdgeInsets.symmetric(
        horizontal: tokens.rowPaddingH,
        vertical: tokens.rowPaddingVCompact,
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.baseline,
        textBaseline: TextBaseline.alphabetic,
        children: [
          SizedBox(
            width: 100,
            child: Text(
              fact.$1,
              style: textTheme.bodySmall?.copyWith(
                color: colorScheme.onSurfaceVariant,
              ),
            ),
          ),
          SizedBox(width: tokens.gapSm),
          Expanded(
            child: Text(
              fact.$2,
              style: textTheme.bodyMedium?.copyWith(
                color: colorScheme.onSurface,
              ),
            ),
          ),
        ],
      ),
    );
    final phone = materialPhoneLayout(context);
    // The facts split under quiet labels, as the song page does; a
    // television keeps one group.
    final sectioned = materialRefreshedLayout(context);

    // The sheet header names the track, so the rows sit in one group below
    // it instead of a titled card.
    return ListView(
      controller: scrollController,
      padding: EdgeInsets.only(
        top: phone ? 0 : tokens.gapXs,
        bottom: tokens.gapXl,
      ),
      children: [
        if (rows.isEmpty)
          Padding(
            padding: EdgeInsets.symmetric(horizontal: tokens.gapXl),
            child: Text(
              l10n.nowPlayingNoMetadata,
              style: textTheme.bodyMedium?.copyWith(
                color: colorScheme.onSurfaceVariant,
              ),
            ),
          )
        else if (!sectioned)
          SettingsGroup(
            connected: true,
            children: [for (final fact in rows) row(fact)],
          )
        else
          for (final (title, facts) in sections)
            if (facts.isNotEmpty) ...[
              SettingsSectionHeader(title: title),
              SettingsGroup(
                connected: true,
                children: [for (final fact in facts) row(fact)],
              ),
            ],
      ],
    );
  }
}
