import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:mornye/models/lock_player_look.dart';
import 'package:mornye/models/theme_settings.dart';
import 'package:mornye/providers/moving_cover_wiring.dart';
import 'package:mornye/providers/settings_provider.dart';
import 'package:mornye/providers/theme_provider.dart';
import 'package:mornye/services/lock_player_service.dart';

/// The file of the current cover's video while the lock screen player would
/// show it, else null.
final lockPlayerFilmProvider = Provider.autoDispose<String?>((ref) {
  final wanted = ref.watch(
    settingsProvider.select((settings) {
      final look = settings.lockPlayer;
      return look.enabled &&
          look.movingCovers &&
          look.style == LockPlayerStyle.cover;
    }),
  );
  return wanted ? ref.watch(movingCoverProvider)?.path : null;
});

/// Whether the player is drawn in the Mornye style.
final lockPlayerIsMornyeProvider = Provider.autoDispose<bool>((ref) {
  final design = ref.watch(settingsProvider.select((s) => s.lockPlayer.design));
  final style = ref.watch(themeProvider.select((theme) => theme.style));
  return design.within(style) == AppThemeStyle.mornye;
});

/// Tells the page over the lock screen what only the open app knows: its
/// theme as it changes, and the cover's video.
List<ProviderSubscription<Object?>> watchLockPlayer(
  WidgetRef ref, {
  LockPlayerService? service,
}) {
  final player = service ?? LockPlayerService.instance;
  return [
    ref.listenManual<(String, AppThemeStyle)>(
      themeProvider.select((theme) => (theme.themeMode.name, theme.style)),
      (_, theme) => player.setTheme(theme.$1, theme.$2),
      fireImmediately: true,
    ),
    ref.listenManual<String?>(
      lockPlayerFilmProvider,
      (_, film) => player.setFilm(film),
      fireImmediately: true,
    ),
  ];
}
