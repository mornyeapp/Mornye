part of 'mornye_identify.dart';

/// The sheet of a phone, with the songs behind the song.
extension on _MornyeIdentifyState {
  /// How much of the screen the songs take.
  static const _songsShare = .82;

  Widget _sheet(MusicRecognitionState state, List<RecognizedSong> songs) {
    final screen = MediaQuery.sizeOf(context);
    final top = MediaQuery.viewPaddingOf(context).top;
    final most = math.max(0.0, screen.height - top - 12);
    if (songs.isEmpty && _lists) {
      // They were cleared from here.
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) _showSongs(false);
      });
    }
    return PopScope(
      canPop: !_lists,
      onPopInvokedWithResult: (popped, _) {
        if (popped) return;
        final beside = _pressedBeside;
        if (beside != null &&
            DateTime.now().difference(beside) <
                const Duration(milliseconds: 100)) {
          Navigator.pop(context);
        } else {
          _showSongs(false);
        }
      },
      child: ConstrainedBox(
        constraints: BoxConstraints(maxHeight: most),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const AppSheetHandle(margin: EdgeInsets.only(top: 8, bottom: 4)),
            Flexible(
              child: _SheetTurn(
                turn: _turn,
                lists: _lists,
                width: screen.width,
                songsHeight: math.min(most, screen.height * _songsShare) - 16,
                song: _songPage(state, songs),
                songs: (context) => _songsPage(state, songs),
              ),
            ),
          ],
        ),
      ),
    );
  }

  /// The room between the last line and the end of the screen.
  double get _foot => math.max(16, MediaQuery.viewPaddingOf(context).bottom);

  Widget _songPage(MusicRecognitionState state, List<RecognizedSong> songs) {
    final form = _form;
    final l10n = context.l10n;
    return SingleChildScrollView(
      primary: false,
      physics: const ClampingScrollPhysics(),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Padding(
            padding: EdgeInsetsDirectional.only(start: form.edge, end: 10),
            child: Row(
              children: [
                Expanded(
                  child: Semantics(
                    header: true,
                    child: Text(
                      l10n.recognizeTitle,
                      style: form.title(context).copyWith(fontSize: 20),
                    ),
                  ),
                ),
                IdentifyDisc(
                  icon: Icons.close,
                  label: l10n.dialogClose,
                  size: 36,
                  onPressed: () => Navigator.pop(context),
                ),
              ],
            ),
          ),
          const SizedBox(height: 8),
          _art(state),
          const SizedBox(height: 18),
          ConstrainedBox(
            constraints: const BoxConstraints(minHeight: 148),
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 24),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                // The buttons stay where they are, whatever is said.
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  _words(state),
                  Padding(
                    padding: const EdgeInsets.only(top: 16),
                    child: ConstrainedBox(
                      constraints: BoxConstraints(minHeight: form.capsule),
                      child: _actions(state),
                    ),
                  ),
                ],
              ),
            ),
          ),
          if (songs.isEmpty)
            SizedBox(height: _foot + 8)
          else
            Padding(
              padding: const EdgeInsets.only(top: 10),
              child: InkWell(
                onTap: () => _showSongs(true),
                child: Padding(
                  padding: EdgeInsets.symmetric(horizontal: form.edge),
                  child: Container(
                    decoration: BoxDecoration(
                      border: Border(top: IdentifyForm.line(context)),
                    ),
                    padding: EdgeInsets.only(bottom: _foot),
                    child: ConstrainedBox(
                      constraints: const BoxConstraints(minHeight: 52),
                      child: Row(
                        children: [
                          Expanded(
                            child: Text(
                              l10n.recognizeHistory,
                              style: form.song(context),
                            ),
                          ),
                          AppIcon(
                            Icons.chevron_right,
                            size: 16,
                            color: Theme.of(
                              context,
                            ).colorScheme.onSurface.withValues(alpha: .3),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  }

  Widget _songsPage(MusicRecognitionState state, List<RecognizedSong> songs) {
    final form = _form;
    return Column(
      children: [
        Stack(
          alignment: Alignment.center,
          children: [
            Padding(
              padding: EdgeInsetsDirectional.only(start: 10, end: form.edge),
              child: Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  IdentifyDisc(
                    icon: Icons.arrow_back,
                    label: MaterialLocalizations.of(context).backButtonTooltip,
                    size: 36,
                    onPressed: () => _showSongs(false),
                  ),
                  _clear(),
                ],
              ),
            ),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 80),
              child: Semantics(
                header: true,
                child: Text(
                  context.l10n.recognizeHistory,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: form.heading(context),
                ),
              ),
            ),
          ],
        ),
        Expanded(
          child: CustomScrollView(
            controller: _songs,
            primary: false,
            slivers: [
              _songList(state, songs),
              SliverToBoxAdapter(child: SizedBox(height: _foot + 16)),
            ],
          ),
        ),
      ],
    );
  }
}

/// Moves between the song and the songs. The sheet is as tall as the one
/// that stays.
class _SheetTurn extends StatelessWidget {
  const _SheetTurn({
    required this.turn,
    required this.lists,
    required this.width,
    required this.songsHeight,
    required this.song,
    required this.songs,
  });

  final Animation<double> turn;
  final bool lists;
  final double width;
  final double songsHeight;
  final Widget song;
  final WidgetBuilder songs;

  @override
  Widget build(BuildContext context) {
    final slides = MediaQuery.disableAnimationsOf(context) ? 0.0 : width;
    final way = Directionality.of(context) == TextDirection.rtl ? -1.0 : 1.0;
    // Build the list on demand, once for the whole turn in either direction.
    final history = Builder(builder: songs);
    Widget page(double off, double shown, Widget child) => Visibility(
      visible: shown > 0,
      maintainState: true,
      child: IgnorePointer(
        ignoring: shown < .5,
        child: Transform.translate(
          offset: Offset(off * slides * way, 0),
          child: Opacity(opacity: shown.clamp(0, 1), child: child),
        ),
      ),
    );
    return SizedBox(
      width: width,
      height: lists ? songsHeight : null,
      // The songs keep their height while the sheet grows small again.
      child: AnimatedBuilder(
        animation: turn,
        child: song,
        builder: (context, song) => Stack(
          clipBehavior: Clip.none,
          alignment: Alignment.topCenter,
          children: [
            page(-turn.value, 1 - turn.value, song!),
            if (lists || turn.value > 0)
              Positioned(
                top: 0,
                left: 0,
                right: 0,
                height: songsHeight,
                child: page(1 - turn.value, turn.value, history),
              ),
          ],
        ),
      ),
    );
  }
}
