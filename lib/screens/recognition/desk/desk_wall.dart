import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';
import 'package:mornye/l10n/l10n.dart';
import 'package:mornye/models/recognized_song.dart';
import 'package:mornye/screens/recognition/desk/desk_cell.dart';
import 'package:mornye/screens/recognition/desk/desk_layout.dart';
import 'package:mornye/screens/recognition/desk/desk_row.dart' show coverEdgeOn;
import 'package:mornye/screens/recognition/desk/desk_words.dart';
import 'package:mornye/screens/recognition/recognition_flow.dart';
import 'package:mornye/screens/recognition/recognition_parts.dart';
import 'package:mornye/screens/recognition/recognition_stage.dart';
import 'package:mornye/screens/recognition/recognition_swaps.dart';
import 'package:mornye/widgets/app_icon.dart';
import 'package:mornye/widgets/app_icon_button.dart';
import 'package:mornye/widgets/desktop/control_cursor.dart';
import 'package:mornye/widgets/desktop/list_tab_stop.dart';

/// Every identified song in lines, those of a day beside its name.
class DeskWallPlaces {
  factory DeskWallPlaces(
    BuildContext context,
    DeskLayout layout,
    List<RecognizedSong> songs,
  ) {
    final narrow = layout.isNarrow;
    final text = MediaQuery.textScalerOf(context).scale(100) / 100;
    final days = narrow ? 0.0 : math.max(128.0, 100 * text + 28);
    final width = layout.end - layout.start - days;
    final columns = narrow
        ? math.max(2, (width / 116).floor())
        : math.max(1, (width / 138).floor());
    final cell = narrow ? width / columns : 138.0;
    final lines = <(String?, List<RecognizedSong>)>[];
    for (final (day, songs) in songsByDay(context, songs)) {
      for (var i = 0; i < songs.length; i += columns) {
        lines.add((
          i == 0 ? day : null,
          songs.sublist(i, math.min(songs.length, i + columns)),
        ));
      }
    }
    return DeskWallPlaces._(
      lines: lines,
      days: days,
      cell: cell,
      radius: narrow ? math.min(42, cell / 2 - 8) : 46,
      names: 34 * text + 8,
    );
  }

  const DeskWallPlaces._({
    required this.lines,
    required this.days,
    required this.cell,
    required this.radius,
    required this.names,
  });

  /// The songs of each line, under the name of the day that begins there.
  final List<(String?, List<RecognizedSong>)> lines;

  /// The room for the names of the days, none when they stand above.
  final double days;
  final double cell;
  final double radius;

  /// The room for the names under a song.
  final double names;

  /// The song [x] to the side and [y] lines away from [from].
  RecognizedSong? beside(String from, int x, int y) {
    if (x != 0) {
      final all = [for (final (_, songs) in lines) ...songs];
      final index = all.indexWhere((song) => song.historyKey == from) + x;
      return all.elementAtOrNull(math.max(0, index));
    }
    for (final (index, (_, songs)) in lines.indexed) {
      final column = songs.indexWhere((song) => song.historyKey == from);
      if (column < 0) continue;
      if (index + y < 0 || index + y >= lines.length) return null;
      final next = lines[index + y].$2;
      return next[math.min(column, next.length - 1)];
    }
    return null;
  }
}

/// The heading over the list, a button that clears it, and one that listens.
class DeskWallHead extends StatelessWidget {
  const DeskWallHead({
    super.key,
    required this.layout,
    required this.wait,
    required this.onClear,
    required this.onListen,
    required this.onHover,
  });

  final DeskLayout layout;
  final double wait;
  final VoidCallback onClear;
  final VoidCallback onListen;

  /// The pointer is over the shape, which the page draws.
  final ValueChanged<bool> onHover;

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final narrow = layout.isNarrow;
    return Stack(
      children: [
        PositionedDirectional(
          start: narrow ? 58 : layout.start,
          end: layout.size.width - layout.end + 108,
          top: layout.barMiddle - 20,
          height: 40,
          child: Align(
            alignment: AlignmentDirectional.centerStart,
            child: RecognitionRise(
              delay: wait,
              distance: 14,
              child: Semantics(
                header: true,
                child: FittedBox(
                  fit: BoxFit.scaleDown,
                  alignment: AlignmentDirectional.centerStart,
                  child: Text(
                    l10n.recognizeHistory,
                    maxLines: 1,
                    style: deskTitleStyle(
                      context,
                      narrow ? 22 : 30,
                    ).copyWith(color: Theme.of(context).colorScheme.onSurface),
                  ),
                ),
              ),
            ),
          ),
        ),
        PositionedDirectional(
          end: layout.size.width - layout.end + 60,
          top: layout.barMiddle - 20,
          width: 40,
          height: 40,
          child: RecognitionRise(
            delay: wait,
            distance: 0,
            child: AppIconButton(
              tooltip: l10n.recognizeClearHistory,
              padding: const EdgeInsets.all(8),
              constraints: const BoxConstraints.tightFor(width: 40, height: 40),
              icon: const AppIcon.adaptive(Icons.delete_sweep_outlined),
              onPressed: onClear,
            ),
          ),
        ),
        Positioned.fromRect(
          rect: Rect.fromCircle(
            center: layout.parked.middle,
            radius: layout.parked.radius,
          ),
          child: Tooltip(
            message: l10n.desktopShortcutTooltip(
              l10n.recognizeStartListening,
              DeskKey.space.label,
            ),
            excludeFromSemantics: true,
            child: Semantics(
              button: true,
              label: l10n.recognizeStartListening,
              child: InkWell(
                customBorder: const CircleBorder(),
                mouseCursor: controlCursor(context),
                overlayColor: const WidgetStatePropertyAll(Colors.transparent),
                splashFactory: NoSplash.splashFactory,
                onHover: onHover,
                onTap: onListen,
              ),
            ),
          ),
        ),
      ],
    );
  }
}

