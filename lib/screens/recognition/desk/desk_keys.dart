import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mornye/models/recognized_song.dart';
import 'package:mornye/providers/music_recognition_provider.dart';
import 'package:mornye/screens/recognition/desk/desk_cell.dart';
import 'package:mornye/screens/recognition/desk/desk_layout.dart';
import 'package:mornye/screens/recognition/desk/desk_wall.dart';
import 'package:mornye/screens/recognition/recognition_flow.dart';
import 'package:mornye/widgets/desktop/desktop_selection.dart'
    show isContextMenuKey;

/// What the keys do on Identify Song.
mixin DeskKeys<T extends RecognitionFlow> on RecognitionFlowState<T> {
  final songKeys = DeskSongKeys();
  final scope = FocusScopeNode(debugLabel: 'Identify Song');

  /// What Space and Enter press now, while nothing else has the focus.
  VoidCallback? onSpace;
  VoidCallback? onEnter;

  DeskLayout get layout;

  /// Opens the menu of [song].
  void openMenu(RecognizedSong song, Offset at, BuildContext from);

  @override
  void dispose() {
    scope.dispose();
    super.dispose();
  }

  bool get _nothingFocused => FocusManager.instance.primaryFocus == scope;

  KeyEventResult onKey(FocusNode node, KeyEvent event) {
    final held = HardwareKeyboard.instance;
    if (leaving ||
        held.isControlPressed ||
        held.isMetaPressed ||
        held.isAltPressed) {
      return KeyEventResult.ignored;
    }
    final song = this.song;
    if (isContextMenuKey(event) && _nothingFocused && song != null) {
      if (page != RecognitionPage.song) return KeyEventResult.ignored;
      final box = screenKey.currentContext!.findRenderObject()! as RenderBox;
      openMenu(song, box.localToGlobal(layout.found.middle), context);
      return KeyEventResult.handled;
    }
    if (event is KeyUpEvent) return KeyEventResult.ignored;
    final forward = layout.rtl ? -1 : 1;
    switch (event.logicalKey) {
      case LogicalKeyboardKey.space when _nothingFocused:
        if (event is KeyDownEvent && !folding) onSpace?.call();
      case LogicalKeyboardKey.enter || LogicalKeyboardKey.numpadEnter
          when _nothingFocused:
        if (event is KeyDownEvent && !folding) onEnter?.call();
      case LogicalKeyboardKey.arrowRight:
        return _step(forward, 0);
      case LogicalKeyboardKey.arrowLeft:
        return _step(-forward, 0);
      case LogicalKeyboardKey.arrowDown when page == RecognitionPage.wall:
        return _step(0, 1);
      case LogicalKeyboardKey.arrowUp when page == RecognitionPage.wall:
        return _step(0, -1);
      default:
        return KeyEventResult.ignored;
    }
    return KeyEventResult.handled;
  }

  /// The arrows walk along the songs, and from one open song to the next.
  KeyEventResult _step(int x, int y) {
    if (folding) return KeyEventResult.handled;
    final history = ref.read(recognitionHistoryProvider);
    final focused = songKeys.focused;
    if (page == RecognitionPage.wall) {
      if (history.isEmpty) return KeyEventResult.ignored;
      final next = switch (focused) {
        (_, final String key) => DeskWallPlaces(
          context,
          layout,
          history,
        ).beside(key, x, y),
        _ => _firstInView(history),
      };
      if (next != null) songKeys.focus(seatOf(page, next.historyKey));
      return KeyEventResult.handled;
    }
    final songs = rowSongs;
    if (page == RecognitionPage.song && focused == null) {
      // A song from further down has its neighbours in the whole list.
      final among = songs.contains(song) ? songs : history;
      final index = among.indexWhere(
        (other) => other.historyKey == song?.historyKey,
      );
      if (index < 0) return KeyEventResult.handled;
      final next = index + x;
      if (next >= 0 && next < among.length) open(among[next]);
      return KeyEventResult.handled;
    }
    if (songs.isEmpty) return KeyEventResult.ignored;
    final from = switch (focused) {
      (_, final String key) => songs.indexWhere(
        (song) => song.historyKey == key,
      ),
      _ => -1,
    };
    for (
      var next = from < 0 ? 0 : from + x;
      next >= 0 && next < songs.length;
      next += from < 0 ? 1 : x
    ) {
      // The place of the open song is empty.
      if (songs[next].historyKey == song?.historyKey) continue;
      songKeys.focus(seatOf(page, songs[next].historyKey));
      break;
    }
    return KeyEventResult.handled;
  }

  RecognizedSong? _firstInView(List<RecognizedSong> history) => history
      .where(
        (song) => switch (stage.placeOf(seatOf(page, song.historyKey))) {
          final place? => place.middle.dy > layout.wallTop,
          null => false,
        },
      )
      .firstOrNull;
}
