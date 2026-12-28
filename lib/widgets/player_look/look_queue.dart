import 'dart:async';
import 'dart:math' as math;
import 'dart:ui' show lerpDouble;

import 'package:audio_service/audio_service.dart' show MediaItem;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mornye/l10n/l10n.dart';
import 'package:mornye/models/player_look.dart';
import 'package:mornye/providers/music_player_provider.dart';
import 'package:mornye/theme/app_motion.dart';
import 'package:mornye/theme/player_artwork_theme.dart';
import 'package:mornye/utils/look_layout.dart';
import 'package:mornye/utils/string_utils.dart';
import 'package:mornye/widgets/player_artwork.dart';
import 'package:mornye/widgets/player_look/look_controls.dart';
import 'package:mornye/widgets/player_look/look_ground.dart';
import 'package:mornye/widgets/player_look/look_playback.dart';
import 'package:mornye/widgets/player_look/look_player.dart';
import 'package:mornye/widgets/player_look/look_title.dart';

/// The player of [LookLayout.queue]: every song keeps its place in the list,
/// and the one that plays is open.
class LookQueue extends ConsumerStatefulWidget {
  const LookQueue({
    super.key,
    required this.look,
    required this.form,
    required this.cover,
    required this.header,
    this.insets = EdgeInsets.zero,
    this.touches = true,
    this.overlay,
  });

  final PlayerLook look;
  final LookForm form;
  final ColorScheme cover;
  final LookHeader header;
  final EdgeInsets insets;
  final bool touches;
  final Widget Function(BuildContext context, LookFrame frame)? overlay;

  @override
  ConsumerState<LookQueue> createState() => _LookQueueState();
}

