import 'dart:math' as math;
import 'dart:ui' show lerpDouble;

import 'package:flutter/foundation.dart' show listEquals, mapEquals;
import 'package:material_ui/material_ui.dart';
import 'package:mornye/models/settings.dart';
import 'package:mornye/models/track.dart';
import 'package:mornye/widgets/app_icon.dart';
import 'package:mornye/widgets/settings_previews.dart';

/// What a line of a [FolderTreePreview] stands for.
enum FolderTreeKind { folder, song, image, video }

/// A file a [FolderTreePreview] places, inside [folders] from the top.
@immutable
class FolderTreeFile {
  const FolderTreeFile({
    required this.id,
    required this.name,
    this.folders = const [],
    this.kind = FolderTreeKind.song,
  });

  /// Which sample this is, so it slides to its new place when the rules move
  /// it instead of fading out and in.
  final String id;
  final String name;
  final List<String> folders;
  final FolderTreeKind kind;
}

@immutable
class _TreeLine {
  const _TreeLine({
    required this.label,
    required this.kind,
    required this.row,
    required this.depth,
    required this.shown,
  });

  final String label;
  final FolderTreeKind kind;
  final double row;
  final double depth;
  final double shown;

  @override
  bool operator ==(Object other) =>
      other is _TreeLine &&
      other.label == label &&
      other.kind == kind &&
      other.row == row &&
      other.depth == depth &&
      other.shown == shown;

  @override
  int get hashCode => Object.hash(label, kind, row, depth, shown);
}

class _TreeNode {
  _TreeNode(this.label, this.kind, [this.file]);

  final String label;
  final FolderTreeKind kind;
  final String? file;
  final children = <_TreeNode>[];
}

/// The lines of a folder tree at one moment of its motion.
@immutable
class _TreeFrame {
  const _TreeFrame(this.lines, this.count);

  final Map<String, _TreeLine> lines;

  /// How many lines the tree takes, eased while lines come and go.
  final double count;

  factory _TreeFrame.of(List<FolderTreeFile> files) {
    final root = _TreeNode('', FolderTreeKind.folder);
    for (final file in files) {
      var node = root;
      for (final folder in file.folders) {
        final parent = node;
        node = parent.children.firstWhere(
          (child) => child.file == null && child.label == folder,
          orElse: () {
            final child = _TreeNode(folder, FolderTreeKind.folder);
            parent.children.add(child);
            return child;
          },
        );
      }
      node.children.add(_TreeNode(file.name, file.kind, file.id));
    }
    final lines = <String, _TreeLine>{};
    final seen = <String, int>{};
    var row = 0;
    void visit(_TreeNode node, int depth) {
      for (final child in node.children) {
        // A folder keeps its place by name, so one added above it moves it
        // rather than replacing it.
        final id = child.file != null
            ? '${child.file}:${child.label}'
            : 'folder:${child.label}#${seen.update(child.label, (n) => n + 1, ifAbsent: () => 0)}';
        lines[id] = _TreeLine(
          label: child.label,
          kind: child.kind,
          row: (row++).toDouble(),
          depth: depth.toDouble(),
          shown: 1,
        );
        visit(child, depth + 1);
      }
    }

    visit(root, 0);
    return _TreeFrame(lines, row.toDouble());
  }

  static _TreeFrame lerp(_TreeFrame a, _TreeFrame b, double t) {
    final count = lerpDouble(a.count, b.count, t)!;
    bool shared(String id) =>
        a.lines.containsKey(id) && b.lines.containsKey(id);
    double now(String id) => lerpDouble(a.lines[id]!.row, b.lines[id]!.row, t)!;
    // A line in one frame only stays between the lines around it that are
    // in both, so lines open and close like a list and never cross.
    double between(_TreeFrame frame, String id) {
      final row = frame.lines[id]!.row;
      var before = -1.0, after = frame.count;
      var beforeNow = -1.0, afterNow = count;
      for (final MapEntry(:key, :value) in frame.lines.entries) {
        if (!shared(key)) continue;
        if (value.row < row && value.row > before) {
          before = value.row;
          beforeNow = now(key);
        } else if (value.row > row && value.row < after) {
          after = value.row;
          afterNow = now(key);
        }
      }
      final share = (row - before) / math.max(after - before, 1e-6);
      return beforeNow + share * (afterNow - beforeNow);
    }

    final lines = <String, _TreeLine>{};
    for (final id in {...a.lines.keys, ...b.lines.keys}) {
      final from = a.lines[id];
      final to = b.lines[id];
      final _TreeLine line;
      if (from != null && to != null) {
        line = _TreeLine(
          label: to.label,
          kind: to.kind,
          row: now(id),
          depth: lerpDouble(from.depth, to.depth, t)!,
          shown: lerpDouble(from.shown, to.shown, t)!,
        );
      } else {
        final kept = from ?? to!;
        // Squeezed lines stay faint until they have room.
        final shown = from != null ? 1 - t / 0.7 : (t - 0.3) / 0.7;
        line = _TreeLine(
          label: kept.label,
          kind: kept.kind,
          row: between(from != null ? a : b, id),
          depth: kept.depth,
          shown: kept.shown * shown.clamp(0.0, 1.0),
        );
      }
      if (line.shown > 0.001) lines[id] = line;
    }
    return _TreeFrame(lines, count);
  }

