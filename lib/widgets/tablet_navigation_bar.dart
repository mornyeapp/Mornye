import 'dart:async';
import 'dart:math' as math;
import 'dart:ui' show lerpDouble;

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mornye/l10n/l10n.dart';
import 'package:mornye/providers/library_collections_provider.dart';
import 'package:mornye/providers/playing_playlist_provider.dart';
import 'package:mornye/providers/playlist_order_provider.dart';
import 'package:mornye/theme/app_motion.dart';
import 'package:mornye/theme/material_motion.dart';
import 'package:mornye/widgets/app_snack_bar.dart';
import 'package:mornye/widgets/desktop/context_menu.dart';
import 'package:mornye/widgets/desktop/desktop_sidebar_playlist_menu.dart';
import 'package:mornye/widgets/expressive_navigation_bar.dart';
import 'package:mornye/widgets/expressive_pressable.dart';
import 'package:mornye/widgets/navigation_pill.dart';
import 'package:mornye/widgets/page_ground.dart';
import 'package:mornye/widgets/playlist_cover.dart';
import 'package:mornye/widgets/playlist_pocket/library_pocket.dart';
import 'package:mornye/widgets/playlist_pocket/navigation_pocket.dart';
import 'package:mornye/widgets/playlist_pocket/songs_in_hand.dart';

/// The playlists a tablet's bar can hold: the Library's list as it is
/// sorted there.
final tabletBarPlaylistsProvider = Provider<List<UserPlaylistCollection>>((
  ref,
) {
  final playlists = ref.watch(
    libraryCollectionsProvider.select((s) => s.playlists),
  );
  if (playlists.isEmpty) return playlists;
  final sorted = sortPlaylists(
    playlists,
    ref.watch(playlistSortProvider),
    ref.watch(playlistOrderProvider),
  );
  return sorted.take(TabletNavigationBar.mostPlaylists).toList();
});

/// The navigation of a landscape tablet: the phone's floating bar stood on
/// its end beside the page, in the middle of the window's height. The chosen
/// place holds the pill with its label under the icon, the others show their
/// icon alone. Under a hairline wait the Library's first playlists as
/// pockets, as many as the height has room for. They take songs a finger
/// carries out of the Library.
class TabletNavigationBar extends ConsumerStatefulWidget {
  const TabletNavigationBar({
    super.key,
    required this.destinations,
    required this.selectedIndex,
    required this.onDestinationSelected,
    required this.openPlaylistId,
    required this.onOpenPlaylist,
    this.insets = EdgeInsets.zero,
    this.opens = false,
  });

  /// The strip beside the page that the bar floats in.
  static const double width = panelWidth + 2 * margin;
  static const double panelWidth = 72;
  static const double margin = 12;
  static const int mostPlaylists = 3;

  static const _radius = 32.0;
  static const _inset = 8.0;
  static const _pillRadius = _radius - _inset;
  static const _slot = 56.0;
  static const _chosenSlot = 70.0;

  /// The hairline over the pockets, with the room around it.
  static const _divider = 17.0;

  final List<NavigationDestination> destinations;
  final int selectedIndex;
  final ValueChanged<int> onDestinationSelected;

  /// The playlist whose page the Library shows; its pocket takes the pill.
  final String? openPlaylistId;

  /// Opens a playlist, or the Library's own page for null.
  final ValueChanged<String?> onOpenPlaylist;

  /// The window's top and bottom system bars.
  final EdgeInsets insets;

  /// Whether a new bar opens out of its pill, as after the tablet turned.
  final bool opens;

  @override
  ConsumerState<TabletNavigationBar> createState() =>
      _TabletNavigationBarState();
}

