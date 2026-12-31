import 'package:flutter/foundation.dart' show ValueListenable;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mornye/models/lock_look_ready.dart';
import 'package:mornye/models/lock_player_look.dart';
import 'package:mornye/models/player_look.dart';
import 'package:mornye/models/settings.dart';
import 'package:mornye/providers/lock_player_wiring.dart';
import 'package:mornye/providers/moving_cover_wiring.dart';
import 'package:mornye/providers/settings_provider.dart';
import 'package:mornye/screens/now_playing_screen.dart';
import 'package:mornye/screens/player_look/lock_look_song.dart';
import 'package:mornye/theme/material_motion.dart';
import 'package:mornye/utils/desktop_platform.dart';
import 'package:mornye/widgets/desktop/desktop_now_playing.dart';
import 'package:mornye/widgets/lock_player/lock_player_stage.dart';
import 'package:mornye/widgets/player_look/look_playback.dart';
import 'package:mornye/widgets/player_look/look_preview.dart';
import 'package:mornye/widgets/transition_snapshot.dart';

/// Whether the app draws [look] with a page of its own, as it does until
/// people change it.
bool isAppLook(PlayerLook look) => look.isClassic || lockStyleOf(look) != null;

/// The app's own player or lock screen as it is set up here, for its card
/// among the others. It is the real page: every setting shows on it.
class AppLookPicture extends StatelessWidget {
  const AppLookPicture({
    super.key,
    required this.look,
    required this.form,
    required this.app,
    required this.moves,
    this.pictured,
  });

  /// One that [isAppLook].
  final PlayerLook look;
  final LookForm form;

  /// The app's theme, which the page takes its own colors from.
  final ThemeData app;

  /// Whether it goes along with the music.
  final bool moves;

  /// While it is true, one picture of the player is scaled in its place. A
  /// lock screen can hold a video, so it stays as it is.
  final ValueListenable<bool>? pictured;

  @override
  Widget build(BuildContext context) {
    final media = MediaQuery.of(context);
    final window = media.size;
    final aspect = LookPreview.aspectOf(form);
    final style = lockStyleOf(look);
    // The page as it is in this window, unless its card cut off too much.
    final size = (window.aspectRatio / aspect - 1).abs() < .06
        ? window
        : Size(window.width, window.width / aspect);
    return FittedBox(
      fit: BoxFit.cover,
      child: ValueListenableBuilder(
        valueListenable: pictured ?? const AlwaysStoppedAnimation(false),
        builder: (context, pictured, child) =>
            MovesAsPicture(moving: pictured && style == null, child: child!),
        child: RepaintBoundary(
          child: SizedBox.fromSize(
            size: size,
            child: MediaQuery(
              data: media.copyWith(size: size),
              child: Theme(
                data: app,
                // The cover would fly here from a page that closes.
                child: HeroMode(
                  enabled: false,
                  child: TickerMode(
                    enabled: moves,
                    child: style != null
                        ? _LockScreen(style: style, moves: moves)
                        // The same one also when it stops or goes on.
                        : const _Player(),
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _Player extends StatelessWidget {
  const _Player();

  @override
  Widget build(BuildContext context) {
    final metadata = LookPlayback.of(context).metadata;
    return isDesktopPlatform
        ? DesktopNowPlaying.picture(metadata: metadata)
        : NowPlayingScreen.picture(metadata: metadata);
  }
}

class _LockScreen extends ConsumerWidget {
  const _LockScreen({required this.style, required this.moves});

  final LockPlayerStyle style;
  final bool moves;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final song = LockLookSong.of(context);
    final look = ref
        .watch(settingsProvider.select((settings) => settings.lockPlayer))
        .copyWith(style: style);
    final film = moves && look.movingCovers && style == LockPlayerStyle.cover;
    return TickerMode(
      enabled: moves && song.state.speed > 0,
      child: LockPlayerStage(
        picture: true,
        state: song.state,
        lyrics: style == LockPlayerStyle.lyrics ? song.sung : song.lyrics,
        look: look,
        light: Theme.of(context).brightness == Brightness.light,
        mornye: ref.watch(lockPlayerIsMornyeProvider),
        film: film ? ref.watch(movingCoverProvider)?.path : null,
        leftAlone: isDesktopPlatform,
        calm:
            MaterialMotionScope.of(context, MotionArea.player) ==
            MaterialMotionTier.low,
      ),
    );
  }
}

/// [look], a classic player people begin to change, with the parts that
/// [settings] give the app's own.
PlayerLook classicLookAsSet(PlayerLook look, AppSettings settings) {
  var set = look;
  for (final form in const [LookForm.phone, LookForm.tablet]) {
    final page = look.page(form);
    set = set.withPage(
      form,
      page.copyWith(
        parts: {
          ...page.parts,
          if (settings.playerShowVolume) LookPart.volume,
          if (settings.playerShowLyricSnippet && form == LookForm.phone)
            LookPart.lyricLine,
        },
      ),
    );
  }
  return set;
}
