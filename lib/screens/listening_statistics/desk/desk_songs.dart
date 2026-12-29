import 'dart:async';
import 'dart:math' as math;

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mornye/l10n/l10n.dart';
import 'package:mornye/providers/music_player_provider.dart';
import 'package:mornye/screens/listening_statistics/listening_words.dart';
import 'package:mornye/screens/listening_statistics/moving_stack.dart';
import 'package:mornye/services/listening_statistics.dart';
import 'package:mornye/theme/app_motion.dart';
import 'package:mornye/widgets/app_icon.dart';
import 'package:mornye/widgets/desktop/desktop_selection.dart'
    show isContextMenuKey;
import 'package:mornye/widgets/mini_player_handoff.dart';
import 'package:mornye/widgets/played_song_menu.dart';
import 'package:mornye/widgets/played_songs_actions.dart';
import 'package:mornye/widgets/player_artwork.dart';
import 'package:mornye/widgets/settings_group.dart' show settingsGroupColor;

const _still = AppMotionSpec(Duration.zero, Curves.linear);

/// How much a song's row tells beside its title.
enum DeskSongForm {
  /// One line, with the artist, the plays and the time in columns.
  columns,

  /// Two lines, the artist and the plays under the title.
  lines,

  /// The same with the larger cover of a narrow window.
  narrow,
}

/// The top songs of a computer's page as connected rows.
class DeskSongs extends StatelessWidget {
  const DeskSongs({
    super.key,
    required this.songs,
    required this.shown,
    required this.stretch,
    required this.words,
    required this.form,
  });

  final PlayedSongsList songs;
  final List<ListeningTotal> shown;

  /// The days they were heard in.
  final ListeningStretch stretch;
  final ListeningWords words;
  final DeskSongForm form;

  static const double _gap = 2;

  static double rowOf(BuildContext context, DeskSongForm form) {
    final scaler = MediaQuery.textScalerOf(context);
    final title = scaler.scale(14.5) * 1.4;
    final small = scaler.scale(13) * 1.31;
    return switch (form) {
      DeskSongForm.columns => math.max(44, title + 20),
      DeskSongForm.lines => math.max(52, title + small + 14),
      DeskSongForm.narrow => math.max(56, title + small + 18),
    };
  }

  static double heightOf(BuildContext context, DeskSongForm form, int rows) =>
      rows == 0 ? 0 : (rowOf(context, form) + _gap) * rows - _gap;

  @override
  Widget build(BuildContext context) {
    final row = rowOf(context, form);
    return RepaintBoundary(
      child: MovingStack(
        height: heightOf(context, form, shown.length),
        items: [
          for (final (index, total) in shown.indexed)
            MovingItem(
              id: total.track.key,
              start: 0,
              top: index * (row + _gap),
              height: row,
              child: _DeskSongRow(
                songs: songs,
                total: total,
                stretch: stretch,
                words: words,
                form: form,
                first: index == 0,
                last: index == shown.length - 1,
              ),
            ),
        ],
      ),
    );
  }
}

class _DeskSongRow extends ConsumerStatefulWidget {
  const _DeskSongRow({
    required this.songs,
    required this.total,
    required this.stretch,
    required this.words,
    required this.form,
    required this.first,
    required this.last,
  });

  final PlayedSongsList songs;
  final ListeningTotal total;
  final ListeningStretch stretch;
  final ListeningWords words;
  final DeskSongForm form;
  final bool first;
  final bool last;

  @override
  ConsumerState<_DeskSongRow> createState() => _DeskSongRowState();
}

class _DeskSongRowState extends ConsumerState<_DeskSongRow> {
  final _cover = GlobalKey();
  bool _pointed = false;
  bool _focused = false;

  double get _side => switch (widget.form) {
    DeskSongForm.columns => 34,
    DeskSongForm.lines => 40,
    DeskSongForm.narrow => 44,
  };

  static const double _corner = 10;

  ListeningTrack get _track => widget.total.track;

  /// Plays from here. The cover goes down to the player bar as it starts.
  Future<void> _play() async {
    final play = widget.songs.playFrom(_track);
    if (play == null) return;
    final artwork = _track.artwork;
    final side = _side;
    final handoff = MiniPlayerHandoff.begin(
      context,
      source: _cover,
      radius: _corner,
      toBar: true,
      cover: Builder(
        builder: (context) => PlayerArtwork(
          artUri: artwork,
          colorScheme: Theme.of(context).colorScheme,
          cacheWidth: (side * 2).round(),
          iconSize: 18,
        ),
      ),
    );
    var started = false;
    try {
      await play();
      started = true;
    } finally {
      handoff?.settle(started: started);
    }
  }