/// The list under [DeskWallHead].
class DeskWall extends StatelessWidget {
  const DeskWall({
    super.key,
    required this.layout,
    required this.stage,
    required this.songs,
    required this.keys,
    required this.actions,
    required this.offset,
    required this.onMoved,
    required this.wait,
    required this.rises,
  });

  final DeskLayout layout;
  final RecognitionStage stage;
  final List<RecognizedSong> songs;
  final DeskSongKeys keys;
  final DeskSongActions actions;
  final double offset;
  final ValueChanged<double> onMoved;

  /// Seconds until the words come in.
  final double wait;

  /// Whether the page is still on its way in.
  final bool rises;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final places = DeskWallPlaces(context, layout, songs);
    final edge = coverEdgeOn(scheme.brightness == Brightness.dark);
    final side = layout.start;
    final starts = <int>[];
    var count = 0;
    for (final (_, songs) in places.lines) {
      starts.add(count);
      count += songs.length;
    }
    return ListTabStop(
      itemOf: DeskSongCell.of,
      entry: () => null,
      child: RecognitionWallScroll(
        offset: offset,
        onMoved: onMoved,
        slivers: [
          SliverPadding(
            padding: EdgeInsets.only(
              top: 14,
              bottom: layout.size.height - layout.bar + 24,
            ),
            sliver: SliverList.builder(
              itemCount: places.lines.length,
              itemBuilder: (context, index) {
                final (day, songs) = places.lines[index];
                final name = day == null
                    ? null
                    : RecognitionRise(
                        delay: wait,
                        distance: 14,
                        child: Semantics(
                          header: true,
                          child: Text(
                            day,
                            style: TextStyle(
                              fontSize: 16,
                              height: 1.5,
                              fontWeight: FontWeight.w600,
                              color: scheme.onSurface,
                            ),
                          ),
                        ),
                      );
                final line = Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    for (final (column, song) in songs.indexed)
                      SizedBox(
                        width: places.cell,
                        child: Align(
                          alignment: layout.isNarrow
                              ? Alignment.topCenter
                              : AlignmentDirectional.topStart,
                          child: _cell(
                            context,
                            places,
                            song,
                            edge,
                            math.min(.42, (starts[index] + column) * .022),
                          ),
                        ),
                      ),
                  ],
                );
                return Padding(
                  key: ValueKey((day, songs.first.historyKey)),
                  padding: EdgeInsetsDirectional.only(
                    start: side,
                    end: layout.size.width - layout.end,
                    top: index > 0 && day != null ? 26 : 0,
                    bottom: 20,
                  ),
                  child: places.days == 0
                      ? Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          spacing: 10,
                          children: [?name, line],
                        )
                      : Row(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            SizedBox(
                              width: places.days,
                              child: Padding(
                                padding: EdgeInsetsDirectional.only(
                                  top: places.radius - 12,
                                  end: 16,
                                ),
                                child: name,
                              ),
                            ),
                            Expanded(child: line),
                          ],
                        ),
                );
              },
            ),
          ),
        ],
      ),
    );
  }

  Widget _cell(
    BuildContext context,
    DeskWallPlaces places,
    RecognizedSong song,
    Color edge,
    double after,
  ) {
    final scheme = Theme.of(context).colorScheme;
    final width = math.min(places.cell - 6, 122.0);
    // The names are wider than the cover and stand under its middle.
    final reach = math.max(0.0, (width - places.radius * 2) / 2);
    TextStyle style(double size, FontWeight weight, Color color) => TextStyle(
      fontSize: size,
      height: 17 / 13.5,
      fontWeight: weight,
      color: color,
    );
    return SizedBox(
      width: places.radius * 2,
      height: places.radius * 2 + places.names,
      child: Stack(
        clipBehavior: Clip.none,
        children: [
          DeskSongCell(
            stage: stage,
            song: song,
            seat: (RecognitionPage.wall, song.historyKey),
            radius: places.radius,
            keys: keys,
            actions: actions,
            edge: edge,
            delay: rises ? after : null,
          ),
          Positioned(
            left: -reach,
            right: -reach,
            top: places.radius * 2 + 8,
            child: IgnorePointer(
              child: ExcludeSemantics(
                child: RecognitionRise(
                  delay: rises ? math.max(wait, after + .08) : 0,
                  distance: 10,
                  child: Column(
                    children: [
                      Text(
                        song.title,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        textAlign: TextAlign.center,
                        style: style(13.5, FontWeight.w600, scheme.onSurface),
                      ),
                      Text(
                        song.artist,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        textAlign: TextAlign.center,
                        style: style(
                          13,
                          FontWeight.w400,
                          scheme.onSurfaceVariant,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}