  // Equal frames keep the motion from starting over on every build.
  @override
  bool operator ==(Object other) =>
      other is _TreeFrame &&
      other.count == count &&
      mapEquals(other.lines, lines);

  @override
  int get hashCode => Object.hash(count, Object.hashAll(lines.keys));
}

/// The height of one line in the drawings of this file.
const double _line = 20;

/// Files and their folders, a line each across the width with a file's size
/// at the end. Lines slide when the rules change; the box follows them.
class FolderTreePreview extends StatelessWidget {
  const FolderTreePreview({
    super.key,
    required this.files,
    this.ready = true,
    this.maxHeight = 160,
  });

  final List<FolderTreeFile> files;

  /// False while the sample names are made: the box keeps its height and
  /// stays blank, so the drawing opens at rest instead of growing in.
  final bool ready;

  /// The tallest the box grows; more lines than fit get shorter. Eight
  /// lines keep their full height, the most a preset layout makes but one.
  final double maxHeight;

  double _height(double count) => math.min(maxHeight, _line * count);

  @override
  Widget build(BuildContext context) {
    final frame = _TreeFrame.of(files);
    if (!ready) {
      return SettingsPreviewRow(
        height: _height(frame.count),
        child: const SizedBox.shrink(),
      );
    }
    return SettingsPreviewMotion<_TreeFrame>(
      value: frame,
      lerp: _TreeFrame.lerp,
      builder: (context, frame) {
        final height = _height(frame.count);
        return SettingsPreviewRow(
          height: height,
          child: _TreeLines(
            frame: frame,
            line: frame.count > 0 ? height / frame.count : _line,
          ),
        );
      },
    );
  }
}

class _TreeLines extends StatelessWidget {
  const _TreeLines({required this.frame, required this.line});

  final _TreeFrame frame;
  final double line;

  static IconData _icon(FolderTreeKind kind) => switch (kind) {
    FolderTreeKind.folder => Icons.folder_rounded,
    FolderTreeKind.song => Icons.music_note_rounded,
    FolderTreeKind.image => Icons.image_outlined,
    FolderTreeKind.video => Icons.movie_outlined,
  };

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;
    final style = theme.textTheme.bodySmall!.copyWith(
      fontSize: line * 0.7,
      height: 1,
      color: colorScheme.onSurface,
    );
    return Stack(
      clipBehavior: Clip.none,
      children: [
        for (final entry in frame.lines.values)
          PositionedDirectional(
            start: entry.depth * line * 0.95,
            end: 0,
            top: entry.row * line,
            height: line,
            child: Opacity(
              opacity: entry.shown.clamp(0.0, 1.0),
              child: Row(
                children: [
                  AppIcon(
                    _icon(entry.kind),
                    size: line * 0.78,
                    color: entry.kind == FolderTreeKind.folder
                        ? colorScheme.primary
                        : colorScheme.onSurfaceVariant,
                  ),
                  SizedBox(width: line * 0.35),
                  Expanded(
                    child: Text(
                      entry.label,
                      maxLines: 1,
                      softWrap: false,
                      overflow: TextOverflow.ellipsis,
                      textScaler: TextScaler.noScaling,
                      style: entry.kind == FolderTreeKind.folder
                          ? style.copyWith(fontWeight: FontWeight.w600)
                          : style,
                    ),
                  ),
                  // A file's size, where a file manager lists it.
                  if (entry.kind != FolderTreeKind.folder) ...[
                    SizedBox(width: line * 0.6),
                    Container(
                      width: line * 1.4,
                      height: line * 0.26,
                      decoration: BoxDecoration(
                        color: colorScheme.outlineVariant,
                        borderRadius: BorderRadius.circular(line),
                      ),
                    ),
                  ],
                ],
              ),
            ),
          ),
      ],
    );
  }
}

