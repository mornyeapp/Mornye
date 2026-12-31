import 'package:mornye/l10n/app_localizations.dart';
import 'package:mornye/services/library_mixes.dart';

/// A mix's name: what it gathers, such as "Hip-Hop Mix".
String libraryMixTitle(AppLocalizations l10n, LibraryMix mix) =>
    switch (mix.kind) {
      LibraryMixKind.favorites => l10n.homeMixFavoritesTitle,
      LibraryMixKind.genre => l10n.homeMixGenreTitle(
        libraryGenreFamilyName(l10n, mix.key) ?? mix.label,
      ),
      LibraryMixKind.artist => l10n.homeMixArtistTitle(mix.label),
      LibraryMixKind.decade => l10n.homeMixDecadeTitle(mix.label),
      LibraryMixKind.fresh => l10n.homeMixFreshTitle,
      LibraryMixKind.rediscover => l10n.homeMixRediscoverTitle,
      LibraryMixKind.discover => l10n.homeMixDiscoverTitle,
      LibraryMixKind.year => l10n.homeMixYearTitle(mix.label),
      LibraryMixKind.deepCuts => l10n.homeMixDeepCutsTitle,
      LibraryMixKind.artistRadio => l10n.homeMixRadioTitle(mix.label),
    };

/// The translated name of a genre family; null for a tag outside the
/// families, which keeps its own spelling.
String? libraryGenreFamilyName(AppLocalizations l10n, String family) =>
    switch (family) {
      'hiphop' => l10n.homeMixGenreHipHop,
      'rnb' => l10n.homeMixGenreRnb,
      'pop' => l10n.homeMixGenrePop,
      'kpop' => l10n.homeMixGenreKpop,
      'jpop' => l10n.homeMixGenreJpop,
      'rock' => l10n.homeMixGenreRock,
      'metal' => l10n.homeMixGenreMetal,
      'punk' => l10n.homeMixGenrePunk,
      'indie' => l10n.homeMixGenreIndie,
      'electronic' => l10n.homeMixGenreElectronic,
      'chill' => l10n.homeMixGenreChill,
      'jazz' => l10n.homeMixGenreJazz,
      'blues' => l10n.homeMixGenreBlues,
      'classical' => l10n.homeMixGenreClassical,
      'soundtrack' => l10n.homeMixGenreSoundtrack,
      'country' => l10n.homeMixGenreCountry,
      'folk' => l10n.homeMixGenreFolk,
      'latin' => l10n.homeMixGenreLatin,
      'reggae' => l10n.homeMixGenreReggae,
      'afro' => l10n.homeMixGenreAfro,
      'gospel' => l10n.homeMixGenreGospel,
      'dangdut' => l10n.homeMixGenreDangdut,
      _ => null,
    };

/// The artists a mix is heard with, such as "Tyler, The Creator, Frank
/// Ocean and more". Translations set the punctuation and word order. A
/// station is named "Radio Station" instead.
String libraryMixSubtitle(
  AppLocalizations l10n,
  LibraryMix mix,
) => switch (mix.artists) {
  _ when mix.kind == LibraryMixKind.artistRadio => l10n.homeMixRadioSubtitle,
  [] => '',
  [final first] => l10n.homeMixArtistsOne(first),
  [final first, final second] => l10n.homeMixArtistsTwo(first, second),
  [final first, final second, ...] => l10n.homeMixArtistsMore(first, second),
};
