import 'dart:async';

import 'package:audio_service/audio_service.dart' show MediaItem;
import 'package:flutter/foundation.dart' show defaultTargetPlatform;
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mornye/l10n/l10n.dart';
import 'package:mornye/models/recognized_song.dart';
import 'package:mornye/providers/music_player_provider.dart';
import 'package:mornye/providers/music_recognition_provider.dart';
import 'package:mornye/screens/home_first/home_places.dart' show HomePlaceArt;
import 'package:mornye/screens/recognition/desk/desk_cell.dart';
import 'package:mornye/screens/recognition/desk/desk_keys.dart';
import 'package:mornye/screens/recognition/desk/desk_layout.dart';
import 'package:mornye/screens/recognition/desk/desk_menu.dart';
import 'package:mornye/screens/recognition/desk/desk_row.dart';
import 'package:mornye/screens/recognition/desk/desk_say.dart';
import 'package:mornye/screens/recognition/desk/desk_song.dart';
import 'package:mornye/screens/recognition/desk/desk_wall.dart';
import 'package:mornye/screens/recognition/desk/desk_words.dart';
import 'package:mornye/screens/recognition/recognition_flow.dart';
import 'package:mornye/screens/recognition/recognition_parts.dart';
import 'package:mornye/screens/recognition/recognition_stage.dart';
import 'package:mornye/screens/recognition/recognition_swaps.dart';
import 'package:mornye/services/music_recognition.dart';
import 'package:mornye/services/music_recognition_library.dart';
import 'package:mornye/utils/adaptive_layout.dart';
import 'package:mornye/widgets/app_icon.dart';
import 'package:mornye/widgets/app_icon_button.dart';
import 'package:mornye/widgets/desktop/control_cursor.dart';
import 'package:mornye/widgets/desktop/desktop_commands.dart';
import 'package:mornye/widgets/desktop/desktop_window.dart';
import 'package:mornye/widgets/expressive_actions.dart';
import 'package:mornye/widgets/page_ground.dart';
import 'package:mornye/widgets/playlist_picker_sheet.dart';

/// Identify Song on a computer: words at the side, one large shape beside
/// them and the latest songs at the foot.
class RecognitionDesk extends RecognitionFlow {
  const RecognitionDesk({
    super.key,
    required super.listens,
    required super.onListen,
    required super.onOpenSettings,
    required super.onClearHistory,
    required super.onFind,
    required super.onPlay,
    required super.onOpenInShazam,
  });

  @override
  ConsumerState<RecognitionDesk> createState() => _RecognitionDeskState();
}

/// Where the colour of a song has come to.
typedef _Reach = ({
  bool side,
  bool back,
  bool start,
  bool end,
  SongColors? colors,
});

