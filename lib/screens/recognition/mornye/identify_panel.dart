part of 'mornye_identify.dart';

/// The panel of a tablet or a computer, with the songs under the song.
extension on _MornyeIdentifyState {
  Widget _panel(MusicRecognitionState state, List<RecognizedSong> songs) {
    final form = _form;
    final l10n = context.l10n;
    final IdentifyForm(:art, :edge) = form;
    final computer = form == IdentifyForm.computer;
    final line = BoxDecoration(border: Border(top: IdentifyForm.line(context)));
    final now = Padding(
      padding: EdgeInsets.fromLTRB(edge, edge, edge, edge - 1),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          _art(state),
          SizedBox(width: computer ? 14 : 16),
          Expanded(
            child: ConstrainedBox(
              constraints: BoxConstraints(minHeight: art),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  _words(state),
                  Padding(
                    padding: const EdgeInsets.only(top: 8),
                    child: _actions(state),
                  ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
    final heading = Container(
      decoration: line,
      padding: EdgeInsets.fromLTRB(
        edge,
        computer ? 6 : 2,
        edge,
        computer ? 1 : 0,
      ),
      child: Row(
        children: [
          Expanded(
            child: Semantics(
              header: true,
              child: Text(
                l10n.recognizeHistory,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: form.heading(context),
              ),
            ),
          ),
          _clear(),
        ],
      ),
    );
    final note = Container(
      decoration: line,
      padding: EdgeInsets.fromLTRB(
        edge,
        computer ? 8 : 10,
        edge,
        computer ? 11 : 14,
      ),
      child: Text(
        computer
            ? l10n.recognizeComputerServiceNote
            : l10n.recognizeServiceNote,
        style: form.small(context),
      ),
    );
    final row = IdentifySongs.rowHeight(context, form);
    // A phone on its side has no room for a list of its own in the panel.
    final insets = MediaQuery.paddingOf(context);
    final end = MediaQuery.sizeOf(context).height - insets.bottom - form.margin;
    final room = end - insets.top - form.margin;
    final large = MediaQuery.textScalerOf(context).scale(10) / 10;
    final rest = art * large + 140;
    final low = room < rest + row * 3;
    // The songs rather than the search field give way.
    final top = IdentifyScope.maybeOf(context)?.top;
    final under = top == null ? 0.0 : end - top;
    final Widget panel = low
        ? CustomScrollView(
            controller: _songs,
            primary: false,
            shrinkWrap: true,
            slivers: [
              SliverToBoxAdapter(child: now),
              if (songs.isNotEmpty) ...[
                SliverToBoxAdapter(child: heading),
                _songList(state, songs),
              ],
              SliverToBoxAdapter(child: note),
            ],
          )
        : Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              now,
              if (songs.isNotEmpty) ...[
                heading,
                Flexible(
                  child: CustomSingleChildLayout(
                    delegate: _SongsRoom(
                      row: row,
                      songs: songs.length,
                      most: computer ? 4 : 3,
                    ),
                    child: CustomScrollView(
                      controller: _songs,
                      primary: false,
                      slivers: [_songList(state, songs)],
                    ),
                  ),
                ),
              ],
              note,
            ],
          );
    final motion = AppMotion.surface(context);
    return ConstrainedBox(
      constraints: BoxConstraints(
        maxHeight: !low && under >= rest + row * 2 ? under : double.infinity,
      ),
      child: motion.duration == Duration.zero
          ? panel
          : AnimatedSize(
              duration: motion.duration,
              curve: motion.curve,
              alignment: Alignment.topCenter,
              child: panel,
            ),
    );
  }
}

/// The room for the songs of a panel. Half a song tells that there are more.
class _SongsRoom extends SingleChildLayoutDelegate {
  const _SongsRoom({
    required this.row,
    required this.songs,
    required this.most,
  });

  final double row;
  final int songs;

  /// How many whole songs there are at most.
  final int most;

  static const _half = .55;

  @override
  Size getSize(BoxConstraints constraints) {
    final room = constraints.maxHeight;
    var height = row * math.min(songs, most + _half);
    if (height > room) {
      final whole = (room / row - _half).floor();
      height = whole < 1 ? room : row * (whole + _half);
    }
    return Size(constraints.maxWidth, height);
  }

  @override
  BoxConstraints getConstraintsForChild(BoxConstraints constraints) =>
      BoxConstraints.tight(getSize(constraints));

  @override
  bool shouldRelayout(_SongsRoom oldDelegate) =>
      row != oldDelegate.row ||
      songs != oldDelegate.songs ||
      most != oldDelegate.most;
}