/// The preset download folders of [track], as `relativeOutputDirFor` plans
/// them (a test holds the two together). Custom templates are the caller's.
List<String> filesPreviewFolders(
  Track track,
  AppSettings settings, {
  String? playlistName,
}) {
  final organization = settings.folderOrganization;
  final hasPlaylist = playlistName != null && playlistName.isNotEmpty;
  final playlist =
      settings.createPlaylistFolder && organization != 'playlist' && hasPlaylist
      ? [playlistName]
      : const <String>[];
  final artist = filesPreviewFolderArtist(track, settings);
  final album = track.albumName;
  if (settings.separateSingles) {
    final structure = settings.albumFolderStructure;
    if (filesPreviewIsSingle(track)) {
      return [
        ...playlist,
        ...switch (structure) {
          'artist_album_singles' => [artist, 'Singles'],
          'artist_album_flat' => [artist],
          _ => ['Singles'],
        },
      ];
    }
    final year = RegExp(r'^(\d{4})').firstMatch(track.releaseDate ?? '')?[1];
    final yearAlbum = year != null ? '[$year] $album' : album;
    return [
      ...playlist,
      ...switch (structure) {
        'artist_album_singles' || 'artist_album_flat' => [artist, album],
        'album_only' => ['Albums', album],
        'artist_year_album' => ['Albums', artist, yearAlbum],
        'year_album' => ['Albums', yearAlbum],
        _ => ['Albums', artist, album],
      },
    ];
  }
  return switch (organization) {
    'playlist' => hasPlaylist ? [playlistName] : const [],
    'artist' => [...playlist, artist],
    'album' => [...playlist, album],
    'artist_album' => [...playlist, artist, album],
    _ => playlist,
  };
}

/// Whether the download rules treat [track] as a single or an EP.
bool filesPreviewIsSingle(Track track) {
  if (track.isSingle) return true;
  final type = track.albumType?.trim().toLowerCase() ?? '';
  if (type.isNotEmpty) return false;
  if (track.totalTracks == 1) return true;
  final album = track.albumName.trim().toLowerCase();
  if (album == 'single' || album == 'singles') {
    return track.totalTracks == null || track.totalTracks! <= 2;
  }
  return false;
}

final _featuredArtist = RegExp(
  r'\s*[,;]\s*|\s+(?:feat\.?|ft\.?|featuring|with|x)\s+',
  caseSensitive: false,
);

/// The artist name a folder takes for [track] under the artist filters.
String filesPreviewFolderArtist(Track track, AppSettings settings) {
  final albumArtist = track.albumArtist?.trim();
  final useAlbumArtist = settings.useAlbumArtistForFolders;
  final hasAlbumArtist = albumArtist != null && albumArtist.isNotEmpty;
  var artist = useAlbumArtist && hasAlbumArtist
      ? albumArtist
      : track.artistName;
  if (settings.usePrimaryArtistOnly ||
      (useAlbumArtist &&
          settings.filterContributingArtistsInAlbumArtist &&
          hasAlbumArtist)) {
    final match = _featuredArtist.firstMatch(artist);
    if (match != null && match.start > 0) {
      artist = artist.substring(0, match.start).trim();
    }
  }
  return artist;
}

/// An artist tag and the folder named from it: the part the filters drop
/// folds away.
class ArtistFolderPreview extends StatelessWidget {
  const ArtistFolderPreview({
    super.key,
    required this.tag,
    required this.folder,
  });

  /// The artist tag of the sample song.
  final String tag;

  /// The folder name the rules give it, the start of [tag] or all of it.
  final String folder;

  /// The height the drawing takes: two lines and the arrow between them.
  static const height = _line * 2 + _line * 0.8;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;
    final kept = tag.startsWith(folder) ? folder : tag;
    final dropped = tag.substring(kept.length);
    final style = theme.textTheme.bodySmall!.copyWith(
      fontSize: _line * 0.7,
      height: 1,
      color: colorScheme.onSurface,
    );
    Widget line(IconData icon, Color iconColor, List<Widget> text) => SizedBox(
      height: _line,
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          AppIcon(icon, size: _line * 0.78, color: iconColor),
          const SizedBox(width: _line * 0.35),
          ...text,
        ],
      ),
    );
    // The tag above, the folder made from it below, both centred.
    return SettingsPreviewMotion<double>(
      value: dropped.isEmpty || kept == tag ? 0 : 1,
      lerp: (a, b, t) => lerpDouble(a, b, t)!,
      builder: (context, folded) => Column(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          line(Icons.music_note_rounded, colorScheme.onSurfaceVariant, [
            Flexible(
              child: Text(
                tag,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                textScaler: TextScaler.noScaling,
                style: style,
              ),
            ),
          ]),
          AppIcon(
            Icons.arrow_downward_rounded,
            size: _line * 0.8,
            color: colorScheme.onSurfaceVariant,
          ),
          line(Icons.folder_rounded, colorScheme.primary, [
            Flexible(
              child: Text(
                kept,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                textScaler: TextScaler.noScaling,
                style: style.copyWith(fontWeight: FontWeight.w600),
              ),
            ),
            if (dropped.isNotEmpty)
              Flexible(
                child: ClipRect(
                  child: Align(
                    alignment: AlignmentDirectional.centerStart,
                    widthFactor: 1 - folded,
                    child: Opacity(
                      opacity: 1 - folded,
                      child: Text(
                        dropped,
                        maxLines: 1,
                        softWrap: false,
                        overflow: TextOverflow.fade,
                        textScaler: TextScaler.noScaling,
                        style: style.copyWith(fontWeight: FontWeight.w600),
                      ),
                    ),
                  ),
                ),
              ),
          ]),
        ],
      ),
    );
  }
}

