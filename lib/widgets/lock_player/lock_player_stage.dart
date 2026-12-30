import 'dart:async';
import 'dart:io';

import 'package:intl/intl.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mornye/l10n/app_localizations.dart';
import 'package:mornye/models/lock_player_look.dart';
import 'package:mornye/models/lock_player_state.dart';
import 'package:mornye/models/player_look.dart';
import 'package:mornye/widgets/lock_player/lock_look_page.dart';
import 'package:mornye/widgets/lock_player/lock_player_view.dart';
import 'package:video_player/video_player.dart';

/// The words of the page in the language [l10n] speaks.
LockPlayerLabels lockPlayerLabels(AppLocalizations l10n) => LockPlayerLabels(
  previous: l10n.nowPlayingPreviousTrack,
  play: l10n.tooltipPlay,
  pause: l10n.actionPause,
  next: l10n.nowPlayingNextTrack,
  lyrics: l10n.trackLyrics,
  favorite: l10n.trackOptionAddToLoved,
  unfavorite: l10n.trackOptionRemoveFromLoved,
  unlock: l10n.lockPlayerUnlock,
  position: l10n.playbackSeekBar,
  swipeUp: l10n.lockPlayerSwipeUp,
);

/// The date as the page writes it: in short in the Mornye style, as the lock
/// screen of an iPhone has it.
String Function(DateTime day) lockPlayerDate(
  String locale, {
  required bool mornye,
}) {
  if (!mornye) return DateFormat.MMMMEEEEd(locale).format;
  final short = DateFormat.MMMEd(locale);
  return (day) => short.format(day).replaceAll(RegExp('[,،]'), '');
}

/// The lock screen player in the person's language, with the cover's video.
class LockPlayerStage extends StatelessWidget {
  const LockPlayerStage({
    super.key,
    required this.state,
    required this.lyrics,
    required this.look,
    required this.light,
    this.own,
    this.mornye = false,
    this.viewKey,
    this.ownKey,
    this.film,
    this.awake = true,
    this.leftAlone = false,
    this.picture = false,
    this.calm = false,
    this.onCommand,
    this.onUnlock,
    this.onAside,
    this.onCustomize,
  });

  final LockPlayerState state;
  final LockPlayerLyrics lyrics;
  final LockPlayerLook look;
  final bool light;

  /// The lock screen people put together, with the app's theme. Null for the
  /// app's own ones.
  final (PlayerLook, ThemeData)? own;
  final bool mornye;
  final GlobalKey<LockPlayerViewState>? viewKey;
  final GlobalKey<LockLookPageState>? ownKey;

  /// The file of the cover's video, or null.
  final String? film;
  final bool awake;
  final bool leftAlone;

  /// See [LockPlayerView.picture].
  final bool picture;
  final bool calm;
  final LockPlayerAction? onCommand;
  final VoidCallback? onUnlock;
  final VoidCallback? onAside;
  final VoidCallback? onCustomize;

  @override
  Widget build(BuildContext context) {
    if (own case (final own, final theme)) {
      return LockLookPage(
        key: ownKey,
        look: own,
        theme: theme,
        state: state,
        lyrics: lyrics,
        awake: awake,
        leftAlone: leftAlone,
        calm: calm,
        swipeSkips: look.swipeSkips,
        onCommand: onCommand,
        onUnlock: onUnlock,
        onAside: onAside,
        onCustomize: onCustomize,
      );
    }
    final l10n = AppLocalizations.of(context);
    final film = this.film;
    return LockPlayerView(
      key: viewKey,
      state: state,
      lyrics: lyrics,
      style: look.style,
      mornye: mornye,
      light: light,
      awake: awake,
      leftAlone: leftAlone,
      picture: picture,
      calm: calm,
      swipeSkips: look.swipeSkips,
      film: film == null || !look.movingCovers || !awake
          ? null
          : _CoverFilm(key: ValueKey(film), path: film, plays: state.playing),
      date: lockPlayerDate(l10n.localeName, mornye: mornye),
      labels: lockPlayerLabels(l10n),
      onCommand: onCommand,
      onUnlock: onUnlock,
      onAside: onAside,
      onCustomize: mornye ? null : onCustomize,
    );
  }
}

/// The cover's video without its sound, filling the cover's place. It shows
/// nothing until it can play.
class _CoverFilm extends StatefulWidget {
  const _CoverFilm({super.key, required this.path, required this.plays});

  final String path;
  final bool plays;

  @override
  State<_CoverFilm> createState() => _CoverFilmState();
}

class _CoverFilmState extends State<_CoverFilm> {
  late final _video = VideoPlayerController.file(
    File(widget.path),
    videoPlayerOptions: VideoPlayerOptions(mixWithOthers: true),
  );
  bool _ready = false;

  @override
  void initState() {
    super.initState();
    unawaited(_open());
  }

  Future<void> _open() async {
    try {
      await _video.initialize();
      await _video.setVolume(0);
      await _video.setLooping(true);
      if (!mounted) return;
      _video.addListener(_watch);
      setState(() => _ready = true);
      if (widget.plays) await _video.play();
    } catch (_) {
      // The still cover stays.
    }
  }

  /// A video that breaks off later gives its place back to the still cover.
  void _watch() {
    if (mounted && _ready && _video.value.hasError) {
      setState(() => _ready = false);
    }
  }

  @override
  void didUpdateWidget(_CoverFilm oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.plays == widget.plays || !_ready) return;
    unawaited(widget.plays ? _video.play() : _video.pause());
  }

  @override
  void dispose() {
    unawaited(_video.dispose());
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => AnimatedOpacity(
    opacity: _ready ? 1 : 0,
    duration: const Duration(milliseconds: 300),
    child: !_ready
        ? const SizedBox.expand()
        : ClipRect(
            child: FittedBox(
              fit: BoxFit.cover,
              child: SizedBox.fromSize(
                size: _video.value.size,
                child: VideoPlayer(_video),
              ),
            ),
          ),
  );
}
