import 'dart:async';
import 'dart:math' as math;
import 'dart:ui' show lerpDouble;

import 'package:audio_service/audio_service.dart' show MediaItem;
import 'package:flutter/rendering.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mornye/l10n/l10n.dart';
import 'package:mornye/models/player_look.dart';
import 'package:mornye/providers/music_player_provider.dart';
import 'package:mornye/theme/app_motion.dart';
import 'package:mornye/theme/material_motion.dart';
import 'package:mornye/theme/player_artwork_theme.dart';
import 'package:mornye/utils/look_layout.dart';
import 'package:mornye/utils/look_text.dart';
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

  /// How far the list fades at the page's own buttons and over the tools.
  static const _topEdge = 12.0;
  static const _bottomEdge = 110.0;

  /// Keeps its place when the page behind it changes.
  final _list = GlobalKey();

  late final _open = AnimationController(
    vsync: SteadyStartTicks(this, smoothGaps: true),
    value: 1,
  );
  ScrollController? _scroll;
  List<MediaItem> _queue = const [];
  List<Duration> _before = const [];
  int _index = 0;
  Map<int, double> _from = const {};

  bool get _phone => widget.form == LookForm.phone;
  double get _letters => LookTextScaler.of(context).letters;
  // As much more as the rows under other players.
  double get _row => (_phone ? 4 : 8) + lookRowHeight(_letters);
  double get _step => _row + _gap;
  double get _margin => switch (widget.form) {
    LookForm.phone => 12,
    LookForm.tablet => 24,
    LookForm.computer => 40,
  };

  Set<LookPart> get _parts =>
      {...widget.look.page(widget.form).parts}..remove(LookPart.upNext);

  /// The open song stands two rows down, or higher at the top of the list.
  double _startOf(int index) => math.max(0, index - 2) * _step;

  // The extra height of one open song is shared between the rows in
  // motion. A new skip takes over their present shares, even in reverse.
  Map<int, double> _shares() {
    final t = _open.value;
    if (t == 1) return {_index: 1};
    final shares = <int, double>{};
    var remaining = 1.0;
    for (final entry in _from.entries) {
      if (entry.key == _index) continue;
      final share = entry.value * (1 - t);
      // Retire invisible remnants on a long run of skips.
      if (share < .000001) continue;
      shares[entry.key] = share;
      remaining -= share;
    }
    shares[_index] = remaining.clamp(0.0, 1.0);
    return shares;
  }

  void _follow(List<MediaItem> queue, int index) {
    final same = _before.length == queue.length + 1;
    if (!identical(queue, _queue) || !same) {
      final before = <Duration>[];
      var sum = Duration.zero;
      for (final item in queue) {
        before.add(sum);
        sum += item.duration ?? Duration.zero;
      }
      _before = before..add(sum);
      _queue = queue;
    }
    final moves =
        LookStill.moves(context) && !MaterialMotionScope.reduced(context);
    if (index == _index && (_open.isCompleted || (same && moves))) return;
    final motion = AppMotion.spatial(
      context,
      const AppMotionSpec(Duration(milliseconds: 440), Curves.easeOutCubic),
    );
    final animate =
        same && moves && _scroll != null && motion.duration > Duration.zero;
    _from = animate ? _shares() : const {};
    _index = index;
    if (animate) {
      _open.duration = motion.duration;
      unawaited(_open.forward(from: 0));
    } else {
      _open.value = 1;
    }
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || index != _index || !(_scroll?.hasClients ?? false)) {
        return;
      }
      if (!animate) {
        _scroll!.jumpTo(_startOf(index));
        return;
      }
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
    final items = layOutQueueSong(
      look,
      widget.form,
      width: width,
      letters: _letters,
      titleHeight: (width, size, lines) => lookTitleHeight(
        context,
        playback.title,
        look.title,
        width,
        size,
        lines,
      ),
    );
    final tools = _tools(page, bottom);
    final last = songs.length - 1;
    final parts = _parts;
    final row = _row;
    final height = lookQueueHeight(widget.form, parts, _letters);
    final extra = height - row;
    // Keep this delegate across frames. Only rows whose constraints
    // change need their picture, buttons and corners laid out again.
    final rows = SliverChildBuilderDelegate((context, i) {
      final item = songs[i];
      return Padding(
        padding: const EdgeInsets.only(bottom: _gap),
        child: LayoutBuilder(
          builder: (context, box) => _QueueSong(
            key: ValueKey((i, item.id)),
            item: item,
            look: look,
            art: art,
            cover: widget.cover,
            parts: parts,
            wide: !_phone,
            touches: widget.touches,
            open: (box.maxHeight - row) / extra,
            current: i == _index,
            row: row,
            height: height,
            items: items,
            past: i < _index,
            after: i > _index ? _before[i] - _before[_index] : null,
            corners: BorderRadius.vertical(
              top: Radius.circular(i == 0 ? 20 : 6),
              bottom: Radius.circular(i == last ? 20 : 6),
            ),
            onTap: () => playback.jump(i - _index),
          ),
        ),
      );
    }, childCount: songs.length);

    final list = CustomScrollView(
      key: _list,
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
              page.height - top - _step * math.min(2, last) - height,
            ),
          ),
          sliver: AnimatedBuilder(
            animation: _open,
            builder: (context, _) => _QueueSliver(
              delegate: rows,
              sizes: _RowSizes(songs.length, row + _gap, extra, _shares()),
            ),
          ),
        ),
      ],
    );

    final cardTop = top + _index * _step - _startOf(_index).toDouble();
    return ColoredBox(
      color: scheme.surface,
      child: LookTextScale(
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
                            child: look.background == null
                                ? CustomPaint(
                                    foregroundPainter: _QueueEdges(
                                      scheme.surface,
                                      _topEdge,
                                      tools == null ? 0 : _bottomEdge,
                                    ),
                                    child: list,
                                  )
                                : ShaderMask(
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
                                        _topEdge / rect.height,
                                        tools == null
                                            ? 1
                                            : 1 - _bottomEdge / rect.height,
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
                                  letters: _letters,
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
                    Expanded(
                      // Two lines in a header of a set height.
                      child: MediaQuery.withClampedTextScaling(
                        maxScaleFactor: 1.25,
                        child: _QueueEnds(
                          left: last - _index,
                          rest: _index < last
                              ? _before.last - _before[_index + 1]
                              : Duration.zero,
                        ),
                      ),
                    ),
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

/// The ends of a list on a page of one [color] fading into it: the same as a
/// mask, without a texture as large as the page on every frame.
class _QueueEdges extends CustomPainter {
  const _QueueEdges(this.color, this.top, this.bottom);

  final Color color;
  final double top;
  final double bottom;

  @override
  void paint(Canvas canvas, Size size) {
    void edge(Rect at, Alignment from, Alignment to) => canvas.drawRect(
      at,
      Paint()
        ..shader = LinearGradient(
          begin: from,
          end: to,
          colors: [color, color.withValues(alpha: 0)],
        ).createShader(at),
    );
    edge(
      Rect.fromLTWH(0, 0, size.width, top),
      Alignment.topCenter,
      Alignment.bottomCenter,
    );
    if (bottom <= 0) return;
    edge(
      Rect.fromLTWH(0, size.height - bottom, size.width, bottom),
      Alignment.bottomCenter,
      Alignment.topCenter,
    );
  }

  @override
  bool shouldRepaint(_QueueEdges old) =>
      old.color != color || old.top != top || old.bottom != bottom;
}

/// At most one open song's worth of height is added to the regular
/// rows, no matter how far into the queue the player is.
class _RowSizes {
  const _RowSizes(this.count, this.step, this.extra, this.shares);

  final int count;
  final double step;
  final double extra;
  final Map<int, double> shares;

  double get total => count == 0 ? 0 : count * step + extra;

  double? extent(int index, SliverLayoutDimensions _) =>
      index >= count ? null : step + extra * (shares[index] ?? 0);

  double start(int index) {
    if (index >= count) return total;
    var offset = index * step;
    for (final entry in shares.entries) {
      if (entry.key < index) offset += entry.value * extra;
    }
    return offset;
  }

  int indexAt(double offset) {
    if (offset <= 0 || count == 0) return 0;
    if (offset >= total) return count - 1;
    // Even with thousands of songs only the few rows within one open
    // song's height of the offset can straddle it. Include a row ending
    // exactly on the boundary, like SliverVariedExtentList.
    var low = math.max(0, ((offset - extra) / step).ceil() - 1);
    var high = math.min(count - 1, (offset / step).floor());
    while (low < high) {
      final middle = (low + high) ~/ 2;
      if (start(middle + 1) < offset) {
        low = middle + 1;
      } else {
        high = middle;
      }
    }
    return low;
  }
}

class _QueueSliver extends SliverVariedExtentList {
  _QueueSliver({required super.delegate, required this.sizes})
    : super(itemExtentBuilder: sizes.extent);

  final _RowSizes sizes;

  @override
  _RenderQueueSliver createRenderObject(BuildContext context) =>
      _RenderQueueSliver(
        childManager: context as SliverMultiBoxAdaptorElement,
        itemExtentBuilder: itemExtentBuilder,
        sizes: sizes,
      );

  @override
  void updateRenderObject(
    BuildContext context,
    covariant _RenderQueueSliver renderObject,
  ) {
    renderObject.sizes = sizes;
    super.updateRenderObject(context, renderObject);
  }
}

class _RenderQueueSliver extends RenderSliverVariedExtentList {
  _RenderQueueSliver({
    required super.childManager,
    required super.itemExtentBuilder,
    required this.sizes,
  });

  _RowSizes sizes;

  @override
  double indexToLayoutOffset(double itemExtent, int index) =>
      sizes.start(index);

  @override
  int getMinChildIndexForScrollOffset(double scrollOffset, double itemExtent) =>
      sizes.indexAt(scrollOffset);

  @override
  int getMaxChildIndexForScrollOffset(double scrollOffset, double itemExtent) =>
      sizes.indexAt(scrollOffset);

  @override
  double computeMaxScrollOffset(
    SliverConstraints constraints,
    double itemExtent,
  ) => sizes.total;

  @override
  double estimateMaxScrollOffset(
    SliverConstraints constraints, {
    int? firstIndex,
    int? lastIndex,
    double? leadingScrollOffset,
    double? trailingScrollOffset,
  }) => sizes.total;
}

// Scrubbing updates the clock at finger speed. Keep each label until its
// displayed second (or minute) changes. Rounding the position itself would
// be early for queues containing fractional song lengths.
Widget _queueTime<T extends Object>(
  LookPlayback playback,
  T Function(Duration) value,
  Text Function(T) label,
) {
  T? shown;
  late Text text;
  return ValueListenableBuilder(
    valueListenable: playback.at,
    builder: (context, at, _) {
      final next = value(at);
      if (shown != next) {
        shown = next;
        text = label(next);
      }
      return text;
    },
  );
}

/// How many songs follow, and when the last one ends.
class _QueueEnds extends StatelessWidget {
  const _QueueEnds({required this.left, required this.rest});

  final int left;
  final Duration rest;

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final playback = LookPlayback.of(context);
    final theme = Theme.of(context);
    final material = MaterialLocalizations.of(context);
    final use24Hours = MediaQuery.alwaysUse24HourFormatOf(context);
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
          _queueTime(
            playback,
            (at) => TimeOfDay.fromDateTime(
              DateTime.now().add(rest + playback.duration - at),
            ),
            (time) {
              final end = material.formatTimeOfDay(
                time,
                alwaysUse24HourFormat: use24Hours,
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
    // In the colors: a layer would be drawn anew on every frame.
    Color ink(Color color) =>
        widget.past ? color.withValues(alpha: color.a * .62) : color;
    final quiet = theme.textTheme.bodySmall!.copyWith(
      fontSize: 13,
      color: ink(scheme.onSurfaceVariant),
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
            color: ink(scheme.onSurface),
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
    return _queueTime(
      LookPlayback.of(context),
      (at) => math.max(0, (after - at).inSeconds),
      (seconds) =>
          Text(l10n.upNextStartsIn(formatClock(seconds)), style: style),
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
        ? Opacity(opacity: (1 - t * 1.7).clamp(0, 1), child: _row(context))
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
      // The row already interpolates the surface and corners.
      animationDuration: Duration.zero,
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