class _RecognitionDeskState extends RecognitionFlowState<RecognitionDesk>
    with DeskKeys<RecognitionDesk> {
  static const _nowhere = (
    side: false,
    back: false,
    start: false,
    end: false,
    colors: null,
  );

  DeskLayout? _layout;
  final _reach = ValueNotifier<_Reach>(_nowhere);

  (String, String?)? _said;

  /// The width the cover of the page's song was made for.
  double _drawnFor = 0;

  @override
  DeskLayout get layout => _layout!;

  @override
  void initState() {
    super.initState();
    stage.glyphSize = (radius) => radius * (radius < 40 ? .8 : .38);
    final places = <Object, RecognitionPlace Function(DeskLayout)>{
      RecognitionPage.listen: (layout) => layout.listening,
      RecognitionPage.ready: (layout) => layout.ready,
      RecognitionPage.wall: (layout) => layout.parked,
      RecognitionPage.song: (layout) => layout.found,
      RecognitionLook.searching: (layout) => layout.searching,
      RecognitionLook.missed: (layout) => layout.failed,
      RecognitionLook.failed: (layout) => layout.failed,
    };
    for (final MapEntry(:key, :value) in places.entries) {
      stage.hold(
        key,
        () => switch (_layout) {
          final layout? => value(layout),
          null => null,
        },
      );
    }
  }

  @override
  void didChangeDependencies() {
    final wasVisible = isVisible;
    super.didChangeDependencies();
    if (isVisible == wasVisible) return;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      if (!isVisible) {
        // Nobody is asked to listen on a page that is out of sight.
        if (ref.read(musicRecognitionProvider).isBusy) {
          unawaited(controller.cancel());
        }
      } else if (FocusManager.instance.primaryFocus is FocusScopeNode) {
        scope.requestFocus();
      }
    });
  }

  @override
  void dispose() {
    _reach.dispose();
    super.dispose();
  }

  // ---- what the page is made of

  /// The words stand further from the button than on a phone.
  @override
  double get openingWait => .62;

  @override
  double get songWait => layout.isNarrow ? .12 : .4;

  @override
  double get coverWidth => layout.songRadius * 2.04;

  List<RecognizedSong> _rowOf(List<RecognizedSong> history) {
    if (_layout?.showsRow != true) return const [];
    return [
      for (final (song, _) in DeskRowPlaces(context, layout, history).songs)
        song,
    ];
  }

  @override
  List<RecognizedSong> get rowSongs =>
      _rowOf(ref.read(recognitionHistoryProvider));

  /// The row stays while a song is open.
  @override
  Object seatOf(RecognitionPage page, String key) => (
    page == RecognitionPage.wall ? RecognitionPage.wall : RecognitionPage.ready,
    key,
  );

  @override
  (Object?, double) homeOf(String key) =>
      (seatOf(RecognitionPage.ready, key), .5);

  @override
  void pose(RecognitionLook look) => stage.sit(look);

  @override
  bool drawsFailure(MusicRecognitionState state) =>
      state.phase != RecognitionPhase.permissionDenied &&
      state.failure != RecognitionFailure.microphone;

  @override
  VoidCallback? get inner => switch (page) {
    RecognitionPage.wall => wallBack,
    RecognitionPage.song => songBack,
    _ => null,
  };

  @override
  ({String message, String thanks, String closer, String missed, String quiet})
  get texts {
    final l10n = context.l10n;
    return (
      message: l10n.recognizeComputerListeningMessage,
      thanks: l10n.recognizeLouderThanks,
      closer: l10n.recognizeLouderTitle,
      missed: l10n.recognizeComputerNoMatchMessage,
      quiet: l10n.recognizeLouderMessage,
    );
  }

  @override
  void onBackground() {
    final layout = _layout;
    if (layout == null) return;
    bool under(double x, double y) => stage.isOverSong(layout.at(x, y));
    final side = !leaving && under(0, layout.size.height / 2);
    // Further in than the words begin, for the time their colour takes.
    _reach.value = (
      side: side,
      back: under(layout.back.dx + 90, layout.barMiddle),
      start: under(layout.start + 110, layout.rowMiddle),
      end: under(layout.end - 40, layout.headTop + 18),
      colors: stage.songColors,
    );
    stage.coverEdge = coverEdgeOn(
      side || Theme.of(context).brightness == Brightness.dark,
    );
  }

  /// A window made much larger gets a sharper cover.
  void _sharpen() {
    final (song, piece) = (this.song, stage.song);
    if (song == null || piece == null || page != RecognitionPage.song) return;
    if (_drawnFor == 0) _drawnFor = coverWidth;
    if (coverWidth <= _drawnFor * 1.2) return;
    _drawnFor = coverWidth;
    HomePlaceArt? art;
    art = recognitionArt(context, song, coverWidth, () {
      final made = art;
      if (made == null || made == piece.art) return wake();
      if (!mounted || stage.song != piece || made.picture == null) {
        return made.dispose();
      }
      piece.art.dispose();
      piece.art = made;
      wake();
    });
  }

  // ---- a song's menu

  @override
  Future<void> openMenu(
    RecognizedSong song,
    Offset at,
    BuildContext from,
  ) async {
    final match = song == this.song && looked
        ? this.match
        : await widget.onFind(song);
    if (!mounted || !from.mounted) return;
    showDeskSongMenu(
      from,
      song: song,
      at: at,
      play: match == null
          ? null
          : playOf(
              song,
              match,
              ref.read(
                mediaItemPlaybackUiProvider((id: match.path, path: match.path)),
              ),
              hasPlayer: ref.read(playerUiEnabledProvider),
            ),
      search: match == null && searches ? searchOf(song) : null,
      shazam: shazamOf(song),
      onAddToPlaylist: match == null
          ? null
          : () => unawaited(_addToPlaylist(match)),
    );
  }

  Future<void> _addToPlaylist(RecognitionLibraryMatch match) async {
    final track = await ref.read(
      playerCollectionTrackProvider(
        MediaItem(
          id: match.path,
          title: match.title,
          artist: match.artist,
          album: match.album,
        ),
      ).future,
    );
    if (mounted) await showAddTracksToPlaylistSheet(context, ref, [track]);
  }

  // ---- drawing

  /// Whether the window is so narrow that its bar lies under the page.
  static bool _isNarrowWindow(BuildContext context) =>
      View.of(context).physicalSize.width /
          View.of(context).devicePixelRatio /
          AdaptiveUiScale.of(context) <
      desktopNarrowBreakpoint;

  @override
  Widget build(BuildContext context) {
    final state = watchState();
    final history = watchHistory();
    final narrow = _isNarrowWindow(context);
    final taken = narrow && desktopTitleBarInContentFor(context)
        ? desktopTitleBarHeightFor(context) - 8
        : 0.0;
    final bottom = MediaQuery.paddingOf(context).bottom;
    final text = MediaQuery.textScalerOf(context).scale(100) / 100;
    final rtl = Directionality.of(context) == TextDirection.rtl;
    // The song that was just heard joins the others once it is shown.
    final songs = folding
        ? [
            for (final other in history)
              if (other.historyKey != song?.historyKey) other,
          ]
        : history;
    return PopScope<String>(
      canPop: inner == null,
      onPopInvokedWithResult: (popped, _) {
        if (!popped) inner?.call();
      },
      child: Semantics(
        namesRoute: true,
        label: context.l10n.recognizeTitle,
        explicitChildNodes: true,
        child: FocusScope(
          node: scope,
          autofocus: true,
          onKeyEvent: onKey,
          child: Material(
            type: MaterialType.transparency,
            child: LayoutBuilder(
              builder: (context, constraints) {
                final layout = DeskLayout(
                  size: constraints.biggest,
                  bottom: bottom,
                  taken: taken,
                  text: text,
                  overBar: narrow,
                  rtl: rtl,
                  hasSongs: songs.isNotEmpty,
                );
                if (layout != _layout) {
                  _layout = layout;
                  refresh();
                  _sharpen();
                }
                return _page(context, state, songs);
              },
            ),
          ),
        ),
      ),
    );
  }

  Widget _page(
    BuildContext context,
    MusicRecognitionState state,
    List<RecognizedSong> history,
  ) {
    final scheme = Theme.of(context).colorScheme;
    final layout = this.layout;
    onSpace = onEnter = null;
    final showsRow =
        layout.showsRow &&
        page != RecognitionPage.wall &&
        !(layout.isNarrow && page == RecognitionPage.song);
    final body = switch (page) {
      RecognitionPage.listen ||
      RecognitionPage.ready => _sayPage(state, history),
      RecognitionPage.wall => _wallPage(history),
      RecognitionPage.song => _songPage(),
    };
    return ClipRect(
      child: Stack(
        key: screenKey,
        fit: StackFit.expand,
        children: [
          RepaintBoundary(
            child: CustomPaint(
              painter: RecognitionPainter(
                stage: stage,
                scheme: scheme,
                ahead: false,
                repaint: background,
              ),
            ),
          ),
          // The window around the page takes the colour of the song too.
          ValueListenableBuilder(
            valueListenable: _reach,
            builder: (context, reach, _) => switch (reach.colors) {
              final colors? when reach.side => PageGround(
                color: colors.page,
                container: colors.tonal,
                child: const SizedBox.shrink(),
              ),
              _ => const SizedBox.shrink(),
            },
          ),
          IgnorePointer(
            ignoring: leaving,
            child: AnimatedOpacity(
              opacity: returns ? 0 : 1,
              duration: const Duration(milliseconds: 120),
              child: Stack(
                fit: StackFit.expand,
                children: [
                  _heroTarget(state),
                  NotificationListener<ScrollNotification>(
                    onNotification: (_) {
                      // What the stage draws keeps to its place.
                      frame.value++;
                      return false;
                    },
                    child: RecognitionPageSwap(
                      child: _sized(
                        ValueKey(switch (page) {
                          RecognitionPage.wall => RecognitionPage.wall,
                          RecognitionPage.song => song?.historyKey,
                          _ => RecognitionPage.ready,
                        }),
                        body,
                      ),
                    ),
                  ),
                  RecognitionPageSwap(
                    child: showsRow
                        ? _sized(const ValueKey(true), _row(state, history))
                        : const SizedBox.shrink(key: ValueKey(false)),
                  ),
                ],
              ),
            ),
          ),
          IgnorePointer(
            child: RepaintBoundary(
              child: CustomPaint(
                painter: RecognitionPainter(
                  stage: stage,
                  scheme: scheme,
                  ahead: true,
                  repaint: frame,
                ),
              ),
            ),
          ),
          _backButton(),
        ],
      ),
    );
  }

  /// A page that fades out keeps the size it was laid out for, whatever the
  /// window does.
  Widget _sized(Key key, Widget child) => OverflowBox(
    key: key,
    alignment: AlignmentDirectional.topStart,
    minWidth: layout.size.width,
    maxWidth: layout.size.width,
    minHeight: layout.size.height,
    maxHeight: layout.size.height,
    child: child,
  );

  Widget _backButton() {
    final back = MaterialLocalizations.of(context).backButtonTooltip;
    return PositionedDirectional(
      start: layout.back.dx,
      top: layout.back.dy,
      width: 40,
      height: 40,
      child: AnimatedOpacity(
        opacity: returns ? 0 : 1,
        duration: const Duration(milliseconds: 120),
        child: RecognitionRise(
          delay: route == null ? 0 : openingWait - .1,
          distance: 0,
          child: ValueListenableBuilder(
            valueListenable: _reach,
            builder: (context, reach, _) => DeskInk(
              color: reach.back
                  ? reach.colors!.ink
                  : Theme.of(context).colorScheme.onSurface,
              builder: (context, color) => AppIconButton(
                tooltip: context.l10n.desktopShortcutTooltip(
                  back,
                  desktopShortcutLabel(
                    const SingleActivator(LogicalKeyboardKey.escape),
                  ),
                ),
                color: color,
                padding: const EdgeInsets.all(8),
                constraints: const BoxConstraints.tightFor(
                  width: 40,
                  height: 40,
                ),
                icon: const AppIcon.adaptive(Icons.arrow_back),
                onPressed: () => Navigator.maybePop(context),
              ),
            ),
          ),
        ),
      ),
    );
  }

  void _hover(bool over) {
    stage.hover(over);
    wake();
  }

  /// What a pointer finds where the large shape or a cover is drawn.
  Widget _heroTarget(MusicRecognitionState state) {
    final place = switch (page) {
      RecognitionPage.song => layout.found,
      RecognitionPage.wall => null,
      RecognitionPage.ready => layout.ready,
      RecognitionPage.listen
          when state.phase == RecognitionPhase.noMatch && !folding =>
        layout.failed,
      RecognitionPage.listen => null,
    };
    if (place == null || page == RecognitionPage.song) stage.hover(false);
    if (place == null) return const SizedBox.shrink();
    final song = this.song;
    return Positioned.fromRect(
      rect: Rect.fromCircle(center: place.middle, radius: place.radius * .9),
      // The button beside it does the same for the keys and a screen reader.
      child: ExcludeSemantics(
        child: ClipOval(
          child: page == RecognitionPage.song
              ? GestureDetector(
                  behavior: HitTestBehavior.opaque,
                  onSecondaryTapUp: song == null
                      ? null
                      : (details) =>
                            openMenu(song, details.globalPosition, context),
                )
              : MouseRegion(
                  cursor: controlCursor(context),
                  onEnter: (_) => _hover(true),
                  onExit: (_) => _hover(false),
                  child: GestureDetector(
                    behavior: HitTestBehavior.opaque,
                    onTap: listen,
                  ),
                ),
        ),
      ),
    );
  }

  Widget _row(MusicRecognitionState state, List<RecognizedSong> history) =>
      ValueListenableBuilder(
        valueListenable: _reach,
        builder: (context, reach, _) => DeskRow(
          layout: layout,
          stage: stage,
          songs: history,
          keys: songKeys,
          actions: (onOpen: open, onMenu: openMenu),
          onAll: () => toWall(rowSongs),
          dims: page == RecognitionPage.listen && (state.isBusy || folding),
          open: page == RecognitionPage.song ? song?.historyKey : null,
          over: (reach.start, reach.end),
          wait: stage.flying.value.any((id) => id != song?.historyKey)
              ? null
              // The foot of the page is there last.
              : wordsWait + (wordsWait == openingWait ? .14 : 0),
        ),
      );

  Widget _sayPage(MusicRecognitionState state, List<RecognizedSong> history) {
    final l10n = context.l10n;
    final ready = page == RecognitionPage.ready;
    // The last words stay while they fade for the song.
    final (title, message) = ready
        ? (l10n.recognizeIdleTitle, l10n.recognizeComputerIdleMessage)
        : state.phase == RecognitionPhase.result
        ? _said ?? wordsOf(state)
        : _said = wordsOf(state);
    // Where there is no room for the row, a button leads to the songs.
    final list = history.isEmpty || layout.showsRow
        ? null
        : ExpressiveAction(
            icon: Icons.history,
            label: l10n.recognizeHistory,
            onTap: () => toWall(const []),
          );
    final (lead, quiet, other) = ready
        ? (
            ExpressiveAction(
              icon: Icons.mic,
              label: l10n.recognizeStartListening,
              onTap: listen,
            ),
            false,
            list,
          )
        : switch (offersOf(state, history)) {
            (final lead, final quiet, final other)
                when other?.icon == Icons.history =>
              (lead, quiet, list),
            final offers => offers,
          };
    final off =
        !ready &&
        state.phase == RecognitionPhase.permissionDenied &&
        state.canOpenSettings;
    final path = !off
        ? null
        : switch (defaultTargetPlatform) {
            TargetPlatform.macOS => l10n.recognizeMicrophonePathMac,
            TargetPlatform.windows => l10n.recognizeMicrophonePathWindows,
            _ => null,
          };
    if (!folding) {
      for (final action in [lead, ?other]) {
        switch (deskKeyOf(action)) {
          case DeskKey.space:
            onSpace = action.onTap;
          case DeskKey.enter:
            onEnter = action.onTap;
          case null:
        }
      }
    }
    return DeskSay(
      layout: layout,
      title: title,
      message: message,
      path: path,
      lead: lead,
      quiet: quiet,
      other: other,
      note: ready ? l10n.recognizeComputerServiceNote : null,
      wait: wordsWait,
      gone: folding,
    );
  }

  Widget _wallPage(List<RecognizedSong> history) {
    onSpace = listen;
    return Stack(
      children: [
        Positioned(
          top: layout.wallTop - 6,
          left: 0,
          right: 0,
          bottom: 0,
          child: DeskWall(
            layout: layout,
            stage: stage,
            songs: history,
            keys: songKeys,
            actions: (onOpen: open, onMenu: openMenu),
            offset: wallOffset,
            onMoved: (offset) => wallOffset = offset,
            wait: wordsWait,
            rises: stage.clock - changedAt < .3,
          ),
        ),
        Positioned.fill(
          child: DeskWallHead(
            layout: layout,
            wait: wordsWait,
            onClear: widget.onClearHistory,
            onListen: listen,
            onHover: _hover,
          ),
        ),
      ],
    );
  }

  Widget _songPage() {
    final song = this.song;
    if (song == null) return const SizedBox.shrink();
    return Stack(
      children: [
        DeskColumn(
          layout: layout,
          top: layout.isNarrow ? layout.songTop : layout.top,
          foot: layout.isNarrow ? layout.bar - 12 : layout.foot,
          line: layout.songTop,
          children: [
            Consumer(
              builder: (context, ref, _) {
                final offers = songOffers(ref, song);
                onSpace = listen;
                onEnter = offers.lead.onTap;
                return DeskSongInfo(
                  layout: layout,
                  song: song,
                  offers: offers,
                  colors: colors ?? ownColors(),
                  wait: wordsWait,
                );
              },
            ),
          ],
        ),
      ],
    );
  }
}