class _LookQueueState extends ConsumerState<LookQueue>
    with SingleTickerProviderStateMixin {
  static const _gap = 3.0;

  late final _open = AnimationController(vsync: this, value: 1);
  ScrollController? _scroll;
  List<MediaItem> _queue = const [];
  List<Duration> _before = const [];
  int _index = 0;
  int? _last;

  bool get _phone => widget.form == LookForm.phone;
  double get _row => _phone ? 64 : 68;
  double get _step => _row + _gap;
  double get _margin => switch (widget.form) {
    LookForm.phone => 12,
    LookForm.tablet => 24,
    LookForm.computer => 40,
  };

  Set<LookPart> get _parts =>
      {...widget.look.page(widget.form).parts}..remove(LookPart.upNext);

  double get _height {
    final volume = _phone && _parts.contains(LookPart.volume) ? 40.0 : 0.0;
    return switch (widget.form) {
          LookForm.phone => 312,
          LookForm.tablet => 348,
          LookForm.computer => 372,
        } +
        volume;
  }

  /// The open song stands two rows down, or higher at the top of the list.
  double _startOf(int index) => math.max(0, index - 2) * _step;

  double _openness(int i) => i == _index
      ? _open.value
      : i == _last
      ? 1 - _open.value
      : 0;

  void _follow(List<MediaItem> queue, int index) {
    if (!identical(queue, _queue)) {
      final before = <Duration>[];
      var sum = Duration.zero;
      for (final item in queue) {
        before.add(sum);
        sum += item.duration ?? Duration.zero;
      }
      _before = before;
    }
    final same = _queue.length == queue.length;
    _queue = queue;
    if (index == _index) return;
    final moved = same && _index < queue.length && _scroll != null;
    _last = moved ? _index : null;
    _index = index;
    final motion = AppMotion.spatial(
      context,
      const AppMotionSpec(Duration(milliseconds: 440), Curves.easeOutCubic),
    );
    if (!moved || motion.duration == Duration.zero) {
      _open.value = 1;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (_scroll?.hasClients ?? false) _scroll!.jumpTo(_startOf(index));
      });
      return;
    }
    _open.duration = motion.duration;
    unawaited(_open.forward(from: 0));
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!(_scroll?.hasClients ?? false)) return;
      unawaited(
        _scroll!.animateTo(
          _startOf(index),
          duration: motion.duration,
          curve: Curves.easeOutCubic,
        ),
      );
    });
  }

  @override
  void dispose() {
    _open.dispose();
    _scroll?.dispose();
    super.dispose();
  }

  /// Where the parts of the open song stand in its box.
  Map<String, LookItem> _items(
    BuildContext context,
    double width,
    LookArt art,
  ) {
    final playback = LookPlayback.of(context);
    final page = widget.look.page(widget.form);
    final height = _height;
    bool shows(String slot) => lookShows(page, slot);
    LookItem title(double x, double y, double width, double size, int lines) =>
        LookItem.box(
          x,
          y,
          width,
          lookTitleHeight(
            context,
            playback.title,
            widget.look.title,
            width,
            size,
            lines,
          ),
          size: size,
        );
    LookItem cover(double side) =>
        LookItem.box(16, 16 + side * (1 - art.tall) / 2, side, side * art.tall);
    if (_phone) {
      final volume = shows(LookSlot.volume);
      final base = height - 150 - (volume ? 40 : 0);
      final x = shows(LookSlot.cover) ? 144.0 : 20.0;
      return {
        if (shows(LookSlot.cover)) LookSlot.cover: cover(112),
        if (shows(LookSlot.title))
          LookSlot.title: title(x, 14, width - x - 16, 27, 2),
        if (shows(LookSlot.line))
          LookSlot.line: LookItem.box(20, base - 22, width - 40, 44),
        LookSlot.buttons: LookItem.box(16, base + 52, width - 32, 80),
        if (volume)
          LookSlot.volume: LookItem.box(20, base + 138, width - 40, 44),
      };
    }
    final side = height - 32;
    final x = shows(LookSlot.cover) ? 48 + side : 32.0;
    final room = width - x - 32;
    final keys = math.min(380.0, room * .5);
    final buttons = _parts.where((part) => part.isButton).length;
    final volume = shows(LookSlot.volume) ? 200.0 : 0.0;
    final tools = math.min(room - keys - 24 - volume, buttons * 60.0);
    return {
      if (shows(LookSlot.cover)) LookSlot.cover: cover(side),
      if (shows(LookSlot.title)) LookSlot.title: title(x, 20, room, 45, 2),
      if (shows(LookSlot.line))
        LookSlot.line: LookItem.box(x, height - 176, room, 44),
      LookSlot.buttons: LookItem.box(x, height - 84, keys, 68),
      if (buttons > 0 && tools > 40)
        LookSlot.parts: LookItem.box(x + keys + 24, height - 76, tools, 52),
      if (volume > 0 && room - keys - 24 - tools >= volume)
        LookSlot.volume: LookItem.box(
          x + room - volume + 16,
          height - 72,
          volume - 16,
          44,
        ),
    };
  }

  /// Where the small buttons float over a phone's list.
  LookItem? _tools(Size page, double bottom) {
    final count = _parts.where((part) => part.isButton).length;
    if (!_phone || count == 0) return null;
    final cell = math.min(60.0, 350 / count);
    final width = count * (cell + 2) + 14;
    return LookItem.box(
      (page.width - width) / 2,
      page.height - bottom - 74,
      width,
      64,
    );
  }

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, constraints) => _page(context, constraints.biggest),
  );

  Widget _page(BuildContext context, Size window) {
    final look = widget.look;
    final playback = LookPlayback.of(context);
    final scheme = Theme.of(context).colorScheme;
    final insets = widget.insets;
    final header = widget.header;
    final stage = LookStage.fit(
      widget.form,
      window,
      top: insets.top + header.height,
      bottom: insets.bottom,
    );
    final scale = stage.scale;
    final page = window / scale;
    final top = (insets.top + header.height) / scale + 8;
    final bottom = insets.bottom / scale;
    final width = math.min(page.width - _margin * 2, 1500.0);
    final left = (page.width - width) / 2;
    final queue = ref.watch(playQueueProvider).value ?? const <MediaItem>[];
    final songs = queue.isEmpty ? [?playback.item] : queue;
    _follow(songs, playback.index.clamp(0, math.max(0, songs.length - 1)));
    _scroll ??= ScrollController(initialScrollOffset: _startOf(_index));
    final art = lookArtShown(look, lyrics: false);
    final items = _items(context, width, art);
    final tools = _tools(page, bottom);
    final last = songs.length - 1;

    final list = CustomScrollView(
      controller: _scroll,
      physics: widget.touches ? null : const NeverScrollableScrollPhysics(),
      slivers: [
        SliverPadding(
          padding: EdgeInsets.fromLTRB(
            left,
            0,
            left,
            // The last song has room to open two rows down as well.
            math.max(
              bottom + (tools == null ? 24 : 96),
              page.height - top - _step * math.min(2, last) - _height,
            ),
          ),
          sliver: AnimatedBuilder(
            animation: _open,
            builder: (context, _) => SliverVariedExtentList.builder(
              itemCount: songs.length,
              itemExtentBuilder: (i, _) => i > last
                  ? null
                  : lerpDouble(_row, _height, _openness(i))! + _gap,
              itemBuilder: (context, i) => Padding(
                padding: const EdgeInsets.only(bottom: _gap),
                child: _QueueSong(
                  key: ValueKey((i, songs[i].id)),
                  item: songs[i],
                  look: look,
                  art: art,
                  cover: widget.cover,
                  parts: _parts,
                  wide: !_phone,
                  touches: widget.touches,
                  open: _openness(i),
                  current: i == _index,
                  row: _row,
                  height: _height,
                  items: items,
                  past: i < _index,
                  // How long after this song [songs] at i starts.
                  after: i > _index && i < _before.length
                      ? _before[i] - _before[_index]
                      : null,
                  corners: BorderRadius.vertical(
                    top: Radius.circular(i == 0 ? 20 : 6),
                    bottom: Radius.circular(i == last ? 20 : 6),
                  ),
                  onTap: () => playback.jump(i - _index),
                ),
              ),
            ),
          ),
        ),
      ],
    );

    final cardTop = top + _index * _step - _startOf(_index).toDouble();
    return ColoredBox(
      color: scheme.surface,
      child: MediaQuery.withNoTextScaling(
        child: Material(
          type: MaterialType.transparency,
          child: Stack(
            fit: StackFit.expand,
            children: [
              LookGround(background: look.background, header: top * scale),
              ClipRect(
                child: OverflowBox(
                  alignment: Alignment.topLeft,
                  minWidth: 0,
                  minHeight: 0,
                  maxWidth: double.infinity,
                  maxHeight: double.infinity,
                  child: Transform.scale(
                    scale: scale,
                    alignment: Alignment.topLeft,
                    child: SizedBox.fromSize(
                      size: page,
                      child: Stack(
                        clipBehavior: Clip.none,
                        children: [
                          Positioned(
                            left: 0,
                            right: 0,
                            top: top,
                            bottom: 0,
                            child: ShaderMask(
                              blendMode: BlendMode.dstIn,
                              shaderCallback: (rect) => LinearGradient(
                                begin: Alignment.topCenter,
                                end: Alignment.bottomCenter,
                                colors: const [
                                  Color(0x00000000),
                                  Color(0xff000000),
                                  Color(0xff000000),
                                  Color(0x00000000),
                                ],
                                stops: [
                                  0,
                                  12 / rect.height,
                                  tools == null ? 1 : 1 - 110 / rect.height,
                                  1,
                                ],
                              ).createShader(rect),
                              child: list,
                            ),
                          ),
                          if (tools != null)
                            Positioned(
                              left: tools.left,
                              top: tools.top,
                              width: tools.w,
                              height: tools.h,
                              child: DecoratedBox(
                                decoration: ShapeDecoration(
                                  color: scheme.surfaceContainerHigh,
                                  shape: const StadiumBorder(),
                                ),
                                child: Padding(
                                  padding: const EdgeInsets.all(8),
                                  child: LookTools(
                                    parts: _parts,
                                    style: look.buttons,
                                    size: Size(tools.w - 16, 48),
                                    bare: true,
                                  ),
                                ),
                              ),
                            ),
                          if (widget.overlay case final overlay?)
                            Positioned.fill(
                              child: overlay(
                                context,
                                LookFrame(
                                  stage: stage,
                                  shift: Offset.zero,
                                  order: const [...LookSlot.all],
                                  items: {
                                    for (final MapEntry(:key, :value)
                                        in items.entries)
                                      key: value.copyWith(
                                        cx: value.cx + left,
                                        cy: value.cy + cardTop,
                                      ),
                                    LookSlot.parts: ?tools,
                                  },
                                ),
                              ),
                            ),
                        ],
                      ),
                    ),
                  ),
                ),
              ),
              Positioned(
                left: insets.left,
                right: insets.right,
                top: insets.top,
                height: header.height,
                child: Row(
                  children: [
                    const SizedBox(width: 4),
                    header.leading,
                    const SizedBox(width: 4),
                    Expanded(child: _QueueEnds(left: last - _index)),
                    ...header.trailing,
                    const SizedBox(width: 4),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// How many songs follow, and when the last one ends.
class _QueueEnds extends StatelessWidget {
  const _QueueEnds({required this.left});

  final int left;

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final playback = LookPlayback.of(context);
    final theme = Theme.of(context);
    var rest = Duration.zero;
    for (final item
        in playback.ref
                .read(playQueueProvider)
                .value
                ?.skip(playback.index + 1) ??
            const <MediaItem>[]) {
      rest += item.duration ?? Duration.zero;
    }
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: LookHost.of(context)?.onQueue,
      child: Column(
        mainAxisAlignment: MainAxisAlignment.center,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            l10n.playerLookNameQueue,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: theme.textTheme.titleMedium!.copyWith(
              fontSize: 18,
              height: 1.2,
              color: theme.colorScheme.onSurface,
            ),
          ),
          ValueListenableBuilder(
            valueListenable: playback.at,
            builder: (context, at, _) {
              final end = MaterialLocalizations.of(context).formatTimeOfDay(
                TimeOfDay.fromDateTime(
                  DateTime.now().add(rest + playback.duration - at),
                ),
                alwaysUse24HourFormat: MediaQuery.alwaysUse24HourFormatOf(
                  context,
                ),
              );
              return Text(
                left > 0
                    ? l10n.upNextEndsAt(l10n.upNextSongCount(left), end)
                    : l10n.upNextLastSongEndsAt(end),
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: theme.textTheme.bodySmall!.copyWith(
                  fontSize: 13,
                  height: 1.25,
                  color: theme.colorScheme.onSurfaceVariant,
                ),
              );
            },
          ),
        ],
      ),
    );
  }
}

/// A row of the list, or the open song, or what lies between the two.
class _QueueSong extends StatefulWidget {
  const _QueueSong({
    super.key,
    required this.item,
    required this.look,
    required this.art,
    required this.cover,
    required this.parts,
    required this.wide,
    required this.touches,
    required this.open,
    required this.current,
    required this.row,
    required this.height,
    required this.items,
    required this.past,
    required this.after,
    required this.corners,
    required this.onTap,
  });

  final MediaItem item;
  final PlayerLook look;
  final LookArt art;
  final ColorScheme cover;
  final Set<LookPart> parts;
  final bool wide;
  final bool touches;

  /// From 0, a row, to 1, open.
  final double open;
  final bool current;
  final double row;
  final double height;
  final Map<String, LookItem> items;
  final bool past;
  final Duration? after;
  final BorderRadius corners;
  final VoidCallback onTap;

  @override
  State<_QueueSong> createState() => _QueueSongState();
}

class _QueueSongState extends State<_QueueSong> {
  ThemeData? _base;
  ThemeData? _inside;

  /// The open song's parts stand on its own colour.
  ThemeData _insideOf(ThemeData base) {
    if (identical(base, _base)) return _inside!;
    _base = base;
    final scheme = base.colorScheme;
    final ground = scheme.primaryContainer;
    final text = scheme.onPrimaryContainer;
    Color mix(double share) => Color.lerp(ground, text, share)!;
    return _inside = scopedTheme(
      base,
      scheme.copyWith(
        surface: ground,
        onSurface: text,
        onSurfaceVariant: mix(.78),
        secondaryContainer: mix(.22),
        onSecondaryContainer: text,
        surfaceContainer: mix(.13),
      ),
    );
  }

  Widget _cover(BuildContext context, double t) {
    final scheme = Theme.of(context).colorScheme;
    final small = widget.row - 16;
    final large = widget.items[LookSlot.cover];
    final from = Rect.fromLTWH(8, 8, small, small);
    final to = large == null
        ? from
        : Rect.fromCenter(
            center: Offset(large.cx, large.cy),
            width: large.w,
            height: large.w,
          );
    final rect = Rect.lerp(from, to, t)!;
    final own =
        widget.current &&
        (widget.art != LookArt.cover || widget.look.picture != null);
    final shown = large == null ? 1 - t : 1.0;
    final plain = own ? (1 - (t - .3) / .5).clamp(0.0, 1.0) : shown;
    return Positioned.fromRect(
      rect: rect,
      child: Stack(
        fit: StackFit.expand,
        children: [
          if (plain > 0)
            Opacity(
              opacity: plain,
              child: ClipRRect(
                borderRadius: BorderRadius.circular(lerpDouble(8, 16, t)!),
                child: PlayerArtwork(
                  artUri: widget.item.artUri?.toString(),
                  colorScheme: scheme,
                  cacheWidth: t > 0 ? null : PlayerArtwork.miniCacheWidth,
                  iconSize: 20,
                ),
              ),
            ),
          if (own && large != null && t > .3)
            Opacity(
              opacity: ((t - .3) / .6).clamp(0, 1),
              child: Center(
                child: AspectRatio(
                  aspectRatio: 1 / widget.art.tall,
                  child: LookPartView(
                    slot: LookSlot.cover,
                    item: large,
                    look: widget.look,
                    parts: widget.parts,
                    art: widget.art,
                    cover: widget.cover,
                    touches: widget.touches,
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  }

  Widget _row(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final quiet = theme.textTheme.bodySmall!.copyWith(
      fontSize: 13,
      color: scheme.onSurfaceVariant,
    );
    final title = Column(
      mainAxisAlignment: MainAxisAlignment.center,
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          widget.item.title,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: theme.textTheme.titleSmall!.copyWith(
            fontSize: 15.5,
            color: scheme.onSurface,
          ),
        ),
        Text(
          widget.item.artist ?? '',
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: quiet,
        ),
      ],
    );
    return SizedBox(
      height: widget.row,
      child: Row(
        children: [
          SizedBox(width: widget.row + 4),
          Expanded(flex: 3, child: title),
          if (widget.wide)
            Expanded(
              flex: 2,
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 24),
                child: Text(
                  widget.item.album ?? '',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: quiet.copyWith(fontSize: 14),
                ),
              ),
            ),
          Padding(
            padding: const EdgeInsetsDirectional.only(start: 12, end: 18),
            child: _time(context, quiet),
          ),
        ],
      ),
    );
  }

  Widget _time(BuildContext context, TextStyle style) {
    final after = widget.after;
    style = style.copyWith(fontFeatures: const [FontFeature.tabularFigures()]);
    if (after == null) {
      final length = widget.item.duration;
      return Text(
        length == null ? '' : formatClock(length.inSeconds),
        style: style,
      );
    }
    final l10n = context.l10n;
    return ValueListenableBuilder(
      valueListenable: LookPlayback.of(context).at,
      builder: (context, at, _) => Text(
        l10n.upNextStartsIn(formatClock(math.max(0, (after - at).inSeconds))),
        style: style,
      ),
    );
  }

  Widget _controls(BuildContext context) => Stack(
    children: [
      for (final MapEntry(key: slot, value: item) in widget.items.entries)
        if (slot != LookSlot.cover)
          Positioned(
            left: item.left,
            top: item.top,
            width: item.w,
            height: item.h,
            child: LookPartView(
              slot: slot,
              item: item,
              look: widget.look,
              parts: widget.parts,
              art: widget.art,
              cover: widget.cover,
              titleLines: 2,
            ),
          ),
    ],
  );

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    // A spring may pass its end.
    final t = widget.open.clamp(0.0, 1.0);
    final overPicture = widget.look.background != null;
    final playback = LookPlayback.of(context);
    final row = t < .6
        ? Opacity(
            opacity: (1 - t * 1.7).clamp(0, 1) * (widget.past ? .62 : 1),
            child: _row(context),
          )
        : null;
    return Material(
      color: Color.lerp(
        scheme.surfaceContainerLow.withValues(alpha: overPicture ? .84 : 1),
        scheme.primaryContainer,
        t,
      ),
      borderRadius: BorderRadius.lerp(
        widget.corners,
        BorderRadius.circular(28),
        t,
      ),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: widget.current || !widget.touches ? null : widget.onTap,
        onLongPress: widget.touches && !widget.current
            ? LookHost.of(context)?.onQueue
            : null,
        child: OverflowBox(
          alignment: Alignment.topLeft,
          minHeight: 0,
          maxHeight: widget.height,
          child: SizedBox(
            height: widget.height,
            child: Stack(
              children: [
                if (row != null)
                  Positioned(left: 0, right: 0, top: 0, child: row),
                Opacity(
                  opacity: widget.past ? lerpDouble(.62, 1, t)! : 1,
                  child: Stack(children: [_cover(context, t)]),
                ),
                if (widget.current && t > .3 && playback.title.isNotEmpty)
                  Positioned.fill(
                    child: Opacity(
                      opacity: ((t - .45) / .55).clamp(0, 1),
                      child: Theme(
                        data: _insideOf(theme),
                        child: Builder(builder: _controls),
                      ),
                    ),
                  ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
