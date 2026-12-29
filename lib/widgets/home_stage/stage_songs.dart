import 'dart:math' as math;

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mornye/theme/app_motion.dart';
import 'package:mornye/utils/desktop_platform.dart';
import 'package:mornye/widgets/app_icon.dart';
import 'package:mornye/widgets/motion/rolling_line.dart';

/// Draws one cover at a side.
typedef StageCover = Widget Function(BuildContext context, double side);

/// The picture Play is pressed on, for a cover that flies from it.
typedef StageLift = ({GlobalKey source, double radius, StageCover cover});

/// One of the songs a picture of the stage plays, named beside its covers.
@immutable
class StageSong {
  const StageSong({
    required this.title,
    required this.artist,
    required this.onPlay,
    this.current = false,
    this.piece,
  });

  final String title;
  final String artist;

  /// The song on air.
  final bool current;

  /// Which cover of the picture is its own.
  final int? piece;
  final ValueChanged<StageLift> onPlay;
}

/// Reads the first [most] songs of a picture. Only the one in front asks.
typedef StageSongs = List<StageSong> Function(WidgetRef ref, int most);

/// The songs a picture starts with, or the one on air and those after it. As
/// many as fit, none of them cut.
class StageSongList extends ConsumerWidget {
  const StageSongList({
    super.key,
    required this.songs,
    required this.onPlay,
    required this.onPoint,
    required this.ink,
    required this.accent,
    required this.endOf,
  });

  final StageSongs songs;
  final ValueChanged<StageSong> onPlay;

  /// The pointer is on the song with this cover, or on none.
  final ValueChanged<int?> onPoint;
  final Color ink;
  final Color accent;

  /// How far before the picture's edge a row ends whose bottom is this far
  /// over the list's: the rows run around Play.
  final double Function(double over) endOf;

  static const most = 3;
  static const _still = AppMotionSpec(Duration.zero, Curves.linear);

  /// How far a row reaches out before its words.
  static const reach = 10.0;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final listed = songs(ref, most);
    final text = MediaQuery.textScalerOf(context).scale(33);
    final row = math.max(isDesktopPlatform ? 42.0 : 48.0, text + 8);
    return LayoutBuilder(
      builder: (context, box) => AnimatedOpacity(
        opacity: listed.isEmpty ? 0 : 1,
        duration: AppMotion.effects(context, _still).duration,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            for (final (index, song)
                in listed.take(box.maxHeight ~/ row).indexed)
              Container(
                height: row,
                padding: EdgeInsetsDirectional.only(
                  end: endOf(box.maxHeight - (index + 1) * row),
                ),
                child: _SongRow(
                  song: song,
                  ink: song.current ? accent : ink,
                  onPlay: () => onPlay(song),
                  onPoint: onPoint,
                ),
              ),
          ],
        ),
      ),
    );
  }
}

class _SongRow extends StatefulWidget {
  const _SongRow({
    required this.song,
    required this.ink,
    required this.onPlay,
    required this.onPoint,
  });

  final StageSong song;
  final Color ink;
  final VoidCallback onPlay;
  final ValueChanged<int?> onPoint;

  @override
  State<_SongRow> createState() => _SongRowState();
}

class _SongRowState extends State<_SongRow> {
  bool _pointed = false;
  bool _focused = false;

  @override
  Widget build(BuildContext context) {
    final song = widget.song;
    final ink = widget.ink;
    final style = Theme.of(context).textTheme.bodyMedium!;
    return Semantics(
      container: true,
      button: true,
      selected: song.current,
      label: [song.title, song.artist].where((s) => s.isNotEmpty).join(', '),
      onTap: widget.onPlay,
      excludeSemantics: true,
      child: Material(
        type: MaterialType.transparency,
        child: InkWell(
          onTap: widget.onPlay,
          excludeFromSemantics: true,
          borderRadius: BorderRadius.circular(14),
          hoverColor: ink.withValues(alpha: 0.08),
          focusColor: ink.withValues(alpha: 0.12),
          highlightColor: ink.withValues(alpha: 0.1),
          splashFactory: NoSplash.splashFactory,
          onFocusChange: (on) => setState(() => _focused = on),
          onHover: (on) {
            setState(() => _pointed = on);
            widget.onPoint(on ? song.piece : null);
          },
          child: Padding(
            padding: const EdgeInsets.symmetric(
              horizontal: StageSongList.reach,
            ),
            child: Row(
              spacing: 8,
              children: [
                Expanded(
                  child: Column(
                    mainAxisAlignment: MainAxisAlignment.center,
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      RollingLine(
                        song.title,
                        style: style.copyWith(
                          fontSize: 14,
                          height: 1.25,
                          fontWeight: FontWeight.w600,
                          color: ink,
                        ),
                      ),
                      RollingLine(
                        song.artist,
                        style: style.copyWith(
                          fontSize: 12.5,
                          height: 1.25,
                          fontWeight: FontWeight.w500,
                          color: ink.withValues(alpha: 0.74),
                        ),
                      ),
                    ],
                  ),
                ),
                if (_pointed || _focused)
                  AppIcon(Icons.play_arrow_rounded, size: 20, color: ink),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
