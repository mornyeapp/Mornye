import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:mornye/models/settings.dart';
import 'package:mornye/providers/lyrics_translation_provider.dart';
import 'package:mornye/providers/settings_provider.dart';
import 'package:mornye/services/lock_screen_lyrics.dart';

/// Gives the lock screen, the notification and the widget the AI
/// translations the player shows, while they show one of those versions.
/// Looking them up never starts a translation.
final lockScreenLyricsTranslationsProvider = Provider<void>((ref) {
  final wanted = ref.watch(
    settingsProvider.select(
      (settings) =>
          (settings.lockScreenLyrics || settings.lockPlayer.enabled) &&
          settings.lockScreenLyricsPreference !=
              LockScreenLyricsPreference.original,
    ),
  );
  if (!wanted) return;
  ref.listen(lyricsTranslationProvider, (previous, next) {
    // A running translation reports each line; only its result matters.
    if (next.job != null && identical(previous?.results, next.results)) return;
    refreshLockScreenLyrics();
  });
  // Each of these picks another translation.
  ref.listen(
    settingsProvider.select(
      (settings) => (
        settings.lyricsTranslationLanguage,
        settings.lyricsTranslationSecondLanguage,
        settings.locale,
        settings.lyricsAiProvider,
        settings.lyricsAiModel,
        settings.lyricsAiBaseUrl,
      ),
    ),
    (_, _) => refreshLockScreenLyrics(),
  );
  setLockScreenLyricsTranslations(
    (lyrics) => ref.read(lyricsTranslationProvider.notifier).saved(lyrics),
  );
  ref.onDispose(() => setLockScreenLyricsTranslations(null));
});