List<double> _lerpList(List<double> a, List<double> b, double t) => [
  for (var i = 0; i < b.length; i++)
    lerpDouble(i < a.length ? a[i] : 0, b[i], t)!,
];

/// Several levels from 0 to 1 that move together.
@immutable
class _Levels {
  const _Levels(this.values);

  final List<double> values;

  double operator [](int index) => values[index];

  static _Levels lerp(_Levels a, _Levels b, double t) =>
      _Levels(_lerpList(a.values, b.values, t));

  @override
  bool operator ==(Object other) =>
      other is _Levels && listEquals(other.values, values);

  @override
  int get hashCode => Object.hashAll(values);
}

/// A backup file with one tile per kind of data, lit when the backup takes
/// it. The credentials tile is there only while [secretsShown].
class BackupContentsPreview extends StatelessWidget {
  const BackupContentsPreview({
    super.key,
    required this.settings,
    required this.history,
    required this.collections,
    required this.listening,
    required this.learning,
    required this.extensions,
    required this.secrets,
    this.secretsShown = true,
  });

  final bool settings;
  final bool history;
  final bool collections;
  final bool listening;
  final bool learning;
  final bool extensions;
  final bool secrets;

  /// Whether credentials can be backed up at all: false with no extension.
  final bool secretsShown;

  static const _tile = 34.0;

  /// The height the drawing takes at its widest.
  static const height = _tile + 28;

  static const _icons = [
    Icons.settings_outlined,
    Icons.history,
    Icons.library_music_outlined,
    Icons.podcasts,
    Icons.auto_awesome_outlined,
    Icons.extension_outlined,
    Icons.vpn_key_outlined,
  ];

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    double on(bool value) => value ? 1 : 0;
    return SettingsPreviewMotion<_Levels>(
      value: _Levels([
        on(settings),
        on(history),
        on(collections),
        on(listening),
        on(learning),
        on(extensions),
        on(extensions && secrets),
        // How much room the credentials tile takes.
        on(secretsShown && extensions),
      ]),
      lerp: _Levels.lerp,
      builder: (context, lit) => LayoutBuilder(
        builder: (context, constraints) {
          const gap = 8.0;
          const pad = 14.0;
          const fold = 14.0;
          // The same room both sides, clear of the folded corner.
          const side = pad + fold;
          final room = lit[7];
          final tiles = 6 + room;
          final inner = constraints.maxWidth - side * 2;
          // Tiles shrink to fit a narrow phone rather than overflow.
          final tile = math.min(_tile, (inner - gap * (tiles - 1)) / tiles);
          final width = tiles * tile + (tiles - 1) * gap + side * 2;
          return Center(
            child: CustomPaint(
              painter: _DocumentPainter(
                outline: colorScheme.outlineVariant,
                fold: fold,
              ),
              child: SizedBox(
                width: width,
                height: tile + pad * 2,
                child: Padding(
                  padding: const EdgeInsets.symmetric(
                    horizontal: side,
                    vertical: pad,
                  ),
                  child: Row(
                    children: [
                      for (var i = 0; i < _icons.length; i++)
                        if (i < 6 || room > 0.01)
                          _BackupTile(
                            icon: _icons[i],
                            lit: lit[i],
                            size: tile,
                            // The credentials tile grows in with its room.
                            room: i == 6 ? room : 1,
                            gap: i == 0 ? 0 : gap,
                            colorScheme: colorScheme,
                          ),
                    ],
                  ),
                ),
              ),
            ),
          );
        },
      ),
    );
  }
}

class _BackupTile extends StatelessWidget {
  const _BackupTile({
    required this.icon,
    required this.lit,
    required this.size,
    required this.room,
    required this.gap,
    required this.colorScheme,
  });

  final IconData icon;
  final double lit;
  final double size;
  final double room;
  final double gap;
  final ColorScheme colorScheme;