class _TabletNavigationBarState extends ConsumerState<TabletNavigationBar>
    with TickerProviderStateMixin {
  /// Its edges are dp from the top of the panel.
  NavigationPillMotion? _pill;
  late int _count;
  late int _selected;

  /// Null once the bar stands open.
  AnimationController? _opening;

  /// Where the panel was last laid out.
  final _panel = _PanelPlace();

  /// The playlists stand still while a finger carries songs and until the
  /// one that took them has shown it. Null then follows the Library's order.
  List<String>? _held;
  bool _taking = false;

  /// The ids as last shown, null before the first build, and how many places
  /// each still has to go.
  List<String>? _shown;
  List<double> _away = const [];

  /// What the move to their places started from: how much of its place each
  /// playlist had, the places that went, and the hairline's room.
  List<double> _had = const [];
  double _gone = 0;
  double _line = 1;
  late final AnimationController _toPlace;
  Curve _toPlaceCurve = Curves.linear;

  /// The tag beside the pocket of [_named].
  final _tag = OverlayPortalController();
  late final AnimationController _tagOut;
  String? _named;
  Timer? _rest;

  @override
  void initState() {
    super.initState();
    if (widget.opens) _opening = AnimationController(vsync: this);
    _toPlace = AnimationController(vsync: this, value: 1);
    _tagOut = AnimationController(vsync: this)
      ..addStatusListener((status) {
        if (status.isDismissed) _tag.hide();
      });
    SongsInHand.drop.addListener(_handChanged);
  }

  void _handChanged() => setState(() {
    if (SongsInHand.drop.value != null) {
      _held ??= [for (final p in ref.read(tabletBarPlaylistsProvider)) p.id];
    } else if (!_taking) {
      _held = null;
    }
  });

  /// Songs reach the pocket of [id], which a finger hides.
  bool _reach(String id) {
    if (SongsInHand.drop.value == null) return false;
    _rest?.cancel();
    HapticFeedback.selectionClick();
    SongsInHand.named.value = true;
    // The tag glides from pocket to pocket, but comes out where it is needed.
    if (!_tag.isShowing) _tag.show();
    setState(() {
      _taking = false;
      _named = id;
    });
    final motion = AppMotion.spatialFast(context, _still);
    _tagOut.animateTo(1, duration: motion.duration, curve: motion.curve);
    return true;
  }

  void _leave() {
    SongsInHand.named.value = false;
    final motion = AppMotion.effectsFast(context, _still);
    _tagOut.animateBack(0, duration: motion.duration, curve: motion.curve);
  }

  Future<void> _take(Object songs, UserPlaylistCollection playlist) async {
    final drop = SongsInHand.drop.value;
    SongsInHand.named.value = false;
    if (drop == null) return _leave();
    _taking = true;
    final say = await drop(songs, playlist);
    // Other songs may be on their way by now.
    if (!mounted || !_taking) return;
    void rest() {
      _leave();
      setState(() {
        _taking = false;
        if (SongsInHand.drop.value == null) _held = null;
      });
    }

    if (say == null) {
      _rest = Timer(const Duration(milliseconds: 1150), rest);
      return;
    }
    rest();
    showAppSnackBar(
      Navigator.of(context, rootNavigator: true).context,
      content: Text(say),
    );
  }

  static const _still = AppMotionSpec(Duration.zero, Curves.linear);

  double get _placed => _toPlaceCurve.transform(_toPlace.value);

  /// How many places the playlist at [i] still has to go.
  double _wayOf(int i) => i < _away.length ? _away[i] * (1 - _placed) : 0;

  /// How much of its place the playlist at [i] has.
  double _roomOf(int i) =>
      i < _had.length ? math.max(0, lerpDouble(_had[i], 1, _placed)!) : 1;

  /// The places still closing at the end of the bar.
  double get _closing => math.max(0, _gone * (1 - _placed));

  /// How much of its room the hairline has.
  double get _lineRoom =>
      math.max(0, lerpDouble(_line, _shown!.isEmpty ? 0 : 1, _placed)!);

  /// Lets the playlists that changed places move to them. A new one opens
  /// its place, and one that went closes it.
  void _followOrder(List<String> ids) {
    final shown = _shown;
    if (shown == null) _shown = ids;
    if (shown == null || listEquals(ids, shown)) return;
    final rooms = [for (var i = 0; i < shown.length; i++) _roomOf(i)];
    final at = <String, double>{};
    var end = 0.0;
    for (final (i, id) in shown.indexed) {
      at[id] = end + _wayOf(i);
      end += rooms[i];
    }
    end += _closing;
    final had = <double>[];
    final away = <double>[];
    var start = 0.0;
    for (final id in ids) {
      final was = shown.indexOf(id);
      had.add(was < 0 ? 0 : rooms[was]);
      away.add(was < 0 ? 0 : at[id]! - start);
      start += had.last;
    }
    _line = _lineRoom;
    _shown = ids;
    _away = away;
    _had = had;
    _gone = math.max(0, end - start);
    final motion = AppMotion.surface(context);
    _toPlaceCurve = motion.curve;
    if (motion.duration == Duration.zero ||
        _gone == 0 &&
            had.every((room) => room == 1) &&
            away.every((way) => way == 0)) {
      _toPlace.value = 1;
      return;
    }
    _toPlace
      ..duration = motion.duration
      ..forward(from: 0);
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (MediaQuery.disableAnimationsOf(context)) {
      _pill?.settle();
      if (_toPlace.isAnimating) _toPlace.value = 1;
    }
    final opening = _opening;
    if (opening == null) return;
    if (!MaterialMotionScope.allows(context, MaterialMotionTier.mid)) {
      _opening = null;
      opening.dispose();
      return;
    }
    if (opening.isAnimating || opening.isCompleted) return;
    final motion = AppMotion.surface(context);
    opening
        .animateTo(1, duration: motion.duration, curve: motion.curve)
        .whenComplete(() {
          if (!mounted || _opening != opening) return;
          setState(() => _opening = null);
          opening.dispose();
        });
  }

  @override
  void dispose() {
    SongsInHand.drop.removeListener(_handChanged);
    _rest?.cancel();
    _tagOut.dispose();
    _toPlace.dispose();
    _opening?.dispose();
    _pill?.dispose();
    super.dispose();
  }

  NavigationPillMotion _follow(int count, int selected) {
    final pill = _pill;
    if (pill == null) {
      _pill = NavigationPillMotion(this, count: count, selected: selected);
    } else if (count != _count) {
      pill.reset(count: count, selected: selected);
    } else if (selected != _selected) {
      pill.move(context, previous: _selected, selected: selected);
    }
    _count = count;
    _selected = selected;
    return _pill!;
  }

  @override
  Widget build(BuildContext context) {
    var playlists = ref.watch(tabletBarPlaylistsProvider);
    if (_held case final held?) {
      final byId = {for (final playlist in playlists) playlist.id: playlist};
      playlists = [for (final id in held) ?byId[id]];
    }
    final playing = ref.watch(playingPlaylistProvider);
    // The keyboard covers the bar's foot rather than pushing it up.
    final window = MediaQuery.sizeOf(context).height;
    const margin = TabletNavigationBar.margin;
    final top = math.max(margin, widget.insets.top);
    final bottom = math.max(margin, widget.insets.bottom);
    return SizedBox(
      width: TabletNavigationBar.width,
      child: OverflowBox(
        alignment: Alignment.topCenter,
        minHeight: window,
        maxHeight: window,
        child: Padding(
          padding: EdgeInsets.fromLTRB(margin, top, margin, bottom),
          child: RepaintBoundary(
            child: PageGroundBuilder(
              surface: Theme.of(context).colorScheme.surfaceContainerHigh,
              container: true,
              builder: (context, tone, child) => CustomPaint(
                painter: _PanelPainter(_panel, tone, _opening),
                child: child,
              ),
              child: _bar(context, window - top - bottom, playlists, playing),
            ),
          ),
        ),
      ),
    );
  }

  Widget _bar(
    BuildContext context,
    double height,
    List<UserPlaylistCollection> playlists,
    String? playing,
  ) {
    const inset = TabletNavigationBar._inset;
    const chosenSlot = TabletNavigationBar._chosenSlot;
    const divider = TabletNavigationBar._divider;
    final scheme = Theme.of(context).colorScheme;
    final chosen = navigationPillColors(scheme);
    final destinations = widget.destinations;
    final places = destinations.length;
    // A window shorter than the places squeezes them.
    final slot = math.min(
      TabletNavigationBar._slot,
      (height - 2 * inset - chosenSlot) / math.max(1, places - 1),
    );
    final own = 2 * inset + (places - 1) * slot + chosenSlot;
    final covers = ((height - own - divider) / slot).floor().clamp(
      0,
      playlists.length,
    );
    final open = widget.openPlaylistId;
    final cover = open == null
        ? -1
        : playlists.take(covers).toList().indexWhere((p) => p.id == open);
    final selected = cover < 0 ? widget.selectedIndex : places + cover;
    final count = places + covers;
    final shown = playlists.take(covers).toList();
    _followOrder([for (final playlist in shown) playlist.id]);
    final pill = _follow(count, selected);
    // Where the chosen place rests: every place before it is unchosen.
    final start = inset + selected * slot + (cover < 0 ? 0 : divider);
    pill.rest = (start, start + (cover < 0 ? chosenSlot : slot));
    final weights = pill.weights(selected);
    final contents = CustomMultiChildLayout(
      delegate: _SideBarLayout(
        motion: pill.motion,
        pill: () => pill.pill!,
        weights: weights,
        places: places,
        slot: slot,
        panel: _panel,
        toPlace: _toPlace,
        wayOf: _wayOf,
        roomOf: _roomOf,
        lineRoom: () => _lineRoom,
        closing: () => _closing,
      ),
      children: [
        LayoutId(
          id: _SideBarLayout.indicator,
          child: DecoratedBox(
            decoration: ShapeDecoration(
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(
                  TabletNavigationBar._pillRadius,
                ),
              ),
              color: chosen.fill,
            ),
          ),
        ),
        if (covers > 0)
          LayoutId(
            id: _SideBarLayout.line,
            child: ColoredBox(color: scheme.outlineVariant),
          ),
        for (final (i, destination) in destinations.indexed)
          LayoutId(
            id: i,
            child: _Place(
              selected: i == selected,
              onTap: () => widget.onDestinationSelected(i),
              label: destination.label,
              progress: weights[i],
              restColor: scheme.onSurfaceVariant,
              chosenColor: chosen.content,
              child: _PlaceFace(
                destination: destination,
                selected: i == selected,
                progress: weights[i],
                restColor: scheme.onSurfaceVariant,
                chosenColor: chosen.content,
              ),
            ),
          ),
        for (final (i, playlist) in shown.indexed)
          LayoutId(
            id: places + i,
            key: ValueKey('tablet-bar-playlist:${playlist.id}'),
            child: DragTarget<Object>(
              onWillAcceptWithDetails: (_) => _reach(playlist.id),
              onLeave: (_) => _leave(),
              onAcceptWithDetails: (details) =>
                  unawaited(_take(details.data, playlist)),
              builder: (context, over, _) => DesktopContextMenuRegion(
                touch: true,
                onContextMenu: (position) => _showMenu(playlist, position),
                child: _Place(
                  selected: places + i == selected,
                  onTap: () => widget.onOpenPlaylist(playlist.id),
                  label: playlist.name,
                  semanticLabel:
                      '${playlist.name}, '
                      '${context.l10n.tracksCount(playlist.trackCount)}',
                  holds: true,
                  progress: weights[places + i],
                  restColor: scheme.onSurfaceVariant,
                  chosenColor: chosen.content,
                  child: ExcludeSemantics(
                    child: _Arriving(
                      motion: _toPlace,
                      room: () => _roomOf(i),
                      child: _pocket(
                        playlist,
                        playing: playlist.id == playing,
                        over: over.isNotEmpty,
                        near:
                            places + i == selected ||
                            SongsInHand.drop.value != null,
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ),
      ],
    );
    final named = shown.indexWhere((p) => p.id == _named);
    return OverlayPortal.overlayChildLayoutBuilder(
      controller: _tag,
      overlayChildBuilder: (context, bar) => named < 0
          ? const SizedBox.shrink()
          : _PocketTag(
              playlist: shown[named],
              out: _tagOut,
              at: MatrixUtils.transformRect(
                bar.childPaintTransform,
                Rect.fromLTWH(
                  0,
                  _panel.playlists + named * slot,
                  bar.childSize.width,
                  slot,
                ),
              ),
              window: bar.overlaySize,
            ),
      child: ClipRRect(
        clipper: NavigationBarOpening(
          opening: _opening ?? kAlwaysCompleteAnimation,
          moves: Listenable.merge([pill.motion, _toPlace]),
          radius: TabletNavigationBar._radius,
          pill: (_) => _panel.end,
          bar: (_) => _panel.whole,
        ),
        child: contents,
      ),
    );
  }

  static const _pocketSide = 36.0;

  /// The pocket of [playlist]. It opens a little while its page is open or
  /// it could take the songs in hand, and wide under them.
  Widget _pocket(
    UserPlaylistCollection playlist, {
    required bool playing,
    required bool over,
    required bool near,
  }) => SizedBox(
    width: _pocketSide,
    height: _pocketSide * (1 + pocketHeadroom),
    child: Align(
      alignment: Alignment.bottomCenter,
      child: SizedBox.square(
        dimension: _pocketSide,
        child: NavigationPocket(
          over: over,
          playing: playing,
          child: Consumer(
            builder: (context, ref, front) => LibraryPocket(
              songs: watchPocketSongs(ref, playlist.id),
              over: over,
              near: near,
              front: front!,
            ),
            child: PlaylistCover(playlist: playlist, size: _pocketSide),
          ),
        ),
      ),
    ),
  );

  void _showMenu(UserPlaylistCollection playlist, Offset position) =>
      showSidebarPlaylistMenu(
        context,
        ref,
        playlist,
        position,
        onOpen: () => widget.onOpenPlaylist(playlist.id),
        onDeleted: () {
          if (mounted && widget.openPlaylistId == playlist.id) {
            widget.onOpenPlaylist(null);
          }
        },
      );
}

/// Grows a new playlist's pocket in as its place opens.
class _Arriving extends StatelessWidget {
  const _Arriving({
    required this.motion,
    required this.room,
    required this.child,
  });

  final Animation<double> motion;
  final double Function() room;
  final Widget child;

  @override
  Widget build(BuildContext context) => AnimatedBuilder(
    animation: motion,
    child: child,
    builder: (context, child) {
      final shown = room().clamp(0.0, 1.0);
      return Opacity(
        opacity: shown,
        child: Transform.scale(scale: 0.6 + 0.4 * shown, child: child),
      );
    },
  );
}

/// The panel in the strip, as the last layout placed it.
class _PanelPlace {
  Rect whole = Rect.zero;

  /// The panel around its pill alone.
  Rect end = Rect.zero;

  /// Where the playlists start.
  double playlists = 0;
}

/// The name of the playlist the songs in hand would go to, and how many it
/// has, beside its place in the bar.
class _PocketTag extends StatelessWidget {
  const _PocketTag({
    required this.playlist,
    required this.out,
    required this.at,
    required this.window,
  });

  final UserPlaylistCollection playlist;

  /// How far the tag has come out of the bar.
  final Animation<double> out;

  /// The playlist's place on the [window].
  final Rect at;
  final Size window;

  static const _gap = 8.0;

  @override
  Widget build(BuildContext context) {
    final rtl = Directionality.of(context) == TextDirection.rtl;
    final theme = Theme.of(context);
    final glide = AppMotion.surface(context);
    return IgnorePointer(
      child: ExcludeSemantics(
        child: Stack(
          children: [
            AnimatedPositioned(
              duration: glide.duration,
              curve: glide.curve,
              top: at.center.dy,
              left: rtl ? null : at.right + _gap,
              right: rtl ? window.width - at.left + _gap : null,
              child: FractionalTranslation(
                translation: const Offset(0, -.5),
                child: FadeTransition(
                  opacity: out,
                  child: ScaleTransition(
                    scale: out.drive(Tween(begin: .7, end: 1)),
                    alignment: rtl
                        ? Alignment.centerRight
                        : Alignment.centerLeft,
                    child: Material(
                      key: const ValueKey('tablet-bar-tag'),
                      // The chip's own fill, whose words it takes over.
                      color: theme.colorScheme.surfaceContainerHighest,
                      elevation: 6,
                      borderRadius: BorderRadius.circular(16),
                      child: Padding(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 16,
                          vertical: 10,
                        ),
                        child: ConstrainedBox(
                          constraints: const BoxConstraints(maxWidth: 240),
                          child: Column(
                            mainAxisSize: MainAxisSize.min,
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                playlist.name,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: theme.textTheme.labelLarge,
                              ),
                              Text(
                                context.l10n.collectionPlaylistTracks(
                                  playlist.trackCount,
                                ),
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: theme.textTheme.bodySmall?.copyWith(
                                  color: theme.colorScheme.onSurfaceVariant,
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// The panel behind the places; it opens with them.
class _PanelPainter extends CustomPainter {
  _PanelPainter(this.panel, this.color, this.opening) : super(repaint: opening);

  final _PanelPlace panel;
  final Color color;
  final Animation<double>? opening;

  @override
  void paint(Canvas canvas, Size size) {
    final open = (opening?.value ?? 1).clamp(0.0, 1.0);
    canvas.drawRRect(
      RRect.fromRectAndRadius(
        Rect.lerp(panel.end, panel.whole, open)!,
        const Radius.circular(TabletNavigationBar._radius),
      ),
      Paint()..color = color,
    );
  }

  @override
  bool shouldRepaint(_PanelPainter oldDelegate) =>
      color != oldDelegate.color || opening != oldDelegate.opening;
}

/// Lays out the pill and the places in a panel as long as they are, centred
/// in the strip. Their gestures and semantics stay mounted without
/// rebuilding the bar on each tick.
class _SideBarLayout extends MultiChildLayoutDelegate {
  _SideBarLayout({
    required Animation<double> motion,
    required this.pill,
    required this.weights,
    required this.places,
    required this.slot,
    required this.panel,
    required Listenable toPlace,
    required this.wayOf,
    required this.roomOf,
    required this.lineRoom,
    required this.closing,
  }) : super(relayout: Listenable.merge([motion, toPlace]));

  static const indicator = -1;
  static const line = -2;
  static const _lineWidth = 28.0;

  final (double, double) Function() pill;
  final List<Animation<double>> weights;

  /// How many of the places are destinations, before the playlists.
  final int places;
  final double slot;
  final _PanelPlace panel;

  /// How many places a playlist still has to go to its own.
  final double Function(int playlist) wayOf;

  /// How much of its place a playlist has, of its room the hairline, and
  /// the places still closing.
  final double Function(int playlist) roomOf;
  final double Function() lineRoom;
  final double Function() closing;

  @override
  void performLayout(Size size) {
    const inset = TabletNavigationBar._inset;
    final divider = TabletNavigationBar._divider * lineRoom();
    double extent(int i) => i < places
        ? lerpDouble(slot, TabletNavigationBar._chosenSlot, weights[i].value)!
        : slot * roomOf(i - places);
    var length = 2 * inset + divider + slot * closing();
    for (var i = 0; i < weights.length; i++) {
      length += extent(i);
    }
    final top = ((size.height - length) / 2).clamp(0.0, double.infinity);
    final (start, end) = pill();
    panel
      ..whole = Rect.fromLTWH(0, top, size.width, length)
      ..end = Rect.fromLTRB(
        0,
        top + start - inset,
        size.width,
        top + end + inset,
      );
    final width = size.width - 2 * inset;
    layoutChild(
      indicator,
      BoxConstraints.tightFor(width: width, height: math.max(0, end - start)),
    );
    positionChild(indicator, Offset(inset, top + start));
    var y = top + inset;
    for (var i = 0; i < weights.length; i++) {
      if (i == places) {
        layoutChild(line, BoxConstraints.tight(const Size(_lineWidth, 1)));
        positionChild(
          line,
          Offset((size.width - _lineWidth) / 2, y + (divider - 1) / 2),
        );
        y += divider;
        panel.playlists = y;
      }
      layoutChild(
        i,
        BoxConstraints.tightFor(
          width: size.width,
          height: i < places ? extent(i) : slot,
        ),
      );
      final way = i < places ? 0.0 : wayOf(i - places) * slot;
      positionChild(i, Offset(0, y + way));
      y += extent(i);
    }
  }

  @override
  bool shouldRelayout(_SideBarLayout oldDelegate) =>
      weights != oldDelegate.weights ||
      places != oldDelegate.places ||
      slot != oldDelegate.slot;
}

/// One place's touch, tooltip and semantics around its [child].
class _Place extends StatelessWidget {
  const _Place({
    required this.selected,
    required this.onTap,
    required this.label,
    this.semanticLabel,
    this.holds = false,
    required this.progress,
    required this.restColor,
    required this.chosenColor,
    required this.child,
  });

  final bool selected;
  final VoidCallback onTap;
  final String label;
  final String? semanticLabel;

  /// Whether a long press belongs to a menu, so the tooltip leaves it.
  final bool holds;
  final Animation<double> progress;
  final Color restColor;
  final Color chosenColor;
  final Widget child;

  /// A small target gives more than a card for the same feel.
  static const _pressedScale = 0.9;

  /// The name stands beside the bar, clear of the finger and the page's edge.
  static Offset Function(TooltipPositionContext) _beside(bool rtl) => (tip) {
    const reach = TabletNavigationBar.panelWidth / 2 + 8;
    return Offset(
      rtl
          ? tip.target.dx - reach - tip.tooltipSize.width
          : tip.target.dx + reach,
      tip.target.dy - tip.tooltipSize.height / 2,
    );
  };

  @override
  Widget build(BuildContext context) => MergeSemantics(
    child: Semantics(
      container: true,
      button: true,
      selected: selected,
      label: semanticLabel ?? label,
      child: Tooltip(
        message: label,
        triggerMode: holds ? TooltipTriggerMode.manual : null,
        positionDelegate: _beside(
          Directionality.of(context) == TextDirection.rtl,
        ),
        excludeFromSemantics: true,
        child: GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTap: onTap,
          excludeFromSemantics: true,
          child: Padding(
            padding: const EdgeInsets.symmetric(
              horizontal: TabletNavigationBar._inset,
            ),
            // The icon or pocket gives under a press; the pill stays.
            child: ExpressivePressable.builder(
              pressedScale: _pressedScale,
              builder: (context, onHighlightChanged) => Material(
                type: MaterialType.transparency,
                child: InkWell(
                  onTap: onTap,
                  onHighlightChanged: onHighlightChanged,
                  borderRadius: BorderRadius.circular(
                    TabletNavigationBar._pillRadius,
                  ),
                  overlayColor: WidgetStateProperty.resolveWith(
                    (states) => Color.lerp(
                      restColor,
                      chosenColor,
                      progress.value.clamp(0.0, 1.0),
                    )!.withValues(alpha: _inkOpacity(states)),
                  ),
                  child: Center(child: child),
                ),
              ),
            ),
          ),
        ),
      ),
    ),
  );

  static double _inkOpacity(Set<WidgetState> states) =>
      states.contains(WidgetState.pressed)
      ? 0.10
      : states.contains(WidgetState.hovered)
      ? 0.08
      : states.contains(WidgetState.focused)
      ? 0.10
      : 0;
}

/// A destination's icon, which steps up as its label comes in under it.
class _PlaceFace extends StatelessWidget {
  const _PlaceFace({
    required this.destination,
    required this.selected,
    required this.progress,
    required this.restColor,
    required this.chosenColor,
  });

  final NavigationDestination destination;
  final bool selected;

  /// How far the pill has reached this destination, 0 to 1.
  final Animation<double> progress;
  final Color restColor;
  final Color chosenColor;

  static const _iconSize = 24.0;

  /// The icon's and the label's middle from the place's, once chosen.
  static const _iconUp = 10.0;
  static const _labelDown = 15.0;

  /// The label's room in the pill, and the least it may shrink to fit it.
  static const _labelRoom = 46.0;
  static const _leastScale = 0.8;

  /// How far the label grows with the text size: the pill keeps its height.
  static const _mostScale = 1.3;

  @override
  Widget build(BuildContext context) {
    final style = Theme.of(context).textTheme.labelMedium!.copyWith(
      fontSize: 12.5,
      letterSpacing: 0,
      fontWeight: FontWeight.w600,
    );
    final width = navigationLabelWidth(
      destination.label,
      style: style,
      scaler: TextScaler.noScaling,
      direction: Directionality.of(context),
    );
    // A label shows whole or not at all, as on the phone's bar.
    final scale = math.min(
      _labelRoom / width,
      MediaQuery.textScalerOf(context).scale(12.5) / 12.5,
    );
    final labelled = scale >= _leastScale;
    final icon = selected
        ? destination.selectedIcon ?? destination.icon
        : destination.icon;
    return AnimatedBuilder(
      animation: progress,
      builder: (context, _) {
        final weight = progress.value.clamp(0.0, 1.0);
        final color = Color.lerp(restColor, chosenColor, weight)!;
        final up = labelled ? _iconUp * weight : 0.0;
        // The label waits for the pill to be most of the way there.
        final shown = labelled ? (weight * 1.6 - 0.6).clamp(0.0, 1.0) : 0.0;
        return Stack(
          alignment: Alignment.center,
          clipBehavior: Clip.none,
          children: [
            Transform.translate(
              offset: Offset(0, -up),
              child: IconTheme.merge(
                data: IconThemeData(size: _iconSize, color: color),
                child: KeyedSubtree(key: ValueKey(selected), child: icon),
              ),
            ),
            if (shown > 0)
              Transform.translate(
                offset: Offset(0, _labelDown + (1 - weight) * 7),
                child: Opacity(
                  opacity: shown,
                  child: ExcludeSemantics(
                    child: Text(
                      destination.label,
                      style: style.copyWith(color: color),
                      textScaler: TextScaler.linear(
                        math.min(scale, _mostScale),
                      ),
                      maxLines: 1,
                      softWrap: false,
                      overflow: TextOverflow.visible,
                    ),
                  ),
                ),
              ),
          ],
        );
      },
    );
  }
}