  void _menu(Offset position) {
    unawaited(
      showPlayedSongMenu(
        context,
        ref,
        position,
        songs: widget.songs,
        track: _track,
        stretch: widget.stretch,
        onPlay: () => unawaited(_play()),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final key = _track.key;
    final current = ref.watch(
      currentMediaItemProvider.select((value) {
        final item = value.value;
        return item != null && (item.extras?['source'] ?? item.id) == key;
      }),
    );
    final playing =
        current && ref.watch(playbackPlayingProvider.select((on) => on));
    final canPlay = widget.songs.playFrom(_track) != null;
    final ink = current ? colors.onSecondaryContainer : colors.onSurface;
    final quiet = current
        ? colors.onSecondaryContainer
        : colors.onSurfaceVariant;
    final title = theme.textTheme.titleSmall!.copyWith(
      fontSize: 14.5,
      height: 1.4,
      letterSpacing: 0,
      fontWeight: FontWeight.w600,
      color: ink,
    );
    final small = theme.textTheme.bodyMedium!.copyWith(
      fontSize: 14,
      letterSpacing: 0,
      color: quiet,
    );
    final plays = widget.total.plays > 0
        ? l10n.listeningRewindPlays(widget.total.plays)
        : '';
    final artist = widget.words.artist(_track);
    final columns = widget.form == DeskSongForm.columns;
    final scaler = MediaQuery.textScalerOf(context);
    final morph = AppMotion.surface(context);
    final corners = BorderRadius.vertical(
      top: Radius.circular(widget.first ? 20 : 6),
      bottom: Radius.circular(widget.last ? 20 : 6),
    );
    void toggle() => ref
        .read(musicPlayerControllerProvider)
        .togglePlayPause(ref.read(playbackPlayingProvider));
    final row = Row(
      children: [
        SizedBox(width: columns ? 5 : 6),
        _art(colors, playing: playing, over: current || _pointed || _focused),
        const SizedBox(width: 12),
        Expanded(
          flex: 12,
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                _track.title,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: title,
              ),
              if (!columns)
                Text(
                  plays.isEmpty ? artist : '$artist · $plays',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: small.copyWith(fontSize: 13, height: 1.31),
                ),
            ],
          ),
        ),
        const SizedBox(width: 12),
        if (columns) ...[
          Expanded(
            flex: 9,
            child: Text(
              artist,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: small,
            ),
          ),
          const SizedBox(width: 12),
          _figure(plays, small, scaler.scale(66)),
          const SizedBox(width: 12),
        ],
        _figure(
          widget.words.time(widget.total.milliseconds),
          small.copyWith(color: ink, fontWeight: FontWeight.w600),
          columns ? scaler.scale(84) : null,
        ),
        const SizedBox(width: 16),
      ],
    );
    return MergeSemantics(
      child: Semantics(
        button: canPlay || current,
        selected: current,
        child: Focus(
          canRequestFocus: false,
          skipTraversal: true,
          onFocusChange: (focused) => setState(
            () => _focused =
                focused &&
                FocusManager.instance.highlightMode ==
                    FocusHighlightMode.traditional,
          ),
          onKeyEvent: (_, event) {
            if (!isContextMenuKey(event)) return KeyEventResult.ignored;
            final box = context.findRenderObject()! as RenderBox;
            _menu(box.localToGlobal(box.size.center(Offset.zero)));
            return KeyEventResult.handled;
          },
          child: AnimatedContainer(
            duration: morph.duration,
            curve: morph.curve,
            clipBehavior: Clip.antiAlias,
            decoration: BoxDecoration(
              color: current
                  ? colors.secondaryContainer
                  : settingsGroupColor(context),
              borderRadius: corners,
            ),
            child: Material(
              type: MaterialType.transparency,
              child: InkWell(
                customBorder: RoundedRectangleBorder(borderRadius: corners),
                onTap: current
                    ? toggle
                    : canPlay
                    ? () => unawaited(_play())
                    : null,
                onSecondaryTapUp: (details) => _menu(details.globalPosition),
                onHover: (pointed) => setState(() => _pointed = pointed),
                child: row,
              ),
            ),
          ),
        ),
      ),
    );
  }

  static Widget _figure(String text, TextStyle style, double? width) {
    final figure = Text(
      text,
      maxLines: 1,
      softWrap: false,
      textAlign: TextAlign.end,
      style: style.copyWith(fontFeatures: const [FontFeature.tabularFigures()]),
    );
    return width == null
        ? figure
        : SizedBox(
            width: width,
            child: FittedBox(
              fit: BoxFit.scaleDown,
              alignment: AlignmentDirectional.centerEnd,
              child: figure,
            ),
          );
  }

  Widget _art(ColorScheme colors, {required bool playing, required bool over}) {
    final side = _side;
    final fade = AppMotion.effectsFast(context, _still);
    return ExcludeSemantics(
      child: ClipRRect(
        key: _cover,
        borderRadius: BorderRadius.circular(_corner),
        child: SizedBox.square(
          dimension: side,
          child: Stack(
            fit: StackFit.expand,
            children: [
              PlayerArtwork(
                artUri: _track.artwork,
                colorScheme: colors,
                cacheWidth: (side * MediaQuery.devicePixelRatioOf(context))
                    .ceil(),
                iconSize: 18,
              ),
              AnimatedOpacity(
                opacity: over ? 1 : 0,
                duration: fade.duration,
                curve: fade.curve,
                child: ColoredBox(
                  color: Colors.black54,
                  child: AppIcon(
                    playing ? Icons.pause : Icons.play_arrow,
                    size: 22,
                    color: Colors.white,
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