  @override
  Widget build(BuildContext context) => SizedBox(
    width: (size + gap) * room,
    child: ClipRect(
      child: OverflowBox(
        alignment: AlignmentDirectional.centerStart,
        minWidth: size + gap,
        maxWidth: size + gap,
        child: Padding(
          padding: EdgeInsetsDirectional.only(start: gap),
          child: Opacity(
            opacity: room.clamp(0.0, 1.0),
            child: Container(
              width: size,
              height: size,
              decoration: BoxDecoration(
                color: Color.lerp(
                  colorScheme.surfaceContainerHighest,
                  colorScheme.primaryContainer,
                  lit,
                ),
                borderRadius: BorderRadius.circular(size * 0.3),
              ),
              child: AppIcon(
                icon,
                size: size * 0.55,
                color: Color.lerp(
                  colorScheme.onSurfaceVariant.withValues(alpha: 0.55),
                  colorScheme.primary,
                  lit,
                ),
              ),
            ),
          ),
        ),
      ),
    ),
  );
}

/// The outline of a page with its top corner folded down.
class _DocumentPainter extends CustomPainter {
  _DocumentPainter({required this.outline, required this.fold});

  final Color outline;
  final double fold;

  @override
  void paint(Canvas canvas, Size size) {
    const r = 10.0;
    final w = size.width;
    final h = size.height;
    final page = Path()
      ..moveTo(r, 0)
      ..lineTo(w - fold * 1.6, 0)
      ..lineTo(w, fold * 1.6)
      ..lineTo(w, h - r)
      ..arcToPoint(Offset(w - r, h), radius: const Radius.circular(r))
      ..lineTo(r, h)
      ..arcToPoint(Offset(0, h - r), radius: const Radius.circular(r))
      ..lineTo(0, r)
      ..arcToPoint(const Offset(r, 0), radius: const Radius.circular(r))
      ..close();
    canvas.drawPath(
      page,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.5
        ..color = outline,
    );
    canvas.drawPath(
      Path()
        ..moveTo(w - fold * 1.6, 0)
        ..lineTo(w - fold * 1.6, fold * 1.6)
        ..lineTo(w, fold * 1.6)
        ..close(),
      Paint()..color = outline,
    );
  }

  @override
  bool shouldRepaint(_DocumentPainter old) =>
      old.outline != outline || old.fold != fold;
}

/// Two weeks of days, today last, marked where an automatic backup is saved.
/// Marks past the newest [keep] stay faint: those backups are deleted.
class BackupRhythmPreview extends StatelessWidget {
  const BackupRhythmPreview({
    super.key,
    required this.on,
    required this.weekly,
    this.keep = 3,
  });

  final bool on;
  final bool weekly;
  final int keep;

  static const _days = 14;

  /// The height the two weeks take.
  static const height = _RhythmPainter.cell * 2 + _RhythmPainter.gap;

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    final marks = List<double>.filled(_days, 0);
    if (on) {
      var kept = 0;
      for (var day = _days - 1; day >= 0; day -= weekly ? 7 : 1) {
        marks[day] = kept++ < keep ? 1 : 0.22;
      }
    }
    return SettingsPreviewMotion<_Levels>(
      value: _Levels(marks),
      lerp: _Levels.lerp,
      builder: (context, values) => CustomPaint(
        size: Size.infinite,
        painter: _RhythmPainter(
          marks: values.values,
          rtl: Directionality.of(context) == TextDirection.rtl,
          day: colorScheme.outlineVariant,
          mark: colorScheme.primary,
          today: colorScheme.onSurface,
        ),
      ),
    );
  }
}

class _RhythmPainter extends CustomPainter {
  _RhythmPainter({
    required this.marks,
    required this.rtl,
    required this.day,
    required this.mark,
    required this.today,
  });

  static const cell = 24.0;
  static const gap = 6.0;

  final List<double> marks;
  final bool rtl;
  final Color day;
  final Color mark;
  final Color today;

  @override
  void paint(Canvas canvas, Size size) {
    final count = marks.length;
    const columns = 7;
    const width = cell * columns + gap * (columns - 1);
    final left = (size.width - width) / 2;
    final top = (size.height - (cell * 2 + gap)) / 2;
    for (var i = 0; i < count; i++) {
      final column = rtl ? columns - 1 - i % columns : i % columns;
      final rect = RRect.fromRectAndRadius(
        Rect.fromLTWH(
          left + column * (cell + gap),
          top + (i ~/ columns) * (cell + gap),
          cell,
          cell,
        ),
        Radius.circular(cell * 0.3),
      );
      canvas.drawRRect(
        rect.deflate(0.75),
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = 1.5
          ..color = i == count - 1 ? today : day,
      );
      final value = marks[i].clamp(0.0, 1.0);
      if (value > 0) {
        canvas.drawRRect(
          rect.deflate(3),
          Paint()..color = mark.withValues(alpha: mark.a * value),
        );
      }
    }
  }

