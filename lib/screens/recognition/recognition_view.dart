import 'dart:math' as math;

import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mornye/l10n/l10n.dart';
import 'package:mornye/models/recognized_song.dart';
import 'package:mornye/providers/music_recognition_provider.dart';
import 'package:mornye/screens/recognition/recognition_flow.dart';
import 'package:mornye/screens/recognition/recognition_parts.dart';
import 'package:mornye/screens/recognition/recognition_song.dart';
import 'package:mornye/screens/recognition/recognition_stage.dart';
import 'package:mornye/screens/recognition/recognition_swaps.dart';
import 'package:mornye/theme/app_motion.dart';
import 'package:mornye/widgets/app_icon.dart';
import 'package:mornye/widgets/app_icon_button.dart';
import 'package:mornye/widgets/expressive_actions.dart';

/// Identify Song on phones and tablets.
class RecognitionView extends RecognitionFlow {
  const RecognitionView({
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
  ConsumerState<RecognitionView> createState() => _RecognitionViewState();
}

class _RecognitionViewState extends RecognitionFlowState<RecognitionView> {
  (String, String?)? _said;

  /// Whether the page of a song is under the back button and the other one.
  final _overSong = ValueNotifier((false, false));

  @override
  void dispose() {
    _overSong.dispose();
    super.dispose();
  }

  @override
  void onBackground() {
    final rtl = Directionality.of(context) == TextDirection.rtl;
    final top = MediaQuery.paddingOf(context).top + 28;
    final left = stage.isOverSong(Offset(28, top));
    final right = stage.isOverSong(Offset(stage.size.width - 28, top));
    _overSong.value = rtl ? (right, left) : (left, right);
  }

  int get _rowCount => _rowCountFor(MediaQuery.sizeOf(context));

  static int _rowCountFor(Size size) =>
      ((math.min(size.width, 560) - 20) / 96).floor().clamp(3, 5);

  @override
  List<RecognizedSong> get rowSongs =>
      ref.read(recognitionHistoryProvider).take(_rowCount).toList();

  @override
  double get coverWidth =>
      math.min(MediaQuery.sizeOf(context).shortestSide, 460);

  @override
  Widget build(BuildContext context) {
    final state = watchState();
    final history = watchHistory();
    final scheme = Theme.of(context).colorScheme;
    final size = MediaQuery.sizeOf(context);
    final wide = size.width > size.height * 1.15;
    final page = switch (this.page) {
      RecognitionPage.listen => _listenPage(state, history, wide),
      RecognitionPage.ready => _readyPage(history, wide),
      RecognitionPage.wall => _wallPage(history),
      RecognitionPage.song => _songPage(wide),
    };
    return PopScope<String>(
      canPop: inner == null,
      onPopInvokedWithResult: (popped, _) {
        if (!popped) inner?.call();
      },
      child: Semantics(
        namesRoute: true,
        label: context.l10n.recognizeTitle,
        explicitChildNodes: true,
        child: Scaffold(
          backgroundColor: Colors.transparent,
          resizeToAvoidBottomInset: false,
          body: Stack(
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
              NotificationListener<ScrollNotification>(
                onNotification: (_) {
                  // What the stage draws keeps to its place.
                  frame.value++;
                  return false;
                },
                child: Material(
                  type: MaterialType.transparency,
                  child: IgnorePointer(
                    ignoring: leaving || folding,
                    child: AnimatedOpacity(
                      opacity: returns ? 0 : 1,
                      duration: const Duration(milliseconds: 120),
                      child: RecognitionPageSwap(
                        child: KeyedSubtree(
                          key: ValueKey(this.page),
                          child: page,
                        ),
                      ),
                    ),
                  ),
                ),
              ),
              RepaintBoundary(
                child: CustomPaint(
                  painter: RecognitionPainter(
                    stage: stage,
                    scheme: scheme,
                    ahead: true,
                    repaint: frame,
                  ),
                ),
              ),
              _bar(state, history),
            ],
          ),
        ),
      ),
    );
  }

  Widget _bar(MusicRecognitionState state, List<RecognizedSong> history) {
    final l10n = context.l10n;
    final scheme = Theme.of(context).colorScheme;
    final lists =
        history.isNotEmpty &&
        switch (page) {
          RecognitionPage.song => true,
          RecognitionPage.listen => !state.isBusy && !folding,
          _ => false,
        };
    // What the corner holds: the way to the list, or the list's Clear button.
    final corner = page == RecognitionPage.wall
        ? RecognitionPage.wall
        : lists
        ? RecognitionPage.listen
        : null;
    return ValueListenableBuilder(
      valueListenable: _overSong,
      builder: (context, over, _) {
        Color ink(bool over) =>
            over ? stage.songColors?.ink ?? scheme.onSurface : scheme.onSurface;
        final dark = over.$1 || scheme.brightness == Brightness.dark;
        return AnnotatedRegion<SystemUiOverlayStyle>(
          value: SystemUiOverlayStyle(
            statusBarColor: Colors.transparent,
            statusBarBrightness: dark ? Brightness.dark : Brightness.light,
            statusBarIconBrightness: dark ? Brightness.light : Brightness.dark,
            systemNavigationBarColor: Colors.transparent,
            systemNavigationBarIconBrightness: dark
                ? Brightness.light
                : Brightness.dark,
          ),
          child: SafeArea(
            bottom: false,
            child: Align(
              alignment: Alignment.topCenter,
              child: AnimatedOpacity(
                opacity: returns ? 0 : 1,
                duration: const Duration(milliseconds: 120),
                child: Padding(
                  padding: const EdgeInsets.all(4),
                  child: RecognitionRise(
                    delay: route == null ? 0 : .3,
                    distance: 0,
                    child: Row(
                      children: [
                        AppIconButton(
                          tooltip: MaterialLocalizations.of(
                            context,
                          ).backButtonTooltip,
                          color: ink(over.$1),
                          icon: const AppIcon.adaptive(Icons.arrow_back),
                          onPressed: () => Navigator.maybePop(context),
                        ),
                        const Spacer(),
                        AnimatedSwitcher(
                          duration: MediaQuery.disableAnimationsOf(context)
                              ? Duration.zero
                              : const Duration(milliseconds: 150),
                          transitionBuilder: (child, animation) =>
                              IgnorePointer(
                                ignoring: child.key != ValueKey(corner),
                                child: FadeTransition(
                                  opacity: animation,
                                  child: child,
                                ),
                              ),
                          child: KeyedSubtree(
                            key: ValueKey(corner),
                            child: switch (corner) {
                              RecognitionPage.listen => AppIconButton(
                                tooltip: l10n.recognizeHistory,
                                color: ink(over.$2),
                                icon: const AppIcon.adaptive(Icons.history),
                                onPressed: () => toWall(const []),
                              ),
                              RecognitionPage.wall => AppIconButton(
                                tooltip: l10n.recognizeClearHistory,
                                icon: const AppIcon.adaptive(
                                  Icons.delete_sweep_outlined,
                                ),
                                onPressed: widget.onClearHistory,
                              ),
                              _ => const SizedBox.square(dimension: 48),
                            },
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ),
          ),
        );
      },
    );
  }

  EdgeInsets get _around {
    final padding = MediaQuery.paddingOf(context);
    return EdgeInsets.fromLTRB(
      padding.left + 16,
      padding.top + 56,
      padding.right + 16,
      padding.bottom + 20,
    );
  }

  /// A picture with its words and buttons below it, or beside it in a wide
  /// window. Words that need more room than there is can scroll.
  Widget _split({
    required bool wide,
    required Widget picture,
    required Widget words,
  }) {
    final around = _around;
    final text = Center(
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 440),
        child: words,
      ),
    );
    if (wide) return _beside(picture, text);
    return Padding(
      padding: around.copyWith(bottom: 0),
      child: LayoutBuilder(
        builder: (context, constraints) => Column(
          children: [
            Expanded(child: picture),
            ConstrainedBox(
              constraints: BoxConstraints(
                maxHeight: constraints.maxHeight * .8,
              ),
              child: SingleChildScrollView(
                padding: EdgeInsets.only(bottom: around.bottom),
                child: text,
              ),
            ),
          ],
        ),
      ),
    );
  }

  /// [picture] beside [words], which scroll over the whole height when a
  /// phone on its side has too little of it.
  Widget _beside(Widget picture, Widget words) {
    final around = _around;
    final low = MediaQuery.sizeOf(context).height < 480;
    final top = low ? around.top - 44 : around.top;
    return Padding(
      padding: EdgeInsets.only(left: around.left, right: around.right),
      child: Row(
        spacing: 24,
        children: [
          Expanded(
            child: Padding(
              padding: EdgeInsets.only(top: top, bottom: around.bottom),
              child: picture,
            ),
          ),
          Expanded(
            child: Center(
              child: SingleChildScrollView(
                padding: EdgeInsetsDirectional.only(
                  top: top,
                  bottom: around.bottom,
                  // The button in the corner.
                  end: low ? 44 : 0,
                ),
                child: words,
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _listenPage(
    MusicRecognitionState state,
    List<RecognizedSong> history,
    bool wide,
  ) {
    // The last words stay while they fade for the song.
    final (title, message) = state.phase == RecognitionPhase.result
        ? _said ?? wordsOf(state)
        : _said = wordsOf(state);
    final (lead, quiet, other) = offersOf(state, history);
    final motion = AppMotion.surface(context);
    final offers = Column(
      key: ValueKey((lead.icon, other?.icon)),
      crossAxisAlignment: CrossAxisAlignment.stretch,
      spacing: 8,
      children: [
        ExpressiveLeadButton(action: lead, tonal: quiet),
        if (other != null) ExpressiveLeadButton(action: other, tonal: true),
      ],
    );
    return _split(
      wide: wide,
      picture: RecognitionSeat(
        stage: stage,
        id: RecognitionPage.listen,
        fill: .92,
        most: 212,
        child: GestureDetector(
          behavior: HitTestBehavior.opaque,
          excludeFromSemantics: true,
          onTap: state.phase == RecognitionPhase.noMatch ? listen : null,
          child: const SizedBox.expand(),
        ),
      ),
      words: AnimatedOpacity(
        opacity: folding ? 0 : 1,
        duration: const Duration(milliseconds: 140),
        child: Column(
          children: [
            RecognitionRise(
              delay: wordsWait,
              child: _Words(title: title, message: message),
            ),
            const SizedBox(height: 24),
            RecognitionRise(
              delay: wordsWait + .06,
              distance: 48,
              child: motion.duration == Duration.zero
                  ? offers
                  : AnimatedSize(
                      alignment: Alignment.bottomCenter,
                      clipBehavior: Clip.none,
                      duration: motion.duration,
                      curve: motion.curve,
                      child: AnimatedSwitcher(
                        duration: motion.duration * .5,
                        reverseDuration: motion.duration * .25,
                        layoutBuilder: (current, previous) => Stack(
                          // The two old buttons fade over the room of one.
                          clipBehavior: Clip.none,
                          alignment: Alignment.bottomCenter,
                          children: [
                            for (final child in previous)
                              Positioned(
                                left: 0,
                                right: 0,
                                bottom: 0,
                                child: ExcludeSemantics(child: child),
                              ),
                            ?current,
                          ],
                        ),
                        child: offers,
                      ),
                    ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _button(Object seat, {double fill = 1, double most = 160}) =>
      RecognitionSeat(
        stage: stage,
        id: seat,
        fill: fill,
        most: most,
        child: Center(
          child: LayoutBuilder(
            builder: (context, constraints) => SizedBox.square(
              dimension: math.min(
                most * 2,
                constraints.biggest.shortestSide * fill,
              ),
              child: Semantics(
                button: true,
                container: true,
                label: context.l10n.recognizeStartListening,
                onTap: listen,
                child: GestureDetector(
                  behavior: HitTestBehavior.opaque,
                  excludeFromSemantics: true,
                  onTap: listen,
                ),
              ),
            ),
          ),
        ),
      );

  Widget _readyPage(List<RecognizedSong> history, bool wide) {
    final l10n = context.l10n;
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final songs = history.take(_rowCount).toList();
    final heading = RecognitionRise(
      delay: wordsWait,
      child: _Words(
        title: l10n.recognizeIdleTitle,
        message: l10n.recognizeIdleMessage,
        lines: 1,
      ),
    );
    final below = Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        if (songs.isNotEmpty) ...[
          RecognitionRise(
            delay: wordsWait + .1,
            child: Row(
              children: [
                Expanded(
                  child: Semantics(
                    header: true,
                    child: Text(
                      l10n.recognizeHistory,
                      style: theme.textTheme.titleMedium?.copyWith(
                        color: scheme.onSurface,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ),
                ),
                TextButton(
                  onPressed: () => toWall(songs),
                  child: Text(l10n.searchShowAll),
                ),
              ],
            ),
          ),
          const SizedBox(height: 4),
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            spacing: 14,
            children: [
              for (var i = 0; i < _rowCount; i++)
                Expanded(
                  child: i >= songs.length
                      ? const SizedBox.shrink()
                      : RecognitionSongCell(
                          key: ValueKey(songs[i].historyKey),
                          stage: stage,
                          song: songs[i],
                          seat: seatOf(
                            RecognitionPage.ready,
                            songs[i].historyKey,
                          ),
                          delay:
                              (route != null && stage.clock < .5
                                  ? wordsWait
                                  : 0) +
                              .06 +
                              i * .035,
                          wordsWait: wordsWait,
                          onTap: () => open(songs[i]),
                        ),
                ),
            ],
          ),
          const SizedBox(height: 18),
        ],
        RecognitionRise(
          delay: wordsWait + .2,
          child: Text(
            l10n.recognizeServiceNote,
            textAlign: TextAlign.center,
            style: theme.textTheme.bodySmall?.copyWith(
              color: scheme.onSurfaceVariant,
            ),
          ),
        ),
      ],
    );
    final button = _button(RecognitionPage.ready, fill: .88, most: 168);
    if (wide) {
      return _beside(
        button,
        Column(children: [heading, const SizedBox(height: 24), below]),
      );
    }
    final around = _around;
    return Padding(
      padding: around.copyWith(bottom: 0),
      child: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 560),
          child: LayoutBuilder(
            builder: (context, constraints) {
              final height = constraints.maxHeight - around.bottom;
              return SingleChildScrollView(
                padding: EdgeInsets.only(bottom: around.bottom),
                child: ConstrainedBox(
                  constraints: BoxConstraints(minHeight: height),
                  child: Column(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      heading,
                      SizedBox(
                        // What the words leave, never less than a thumb needs.
                        height: math.max(168, height * .46),
                        child: button,
                      ),
                      below,
                    ],
                  ),
                ),
              );
            },
          ),
        ),
      ),
    );
  }

  Widget _wallPage(List<RecognizedSong> history) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final media = MediaQuery.of(context);
    final around = _around;
    const gap = 16.0;
    final width = media.size.width - around.horizontal;
    final columns = (width / 132).floor().clamp(3, 8);
    final cell = (width - gap * (columns - 1)) / columns;
    final rising = stage.clock - changedAt < .3;
    var shown = 0;
    return Padding(
      padding: EdgeInsets.only(top: around.top),
      child: Stack(
        children: [
          Positioned.fill(
            child: RecognitionWallScroll(
              offset: wallOffset,
              onMoved: (offset) => wallOffset = offset,
              slivers: [
                SliverPadding(
                  padding: EdgeInsets.fromLTRB(around.left, 4, around.right, 0),
                  sliver: SliverToBoxAdapter(
                    child: RecognitionRise(
                      delay: wordsWait,
                      child: Semantics(
                        header: true,
                        child: Text(
                          context.l10n.recognizeHistory,
                          style: theme.textTheme.headlineMedium?.copyWith(
                            color: scheme.onSurface,
                            fontWeight: FontWeight.w700,
                            letterSpacing: -.4,
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
                for (final (day, songs) in songsByDay(context, history))
                  SliverPadding(
                    padding: EdgeInsets.fromLTRB(
                      around.left,
                      18,
                      around.right,
                      0,
                    ),
                    sliver: SliverMainAxisGroup(
                      slivers: [
                        SliverToBoxAdapter(
                          child: Padding(
                            padding: const EdgeInsets.only(bottom: 10),
                            child: RecognitionRise(
                              delay: wordsWait + .04,
                              child: Semantics(
                                header: true,
                                child: Text(
                                  day,
                                  style: theme.textTheme.titleSmall?.copyWith(
                                    color: scheme.onSurfaceVariant,
                                  ),
                                ),
                              ),
                            ),
                          ),
                        ),
                        () {
                          final first = shown;
                          shown += songs.length;
                          return SliverGrid.builder(
                            itemCount: songs.length,
                            gridDelegate:
                                SliverGridDelegateWithFixedCrossAxisCount(
                                  crossAxisCount: columns,
                                  crossAxisSpacing: gap,
                                  mainAxisSpacing: 14,
                                  mainAxisExtent: RecognitionSongCell.heightFor(
                                    context,
                                    cell,
                                    showArtist: true,
                                  ),
                                ),
                            itemBuilder: (context, index) =>
                                RecognitionSongCell(
                                  key: ValueKey(songs[index].historyKey),
                                  stage: stage,
                                  song: songs[index],
                                  seat: seatOf(
                                    RecognitionPage.wall,
                                    songs[index].historyKey,
                                  ),
                                  showArtist: true,
                                  delay: rising
                                      ? math.min(.42, (first + index) * .028)
                                      : null,
                                  wordsWait: wordsWait,
                                  onTap: () => open(songs[index]),
                                ),
                          );
                        }(),
                      ],
                    ),
                  ),
                SliverPadding(
                  padding: EdgeInsets.only(bottom: around.bottom + 112),
                ),
              ],
            ),
          ),
          Align(
            alignment: Alignment.bottomCenter,
            child: Padding(
              padding: EdgeInsets.only(bottom: around.bottom),
              child: SizedBox.square(
                dimension: 90,
                child: _button(RecognitionPage.wall, most: 45),
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _songPage(bool wide) {
    final song = this.song;
    if (song == null) return const SizedBox.shrink();
    return _split(
      wide: wide,
      picture: RecognitionSeat(
        stage: stage,
        id: RecognitionPage.song,
        fill: .98,
        most: 230,
      ),
      words: Consumer(
        builder: (context, ref, _) {
          final offers = songOffers(ref, song);
          return RecognitionSongInfo(
            song: song,
            standing: offers.standing,
            colors: colors ?? ownColors(),
            lead: offers.lead,
            others: offers.others,
          );
        },
      ),
    );
  }
}

/// What the page says: a heading and a line that keeps its room when there
/// is nothing to say under it.
class _Words extends StatelessWidget {
  const _Words({required this.title, required this.message, this.lines = 2});

  final String title;
  final String? message;
  final int lines;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final small = theme.textTheme.bodyLarge?.copyWith(
      color: scheme.onSurfaceVariant,
    );
    final room =
        MediaQuery.textScalerOf(context).scale(small?.fontSize ?? 16) *
        (small?.height ?? 1.5) *
        lines;
    return Column(
      children: [
        RecognitionWordSwap(
          child: Semantics(
            key: ValueKey(title),
            header: true,
            liveRegion: true,
            child: Text(
              title,
              textAlign: TextAlign.center,
              style: theme.textTheme.headlineMedium?.copyWith(
                color: scheme.onSurface,
                fontWeight: FontWeight.w700,
                letterSpacing: -.4,
              ),
            ),
          ),
        ),
        const SizedBox(height: 6),
        ConstrainedBox(
          constraints: BoxConstraints(minHeight: room),
          child: RecognitionWordSwap(
            child: message == null
                ? const SizedBox(width: double.infinity)
                : Text(
                    message!,
                    key: ValueKey(message),
                    textAlign: TextAlign.center,
                    style: small,
                  ),
          ),
        ),
      ],
    );
  }
}
