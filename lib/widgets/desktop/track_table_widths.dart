part of 'track_table.dart';

/// Both the header and every visible row use the same resolved widths.
/// Shrinking the pane never writes the narrower values to preferences.
class _TableWidths {
  _TableWidths._(
    this.columns,
    this.striped,
    this.inset,
    this.available,
    this.widths,
    Map<String, double> preferred, {
    this.titleMinimum = 112,
  }) {
    for (final (i, column) in columns.indexed) {
      widths[i] = constrain(i, preferred[column.name] ?? widths[i]);
    }
    // Give the most recently adjusted divider priority. Take space from
    // the end first so columns to the left stay put during a drag.
    var excess = widths.fold(0.0, (a, b) => a + b) - available;
    if (excess <= 0) return;
    final active = preferred.keys.lastOrNull;
    for (var i = columns.length - 1; i >= 0; i--) {
      if (columns[i].name == active) continue;
      final take = math.min(excess, widths[i] - minimum(columns[i]));
      widths[i] -= take;
      excess -= take;
      if (excess <= 0) break;
    }
  }

  factory _TableWidths.library(
    List<TrackTableColumn> columns,
    double extent,
    Map<String, double> preferred,
  ) => _TableWidths._(
    columns,
    true,
    TrackTableLayout.libraryGutter,
    extent - TrackTableLayout.libraryGutter,
    TrackTableLayout.libraryWidths(columns, extent),
    preferred,
  );

  factory _TableWidths.plain(
    BuildContext context,
    List<TrackTableColumn> columns,
    double extent,
    Map<String, double> preferred, {
    required double trailing,
    required double titleMinimum,
  }) {
    final inset = context.tokens.gapXs * 2;
    final available =
        extent - 2 * inset - columns.length * TrackTableLayout.gap - trailing;
    var flexible = available;
    var totalFlex = 0;
    for (final column in columns) {
      flexible -= TrackTableLayout.width(column) ?? 0;
      totalFlex += TrackTableLayout.flex(column);
    }
    return _TableWidths._(
      columns,
      false,
      inset,
      available,
      [
        for (final column in columns)
          TrackTableLayout.width(column) ??
              flexible * TrackTableLayout.flex(column) / totalFlex,
      ],
      preferred,
      titleMinimum: titleMinimum,
    );
  }

  final List<TrackTableColumn> columns;
  final bool striped;
  final double inset;
  final double available;
  final List<double> widths;
  final double titleMinimum;

  double minimum(TrackTableColumn column) => switch (column) {
    TrackTableColumn.favorite => TrackTableLayout.libraryWidth(column),
    TrackTableColumn.title when !striped => titleMinimum,
    _ => TrackTableLayout.libraryMinTextWidth,
  };

  double constrain(int index, double width) {
    var room = available;
    for (final (i, column) in columns.indexed) {
      if (index != i) room -= minimum(column);
    }
    final min = minimum(columns[index]);
    return width.clamp(min, math.max(min, room));
  }

  double divider(int index) {
    var start = inset;
    for (var i = 0; i <= index; i++) {
      start += widths[i];
    }
    return striped ? start : start + (index + 0.5) * TrackTableLayout.gap;
  }
}

/// Keep divider gestures separate from the sort targets beneath them.
class _AdjustableHeader extends StatefulWidget {
  const _AdjustableHeader({
    required this.preferences,
    required this.widths,
    required this.rows,
    required this.onContextMenu,
    required this.child,
  });

  final DesktopTableWidths preferences;
  final _TableWidths widths;
  final List<TrackTableRow> Function() rows;
  final void Function(Offset, VoidCallback, VoidCallback) onContextMenu;
  final Widget child;

  @override
  State<_AdjustableHeader> createState() => _AdjustableHeaderState();
}

class _AdjustableHeaderState extends State<_AdjustableHeader> {
  double _dragOrigin = 0;
  double _initialWidth = 0;

  // The divider moves under the pointer, so the window's position is read,
  // in the columns' units.
  double _pointerX(Offset window) =>
      AdaptiveUiScale.fromWindow(context, window).dx;