  @override
  bool shouldRepaint(_RhythmPainter old) =>
      !listEquals(old.marks, marks) ||
      old.rtl != rtl ||
      old.day != day ||
      old.mark != mark ||
      old.today != today;
}

/// The levels of a [LinkDevicesPreview]: paired, connected, the other
/// device is a phone, this phone shows its songs, it shows this phone's.
extension on _Levels {
  double get paired => this[0];
  double get connected => this[1];
  double get otherIsPhone => this[2];
  double get phoneGets => this[3];
  double get otherGets => this[4];
}

/// This phone beside the other device, joined while they are connected.
/// Songs that come over the connection show in the other screen's list.
class LinkDevicesPreview extends StatelessWidget with SettingsMockup {
  const LinkDevicesPreview({
    super.key,
    required this.paired,
    required this.connected,
    required this.otherIsPhone,
    required this.phoneGets,
    required this.otherGets,
  });

  final bool paired;
  final bool connected;
  final bool otherIsPhone;

  /// This phone lists songs from the other device.
  final bool phoneGets;

  /// The other device lists songs from this phone.
  final bool otherGets;

  /// The height the drawing takes: the phone, top to bottom.
  static const height = 120.0;

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    double on(bool value) => value ? 1 : 0;
    return SettingsPreviewMotion<_Levels>(
      value: _Levels([
        on(paired),
        on(paired && connected),
        on(otherIsPhone),
        on(paired && phoneGets),
        on(paired && connected && otherGets),
      ]),
      lerp: _Levels.lerp,
      builder: (context, values) => CustomPaint(
        size: Size.infinite,
        painter: _LinkPainter(
          values: values,
          rtl: Directionality.of(context) == TextDirection.rtl,
          box: colorScheme.surfaceContainerHighest,
          frame: colorScheme.onSurfaceVariant,
          quiet: colorScheme.outlineVariant,
          link: colorScheme.primary,
          text: colorScheme.onSurface,
          tint: colorScheme.primaryContainer,
        ),
      ),
    );
  }
}

class _LinkPainter extends CustomPainter {
  _LinkPainter({
    required this.values,
    required this.rtl,
    required this.box,
    required this.frame,
    required this.quiet,
    required this.link,
    required this.text,
    required this.tint,
  });

  final _Levels values;
  final bool rtl;

  /// Rows, fields and bars on a screen.
  final Color box;
  final Color frame;
  final Color quiet;
  final Color link;
  final Color text;
  final Color tint;

  @override
  void paint(Canvas canvas, Size size) {
    final h = size.height;
    final phone = Size(h * 0.5, h);
    final computer = Size(h * 1.3, h * 0.76);
    final other = Size.lerp(computer, phone, values.otherIsPhone)!;
    const gap = 64.0;
    final total = phone.width + gap + other.width;
    var left = (size.width - total) / 2;
    canvas.save();
    if (rtl) {
      canvas.translate(size.width, 0);
      canvas.scale(-1, 1);
    }
    // A narrow cell beside the rows shrinks the pair from the centre.
    final fit = math.min(1.0, size.width / (total + 24));
    if (fit < 1) {
      canvas.translate(size.width / 2, h / 2);
      canvas.scale(fit);
      canvas.translate(-size.width / 2, -h / 2);
    }
    final mine = Offset(left, 0) & phone;
    left += phone.width + gap;
    // A computer screen sits above its stand; a phone fills the height.
    final otherTop = lerpDouble(h * 0.04, 0, values.otherIsPhone)!;
    final theirs = Offset(left, otherTop) & other;

    // The connection: dashes once paired, a line while connected.
    final y = h * 0.42;
    final from = Offset(mine.right + 6, y);
    final to = Offset(theirs.left - 6, y);
    final dashes = values.paired * (1 - values.connected);
    if (dashes > 0) {
      final paint = Paint()
        ..color = frame.withValues(alpha: frame.a * 0.6 * dashes)
        ..strokeWidth = 2
        ..strokeCap = StrokeCap.round;
      for (var x = from.dx; x < to.dx; x += 9) {
        canvas.drawLine(Offset(x, y), Offset(math.min(x + 3, to.dx), y), paint);
      }
    }
    if (values.connected > 0) {
      final paint = Paint()
        ..color = link.withValues(alpha: link.a * values.connected)
        ..strokeWidth = 2.5
        ..strokeCap = StrokeCap.round;
      final end = Offset.lerp(from, to, values.connected)!;
      canvas.drawLine(from, end, paint);
      canvas.drawCircle(from, 3.5, paint);
      canvas.drawCircle(end, 3.5, paint);
    }

    _device(
      canvas,
      mine,
      known: 1,
      radius: h * 0.08,
      received: values.phoneGets,
    );
    // The stand of a computer, gone as it turns into a phone.
    final stand = (1 - values.otherIsPhone) * (0.4 + 0.6 * values.paired);
    if (stand > 0) {
      final paint = Paint()
        ..color = frame.withValues(alpha: frame.a * stand)
        ..strokeWidth = 1.5
        ..strokeCap = StrokeCap.round;
      final foot = theirs.bottom + (h - theirs.bottom) * 0.55;
      canvas.drawLine(
        Offset(theirs.center.dx, theirs.bottom),
        Offset(theirs.center.dx, foot),
        paint,
      );
      canvas.drawLine(
        Offset(theirs.center.dx - theirs.width * 0.18, foot),
        Offset(theirs.center.dx + theirs.width * 0.18, foot),
        paint,
      );
    }
    _device(
      canvas,
      theirs,
      known: values.paired,
      radius: lerpDouble(h * 0.05, h * 0.08, values.otherIsPhone)!,
      received: values.otherGets,
      phone: values.otherIsPhone,
    );
    canvas.restore();
  }

