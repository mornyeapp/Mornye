import 'package:material_ui/material_ui.dart';
import 'package:mornye/l10n/l10n.dart';
import 'package:mornye/models/recognized_song.dart';
import 'package:mornye/screens/recognition/desk/desk_layout.dart';
import 'package:mornye/screens/recognition/desk/desk_words.dart';
import 'package:mornye/screens/recognition/recognition_offers.dart';
import 'package:mornye/screens/recognition/recognition_parts.dart';
import 'package:mornye/screens/recognition/recognition_song.dart';
import 'package:mornye/screens/recognition/recognition_stage.dart';
import 'package:mornye/widgets/app_alert_dialog.dart';
import 'package:mornye/widgets/app_icon.dart';

/// The words and buttons of an identified song beside its large cover.
class DeskSongInfo extends StatelessWidget {
  const DeskSongInfo({
    super.key,
    required this.layout,
    required this.song,
    required this.offers,
    required this.colors,
    required this.wait,
  });

  final DeskLayout layout;
  final RecognizedSong song;
  final RecognitionSongOffers offers;
  final SongColors colors;

  /// Seconds until the first word comes in.
  final double wait;

  @override
  Widget build(BuildContext context) {
    final type = layout.type;
    final fit = deskFit(
      context,
      song.title,
      type.songs,
      (size) => deskTitleStyle(context, size),
      layout.titleWidth,
    );
    return TweenAnimationBuilder<SongColors>(
      tween: SongColorsTween(end: colors),
      duration: MediaQuery.disableAnimationsOf(context)
          ? Duration.zero
          : const Duration(milliseconds: 300),
      builder: (context, colors, _) => _build(context, colors, fit),
    );
  }