  void _fit([int? index]) {
    if (!mounted) return;
    final layout = widget.widths;
    final preferences = widget.preferences;
    final next = {...preferences.value};
    final rows = widget.rows();
    final theme = Theme.of(context).textTheme;
    final striped = layout.striped;
    final heading = striped
        ? theme.bodySmall?.copyWith(fontSize: 12, fontWeight: FontWeight.w700)
        : theme.labelMedium?.copyWith(fontWeight: FontWeight.w600);
    final body = striped
        ? theme.bodyMedium?.copyWith(fontSize: 13)
        : theme.bodyMedium;
    final painter = TextPainter(
      textDirection: Directionality.of(context),
      textScaler: MediaQuery.textScalerOf(context),
      maxLines: 1,
    );
    double measure(String text, TextStyle? style) {
      painter.text = TextSpan(text: text, style: style);
      painter.layout();
      return painter.width.ceilToDouble();
    }

    // Evenly sample loaded pages. Sizing a column never starts a DB read.
    final count = math.min(96, rows.length);
    for (final (i, column) in layout.columns.indexed) {
      if (index != null && index != i) continue;
      var width = column == TrackTableColumn.favorite
          ? layout.minimum(column)
          : measure(trackTableColumnLabel(context, column), heading) +
                (striped ? 27 : 18);
      for (var n = 0; n < count; n++) {
        final row = rows[n * (rows.length - 1) ~/ math.max(1, count - 1)];
        final text = switch (column) {
          TrackTableColumn.number => row.number?.toString(),
          TrackTableColumn.title => row.title,
          TrackTableColumn.artist => row.displayArtist,
          TrackTableColumn.album => row.album,
          TrackTableColumn.genre => row.genre,
          TrackTableColumn.favorite => null,
          TrackTableColumn.quality => row.quality,
          TrackTableColumn.duration => row.displayDuration,
        };
        if (text == null || text.isEmpty) continue;
        var extra = striped ? 11.0 : 2.0;
        final title = column == TrackTableColumn.title;
        if (title && striped) {
          extra += TrackTableLayout.libraryMore + (row.explicit ? 15 : 0);
        } else if (title) {
          if (row.leading != null) extra += 32 + 10;
          if (row.titleTrailing != null) {
            extra += context.tokens.minTouchTarget + 6;
          }
        }
        final style = title && !striped
            ? body?.copyWith(fontWeight: FontWeight.w500)
            : body;
        width = math.max(width, measure(text, style) + extra);
      }
      next.remove(column.name);
      next[column.name] = layout.constrain(i, width);
    }
    painter.dispose();
    preferences.value = next;
    preferences.save();
  }

  @override
  Widget build(BuildContext context) {
    final layout = widget.widths;
    final preferences = widget.preferences;
    final direction = Directionality.of(context) == TextDirection.rtl ? -1 : 1;
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onSecondaryTapUp: (details) =>
          widget.onContextMenu(details.globalPosition, _fit, preferences.reset),
      child: Stack(
        fit: StackFit.expand,
        children: [
          widget.child,
          for (final (i, column) in layout.columns.indexed)
            PositionedDirectional(
              key: ValueKey('resize-${column.name}'),
              start: layout.divider(i) - 4,
              width: 8,
              top: 0,
              bottom: 0,
              child: MouseRegion(
                cursor: SystemMouseCursors.resizeColumn,
                child: GestureDetector(
                  behavior: HitTestBehavior.opaque,
                  dragStartBehavior: DragStartBehavior.down,
                  onHorizontalDragStart: (details) {
                    _dragOrigin = _pointerX(details.globalPosition);
                    _initialWidth = layout.widths[i];
                  },
                  onHorizontalDragUpdate: (details) {
                    final delta =
                        (_pointerX(details.globalPosition) - _dragOrigin) *
                        direction;
                    final next = {...preferences.value}..remove(column.name);
                    next[column.name] = layout.constrain(
                      i,
                      _initialWidth + delta,
                    );
                    preferences.value = next;
                  },
                  onHorizontalDragEnd: (_) => preferences.save(),
                  onDoubleTap: () => _fit(i),
                  child: layout.striped
                      ? null
                      : Center(
                          child: Container(
                            width: 1,
                            height: 16,
                            color: Theme.of(context).colorScheme.outlineVariant,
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