  /// A device's screen; [received] songs from the other device sit on top
  /// of its list in the link colour. A device not [known] yet is a dashed
  /// outline with an empty screen.
  void _device(
    Canvas canvas,
    Rect bounds, {
    required double known,
    required double radius,
    required double received,
    double phone = 1,
  }) {
    final outer = RRect.fromRectAndRadius(bounds, Radius.circular(radius));
    canvas.save();
    canvas.clipRRect(outer);
    if (phone > 0) {
      _phoneLibrary(canvas, bounds, known * phone, received * phone);
    }
    if (phone < 1) {
      _computerLibrary(
        canvas,
        bounds,
        known * (1 - phone),
        received * (1 - phone),
      );
    }
    canvas.restore();
    Paint stroke(double alpha) => Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.5
      ..color = frame.withValues(alpha: frame.a * alpha);
    final edge = Path()..addRRect(outer.deflate(0.75));
    if (known > 0) canvas.drawPath(edge, stroke(known));
    if (known < 1) {
      final dashes = Path();
      for (final metric in edge.computeMetrics()) {
        for (var d = 0.0; d < metric.length; d += 8) {
          dashes.addPath(metric.extractPath(d, d + 4), Offset.zero);
        }
      }
      canvas.drawPath(dashes, stroke(0.7 * (1 - known)));
    }
  }

  Paint _fill(Color color, double alpha) =>
      Paint()..color = color.withValues(alpha: color.a * alpha);

  void _bar(Canvas canvas, Offset from, double to, double width, Paint paint) {
    canvas.drawLine(
      from,
      Offset(to, from.dy),
      paint
        ..strokeWidth = width
        ..strokeCap = StrokeCap.round,
    );
  }

