import 'package:material_ui/material_ui.dart';
import 'package:mornye/l10n/l10n.dart';
import 'package:mornye/models/recognized_song.dart';
import 'package:mornye/screens/recognition/recognition_parts.dart';
import 'package:mornye/screens/recognition/recognition_stage.dart';
import 'package:mornye/widgets/app_bottom_sheet.dart';
import 'package:mornye/widgets/app_icon.dart';
import 'package:mornye/widgets/expressive_actions.dart';

/// Where an identified song stands with Mornye.
enum RecognitionStanding {
  /// Not looked up yet.
  unknown(Icons.music_note),
  inLibrary(Icons.check),
  notInLibrary(Icons.library_music),

  /// Not there, and nothing can search for it.
  saved(Icons.history);

  const RecognitionStanding(this.icon);

  final IconData icon;

  /// What the page says about it, null while it is looked up.
  String? label(AppLocalizations l10n) => switch (this) {
    unknown => null,
    inLibrary => l10n.recognizeInLibrary,
    notInLibrary => l10n.recognizeNotInLibrary,
    saved => l10n.recognizeSaved,
  };
}

/// The album, year and genre of a song in one line, empty without them.
String recognitionAbout(RecognizedSong song) => [
  ?song.album,
  ?RegExp(r'\d{4}').firstMatch(song.release ?? '')?.group(0),
  ?song.genre,
].join(' · ');

/// Everything the service told about a song, by name.
List<(String, String)> recognitionDetails(
  AppLocalizations l10n,
  RecognizedSong song,
) => [
  if (song.album case final album?) (l10n.trackAlbum, album),
  if (song.release case final release?) (l10n.trackReleaseDate, release),
  if (song.genre case final genre?) (l10n.trackGenre, genre),
  if (song.label case final label?) (l10n.trackLabel, label),
  if (song.isrc case final isrc?) (l10n.editMetadataFieldIsrc, isrc),
];

/// The words and buttons of an identified song, in the colours of its cover.
class RecognitionSongInfo extends StatelessWidget {
  const RecognitionSongInfo({
    super.key,
    required this.song,
    required this.standing,
    required this.colors,
    required this.lead,
    required this.others,
  });

  final RecognizedSong song;
  final RecognitionStanding standing;
  final SongColors colors;
  final ExpressiveAction lead;
  final List<ExpressiveAction> others;

  @override
  Widget build(BuildContext context) => TweenAnimationBuilder<SongColors>(
    tween: SongColorsTween(end: colors),
    duration: MediaQuery.disableAnimationsOf(context)
        ? Duration.zero
        : const Duration(milliseconds: 300),
    builder: (context, colors, _) => _build(context, colors),
  );

  Widget _build(BuildContext context, SongColors colors) {
    final text = Theme.of(context).textTheme;
    final l10n = context.l10n;
    final about = recognitionAbout(song);
    final hasDetails = recognitionDetails(l10n, song).isNotEmpty;
    final tag = standing.label(l10n);
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        // The tag keeps its room while the song is looked up.
        Visibility.maintain(
          visible: tag != null,
          child: RecognitionRise(
            key: ValueKey(tag == null),
            delay: .5,
            distance: 16,
            child: DecoratedBox(
              decoration: ShapeDecoration(
                color: colors.tonal,
                shape: const StadiumBorder(),
              ),
              child: Padding(
                padding: const EdgeInsets.fromLTRB(10, 6, 14, 6),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  spacing: 7,
                  children: [
                    AppIcon.adaptive(
                      standing.icon,
                      size: 18,
                      color: colors.ink,
                    ),
                    Flexible(
                      child: Text(
                        tag ?? '',
                        style: text.labelLarge?.copyWith(color: colors.ink),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
        const SizedBox(height: 14),
        Semantics(
          header: true,
          liveRegion: true,
          label: l10n.homeFirstTitleByArtist(song.title, song.artist),
          excludeSemantics: true,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              _Title(song.title, color: colors.ink),
              const SizedBox(height: 4),
              RecognitionRise(
                delay: .46,
                child: Text(
                  song.artist,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: text.titleLarge?.copyWith(color: colors.quiet),
                ),
              ),
            ],
          ),
        ),
        if (hasDetails)
          RecognitionRise(
            delay: .52,
            child: TextButton(
              onPressed: () => _showDetails(context),
              style: TextButton.styleFrom(
                foregroundColor: colors.quiet,
                minimumSize: const Size(48, 48),
                padding: EdgeInsets.zero,
                alignment: AlignmentDirectional.centerStart,
              ),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                spacing: 2,
                children: [
                  Flexible(
                    child: Text(
                      about.isEmpty ? l10n.nowPlayingDetails : about,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                  ),
                  AppIcon.adaptive(
                    Icons.chevron_right,
                    size: 20,
                    color: colors.quiet,
                  ),
                ],
              ),
            ),
          )
        else
          const SizedBox(height: 14),
        const SizedBox(height: 6),
        RecognitionRise(
          delay: .58,
          distance: 48,
          child: ExpressiveLeadButton(
            action: lead,
            color: colors.button,
            ink: colors.onButton,
          ),
        ),
        const SizedBox(height: 8),
        RecognitionRise(
          delay: .65,
          distance: 48,
          child: ExpressiveButtonPair(
            actions: others,
            color: colors.tonal,
            ink: colors.ink,
          ),
        ),
      ],
    );
  }

  void _showDetails(BuildContext context) => showAppBottomSheet<void>(
    context: context,
    useRootNavigator: true,
    title: context.l10n.nowPlayingDetails,
    builder: (context) {
      final theme = Theme.of(context);
      return Padding(
        padding: const EdgeInsets.fromLTRB(24, 0, 24, 24),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          spacing: 16,
          children: [
            for (final (label, value) in recognitionDetails(context.l10n, song))
              MergeSemantics(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      label,
                      style: theme.textTheme.labelMedium?.copyWith(
                        color: theme.colorScheme.onSurfaceVariant,
                      ),
                    ),
                    Text(value, style: theme.textTheme.bodyLarge),
                  ],
                ),
              ),
          ],
        ),
      );
    },
  );
}

/// The title in large type, one word after the other.
class _Title extends StatelessWidget {
  const _Title(this.title, {required this.color});

  final String title;
  final Color color;

  /// A longer title is set smaller, in at most three lines.
  static const _long = 30;

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    final large = title.length <= _long;
    final style = (large ? text.displaySmall : text.headlineMedium)?.copyWith(
      color: color,
      fontWeight: FontWeight.w700,
      letterSpacing: -.5,
      height: 1.08,
    );
    final words = title.split(RegExp(r'\s+'));
    if (!large || words.length > 6) {
      return RecognitionRise(
        delay: .3,
        distance: 44,
        child: Text(
          title,
          // Large type may take the room: the page scrolls.
          maxLines: MediaQuery.textScalerOf(context).scale(10) > 14 ? 6 : 3,
          overflow: TextOverflow.ellipsis,
          style: style,
        ),
      );
    }
    return Wrap(
      children: [
        for (final (index, word) in words.indexed)
          RecognitionRise(
            delay: .3 + index * .06,
            distance: 44,
            child: Text(
              index == words.length - 1 ? word : '$word ',
              style: style,
            ),
          ),
      ],
    );
  }
}

class SongColorsTween extends Tween<SongColors> {
  SongColorsTween({required SongColors super.end});

  @override
  SongColors lerp(double t) => SongColors.lerp(begin!, end!, t);
}