  Widget _build(
    BuildContext context,
    SongColors colors,
    ({double size, double width}) fit,
  ) {
    final l10n = context.l10n;
    final type = layout.type;
    final narrow = type.isNarrow;
    final tight = type.index < DeskSize.small.index;
    final about = recognitionAbout(song);
    final hasDetails =
        !layout.isCrowded && recognitionDetails(l10n, song).isNotEmpty;
    final tag = offers.standing.label(l10n);
    final others = [
      for (final (index, action) in offers.others.indexed)
        DeskAction(
          key: ValueKey(action.icon),
          action: action,
          // The last one listens again.
          shortcut: index == offers.others.length - 1 ? DeskKey.space : null,
          showsKey: type.isRoomy,
          color: colors.tonal,
          ink: colors.ink,
          fills: narrow,
          dense: narrow,
        ),
    ];
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: narrow
          ? CrossAxisAlignment.center
          : CrossAxisAlignment.start,
      children: [
        // The tag keeps its room while the song is looked up.
        if (!layout.isCrowded) ...[
          Visibility.maintain(
            visible: tag != null,
            child: RecognitionRise(
              key: ValueKey(tag == null),
              delay: wait + .2,
              distance: 16,
              child: DecoratedBox(
                decoration: ShapeDecoration(
                  color: colors.tonal,
                  shape: const StadiumBorder(),
                ),
                child: Padding(
                  padding: const EdgeInsetsDirectional.fromSTEB(10, 6, 13, 6),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    spacing: 7,
                    children: [
                      AppIcon.adaptive(
                        offers.standing.icon,
                        size: 18,
                        color: colors.ink,
                      ),
                      Flexible(
                        child: Text(
                          tag ?? '',
                          style: TextStyle(
                            fontSize: 13.5,
                            height: 1.3,
                            fontWeight: FontWeight.w600,
                            color: colors.ink,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
          SizedBox(height: tight ? 10 : 16),
        ],
        Semantics(
          header: true,
          liveRegion: true,
          label: l10n.homeFirstTitleByArtist(song.title, song.artist),
          excludeSemantics: true,
          child: Column(
            crossAxisAlignment: narrow
                ? CrossAxisAlignment.center
                : CrossAxisAlignment.start,
            children: [
              // Words on their own are a little wider than in one line.
              SizedBox(
                width: fit.width + 4,
                child: _title(context, colors, fit),
              ),
              SizedBox(height: tight ? 4 : 8),
              RecognitionRise(
                delay: wait + .16,
                child: ConstrainedBox(
                  constraints: BoxConstraints(maxWidth: layout.titleWidth),
                  child: Text(
                    song.artist,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    textAlign: narrow ? TextAlign.center : TextAlign.start,
                    style: TextStyle(
                      fontSize: type.artist,
                      height: type.artistLine / type.artist,
                      fontWeight: FontWeight.w500,
                      color: colors.ink,
                    ),
                  ),
                ),
              ),
            ],
          ),
        ),
        if (hasDetails) ...[
          const SizedBox(height: 4),
          RecognitionRise(
            delay: wait + .22,
            child: Transform.translate(
              // Its text stands on the line of the others.
              offset: Offset(
                narrow
                    ? 0
                    : layout.rtl
                    ? 12
                    : -12,
                0,
              ),
              child: Tooltip(
                message: l10n.nowPlayingDetails,
                child: DeskLink(
                  label: about.isEmpty ? l10n.nowPlayingDetails : about,
                  color: colors.quiet,
                  onPressed: () => showRecognitionDetails(context, song),
                ),
              ),
            ),
          ),
        ],
        SizedBox(height: tight ? 14 : 22),
        RecognitionRise(
          delay: wait + .28,
          distance: 34,
          child: DeskAction(
            action: offers.lead,
            shortcut: DeskKey.enter,
            showsKey: !narrow,
            color: colors.button,
            ink: colors.onButton,
            height: type.button,
            width: 252,
            fills: narrow,
          ),
        ),
        SizedBox(height: tight ? 8 : 10),
        RecognitionRise(
          delay: wait + .36,
          distance: 34,
          child: narrow
              ? Row(
                  spacing: 8,
                  children: [
                    for (final other in others) Expanded(child: other),
                  ],
                )
              : Wrap(spacing: 8, runSpacing: 8, children: others),
        ),
      ],
    );
  }

  /// The name comes in word by word, a long one as a whole.
  Widget _title(
    BuildContext context,
    SongColors colors,
    ({double size, double width}) fit,
  ) {
    final type = layout.type;
    final narrow = type.isNarrow;
    final style = deskTitleStyle(
      context,
      fit.size,
    ).copyWith(color: colors.ink, height: 1.08);
    final words = song.title.split(RegExp(r'\s+'));
    if (words.length > 6 || fit.size == type.songs.last) {
      return RecognitionRise(
        delay: wait,
        distance: 44,
        child: Text(
          song.title,
          textAlign: narrow ? TextAlign.center : TextAlign.start,
          maxLines: deskMostLines,
          overflow: TextOverflow.ellipsis,
          style: style,
        ),
      );
    }
    return Wrap(
      alignment: narrow ? WrapAlignment.center : WrapAlignment.start,
      spacing: deskSpace(context, style),
      children: [
        for (final (index, word) in words.indexed)
          RecognitionRise(
            delay: wait + index * .07,
            distance: 44,
            child: Text(word, style: style),
          ),
      ],
    );
  }
}

/// Everything known about [song] in a small window.
Future<void> showRecognitionDetails(
  BuildContext context,
  RecognizedSong song,
) => showAppDialog<void>(
  context: context,
  builder: (context) {
    final l10n = context.l10n;
    final scheme = Theme.of(context).colorScheme;
    final style = Theme.of(context).textTheme.bodyMedium!;
    return AppAlertDialog(
      title: Text(l10n.nowPlayingDetails),
      content: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          for (final (index, (label, value)) in recognitionDetails(
            l10n,
            song,
          ).indexed) ...[
            if (index > 0) const Divider(height: 1),
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 11),
              child: MergeSemantics(
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  spacing: 16,
                  children: [
                    SizedBox(
                      width: MediaQuery.textScalerOf(context).scale(104),
                      child: Text(
                        label,
                        style: style.copyWith(color: scheme.onSurfaceVariant),
                      ),
                    ),
                    Expanded(
                      child: SelectableText(
                        value,
                        style: style.copyWith(
                          color: scheme.onSurface,
                          fontWeight: FontWeight.w500,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ],
        ],
      ),
      actions: [
        AppDialogAction(
          isDefault: true,
          onPressed: () => Navigator.pop(context),
          child: Text(l10n.dialogClose),
        ),
      ],
    );
  },
);