  /// The phone app's Library: the large title, the search field, the songs
  /// in joined boxes with a play button, and the floating bar at the foot.
  void _phoneLibrary(Canvas canvas, Rect r, double shown, double received) {
    if (shown <= 0) return;
    final w = r.width;
    final h = r.height;
    final start = r.left + w * 0.1;
    final end = r.right - w * 0.1;
    _bar(
      canvas,
      Offset(start + 1, r.top + h * 0.1),
      r.left + w * 0.5,
      h * 0.035,
      _fill(text, 0.8 * shown),
    );
    canvas.drawRRect(
      RRect.fromLTRBR(
        start,
        r.top + h * 0.155,
        end,
        r.top + h * 0.215,
        Radius.circular(h * 0.03),
      ),
      _fill(box, shown),
    );
    final rowHeight = h * 0.115;
    final gap = rowHeight * 0.08;
    final rows = [
      for (var i = 0; i < 2; i++) (received, true),
      for (var i = 0; i < 3; i++) (shown, false),
    ].where((row) => row.$1 > 0.001).toList();
    var top = r.top + h * 0.25;
    for (var i = 0; i < rows.length; i++) {
      final (alpha, theirs) = rows[i];
      final outer = Radius.circular(rowHeight * 0.36);
      final inner = Radius.circular(rowHeight * 0.1);
      canvas.drawRRect(
        RRect.fromLTRBAndCorners(
          start,
          top,
          end,
          top + rowHeight,
          topLeft: i == 0 ? outer : inner,
          topRight: i == 0 ? outer : inner,
          bottomLeft: i == rows.length - 1 ? outer : inner,
          bottomRight: i == rows.length - 1 ? outer : inner,
        ),
        _fill(box, alpha),
      );
      final cover = rowHeight * 0.66;
      final inset = (rowHeight - cover) / 2;
      canvas.drawRRect(
        RRect.fromLTRBR(
          start + inset,
          top + inset,
          start + inset + cover,
          top + inset + cover,
          Radius.circular(cover * 0.2),
        ),
        _fill(theirs ? link : quiet, alpha),
      );
      final play = rowHeight * 0.26;
      final lines = start + inset * 2 + cover;
      final lineEnd = end - inset - play * 2 - inset;
      _bar(
        canvas,
        Offset(lines, top + rowHeight * 0.38),
        lineEnd,
        rowHeight * 0.12,
        _fill(theirs ? link : text, (theirs ? 1 : 0.55) * alpha),
      );
      _bar(
        canvas,
        Offset(lines, top + rowHeight * 0.66),
        lines + (lineEnd - lines) * 0.6,
        rowHeight * 0.1,
        _fill(quiet, alpha),
      );
      canvas.drawCircle(
        Offset(end - inset - play, top + rowHeight / 2),
        play,
        _fill(tint, alpha),
      );
      top += (rowHeight + gap) * alpha;
    }
    // The floating bar, the open tab a wider pill.
    final bar = RRect.fromLTRBR(
      r.center.dx - w * 0.3,
      r.bottom - h * 0.125,
      r.center.dx + w * 0.3,
      r.bottom - h * 0.05,
      Radius.circular(h),
    );
    canvas.drawRRect(bar, _fill(box, shown));
    final pad = bar.height * 0.18;
    canvas.drawRRect(
      RRect.fromLTRBR(
        bar.left + pad,
        bar.top + pad,
        bar.left + bar.width * 0.48,
        bar.bottom - pad,
        Radius.circular(h),
      ),
      _fill(tint, shown),
    );
    for (var i = 0; i < 2; i++) {
      canvas.drawCircle(
        Offset(bar.left + bar.width * (0.66 + i * 0.18), bar.center.dy),
        bar.height * 0.16,
        _fill(frame, 0.7 * shown),
      );
    }
  }

  /// The computer app's Library: the sidebar and a table of songs.
  void _computerLibrary(Canvas canvas, Rect r, double shown, double received) {
    if (shown <= 0) return;
    final w = r.width;
    final h = r.height;
    final side = Rect.fromLTRB(
      r.left + h * 0.08,
      r.top + h * 0.08,
      r.left + w * 0.24,
      r.bottom - h * 0.08,
    );
    canvas.drawRRect(
      RRect.fromRectAndRadius(side, Radius.circular(h * 0.05)),
      _fill(box, shown),
    );
    for (var i = 0; i < 3; i++) {
      _bar(
        canvas,
        Offset(side.left + h * 0.07, side.top + h * (0.12 + i * 0.1)),
        side.right - h * (0.07 + (i.isOdd ? 0.06 : 0)),
        h * 0.035,
        _fill(quiet, shown),
      );
    }
    final start = side.right + h * 0.1;
    final end = r.right - h * 0.1;
    _bar(
      canvas,
      Offset(start + 1, r.top + h * 0.15),
      start + (end - start) * 0.3,
      h * 0.05,
      _fill(text, 0.8 * shown),
    );
    final rowHeight = h * 0.12;
    var top = r.top + h * 0.27;
    final rows = [
      for (var i = 0; i < 2; i++) (received, true),
      for (var i = 0; i < 4; i++) (shown, false),
    ];
    for (final (alpha, theirs) in rows) {
      if (alpha <= 0.001) continue;
      final cover = rowHeight * 0.7;
      canvas.drawRRect(
        RRect.fromLTRBR(
          start,
          top,
          start + cover,
          top + cover,
          Radius.circular(cover * 0.2),
        ),
        _fill(theirs ? link : quiet, alpha),
      );
      final y = top + cover / 2;
      _bar(
        canvas,
        Offset(start + cover * 1.6, y),
        start + (end - start) * 0.62,
        rowHeight * 0.16,
        _fill(theirs ? link : text, (theirs ? 1 : 0.55) * alpha),
      );
      // The length at the end of the row.
      _bar(
        canvas,
        Offset(end - (end - start) * 0.1, y),
        end,
        rowHeight * 0.16,
        _fill(quiet, alpha),
      );
      top += rowHeight * alpha;
    }
  }

  @override
  bool shouldRepaint(_LinkPainter old) =>
      old.values != values ||
      old.rtl != rtl ||
      old.box != box ||
      old.frame != frame ||
      old.quiet != quiet ||
      old.link != link ||
      old.text != text ||
      old.tint != tint;
}
