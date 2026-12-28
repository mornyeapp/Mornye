import 'package:material_ui/material_ui.dart';
import 'package:mornye/models/recognized_song.dart';
import 'package:mornye/screens/recognition/mornye/identify_form.dart';
import 'package:mornye/screens/recognition/recognition_parts.dart'
    show recognitionDay;
import 'package:mornye/theme/app_motion.dart';
import 'package:mornye/theme/mornye_theme.dart';
import 'package:mornye/widgets/app_icon.dart';
import 'package:mornye/widgets/cached_cover_image.dart';

/// The identified songs, newest first.
class IdentifySongs extends StatelessWidget {
  const IdentifySongs({
    super.key,
    required this.form,
    required this.songs,
    required this.shown,
    required this.fresh,
    required this.onOpen,
    this.onMenu,
  });

  final IdentifyForm form;
  final List<RecognizedSong> songs;

  /// The song the page is about, and the one that has just been found.
  final String? shown;
  final String? fresh;
  final ValueChanged<RecognizedSong> onOpen;

  /// Opens the menu of a song at a point on the screen.
  final void Function(RecognizedSong song, Offset at, BuildContext from)?
  onMenu;

  /// How tall a song is with the text size of [context].
  static double rowHeight(BuildContext context, IdentifyForm form) {
    final IdentifyForm(:row) = form;
    final words = form.song(context).fontSize! + form.artist(context).fontSize!;
    return row + MediaQuery.textScalerOf(context).scale(words) - words;
  }

  @override
  Widget build(BuildContext context) {
    final height = rowHeight(context, form);
    return SliverList.builder(
      itemCount: songs.length,
      findChildIndexCallback: (key) {
        final index = songs.indexWhere(
          (song) => ValueKey(song.historyKey) == key,
        );
        return index < 0 ? null : index;
      },
      itemBuilder: (context, index) {
        final song = songs[index];
        final row = _Song(
          form: form,
          song: song,
          height: height,
          shown: song.historyKey == shown,
          line: index < songs.length - 1,
          onTap: () => onOpen(song),
          onMenu: onMenu,
        );
        return KeyedSubtree(
          key: ValueKey(song.historyKey),
          child: song.historyKey == fresh ? _Arrives(child: row) : row,
        );
      },
    );
  }
}

/// Makes room for a song that has just been found, and fades it in there.
class _Arrives extends StatelessWidget {
  const _Arrives({required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) {
    if (MediaQuery.disableAnimationsOf(context)) return child;
    final motion = MornyeMotion.standard;
    return TweenAnimationBuilder<double>(
      tween: Tween(begin: 0, end: 1),
      duration: motion.duration,
      curve: motion.curve,
      builder: (context, way, child) => ClipRect(
        child: Align(
          alignment: Alignment.topCenter,
          heightFactor: way.clamp(0, 1),
          child: Opacity(opacity: way.clamp(0, 1), child: child),
        ),
      ),
      child: child,
    );
  }
}

class _Song extends StatelessWidget {
  const _Song({
    required this.form,
    required this.song,
    required this.height,
    required this.shown,
    required this.line,
    required this.onTap,
    required this.onMenu,
  });

  final IdentifyForm form;
  final RecognizedSong song;
  final double height;
  final bool shown;
  final bool line;
  final VoidCallback onTap;
  final void Function(RecognizedSong song, Offset at, BuildContext from)?
  onMenu;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final IdentifyForm(:thumb, :thumbCorner, :edge) = form;
    final computer = form == IdentifyForm.computer;
    final corners = BorderRadius.circular(thumbCorner);
    final empty = DecoratedBox(
      decoration: BoxDecoration(
        color: MornyeTheme.controlFill(context),
        borderRadius: corners,
      ),
      child: SizedBox.square(
        dimension: thumb,
        child: AppIcon(
          Icons.music_note,
          size: thumb * .45,
          color: scheme.onSurfaceVariant,
        ),
      ),
    );
    final name = form.song(context);
    final onMenu = this.onMenu;
    // A pointer has a lit row with round corners, a finger a line under it.
    final inset = computer ? 6.0 : 0.0;
    final gap = computer ? 10.0 : 13.0;
    final row = Row(
      children: [
        SizedBox(width: edge - inset),
        song.coverUrl == null
            ? empty
            : CachedCoverImage(
                imageUrl: song.coverUrl!,
                width: thumb,
                height: thumb,
                borderRadius: corners,
                placeholder: (_, _) => empty,
                errorWidget: (_, _, _) => empty,
              ),
        SizedBox(width: gap),
        Expanded(
          child: Container(
            height: double.infinity,
            padding: EdgeInsetsDirectional.only(
              end: computer ? edge - inset : 0,
            ),
            margin: EdgeInsetsDirectional.only(end: computer ? 0 : edge),
            decoration: BoxDecoration(
              border: line && !computer
                  ? Border(bottom: IdentifyForm.line(context))
                  : null,
            ),
            child: Row(
              children: [
                Expanded(
                  child: Column(
                    mainAxisAlignment: MainAxisAlignment.center,
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        song.title,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: shown
                            ? name.copyWith(color: scheme.primary)
                            : name,
                      ),
                      Text(
                        song.artist,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: form.songArtist(context),
                      ),
                    ],
                  ),
                ),
                const SizedBox(width: 12),
                Text(
                  recognitionDay(context, song.recognizedAt, short: true),
                  maxLines: 1,
                  style: form.songArtist(context),
                ),
              ],
            ),
          ),
        ),
      ],
    );
    return MergeSemantics(
      child: Semantics(
        button: true,
        selected: shown,
        child: Padding(
          padding: EdgeInsets.symmetric(horizontal: inset),
          child: InkWell(
            borderRadius: computer ? BorderRadius.circular(7) : null,
            hoverColor: MornyeTheme.controlFill(context),
            onTap: onTap,
            onSecondaryTapUp: onMenu == null
                ? null
                : (tap) => onMenu(song, tap.globalPosition, context),
            child: SizedBox(height: height, child: row),
          ),
        ),
      ),
    );
  }
}
