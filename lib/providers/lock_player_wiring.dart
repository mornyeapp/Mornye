import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:mornye/models/lock_look_ready.dart';
import 'package:mornye/models/lock_player_look.dart';
import 'package:mornye/models/player_look.dart';
import 'package:mornye/models/theme_settings.dart';
import 'package:mornye/providers/moving_cover_wiring.dart';
import 'package:mornye/providers/player_look_provider.dart';
import 'package:mornye/providers/settings_provider.dart';
import 'package:mornye/providers/theme_provider.dart';
import 'package:mornye/services/lock_player_service.dart';

/// The file of the current cover's video while the lock screen player would
/// show it, else null.
final lockPlayerFilmProvider = Provider.autoDispose<String?>((ref) {
  final look = ref.watch(settingsProvider.select((s) => s.lockPlayer));
  if (!look.enabled ||
      !look.movingCovers ||
      ref.watch(shownLockStyleProvider) != LockPlayerStyle.cover) {
    return null;
  }
  return ref.watch(movingCoverProvider)?.path;
});

/// Whether the player is drawn in the Mornye style.
final lockPlayerIsMornyeProvider = Provider.autoDispose<bool>((ref) {
  final design = ref.watch(settingsProvider.select((s) => s.lockPlayer.design));
  final style = ref.watch(themeProvider.select((theme) => theme.style));
  return design.within(style) == AppThemeStyle.mornye;
});

/// The lock screen people put together, while it is the one that shows.
final ownLockLookProvider = Provider.autoDispose<PlayerLook?>((ref) {
  if (ref.watch(lockPlayerIsMornyeProvider)) return null;
  final look = ref.watch(lockLookProvider);
  return lockStyleOf(look) == null ? look : null;
});

/// Which of the app's own three shows, or null for one people put together.
final shownLockStyleProvider = Provider.autoDispose<LockPlayerStyle?>(
  (ref) => ref.watch(ownLockLookProvider) != null
      ? null
      : ref.watch(settingsProvider.select((s) => s.lockPlayer.style)),
);

typedef _Theme = ({
  String mode,
  AppThemeStyle style,
  int color,
  AccentPalette palette,
  String font,
});

final _themeProvider = Provider.autoDispose<_Theme>((ref) {
  final theme = ref.watch(themeProvider);
  final wallpaper = theme.useDynamicColor
      ? ref.watch(initialDynamicColorsProvider)?.schemes?.light.primary
      : null;
  return (
    mode: theme.themeMode.name,
    style: theme.style,
    color: (wallpaper ?? theme.seedColor).toARGB32(),
    // The palettes are for the person's own accent.
    palette: wallpaper == null ? theme.accentPalette : AccentPalette.calm,
    font: LockPlayerService.fontOf(
      system: theme.useSystemFont,
      custom: theme.customFontId,
    ),
  );
});

Future<void> _tellLook(WidgetRef ref, LockPlayerService player) async {
  await ref.read(lockLooksProvider.notifier).whenLoaded();
  if (ref.context.mounted) player.setLook(ref.read(lockLookProvider));
}

/// Tells the page over the lock screen what only the open app knows: its
/// theme as it changes, and the cover's video.
List<ProviderSubscription<Object?>> watchLockPlayer(
  WidgetRef ref, {
  LockPlayerService? service,
}) {
  final player = service ?? LockPlayerService.instance;
  return [
    ref.listenManual<_Theme>(
      _themeProvider,
      (_, theme) => player.setTheme(
        theme.mode,
        theme.style,
        color: theme.color,
        palette: theme.palette,
        font: theme.font,
      ),
      fireImmediately: true,
    ),
    ref.listenManual<PlayerLook>(
      lockLookProvider,
      (_, _) => unawaited(_tellLook(ref, player)),
      fireImmediately: true,
    ),
    ref.listenManual<String?>(
      lockPlayerFilmProvider,
      (_, film) => player.setFilm(film),
      fireImmediately: true,
    ),
  ];
}
