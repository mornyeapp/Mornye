import 'package:material_ui/material_ui.dart';
import 'package:mornye/utils/adaptive_layout.dart' show PageColumn;
import 'package:mornye/utils/desktop_platform.dart';
import 'package:mornye/widgets/collection_hero/hero_scope.dart';

/// How wide a tablet's collection page draws its songs, or null where the
/// rows keep to their title: on a phone, in other lists and in a computer's
/// table.
double? songColumnsWidth(BuildContext context) {
  if (isDesktopPlatform || !PageColumn.within(context)) return null;
  final width = MediaQuery.widthOf(context);
  return switch (collectionFormOf(context)) {
    CollectionForm.side => width - 2 * CollectionColumns.marginOf(context),
    CollectionForm.pane => () {
      final columns = CollectionColumns.of(context);
      return width - columns.songs - columns.end;
    }(),
    CollectionForm.over || null => null,
  };
}

/// What a song's row on a tablet says between its title and its button: its
/// album, or its quality on an album's page, and its length.
class SongColumns extends StatelessWidget {
  const SongColumns._({
    required this.detail,
    required this.detailWidth,
    required this.time,
  });

  /// Null where the rows have no columns; see [songColumnsWidth].
  static Widget? of(
    BuildContext context, {
    String? album,
    String? quality,
    String? time,
  }) {
    final width = songColumnsWidth(context);
    if (width == null) return null;
    final detail = album ?? quality;
    final shown = detail != null && width >= _detailFrom;
    if (!shown && time == null) return null;
    return SongColumns._(
      detail: shown ? detail : null,
      detailWidth: album == null ? 104 : width * 0.26,
      time: time,
    );
  }

  /// The narrowest list whose titles have room beside a second column.
  static const _detailFrom = 500.0;

  final String? detail;
  final double detailWidth;
  final String? time;

  @override
  Widget build(BuildContext context) => Row(
    mainAxisSize: MainAxisSize.min,
    children: [
      if (detail case final detail?)
        SizedBox(width: detailWidth, child: Text(detail)),
      if (time case final time?)
        SizedBox(
          width: MediaQuery.textScalerOf(context).scale(48),
          child: Text(
            time,
            textAlign: TextAlign.end,
            style: const TextStyle(
              fontFeatures: [FontFeature.tabularFigures()],
            ),
          ),
        ),
    ],
  );
}
